const MenuItem = require('../models/MenuItem.model');
const Inventory = require('../models/Inventory.model');
const Order = require('../models/Order.model');
const AuditLog = require('../models/AuditLog.model');
const Branch = require('../models/Branch.model');
const User = require('../models/User.model');
const CashShift = require('../models/CashShift.model');
const { convertUnit } = require('../utils/unit-conversion');

const round2 = (v) => Math.round(Number(v || 0) * 100) / 100;

const computeDishCosting = (menuItems = [], inventoryMap = new Map(), soldMap = new Map()) => {
    const rows = [];
    for (const item of menuItems) {
        const sellingPrice = round2(item.basePrice || 0);
        const recipe = Array.isArray(item.recipe) ? item.recipe : [];
        let foodCost = 0;
        let linkedCount = 0;

        for (const line of recipe) {
            const invId = line.inventoryId ? String(line.inventoryId._id || line.inventoryId) : '';
            const inv = inventoryMap.get(invId);
            if (!inv) continue;
            const costPerUnit = Number(inv.costPerUnit || 0);
            const rawQty = Number(line.quantityPerServing || 0);
            const convertedQty = line.unit ? convertUnit(rawQty, line.unit, inv.unit) : rawQty;
            foodCost += convertedQty * costPerUnit;
            linkedCount += 1;
        }

        foodCost = round2(foodCost);
        const grossMargin = round2(sellingPrice - foodCost);
        const foodCostPct = sellingPrice > 0 && linkedCount > 0 ? round2((foodCost / sellingPrice) * 100) : null;
        let status = 'No Recipe';
        if (linkedCount > 0) {
            if (foodCost <= 0) status = 'Missing Cost';
            else if (foodCostPct <= 35) status = 'Healthy';
            else if (foodCostPct <= 45) status = 'Watch';
            else status = 'High Cost';
        }

        const sold = soldMap.get(String(item._id)) || { qty: 0, revenue: 0 };
        rows.push({
            menuItemId: item._id,
            name: item.name,
            sellingPrice,
            foodCost,
            grossMargin,
            foodCostPct,
            recipeIngredients: linkedCount,
            status,
            unitsSold: sold.qty,
            revenue: round2(sold.revenue),
            profitContribution: linkedCount > 0 ? round2(grossMargin * sold.qty) : null
        });
    }

    const rank = { 'High Cost': 0, Watch: 1, Healthy: 2, 'Missing Cost': 3, 'No Recipe': 4 };
    rows.sort((a, b) => (rank[a.status] - rank[b.status]) || (b.unitsSold - a.unitsSold));
    return rows;
};

