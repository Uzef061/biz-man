const path = require('path');
const dotenv = require('dotenv');

dotenv.config({ path: path.resolve(__dirname, '../../.env') });

function getEnv() {
  const nodeEnv = (process.env.NODE_ENV || 'development').trim();
  const isProduction = nodeEnv === 'production';
  const port = Number.parseInt(process.env.PORT || '5000', 10);
  const mongoUri = (process.env.MONGODB_URI || '').trim();
  const allowedOrigins = (process.env.ALLOWED_ORIGINS || '')
    .split(',')
    .map((o) => o.trim())
    .filter(Boolean);
  const dnsServers = (process.env.DNS_SERVERS || '')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);
  const useGoogleDns = (process.env.USE_GOOGLE_DNS || '').trim().toLowerCase() === 'true';

  return {
    nodeEnv,
    isProduction,
    port: Number.isFinite(port) && port > 0 ? port : 5000,
    mongoUri,
    allowedOrigins,
    dnsServers,
    useGoogleDns,
    demoMode: process.env.DEMO_MODE === 'true' && !isProduction,
    firebaseProjectId: (process.env.FIREBASE_PROJECT_ID || '').trim(),
    firebaseClientEmail: (process.env.FIREBASE_CLIENT_EMAIL || '').trim(),
    firebasePrivateKey: (process.env.FIREBASE_PRIVATE_KEY || '').replace(/\\n/g, '\n').trim(),
  };
}

function validateProductionConfig(env = getEnv()) {
  if (!env.isProduction) return;
  const missing = [];
  if (!env.mongoUri) missing.push('MONGODB_URI');
  if (!env.firebaseProjectId) missing.push('FIREBASE_PROJECT_ID');
  if (!env.firebaseClientEmail) missing.push('FIREBASE_CLIENT_EMAIL');
  if (!env.firebasePrivateKey) missing.push('FIREBASE_PRIVATE_KEY');
  if (missing.length > 0) {
    throw new Error(
      `Missing required production environment variables: ${missing.join(', ')}`
    );
  }
}

module.exports = { getEnv, validateProductionConfig };
