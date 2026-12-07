const bcrypt = require('bcryptjs');
const crypto = require('crypto');
const jwt = require('jsonwebtoken');
const User = require('../models/User');
const Tenant = require('../models/Tenant');
const ChildProfile = require('../models/ChildProfile');
const Alert = require('../models/Alert');
const { emitToParents, emitToChild } = require('../services/socketService');
const { sendToParents } = require('../services/fcmService');

const resolveChildProfile = async (tenantId, userId) => {
  return ChildProfile.findOne({
    tenantId,
    $or: [{ _id: userId }, { userId }]
  });
};

const verifyTenantParentPassword = async (tenantId, parentPassword) => {
  if (!parentPassword || typeof parentPassword !== 'string') return null;
  const parents = await User.find({
    tenantId,
    role: 'parent',
    isActive: true
  });
  for (const parent of parents) {
    if (parent.passwordHash && (await bcrypt.compare(parentPassword, parent.passwordHash))) {
      return parent;
    }
  }
  return null;
};

const generateTokens = (user) => {
  const payload = {
    id: user._id,
    tenantId: user.tenantId,
    role: user.role,
    email: user.email,
    name: user.name
  };

  const accessToken = jwt.sign(
    payload,
    process.env.JWT_SECRET || 'guardianx_super_secret_jwt_access_key_2026',
    { expiresIn: process.env.JWT_EXPIRES_IN || '1d' }
  );

  const refreshToken = jwt.sign(
    payload,
    process.env.JWT_REFRESH_SECRET || 'guardianx_super_secret_jwt_refresh_key_2026',
    { expiresIn: process.env.JWT_REFRESH_EXPIRES_IN || '7d' }
  );

  return { accessToken, refreshToken };
};

// POST /api/auth/register (Parent registration creates new Tenant)
exports.register = async (req, res) => {
  try {
    const { name, email, password, familyName } = req.body;

    if (!name || !email || !password) {
      return res.status(400).json({
        success: false,
        message: 'Name, email, and password are required.'
      });
    }

    const existingUser = await User.findOne({ email: email.toLowerCase() });
    if (existingUser) {
      return res.status(400).json({
        success: false,
        message: 'User with this email already exists.'
      });
    }

    // 1. Create Tenant (Family)
    const Subscription = require('../models/Subscription');
    const Plan = require('../models/Plan');

    const defaultPlan = await Plan.findOne({ slug: 'free' });

    const tenant = await Tenant.create({
      name: familyName || `${name}'s Family`,
      plan: 'FREE',
      planId: defaultPlan ? defaultPlan._id : null,
      childrenLimit: defaultPlan?.limits?.maxChildren || 1
    });

    // 2. Hash Password
    const salt = await bcrypt.genSalt(10);
    const passwordHash = await bcrypt.hash(password, salt);

    // 3. Create Parent User (STRICTLY role: 'parent')
    const user = await User.create({
      tenantId: tenant._id,
      role: 'parent',
      name,
      email: email.toLowerCase(),
      passwordHash
    });

    // 4. Set Tenant ownerId & Subscription
    tenant.ownerId = user._id;

    if (defaultPlan) {
      const subscription = await Subscription.create({
        tenantId: tenant._id,
        parentId: user._id,
        planId: defaultPlan._id,
        status: 'active',
        startDate: new Date()
      });
      tenant.subscriptionId = subscription._id;
    }
    await tenant.save();

    const { accessToken, refreshToken } = generateTokens(user);

    return res.status(201).json({
      success: true,
      message: 'Parent registered successfully.',
      tokens: { accessToken, refreshToken },
      user: {
        id: user._id,
        tenantId: user.tenantId,
        role: user.role,
        name: user.name,
        email: user.email
      },
      tenant: {
        id: tenant._id,
        name: tenant.name,
        plan: tenant.plan,
        childrenLimit: tenant.childrenLimit
      }
    });
  } catch (error) {
    return res.status(500).json({
      success: false,
      message: 'Registration failed.',
      error: error.message
    });
  }
};