const computeHealthScore = ({
    avgFoodCostPct = null,
    totalInventory = 0,
    healthyInventory = 0,
    totalOrders = 0,
    cancelledOrders = 0,
    uniqueCustomers = 0,
    repeatCustomers = 0
}) => {
    // 4 pillars x 25 points = 100 max
    let foodCostScore = 18; // neutral baseline when recipes aren't linked yet
    if (avgFoodCostPct !== null && Number.isFinite(avgFoodCostPct)) {
        if (avgFoodCostPct <= 30) foodCostScore = 25;
        else if (avgFoodCostPct <= 35) foodCostScore = 22;
        else if (avgFoodCostPct <= 42) foodCostScore = 17;
        else if (avgFoodCostPct <= 50) foodCostScore = 12;
        else foodCostScore = 6;
    }

    const inventoryScore = totalInventory > 0
        ? Math.round((healthyInventory / totalInventory) * 25)
        : 15;

    const cancelRate = totalOrders > 0 ? (cancelledOrders / totalOrders) * 100 : 0;
    let orderQualityScore = 25;
    if (cancelRate > 15) orderQualityScore = 8;
    else if (cancelRate > 10) orderQualityScore = 14;
    else if (cancelRate > 5) orderQualityScore = 19;
    else if (cancelRate > 2) orderQualityScore = 22;

    const repeatRate = uniqueCustomers > 0 ? (repeatCustomers / uniqueCustomers) * 100 : 0;
    let loyaltyScore = uniqueCustomers === 0 ? 12 : 10;
    if (repeatRate >= 40) loyaltyScore = 25;
    else if (repeatRate >= 25) loyaltyScore = 21;
    else if (repeatRate >= 15) loyaltyScore = 17;
    else if (repeatRate >= 5) loyaltyScore = 13;

    const total = Math.max(0, Math.min(100, foodCostScore + inventoryScore + orderQualityScore + loyaltyScore));
    const grade = total >= 85 ? 'Excellent' : total >= 70 ? 'Good' : total >= 50 ? 'Needs Attention' : 'Critical';

    return {
        total,
        grade,
        pillars: [
            { key: 'foodCost', label: 'Food Cost Control', score: foodCostScore, max: 25, metric: avgFoodCostPct !== null ? `${avgFoodCostPct}% avg` : 'Link recipes' },
            { key: 'inventory', label: 'Inventory Readiness', score: inventoryScore, max: 25, metric: totalInventory > 0 ? `${healthyInventory}/${totalInventory} healthy` : 'Add stock' },
            { key: 'quality', label: 'Order Accuracy', score: orderQualityScore, max: 25, metric: `${round2(cancelRate)}% cancelled` },
            { key: 'loyalty', label: 'Repeat Guests', score: loyaltyScore, max: 25, metric: `${round2(repeatRate)}% repeat` }
        ]
    };
};

