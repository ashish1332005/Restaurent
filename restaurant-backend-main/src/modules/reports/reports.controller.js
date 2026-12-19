const Order = require('../../models/Order.model');
const Invoice = require('../../models/Invoice.model');
const Branch = require('../../models/Branch.model');
const CashShift = require('../../models/CashShift.model');
const RestaurantCustomer = require('../../models/RestaurantCustomer.model');
const { assertBranchAccess, assertRestaurantAccess, isSuperAdmin } = require('../../utils/access-scope');

const toDate = (value, label) => {
    if (!value) return null;
    const date = new Date(value);
    if (Number.isNaN(date.getTime())) {
        const error = new Error(`Invalid ${label}`);
        error.statusCode = 400;
        throw error;
    }
    return date;
};

const getReportQuery = async (req) => {
    const branchId = req.query.branchId || req.user.branchId;
    if (!branchId && !isSuperAdmin(req.user)) {
        const error = new Error('branchId is required');
        error.statusCode = 400;
        throw error;
    }
    if (branchId) await assertBranchAccess(req.user, branchId);
    const query = { paymentStatus: 'Paid' };
    if (branchId) query.branchId = branchId;
    const startDate = toDate(req.query.startDate, 'startDate');
    const endDate = toDate(req.query.endDate, 'endDate');
    if (startDate && endDate && endDate < startDate) {
        const error = new Error('endDate must be after startDate');
        error.statusCode = 400;
        throw error;
    }
    if (startDate || endDate) query.createdAt = { ...(startDate ? { $gte: startDate } : {}), ...(endDate ? { $lte: endDate } : {}) };
    return query;
};

const parseLimit = (value, fallback = 10) => {
    const parsed = Number.parseInt(value, 10);
    return Number.isInteger(parsed) && parsed > 0 ? Math.min(parsed, 100) : fallback;
};

const maskPhone = (phone) => phone ? `******${String(phone).slice(-4)}` : '';

exports.getSalesOverview = async (req, res, next) => {
    try {
        const query = await getReportQuery(req);
        const [summary] = await Order.aggregate([{ $match: query }, { $group: { _id: null, totalSales: { $sum: '$total' }, totalOrders: { $sum: 1 }, averageOrderValue: { $avg: '$total' } } }]);
        res.status(200).json({ success: true, data: summary ? { totalSales: summary.totalSales, totalOrders: summary.totalOrders, averageOrderValue: Math.round(summary.averageOrderValue * 100) / 100 } : { totalSales: 0, totalOrders: 0, averageOrderValue: 0 } });
    } catch (error) {
        next(error);
    }
};

exports.getMenuPerformance = async (req, res, next) => {
    try {
        const query = await getReportQuery(req);
        const limit = parseLimit(req.query.limit);
        const rows = await Order.aggregate([
            { $match: query },
            { $unwind: '$items' },
            { $group: { _id: '$items.menuItem', quantitySold: { $sum: '$items.quantity' }, revenue: { $sum: { $multiply: ['$items.quantity', '$items.price'] } }, orderCount: { $sum: 1 } } },
            { $lookup: { from: 'menuitems', localField: '_id', foreignField: '_id', as: 'menuItem' } },
            { $unwind: { path: '$menuItem', preserveNullAndEmptyArrays: true } },
            { $project: { _id: 0, menuItemId: '$_id', name: { $ifNull: ['$menuItem.name', 'Deleted menu item'] }, quantitySold: 1, revenue: { $round: ['$revenue', 2] }, orderCount: 1 } },
            { $facet: { bestSelling: [{ $sort: { quantitySold: -1, revenue: -1 } }, { $limit: limit }], lowSelling: [{ $sort: { quantitySold: 1, revenue: 1 } }, { $limit: limit }] } }
        ]);
        res.status(200).json({ success: true, data: rows[0] || { bestSelling: [], lowSelling: [] } });
    } catch (error) {
        next(error);
    }
};

