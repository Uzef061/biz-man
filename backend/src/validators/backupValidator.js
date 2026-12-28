const { computeTablesChecksum } = require('../utils/checksum');

const REQUIRED_TABLES = ['business_profiles'];

function isNonEmptyString(val, maxLen = 200) {
  return typeof val === 'string' && val.trim().length > 0 && val.trim().length <= maxLen;
}

function validateBackupPayload(body) {
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    return { valid: false, error: 'Backup payload must be a JSON object.' };
  }
  if (!isNonEmptyString(body.backup_id)) {
    return { valid: false, error: 'backup_id is required.' };
  }
  if (!isNonEmptyString(body.business_id)) {
    return { valid: false, error: 'business_id is required.' };
  }
  const schemaVersion = Number(body.schema_version);
  if (!Number.isInteger(schemaVersion) || schemaVersion < 1) {
    return { valid: false, error: 'schema_version must be a positive integer.' };
  }
  const createdAt = body.created_at ? new Date(body.created_at) : null;
  if (!createdAt || Number.isNaN(createdAt.getTime())) {
    return { valid: false, error: 'created_at must be a valid ISO-8601 timestamp.' };
  }
  const businessUpdatedAt = body.business_updated_at
    ? new Date(body.business_updated_at)
    : createdAt;
  if (Number.isNaN(businessUpdatedAt.getTime())) {
    return { valid: false, error: 'business_updated_at must be a valid ISO-8601 timestamp.' };
  }
  if (!body.tables || typeof body.tables !== 'object' || Array.isArray(body.tables)) {
    return { valid: false, error: 'tables must be a JSON object.' };
  }
  if (
    !body.record_counts ||
    typeof body.record_counts !== 'object' ||
    Array.isArray(body.record_counts)
  ) {
    return { valid: false, error: 'record_counts must be a JSON object.' };
  }
  if (!isNonEmptyString(body.checksum, 128)) {
    return { valid: false, error: 'checksum is required.' };
  }

  for (const requiredTable of REQUIRED_TABLES) {
    const rows = body.tables[requiredTable];
    if (!Array.isArray(rows) || rows.length === 0) {
      return {
        valid: false,
        error: `Backup is incomplete: missing ${requiredTable} records.`,
      };
    }
  }

  // Verify every table row count matches record_counts to reject truncated payloads.
  let totalRecords = 0;
  for (const [tableName, expectedCount] of Object.entries(body.record_counts)) {
    const actualRows = body.tables[tableName];
    if (!Array.isArray(actualRows)) {
      return { valid: false, error: `Missing table "${tableName}" in backup.` };
    }
    if (actualRows.length !== Number(expectedCount)) {
      return {
        valid: false,
        error: `Record count mismatch for table "${tableName}".`,
      };
    }
    totalRecords += actualRows.length;
  }

  const computed = computeTablesChecksum(body.tables);
  if (computed !== body.checksum.trim()) {
    return {
      valid: false,
      error: 'Backup checksum verification failed.',
    };
  }

  return {
    valid: true,
    normalized: {
      backup_id: body.backup_id.trim(),
      business_id: body.business_id.trim(),
      schema_version: schemaVersion,
      app_version: typeof body.app_version === 'string' ? body.app_version.trim() : '',
      created_at: createdAt,
      business_updated_at: businessUpdatedAt,
      record_counts: body.record_counts,
      total_records: totalRecords,
      checksum: computed,
      tables: body.tables,
    },
  };
}

module.exports = { validateBackupPayload };
