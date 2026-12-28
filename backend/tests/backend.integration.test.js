const request = require('supertest');
const mongoose = require('mongoose');
const { connectDatabase, disconnectDatabase } = require('../src/config/db');
const { createApp } = require('../src/app');
const { computeTablesChecksum } = require('../src/utils/checksum');
const Backup = require('../src/models/Backup');
const SyncOperation = require('../src/models/SyncOperation');
const SyncRecord = require('../src/models/SyncRecord');

// Deterministic mock Firebase token verifier (no real Firebase credentials needed)
const TOKENS = {
  'token-user-a': { uid: 'uid-a', email: 'a@example.com' },
  'token-user-b': { uid: 'uid-b', email: 'b@example.com' },
};

const mockVerifier = async (token) => {
  if (token === 'expired-token') {
    const err = new Error('Token expired');
    err.code = 'auth/id-token-expired';
    throw err;
  }
  const user = TOKENS[token];
  if (!user) {
    const err = new Error('Invalid token');
    err.code = 'auth/argument-error';
    throw err;
  }
  return user;
};

describe('BizManager Backend Integration Tests', () => {
  let app;

  beforeAll(async () => {
    process.env.NODE_ENV = 'test';
    await connectDatabase({ uriOverride: '', allowMemoryFallback: true });
    app = createApp({ tokenVerifier: mockVerifier, rateLimitMax: 1000 });
  }, 60000);

  afterEach(async () => {
    if (mongoose.connection.readyState !== 1) return;
    const collections = mongoose.connection.collections;
    for (const key of Object.keys(collections)) {
      await collections[key].deleteMany({});
    }
  });

  afterAll(async () => {
    await disconnectDatabase();
  });

  function makeBackup({ businessId = 'biz-a', backupId = 'bk-1', name = 'Shop A', updatedAt = '2026-12-28T10:00:00.000Z' } = {}) {
    const tables = {
      business_profiles: [{ id: businessId, name, currency: 'NPR', updated_at: updatedAt }],
      customers: [{ id: 'c1', business_id: businessId, name: 'Sita' }],
    };
    return {
      backup_id: backupId,
      business_id: businessId,
      owner_uid: 'spoofed-client-uid', // Server MUST ignore this!
      schema_version: 3,
      app_version: '1.0.0+1',
      created_at: updatedAt,
      business_updated_at: updatedAt,
      record_counts: {
        business_profiles: 1,
        customers: 1,
      },
      checksum: computeTablesChecksum(tables),
      tables,
    };
  }

  test('Health endpoint returns healthy when connected', async () => {
    const res = await request(app).get('/health');
    expect(res.status).toBe(200);
    expect(res.body.status).toBe('healthy');
    expect(res.body.database).toBe('connected');
  });

  test('Rejects unauthorized, invalid, and expired tokens with 401', async () => {
    const noAuth = await request(app).post('/sync/batch').send({ operations: [] });
    expect(noAuth.status).toBe(401);

    const invalid = await request(app)
      .post('/sync/batch')
      .set('Authorization', 'Bearer bad-token')
      .send({ operations: [] });
    expect(invalid.status).toBe(401);

    const expired = await request(app)
      .get('/sync/pull?business_id=biz-a')
      .set('Authorization', 'Bearer expired-token');
    expect(expired.status).toBe(401);
    expect(expired.body.error_code).toBe('TOKEN_EXPIRED');
  });

  test('Batch sync, idempotent duplicate retry & incremental paginated pull', async () => {
    const op1 = {
      id: 'op-1',
      idempotency_key: 'op-1',
      business_id: 'biz-a',
      entity_type: 'customer',
      entity_id: 'cust-1',
      operation: 'insert',
      version: 1,
      updated_at: '2026-12-28T10:00:00.000Z',
      payload: { id: 'cust-1', name: 'Ram' },
    };
    const op2 = {
      id: 'op-2',
      idempotency_key: 'op-2',
      business_id: 'biz-a',
      entity_type: 'sale',
      entity_id: 'sale-1',
      operation: 'insert',
      version: 1,
      updated_at: '2026-12-28T10:01:00.000Z',
      payload: { id: 'sale-1', total_amount: 500 },
    };

    const push1 = await request(app)
      .post('/sync/batch')
      .set('Authorization', 'Bearer token-user-a')
      .send({ device_id: 'phone-1', operations: [op1, op2] });
    expect(push1.status).toBe(200);
    expect(push1.body.synced_ids).toEqual(['op-1', 'op-2']);
    expect(push1.body.errors).toEqual({});

    // Replaying exact same batch creates zero duplicate operations/records
    const pushReplay = await request(app)
      .post('/sync/batch')
      .set('Authorization', 'Bearer token-user-a')
      .send({ device_id: 'phone-1', operations: [op1, op2] });
    expect(pushReplay.status).toBe(200);
    expect(pushReplay.body.synced_ids).toEqual(['op-1', 'op-2']);
    expect(await SyncOperation.countDocuments({ owner_uid: 'uid-a' })).toBe(2);
    expect(await SyncRecord.countDocuments({ owner_uid: 'uid-a' })).toBe(2);

    // Paginated pull from phone-2 returns 1 record per page
    const page1 = await request(app)
      .get('/sync/pull?business_id=biz-a&since=0&exclude_device=phone-2&limit=1')
      .set('Authorization', 'Bearer token-user-a');
    expect(page1.status).toBe(200);
    expect(page1.body.changes).toHaveLength(1);
    expect(page1.body.has_more).toBe(true);
    expect(page1.body.changes[0].entity_id).toBe('cust-1');

    const page2 = await request(app)
      .get(`/sync/pull?business_id=biz-a&since=${page1.body.next_cursor}&exclude_device=phone-2&limit=1`)
      .set('Authorization', 'Bearer token-user-a');
    expect(page2.status).toBe(200);
    expect(page2.body.changes).toHaveLength(1);
    expect(page2.body.has_more).toBe(false);
    expect(page2.body.changes[0].entity_id).toBe('sale-1');

    // Device 1 excludes its own echoed changes
    const ownPull = await request(app)
      .get('/sync/pull?business_id=biz-a&since=0&exclude_device=phone-1')
      .set('Authorization', 'Bearer token-user-a');
    expect(ownPull.body.changes).toHaveLength(0);
  });

  test('Enforces strict cross-account and cross-business data isolation', async () => {
    await request(app)
      .post('/sync/batch')
      .set('Authorization', 'Bearer token-user-a')
      .send({
        device_id: 'dev-a',
        operations: [
          {
            id: 'op-a1',
            business_id: 'biz-shared-attempt',
            entity_type: 'customer',
            entity_id: 'c1',
            operation: 'insert',
            version: 1,
            updated_at: '2026-12-28T10:00:00.000Z',
            payload: { name: 'Secret Customer' },
          },
        ],
      });

    // User B tries to push into User A's business_id -> rejected per-record
    const pushB = await request(app)
      .post('/sync/batch')
      .set('Authorization', 'Bearer token-user-b')
      .send({
        device_id: 'dev-b',
        operations: [
          {
            id: 'op-b-evil',
            business_id: 'biz-shared-attempt',
            entity_type: 'customer',
            entity_id: 'c2',
            operation: 'insert',
            version: 1,
            updated_at: '2026-12-28T10:00:00.000Z',
            payload: { name: 'Attacker' },
          },
        ],
      });
    expect(pushB.body.synced_ids).toEqual([]);
    expect(pushB.body.errors['op-b-evil']).toMatch(/Access denied/i);

    // User B tries to pull User A's business_id -> 403 Forbidden
    const pullB = await request(app)
      .get('/sync/pull?business_id=biz-shared-attempt')
      .set('Authorization', 'Bearer token-user-b');
    expect(pullB.status).toBe(403);
  });

  test('Conflicting financial record is NOT silently overwritten', async () => {
    const first = await request(app)
      .post('/sync/batch')
      .set('Authorization', 'Bearer token-user-a')
      .send({
        device_id: 'phone-1',
        operations: [
          {
            id: 'sale-op-1',
            business_id: 'biz-fin',
            entity_type: 'sale',
            entity_id: 'sale-100',
            operation: 'insert',
            version: 1,
            updated_at: '2026-12-28T10:00:00.000Z',
            payload: { total_amount: 1000, paid_amount: 1000 },
          },
        ],
      });
    expect(first.body.synced_ids).toEqual(['sale-op-1']);

    // Conflicting edit from another device with a different idempotency key
    const conflict = await request(app)
      .post('/sync/batch')
      .set('Authorization', 'Bearer token-user-a')
      .send({
        device_id: 'phone-2',
        operations: [
          {
            id: 'sale-op-2',
            business_id: 'biz-fin',
            entity_type: 'sale',
            entity_id: 'sale-100',
            operation: 'update',
            version: 2,
            updated_at: '2026-12-28T10:05:00.000Z',
            payload: { total_amount: 9999, paid_amount: 0 },
          },
        ],
      });
    expect(conflict.body.synced_ids).toEqual([]);
    expect(conflict.body.errors['sale-op-2']).toMatch(/Conflict/i);

    const saved = await SyncRecord.findOne({ owner_uid: 'uid-a', entity_id: 'sale-100' }).lean();
    expect(saved.payload.total_amount).toBe(1000);
  });

  test('Rejects invalid payloads and MongoDB operator injection', async () => {
    const badBatch = await request(app)
      .post('/sync/batch')
      .set('Authorization', 'Bearer token-user-a')
      .send({ operations: 'not-an-array' });
    expect(badBatch.status).toBe(400);

    const injection = await request(app)
      .post('/sync/batch')
      .set('Authorization', 'Bearer token-user-a')
      .send({
        operations: [
          {
            id: 'op-inj',
            business_id: 'biz-a',
            entity_type: 'customer',
            entity_id: 'c-inj',
            operation: 'insert',
            version: 1,
            updated_at: '2026-12-28T10:00:00.000Z',
            payload: { $gt: '' },
          },
        ],
      });
    expect(injection.body.synced_ids).toEqual([]);
    expect(injection.body.errors['op-inj']).toMatch(/disallowed/i);
  });

  test('Backup upload verifies checksum, ignores spoofed owner_uid, preserves old backup on failure & restores latest', async () => {
    const b1 = makeBackup({ backupId: 'bk-1', name: 'Original Name' });
    const up1 = await request(app)
      .post('/backup')
      .set('Authorization', 'Bearer token-user-a')
      .send(b1);
    expect(up1.status).toBe(201);

    // Owner UID stored MUST be verified token UID, never spoofed body UID
    const stored = await Backup.findOne({ backup_id: 'bk-1' }).lean();
    expect(stored.owner_uid).toBe('uid-a');

    // Tampered checksum rejected, previous backup stays latest
    const bad = makeBackup({ backupId: 'bk-bad', name: 'Tampered' });
    bad.checksum = '0000';
    const badRes = await request(app)
      .post('/backup')
      .set('Authorization', 'Bearer token-user-a')
      .send(bad);
    expect(badRes.status).toBe(400);

    // User B cannot access User A's backup
    const thief = await request(app)
      .get('/backup/latest?business_id=biz-a')
      .set('Authorization', 'Bearer token-user-b');
    expect(thief.status).toBe(403);

    // User A retrieves intact backup
    const fetched = await request(app)
      .get('/backup/latest?business_id=biz-a')
      .set('Authorization', 'Bearer token-user-a');
    expect(fetched.status).toBe(200);
    expect(fetched.body.backup_id).toBe('bk-1');
    expect(fetched.body.checksum).toBe(b1.checksum);
  });

  test('Production mode strictly refuses in-memory MongoDB fallback and plain HTTP', async () => {
    const prevEnv = process.env.NODE_ENV;
    const prevUri = process.env.MONGODB_URI;
    try {
      process.env.NODE_ENV = 'production';
      process.env.MONGODB_URI = '';
      await expect(connectDatabase({ allowMemoryFallback: true })).rejects.toThrow(
        /Refusing to fall back/i
      );

      const prodApp = createApp({ tokenVerifier: mockVerifier });
      const plain = await request(prodApp)
        .get('/sync/pull?business_id=biz-a')
        .set('Authorization', 'Bearer token-user-a');
      expect(plain.status).toBe(403);
      expect(plain.body.error_code).toBe('HTTPS_REQUIRED');

      const secure = await request(prodApp)
        .get('/sync/pull?business_id=biz-a')
        .set('X-Forwarded-Proto', 'https')
        .set('Authorization', 'Bearer token-user-a');
      expect(secure.status).toBe(200);
    } finally {
      process.env.NODE_ENV = prevEnv;
      process.env.MONGODB_URI = prevUri;
    }
  });
});
