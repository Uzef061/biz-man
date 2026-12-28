const { getEnv } = require('../config/env');

/**
 * Enforces HTTPS for all API requests when NODE_ENV === 'production'.
 * Honors X-Forwarded-Proto when running behind a trusted reverse proxy.
 */
function enforceHttps(req, res, next) {
  const env = getEnv();
  if (!env.isProduction) return next();
  if (req.path === '/health') return next();

  const forwardedProto = (req.headers['x-forwarded-proto'] || '')
    .toString()
    .split(',')[0]
    .trim()
    .toLowerCase();
  const isSecure = req.secure || forwardedProto === 'https';

  if (!isSecure) {
    return res.status(403).json({
      success: false,
      error_code: 'HTTPS_REQUIRED',
      message: 'HTTPS is required in production.',
    });
  }
  return next();
}

module.exports = { enforceHttps };
