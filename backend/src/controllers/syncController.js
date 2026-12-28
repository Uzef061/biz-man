const { processBatch, pullChanges } = require('../services/syncService');
const {
  validateSyncBatchBody,
  validatePullQuery,
} = require('../validators/syncValidator');

async function handlePushBatch(req, res, next) {
  try {
    const check = validateSyncBatchBody(req.body);
    if (!check.valid) {
      return res.status(400).json({
        success: false,
        error_code: 'INVALID_PAYLOAD',
        message: check.error,
      });
    }
    const result = await processBatch({
      ownerUid: req.auth.uid,
      deviceId: typeof req.body.device_id === 'string' ? req.body.device_id.trim() : '',
      operations: req.body.operations,
    });
    return res.status(200).json(result);
  } catch (err) {
    return next(err);
  }
}

async function handlePullChanges(req, res, next) {
  try {
    const parsed = validatePullQuery(req.query);
    if (!parsed.valid) {
      return res.status(400).json({
        success: false,
        error_code: 'INVALID_QUERY',
        message: parsed.error,
      });
    }
    const result = await pullChanges({
      ownerUid: req.auth.uid,
      businessId: parsed.businessId,
      sinceSeq: parsed.sinceSeq,
      excludeDevice: parsed.excludeDevice,
      limit: parsed.limit,
    });
    return res.status(200).json(result);
  } catch (err) {
    return next(err);
  }
}

module.exports = { handlePushBatch, handlePullChanges };
