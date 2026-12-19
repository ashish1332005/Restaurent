const express = require('express');
const { getSalesOverview, getMenuPerformance, getCustomerInsights, getCustomerProfiles, getExecutiveDashboard, getHealthAndCosting, getBranchFeedback } = require('./reports.controller');
const { protect } = require('../../middlewares/auth.middleware');
const { authorize, requirePermission } = require('../../middlewares/rbac.middleware');
const { requireActiveSubscription } = require('../../middlewares/subscription.middleware');

const router = express.Router();

router.use(protect);
router.use(requireActiveSubscription);
router.use(authorize('Super Admin', 'Restaurant Admin', 'Manager'));
router.use(requirePermission('canViewReports', true));

router.get('/executive-dashboard', getExecutiveDashboard);
router.get('/health-and-costing', getHealthAndCosting);
router.get('/feedback', getBranchFeedback);
router.get('/sales', getSalesOverview);
router.get('/menu-performance', getMenuPerformance);
router.get('/customers', getCustomerInsights);
router.get('/customer-profiles', getCustomerProfiles);

module.exports = router;