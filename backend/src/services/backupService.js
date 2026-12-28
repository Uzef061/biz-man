const Backup = require('../models/Backup');
const { ensureBusinessOwnership } = require('./syncService');

/**
 * Stores a validated, checksummed backup snapshot for the authenticated owner.
 * Previous `is_latest` backup is preserved intact until the new record is
 * inserted cleanly.
 */
async function saveVerifiedBackup({ ownerUid, backup }) {
  await ensureBusinessOwnership({
    ownerUid,
    businessId: backup.business_id,
    allowCreate: true,
    name:
      backup.tables.business_profiles &&
      backup.tables.business_profiles[0] &&
      typeof backup.tables.business_profiles[0].name === 'string'
        ? backup.tables.business_profiles[0].name
        : '',
  });

  // Insert the new backup first with is_latest: false so prior backups survive any write failure.
  const created = await Backup.create({
    ...backup,
    owner_uid: ownerUid, // ALWAYS derived from verified token, never client body!
    is_latest: false,
  });

  await Backup.updateMany(
    {
      owner_uid: ownerUid,
      business_id: backup.business_id,
      _id: { $ne: created._id },
      is_latest: true,
    },
    { $set: { is_latest: false } }
  );

  created.is_latest = true;
  await created.save();

  return {
    backup_id: created.backup_id,
    checksum: created.checksum,
  };
}

async function getLatestBackup({ ownerUid, businessId }) {
  const ownership = await ensureBusinessOwnership({
    ownerUid,
    businessId,
    allowCreate: false,
  });
  if (!ownership) return null;

  const doc = await Backup.findOne({
    owner_uid: ownerUid,
    business_id: businessId,
    is_latest: true,
  })
    .sort({ created_at: -1 })
    .lean();

  if (!doc) return null;

  return {
    backup_id: doc.backup_id,
    business_id: doc.business_id,
    owner_uid: doc.owner_uid,
    schema_version: doc.schema_version,
    app_version: doc.app_version,
    created_at: new Date(doc.created_at).toISOString(),
    business_updated_at: new Date(doc.business_updated_at).toISOString(),
    record_counts: doc.record_counts,
    checksum: doc.checksum,
    tables: doc.tables,
  };
}

module.exports = { saveVerifiedBackup, getLatestBackup };