exports.getCustomerInsights = async (req, res, next) => {
    try {
        const query = await getReportQuery(req);
        const limit = parseLimit(req.query.limit, 200);
        const customerQuery = { ...query, customerPhone: { $ne: '' } };
        const [customers, favorites] = await Promise.all([
            Order.aggregate([
                { $match: customerQuery },
                { $group: { _id: '$customerPhone', name: { $last: '$customerName' }, visitCount: { $sum: 1 }, totalSpending: { $sum: '$total' }, averageBill: { $avg: '$total' }, lastVisit: { $max: '$createdAt' } } },
                { $sort: { visitCount: -1, totalSpending: -1 } },
                { $limit: limit }
            ]),
            Order.aggregate([
                { $match: customerQuery },
                { $unwind: '$items' },
                { $group: { _id: { phone: '$customerPhone', menuItem: '$items.menuItem' }, quantity: { $sum: '$items.quantity' } } },
                { $sort: { '_id.phone': 1, quantity: -1 } },
                { $group: { _id: '$_id.phone', menuItem: { $first: '$_id.menuItem' }, quantity: { $first: '$quantity' } } },
                { $lookup: { from: 'menuitems', localField: 'menuItem', foreignField: '_id', as: 'menuItemData' } },
                { $unwind: { path: '$menuItemData', preserveNullAndEmptyArrays: true } },
                { $project: { _id: 0, phone: '$_id', favoriteDish: { $ifNull: ['$menuItemData.name', 'Deleted menu item'] }, favoriteDishQuantity: '$quantity' } }
            ])
        ]);
        const favoriteByPhone = new Map(favorites.map((entry) => [entry.phone, entry]));
        const data = customers.map((customer) => ({ name: customer.name || 'Guest', phone: String(customer._id || ''), visitCount: customer.visitCount, totalSpending: Math.round(customer.totalSpending * 100) / 100, averageBill: Math.round(customer.averageBill * 100) / 100, lastVisit: customer.lastVisit, favoriteDish: favoriteByPhone.get(customer._id)?.favoriteDish || null, favoriteDishQuantity: favoriteByPhone.get(customer._id)?.favoriteDishQuantity || 0 }));
        res.status(200).json({ success: true, data });
    } catch (error) {
        next(error);
    }
};
const escapeRegExp = (value) => value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

exports.getCustomerProfiles = async (req, res, next) => {
    try {
        const restaurantId = req.query.restaurantId || req.user.restaurantId;
        if (!restaurantId) return res.status(400).json({ success: false, message: 'restaurantId is required' });
        await assertRestaurantAccess(req.user, restaurantId);
        const query = { restaurantId };
        const branchId = req.query.branchId || (!isSuperAdmin(req.user) && req.user.role?.name !== 'Restaurant Admin' ? req.user.branchId : null);
        if (branchId) {
            await assertBranchAccess(req.user, branchId);
            query.lastBranchId = branchId;
        }
        const segment = String(req.query.segment || '').trim().toLowerCase();
        if (segment === 'regular') query.paidOrderCount = { $gte: Math.max(1, Number.parseInt(req.query.minOrders, 10) || 3) };
        if (segment === 'high_spender') query.totalSpending = { $gte: Math.max(1, Number(req.query.minSpend) || 5000) };
        if (segment === 'inactive') {
            const inactiveDays = Math.min(3650, Math.max(1, Number.parseInt(req.query.inactiveDays, 10) || 30));
            query.lastVisitAt = { $lte: new Date(Date.now() - inactiveDays * 24 * 60 * 60 * 1000) };
        }
        if (segment && !['regular', 'high_spender', 'inactive'].includes(segment)) return res.status(400).json({ success: false, message: 'Invalid customer segment' });
        const search = String(req.query.search || '').trim().slice(0, 80);
        if (search) query.name = new RegExp(escapeRegExp(search), 'i');
        const page = Math.max(1, Number.parseInt(req.query.page, 10) || 1);
        const limit = parseLimit(req.query.limit, 200);
        const [total, customers] = await Promise.all([
            RestaurantCustomer.countDocuments(query),
            RestaurantCustomer.find(query).sort({ lastVisitAt: -1, totalSpending: -1 }).skip((page - 1) * limit).limit(limit).lean()
        ]);
        const data = customers.map((customer) => ({
            id: customer._id,
            name: customer.name,
            phone: maskPhone(customer.phone),
            paidOrderCount: customer.paidOrderCount,
            totalSpending: customer.totalSpending,
            averageBill: customer.averageBill,
            firstVisitAt: customer.firstVisitAt,
            lastVisitAt: customer.lastVisitAt,
            favoriteDish: customer.favoriteDish || null,
            favoriteDishQuantity: customer.favoriteDishQuantity || 0
        }));
        res.status(200).json({ success: true, count: data.length, pagination: { page, limit, total, totalPages: Math.ceil(total / limit) }, data });
    } catch (error) {
        next(error);
    }
};

