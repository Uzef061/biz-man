const { saveVerifiedBackup, getLatestBackup } = require('../services/backupService');
const { validateBackupPayload } = require('../validators/backupValidator');

async function handleUploadBackup(req, res, next) {
  try {
    const validation = validateBackupPayload(req.body);
    if (!validation.valid) {
      return res.status(400).json({
        success: false,
        error_code: 'INVALID_BACKUP',
        message: validation.error,
      });
    }
    const result = await saveVerifiedBackup({
      ownerUid: req.auth.uid,
      backup: validation.normalized,
    });
    return res.status(201).json(result);
  } catch (err) {
    return next(err);
  }
}

async function handleGetLatestBackup(req, res, next) {
  try {
    const businessId = typeof req.query.business_id === 'string'
      ? req.query.business_id.trim()
      : '';
    if (!businessId) {
      return res.status(400).json({
        success: false,
        error_code: 'INVALID_QUERY',
        message: 'business_id query parameter is required.',
      });
    }
    const snapshot = await getLatestBackup({
      ownerUid: req.auth.uid,
      businessId,
    });
    if (!snapshot) {
      return res.status(404).json({
        success: false,
        error_code: 'BACKUP_NOT_FOUND',
        message: 'No cloud backup found for this business.',
      });
    }
    return res.status(200).json(snapshot);
  } catch (err) {
    return next(err);
  }
}

module.exports = { handleUploadBackup, handleGetLatestBackup };
