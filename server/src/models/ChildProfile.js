const mongoose = require('mongoose');

const ChildProfileSchema = new mongoose.Schema(
  {
    tenantId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Tenant',
      required: true,
      index: true
    },
    userId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'User',
      index: true
    },
    parentId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'User',
      required: true,
      index: true
    },
    name: {
      type: String,
      required: true,
      trim: true
    },
    dateOfBirth: {
      type: Date
    },
    deviceId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Device'
    },
    profileStatus: {
      type: String,
      enum: ['unpaired', 'paired', 'disabled'],
      default: 'unpaired'
    },
    blockedApps: [
      {
        packageName: {
          type: String,
          required: true
        },
        appName: {
          type: String,
          required: true
        },
        blockedAt: {
          type: Date,
          default: Date.now
        }
      }
    ],
    signOutAuthorization: {
      status: {
        type: String,
        enum: ['none', 'pending', 'approved'],
        default: 'none'
      },
      approvalCode: {
        type: String,
        default: null
      },
      codeExpiresAt: {
        type: Date,
        default: null
      },
      requestedAt: {
        type: Date,
        default: null
      },
      approvedAt: {
        type: Date,
        default: null
      },
      approvedBy: {
        type: mongoose.Schema.Types.ObjectId,
        ref: 'User',
        default: null
      }
    }
  },
  { timestamps: true }
);

module.exports = mongoose.model('ChildProfile', ChildProfileSchema);