// POST /api/auth/login
exports.login = async (req, res) => {
  try {
    const { email, password } = req.body;

    if (!email || !password) {
      return res.status(400).json({
        success: false,
        message: 'Email and password are required.'
      });
    }

    const user = await User.findOne({ email: email.toLowerCase() });
    if (!user) {
      return res.status(401).json({
        success: false,
        message: 'Invalid credentials.'
      });
    }

    const isMatch = await bcrypt.compare(password, user.passwordHash);
    if (!isMatch) {
      return res.status(401).json({
        success: false,
        message: 'Invalid credentials.'
      });
    }

    if (!user.isActive) {
      return res.status(403).json({
        success: false,
        message: 'Account is deactivated.'
      });
    }

    const tenant = await Tenant.findById(user.tenantId);

    const { accessToken, refreshToken } = generateTokens(user);

    return res.status(200).json({
      success: true,
      message: 'Login successful.',
      tokens: { accessToken, refreshToken },
      user: {
        id: user._id,
        tenantId: user.tenantId,
        role: user.role,
        name: user.name,
        email: user.email,
        avatar: user.avatar
      },
      tenant: tenant
        ? {
            id: tenant._id,
            name: tenant.name,
            plan: tenant.plan,
            childrenLimit: tenant.childrenLimit
          }
        : null
    });
  } catch (error) {
    return res.status(500).json({
      success: false,
      message: 'Login failed.',
      error: error.message
    });
  }
};

// POST /api/auth/refresh
exports.refresh = async (req, res) => {
  try {
    const { refreshToken } = req.body;
    if (!refreshToken) {
      return res.status(400).json({
        success: false,
        message: 'Refresh token is required.'
      });
    }

    const decoded = jwt.verify(
      refreshToken,
      process.env.JWT_REFRESH_SECRET || 'guardianx_super_secret_jwt_refresh_key_2026'
    );

    const user = await User.findById(decoded.id);
    if (!user || !user.isActive) {
      return res.status(401).json({
        success: false,
        message: 'Invalid token or inactive user.'
      });
    }

    const tokens = generateTokens(user);

    return res.status(200).json({
      success: true,
      tokens
    });
  } catch (error) {
    return res.status(401).json({
      success: false,
      message: 'Invalid or expired refresh token.'
    });
  }
};

// POST /api/auth/logout
exports.logout = async (req, res) => {
  try {
    const authHeader = req.headers.authorization;
    if (authHeader && authHeader.startsWith('Bearer ')) {
      const token = authHeader.split(' ')[1];
      try {
        const decoded = jwt.verify(
          token,
          process.env.JWT_SECRET || 'guardianx_super_secret_jwt_access_key_2026'
        );
        if (decoded && decoded.role === 'child') {
          return res.status(403).json({
            success: false,
            message: 'Child accounts cannot sign out without parent authorization.'
          });
        }
      } catch (_) {
        // Ignore expired/invalid token on logout
      }
    }

    return res.status(200).json({
      success: true,
      message: 'Logged out successfully.'
    });
  } catch (error) {
    return res.status(500).json({
      success: false,
      message: 'Logout failed.',
      error: error.message
    });
  }
};

// POST /api/auth/child-logout/request (Child requests parent permission to sign out)
exports.requestChildLogout = async (req, res) => {
  try {
    if (req.user.role !== 'child') {
      return res.status(403).json({
        success: false,
        message: 'Only child accounts can request sign-out approval.'
      });
    }

    const childProfile = await resolveChildProfile(req.tenantId, req.user.id);
    if (!childProfile) {
      return res.status(404).json({
        success: false,
        message: 'Child profile not found.'
      });
    }

    childProfile.signOutAuthorization = {
      ...(childProfile.signOutAuthorization?.toObject?.() || {}),
      status: 'pending',
      requestedAt: new Date()
    };
    await childProfile.save();

    const alert = await Alert.create({
      tenantId: req.tenantId,
      childId: childProfile._id,
      type: 'signout_request',
      title: 'Child Sign-Out Requested',
      message: `${childProfile.name} requested permission to sign out / unlink GuardianX from their device.`,
      severity: 'high'
    });

    emitToParents(req.tenantId, 'alert:new', alert);
    sendToParents(req.tenantId, {
      title: 'Child Sign-Out Request',
      body: `${childProfile.name} is asking to sign out of GuardianX. Open Alerts to approve or deny.`,
      data: {
        type: 'signout_request',
        childId: childProfile._id.toString(),
        alertId: alert._id.toString()
      },
      priority: 'high'
    }).catch(() => {});

    return res.status(200).json({
      success: true,
      message: 'Sign-out permission request sent to your parent.',
      status: 'pending'
    });
  } catch (error) {
    return res.status(500).json({
      success: false,
      message: 'Failed to request sign-out approval.',
      error: error.message
    });
  }
};

