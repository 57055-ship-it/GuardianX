require('dotenv').config();
const http = require('http');
const mongoose = require('mongoose');
const ioClient = require('socket.io-client');
const app = require('../src/app');
const { initSocket } = require('../src/services/socketService');

const User = require('../src/models/User');
const Tenant = require('../src/models/Tenant');
const ChildProfile = require('../src/models/ChildProfile');
const Device = require('../src/models/Device');
const LocationRecord = require('../src/models/LocationRecord');
const Geofence = require('../src/models/Geofence');
const SOSEvent = require('../src/models/SOSEvent');
const Alert = require('../src/models/Alert');

const jwt = require('jsonwebtoken');

describe('GuardianX Real-Time Socket.IO Integration Tests', () => {
  let server;
  let serverPort;
  let serverUrl;
  let ioServer;

  let tenantA;
  let parentUserA;
  let childProfileA;
  let childUserA;
  let parentTokenA;
  let childTokenA;

  let tenantB;
  let parentUserB;
  let parentTokenB;

  beforeAll(async () => {
    jest.setTimeout(30000);
    process.env.NODE_ENV = 'test';
    const mongoUri = process.env.MONGODB_URI || 'mongodb://127.0.0.1:27017/guardianx_test_db';
    if (mongoose.connection.readyState === 0) {
      await mongoose.connect(mongoUri);
    }

    // Clean up any remnants from previous runs
    await User.deleteMany({ email: /socket_parent/ });
    await Tenant.deleteMany({ name: /Socket/ });
    await ChildProfile.deleteMany({ name: /Socket Child/ });
    await Device.deleteMany({ deviceIdentifier: 'dev_socket_001' });

    // Start HTTP and Socket.IO server on a random free ephemeral port
    server = http.createServer(app);
    ioServer = initSocket(server);

    await new Promise((resolve) => {
      server.listen(0, () => {
        serverPort = server.address().port;
        serverUrl = `http://127.0.0.1:${serverPort}`;
        resolve();
      });
    });

    // Seed Family A
    tenantA = await Tenant.create({
      name: 'Socket Alpha Family',
      plan: 'PREMIUM',
      childrenLimit: 5
    });

    parentUserA = await User.create({
      tenantId: tenantA._id,
      role: 'parent',
      name: 'Socket Parent Alpha',
      email: 'socket_parent_alpha@guardianx.com',
      passwordHash: 'dummy_hash'
    });

    childProfileA = await ChildProfile.create({
      tenantId: tenantA._id,
      parentId: parentUserA._id,
      name: 'Socket Child Alpha',
      profileStatus: 'paired'
    });

    childUserA = await User.create({
      tenantId: tenantA._id,
      role: 'child',
      childId: childProfileA._id,
      name: 'Socket Child Alpha',
      email: `child_${childProfileA._id}@guardianx.app`,
      passwordHash: 'dummy_hash'
    });

    await Device.create({
      tenantId: tenantA._id,
      childId: childProfileA._id,
      deviceName: 'Pixel Alpha',
      platform: 'android',
      deviceIdentifier: 'dev_socket_001',
      batteryLevel: 90,
      isOnline: false
    });

    const jwtSecret = process.env.JWT_SECRET || 'guardianx_super_secret_jwt_access_key_2026';
    parentTokenA = jwt.sign(
      { id: parentUserA._id, tenantId: tenantA._id, role: 'parent', name: parentUserA.name, email: parentUserA.email },
      jwtSecret,
      { expiresIn: '1h' }
    );

    childTokenA = jwt.sign(
      { id: childUserA._id, tenantId: tenantA._id, role: 'child', childId: childProfileA._id, name: childUserA.name, email: childUserA.email },
      jwtSecret,
      { expiresIn: '1h' }
    );

    // Seed Family B (for isolation testing)
    tenantB = await Tenant.create({
      name: 'Socket Beta Family',
      plan: 'FREE',
      childrenLimit: 1
    });

    parentUserB = await User.create({
      tenantId: tenantB._id,
      role: 'parent',
      name: 'Socket Parent Beta',
      email: 'socket_parent_beta@guardianx.com',
      passwordHash: 'dummy_hash'
    });

    parentTokenB = jwt.sign(
      { id: parentUserB._id, tenantId: tenantB._id, role: 'parent', name: parentUserB.name, email: parentUserB.email },
      jwtSecret,
      { expiresIn: '1h' }
    );
  });

  afterAll(async () => {
    if (ioServer) {
      ioServer.close();
    }
    if (server) {
      await new Promise((resolve) => server.close(resolve));
    }
    try {
      await User.deleteMany({ email: /socket_parent/ });
      await Tenant.deleteMany({ name: /Socket/ });
      await ChildProfile.deleteMany({ name: /Socket Child/ });
      await Device.deleteMany({ deviceIdentifier: 'dev_socket_001' });
      await LocationRecord.deleteMany({ childId: childProfileA._id });
      await SOSEvent.deleteMany({ childId: childProfileA._id });
      await Alert.deleteMany({ childId: childProfileA._id });
    } catch (_) {}
    await mongoose.connection.close();
  });

  beforeEach(async () => {
    await new Promise((resolve) => setTimeout(resolve, 50));
  });

  // Helper to connect a test client
  const createClient = (token, options = {}) => {
    return ioClient(serverUrl, {
      auth: token ? { token } : undefined,
      transports: ['websocket'],
      forceNew: true,
      multiplex: false,
      reconnection: false,
      ...options
    });
  };

  const connectClient = (token, options = {}) => {
    return new Promise((resolve, reject) => {
      const client = ioClient(serverUrl, {
        auth: token ? { token } : undefined,
        transports: ['websocket'],
        forceNew: true,
        multiplex: false,
        reconnection: false,
        timeout: 4000,
        ...options
      });
      const timer = setTimeout(() => {
        reject(new Error(`connectClient timed out after 4s. connected=${client.connected}`));
      }, 4000);
      client.once('session:ready', () => {
        clearTimeout(timer);
        resolve(client);
      });
      client.once('connect_error', (err) => {
        clearTimeout(timer);
        reject(err);
      });
    });
  };

  const disconnectClient = (client) => {
    if (!client) return;
    try {
      client.removeAllListeners();
      client.disconnect();
    } catch (_) {}
  };

  test('1. Authentication: Connection without token is rejected', (done) => {
    const client = createClient(null);
    client.on('connect_error', (err) => {
      expect(err.message).toMatch(/Authentication required/i);
      disconnectClient(client);
      done();
    });
    client.on('connect', () => {
      disconnectClient(client);
      done(new Error('Connection should have been rejected'));
    });
  });

  test('2. Authentication: Connection with invalid token is rejected', (done) => {
    const client = createClient('invalid.malformed.token');
    client.on('connect_error', (err) => {
      expect(err.message).toMatch(/Authentication failed/i);
      disconnectClient(client);
      done();
    });
  });

  test('3. Authentication: Parent connects successfully', (done) => {
    const client = createClient(parentTokenA);
    client.on('connect', () => {
      expect(client.connected).toBe(true);
      disconnectClient(client);
      done();
    });
  });

  test('4. Authentication: Child connects and marks device status as online', (done) => {
    const parentClient = createClient(parentTokenA);

    parentClient.on('connect', () => {
      parentClient.on('device:status', async (statusData) => {
        expect(statusData.childId).toEqual(childProfileA._id.toString());
        expect(statusData.isOnline).toBe(true);

        const dbDevice = await Device.findOne({ childId: childProfileA._id });
        expect(dbDevice.isOnline).toBe(true);

        disconnectClient(childClient);
        disconnectClient(parentClient);
        done();
      });

      const childClient = createClient(childTokenA);
    });
  });

  test('5. Multi-Tenant Isolation: Family B Parent does NOT receive Family A events', async () => {
    const parentA = await connectClient(parentTokenA);
    const parentB = await connectClient(parentTokenB);
    const childA = await connectClient(childTokenA);

    return new Promise((resolve, reject) => {
      let parentBReceived = false;
      parentB.on('location:updated', () => {
        parentBReceived = true;
      });

      parentA.on('location:updated', (loc) => {
        try {
          expect(loc.childId.toString()).toEqual(childProfileA._id.toString());

          setTimeout(() => {
            try {
              expect(parentBReceived).toBe(false);
              disconnectClient(parentA);
              disconnectClient(parentB);
              disconnectClient(childA);
              resolve();
            } catch (e) {
              disconnectClient(parentA);
              disconnectClient(parentB);
              disconnectClient(childA);
              reject(e);
            }
          }, 200);
        } catch (e) {
          disconnectClient(parentA);
          disconnectClient(parentB);
          disconnectClient(childA);
          reject(e);
        }
      });

      childA.emit('location:update', {
        latitude: 31.5204,
        longitude: 74.3587,
        accuracy: 5.0,
        batteryLevel: 88
      });
    });
  });

  test('6. Location Request: Parent requests location and child receives event', async () => {
    const parent = await connectClient(parentTokenA);
    const child = await connectClient(childTokenA);

    return new Promise((resolve) => {
      child.on('location:request', (data) => {
        expect(data.childId).toEqual(childProfileA._id.toString());
        expect(data.requestedBy).toEqual(parentUserA.name);
        disconnectClient(parent);
        disconnectClient(child);
        resolve();
      });

      parent.emit('location:request', { childId: childProfileA._id.toString() });
    });
  });

  test('7. Real-Time Emergency SOS: Child triggers SOS, parent receives alert, ack and resolve work', async () => {
    const parent = await connectClient(parentTokenA);
    const child = await connectClient(childTokenA);

    return new Promise((resolve, reject) => {
      let step = 'start';
      const timer = setTimeout(() => {
        disconnectClient(parent);
        disconnectClient(child);
        reject(new Error(`Test 7 timed out at step: ${step}`));
      }, 3000);

      parent.on('sos:received', (sosData) => {
        step = 'got_sos_received';
        try {
          expect(sosData.sosEvent).toBeDefined();
          expect(sosData.sosEvent.status).toEqual('active');
          expect(sosData.alert).toBeDefined();
          expect(sosData.alert.severity).toEqual('critical');

          step = 'emitting_sos_acknowledged';
          parent.emit('sos:acknowledged', { sosId: sosData.sosEvent._id });
        } catch (e) {
          clearTimeout(timer);
          disconnectClient(parent);
          disconnectClient(child);
          reject(e);
        }
      });

      parent.on('sos:acknowledged', (ackData) => {
        step = 'got_sos_acknowledged';
        try {
          expect(ackData.status).toEqual('acknowledged');

          step = 'emitting_sos_resolved';
          parent.emit('sos:resolved', { sosId: ackData.sosId });
        } catch (e) {
          clearTimeout(timer);
          disconnectClient(parent);
          disconnectClient(child);
          reject(e);
        }
      });

      parent.on('sos:resolved', async (resData) => {
        step = 'got_sos_resolved';
        clearTimeout(timer);
        try {
          expect(resData.status).toEqual('resolved');

          const dbEvent = await SOSEvent.findById(resData.sosId);
          expect(dbEvent.status).toEqual('resolved');

          disconnectClient(parent);
          disconnectClient(child);
          resolve();
        } catch (e) {
          disconnectClient(parent);
          disconnectClient(child);
          reject(e);
        }
      });

      step = 'emitting_sos_trigger';
      child.emit('sos:trigger', {
        latitude: 31.5204,
        longitude: 74.3587
      }, () => {});
    });
  });

  test('8. Duplicate SOS prevention within 20s interval returns same active event', async () => {
    const child = await connectClient(childTokenA);

    const res1 = await new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error('res1 timed out waiting for ack')), 5000);
      child.emit('sos:trigger', { latitude: 31.5204, longitude: 74.3587 }, (res) => {
        clearTimeout(timer);
        resolve(res);
      });
    });

    expect(res1.success).toBe(true);
    const firstSosId = res1.sosEvent._id.toString();

    // Emit second SOS trigger immediately
    const res2 = await new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error('res2 timed out waiting for ack')), 5000);
      child.emit('sos:trigger', { latitude: 31.5204, longitude: 74.3587 }, (res) => {
        clearTimeout(timer);
        resolve(res);
      });
    });

    expect(res2.success).toBe(true);
    const secondSosId = res2.sosEvent._id.toString();

    expect(secondSosId).toEqual(firstSosId);
    disconnectClient(child);
  });

  test('9. Real-Time Alert: Parent marks alert as read and receives alert:updated', async () => {
    const alert = await Alert.create({
      tenantId: tenantA._id,
      childId: childProfileA._id,
      type: 'low_battery',
      title: 'Test Alert',
      message: 'Battery at 10%',
      severity: 'medium',
      isRead: false
    });

    return new Promise((resolve) => {
      const parent = createClient(parentTokenA);
      parent.on('connect', () => {
        parent.on('alert:updated', (updated) => {
          expect(updated._id.toString()).toEqual(alert._id.toString());
          expect(updated.isRead).toBe(true);
          disconnectClient(parent);
          resolve();
        });

        parent.emit('alert:read', { alertId: alert._id.toString() });
      });
    });
  });

  test('10. Security: Client cannot arbitrarily join other families rooms', (done) => {
    const parentA = createClient(parentTokenA);
    parentA.on('connect', () => {
      parentA.emit('room:join', `family:${tenantB._id}`);
      parentA.on('error', (err) => {
        expect(err.message).toMatch(/Unauthorized/i);
        disconnectClient(parentA);
        done();
      });
    });
  });
});
