const admin = require('firebase-admin');
const { getEnv } = require('./env');

let initialized = false;

function initFirebaseAdmin() {
  if (initialized) return admin;
  if (admin.apps.length > 0) {
    initialized = true;
    return admin;
  }

  const env = getEnv();
  if (!env.firebaseProjectId || !env.firebaseClientEmail || !env.firebasePrivateKey) {
    throw new Error(
      'Firebase Admin credentials are not configured (FIREBASE_PROJECT_ID, FIREBASE_CLIENT_EMAIL, FIREBASE_PRIVATE_KEY).'
    );
  }

  admin.initializeApp({
    credential: admin.credential.cert({
      projectId: env.firebaseProjectId,
      clientEmail: env.firebaseClientEmail,
      privateKey: env.firebasePrivateKey,
    }),
  });
  initialized = true;
  return admin;
}

/**
 * Verifies a Firebase ID token and returns the decoded claims (including uid).
 * Never logs the raw token string or service account credentials.
 */
async function verifyFirebaseIdToken(idToken) {
  const sdk = initFirebaseAdmin();
  return sdk.auth().verifyIdToken(idToken, true);
}

module.exports = { initFirebaseAdmin, verifyFirebaseIdToken };