// POST /api/auth/child-logout/approve (Parent approves or denies child sign-out and issues 10-min code)
exports.approveChildLogout = async (req, res) => {
  try {
    if (req.user.role !== 'parent') {
      return res.status(403).json({
        success: false,
        message: 'Only parents can approve or deny child sign-out requests.'
      });
    }

    const { childId, approve = true } = req.body;
    if (!childId) {
      return res.status(400).json({
        success: false,
        message: 'childId is required.'
      });
    }

    const childProfile = await ChildProfile.findOne({
      _id: childId,
      tenantId: req.tenantId
    });

    if (!childProfile) {
      return res.status(404).json({
        success: false,
        message: 'Child profile not found in your family.'
      });
    }

    if (!approve) {
      childProfile.signOutAuthorization = {
        status: 'none',
        approvalCode: null,
        codeExpiresAt: null,
        requestedAt: null,
        approvedAt: null,
        approvedBy: null
      };
      await childProfile.save();

      const deniedPayload = {
        childId: childProfile._id.toString(),
        approved: false,
        message: 'Your parent denied the sign-out request.',
        updatedAt: new Date()
      };
      emitToChild(childProfile._id.toString(), 'child:signout-denied', deniedPayload);
      if (childProfile.userId && childProfile.userId.toString() !== childProfile._id.toString()) {
        emitToChild(childProfile.userId.toString(), 'child:signout-denied', deniedPayload);
      }

      return res.status(200).json({
        success: true,
        approved: false,
        message: 'Child sign-out request denied.'
      });
    }

    // Generate cryptographically random 6-digit approval code valid for 10 minutes
    const approvalCode = String(crypto.randomInt(100000, 1000000));
    const expiresAt = new Date(Date.now() + 10 * 60 * 1000);

    childProfile.signOutAuthorization = {
      status: 'approved',
      approvalCode,
      codeExpiresAt: expiresAt,
      requestedAt: childProfile.signOutAuthorization?.requestedAt || new Date(),
      approvedAt: new Date(),
      approvedBy: req.user.id
    };
    await childProfile.save();

    const approvedPayload = {
      childId: childProfile._id.toString(),
      approved: true,
      approvalCode,
      expiresAt,
      message: 'Your parent approved signing out of GuardianX.'
    };
    emitToChild(childProfile._id.toString(), 'child:signout-approved', approvedPayload);
    if (childProfile.userId && childProfile.userId.toString() !== childProfile._id.toString()) {
      emitToChild(childProfile.userId.toString(), 'child:signout-approved', approvedPayload);
    }

    return res.status(200).json({
      success: true,
      approved: true,
      approvalCode,
      expiresAt,
      message: 'Sign-out approved. One-time authorization code generated (valid 10 minutes).'
    });
  } catch (error) {
    return res.status(500).json({
      success: false,
      message: 'Failed to process sign-out approval.',
      error: error.message
    });
  }
};

