const ALLOWED_ENTITY_TYPES = new Set([
  'business_profile',
  'category',
  'unit',
  'product',
  'customer',
  'supplier',
  'sale',
  'purchase',
  'sales_return',
  'purchase_return',
  'expense',
  'payment',
  'journal_entry',
  'ledger_entry',
  'reminder',
  'note',
  'task',
]);

const FINANCIAL_ENTITY_TYPES = new Set([
  'sale',
  'purchase',
  'sales_return',
  'purchase_return',
  'expense',
  'payment',
  'journal_entry',
  'ledger_entry',
]);

const ALLOWED_OPERATIONS = new Set(['insert', 'update', 'delete']);
const MAX_BATCH_SIZE = 200;

function isNonEmptyString(val, maxLen = 200) {
  return typeof val === 'string' && val.trim().length > 0 && val.trim().length <= maxLen;
}

function hasNoMongoOperators(obj, depth = 0) {
  if (depth > 8) return false;
  if (obj === null || typeof obj !== 'object') return true;
  if (Array.isArray(obj)) {
    return obj.every((item) => hasNoMongoOperators(item, depth + 1));
  }
  for (const key of Object.keys(obj)) {
    if (key.startsWith('$') || key.includes('.')) return false;
    if (!hasNoMongoOperators(obj[key], depth + 1)) return false;
  }
  return true;
}

function validateSyncBatchBody(body) {
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    return { valid: false, error: 'Request body must be a JSON object.' };
  }
  if (!Array.isArray(body.operations)) {
    return { valid: false, error: 'operations must be an array.' };
  }
  if (body.operations.length > MAX_BATCH_SIZE) {
    return {
      valid: false,
      error: `Batch exceeds maximum of ${MAX_BATCH_SIZE} operations.`,
    };
  }
  if (body.device_id !== undefined && typeof body.device_id !== 'string') {
    return { valid: false, error: 'device_id must be a string.' };
  }
  return { valid: true };
}

function validateSyncOperation(op) {
  if (!op || typeof op !== 'object' || Array.isArray(op)) {
    return { valid: false, error: 'Operation must be an object.' };
  }
  if (!isNonEmptyString(op.id)) {
    return { valid: false, error: 'Operation id is required.' };
  }
  const idempotencyKey =
    typeof op.idempotency_key === 'string' && op.idempotency_key.trim()
      ? op.idempotency_key.trim()
      : op.id.trim();

  if (!isNonEmptyString(op.business_id)) {
    return { valid: false, error: 'business_id is required.' };
  }
  if (!ALLOWED_ENTITY_TYPES.has(op.entity_type)) {
    return { valid: false, error: `Unsupported entity_type: ${op.entity_type}` };
  }
  if (!isNonEmptyString(op.entity_id)) {
    return { valid: false, error: 'entity_id is required.' };
  }
  if (!ALLOWED_OPERATIONS.has(op.operation)) {
    return { valid: false, error: `Unsupported operation: ${op.operation}` };
  }
  const version = Number(op.version);
  if (!Number.isInteger(version) || version < 1) {
    return { valid: false, error: 'version must be a positive integer.' };
  }
  const updatedAt = op.updated_at ? new Date(op.updated_at) : null;
  if (!updatedAt || Number.isNaN(updatedAt.getTime())) {
    return { valid: false, error: 'updated_at must be a valid ISO-8601 timestamp.' };
  }
  const payload =
    op.payload && typeof op.payload === 'object' && !Array.isArray(op.payload)
      ? op.payload
      : op.operation === 'delete'
        ? {}
        : null;
  if (!payload) {
    return { valid: false, error: 'payload must be a JSON object.' };
  }
  if (!hasNoMongoOperators(payload)) {
    return { valid: false, error: 'payload contains disallowed keys.' };
  }

  return {
    valid: true,
    normalized: {
      id: op.id.trim(),
      idempotency_key: idempotencyKey,
      business_id: op.business_id.trim(),
      entity_type: op.entity_type,
      entity_id: op.entity_id.trim(),
      operation: op.operation,
      version,
      updated_at: updatedAt,
      payload,
    },
  };
}

function validatePullQuery(query) {
  if (!isNonEmptyString(query.business_id)) {
    return { valid: false, error: 'business_id query parameter is required.' };
  }
  let sinceSeq = 0;
  if (query.since !== undefined && query.since !== '') {
    const parsed = Number.parseInt(String(query.since), 10);
    if (!Number.isInteger(parsed) || parsed < 0) {
      return { valid: false, error: 'since cursor must be a non-negative integer.' };
    }
    sinceSeq = parsed;
  }
  let limit = 200;
  if (query.limit !== undefined && query.limit !== '') {
    const parsed = Number.parseInt(String(query.limit), 10);
    if (!Number.isInteger(parsed) || parsed < 1 || parsed > 500) {
      return { valid: false, error: 'limit must be between 1 and 500.' };
    }
    limit = parsed;
  }
  return {
    valid: true,
    businessId: query.business_id.trim(),
    sinceSeq,
    excludeDevice: typeof query.exclude_device === 'string' ? query.exclude_device.trim() : '',
    limit,
  };
}

module.exports = {
  ALLOWED_ENTITY_TYPES,
  FINANCIAL_ENTITY_TYPES,
  validateSyncBatchBody,
  validateSyncOperation,
  validatePullQuery,
};
