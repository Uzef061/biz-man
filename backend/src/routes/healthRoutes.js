const express = require('express');
const mongoose = require('mongoose');

const router = express.Router();

router.get('/health', (req, res) => {
  const readyState = mongoose.connection.readyState;
  const healthy = readyState === 1;
  const statusMap = {
    0: 'disconnected',
    1: 'connected',
    2: 'connecting',
    3: 'disconnecting',
  };
  return res.status(healthy ? 200 : 503).json({
    status: healthy ? 'healthy' : 'unhealthy',
    service: 'bizmanager-backend',
    database: statusMap[readyState] || 'unknown',
    timestamp: new Date().toISOString(),
  });
});

module.exports = router;
