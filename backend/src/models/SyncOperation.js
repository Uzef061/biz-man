const mongoose = require('mongoose');

const syncOperationSchema = new mongoose.Schema(
  {
    owner_uid: { type: String, required: true, trim: true },
    business_id: { type: String, required: true, trim: true },
    idempotency_key: { type: String, required: true, trim: true },
    operation_id: { type: String, required: true, trim: true },
    entity_type: { type: String, required: true, trim: true },
    entity_id: { type: String, required: true, trim: true },
    operation: {
      type: String,
      required: true,
      enum: ['insert', 'update', 'delete'],
    },
    version: { type: Number, required: true, min: 1 },
    device_id: { type: String, default: '' },
    server_seq: { type: Number, required: true },
    status: {
      type: String,
      required: true,
      enum: ['applied', 'conflict'],
      default: 'applied',
    },
    conflict_message: { type: String, default: null },
  },
  { timestamps: true }
);

// Mandatory unique idempotency index scoped to authenticated owner + business
syncOperationSchema.index(
  { owner_uid: 1, business_id: 1, idempotency_key: 1 },
  { unique: true }
);

module.exports = mongoose.model('SyncOperation', syncOperationSchema);
