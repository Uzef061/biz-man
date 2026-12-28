const mongoose = require('mongoose');

const syncCounterSchema = new mongoose.Schema(
  {
    owner_uid: { type: String, required: true, trim: true },
    business_id: { type: String, required: true, trim: true },
    seq: { type: Number, default: 0 },
  },
  { timestamps: false }
);

syncCounterSchema.index({ owner_uid: 1, business_id: 1 }, { unique: true });

module.exports = mongoose.model('SyncCounter', syncCounterSchema);
