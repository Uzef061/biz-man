const BusinessOwnership = require('../models/BusinessOwnership');
const SyncCounter = require('../models/SyncCounter');
const SyncOperation = require('../models/SyncOperation');
const SyncRecord = require('../models/SyncRecord');
const {
  FINANCIAL_ENTITY_TYPES,
  validateSyncOperation,
} = require('../validators/syncValidator');

async function ensureBusinessOwnership({ ownerUid, businessId, allowCreate = true, name = '' }) {
  const existing = await BusinessOwnership.findOne({ business_id: businessId }).lean();
  if (existing) {
    if (existing.owner_uid !== ownerUid) {
      const err = new Error('Access denied: business belongs to another account.');
      err.statusCode = 403;
      throw err;
    }
    return existing;
  }
  if (!allowCreate) {
    return null;
  }
  try {
    return await BusinessOwnership.create({
      business_id: businessId,
      owner_uid: ownerUid,
      name,
    });
  } catch (err) {
    if (err && err.code === 11000) {
      const raced = await BusinessOwnership.findOne({ business_id: businessId }).lean();
      if (raced && raced.owner_uid !== ownerUid) {
        const forbidden = new Error('Access denied: business belongs to another account.');
        forbidden.statusCode = 403;
        throw forbidden;
      }
      return raced;
    }
    throw err;
  }
}

async function nextServerSeq(ownerUid, businessId) {
  const doc = await SyncCounter.findOneAndUpdate(
    { owner_uid: ownerUid, business_id: businessId },
    { $inc: { seq: 1 } },
    { new: true, upsert: true, setDefaultsOnInsert: true }
  );
  return doc.seq;
}

/**
 * Processes a batch of offline mutations idempotently with strict owner +
 * business isolation, tombstone preservation, and financial conflict protection.
 */
