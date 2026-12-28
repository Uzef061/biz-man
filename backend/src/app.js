const express = require('express');
const cors = require('cors');
const helmet = require('helmet');
const { getEnv } = require('./config/env');
const { createAuthMiddleware } = require('./middleware/authMiddleware');
const { enforceHttps } = require('./middleware/httpsMiddleware');
const { createRateLimiter } = require('./middleware/rateLimitMiddleware');
const { notFoundHandler, errorHandler } = require('./middleware/errorMiddleware');
const healthRoutes = require('./routes/healthRoutes');
const { createSyncRoutes } = require('./routes/syncRoutes');
const { createBackupRoutes } = require('./routes/backupRoutes');

function createApp({ tokenVerifier, rateLimitMax = 120 } = {}) {
  const env = getEnv();
  const app = express();

  // Required for accurate req.secure / X-Forwarded-Proto & rate limiting behind proxies.
  app.set('trust proxy', 1);

  app.use(helmet());
  app.use(enforceHttps);

  app.use(
    cors({
      origin(origin, callback) {
        // Native mobile apps send no Origin header; allow them.
        if (!origin) return callback(null, true);
        if (!env.isProduction && env.allowedOrigins.length === 0) {
          return callback(null, true);
        }
        if (env.allowedOrigins.includes(origin)) {
          return callback(null, true);
        }
        return callback(new Error('Origin not allowed by CORS policy.'));
      },
      credentials: false,
      methods: ['GET', 'POST'],
      allowedHeaders: ['Content-Type', 'Authorization'],
    })
  );

  app.use(createRateLimiter({ max: rateLimitMax }));
  // Limit payload size safely while accommodating full SQLite business backups.
  app.use(express.json({ limit: '15mb' }));

  const requireAuth = createAuthMiddleware(tokenVerifier);

  app.use('/', healthRoutes);
  app.use('/sync', createSyncRoutes(requireAuth));
  app.use('/backup', createBackupRoutes(requireAuth));

  app.use(notFoundHandler);
  app.use(errorHandler);

  return app;
}

module.exports = { createApp };
