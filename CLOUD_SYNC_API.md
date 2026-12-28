# BizManager Cloud Sync & Backup REST API Contract

> **Important status:** No server/MongoDB backend folder is currently included inside this Flutter repository (`C:\Users\UZEF\biz_manager`). The Flutter client implements the full client-side contract below over HTTPS. Deploy a compatible backend service (Node.js/Express + MongoDB + Firebase Admin SDK) and configure its URL in **Settings → Cloud Sync API Endpoint**.

## Security Requirements (Server-Side)

1. **HTTPS only** in production (TLS 1.2+).
2. **Verify Firebase ID tokens** on every endpoint using the Firebase Admin SDK (`Authorization: Bearer <idToken>`).
3. **Never trust client-supplied `owner_uid` or `business_id` without checking ownership** against the verified token's `uid` in MongoDB.
4. **Strict payload validation** (schema, numeric bounds, finite numbers, max batch size, allowed `entity_type` values).
5. **Idempotency index:** Create a unique MongoDB index on `{ owner_uid: 1, business_id: 1, idempotency_key: 1 }` so retried operations never create duplicate sales, purchases, payments, or journal entries.
6. **Never log tokens, credentials, or raw financial payloads.**

## Endpoints

### 1. Push Batch — `POST /sync/batch`
Request:
```json
{
  "device_id": "uuid",
  "operations": [
    {
      "id": "sync-queue-uuid",
      "idempotency_key": "sync-queue-uuid",
      "business_id": "biz-uuid",
      "entity_type": "sale|purchase|expense|product|customer|supplier|...",
      "entity_id": "record-uuid",
      "operation": "insert|update|delete",
      "version": 1,
      "payload": { "...": "..." },
      "updated_at": "2026-12-28T10:00:00.000Z"
    }
  ]
}
```
Response (`200 OK`):
```json
{
  "synced_ids": ["sync-queue-uuid"],
  "errors": { "failed-op-id": "Reason" }
}
```
- Return `401` / `403` when the bearer token is missing, invalid, or expired (client preserves all local records and flags session expired).

### 2. Incremental Pull — `GET /sync/pull?business_id=<id>&since=<cursor>&exclude_device=<deviceId>`
Response (`200 OK`):
```json
{
  "next_cursor": "opaque-server-cursor-or-iso-timestamp",
  "changes": [
    {
      "id": "change-uuid",
      "business_id": "biz-uuid",
      "entity_type": "customer",
      "entity_id": "record-uuid",
      "operation": "insert|update|delete",
      "version": 2,
      "updated_at": "2026-12-28T10:05:00.000Z",
      "payload": { "...": "..." }
    }
  ]
}
```
- Soft-deleted records must be emitted as tombstones (`"operation": "delete"`).
- Financial entities (`sale`, `purchase`, `sales_return`, `purchase_return`, `expense`, `payment`, `journal_entry`, `ledger_entry`) are never silently overwritten on the client if diverged; they open a reviewable conflict record.

### 3. Upload Full Backup — `POST /backup`
Stores a checksummed `BackupSnapshot` containing:
- `backup_id`, `business_id`, `owner_uid` (overridden server-side from verified token!), `schema_version`, `app_version`, `created_at`, `business_updated_at`, `record_counts`, `checksum` (canonical SHA-256 of `tables`), and `tables`.

Response (`200 OK` / `201 Created`):
```json
{
  "backup_id": "uuid",
  "checksum": "sha256-hex"
}
```

### 4. Fetch Latest Backup — `GET /backup/latest?business_id=<id>`
- Returns `200 OK` with the latest verified `BackupSnapshot` JSON owned by the authenticated `uid`, or `404 Not Found` if none exists yet.
- Client verifies `business_id`, `schema_version`, `record_counts`, and canonical SHA-256 checksum before starting an atomic SQLite restore.
