const rateLimit = require('express-rate-limit');

function createRateLimiter({ windowMs = 60 * 1000, max = 120 } = {}) {
  return rateLimit({
    windowMs,
    max,
    standardHeaders: true,
    legacyHeaders: false,
    message: {
      success: false,
      error_code: 'RATE_LIMITED',
      message: 'Too many requests. Please retry shortly.',
    },
  });
}

module.exports = { createRateLimiter };
