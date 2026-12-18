const express = require('express');
const { createOrder, getOrders, updateOrderStatus, createBill, refundOrder, splitOrder, getKhataLedger, settleKhataBill, getKotReceipt, getBillReceipt, getWhatsAppBill, getDailyDigest } = require('./orders.controller');
const { protect } = require('../../middlewares/auth.middleware');
const { authorize } = require('../../middlewares/rbac.middleware');
const { requireActiveSubscription } = require('../../middlewares/subscription.middleware');

const router = express.Router();

router.use(protect);
router.use(requireActiveSubscription);

router.get('/daily-digest', authorize('Super Admin', 'Restaurant Admin', 'Manager'), getDailyDigest);
router.get('/khata', authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Cashier'), getKhataLedger);
router.post('/khata/:invoiceId/settle', authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Cashier'), settleKhataBill);

router.route('/')
    .post(authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Waiter', 'Cashier'), createOrder)
    .get(authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Waiter', 'Kitchen', 'Cashier'), getOrders);

router.route('/:id/status')
    .patch(authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Waiter', 'Kitchen', 'Cashier'), updateOrderStatus);

router.route('/:id/bill')
    .post(authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Cashier'), createBill);

router.post('/:id/split', authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Cashier', 'Waiter'), splitOrder);
router.post('/:id/refund', authorize('Super Admin', 'Restaurant Admin', 'Manager'), refundOrder);

router.get('/:id/kot-receipt', authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Kitchen', 'Waiter'), getKotReceipt);
router.get('/:id/bill-receipt', authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Cashier', 'Waiter'), getBillReceipt);
router.post('/:id/whatsapp-bill', authorize('Super Admin', 'Restaurant Admin', 'Manager', 'Cashier', 'Waiter'), getWhatsAppBill);

module.exports = router;