async function processBatch({ ownerUid, deviceId = '', operations }) {
  const syncedIds = [];
  const errors = {};

  for (const rawOp of operations) {
    const opId = rawOp && typeof rawOp.id === 'string' ? rawOp.id : '';
    const validation = validateSyncOperation(rawOp);
    if (!validation.valid) {
      if (opId) errors[opId] = validation.error;
      continue;
    }
    const op = validation.normalized;

    try {
      const bizName =
        op.entity_type === 'business_profile' && typeof op.payload.name === 'string'
          ? op.payload.name
          : '';
      await ensureBusinessOwnership({
        ownerUid,
        businessId: op.business_id,
        allowCreate: true,
        name: bizName,
      });

      // 1. Idempotency check (scoped strictly to authenticated owner + business)
      const alreadyProcessed = await SyncOperation.findOne({
        owner_uid: ownerUid,
        business_id: op.business_id,
        idempotency_key: op.idempotency_key,
      }).lean();
      if (alreadyProcessed) {
        if (alreadyProcessed.status === 'conflict') {
          errors[op.id] = alreadyProcessed.conflict_message || 'Financial record conflict detected.';
        } else {
          syncedIds.push(op.id);
        }
        continue;
      }

      const existingRecord = await SyncRecord.findOne({
        owner_uid: ownerUid,
        business_id: op.business_id,
        entity_type: op.entity_type,
        entity_id: op.entity_id,
      }).lean();

      const isFinancial = FINANCIAL_ENTITY_TYPES.has(op.entity_type);

      // 2. Conflict check for financial records (never silently overwrite or delete!)
      if (existingRecord && isFinancial) {
        const samePayload =
          JSON.stringify(existingRecord.payload) === JSON.stringify(op.payload) &&
          existingRecord.is_deleted === (op.operation === 'delete');
        if (!samePayload) {
          const msg = `Conflict: financial ${op.entity_type} "${op.entity_id}" already exists with different content (server v${existingRecord.version}, client v${op.version}).`;
          await SyncOperation.create({
            owner_uid: ownerUid,
            business_id: op.business_id,
            idempotency_key: op.idempotency_key,
            operation_id: op.id,
            entity_type: op.entity_type,
            entity_id: op.entity_id,
            operation: op.operation,
            version: op.version,
            device_id: deviceId,
            server_seq: existingRecord.server_seq,
            status: 'conflict',
            conflict_message: msg,
          });
          errors[op.id] = msg;
          continue;
        }
      }

      // 3. Stale metadata update protection (keep newer server version)
      if (
        existingRecord &&
        !isFinancial &&
        op.version < existingRecord.version &&
        op.updated_at.getTime() < new Date(existingRecord.client_updated_at).getTime()
      ) {
        await SyncOperation.create({
          owner_uid: ownerUid,
          business_id: op.business_id,
          idempotency_key: op.idempotency_key,
          operation_id: op.id,
          entity_type: op.entity_type,
          entity_id: op.entity_id,
          operation: op.operation,
          version: op.version,
          device_id: deviceId,
          server_seq: existingRecord.server_seq,
          status: 'applied',
        });
        syncedIds.push(op.id);
        continue;
      }

      const seq = await nextServerSeq(ownerUid, op.business_id);
      const isDelete = op.operation === 'delete';

      // 4. Record idempotency operation first (unique index stops concurrent duplicates!)
      try {
        await SyncOperation.create({
          owner_uid: ownerUid,
          business_id: op.business_id,
          idempotency_key: op.idempotency_key,
          operation_id: op.id,
          entity_type: op.entity_type,
          entity_id: op.entity_id,
          operation: op.operation,
          version: op.version,
          device_id: deviceId,
          server_seq: seq,
          status: 'applied',
        });
      } catch (dupErr) {
        if (dupErr && dupErr.code === 11000) {
          syncedIds.push(op.id);
          continue;
        }
        throw dupErr;
      }

      // 5. Upsert authoritative SyncRecord (tombstone preserves history for pull)
      await SyncRecord.findOneAndUpdate(
        {
          owner_uid: ownerUid,
          business_id: op.business_id,
          entity_type: op.entity_type,
          entity_id: op.entity_id,
        },
        {
          $set: {
            operation: op.operation,
            is_deleted: isDelete,
            version: op.version,
            server_seq: seq,
            last_device_id: deviceId,
            client_updated_at: op.updated_at,
            payload: isDelete ? {} : op.payload,
          },
        },
        { upsert: true, new: true, setDefaultsOnInsert: true }
      );

      syncedIds.push(op.id);
    } catch (err) {
      // Log only safe diagnostic metadata: never log tokens, payloads, or MongoDB URIs.
      console.error('[Sync] Operation processing failed', {
        errorName: err && err.name ? err.name : 'Error',
        errorCode: err && err.code !== undefined ? String(err.code) : null,
        errorMessage: err && err.message ? String(err.message).slice(0, 500) : 'Unknown error',
        entityType: op && op.entity_type ? op.entity_type : null,
        operation: op && op.operation ? op.operation : null,
      });
      errors[op.id] =
        err && err.statusCode === 403
          ? err.message
          : 'Failed to process synchronization operation.';
    }
  }

  return { synced_ids: syncedIds, errors };
}

async function pullChanges({ ownerUid, businessId, sinceSeq, excludeDevice, limit }) {
  const ownership = await ensureBusinessOwnership({
    ownerUid,
    businessId,
    allowCreate: false,
  });
  if (!ownership) {
    return { next_cursor: String(sinceSeq), has_more: false, changes: [] };
  }

  const filter = {
    owner_uid: ownerUid,
    business_id: businessId,
    server_seq: { $gt: sinceSeq },
  };
  if (excludeDevice) {
    filter.last_device_id = { $ne: excludeDevice };
  }

  // Fetch limit + 1 to detect pagination accurately.
  const rows = await SyncRecord.find(filter)
    .sort({ server_seq: 1 })
    .limit(limit + 1)
    .lean();

  const hasMore = rows.length > limit;
  const page = hasMore ? rows.slice(0, limit) : rows;
  const nextCursor = page.length > 0
    ? String(page[page.length - 1].server_seq)
    : String(sinceSeq);

  const changes = page.map((r) => ({
    id: `${r.business_id}:${r.entity_type}:${r.entity_id}:v${r.version}`,
    business_id: r.business_id,
    entity_type: r.entity_type,
    entity_id: r.entity_id,
    operation: r.is_deleted ? 'delete' : r.operation,
    version: r.version,
    updated_at: new Date(r.client_updated_at).toISOString(),
    payload: r.is_deleted ? {} : r.payload,
  }));

  return {
    next_cursor: nextCursor,
    has_more: hasMore,
    changes,
  };
}

module.exports = { ensureBusinessOwnership, processBatch, pullChanges };
