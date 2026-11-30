const mongoose = require('mongoose');

jest.mock('../src/services/socketService', () => ({
  emitToParents: jest.fn(),
  emitToChild: jest.fn(),
  emitToFamily: jest.fn(),
  isParentConnected: jest.fn(() => true),
}));

jest.mock('../src/models/ChildProfile');
jest.mock('../src/models/AppUsage');
jest.mock('../src/models/ScreenTime');
jest.mock('../src/models/Alert');

const ChildProfile = require('../src/models/ChildProfile');
const AppUsage = require('../src/models/AppUsage');
const Alert = require('../src/models/Alert');
const { emitToParents, emitToChild } = require('../src/services/socketService');
const usageController = require('../src/controllers/usageController');

describe('UsageController Real-Time Socket Emissions (MVP)', () => {
  beforeEach(() => {
    jest.clearAllMocks();
  });

  test('toggleBlockApp emits usage:blocked-apps-updated to child & parents and alert:new to parents', async () => {
    const childId = new mongoose.Types.ObjectId().toString();
    const userId = new mongoose.Types.ObjectId().toString();
    const tenantId = new mongoose.Types.ObjectId().toString();

    const mockProfile = {
      _id: childId,
      userId,
      name: 'Zain',
      blockedApps: [],
      save: jest.fn().mockResolvedValue(true),
    };

    ChildProfile.findOne.mockResolvedValue(mockProfile);
    AppUsage.updateMany.mockResolvedValue({ modifiedCount: 1 });
    const mockAlert = { _id: 'alert1', type: 'app_blocked', title: 'App Blocked by Parent' };
    Alert.create.mockResolvedValue(mockAlert);

    const req = {
      tenantId,
      body: {
        childId,
        packageName: 'com.zhiliaoapp.musically',
        appName: 'TikTok',
        isBlocked: true,
      },
    };
    const res = {
      status: jest.fn().mockReturnThis(),
      json: jest.fn(),
    };

    await usageController.toggleBlockApp(req, res);

    expect(res.status).toHaveBeenCalledWith(200);
    expect(emitToParents).toHaveBeenCalledWith(tenantId, 'alert:new', mockAlert);
    expect(emitToChild).toHaveBeenCalledWith(
      childId,
      'usage:blocked-apps-updated',
      expect.objectContaining({
        childId,
        packageName: 'com.zhiliaoapp.musically',
        appName: 'TikTok',
        isBlocked: true,
      })
    );
    expect(emitToChild).toHaveBeenCalledWith(
      userId,
      'usage:blocked-apps-updated',
      expect.objectContaining({ packageName: 'com.zhiliaoapp.musically', isBlocked: true })
    );
    expect(emitToParents).toHaveBeenCalledWith(
      tenantId,
      'usage:blocked-apps-updated',
      expect.objectContaining({ packageName: 'com.zhiliaoapp.musically', isBlocked: true })
    );
  });
});
