const { getEnv } = require('../config/env');

function notFoundHandler(req, res) {
  return res.status(404).json({
    success: false,
    error_code: 'NOT_FOUND',
    message: 'Endpoint not found.',
  });
}

// eslint-disable-next-line no-unused-vars
function errorHandler(err, req, res, next) {
  const env = getEnv();
  const status = err && Number.isInteger(err.statusCode) ? err.statusCode : 500;
  // Never log tokens, request bodies, or raw credentials.
  if (env.nodeEnv !== 'test') {
    console.error(`[BizManagerAPI] ${status} ${err?.name || 'Error'}: ${err?.message || 'Unexpected error'}`);
  }
  if (status === 413 || err?.type === 'entity.too.large') {
    return res.status(413).json({
      success: false,
      error_code: 'PAYLOAD_TOO_LARGE',
      message: 'Request payload exceeds the allowed size limit.',
    });
  }
  if (err?.type === 'entity.parse.failed') {
    return res.status(400).json({
      success: false,
      error_code: 'INVALID_JSON',
      message: 'Malformed JSON request body.',
    });
  }
  return res.status(status).json({
    success: false,
    error_code: status >= 500 ? 'INTERNAL_ERROR' : 'REQUEST_ERROR',
    message:
      status >= 500 && env.isProduction
        ? 'An internal server error occurred.'
        : err?.message || 'Request failed.',
  });
}

module.exports = { notFoundHandler, errorHandler };
