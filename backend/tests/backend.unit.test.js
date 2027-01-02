const dns = require('node:dns');
const mongoose = require('mongoose');
const request = require('supertest');
const { computeTablesChecksum } = require('../src/utils/checksum');
const {
  validateSyncBatchBody,
  validateSyncOperation,
  validatePullQuery,
} = require('../src/validators/syncValidator');
const { validateBackupPayload } = require('../src/validators/backupValidator');
const { validateProductionConfig } = require('../src/config/env');
const {
  configureDnsServers,
  verifySrvResolution,
  DEFAULT_GOOGLE_DNS_SERVERS,
} = require('../src/config/dns');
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

  test('configureDnsServers stays default unless explicitly enabled and validates IPs', () => {
    const spy = jest.spyOn(dns, 'setServers').mockImplementation(() => {});
    try {
      const none = configureDnsServers({ dnsServers: [], useGoogleDns: false });
      expect(none).toEqual({ applied: false, servers: [] });
      expect(spy).not.toHaveBeenCalled();

      const google = configureDnsServers({ dnsServers: [], useGoogleDns: true });
      expect(google).toEqual({ applied: true, servers: DEFAULT_GOOGLE_DNS_SERVERS });
      expect(spy).toHaveBeenCalledWith(['8.8.8.8', '8.8.4.4']);

      spy.mockClear();
      const custom = configureDnsServers({
        dnsServers: [' 8.8.8.8 ', '1.1.1.1'],
        useGoogleDns: true,
      });
      expect(custom).toEqual({ applied: true, servers: ['8.8.8.8', '1.1.1.1'] });
      expect(spy).toHaveBeenCalledWith(['8.8.8.8', '1.1.1.1']);

      spy.mockClear();
      expect(() =>
        configureDnsServers({ dnsServers: ['not-an-ip'], useGoogleDns: false })
      ).toThrow(/Invalid DNS server IP address/);
      expect(spy).not.toHaveBeenCalled();
    } finally {
      spy.mockRestore();
    }
  });

  test('verifySrvResolution checks _mongodb._tcp.<host> for SRV URIs without leaking secrets', async () => {
    const srvSpy = jest
      .spyOn(dns.promises, 'resolveSrv')
      .mockResolvedValue([{ name: 'shard-00.example.mongodb.net', port: 27017 }]);

    try {
      const skipped = await verifySrvResolution('mongodb://localhost:27017/bizmanager');
      expect(skipped).toEqual({ checked: false, reason: 'not-srv' });
      expect(srvSpy).not.toHaveBeenCalled();

      const ok = await verifySrvResolution(
        'mongodb+srv://user:super-secret@cluster0.example.mongodb.net/bizmanager'
      );
      expect(ok).toEqual({
        checked: true,
        recordName: '_mongodb._tcp.cluster0.example.mongodb.net',
        recordCount: 1,
      });
      expect(srvSpy).toHaveBeenCalledWith(
        '_mongodb._tcp.cluster0.example.mongodb.net'
      );

      srvSpy.mockResolvedValueOnce([]);
      await expect(
        verifySrvResolution('mongodb+srv://user:super-secret@empty.example.mongodb.net/db')
      ).rejects.toThrow(/returned no records/);

      try {
        await verifySrvResolution('mongodb+srv://user:super-secret@[bad-host/db');
        throw new Error('Expected invalid URI error');
      } catch (err) {
        expect(err.message).toBe('Invalid MongoDB SRV URI format.');
        expect(err.message).not.toContain('super-secret');
      }
    } finally {
      srvSpy.mockRestore();
    }
  });

  test('connectDatabase configures DNS and verifies SRV strictly before mongoose.connect', async () => {
    const prevGoogleDns = process.env.USE_GOOGLE_DNS;
    const prevDnsServers = process.env.DNS_SERVERS;
    const callOrder = [];

    const dnsSpy = jest.spyOn(dns, 'setServers').mockImplementation((servers) => {
      callOrder.push({ fn: 'dns.setServers', servers });
    });
    const srvSpy = jest.spyOn(dns.promises, 'resolveSrv').mockImplementation(async (name) => {
      callOrder.push({ fn: 'dns.promises.resolveSrv', name });
      return [{ name: 'shard-00.placeholder.invalid', port: 27017 }];
    });
    const connectSpy = jest.spyOn(mongoose, 'connect').mockImplementation(async (_uri, opts) => {
      callOrder.push({ fn: 'mongoose.connect', opts });
      return mongoose;
    });

    try {
      process.env.USE_GOOGLE_DNS = 'true';
      process.env.DNS_SERVERS = '8.8.8.8';

      await connectDatabase({
        uriOverride: 'mongodb+srv://placeholder.invalid/bizmanager',
        allowMemoryFallback: false,
      });

      expect(callOrder.map((c) => c.fn)).toEqual([
        'dns.setServers',
        'dns.promises.resolveSrv',
        'mongoose.connect',
      ]);
      expect(callOrder[0].servers).toEqual(['8.8.8.8']);
      expect(callOrder[1].name).toBe('_mongodb._tcp.placeholder.invalid');
      expect(callOrder[2].opts).toEqual({ serverSelectionTimeoutMS: 10000 });
    } finally {
      dnsSpy.mockRestore();
      srvSpy.mockRestore();
      connectSpy.mockRestore();
      if (prevGoogleDns === undefined) delete process.env.USE_GOOGLE_DNS;
      else process.env.USE_GOOGLE_DNS = prevGoogleDns;
      if (prevDnsServers === undefined) delete process.env.DNS_SERVERS;
      else process.env.DNS_SERVERS = prevDnsServers;
    }
  });

  test('server.js configures node:dns before importing Mongoose or db/app modules', () => {
    const prevDnsServers = process.env.DNS_SERVERS;
    const prevGoogleDns = process.env.USE_GOOGLE_DNS;
    const loadOrder = [];

    try {
      process.env.DNS_SERVERS = '8.8.8.8';
      process.env.USE_GOOGLE_DNS = 'false';

      jest.isolateModules(() => {
        jest.doMock('node:dns', () => ({
          setServers: (servers) => loadOrder.push({ step: 'dns.setServers', servers }),
          promises: { resolveSrv: jest.fn() },
        }));
        jest.doMock('../src/config/db', () => {
          loadOrder.push({ step: 'require:db' });
          return { connectDatabase: jest.fn(), disconnectDatabase: jest.fn() };
        });
        jest.doMock('../src/config/firebase', () => {
          loadOrder.push({ step: 'require:firebase' });
          return { initFirebaseAdmin: jest.fn() };
        });
        jest.doMock('../src/app', () => {
          loadOrder.push({ step: 'require:app' });
          return { createApp: jest.fn() };
        });

        require('../src/server');
      });

      expect(loadOrder[0]).toEqual({ step: 'dns.setServers', servers: ['8.8.8.8'] });
      expect(loadOrder.map((e) => e.step)).toEqual([
        'dns.setServers',
        'require:db',
        'require:firebase',
        'require:app',
      ]);
    } finally {
      jest.dontMock('node:dns');
      jest.dontMock('../src/config/db');
      jest.dontMock('../src/config/firebase');
      jest.dontMock('../src/app');
      if (prevDnsServers === undefined) delete process.env.DNS_SERVERS;
      else process.env.DNS_SERVERS = prevDnsServers;
      if (prevGoogleDns === undefined) delete process.env.USE_GOOGLE_DNS;
      else process.env.USE_GOOGLE_DNS = prevGoogleDns;
    }
  });
});