// POST /api/auth/child-logout/authorize (Child verifies parent password OR parent approval code to sign out)
exports.authorizeChildLogout = async (req, res) => {
  try {
    if (req.user.role !== 'child') {
      return res.status(200).json({
        success: true,
        authorized: true,
        message: 'Non-child accounts may sign out directly.'
      });
    }

    const { parentPassword, approvalCode } = req.body || {};
    const childProfile = await resolveChildProfile(req.tenantId, req.user.id);
    if (!childProfile) {
      return res.status(404).json({
        success: false,
        message: 'Child profile not found.'
      });
    }

    let authorized = false;
    let method = null;

    if (parentPassword && typeof parentPassword === 'string' && parentPassword.trim().length > 0) {
      const matchedParent = await verifyTenantParentPassword(req.tenantId, parentPassword);
      if (matchedParent) {
        authorized = true;
        method = 'parent_password';
      }
    }

    if (!authorized && approvalCode && typeof approvalCode === 'string' && approvalCode.trim().length > 0) {
      const authState = childProfile.signOutAuthorization;
      const now = new Date();
      if (
        authState &&
        authState.status === 'approved' &&
        authState.approvalCode &&
        authState.approvalCode === approvalCode.trim() &&
        authState.codeExpiresAt &&
        new Date(authState.codeExpiresAt) > now
      ) {
        authorized = true;
        method = 'approval_code';
      }
    }

    if (!authorized) {
      const deniedAlert = await Alert.create({
        tenantId: req.tenantId,
        childId: childProfile._id,
        type: 'signout_denied',
        title: 'Unauthorized Sign-Out Attempt',
        message: `${childProfile.name} attempted to sign out of GuardianX without valid parent authorization.`,
        severity: 'high'
      });

      emitToParents(req.tenantId, 'alert:new', deniedAlert);
      sendToParents(req.tenantId, {
        title: 'Unauthorized Sign-Out Attempt',
        body: `${childProfile.name} entered invalid credentials trying to sign out of GuardianX.`,
        data: {
          type: 'signout_denied',
          childId: childProfile._id.toString()
        },
        priority: 'high'
      }).catch(() => {});

      return res.status(403).json({
        success: false,
        authorized: false,
        message: 'Parent authorization failed. Valid parent password or approval code is required to sign out.'
      });
    }

    // Consume approval code so it is strictly single-use
    childProfile.signOutAuthorization = {
      status: 'none',
      approvalCode: null,
      codeExpiresAt: null,
      requestedAt: null,
      approvedAt: null,
      approvedBy: null
    };
    await childProfile.save();

    const infoAlert = await Alert.create({
      tenantId: req.tenantId,
      childId: childProfile._id,
      type: 'device_offline',
      title: 'Child Device Signed Out (Authorized)',
      message: `${childProfile.name}'s device was signed out with parent authorization (${method === 'parent_password' ? 'Parent Password' : 'Approval Code'}).`,
      severity: 'info'
    });
    emitToParents(req.tenantId, 'alert:new', infoAlert);

    return res.status(200).json({
      success: true,
      authorized: true,
      method,
      message: 'Parent authorization verified. Child device may now sign out.'
    });
  } catch (error) {
    return res.status(500).json({
      success: false,
      message: 'Failed to authorize child sign-out.',
      error: error.message
    });
  }
};

// POST /api/auth/parent-verify (Verify parent password on child device for temporary Maintenance Unlock)
exports.verifyParentPassword = async (req, res) => {
  try {
    const { parentPassword } = req.body || {};
    if (!parentPassword) {
      return res.status(400).json({
        success: false,
        message: 'parentPassword is required.'
      });
    }

    const matchedParent = await verifyTenantParentPassword(req.tenantId, parentPassword);
    if (!matchedParent) {
      if (req.user.role === 'child') {
        const childProfile = await resolveChildProfile(req.tenantId, req.user.id);
        if (childProfile) {
          const alert = await Alert.create({
            tenantId: req.tenantId,
            childId: childProfile._id,
            type: 'tamper_attempt',
            title: 'Failed Parent Maintenance Unlock',
            message: `${childProfile.name}'s device failed parent password verification for protection settings.`,
            severity: 'high'
          });
          emitToParents(req.tenantId, 'alert:new', alert);
        }
      }

      return res.status(403).json({
        success: false,
        verified: false,
        message: 'Invalid parent password.'
      });
    }

    return res.status(200).json({
      success: true,
      verified: true,
      maintenanceDurationSeconds: 300,
      message: 'Parent identity verified. Maintenance window unlocked for 5 minutes.'
    });
  } catch (error) {
    return res.status(500).json({
      success: false,
      message: 'Parent verification failed.',
      error: error.message
    });
  }
};

// GET /api/auth/me
exports.getProfile = async (req, res) => {
  try {
    const user = await User.findById(req.user.id).select('-passwordHash');
    const tenant = await Tenant.findById(req.tenantId);

    return res.status(200).json({
      success: true,
      user,
      tenant
    });
  } catch (error) {
    return res.status(500).json({
      success: false,
      message: 'Error fetching user profile.',
      error: error.message
    });
  }
};
