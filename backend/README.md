# BizManager Dedicated Backend

Independent Node.js + Express + MongoDB (Mongoose) + Firebase Admin SDK backend for **BizManager** Phase 2C cloud synchronization and backup/restore. Matches the Flutter app's [`SyncApiClient`](../lib/data/services/sync_api_client.dart) contract directly.

> This backend belongs exclusively to **BizManager**. It does not touch or depend on any other repository.

## API Endpoints

| Method | Path | Auth | Purpose |
| :--- | :--- | :--- | :--- |
| `GET` | `/health` | Public | Health check & MongoDB connection state |
| `POST` | `/sync/batch` | Firebase ID Token (`Bearer`) | Idempotent batch push with per-record results & financial conflict protection |
| `GET` | `/sync/pull?business_id=&since=&exclude_device=&limit=` | Firebase ID Token (`Bearer`) | Paginated incremental multi-device pull with tombstones |
| `POST` | `/backup` | Firebase ID Token (`Bearer`) | Upload verified canonical SHA-256 `BackupSnapshot` (preserves prior backup on failure) |
| `GET` | `/backup/latest?business_id=` | Firebase ID Token (`Bearer`) | Download latest verified `BackupSnapshot` for restoring into SQLite |

## Environment Variables

Copy `.env.example` to `.env` for local runs (never commit `.env` or private keys):

- `MONGODB_URI` — MongoDB Atlas TLS connection string (`mongodb+srv://...`)
- `NODE_ENV` — `development` | `test` | `production`
- `PORT` — HTTP listening port (default `5000`)
- `FIREBASE_PROJECT_ID` — Firebase project ID
- `FIREBASE_CLIENT_EMAIL` — Firebase Admin service account email
- `FIREBASE_PRIVATE_KEY` — Firebase Admin private key (escaped `\n` newlines supported)
- `ALLOWED_ORIGINS` — Comma-separated CORS allowlist for browser clients (mobile apps without `Origin` are allowed)
- `DEMO_MODE` — Always `false` in production

In `NODE_ENV=production`:
- Startup fails fast if any required env var is missing.
- `mongodb-memory-server` fallback is strictly refused.
- Plain HTTP requests (without `req.secure` or `X-Forwarded-Proto: https`) are rejected with `403 HTTPS_REQUIRED`.

## MongoDB Atlas Setup
1. Create a MongoDB Atlas cluster and enable TLS (default on M0+).
2. Create a dedicated least-privilege database user (`readWrite` on `bizmanager`).
3. Configure Network Access (IP allowlist / cloud host egress IPs).
4. Set `MONGODB_URI` in your host's secrets manager.
5. Mongoose automatically creates unique compound indexes for:
   - `BusinessOwnership`: `{ business_id: 1 }` and `{ owner_uid: 1, business_id: 1 }`
   - `SyncOperation`: `{ owner_uid: 1, business_id: 1, idempotency_key: 1 }`
   - `SyncRecord`: `{ owner_uid: 1, business_id: 1, entity_type: 1, entity_id: 1 }` and `{ owner_uid: 1, business_id: 1, server_seq: 1 }`
   - `SyncCounter`: `{ owner_uid: 1, business_id: 1 }`
   - `Backup`: `{ owner_uid: 1, business_id: 1, backup_id: 1 }` and `{ owner_uid: 1, business_id: 1, is_latest: 1, created_at: -1 }`

## Firebase Admin Setup
1. Firebase Console → **Project Settings → Service accounts → Generate new private key**.
2. Copy `project_id`, `client_email`, and `private_key` into your hosting provider's secret environment variables (`FIREBASE_PROJECT_ID`, `FIREBASE_CLIENT_EMAIL`, `FIREBASE_PRIVATE_KEY`).
3. Never commit the downloaded JSON key file to Git.

## Local Development & Automated Tests

```bash
cd backend
npm install
npm test
```

Automated integration tests use `mongodb-memory-server` and a mocked token verifier — no live MongoDB Atlas or Firebase credentials are required.

## Production Deployment (Render / Railway / Fly.io)
- Root directory: `backend`
- Build command: `npm ci --omit=dev`
- Start command: `npm start`
- Health check path: `/health`
- Configure all required environment variables in the host's encrypted secret store.
- Once deployed over HTTPS, enter the base URL in BizManager: **Settings → Cloud Sync API Endpoint**.
