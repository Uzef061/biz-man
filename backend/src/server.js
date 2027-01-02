const { getEnv, validateProductionConfig } = require('./config/env');
const { configureDnsServers, verifySrvResolution } = require('./config/dns');

// Configure node:dns before importing Mongoose or any MongoDB-dependent modules.
const bootstrapEnv = getEnv();
configureDnsServers({
  dnsServers: bootstrapEnv.dnsServers,
  useGoogleDns: bootstrapEnv.useGoogleDns,
});

const { connectDatabase, disconnectDatabase } = require('./config/db');
const { initFirebaseAdmin } = require('./config/firebase');
const { createApp } = require('./app');

async function start() {
  const env = getEnv();
  validateProductionConfig(env);

  const dnsResult = configureDnsServers({
    dnsServers: env.dnsServers,
    useGoogleDns: env.useGoogleDns,
  });
  if (dnsResult.applied) {
    console.log(
      `[BizManagerAPI] Using custom DNS servers: ${dnsResult.servers.join(', ')}`
    );
  }

  if (env.isProduction) {
    initFirebaseAdmin();
  }

  if (env.mongoUri) {
    const srvCheck = await verifySrvResolution(env.mongoUri);
    if (srvCheck.checked) {
      console.log(
        `[BizManagerAPI] Verified SRV resolution for ${srvCheck.recordName} (${srvCheck.recordCount} records)`
      );
    }
  }

  await connectDatabase({ allowMemoryFallback: false, skipSrvCheck: true });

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

if (require.main === module) {
  start().catch((err) => {
    console.error(`[BizManagerAPI] Startup failed: ${err.message}`);
    process.exit(1);
  });
}

module.exports = { start };
