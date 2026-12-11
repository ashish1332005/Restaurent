const express = require('express');
const { getSummary, openShift, addExpense, closeShift } = require('./cash-register.controller');
const { protect } = require('../../middlewares/auth.middleware');
const { authorize } = require('../../middlewares/rbac.middleware');
const { requireActiveSubscription } = require('../../middlewares/subscription.middleware');

const router = express.Router();

router.use(protect);
router.use(requireActiveSubscription);

router.get('/summary', authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Cashier'), getSummary);
router.post('/open', authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Cashier'), openShift);
router.post('/expense', authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Cashier'), addExpense);
router.post('/close', authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Cashier'), closeShift);

module.exports = router;
