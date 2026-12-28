const mongoose = require('mongoose');

const backupSchema = new mongoose.Schema(
  {
    backup_id: { type: String, required: true, trim: true },
    owner_uid: { type: String, required: true, trim: true },
    business_id: { type: String, required: true, trim: true },
    schema_version: { type: Number, required: true, min: 1 },
    app_version: { type: String, default: '' },
    created_at: { type: Date, required: true },
    business_updated_at: { type: Date, required: true },
    record_counts: { type: mongoose.Schema.Types.Mixed, required: true },
    total_records: { type: Number, required: true, min: 0 },
    checksum: { type: String, required: true, trim: true },
    tables: { type: mongoose.Schema.Types.Mixed, required: true },
    is_latest: { type: Boolean, default: false },
  },
  { timestamps: true }
);

backupSchema.index({ owner_uid: 1, business_id: 1, backup_id: 1 }, { unique: true });
backupSchema.index({ owner_uid: 1, business_id: 1, is_latest: 1, created_at: -1 });

module.exports = mongoose.model('Backup', backupSchema);