const round2 = (v) => Math.round(Number(v || 0) * 100) / 100;

exports.getExecutiveDashboard = async (req, res, next) => {
    try {
        const allOutlets = String(req.query.allOutlets || '').toLowerCase() === 'true';
        const roleName = req.user.role?.name;
        const canAllOutlets = allOutlets && (isSuperAdmin(req.user) || roleName === 'Restaurant Admin');

        let branchIds = [];
        let branchNameById = new Map();

        if (canAllOutlets && req.user.restaurantId) {
            const branches = await Branch.find({ restaurantId: req.user.restaurantId }).select('_id name').lean();
            branchIds = branches.map((b) => b._id);
            branchNameById = new Map(branches.map((b) => [String(b._id), b.name || 'Outlet']));
        } else {
            const branchId = req.query.branchId || req.user.branchId;
            if (!branchId && !isSuperAdmin(req.user)) {
                return res.status(400).json({ success: false, message: 'branchId is required' });
            }
            if (branchId) {
                await assertBranchAccess(req.user, branchId);
                const branch = await Branch.findById(branchId).select('_id name').lean();
                branchIds = [branchId];
                branchNameById.set(String(branchId), branch?.name || 'Main Branch');
            }
        }

        const endDate = toDate(req.query.endDate, 'endDate') || new Date();
        const startDate = toDate(req.query.startDate, 'startDate') || new Date(endDate.getTime() - 30 * 24 * 60 * 60 * 1000);
        if (endDate < startDate) {
            return res.status(400).json({ success: false, message: 'endDate must be after startDate' });
        }

        const baseFilter = {
            ...(branchIds.length ? { branchId: { $in: branchIds } } : {}),
            createdAt: { $gte: startDate, $lte: endDate }
        };

        const [orders, shifts] = await Promise.all([
            Order.find(baseFilter)
                .populate({ path: 'items.menuItem', select: 'name categoryId', populate: { path: 'categoryId', select: 'name' } })
                .sort({ createdAt: 1 })
                .lean(),
            CashShift.find({
                ...(branchIds.length ? { branchId: { $in: branchIds } } : {}),
                openedAt: { $gte: startDate, $lte: endDate }
            }).select('expenses').lean()
        ]);

        const paidOrders = orders.filter((o) => o.paymentStatus === 'Paid');
        const cancelledOrders = orders.filter((o) => o.status === 'Cancelled');
        const paidIds = paidOrders.map((o) => o._id);
        const invoices = paidIds.length
            ? await Invoice.find({ orderId: { $in: paidIds }, status: 'Paid' }).lean()
            : [];

        let totalSales = 0;
        let netSales = 0;
        let totalTax = 0;
        let totalDiscounts = 0;
        let complimentaryCount = 0;

        const orderTypeBreakdown = {
            'Dine-In': { count: 0, total: 0 },
            Takeaway: { count: 0, total: 0 },
            Delivery: { count: 0, total: 0 }
        };
        const categoryMap = new Map();
        const taxByDay = new Map();
        const outletMap = new Map();
        const discountOrders = [];
        const rangeMs = endDate.getTime() - startDate.getTime();
        const useHourly = rangeMs <= 48 * 60 * 60 * 1000;
        const trendMap = new Map();

        // Phone visit count across all paid orders in period
        const phoneCountMap = new Map();
        const phoneFirstDayMap = new Map();

        for (const o of paidOrders) {
            const oTotal = Number(o.total || 0);
            const oSub = Number(o.subTotal || 0);
            const oTax = Number(o.tax || 0);
            const oDisc = Number(o.discount || 0);
            totalSales += oTotal;
            netSales += Math.max(0, oSub - oDisc);
            totalTax += oTax;
            totalDiscounts += oDisc;
            if (oTotal === 0 && oSub > 0) complimentaryCount += 1;

            const typeKey = orderTypeBreakdown[o.orderType] ? o.orderType : 'Dine-In';
            orderTypeBreakdown[typeKey].count += 1;
            orderTypeBreakdown[typeKey].total = round2(orderTypeBreakdown[typeKey].total + oTotal);

            const bId = String(o.branchId);
            const curOutlet = outletMap.get(bId) || { branchId: bId, branchName: branchNameById.get(bId) || 'Branch', orders: 0, sales: 0 };
            curOutlet.orders += 1;
            curOutlet.sales = round2(curOutlet.sales + oTotal);
            outletMap.set(bId, curOutlet);

            const created = new Date(o.createdAt);
            const dayKey = created.toISOString().slice(0, 10);
            const trendKey = useHourly
                ? `${String(created.getHours()).padStart(2, '0')}:00`
                : dayKey.slice(5);
            const tBucket = trendMap.get(trendKey) || { label: trendKey, total: 0, orders: 0 };
            tBucket.total = round2(tBucket.total + oTotal);
            tBucket.orders += 1;
            trendMap.set(trendKey, tBucket);

            const taxRow = taxByDay.get(dayKey) || { date: dayKey, orders: 0, taxableValue: 0, cgst: 0, sgst: 0, totalTax: 0, grandTotal: 0 };
            const cgst = round2(oTax / 2);
            const sgst = round2(oTax - cgst);
            taxRow.orders += 1;
            taxRow.taxableValue = round2(taxRow.taxableValue + Math.max(0, oSub - oDisc));
            taxRow.cgst = round2(taxRow.cgst + cgst);
            taxRow.sgst = round2(taxRow.sgst + sgst);
            taxRow.totalTax = round2(taxRow.totalTax + oTax);
            taxRow.grandTotal = round2(taxRow.grandTotal + oTotal);
            taxByDay.set(dayKey, taxRow);

            if (oDisc > 0 && discountOrders.length < 40) {
                discountOrders.push({
                    orderId: String(o._id).slice(-6).toUpperCase(),
                    date: dayKey,
                    customerName: o.customerName || 'Guest',
                    couponCode: o.couponCode || 'Manual',
                    discount: round2(oDisc),
                    total: round2(oTotal),
                    orderType: typeKey
                });
            }

            if (o.customerPhone) {
                const ph = String(o.customerPhone).trim();
                phoneCountMap.set(ph, (phoneCountMap.get(ph) || 0) + 1);
                if (!phoneFirstDayMap.has(ph)) phoneFirstDayMap.set(ph, dayKey);
            }

            for (const line of o.items || []) {
                const catName = line.menuItem?.categoryId?.name || 'Uncategorized';
                const qty = Number(line.quantity || 1);
                const amt = Number(line.price || 0) * qty;
                const prev = categoryMap.get(catName) || { category: catName, qty: 0, sales: 0 };
                prev.qty += qty;
                prev.sales = round2(prev.sales + amt);
                categoryMap.set(catName, prev);
            }
        }

        const paymentBreakdown = { Cash: 0, UPI: 0, Card: 0, Wallet: 0, Other: 0 };
        const invoicedIds = new Set();
        for (const inv of invoices) {
            invoicedIds.add(String(inv.orderId));
            if (inv.paymentMethod === 'Split' && Array.isArray(inv.splitPayments) && inv.splitPayments.length) {
                for (const part of inv.splitPayments) {
                    const key = paymentBreakdown[part.paymentMethod] !== undefined ? part.paymentMethod : 'Other';
                    paymentBreakdown[key] = round2(paymentBreakdown[key] + Number(part.amount || 0));
                }
            } else {
                const key = paymentBreakdown[inv.paymentMethod] !== undefined ? inv.paymentMethod : 'Other';
                paymentBreakdown[key] = round2(paymentBreakdown[key] + Number(inv.amount || 0));
            }
        }
        for (const o of paidOrders) {
            if (!invoicedIds.has(String(o._id))) {
                paymentBreakdown.Cash = round2(paymentBreakdown.Cash + Number(o.total || 0));
            }
        }

        const cancelledAmount = round2(cancelledOrders.reduce((s, o) => s + Number(o.total || 0), 0));
        const pettyExpenses = round2(
            shifts.reduce((s, sh) => s + (sh.expenses || []).reduce((es, e) => es + Number(e.amount || 0), 0), 0)
        );

        const totalCatSales = [...categoryMap.values()].reduce((s, c) => s + c.sales, 0) || 1;
        const categorySales = [...categoryMap.values()]
            .map((c) => ({ ...c, sharePct: round2((c.sales / totalCatSales) * 100) }))
            .sort((a, b) => b.sales - a.sales);

        let repeatCustomers = 0;
        let newCustomers = 0;
        const newByDay = new Map();
        for (const [ph, cnt] of phoneCountMap.entries()) {
            if (cnt > 1) repeatCustomers += 1;
            else newCustomers += 1;
            const dKey = phoneFirstDayMap.get(ph);
            if (dKey) newByDay.set(dKey, (newByDay.get(dKey) || 0) + 1);
        }

        const last7DaysNew = [];
        for (let i = 6; i >= 0; i -= 1) {
            const d = new Date(endDate.getTime() - i * 24 * 60 * 60 * 1000);
            const iso = d.toISOString().slice(0, 10);
            last7DaysNew.push({ label: iso.slice(5), count: newByDay.get(iso) || 0 });
        }

        const cgstTotal = round2(totalTax / 2);
        const sgstTotal = round2(totalTax - cgstTotal);

        res.status(200).json({
            success: true,
            data: {
                allOutlets: canAllOutlets,
                summary: {
                    totalSales: round2(totalSales),
                    netSales: round2(netSales),
                    totalTax: round2(totalTax),
                    cgst: cgstTotal,
                    sgst: sgstTotal,
                    totalDiscounts: round2(totalDiscounts),
                    totalOrders: paidOrders.length,
                    averageOrderValue: paidOrders.length ? round2(totalSales / paidOrders.length) : 0
                },
                paymentBreakdown,
                orderTypeBreakdown,
                salesTrend: [...trendMap.values()],
                revenueLeakage: {
                    cancelledCount: cancelledOrders.length,
                    cancelledAmount,
                    totalDiscounts: round2(totalDiscounts),
                    complimentaryCount,
                    pettyExpenses
                },
                categorySales,
                taxBifurcation: [...taxByDay.values()].sort((a, b) => b.date.localeCompare(a.date)),
                discountOrders,
                outletComparison: [...outletMap.values()].sort((a, b) => b.sales - a.sales),
                crmStats: {
                    totalUniqueCustomers: phoneCountMap.size,
                    newCustomers,
                    repeatCustomers,
                    last7DaysNew
                }
            }
        });
    } catch (error) {
        next(error);
    }
};

