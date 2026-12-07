const request = require('supertest');
const mongoose = require('mongoose');
const app = require('../src/app');
const User = require('../src/models/User');
const Tenant = require('../src/models/Tenant');
const ChildProfile = require('../src/models/ChildProfile');
const Device = require('../src/models/Device');
const PairingCode = require('../src/models/PairingCode');
const Alert = require('../src/models/Alert');

describe('GuardianX Child Sign-Out Protection & Anti-Tamper Tests', () => {
  const uniqueSuffix = Date.now();
  const parentAEmail = `parent.prot.a.${uniqueSuffix}@example.com`;
  const parentBEmail = `parent.prot.b.${uniqueSuffix}@example.com`;
  const parentAPassword = 'ParentStrongPassword123!';

  let parentAToken;
  let parentBToken;
  let tenantAId;
  let tenantBId;
  let childId;
  let childToken;
  let generatedApprovalCode;

  beforeAll(async () => {
    const uri = process.env.MONGODB_URI || 'mongodb://localhost:27017/guardianx_test';
    if (mongoose.connection.readyState === 0) {
      await mongoose.connect(uri);
    }

    // Register Parent A
    const regA = await request(app).post('/api/auth/register').send({
      name: 'Parent Protect A',
      email: parentAEmail,
      password: parentAPassword,
      familyName: 'Protect Family A'
    });
    expect(regA.statusCode).toBe(201);
    parentAToken = regA.body.tokens.accessToken;
    tenantAId = regA.body.tenant.id;

    // Register Parent B (different tenant for isolation check)
    const regB = await request(app).post('/api/auth/register').send({
      name: 'Parent Protect B',
      email: parentBEmail,
      password: 'OtherPassword123!',
      familyName: 'Protect Family B'
    });
    expect(regB.statusCode).toBe(201);
    parentBToken = regB.body.tokens.accessToken;
    tenantBId = regB.body.tenant.id;

    // Add child in Family A
    const childRes = await request(app)
      .post('/api/children')
      .set('Authorization', `Bearer ${parentAToken}`)
      .send({ name: 'Protected Child' });
    expect(childRes.statusCode).toBe(201);
    childId = childRes.body.child._id;

    // Create pairing code and pair child device
    const codeRes = await request(app)
      .post('/api/pairing/create')
      .set('Authorization', `Bearer ${parentAToken}`)
      .send({ childId });
    expect(codeRes.statusCode).toBe(201);

    const joinRes = await request(app).post('/api/pairing/join').send({
      code: codeRes.body.pairingCode.code,
      deviceName: 'Child Android Phone',
      platform: 'android',
      deviceIdentifier: `android-prot-${uniqueSuffix}`,
      batteryLevel: 88
    });
    expect(joinRes.statusCode).toBe(200);
    childToken = joinRes.body.tokens.accessToken;
  });

  afterAll(async () => {
    try {
      const tenantIds = [tenantAId, tenantBId].filter(Boolean);
      if (tenantIds.length > 0) {
        await Alert.deleteMany({ tenantId: { $in: tenantIds } });
        await Device.deleteMany({ tenantId: { $in: tenantIds } });
        await PairingCode.deleteMany({ tenantId: { $in: tenantIds } });
        await ChildProfile.deleteMany({ tenantId: { $in: tenantIds } });
        await User.deleteMany({ tenantId: { $in: tenantIds } });
        await Tenant.deleteMany({ _id: { $in: tenantIds } });
      }
    } catch (_) {}
    await mongoose.disconnect();
  });

  test('1. Child cannot call POST /api/auth/logout directly (403 Forbidden)', async () => {
    const res = await request(app)
      .post('/api/auth/logout')
      .set('Authorization', `Bearer ${childToken}`);

    expect(res.statusCode).toBe(403);
    expect(res.body.success).toBe(false);
  });

  test('2. Child sign-out authorization with wrong parent password fails (403) and alerts parent', async () => {
    const res = await request(app)
      .post('/api/auth/child-logout/authorize')
      .set('Authorization', `Bearer ${childToken}`)
      .send({ parentPassword: 'WrongPassword!' });

    expect(res.statusCode).toBe(403);
    expect(res.body.authorized).toBe(false);

    const deniedAlert = await Alert.findOne({
      tenantId: tenantAId,
      childId,
      type: 'signout_denied'
    });
    expect(deniedAlert).not.toBeNull();
    expect(deniedAlert.severity).toBe('high');
  });

  test('3. Child can request parent sign-out permission, creating a high-priority alert', async () => {
    const res = await request(app)
      .post('/api/auth/child-logout/request')
      .set('Authorization', `Bearer ${childToken}`);

    expect(res.statusCode).toBe(200);
    expect(res.body.status).toBe('pending');

    const reqAlert = await Alert.findOne({
      tenantId: tenantAId,
      childId,
      type: 'signout_request'
    });
    expect(reqAlert).not.toBeNull();
  });

  test('4. Multi-tenant isolation: Parent B cannot approve Family A child sign-out (404)', async () => {
    const res = await request(app)
      .post('/api/auth/child-logout/approve')
      .set('Authorization', `Bearer ${parentBToken}`)
      .send({ childId, approve: true });

    expect(res.statusCode).toBe(404);
  });

  test('5. Parent A approves child sign-out and receives a 6-digit one-time code', async () => {
    const res = await request(app)
      .post('/api/auth/child-logout/approve')
      .set('Authorization', `Bearer ${parentAToken}`)
      .send({ childId, approve: true });

    expect(res.statusCode).toBe(200);
    expect(res.body.approved).toBe(true);
    expect(res.body.approvalCode).toMatch(/^\d{6}$/);
    generatedApprovalCode = res.body.approvalCode;
  });

  test('6. Child authorizes sign-out with valid approval code (single-use enforced)', async () => {
    const first = await request(app)
      .post('/api/auth/child-logout/authorize')
      .set('Authorization', `Bearer ${childToken}`)
      .send({ approvalCode: generatedApprovalCode });

    expect(first.statusCode).toBe(200);
    expect(first.body.authorized).toBe(true);
    expect(first.body.method).toBe('approval_code');

    // Reusing the same approval code must fail
    const second = await request(app)
      .post('/api/auth/child-logout/authorize')
      .set('Authorization', `Bearer ${childToken}`)
      .send({ approvalCode: generatedApprovalCode });

    expect(second.statusCode).toBe(403);
    expect(second.body.authorized).toBe(false);
  });

  test('7. Child authorizes sign-out directly with valid Parent Password', async () => {
    const res = await request(app)
      .post('/api/auth/child-logout/authorize')
      .set('Authorization', `Bearer ${childToken}`)
      .send({ parentPassword: parentAPassword });

    expect(res.statusCode).toBe(200);
    expect(res.body.authorized).toBe(true);
    expect(res.body.method).toBe('parent_password');
  });

  test('8. Parent maintenance verification rejects invalid password and accepts valid password', async () => {
    const bad = await request(app)
      .post('/api/auth/parent-verify')
      .set('Authorization', `Bearer ${childToken}`)
      .send({ parentPassword: 'NotThePassword' });

    expect(bad.statusCode).toBe(403);
    expect(bad.body.verified).toBe(false);

    const good = await request(app)
      .post('/api/auth/parent-verify')
      .set('Authorization', `Bearer ${childToken}`)
      .send({ parentPassword: parentAPassword });

    expect(good.statusCode).toBe(200);
    expect(good.body.verified).toBe(true);
    expect(good.body.maintenanceDurationSeconds).toBe(300);
  });

  test('9. Anti-force-stop tamper endpoint logs critical alert and deduplicates rapid repeats', async () => {
    // Clear previous tamper alerts created in test 8
    await Alert.deleteMany({ tenantId: tenantAId, childId, type: 'tamper_attempt' });

    const first = await request(app)
      .post('/api/alerts/tamper')
      .set('Authorization', `Bearer ${childToken}`)
      .send({
        reason: 'Attempted to access Force Stop for GuardianX in System Settings',
        targetPackage: 'com.android.settings'
      });

    expect(first.statusCode).toBe(201);
    expect(first.body.alert.type).toBe('tamper_attempt');
    expect(first.body.alert.severity).toBe('critical');

    const second = await request(app)
      .post('/api/alerts/tamper')
      .set('Authorization', `Bearer ${childToken}`)
      .send({
        reason: 'Attempted to access Force Stop for GuardianX in System Settings',
        targetPackage: 'com.android.settings'
      });

    expect(second.statusCode).toBe(200);
    expect(second.body.deduplicated).toBe(true);
  });
});
