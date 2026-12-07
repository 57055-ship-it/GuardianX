const Alert = require('../models/Alert');
const ChildProfile = require('../models/ChildProfile');
const { emitToParents } = require('../services/socketService');
const { sendToParents } = require('../services/fcmService');

exports.getAlerts = async (req, res) => {
  try {
    const { childId, isRead, severity } = req.query;
    const query = { tenantId: req.tenantId };

    if (childId) query.childId = childId;
    if (isRead !== undefined) query.isRead = isRead === 'true';
    if (severity) query.severity = severity;

    const alerts = await Alert.find(query).sort({ createdAt: -1 }).limit(100);
    const unreadCount = await Alert.countDocuments({
      tenantId: req.tenantId,
      ...(childId && { childId }),
      isRead: false
    });

    return res.status(200).json({
      success: true,
      count: alerts.length,
      unreadCount,
      alerts
    });
  } catch (error) {
    return res.status(500).json({
      success: false,
      message: 'Failed to fetch alerts.',
      error: error.message
    });
  }
};

exports.createAlert = async (req, res) => {
  try {
    const { childId, type, title, message, severity } = req.body;

    if (!childId || !type || !title || !message) {
      return res.status(400).json({
        success: false,
        message: 'childId, type, title, and message are required.'
      });
    }

    const alert = await Alert.create({
      tenantId: req.tenantId,
      childId,
      type,
      title,
      message,
      severity: severity || 'info'
    });

    // Real-time broadcast to parents
    emitToParents(req.tenantId, 'alert:new', alert);

    return res.status(201).json({
      success: true,
      message: 'Alert created.',
      alert
    });
  } catch (error) {
    return res.status(500).json({
      success: false,
      message: 'Failed to create alert.',
      error: error.message
    });
  }
};

exports.markAsRead = async (req, res) => {
  try {
    const { id } = req.params;

    const alert = await Alert.findOneAndUpdate(
      { _id: id, tenantId: req.tenantId },
      { isRead: true },
      { new: true }
    );

    if (!alert) {
      return res.status(404).json({ success: false, message: 'Alert not found.' });
    }

    // Real-time broadcast to parents
    emitToParents(req.tenantId, 'alert:updated', alert);

    return res.status(200).json({
      success: true,
      message: 'Alert marked as read.',
      alert
    });
  } catch (error) {
    return res.status(500).json({
      success: false,
      message: 'Failed to update alert.',
      error: error.message
    });
  }
};

// POST /api/alerts/tamper (Report anti-force-stop / uninstall / permission tamper attempt from child device)
exports.reportTamperAttempt = async (req, res) => {
  try {
    const { reason, targetPackage } = req.body || {};
    const sanitizedReason =
      typeof reason === 'string' && reason.trim().length > 0
        ? reason.trim()
        : 'Attempted to force stop, uninstall, or disable GuardianX protection';

    const childProfile = await ChildProfile.findOne({
      tenantId: req.tenantId,
      $or: [{ _id: req.user.id }, { userId: req.user.id }]
    });

    if (!childProfile) {
      return res.status(404).json({
        success: false,
        message: 'Child profile not found.'
      });
    }

    // Deduplicate identical tamper alerts within 30 seconds
    const thirtySecondsAgo = new Date(Date.now() - 30 * 1000);
    const existingRecent = await Alert.findOne({
      tenantId: req.tenantId,
      childId: childProfile._id,
      type: 'tamper_attempt',
      createdAt: { $gte: thirtySecondsAgo }
    });

    if (existingRecent) {
      return res.status(200).json({
        success: true,
        deduplicated: true,
        alert: existingRecent
      });
    }

    const detailSuffix = targetPackage ? ` (${targetPackage})` : '';
    const alert = await Alert.create({
      tenantId: req.tenantId,
      childId: childProfile._id,
      type: 'tamper_attempt',
      title: 'Protection Tamper Attempt Blocked',
      message: `${childProfile.name}'s device blocked a protection bypass attempt: ${sanitizedReason}${detailSuffix}.`,
      severity: 'critical'
    });

    emitToParents(req.tenantId, 'alert:new', alert);
    sendToParents(req.tenantId, {
      title: 'GuardianX Anti-Tamper Alert',
      body: `${childProfile.name} tried to force stop or modify GuardianX protection. Access was blocked.`,
      data: {
        type: 'tamper_attempt',
        childId: childProfile._id.toString(),
        alertId: alert._id.toString()
      },
      priority: 'high'
    }).catch(() => {});

    return res.status(201).json({
      success: true,
      message: 'Tamper alert logged and dispatched to parent.',
      alert
    });
  } catch (error) {
    return res.status(500).json({
      success: false,
      message: 'Failed to record tamper alert.',
      error: error.message
    });
  }
};