const getBranchIntelligence = async (branchId, days = 30) => {
    const lookback = Math.min(90, Math.max(1, Number(days || 30)));
    const since = new Date(Date.now() - lookback * 24 * 60 * 60 * 1000);

    const [menuItems, inventory, orders, auditLogs, branchDoc, staffUsers, shifts] = await Promise.all([
        MenuItem.find({ branchId }).select('name basePrice recipe isAvailable').lean(),
        Inventory.find({ branchId }).select('ingredientName unit quantity threshold costPerUnit').lean(),
        Order.find({ branchId, createdAt: { $gte: since } }).select('items status paymentStatus total customerPhone').lean(),
        AuditLog.find({ branchId, createdAt: { $gte: since } }).select('actorName action amount').lean(),
        Branch.findById(branchId).select('monthlyFixedCost').lean(),
        User.find({ branchId, status: 'Active' }).select('monthlySalary').lean(),
        CashShift.find({ branchId, openedAt: { $gte: since } }).select('expenses').lean()
    ]);

    const invMap = new Map(inventory.map((i) => [String(i._id), i]));
    const soldMap = new Map();
    const guestVisits = new Map();
    let cancelledOrders = 0;
    let totalRevenue = 0;

    for (const o of orders) {
        if (o.status === 'Cancelled') {
            cancelledOrders += 1;
            continue;
        }
        if (o.paymentStatus !== 'Paid') continue;
        totalRevenue += Number(o.total || 0);
        if (o.customerPhone) {
            guestVisits.set(o.customerPhone, (guestVisits.get(o.customerPhone) || 0) + 1);
        }
        for (const line of o.items || []) {
            const id = String(line.menuItem || '');
            if (!id) continue;
            const prev = soldMap.get(id) || { qty: 0, revenue: 0 };
            const qty = Number(line.quantity || 1);
            prev.qty += qty;
            prev.revenue += Number(line.price || 0) * qty;
            soldMap.set(id, prev);
        }
    }

    const foodCosting = computeDishCosting(menuItems, invMap, soldMap);
    const costedDishes = foodCosting.filter((d) => d.foodCostPct !== null && d.foodCost > 0);
    const avgFoodCostPct = costedDishes.length
        ? round2(costedDishes.reduce((s, d) => s + d.foodCostPct, 0) / costedDishes.length)
        : null;

    const healthyInventory = inventory.filter((i) => Number(i.quantity || 0) > Number(i.threshold || 0)).length;
    const uniqueCustomers = guestVisits.size;
    const repeatCustomers = [...guestVisits.values()].filter((v) => v > 1).length;

    const healthScore = computeHealthScore({
        avgFoodCostPct,
        totalInventory: inventory.length,
        healthyInventory,
        totalOrders: orders.length,
        cancelledOrders,
        uniqueCustomers,
        repeatCustomers
    });

    // Staff activity summary from immutable audit logs
    const staffMap = new Map();
    for (const log of auditLogs) {
        const name = String(log.actorName || 'Staff').trim();
        const cur = staffMap.get(name) || { name, actions: 0, cancels: 0, cancelAmount: 0, refunds: 0 };
        cur.actions += 1;
        if (log.action === 'ORDER_CANCELLED') {
            cur.cancels += 1;
            cur.cancelAmount = round2(cur.cancelAmount + Number(log.amount || 0));
        }
        if (log.action === 'ORDER_REFUNDED') cur.refunds += 1;
        staffMap.set(name, cur);
    }
    const staffIntelligence = [...staffMap.values()].sort((a, b) => b.actions - a.actions).slice(0, 10);

    // Actionable AI recommendations
    const smartAlerts = [];
    const highCost = foodCosting.filter((d) => d.status === 'High Cost');
    if (highCost.length) {
        smartAlerts.push({
            level: 'warning',
            title: `${highCost.length} dish(es) have >45% food cost`,
            action: `Review price/portion for ${highCost.slice(0, 2).map((d) => `${d.name} (${d.foodCostPct}%)`).join(', ')}.`
        });
    }
    const lowStockCount = inventory.length - healthyInventory;
    if (lowStockCount > 0) {
        smartAlerts.push({
            level: 'danger',
            title: `${lowStockCount} ingredient(s) below low-stock threshold`,
            action: 'Open Inventory → AI Stock Forecast to create a suggested Purchase Order.'
        });
    }
    const uncostedCount = foodCosting.filter((d) => d.status === 'No Recipe').length;
    if (uncostedCount > 0) {
        smartAlerts.push({
            level: 'info',
            title: `${uncostedCount} menu dish(es) don't have recipes linked yet`,
            action: 'Link ingredients in Inventory → Recipe Management to track live profit & auto-deduction.'
        });
    }
    if (healthScore.total >= 80 && !smartAlerts.length) {
        smartAlerts.push({
            level: 'success',
            title: 'Operations running smoothly!',
            action: 'Your food cost, stock levels, and order accuracy are all healthy.'
        });
    }

    const cogs = round2(foodCosting.reduce((s, d) => s + (d.recipeIngredients > 0 ? d.foodCost * d.unitsSold : 0), 0));
    const revenue = round2(totalRevenue);
    const grossProfit = round2(revenue - cogs);
    const pettyExpenses = round2(shifts.reduce((s, sh) => s + (sh.expenses || []).reduce((eSum, e) => eSum + Number(e.amount || 0), 0), 0));
    const monthlyFixedCost = round2(branchDoc?.monthlyFixedCost || 0);
    const monthlyPayroll = round2(staffUsers.reduce((s, u) => s + Number(u.monthlySalary || 0), 0));
    const fixedCostProrated = round2((monthlyFixedCost / 30) * lookback);
    const salaryProrated = round2((monthlyPayroll / 30) * lookback);
    const estimatedNetProfit = round2(grossProfit - pettyExpenses - fixedCostProrated - salaryProrated);

    return {
        lookbackDays: lookback,
        healthScore,
        avgFoodCostPct,
        trueProfit: {
            revenue,
            cogs,
            grossProfit,
            pettyExpenses,
            monthlyFixedCost,
            monthlyPayroll,
            fixedCostProrated,
            salaryProrated,
            estimatedNetProfit
        },
        foodCosting: foodCosting.slice(0, 40),
        staffIntelligence,
        smartAlerts
    };
};

module.exports = { computeDishCosting, computeHealthScore, getBranchIntelligence };
