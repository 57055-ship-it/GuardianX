const mongoose = require('mongoose');
const LocationRecord = require('../models/LocationRecord');
const Geofence = require('../models/Geofence');
const Alert = require('../models/Alert');
const ChildProfile = require('../models/ChildProfile');
const Device = require('../models/Device');
const { getDistanceInMeters } = require('../utils/geoUtils');
const { getLocationPlanPolicy } = require('./entitlementService');

/**
 * Core processor for child location telemetry (used by both REST and Socket.IO)
 */
const processLocationUpdate = async ({
  tenantId,
  user,
  childId,
  latitude,
  longitude,
  accuracy,
  speed,
  altitude,
  heading,
  batteryLevel,
  timestamp
}) => {
  let targetChildId = childId;
  if (user && user.role === 'child') {
    targetChildId = user.childId || user.id;
  }

  if (!targetChildId) {
    throw new Error('childId is required.');
  }

  // Strict GPS Coordinates Validation
  const latNum = Number(latitude);
  const lngNum = Number(longitude);
  const accNum = Number(accuracy ?? 0);

  if (
    latitude === undefined ||
    longitude === undefined ||
    isNaN(latNum) ||
    isNaN(lngNum) ||
    latNum < -90 ||
    latNum > 90 ||
    lngNum < -180 ||
    lngNum > 180 ||
    accNum < 0
  ) {
    throw new Error('Invalid GPS coordinates or accuracy value.');
  }

  // Verify targetChildId belongs to tenant (match either ChildProfile._id or Child User._id)
  let childProfile = null;
  if (mongoose.Types.ObjectId.isValid(targetChildId)) {
    childProfile = await ChildProfile.findOne({
      tenantId,
      $or: [
        { _id: targetChildId },
        { userId: targetChildId }
      ]
    });
  }

  if (!childProfile && user && user.id && mongoose.Types.ObjectId.isValid(user.id)) {
    childProfile = await ChildProfile.findOne({
      tenantId,
      userId: user.id
    });
  }

  if (!childProfile) {
    throw new Error('Associated child profile not found.');
  }

  targetChildId = childProfile._id;

  const recordTimestamp = timestamp ? new Date(timestamp) : new Date();

  // 1. Resolve Plan Retention & Daily Quota Limits
  const { retentionDays, maxDailyUpdates } = await getLocationPlanPolicy(tenantId);
  const expiresAt = new Date(recordTimestamp.getTime() + retentionDays * 24 * 60 * 60 * 1000);

  // 2. Fetch latest location record to evaluate stationary state and quota
  const lastRecord = await LocationRecord.findOne({
    tenantId,
    childId: childProfile._id
  }).sort({ timestamp: -1 });

  let record;
  let isStationary = false;
  let isQuotaReached = false;

  if (lastRecord) {
    const distanceMoved = getDistanceInMeters(
      latNum,
      lngNum,
      lastRecord.latitude,
      lastRecord.longitude
    );
    const timeSinceLastMs = recordTimestamp.getTime() - new Date(lastRecord.timestamp).getTime();

    // Stationary optimization: If moved < 15 meters and last update was less than 5 minutes ago,
    // update timestamp in place without inserting a redundant DB document (saves ~80% DB writes)
    if (distanceMoved < 15 && timeSinceLastMs < 5 * 60 * 1000) {
      lastRecord.timestamp = recordTimestamp;
      lastRecord.accuracy = accNum;
      lastRecord.speed = Number(speed ?? 0);
      lastRecord.altitude = Number(altitude ?? 0);
      lastRecord.heading = Number(heading ?? 0);
      lastRecord.expiresAt = expiresAt;
      record = await lastRecord.save();
      isStationary = true;
    }
  }

  // 3. Daily Quota Check (Prevents free tier DB storage explosion)
  if (!record) {
    const startOfDay = new Date();
    startOfDay.setHours(0, 0, 0, 0);

    const todayUpdatesCount = await LocationRecord.countDocuments({
      tenantId,
      childId: childProfile._id,
      timestamp: { $gte: startOfDay }
    });

    if (todayUpdatesCount >= maxDailyUpdates && lastRecord) {
      lastRecord.latitude = latNum;
      lastRecord.longitude = lngNum;
      lastRecord.accuracy = accNum;
      lastRecord.speed = Number(speed ?? 0);
      lastRecord.altitude = Number(altitude ?? 0);
      lastRecord.heading = Number(heading ?? 0);
      lastRecord.timestamp = recordTimestamp;
      lastRecord.expiresAt = expiresAt;
      record = await lastRecord.save();
      isQuotaReached = true;
    } else {
      record = await LocationRecord.create({
        tenantId,
        childId: childProfile._id,
        latitude: latNum,
        longitude: lngNum,
        accuracy: accNum,
        speed: Number(speed ?? 0),
        altitude: Number(altitude ?? 0),
        heading: Number(heading ?? 0),
        timestamp: recordTimestamp,
        expiresAt
      });
    }
  }

  // 4. Update Device status and battery if provided
  let deviceUpdated = null;
  if (batteryLevel !== undefined && batteryLevel !== null) {
    const parsedBattery = parseInt(batteryLevel, 10);
    deviceUpdated = await Device.findOneAndUpdate(
      { tenantId, childId: childProfile._id },
      {
        batteryLevel: parsedBattery,
        lastSeen: new Date(),
        isOnline: true
      },
      { new: true }
    );

    // Low battery alert check
    if (parsedBattery <= 15) {
      const existingAlert = await Alert.findOne({
        tenantId,
        childId: childProfile._id,
        type: 'low_battery',
        createdAt: { $gt: new Date(Date.now() - 3600000) } // past 1 hour
      });

      if (!existingAlert) {
        await Alert.create({
          tenantId,
          childId: childProfile._id,
          type: 'low_battery',
          title: 'Low Battery Alert',
          message: `${childProfile.name}'s device battery is critically low (${parsedBattery}%).`,
          severity: 'medium'
        });
      }
    }
  }

  // 5. Evaluate active geofences for this child
  const geofences = await Geofence.find({
    tenantId,
    isActive: true
  });

  const generatedAlerts = [];
  const geofenceEvents = [];

  for (const geofence of geofences) {
    const distance = getDistanceInMeters(
      latNum,
      lngNum,
      geofence.latitude,
      geofence.longitude
    );

    const isInside = distance <= geofence.radius;

    const lastAlert = await Alert.findOne({
      tenantId,
      childId: childProfile._id,
      type: { $in: ['geofence_entered', 'geofence_exited'] },
      title: { $regex: geofence.name, $options: 'i' }
    }).sort({ createdAt: -1 });

    if (isInside && (!lastAlert || lastAlert.type === 'geofence_exited')) {
      const alert = await Alert.create({
        tenantId,
        childId: childProfile._id,
        type: 'geofence_entered',
        title: `Entered Safe Zone: ${geofence.name}`,
        message: `${childProfile.name} entered safe zone "${geofence.name}".`,
        severity: 'info'
      });
      generatedAlerts.push(alert);
      geofenceEvents.push({
        type: 'geofence:entered',
        geofence,
        alert
      });
    } else if (!isInside && lastAlert && lastAlert.type === 'geofence_entered') {
      const alert = await Alert.create({
        tenantId,
        childId: childProfile._id,
        type: 'geofence_exited',
        title: `Exited Safe Zone: ${geofence.name}`,
        message: `${childProfile.name} left safe zone "${geofence.name}".`,
        severity: 'high'
      });
      generatedAlerts.push(alert);
      geofenceEvents.push({
        type: 'geofence:exited',
        geofence,
        alert
      });
    }
  }

  return {
    record,
    childProfile,
    isStationary,
    isQuotaReached,
    generatedAlerts,
    geofenceEvents,
    device: deviceUpdated
  };
};

module.exports = {
  processLocationUpdate
};
