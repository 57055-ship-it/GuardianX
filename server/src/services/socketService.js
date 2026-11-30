const { Server } = require('socket.io');
const jwt = require('jsonwebtoken');
const mongoose = require('mongoose');

// Models
const User = require('../models/User');
const Tenant = require('../models/Tenant');
const ChildProfile = require('../models/ChildProfile');
const Device = require('../models/Device');
const SOSEvent = require('../models/SOSEvent');
const Alert = require('../models/Alert');
const LocationRecord = require('../models/LocationRecord');

// Services
const { processLocationUpdate } = require('./locationProcessingService');
const fcmService = require('./fcmService');

let io = null;

// Track last event timestamps for rate limiting and duplicate prevention
const lastSosTimestamps = new Map(); // childId -> timestamp
const lastLocationTimestamps = new Map(); // childId -> timestamp

/**
 * Initialize Socket.IO with HTTP Server
 */
const initSocket = (httpServer) => {
  const allowedOrigins = process.env.CORS_ORIGIN
    ? process.env.CORS_ORIGIN.split(',').map((o) => o.trim())
    : [];

  io = new Server(httpServer, {
    cors: {
      origin: (origin, callback) => {
        if (!origin) return callback(null, true);
        const isAllowed =
          !process.env.CORS_ORIGIN ||
          process.env.CORS_ORIGIN === '*' ||
          allowedOrigins.includes(origin) ||
          allowedOrigins.includes('*') ||
          origin.startsWith('http://localhost:') ||
          origin.startsWith('http://127.0.0.1:') ||
          origin.endsWith('.vercel.app') ||
          origin.endsWith('.onrender.com');

        if (isAllowed) return callback(null, true);
        return callback(null, false);
      },
      methods: ['GET', 'POST'],
      credentials: true
    },
    pingTimeout: 20000,
    pingInterval: 25000,
    maxHttpBufferSize: 1e6 // 1MB
  });

  // Authentication Middleware for all Socket.IO connections
  io.use(async (socket, next) => {
    try {
      const authHeader =
        socket.handshake.auth?.token ||
        socket.handshake.headers?.authorization ||
        socket.handshake.query?.token;

      if (!authHeader) {
        return next(new Error('Authentication required: No token provided.'));
      }

      const token = authHeader.startsWith('Bearer ')
        ? authHeader.slice(7).trim()
        : authHeader.trim();

      const decoded = jwt.verify(
        token,
        process.env.JWT_SECRET || 'guardianx_super_secret_jwt_access_key_2026'
      );

      // Verify user in DB
      const dbUser = await User.findById(decoded.id).select(
        '_id role isActive tenantId email name'
      );

      if (!dbUser) {
        return next(new Error('Authentication failed: User no longer exists.'));
      }

      if (!dbUser.isActive) {
        return next(new Error('Authentication failed: Account suspended or deactivated.'));
      }

      // Check tenant suspension
      if (dbUser.tenantId) {
        const tenant = await Tenant.findById(dbUser.tenantId).select('status');
        if (
          tenant &&
          tenant.status === 'suspended' &&
          dbUser.role !== 'super_admin' &&
          dbUser.role !== 'admin'
        ) {
          return next(new Error('Authentication failed: Family account is suspended.'));
        }
      }

      let childId = decoded.childId;
      if (dbUser.role === 'child' && !childId) {
        const childProfile = await ChildProfile.findOne({ userId: dbUser._id });
        if (childProfile) childId = childProfile._id.toString();
      }

      socket.user = {
        id: dbUser._id.toString(),
        tenantId: dbUser.tenantId ? dbUser.tenantId.toString() : null,
        role: dbUser.role,
        email: dbUser.email,
        name: dbUser.name,
        childId: childId ? childId.toString() : null
      };

      socket.tenantId = socket.user.tenantId;

      next();
    } catch (err) {
      return next(new Error(`Authentication failed: ${err.message}`));
    }
  });

  // Socket Connection Handler
  io.on('connection', async (socket) => {
    const { user, tenantId } = socket;

    // Join family room
    if (tenantId) {
      socket.join(`family:${tenantId}`);

      if (user.role === 'parent') {
        socket.join(`family:${tenantId}:parents`);
      } else if (user.role === 'child') {
        socket.join(`family:${tenantId}:children`);
        if (user.childId) {
          socket.join(`child:${user.childId}`);
        }
      }
    }

    // Reject unauthorized manual room join attempts
    socket.on('room:join', (roomName) => {
      if (typeof roomName !== 'string') return;
      const allowed =
        roomName === `family:${tenantId}` ||
        (user.role === 'parent' && roomName === `family:${tenantId}:parents`) ||
        (user.role === 'child' && roomName === `child:${user.childId}`);

      if (allowed) {
        socket.join(roomName);
      } else {
        socket.emit('error', { message: 'Unauthorized room join request.' });
      }
    });

    // Heartbeat / Status Ping
    socket.on('device:heartbeat', async (data = {}, callback) => {
      try {
        if (user.role === 'child' && user.childId) {
          const update = { lastSeen: new Date(), isOnline: true };
          if (data.batteryLevel !== undefined) {
            update.batteryLevel = parseInt(data.batteryLevel, 10);
          }
          await Device.findOneAndUpdate(
            { tenantId, childId: user.childId },
            { $set: update }
          );

          io.to(`family:${tenantId}:parents`).emit('device:status', {
            childId: user.childId,
            isOnline: true,
            batteryLevel: data.batteryLevel,
            lastSeen: new Date()
          });
        }
        if (typeof callback === 'function') callback({ success: true });
      } catch (_) {
        if (typeof callback === 'function') callback({ success: false });
      }
    });

    // Register Push Token via Socket
    socket.on('device:register-token', async (data = {}) => {
      const { fcmToken } = data;
      if (!fcmToken) return;
      if (user.role === 'parent') {
        await fcmService.registerParentToken(user.id, fcmToken);
      } else if (user.role === 'child' && user.childId) {
        await fcmService.registerDeviceToken(user.childId, fcmToken);
      }
    });

    // ==========================================
    // PHASE 3: REAL-TIME LOCATION TRACKING
    // ==========================================
    socket.on('location:update', async (payload = {}, callback) => {
      try {
        let targetChildId = payload.childId || user.childId;
        if (user.role === 'child') {
          targetChildId = user.childId || user.id;
        }

        if (!targetChildId) {
          socket.emit('location:error', { message: 'childId is required.' });
          if (typeof callback === 'function') callback({ success: false, message: 'childId is required.' });
          return;
        }

        // Throttle updates: minimum 1.5 seconds between updates per child socket
        const now = Date.now();
        const lastTs = lastLocationTimestamps.get(targetChildId.toString()) || 0;
        if (now - lastTs < 1500) {
          if (typeof callback === 'function') callback({ success: true, throttled: true });
          return;
        }
        lastLocationTimestamps.set(targetChildId.toString(), now);

        const result = await processLocationUpdate({
          tenantId,
          user,
          childId: targetChildId,
          latitude: payload.latitude,
          longitude: payload.longitude,
          accuracy: payload.accuracy,
          speed: payload.speed,
          altitude: payload.altitude,
          heading: payload.heading,
          batteryLevel: payload.batteryLevel,
          timestamp: payload.timestamp
        });

        const locationPayload = {
          id: result.record._id,
          childId: targetChildId,
          latitude: result.record.latitude,
          longitude: result.record.longitude,
          accuracy: result.record.accuracy,
          speed: result.record.speed,
          altitude: result.record.altitude,
          heading: result.record.heading,
          timestamp: result.record.timestamp,
          batteryLevel: payload.batteryLevel,
          isStationary: result.isStationary,
          isQuotaReached: result.isQuotaReached
        };

        // Broadcast to all parents of this family
        io.to(`family:${tenantId}:parents`).emit('location:updated', locationPayload);

        // Handle any geofence entry/exit events detected during location processing
        if (result.geofenceEvents && result.geofenceEvents.length > 0) {
          for (const gfEvent of result.geofenceEvents) {
            const isEntry = gfEvent.type === 'geofence:entered';
            const eventName = isEntry ? 'geofence:entered' : 'geofence:exited';

            const gfPayload = {
              childId: targetChildId,
              childName: result.childProfile.name,
              geofenceId: gfEvent.geofence._id,
              name: gfEvent.geofence.name,
              latitude: result.record.latitude,
              longitude: result.record.longitude,
              timestamp: new Date()
            };

            io.to(`family:${tenantId}:parents`).emit(eventName, gfPayload);
            io.to(`family:${tenantId}:parents`).emit('geofence:alert', {
              ...gfPayload,
              alert: gfEvent.alert
            });
            io.to(`family:${tenantId}:parents`).emit('alert:new', gfEvent.alert);

            // If parents are not actively connected on socket, send push notification in background
            if (!isParentConnected(tenantId)) {
              fcmService.sendGeofencePush(tenantId, result.childProfile.name, {
                geofenceName: gfEvent.geofence.name,
                eventType: isEntry ? 'geofence_entered' : 'geofence_exited'
              }).catch((err) => console.warn('[FCM Geofence Push Error]:', err.message));
            }
          }
        }

        if (typeof callback === 'function') {
          callback({ success: true, location: locationPayload });
        }
      } catch (err) {
        socket.emit('location:error', { message: err.message });
        if (typeof callback === 'function') {
          callback({ success: false, message: err.message });
        }
      }
    });

    // Parent requests instant location from child device
    socket.on('location:request', async (data = {}, callback) => {
      try {
        if (user.role !== 'parent') {
          socket.emit('error', { message: 'Only parents can request location.' });
          if (typeof callback === 'function') callback({ success: false });
          return;
        }

        const { childId } = data;
        if (!childId) {
          if (typeof callback === 'function') callback({ success: false, message: 'childId required' });
          return;
        }

        // Verify child belongs to this tenant
        const childProfile = await ChildProfile.findOne({ _id: childId, tenantId });
        if (!childProfile) {
          if (typeof callback === 'function') callback({ success: false, message: 'Child not found' });
          return;
        }

        // Relay request directly to child device
        io.to(`child:${childId}`).emit('location:request', {
          childId,
          requestedBy: user.name,
          timestamp: new Date()
        });

        if (typeof callback === 'function') callback({ success: true });
      } catch (err) {
        if (typeof callback === 'function') callback({ success: false, message: err.message });
      }
    });

    // ==========================================
    // PHASE 4: REAL-TIME EMERGENCY SOS
    // ==========================================
    socket.on('sos:trigger', async (payload = {}, callback) => {
      try {
        let targetChildId = payload.childId || user.childId;
        if (user.role === 'child') {
          targetChildId = user.childId || user.id;
        }

        if (!targetChildId) {
          socket.emit('error', { message: 'childId is required for SOS.' });
          if (typeof callback === 'function') callback({ success: false, message: 'childId required' });
          return;
        }

        // Anti-duplicate protection: Ignore duplicates within 20 seconds
        const now = Date.now();
        const lastSos = lastSosTimestamps.get(targetChildId.toString()) || 0;
        if (now - lastSos < 20000) {
          const recentEvent = await SOSEvent.findOne({
            tenantId,
            childId: targetChildId,
            status: 'active'
          }).sort({ timestamp: -1 });

          if (recentEvent) {
            socket.emit('sos:received', {
              success: true,
              sosEvent: recentEvent,
              duplicateIgnored: true
            });
            if (typeof callback === 'function') {
              callback({ success: true, sosEvent: recentEvent });
            }
            return;
          }
        }
        lastSosTimestamps.set(targetChildId.toString(), now);

        // Verify child profile
        const childProfile = await ChildProfile.findOne({
          _id: targetChildId,
          tenantId
        });

        if (!childProfile) {
          socket.emit('error', { message: 'Child profile not found.' });
          if (typeof callback === 'function') callback({ success: false, message: 'Child not found' });
          return;
        }

        let lat = payload.latitude;
        let lng = payload.longitude;

        if (lat === undefined || lng === undefined) {
          const latestLoc = await LocationRecord.findOne({
            tenantId,
            childId: targetChildId
          }).sort({ timestamp: -1 });

          lat = latestLoc ? latestLoc.latitude : 0;
          lng = latestLoc ? latestLoc.longitude : 0;
        }

        // 1. Persist SOS Event
        const sosEvent = await SOSEvent.create({
          tenantId,
          childId: targetChildId,
          latitude: Number(lat),
          longitude: Number(lng),
          timestamp: new Date(),
          status: 'active'
        });

        // 2. Persist Critical Alert
        const alert = await Alert.create({
          tenantId,
          childId: targetChildId,
          type: 'sos',
          title: '🚨 EMERGENCY SOS TRIGGERED!',
          message: `${childProfile.name} triggered an emergency distress signal at (${Number(lat).toFixed(4)}, ${Number(lng).toFixed(4)})!`,
          severity: 'critical'
        });

        const sosPayload = {
          success: true,
          sosEvent,
          alert,
          childName: childProfile.name
        };

        // Confirm to triggering child
        socket.emit('sos:received', sosPayload);

        // Immediate real-time broadcast to all connected parents
        io.to(`family:${tenantId}:parents`).emit('sos:received', sosPayload);
        io.to(`family:${tenantId}:parents`).emit('alert:new', alert);

        // If parent is offline or disconnected, send Firebase Push Notification in background
        const parentsOnline = isParentConnected(tenantId);
        if (!parentsOnline) {
          fcmService.sendSOSPush(tenantId, childProfile.name, {
            latitude: lat,
            longitude: lng
          }).catch((err) => console.warn('[FCM SOS Push Error]:', err.message));
        }

        if (typeof callback === 'function') {
          callback(sosPayload);
        }
      } catch (err) {
        socket.emit('error', { message: `SOS failed: ${err.message}` });
        if (typeof callback === 'function') {
          callback({ success: false, message: err.message });
        }
      }
    });

    socket.on('sos:acknowledged', async (data = {}, callback) => {
      try {
        const { sosId } = data;
        if (!sosId) return;

        const event = await SOSEvent.findOneAndUpdate(
          { _id: sosId, tenantId },
          { status: 'acknowledged' },
          { new: true }
        );

        if (event) {
          io.to(`family:${tenantId}`).emit('sos:acknowledged', {
            sosId: event._id,
            childId: event.childId,
            status: 'acknowledged',
            acknowledgedBy: user.name,
            timestamp: new Date()
          });
          if (typeof callback === 'function') callback({ success: true, event });
        }
      } catch (err) {
        if (typeof callback === 'function') callback({ success: false, message: err.message });
      }
    });

    socket.on('sos:resolved', async (data = {}, callback) => {
      try {
        const { sosId } = data;
        if (!sosId) return;

        const event = await SOSEvent.findOneAndUpdate(
          { _id: sosId, tenantId },
          { status: 'resolved' },
          { new: true }
        );

        if (event) {
          io.to(`family:${tenantId}`).emit('sos:resolved', {
            sosId: event._id,
            childId: event.childId,
            status: 'resolved',
            resolvedBy: user.name,
            timestamp: new Date()
          });
          if (typeof callback === 'function') callback({ success: true, event });
        }
      } catch (err) {
        if (typeof callback === 'function') callback({ success: false, message: err.message });
      }
    });

    // ==========================================
    // PHASE 6: REAL-TIME ALERTS
    // ==========================================
    socket.on('alert:read', async (data = {}, callback) => {
      try {
        const { alertId } = data;
        if (!alertId) return;

        const alert = await Alert.findOneAndUpdate(
          { _id: alertId, tenantId },
          { isRead: true },
          { new: true }
        );

        if (alert) {
          io.to(`family:${tenantId}:parents`).emit('alert:updated', alert);
          if (typeof callback === 'function') callback({ success: true, alert });
        }
      } catch (err) {
        if (typeof callback === 'function') callback({ success: false, message: err.message });
      }
    });

    // Disconnect Handler
    socket.on('disconnect', async (reason) => {
      if (user.role === 'child' && user.childId) {
        try {
          await Device.findOneAndUpdate(
            { tenantId, childId: user.childId },
            { isOnline: false, lastSeen: new Date(), socketId: null }
          );

          io.to(`family:${tenantId}:parents`).emit('device:status', {
            childId: user.childId,
            isOnline: false,
            lastSeen: new Date(),
            reason
          });
        } catch (_) {}
      }
    });

    // Update child device online status in background (non-blocking)
    if (user.role === 'child' && user.childId) {
      Device.findOneAndUpdate(
        { tenantId, childId: user.childId },
        { isOnline: true, lastSeen: new Date(), socketId: socket.id },
        { upsert: false }
      )
        .then(() => {
          io.to(`family:${tenantId}:parents`).emit('device:status', {
            childId: user.childId,
            isOnline: true,
            lastSeen: new Date()
          });
        })
        .catch(() => {});
    }

    // Notify client that all listeners are active and session is ready
    socket.emit('session:ready', {
      userId: user.id,
      tenantId,
      role: user.role,
      childId: user.childId
    });
  });

  return io;
};

/**
 * Check if at least one parent socket is connected in the family parent room
 */
const isParentConnected = (tenantId) => {
  if (!io) return false;
  const room = io.sockets.adapter.rooms.get(`family:${tenantId}:parents`);
  return room ? room.size > 0 : false;
};

/**
 * Emit event to all parents of a tenant family
 */
const emitToParents = (tenantId, event, data) => {
  if (io && tenantId) {
    io.to(`family:${tenantId}:parents`).emit(event, data);
  }
};

/**
 * Emit event to all family members of a tenant
 */
const emitToFamily = (tenantId, event, data) => {
  if (io && tenantId) {
    io.to(`family:${tenantId}`).emit(event, data);
  }
};

/**
 * Emit event directly to a specific child
 */
const emitToChild = (childId, event, data) => {
  if (io && childId) {
    io.to(`child:${childId}`).emit(event, data);
  }
};

const getIO = () => io;

module.exports = {
  initSocket,
  getIO,
  isParentConnected,
  emitToParents,
  emitToFamily,
  emitToChild
};
