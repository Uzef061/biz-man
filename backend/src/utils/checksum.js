const crypto = require('crypto');

function compareUtf16(a, b) {
  return a < b ? -1 : a > b ? 1 : 0;
}

/**
 * Computes canonical SHA-256 over the backup `tables` map, matching Dart's
 * `BackupSnapshot.computeChecksum` byte-for-byte.
 */
function computeTablesChecksum(tables) {
  if (!tables || typeof tables !== 'object' || Array.isArray(tables)) {
    throw new Error('tables must be a JSON object');
  }
  const sortedKeys = Object.keys(tables).sort(compareUtf16);
  const canonical = {};
  for (const key of sortedKeys) {
    const rows = Array.isArray(tables[key]) ? tables[key] : [];
    canonical[key] = rows.map((row) => {
      const safeRow = row && typeof row === 'object' && !Array.isArray(row) ? row : {};
      const rk = Object.keys(safeRow).sort(compareUtf16);
      const sortedRow = {};
      for (const k of rk) {
        sortedRow[k] = safeRow[k];
      }
      return sortedRow;
    });
  }
  const json = JSON.stringify(canonical);
  return crypto.createHash('sha256').update(json, 'utf8').digest('hex');
}

module.exports = { computeTablesChecksum };