exports.getHealthAndCosting = async (req, res, next) => {
    try {
        const branchId = req.query.branchId || req.user.branchId;
        if (!branchId) return res.status(400).json({ success: false, message: 'branchId is required' });
        await assertBranchAccess(req.user, branchId);
        const days = Math.min(90, Math.max(1, Number(req.query.days || 30)));
        const { getBranchIntelligence } = require('../../services/intelligence.service');
        const data = await getBranchIntelligence(branchId, days);
        res.status(200).json({ success: true, data });
    } catch (error) {
        next(error);
    }
};

exports.getBranchFeedback = async (req, res, next) => {
    try {
        const branchId = req.query.branchId || req.user.branchId;
        if (!branchId) return res.status(400).json({ success: false, message: 'branchId is required' });
        await assertBranchAccess(req.user, branchId);
        const Feedback = require('../../models/Feedback.model');
        const records = await Feedback.find({ branchId })
            .sort({ createdAt: -1 })
            .limit(100)
            .lean();
        const totalCount = records.length;
        const avgRating = totalCount
            ? Math.round((records.reduce((s, r) => s + Number(r.rating || 0), 0) / totalCount) * 10) / 10
            : 0;
        res.status(200).json({
            success: true,
            data: { avgRating, totalCount, feedbacks: records }
        });
    } catch (error) {
        next(error);
    }
};