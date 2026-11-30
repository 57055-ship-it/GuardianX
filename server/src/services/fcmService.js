const admin = require('firebase-admin');
const User = require('../models/User');
const Device = require('../models/Device');

let isInitialized = false;

// Initialize Firebase Admin safely
const initFCM = () => {
  if (isInitialized) return true;

  try {
    if (process.env.FIREBASE_SERVICE_ACCOUNT) {
      let serviceAccount;
      try {
        serviceAccount = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT);
      } catch (_) {
        serviceAccount = require(process.env.FIREBASE_SERVICE_ACCOUNT);
      }

      admin.initializeApp({
        credential: admin.credential.cert(serviceAccount)
      });
      isInitialized = true;
      console.log('[FCM Service] Firebase Admin SDK initialized successfully.');
      return true;
    } else if (process.env.GOOGLE_APPLICATION_CREDENTIALS) {
      admin.initializeApp({
        credential: admin.credential.applicationDefault()
      });
      isInitialized = true;
      console.log('[FCM Service] Firebase Admin initialized using Application Default Credentials.');
      return true;
    } else {
      console.log('[FCM Service] No FIREBASE_SERVICE_ACCOUNT configured. Running in fallback/mock mode.');
      return false;
    }
  } catch (err) {
    console.warn('[FCM Service] Firebase initialization error:', err.message);
    return false;
  }
};

/**
 * Remove invalid or unregistered device tokens from database
 */
const cleanupInvalidTokens = async (tokensToCleanup) => {
  if (!tokensToCleanup || tokensToCleanup.length === 0) return;

  try {
    await User.updateMany(
      { fcmTokens: { $in: tokensToCleanup } },
      { $pull: { fcmTokens: { $in: tokensToCleanup } } }
    );
    await Device.updateMany(
      { fcmToken: { $in: tokensToCleanup } },
      { $set: { fcmToken: null } }
    );
  } catch (err) {
    console.error('[FCM Service] Failed to clean up invalid tokens:', err.message);
  }
};

/**
 * Send push notification to a list of device tokens
 */
const sendToTokens = async (tokens, { title, body, data = {}, priority = 'high' }) => {
  if (!tokens || tokens.length === 0) return { successCount: 0, failureCount: 0 };

  const validTokens = [...new Set(tokens.filter(Boolean))];
  if (validTokens.length === 0) return { successCount: 0, failureCount: 0 };

  if (!initFCM()) {
    console.log(`[FCM Mock] Push Notification to ${validTokens.length} devices -> [${title}] ${body}`);
    return { successCount: validTokens.length, failureCount: 0, mock: true };
  }

  try {
    const stringifiedData = {};
    for (const [key, value] of Object.entries(data)) {
      stringifiedData[key] = typeof value === 'string' ? value : JSON.stringify(value);
    }

    const message = {
      tokens: validTokens,
      notification: { title, body },
      data: stringifiedData,
      android: {
        priority: priority === 'high' ? 'high' : 'normal',
        notification: {
          sound: 'default',
          channelId: data.type === 'sos' ? 'sos_channel' : 'geofence_channel',
          priority: priority === 'high' ? 'max' : 'default'
        }
      },
      apns: {
        payload: {
          aps: {
            sound: 'default',
            badge: 1
          }
        }
      }
    };

    const response = await admin.messaging().sendEachForMulticast(message);

    const invalidTokens = [];
    response.responses.forEach((resp, idx) => {
      if (!resp.success && resp.error) {
        const code = resp.error.code;
        if (
          code === 'messaging/invalid-registration-token' ||
          code === 'messaging/registration-token-not-registered'
        ) {
          invalidTokens.push(validTokens[idx]);
        }
      }
    });

    if (invalidTokens.length > 0) {
      cleanupInvalidTokens(invalidTokens);
    }

    return {
      successCount: response.successCount,
      failureCount: response.failureCount
    };
  } catch (error) {
    console.error('[FCM Service] Send push notification error:', error.message);
    return { successCount: 0, failureCount: validTokens.length, error: error.message };
  }
};

/**
 * Dispatch notification to all active parents of a tenant family
 */
const sendToParents = async (tenantId, { title, body, data = {}, priority = 'high' }) => {
  try {
    const parents = await User.find({
      tenantId,
      role: 'parent',
      isActive: true
    }).select('fcmTokens');

    const tokens = [];
    parents.forEach((p) => {
      if (Array.isArray(p.fcmTokens)) {
        tokens.push(...p.fcmTokens);
      }
    });

    if (tokens.length === 0) {
      return { successCount: 0, failureCount: 0, reason: 'No parent tokens registered' };
    }

    return await sendToTokens(tokens, { title, body, data, priority });
  } catch (error) {
    console.error('[FCM Service] sendToParents error:', error.message);
    return { successCount: 0, failureCount: 0, error: error.message };
  }
};

/**
 * Push notification for SOS trigger
 */
const sendSOSPush = async (tenantId, childName, { latitude, longitude }) => {
  return await sendToParents(tenantId, {
    title: '🚨 EMERGENCY SOS TRIGGERED!',
    body: `${childName || 'Your child'} activated the emergency SOS distress signal!`,
    data: {
      type: 'sos',
      latitude: String(latitude ?? ''),
      longitude: String(longitude ?? ''),
      click_action: 'FLUTTER_NOTIFICATION_CLICK'
    },
    priority: 'high'
  });
};

/**
 * Push notification for Geofence enter / exit
 */
const sendGeofencePush = async (tenantId, childName, { geofenceName, eventType }) => {
  const isExit = eventType === 'geofence_exited';
  const title = isExit ? `Safe Zone Alert: Left ${geofenceName}` : `Safe Zone Alert: Entered ${geofenceName}`;
  const body = `${childName || 'Child'} has ${isExit ? 'left' : 'entered'} safe zone "${geofenceName}".`;

  return await sendToParents(tenantId, {
    title,
    body,
    data: {
      type: eventType,
      geofenceName,
      click_action: 'FLUTTER_NOTIFICATION_CLICK'
    },
    priority: isExit ? 'high' : 'normal'
  });
};

/**
 * Register FCM push token for a parent or user
 */
const registerParentToken = async (userId, token) => {
  if (!userId || !token) return false;
  try {
    await User.findByIdAndUpdate(userId, {
      $addToSet: { fcmTokens: token }
    });
    return true;
  } catch (err) {
    console.error('[FCM Service] registerParentToken error:', err.message);
    return false;
  }
};

/**
 * Unregister FCM push token for a parent
 */
const unregisterParentToken = async (userId, token) => {
  if (!userId || !token) return false;
  try {
    await User.findByIdAndUpdate(userId, {
      $pull: { fcmTokens: token }
    });
    return true;
  } catch (err) {
    console.error('[FCM Service] unregisterParentToken error:', err.message);
    return false;
  }
};

/**
 * Register FCM token for a child device
 */
const registerDeviceToken = async (childId, token) => {
  if (!childId || !token) return false;
  try {
    await Device.findOneAndUpdate(
      { childId },
      { $set: { fcmToken: token } }
    );
    return true;
  } catch (err) {
    console.error('[FCM Service] registerDeviceToken error:', err.message);
    return false;
  }
};

module.exports = {
  initFCM,
  sendToTokens,
  sendToParents,
  sendSOSPush,
  sendGeofencePush,
  registerParentToken,
  unregisterParentToken,
  registerDeviceToken
};
