const mongoose = require('mongoose');

const syncRecordSchema = new mongoose.Schema(
  {
    owner_uid: { type: String, required: true, trim: true },
    business_id: { type: String, required: true, trim: true },
    entity_type: { type: String, required: true, trim: true },
    entity_id: { type: String, required: true, trim: true },
    operation: {
      type: String,
      required: true,
      enum: ['insert', 'update', 'delete'],
    },
    is_deleted: { type: Boolean, default: false },
    version: { type: Number, required: true, min: 1 },
    server_seq: { type: Number, required: true, min: 1 },
    last_device_id: { type: String, default: '' },
    client_updated_at: { type: Date, required: true },
    payload: { type: mongoose.Schema.Types.Mixed, default: {} },
  },
  { timestamps: true }
);

// Unique authoritative record per tenant + business + entity
syncRecordSchema.index(
  { owner_uid: 1, business_id: 1, entity_type: 1, entity_id: 1 },
  { unique: true }
);

// Fast paginated incremental pull cursor index
syncRecordSchema.index({ owner_uid: 1, business_id: 1, server_seq: 1 });

module.exports = mongoose.model('SyncRecord', syncRecordSchema);
