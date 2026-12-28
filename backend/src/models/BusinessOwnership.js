const mongoose = require('mongoose');

/**
 * Authoritative ownership mapping preventing any user from reading, pushing,
 * backing up, or restoring another account's business_id.
 */
const businessOwnershipSchema = new mongoose.Schema(
  {
    business_id: { type: String, required: true, trim: true },
    owner_uid: { type: String, required: true, trim: true, index: true },
    name: { type: String, default: '' },
  },
  { timestamps: true }
);

businessOwnershipSchema.index({ business_id: 1 }, { unique: true });
businessOwnershipSchema.index({ owner_uid: 1, business_id: 1 }, { unique: true });

module.exports = mongoose.model('BusinessOwnership', businessOwnershipSchema);
