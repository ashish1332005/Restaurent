const express = require('express');
const { askAssistant, getInventoryForecast } = require('./ai-assistant.controller');
const { protect } = require('../../middlewares/auth.middleware');
const { authorize } = require('../../middlewares/rbac.middleware');
const { requireActiveSubscription } = require('../../middlewares/subscription.middleware');

const router = express.Router();

router.use(protect);
router.use(requireActiveSubscription);

router.post('/ask', authorize('Super Admin', 'Restaurant Admin', 'Manager'), askAssistant);
router.get('/inventory-forecast', authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Kitchen'), getInventoryForecast);

module.exports = router;
