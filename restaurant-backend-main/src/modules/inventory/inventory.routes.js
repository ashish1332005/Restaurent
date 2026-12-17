const express = require('express');
const { getInventory, updateStock, getMovements, getPurchaseOrders, createPurchaseOrder, receivePurchaseOrder, smartParseInventory, bulkImportInventory, getSuppliers, createSupplier, deleteSupplier } = require('./inventory.controller');
const { protect } = require('../../middlewares/auth.middleware');
const { authorize } = require('../../middlewares/rbac.middleware');
const { requireActiveSubscription } = require('../../middlewares/subscription.middleware');

const router = express.Router();

router.use(protect);
router.use(requireActiveSubscription);
router.use(authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Kitchen'));

router.get('/movements', getMovements);
router.post('/smart-parse', smartParseInventory);
router.post('/bulk-import', bulkImportInventory);
router.route('/suppliers')
    .get(getSuppliers)
    .post(createSupplier);
router.delete('/suppliers/:id', deleteSupplier);
router.route('/purchase-orders')
    .get(getPurchaseOrders)
    .post(createPurchaseOrder);
router.post('/purchase-orders/:id/receive', receivePurchaseOrder);

router.route('/')
    .get(getInventory)
    .patch(updateStock);

module.exports = router;

