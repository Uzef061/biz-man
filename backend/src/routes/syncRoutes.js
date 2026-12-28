const express = require('express');
const {
  handlePushBatch,
  handlePullChanges,
} = require('../controllers/syncController');

function createSyncRoutes(requireAuth) {
  const router = express.Router();
  router.post('/batch', requireAuth, handlePushBatch);
  router.get('/pull', requireAuth, handlePullChanges);
  return router;
}

module.exports = { createSyncRoutes };
