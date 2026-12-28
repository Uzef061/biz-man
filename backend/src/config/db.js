const mongoose = require('mongoose');
const { getEnv } = require('./env');

let memoryServerInstance = null;

/**
 * Connects to MongoDB via MONGODB_URI.
 * Strictly forbids mongodb-memory-server fallback in production!
 */
async function connectDatabase({ uriOverride, allowMemoryFallback } = {}) {
  const env = getEnv();
  const uri = (uriOverride !== undefined ? uriOverride : env.mongoUri).trim();
  const canUseMemory =
    allowMemoryFallback !== undefined
      ? allowMemoryFallback && !env.isProduction
      : env.nodeEnv === 'test';

  if (!uri) {
    if (env.isProduction || !canUseMemory) {
      throw new Error(
        'MONGODB_URI is required. Refusing to fall back to in-memory MongoDB.'
      );
    }
    // Loaded lazily only for local automated test environments.
    const { MongoMemoryServer } = require('mongodb-memory-server');
    memoryServerInstance = await MongoMemoryServer.create();
    const memUri = memoryServerInstance.getUri();
    await mongoose.connect(memUri, { serverSelectionTimeoutMS: 10000 });
    return mongoose.connection;
  }

  await mongoose.connect(uri, {
    serverSelectionTimeoutMS: 10000,
  });
  return mongoose.connection;
}

async function disconnectDatabase() {
  if (mongoose.connection.readyState !== 0) {
    await mongoose.disconnect();
  }
  if (memoryServerInstance) {
    await memoryServerInstance.stop();
    memoryServerInstance = null;
  }
}

module.exports = { connectDatabase, disconnectDatabase };
