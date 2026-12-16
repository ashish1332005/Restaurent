const express = require('express');
const { getInventory, updateStock, getMovements, getPurchaseOrders, createPurchaseOrder, receivePurchaseOrder } = require('./inventory.controller');
const { protect } = require('../../middlewares/auth.middleware');
const { authorize } = require('../../middlewares/rbac.middleware');
const { requireActiveSubscription } = require('../../middlewares/subscription.middleware');

const router = express.Router();

router.use(protect);
router.use(requireActiveSubscription);
router.use(authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Kitchen'));

router.get('/movements', getMovements);
router.route('/purchase-orders')
    .get(getPurchaseOrders)
    .post(createPurchaseOrder);
router.post('/purchase-orders/:id/receive', receivePurchaseOrder);

router.route('/')
    .get(getInventory)
    .patch(updateStock);

module.exports = router;

