const CashShift = require('../../models/CashShift.model');
const AuditLog = require('../../models/AuditLog.model');
const Order = require('../../models/Order.model');
const Invoice = require('../../models/Invoice.model');
const { assertBranchAccess } = require('../../utils/access-scope');

const getBranchId = (req) => req.body?.branchId || req.query?.branchId || req.user.branchId;
const round2 = (v) => Math.round(Number(v || 0) * 100) / 100;

const computeWindowSales = async (branchId, startDate, endDate = new Date()) => {
    const orders = await Order.find({
        branchId,
        createdAt: { $gte: startDate, $lte: endDate }
    }).select('_id total discount status paymentStatus').lean();

    const paidOrders = orders.filter((o) => o.paymentStatus === 'Paid');
    const cancelledOrders = orders.filter((o) => o.status === 'Cancelled').length;
    const paidOrderIds = paidOrders.map((o) => o._id);

    const invoices = paidOrderIds.length
        ? await Invoice.find({ orderId: { $in: paidOrderIds }, status: 'Paid' }).lean()
        : [];

    let cashSales = 0;
    let upiSales = 0;
    let cardSales = 0;
    let otherSales = 0;

    const invoicedIds = new Set();
    for (const inv of invoices) {
        invoicedIds.add(String(inv.orderId));
        if (inv.paymentMethod === 'Split' && Array.isArray(inv.splitPayments) && inv.splitPayments.length) {
            for (const part of inv.splitPayments) {
                const m = String(part.paymentMethod || '').toLowerCase();
                const amt = Number(part.amount || 0);
                if (m === 'cash') cashSales += amt;
                else if (m === 'upi') upiSales += amt;
                else if (m === 'card') cardSales += amt;
                else otherSales += amt;
            }
        } else {
            const m = String(inv.paymentMethod || 'Cash').toLowerCase();
            const amt = Number(inv.amount || 0);
            if (m === 'cash') cashSales += amt;
            else if (m === 'upi') upiSales += amt;
            else if (m === 'card') cardSales += amt;
            else otherSales += amt;
        }
    }

    // Fallback for any paid order without an invoice record
    for (const o of paidOrders) {
        if (!invoicedIds.has(String(o._id))) {
            cashSales += Number(o.total || 0);
        }
    }

    const totalSales = round2(cashSales + upiSales + cardSales + otherSales);
    const totalDiscounts = round2(paidOrders.reduce((s, o) => s + Number(o.discount || 0), 0));

    return {
        cashSales: round2(cashSales),
        upiSales: round2(upiSales),
        cardSales: round2(cardSales),
        otherSales: round2(otherSales),
        totalSales,
        totalDiscounts,
        totalOrders: paidOrders.length,
        cancelledOrders
    };
};

exports.getSummary = async (req, res, next) => {
    try {
        const branchId = getBranchId(req);
        if (!branchId) return res.status(400).json({ success: false, message: 'branchId is required' });
        await assertBranchAccess(req.user, branchId);

        const activeShift = await CashShift.findOne({ branchId, status: 'Open' }).sort({ openedAt: -1 }).lean();
        const startOfToday = new Date();
        startOfToday.setHours(0, 0, 0, 0);
        const windowStart = activeShift ? new Date(activeShift.openedAt) : startOfToday;

        const liveSales = await computeWindowSales(branchId, windowStart);
        const totalExpenses = activeShift
            ? round2((activeShift.expenses || []).reduce((s, e) => s + Number(e.amount || 0), 0))
            : 0;
        const netProfit = round2(liveSales.totalSales - totalExpenses);
        const openingCash = activeShift ? round2(activeShift.openingCash) : 0;
        const expectedClosingCash = round2(openingCash + liveSales.cashSales - totalExpenses);

        const [recentShifts, auditLogs] = await Promise.all([
            CashShift.find({ branchId, status: 'Closed' }).sort({ closedAt: -1 }).limit(15).lean(),
            AuditLog.find({ branchId }).sort({ createdAt: -1 }).limit(40).lean()
        ]);

        const zReportWhatsAppText = [
            `📊 *Mehmaan OS — Live Shift Summary*`,
            `Orders Paid: ${liveSales.totalOrders} | Cancelled: ${liveSales.cancelledOrders}`,
            `Total Sales: ₹${liveSales.totalSales.toFixed(0)}`,
            `Cash: ₹${liveSales.cashSales.toFixed(0)} | UPI: ₹${liveSales.upiSales.toFixed(0)} | Card: ₹${liveSales.cardSales.toFixed(0)}`,
            `Expenses: ₹${totalExpenses.toFixed(0)}`,
            `Net Profit (Sales - Expenses): ₹${netProfit.toFixed(0)}`,
            `Expected Drawer Cash: ₹${expectedClosingCash.toFixed(0)}`
        ].join('\n');

        res.status(200).json({
            success: true,
            data: {
                activeShift,
                liveSummary: {
                    windowStart,
                    openingCash,
                    ...liveSales,
                    totalExpenses,
                    netProfit,
                    expectedClosingCash,
                    zReportWhatsAppText
                },
                recentShifts,
                auditLogs
            }
        });
    } catch (error) {
        next(error);
    }
};

