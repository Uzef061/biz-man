const { getEnv, validateProductionConfig } = require('./config/env');
const { connectDatabase, disconnectDatabase } = require('./config/db');
const { initFirebaseAdmin } = require('./config/firebase');
const { createApp } = require('./app');

async function start() {
  const env = getEnv();
  validateProductionConfig(env);

  if (env.isProduction) {
    initFirebaseAdmin();
  }

  await connectDatabase({ allowMemoryFallback: false });

  const app = createApp();
  const server = app.listen(env.port, '0.0.0.0', () => {
    console.log(
      `[BizManagerAPI] Listening on port ${env.port} (${env.nodeEnv})`
    );
  });

  const shutdown = async () => {
    server.close(async () => {
      await disconnectDatabase();
      process.exit(0);
    });
  };
  process.on('SIGTERM', shutdown);
  process.on('SIGINT', shutdown);
}

start().catch((err) => {
  console.error(`[BizManagerAPI] Startup failed: ${err.message}`);
  process.exit(1);
});
