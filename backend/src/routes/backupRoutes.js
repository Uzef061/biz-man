const express = require('express');
const {
  handleUploadBackup,
  handleGetLatestBackup,
} = require('../controllers/backupController');

function createBackupRoutes(requireAuth) {
  const router = express.Router();
  router.post('/', requireAuth, handleUploadBackup);
  router.get('/latest', requireAuth, handleGetLatestBackup);
  return router;
}

module.exports = { createBackupRoutes };
