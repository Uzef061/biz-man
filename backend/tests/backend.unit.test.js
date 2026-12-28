const request = require('supertest');
const { computeTablesChecksum } = require('../src/utils/checksum');
const {
  validateSyncBatchBody,
  validateSyncOperation,
  validatePullQuery,
} = require('../src/validators/syncValidator');
const { validateBackupPayload } = require('../src/validators/backupValidator');
const { validateProductionConfig } = require('../src/config/env');
const { connectDatabase } = require('../src/config/db');
const { createApp } = require('../src/app');

const mockVerifier = async (token) => {
  if (token === 'valid-a') return { uid: 'uid-a', email: 'a@example.com' };
  if (token === 'expired') {
    const err = new Error('expired');
    err.code = 'auth/id-token-expired';
    throw err;
  }
  const err = new Error('invalid');
  err.code = 'auth/argument-error';
  throw err;
};

describe('BizManager Backend Unit Tests', () => {
  test('computeTablesChecksum is key-order invariant and matches SHA-256 hex', () => {
    const t1 = {
      customers: [{ name: 'Ram', id: 'c1' }],
      business_profiles: [{ name: 'Shop', id: 'b1' }],
    };
    const t2 = {
      business_profiles: [{ id: 'b1', name: 'Shop' }],
      customers: [{ id: 'c1', name: 'Ram' }],
    };
    const h1 = computeTablesChecksum(t1);
    const h2 = computeTablesChecksum(t2);
    expect(h1).toMatch(/^[0-9a-f]{64}$/);
    expect(h1).toBe(h2);
  });

  test('Sync validators reject malformed batches, bad entities & MongoDB operators', () => {
    expect(validateSyncBatchBody({ operations: 'nope' }).valid).toBe(false);
    expect(validateSyncBatchBody({ operations: [] }).valid).toBe(true);

    expect(
      validateSyncOperation({
        id: 'op-1',
        business_id: 'b1',
        entity_type: 'customer',
        entity_id: 'c1',
        operation: 'insert',
        version: 1,
        updated_at: '2026-12-28T10:00:00.000Z',
        payload: { name: 'Ram' },
      }).valid
    ).toBe(true);

    expect(
      validateSyncOperation({
        id: 'op-inj',
        business_id: 'b1',
        entity_type: 'customer',
        entity_id: 'c1',
        operation: 'insert',
        version: 1,
        updated_at: '2026-12-28T10:00:00.000Z',
        payload: { $ne: null },
      }).valid
    ).toBe(false);

    expect(
      validateSyncOperation({
        id: 'op-bad-type',
        business_id: 'b1',
        entity_type: 'unknown_table',
        entity_id: 'c1',
        operation: 'insert',
        version: 1,
        updated_at: '2026-12-28T10:00:00.000Z',
        payload: {},
      }).valid
    ).toBe(false);

    expect(validatePullQuery({}).valid).toBe(false);
    expect(validatePullQuery({ business_id: 'b1', since: '-1' }).valid).toBe(false);
    expect(validatePullQuery({ business_id: 'b1', limit: '999' }).valid).toBe(false);
    expect(validatePullQuery({ business_id: 'b1', since: '5', limit: '100' }).valid).toBe(true);
  });

  test('Backup validator rejects missing business_profiles, count mismatch, and bad checksum', () => {
    const tables = {
      business_profiles: [{ id: 'b1', name: 'Shop', currency: 'NPR' }],
      customers: [{ id: 'c1', name: 'Sita' }],
    };
    const valid = {
      backup_id: 'bk-1',
      business_id: 'b1',
      schema_version: 3,
      created_at: '2026-12-28T10:00:00.000Z',
      business_updated_at: '2026-12-28T10:00:00.000Z',
      record_counts: { business_profiles: 1, customers: 1 },
      checksum: computeTablesChecksum(tables),
      tables,
    };
    expect(validateBackupPayload(valid).valid).toBe(true);
    expect(validateBackupPayload({ ...valid, checksum: 'bad' }).valid).toBe(false);
    expect(
      validateBackupPayload({
        ...valid,
        record_counts: { business_profiles: 1, customers: 99 },
      }).valid
    ).toBe(false);
    expect(
      validateBackupPayload({
        ...valid,
        tables: { customers: [{ id: 'c1' }] },
      }).valid
    ).toBe(false);
  });

  test('Production config rejects missing secrets and forbids in-memory MongoDB fallback', async () => {
    expect(() =>
      validateProductionConfig({
        isProduction: true,
        mongoUri: '',
        firebaseProjectId: '',
        firebaseClientEmail: '',
        firebasePrivateKey: '',
      })
    ).toThrow(/Missing required production environment variables/);

    const prevEnv = process.env.NODE_ENV;
    const prevUri = process.env.MONGODB_URI;
    try {
      process.env.NODE_ENV = 'production';
      process.env.MONGODB_URI = '';
      await expect(connectDatabase({ allowMemoryFallback: true })).rejects.toThrow(
        /Refusing to fall back/i
      );
    } finally {
      process.env.NODE_ENV = prevEnv;
      process.env.MONGODB_URI = prevUri;
    }
  });

  test('Express middleware enforces auth (401), HTTPS in production (403), and Helmet headers', async () => {
    const prevEnv = process.env.NODE_ENV;
    try {
      process.env.NODE_ENV = 'production';
      const app = createApp({ tokenVerifier: mockVerifier, rateLimitMax: 100 });

      const health = await request(app).get('/health');
      expect(health.status).toBe(503); // Disconnected in unit test
      expect(health.headers['x-content-type-options']).toBe('nosniff');

      const httpBlocked = await request(app)
        .post('/sync/batch')
        .set('Authorization', 'Bearer valid-a')
        .send({ operations: [] });
      expect(httpBlocked.status).toBe(403);
      expect(httpBlocked.body.error_code).toBe('HTTPS_REQUIRED');

      const noAuth = await request(app)
        .post('/sync/batch')
        .set('X-Forwarded-Proto', 'https')
        .send({ operations: [] });
      expect(noAuth.status).toBe(401);

      const expired = await request(app)
        .post('/sync/batch')
        .set('X-Forwarded-Proto', 'https')
        .set('Authorization', 'Bearer expired')
        .send({ operations: [] });
      expect(expired.status).toBe(401);
      expect(expired.body.error_code).toBe('TOKEN_EXPIRED');

      const badPayload = await request(app)
        .post('/sync/batch')
        .set('X-Forwarded-Proto', 'https')
        .set('Authorization', 'Bearer valid-a')
        .send({ operations: 'invalid' });
      expect(badPayload.status).toBe(400);
    } finally {
      process.env.NODE_ENV = prevEnv;
    }
  });
});
