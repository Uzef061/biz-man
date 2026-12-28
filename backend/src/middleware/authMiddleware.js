const { verifyFirebaseIdToken } = require('../config/firebase');

/**
 * Builds Express auth middleware verifying Firebase ID tokens from
 * `Authorization: Bearer <token>`. Accepts a custom `verifier` for tests so
 * automated suites never require real Firebase credentials.
 */
function createAuthMiddleware(verifier = verifyFirebaseIdToken) {
  return async function requireAuth(req, res, next) {
    try {
      const header = req.headers.authorization || '';
      if (!header.startsWith('Bearer ')) {
        return res.status(401).json({
          success: false,
          error_code: 'AUTH_REQUIRED',
          message: 'Authorization Bearer token is required.',
        });
      }
      const token = header.slice('Bearer '.length).trim();
      if (!token) {
        return res.status(401).json({
          success: false,
          error_code: 'AUTH_REQUIRED',
          message: 'Authorization Bearer token is empty.',
        });
      }

      const decoded = await verifier(token);
      if (!decoded || typeof decoded.uid !== 'string' || !decoded.uid.trim()) {
        return res.status(401).json({
          success: false,
          error_code: 'INVALID_TOKEN',
          message: 'Invalid authentication token.',
        });
      }

      // Derive authenticated owner identity exclusively from verified token.
      req.auth = {
        uid: decoded.uid.trim(),
        email: typeof decoded.email === 'string' ? decoded.email : null,
      };
      return next();
    } catch (err) {
      const code = err && typeof err.code === 'string' ? err.code : '';
      const isExpired = code.includes('expired');
      return res.status(401).json({
        success: false,
        error_code: isExpired ? 'TOKEN_EXPIRED' : 'INVALID_TOKEN',
        message: isExpired
          ? 'Authentication token has expired. Please sign in again.'
          : 'Invalid or rejected authentication token.',
      });
    }
  };
}

module.exports = { createAuthMiddleware };