exports.openShift = async (req, res, next) => {
    try {
        const branchId = getBranchId(req);
        if (!branchId) return res.status(400).json({ success: false, message: 'branchId is required' });
        await assertBranchAccess(req.user, branchId);

        const existing = await CashShift.findOne({ branchId, status: 'Open' });
        if (existing) {
            return res.status(409).json({ success: false, message: 'A cash register shift is already open. Close it before opening a new one.' });
        }

        const openingCash = Math.max(0, round2(req.body.openingCash));
        const shift = await CashShift.create({
            branchId,
            status: 'Open',
            openedBy: req.user.id,
            openedByName: req.user.name || 'Owner',
            openedAt: new Date(),
            openingCash
        });

        await AuditLog.create({
            branchId,
            actorId: req.user.id,
            actorName: req.user.name || 'Owner',
            actorRole: req.user.role?.name || '',
            action: 'SHIFT_OPENED',
            entityId: String(shift._id),
            amount: openingCash,
            reason: `Opening cash ₹${openingCash.toFixed(0)}`
        });

        res.status(201).json({ success: true, data: shift });
    } catch (error) {
        next(error);
    }
};

exports.addExpense = async (req, res, next) => {
    try {
        const branchId = getBranchId(req);
        if (!branchId) return res.status(400).json({ success: false, message: 'branchId is required' });
        await assertBranchAccess(req.user, branchId);

        const shift = await CashShift.findOne({ branchId, status: 'Open' }).sort({ openedAt: -1 });
        if (!shift) {
            return res.status(400).json({ success: false, message: 'Open the cash register shift first before adding expenses.' });
        }

        const title = String(req.body.title || '').trim().slice(0, 120);
        const amount = round2(req.body.amount);
        const category = String(req.body.category || 'Supplies').trim().slice(0, 40);
        if (!title || amount <= 0) {
            return res.status(400).json({ success: false, message: 'Enter a valid expense description and amount > 0.' });
        }

        shift.expenses.push({
            title,
            amount,
            category,
            addedByName: req.user.name || 'Staff',
            addedAt: new Date()
        });
        await shift.save();

        await AuditLog.create({
            branchId,
            actorId: req.user.id,
            actorName: req.user.name || 'Staff',
            actorRole: req.user.role?.name || '',
            action: 'PETTY_EXPENSE',
            entityId: String(shift._id),
            amount,
            reason: `${category}: ${title}`
        });

        res.status(201).json({ success: true, data: shift });
    } catch (error) {
        next(error);
    }
};

exports.closeShift = async (req, res, next) => {
    try {
        const branchId = getBranchId(req);
        if (!branchId) return res.status(400).json({ success: false, message: 'branchId is required' });
        await assertBranchAccess(req.user, branchId);

        const shift = await CashShift.findOne({ branchId, status: 'Open' }).sort({ openedAt: -1 });
        if (!shift) {
            return res.status(400).json({ success: false, message: 'No open cash register shift found.' });
        }

        const now = new Date();
        const liveSales = await computeWindowSales(branchId, new Date(shift.openedAt), now);
        const totalExpenses = round2((shift.expenses || []).reduce((s, e) => s + Number(e.amount || 0), 0));
        const expectedClosingCash = round2(shift.openingCash + liveSales.cashSales - totalExpenses);
        const actualClosingCash = Math.max(0, round2(req.body.actualClosingCash));
        const variance = round2(actualClosingCash - expectedClosingCash);
        const notes = String(req.body.notes || '').trim().slice(0, 400);

        shift.status = 'Closed';
        shift.closedBy = req.user.id;
        shift.closedByName = req.user.name || 'Owner';
        shift.closedAt = now;
        shift.cashSales = liveSales.cashSales;
        shift.upiSales = liveSales.upiSales;
        shift.cardSales = liveSales.cardSales;
        shift.otherSales = liveSales.otherSales;
        shift.totalSales = liveSales.totalSales;
        shift.totalDiscounts = liveSales.totalDiscounts;
        shift.totalExpenses = totalExpenses;
        shift.totalOrders = liveSales.totalOrders;
        shift.cancelledOrders = liveSales.cancelledOrders;
        shift.expectedClosingCash = expectedClosingCash;
        shift.actualClosingCash = actualClosingCash;
        shift.variance = variance;
        shift.notes = notes;
        await shift.save();

        await AuditLog.create({
            branchId,
            actorId: req.user.id,
            actorName: req.user.name || 'Owner',
            actorRole: req.user.role?.name || '',
            action: 'SHIFT_CLOSED',
            entityId: String(shift._id),
            amount: actualClosingCash,
            reason: `Z-Report closed | Expected ₹${expectedClosingCash.toFixed(0)} | Actual ₹${actualClosingCash.toFixed(0)} | Diff ${variance >= 0 ? '+' : ''}₹${variance.toFixed(0)}${notes ? ` | ${notes}` : ''}`
        });

        const netProfit = round2(liveSales.totalSales - totalExpenses);
        const zReportWhatsAppText = [
            `🌙 *Mehmaan OS — Day-End Z-Report*`,
            `Closed by: ${shift.closedByName}`,
            `Orders Paid: ${liveSales.totalOrders} | Cancelled: ${liveSales.cancelledOrders}`,
            `Total Sales: ₹${liveSales.totalSales.toFixed(0)}`,
            `Cash: ₹${liveSales.cashSales.toFixed(0)} | UPI: ₹${liveSales.upiSales.toFixed(0)} | Card: ₹${liveSales.cardSales.toFixed(0)}`,
            `Expenses: ₹${totalExpenses.toFixed(0)}`,
            `Net Profit: ₹${netProfit.toFixed(0)}`,
            `Expected Cash: ₹${expectedClosingCash.toFixed(0)} | Actual: ₹${actualClosingCash.toFixed(0)}`,
            `Variance: ${variance >= 0 ? '+' : ''}₹${variance.toFixed(0)}`
        ].join('\n');

        res.status(200).json({ success: true, data: shift, zReportWhatsAppText });
    } catch (error) {
        next(error);
    }
};
