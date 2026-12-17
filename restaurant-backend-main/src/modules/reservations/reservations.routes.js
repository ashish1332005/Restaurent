const express = require('express');
const { getReservations, createReservation, updateReservationStatus } = require('./reservations.controller');
const { protect } = require('../../middlewares/auth.middleware');
const { authorize } = require('../../middlewares/rbac.middleware');
const { requireActiveSubscription } = require('../../middlewares/subscription.middleware');

const router = express.Router();

router.use(protect);
router.use(requireActiveSubscription);

router.route('/')
    .get(authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Cashier', 'Waiter'), getReservations)
    .post(authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Cashier', 'Waiter'), createReservation);

router.patch('/:id/status', authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Cashier', 'Waiter'), updateReservationStatus);

module.exports = router;
