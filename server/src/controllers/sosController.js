const SOSEvent = require('../models/SOSEvent');
const Alert = require('../models/Alert');
const LocationRecord = require('../models/LocationRecord');
const ChildProfile = require('../models/ChildProfile');
const { emitToParents, emitToFamily, isParentConnected } = require('../services/socketService');
const fcmService = require('../services/fcmService');

exports.createSOSEvent = async (req, res) => {
  try {
    const { childId, latitude, longitude } = req.body;
    const targetChildId = childId || (req.user ? req.user.childId || req.user.id : null);

    if (!targetChildId) {
      return res.status(400).json({ success: false, message: 'childId is required.' });
    }

    // Resolve child profile
    const childProfile = await ChildProfile.findOne({
      _id: targetChildId,
      tenantId: req.tenantId
    });

    const childName = childProfile ? childProfile.name : 'Child';

    // Anti-duplicate protection: check if active SOS created within last 20 seconds
    const recentActive = await SOSEvent.findOne({
      tenantId: req.tenantId,
      childId: targetChildId,
      status: 'active',
      timestamp: { $gt: new Date(Date.now() - 20000) }
    }).sort({ timestamp: -1 });

    if (recentActive) {
      return res.status(200).json({
        success: true,
        message: 'Active SOS already reported recently. Duplicate ignored.',
        sosEvent: recentActive
      });
    }

    let lat = latitude;
    let lng = longitude;

    // Fallback to latest known location if not provided
    if (lat === undefined || lng === undefined) {
      const latestLoc = await LocationRecord.findOne({
        tenantId: req.tenantId,
        childId: targetChildId
      }).sort({ timestamp: -1 });

      if (latestLoc) {
        lat = latestLoc.latitude;
        lng = latestLoc.longitude;
      } else {
        lat = 0;
        lng = 0;
      }
    }

    const sosEvent = await SOSEvent.create({
      tenantId: req.tenantId,
      childId: targetChildId,
      latitude: Number(lat),
      longitude: Number(lng),
      timestamp: new Date(),
      status: 'active'
    });

    // Create high priority critical Alert for Parent
    const alert = await Alert.create({
      tenantId: req.tenantId,
      childId: targetChildId,
      type: 'sos',
      title: '🚨 EMERGENCY SOS TRIGGERED!',
      message: `Emergency distress signal triggered by ${childName}! Location: (${Number(lat).toFixed(4)}, ${Number(lng).toFixed(4)})`,
      severity: 'critical'
    });

    const sosPayload = {
      success: true,
      sosEvent,
      alert,
      childName
    };

    // Real-time broadcast to connected parents
    emitToParents(req.tenantId, 'sos:received', sosPayload);
    emitToParents(req.tenantId, 'alert:new', alert);

    // If parents are offline or disconnected, send FCM Push Notification
    if (!isParentConnected(req.tenantId)) {
      await fcmService.sendSOSPush(req.tenantId, childName, {
        latitude: lat,
        longitude: lng
      });
    }

    return res.status(201).json({
      success: true,
      message: 'SOS distress signal transmitted to parent!',
      sosEvent,
      alert
    });
  } catch (error) {
    return res.status(500).json({
      success: false,
      message: 'Failed to transmit SOS signal.',
      error: error.message
    });
  }
};

exports.getSOSEvents = async (req, res) => {
  try {
    const { childId } = req.params;

    const events = await SOSEvent.find({
      tenantId: req.tenantId,
      childId
    }).sort({ timestamp: -1 });

    return res.status(200).json({
      success: true,
      count: events.length,
      events
    });
  } catch (error) {
    return res.status(500).json({
      success: false,
      message: 'Failed to fetch SOS events.',
      error: error.message
    });
  }
};

exports.acknowledgeSOSEvent = async (req, res) => {
  try {
    const { id } = req.params;

    const event = await SOSEvent.findOneAndUpdate(
      { _id: id, tenantId: req.tenantId },
      { status: 'acknowledged' },
      { new: true }
    );

    if (!event) {
      return res.status(404).json({ success: false, message: 'SOS event not found.' });
    }

    emitToFamily(req.tenantId, 'sos:acknowledged', {
      sosId: event._id,
      childId: event.childId,
      status: 'acknowledged',
      acknowledgedBy: req.user ? req.user.name : 'Parent',
      timestamp: new Date()
    });

    return res.status(200).json({
      success: true,
      message: 'SOS event marked as acknowledged.',
      event
    });
  } catch (error) {
    return res.status(500).json({
      success: false,
      message: 'Failed to acknowledge SOS event.',
      error: error.message
    });
  }
};

exports.resolveSOSEvent = async (req, res) => {
  try {
    const { id } = req.params;

    const event = await SOSEvent.findOneAndUpdate(
      { _id: id, tenantId: req.tenantId },
      { status: 'resolved' },
      { new: true }
    );

    if (!event) {
      return res.status(404).json({ success: false, message: 'SOS event not found.' });
    }

    emitToFamily(req.tenantId, 'sos:resolved', {
      sosId: event._id,
      childId: event.childId,
      status: 'resolved',
      resolvedBy: req.user ? req.user.name : 'Parent',
      timestamp: new Date()
    });

    return res.status(200).json({
      success: true,
      message: 'SOS event marked as resolved.',
      event
    });
  } catch (error) {
    return res.status(500).json({
      success: false,
      message: 'Failed to resolve SOS event.',
      error: error.message
    });
  }
};
