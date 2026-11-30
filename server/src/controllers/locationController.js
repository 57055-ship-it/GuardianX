const mongoose = require('mongoose');
const LocationRecord = require('../models/LocationRecord');
const Geofence = require('../models/Geofence');
const Alert = require('../models/Alert');
const ChildProfile = require('../models/ChildProfile');
const { getDistanceInMeters } = require('../utils/geoUtils');
const { getLocationPlanPolicy } = require('../services/entitlementService');
const { processLocationUpdate } = require('../services/locationProcessingService');
const { emitToParents, isParentConnected } = require('../services/socketService');
const fcmService = require('../services/fcmService');

// STALE_THRESHOLD: 5 minutes in milliseconds
const STALE_THRESHOLD_MS = 5 * 60 * 1000;

// POST /api/location (Record real GPS location update)
exports.recordLocation = async (req, res) => {
  try {
    const { childId, latitude, longitude, accuracy, speed, altitude, heading, batteryLevel, timestamp } = req.body;

    const result = await processLocationUpdate({
      tenantId: req.tenantId,
      user: req.user,
      childId,
      latitude,
      longitude,
      accuracy,
      speed,
      altitude,
      heading,
      batteryLevel,
      timestamp
    });

    const locationPayload = {
      id: result.record._id,
      childId: result.childProfile._id,
      latitude: result.record.latitude,
      longitude: result.record.longitude,
      accuracy: result.record.accuracy,
      speed: result.record.speed,
      altitude: result.record.altitude,
      heading: result.record.heading,
      timestamp: result.record.timestamp,
      batteryLevel: batteryLevel,
      isStationary: result.isStationary,
      isQuotaReached: result.isQuotaReached
    };

    // Real-time broadcast to connected parents
    emitToParents(req.tenantId, 'location:updated', locationPayload);

    // Broadcast any geofence alerts
    if (result.geofenceEvents && result.geofenceEvents.length > 0) {
      for (const gfEvent of result.geofenceEvents) {
        const isEntry = gfEvent.type === 'geofence:entered';
        const eventName = isEntry ? 'geofence:entered' : 'geofence:exited';
        const gfPayload = {
          childId: result.childProfile._id,
          childName: result.childProfile.name,
          geofenceId: gfEvent.geofence._id,
          name: gfEvent.geofence.name,
          latitude: result.record.latitude,
          longitude: result.record.longitude,
          timestamp: new Date()
        };
        emitToParents(req.tenantId, eventName, gfPayload);
        emitToParents(req.tenantId, 'geofence:alert', { ...gfPayload, alert: gfEvent.alert });
        emitToParents(req.tenantId, 'alert:new', gfEvent.alert);

        if (!isParentConnected(req.tenantId)) {
          await fcmService.sendGeofencePush(req.tenantId, result.childProfile.name, {
            geofenceName: gfEvent.geofence.name,
            eventType: isEntry ? 'geofence_entered' : 'geofence_exited'
          });
        }
      }
    }

    return res.status(201).json({
      success: true,
      message: result.isQuotaReached
        ? 'Live location updated (daily history quota reached: saved in-place).'
        : result.isStationary
        ? 'Location timestamp refreshed (stationary device).'
        : 'Real location recorded successfully.',
      location: result.record,
      isStationary: result.isStationary,
      isQuotaReached: result.isQuotaReached
    });
  } catch (error) {
    const isValidationErr = error.message.includes('required') || error.message.includes('Invalid');
    const isNotFound = error.message.includes('not found');
    const statusCode = isNotFound ? 404 : isValidationErr ? 400 : 500;
    return res.status(statusCode).json({
      success: false,
      message: error.message || 'Failed to record location.',
      error: error.message
    });
  }
};

// GET /api/location/:childId/latest
exports.getLatestLocation = async (req, res) => {
  try {
    const { childId } = req.params;

    if (!mongoose.Types.ObjectId.isValid(childId)) {
      return res.status(400).json({
        success: false,
        message: 'childId must be a valid ObjectId.'
      });
    }

    // Verify child belongs to authenticated tenant (matching either Profile ID or User ID)
    const childProfile = await ChildProfile.findOne({
      tenantId: req.tenantId,
      $or: [
        { _id: childId },
        { userId: childId }
      ]
    });

    if (!childProfile) {
      return res.status(404).json({
        success: false,
        message: 'Child profile not found or unauthorized.'
      });
    }

    const candidateIds = [childProfile._id];
    if (childProfile.userId) {
      candidateIds.push(childProfile.userId);
    }
    if (mongoose.Types.ObjectId.isValid(childId) && !candidateIds.some(id => id.toString() === childId.toString())) {
      candidateIds.push(new mongoose.Types.ObjectId(childId));
    }

    const location = await LocationRecord.findOne({
      tenantId: req.tenantId,
      childId: { $in: candidateIds }
    }).sort({ timestamp: -1 });

    if (!location) {
      return res.status(404).json({
        success: false,
        message: 'No location records found for this child.'
      });
    }

    const ageMs = Date.now() - new Date(location.timestamp).getTime();
    const isStale = ageMs > STALE_THRESHOLD_MS;

    return res.status(200).json({
      success: true,
      location,
      isStale,
      ageSeconds: Math.floor(ageMs / 1000)
    });
  } catch (error) {
    console.error('getLatestLocation error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to fetch latest location.',
      error: error.message
    });
  }
};

// GET /api/location/:childId/history
exports.getLocationHistory = async (req, res) => {
  try {
    const { childId } = req.params;
    const limit = Math.min(parseInt(req.query.limit, 10) || 50, 200);

    if (!mongoose.Types.ObjectId.isValid(childId)) {
      return res.status(400).json({
        success: false,
        message: 'childId must be a valid ObjectId.'
      });
    }

    // Verify child belongs to authenticated tenant
    const childProfile = await ChildProfile.findOne({
      tenantId: req.tenantId,
      $or: [
        { _id: childId },
        { userId: childId }
      ]
    });

    if (!childProfile) {
      return res.status(404).json({
        success: false,
        message: 'Child profile not found or unauthorized.'
      });
    }

    const candidateIds = [childProfile._id];
    if (childProfile.userId) {
      candidateIds.push(childProfile.userId);
    }
    if (mongoose.Types.ObjectId.isValid(childId) && !candidateIds.some(id => id.toString() === childId.toString())) {
      candidateIds.push(new mongoose.Types.ObjectId(childId));
    }

    const { retentionDays } = await getLocationPlanPolicy(req.tenantId);
    const minRetentionDate = new Date(Date.now() - retentionDays * 24 * 60 * 60 * 1000);

    const history = await LocationRecord.find({
      tenantId: req.tenantId,
      childId: { $in: candidateIds },
      timestamp: { $gte: minRetentionDate }
    })
      .sort({ timestamp: -1 })
      .limit(limit);

    return res.status(200).json({
      success: true,
      count: history.length,
      retentionDays,
      history
    });
  } catch (error) {
    return res.status(500).json({
      success: false,
      message: 'Failed to fetch location history.',
      error: error.message
    });
  }
};
