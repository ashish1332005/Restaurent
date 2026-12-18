const mongoose = require('mongoose');
const Order = require('../../models/Order.model');
const Table = require('../../models/Table.model');
const MenuItem = require('../../models/MenuItem.model');
const Invoice = require('../../models/Invoice.model');
const InvoiceCounter = require('../../models/InvoiceCounter.model');
const TableSession = require('../../models/TableSession.model');
const Inventory = require('../../models/Inventory.model');
const InventoryMovement = require('../../models/InventoryMovement.model');
const AuditLog = require('../../models/AuditLog.model');
const socketService = require('../../services/socket.service');
const { assertBranchAccess, isSuperAdmin } = require('../../utils/access-scope');
const { convertUnit } = require('../../utils/unit-conversion');
const { hasPermission } = require('../../middlewares/rbac.middleware');
const { recordPaidCustomerOrder } = require('../../services/customer-loyalty.service');

const getRequestedBranchId = (req) => req.body?.branchId || req.query?.branchId || req.user.branchId;
const staffRoles = new Set(['Super Admin', 'Restaurant Admin', 'Manager', 'Waiter', 'Cashier']);

const canChangeStatus = (roleName, from, to) => {
    if (roleName === 'Super Admin' || roleName === 'Restaurant Admin' || roleName === 'Manager') {
        return to !== 'Paid' && from !== 'Paid';
    }
    if (roleName === 'Cashier') return to === 'Cancelled' && from !== 'Paid' && from !== 'Cancelled';
    if (roleName === 'Kitchen') return (from === 'Pending' || from === 'Accepted') && to === 'Preparing' || from === 'Preparing' && to === 'Ready';
    if (roleName === 'Waiter') return from === 'Pending' && to === 'Accepted' || from === 'Ready' && to === 'Served' || from === 'Served' && to === 'Bill Requested';
    return false;
};

const startPreparingWithInventory = async (orderId, userId) => {
    const session = await mongoose.startSession();
    let preparedOrder;
    const lowStock = [];
    try {
        await session.withTransaction(async () => {
            const current = await Order.findById(orderId).session(session);
            if (!current) {
                const error = new Error('Order not found'); error.statusCode = 404; throw error;
            }
            if (current.inventoryConsumed) {
                current.status = 'Preparing';
                await current.save({ session });
                preparedOrder = current;
                return;
            }
            const itemQuantities = new Map();
            for (const line of current.items) {
                const id = String(line.menuItem);
                itemQuantities.set(id, (itemQuantities.get(id) || 0) + Number(line.quantity || 0));
            }
            const menuItems = await MenuItem.find({ _id: { $in: [...itemQuantities.keys()] }, branchId: current.branchId }).select('recipe').session(session).lean();
            const requirements = new Map();
            const rawReqLines = [];
            for (const menuItem of menuItems) {
                const servings = itemQuantities.get(String(menuItem._id)) || 0;
                for (const recipeLine of menuItem.recipe || []) {
                    rawReqLines.push({
                        inventoryId: String(recipeLine.inventoryId),
                        qty: Number(recipeLine.quantityPerServing) * servings,
                        unit: recipeLine.unit || ''
                    });
                }
            }
            if (rawReqLines.length) {
                const invIds = [...new Set(rawReqLines.map((r) => r.inventoryId))];
                const inventory = await Inventory.find({ _id: { $in: invIds }, branchId: current.branchId }).session(session);
                const byId = new Map(inventory.map((record) => [String(record._id), record]));
                for (const r of rawReqLines) {
                    const rec = byId.get(r.inventoryId);
                    const converted = rec && r.unit ? convertUnit(r.qty, r.unit, rec.unit) : r.qty;
                    requirements.set(r.inventoryId, Math.round(((requirements.get(r.inventoryId) || 0) + converted) * 10000) / 10000);
                }
                for (const [inventoryId, needed] of requirements) {
                    const record = byId.get(inventoryId);
                    if (!record || record.quantity < needed) {
                        const error = new Error(`${record?.ingredientName || 'Recipe ingredient'} has insufficient stock`);
                        error.statusCode = 409;
                        throw error;
                    }
                }
                for (const [inventoryId, needed] of requirements) {
                    const record = byId.get(inventoryId);
                    record.quantity = Math.round((record.quantity - needed) * 10000) / 10000;
                    await record.save({ session });
                    if (record.quantity <= record.threshold) lowStock.push(record.toObject());
                    await InventoryMovement.create([{
                        branchId: current.branchId, inventoryId: record._id, ingredientName: record.ingredientName,
                        type: 'Order Consumption', quantityDelta: -needed, balanceAfter: record.quantity,
                        unit: record.unit, reason: `Automatic recipe consumption for order ${current._id}`,
                        orderId: current._id, createdBy: userId
                    }], { session });
                }
            }
            current.inventoryConsumed = true;
            current.status = 'Preparing';
            await current.save({ session });
            preparedOrder = current;
        });
        for (const record of lowStock) {
            try { socketService.getIo().to(`branch_${record.branchId}`).emit('inventoryAlert', record); } catch (_) {}
        }
        return preparedOrder;
    } finally {
        await session.endSession();
    }
};

const restockInventoryForOrder = async (order, userId) => {
    if (!order.inventoryConsumed) return;
    const session = await mongoose.startSession();
    try {
        await session.withTransaction(async () => {
            const itemQuantities = new Map();
            for (const line of order.items) {
                const id = String(line.menuItem);
                itemQuantities.set(id, (itemQuantities.get(id) || 0) + Number(line.quantity || 0));
            }
            const menuItems = await MenuItem.find({ _id: { $in: [...itemQuantities.keys()] }, branchId: order.branchId }).select('recipe').session(session).lean();
            for (const menuItem of menuItems) {
                const servings = itemQuantities.get(String(menuItem._id)) || 0;
                for (const recipeLine of menuItem.recipe || []) {
                    const inventoryId = String(recipeLine.inventoryId);
                    const record = await Inventory.findById(inventoryId).session(session);
                    if (record) {
                        const rawAmt = Number(recipeLine.quantityPerServing) * servings;
                        const restockAmount = recipeLine.unit ? convertUnit(rawAmt, recipeLine.unit, record.unit) : rawAmt;
                        record.quantity = Math.round((record.quantity + restockAmount) * 10000) / 10000;
                        await record.save({ session });
                        await InventoryMovement.create([{
                            branchId: order.branchId,
                            inventoryId: record._id,
                            ingredientName: record.ingredientName,
                            type: 'Correction',
                            quantityDelta: restockAmount,
                            balanceAfter: record.quantity,
                            unit: record.unit,
                            reason: `Order ${order._id} cancelled restock`,
                            orderId: order._id,
                            createdBy: userId
                        }], { session });
                    }
                }
            }
            order.inventoryConsumed = false;
            await order.save({ session });
        });
    } finally {
        await session.endSession();
    }
};
exports.createOrder = async (req, res, next) => {
    try {
        const roleName = req.user.role?.name;
        if (!staffRoles.has(roleName)) return res.status(403).json({ success: false, message: 'Only authorized staff can create orders' });
        const branchId = getRequestedBranchId(req);
        await assertBranchAccess(req.user, branchId);
        const clientOrderId = String(req.body.clientOrderId || '').trim().slice(0, 80);
        if (clientOrderId) {
            const duplicate = await Order.findOne({ branchId, clientOrderId });
            if (duplicate) {
                return res.status(200).json({ success: true, data: duplicate, duplicate: true });
            }
        }
        const tableId = req.body.tableId || null;
        let tableSection = '';
        if (tableId) {
            const table = await Table.findById(tableId).select('branchId status section');
            if (!table || String(table.branchId) !== String(branchId)) return res.status(400).json({ success: false, message: 'Invalid table for this branch' });
            if (table.status === 'Cleaning') return res.status(409).json({ success: false, message: 'Table is being cleaned' });
            tableSection = String(table.section || '').trim();
        }
        const requestedItems = Array.isArray(req.body.items) ? req.body.items : [];
        if (!requestedItems.length || requestedItems.length > 50) return res.status(400).json({ success: false, message: 'Add between 1 and 50 items' });
        const menuIds = requestedItems.filter((item) => !item.isOpenItem).map((item) => item.menuItem);
        if (menuIds.some((id) => !id)) return res.status(400).json({ success: false, message: 'Invalid menu item' });
        const menuItems = menuIds.length
            ? await MenuItem.find({ _id: { $in: menuIds }, branchId, isAvailable: true }).lean()
            : [];
        const menuById = new Map(menuItems.map((item) => [String(item._id), item]));
        if (menuById.size !== new Set(menuIds.map(String)).size) return res.status(400).json({ success: false, message: 'Some menu items are unavailable' });
        let subTotal = 0;
        let itemDiscount = 0;
        let tax = 0;
        const items = requestedItems.map((requested) => {
            const quantity = Math.min(50, Math.max(1, Number.parseInt(requested.quantity, 10) || 1));
            if (requested.isOpenItem) {
                const customName = String(requested.customName || requested.itemName || '').trim().slice(0, 100);
                const customPrice = Math.round(Math.max(0, Number(requested.customPrice ?? requested.price ?? 0)) * 100) / 100;
                if (customName.length < 2) { const error = new Error('Open item name is required'); error.statusCode = 400; throw error; }
                const lineSubtotal = customPrice * quantity;
                const lineTax = lineSubtotal * 0.05;
                subTotal += lineSubtotal;
                tax += lineTax;
                return {
                    menuItem: null,
                    itemName: customName,
                    taxRate: 5,
                    quantity,
                    price: customPrice,
                    selectedVariant: 'Open Item',
                    selectedAddOns: [],
                    notes: String(requested.notes || '').trim().slice(0, 300)
                };
            }
            const menuItem = menuById.get(String(requested.menuItem));
            const selectedVariant = String(requested.selectedVariant || '').trim();
            const variant = selectedVariant ? (menuItem.variants || []).find((entry) => entry.name === selectedVariant) : null;
            if (selectedVariant && !variant) { const error = new Error(`Invalid variant for ${menuItem.name}`); error.statusCode = 400; throw error; }
            const selectedAddOns = Array.isArray(requested.selectedAddOns) ? requested.selectedAddOns.map((name) => String(name).trim()).filter(Boolean) : [];
            const addOns = selectedAddOns.map((name) => (menuItem.modifiers || []).find((entry) => entry.name === name));
            if (addOns.some((entry) => !entry)) { const error = new Error(`Invalid add-on for ${menuItem.name}`); error.statusCode = 400; throw error; }
            const areaLookup = (tableSection || (req.body.orderType === 'Delivery' ? 'Delivery' : '')).toLowerCase();
            const areaOverride = !variant && areaLookup
                ? (menuItem.areaPrices || []).find((a) => String(a.area || '').trim().toLowerCase() === areaLookup)
                : null;
            const resolvedBase = variant ? variant.price : (areaOverride ? areaOverride.price : menuItem.basePrice);
            const price = Math.round((resolvedBase + addOns.reduce((sum, entry) => sum + Number(entry.price || 0), 0)) * 100) / 100;
            const lineSubtotal = price * quantity;
            const lineDiscount = lineSubtotal * Math.max(0, Number(menuItem.discount || 0)) / 100;
            const lineTax = (lineSubtotal - lineDiscount) * Math.max(0, Number(menuItem.taxRate || 0)) / 100;
            subTotal += lineSubtotal;
            itemDiscount += lineDiscount;
            tax += lineTax;
            return {
                menuItem: menuItem._id,
                itemName: menuItem.name || '',
                taxRate: Number(menuItem.taxRate || 0),
                quantity,
                price,
                selectedVariant,
                selectedAddOns,
                notes: String(requested.notes || '').trim().slice(0, 300)
            };
        });
        const manualDiscount = Math.max(0, Number(req.body.manualDiscount || 0));
        if ((manualDiscount > 0 || Boolean(req.body.complimentary)) && !hasPermission(req.user, 'canGiveDiscount', true)) {
            return res.status(403).json({ success: false, message: 'Permission denied: Discounts are disabled for your account' });
        }
        const maxManualDiscount = Math.max(0, subTotal - itemDiscount + tax);
        if (manualDiscount > maxManualDiscount) return res.status(400).json({ success: false, message: 'Discount exceeds order total' });
        subTotal = Math.round(subTotal * 100) / 100;
        tax = Math.round(tax * 100) / 100;

        let couponDiscount = 0;
        let appliedCoupon = null;
        const couponCode = req.body.couponCode ? String(req.body.couponCode).trim().toUpperCase() : null;
        if (couponCode) {
            const { validateAndCalculateCoupon, recordCouponUsage } = require('../../utils/coupon-helper');
            const result = await validateAndCalculateCoupon({
                couponCode,
                restaurantId: req.user.restaurantId,
                branchId,
                subTotal
            });
            couponDiscount = result.discount;
            appliedCoupon = result.coupon;
        }

        const discount = Math.round((itemDiscount + manualDiscount + couponDiscount) * 100) / 100;
        const total = Math.max(0, Math.round((subTotal + tax - discount) * 100) / 100);
        const requestedOrderType = String(req.body.orderType || '').trim();
        const resolvedOrderType = tableId
            ? 'Dine-In'
            : (['Delivery', 'Takeaway'].includes(requestedOrderType) ? requestedOrderType : 'Takeaway');
        const isComplimentary = Boolean(req.body.complimentary);
        const finalDiscount = isComplimentary ? Math.round((subTotal + tax) * 100) / 100 : discount;
        const finalTotal = isComplimentary ? 0 : total;
        const sourceByRole = { 'Restaurant Admin': 'Admin', Manager: 'Admin', Waiter: 'Waiter', Cashier: 'Cashier', 'Super Admin': 'Admin' };
        const order = await Order.create({
            branchId,
            tableId,
            userId: req.user.id,
            source: sourceByRole[roleName] || 'Waiter',
            customerName: String(req.body.customerName || '').trim().slice(0, 80),
            customerPhone: String(req.body.customerPhone || '').replace(/\D/g, '').slice(-10),
            orderType: resolvedOrderType,
            aggregator: ['Direct', 'Zomato', 'Swiggy', 'Other'].includes(String(req.body.aggregator || '')) ? String(req.body.aggregator) : 'Direct',
            aggregatorOrderId: String(req.body.aggregatorOrderId || '').trim().slice(0, 60),
            items,
            subTotal,
            tax,
            discount: finalDiscount,
            couponCode,
            couponDiscount,
            total: finalTotal,
            kitchenNotes: String(req.body.kitchenNotes || '').trim().slice(0, 500),
            ...(clientOrderId ? { clientOrderId } : {}),
            paymentStatus: isComplimentary ? 'Paid' : 'Unpaid',
            status: 'Pending'
        });
        if (appliedCoupon) {
            const { recordCouponUsage } = require('../../utils/coupon-helper');
            await recordCouponUsage(appliedCoupon._id);
        }
        if (manualDiscount > 0) {
            await AuditLog.create({
                branchId,
                actorId: req.user.id,
                actorName: req.user.name || 'Staff',
                actorRole: roleName || '',
                action: 'MANUAL_DISCOUNT',
                entityId: String(order._id),
                amount: manualDiscount,
                reason: String(req.body.discountReason || `Manual POS discount on order #${String(order._id).slice(-6).toUpperCase()}`).trim().slice(0, 300)
            }).catch(() => {});
        }
        if (order.tableId) await Table.findByIdAndUpdate(order.tableId, { status: 'Occupied' });
        const io = socketService.getIo();
        io.to(`branch_${order.branchId}`).emit('newOrder', order);
        res.status(201).json({ success: true, data: order });
    } catch (error) { next(error); }
};
exports.getOrders = async (req, res, next) => {
    try {
        const branchId = getRequestedBranchId(req);
        if (!branchId && !isSuperAdmin(req.user)) return res.status(400).json({ success: false, message: 'branchId is required' });
        if (branchId) await assertBranchAccess(req.user, branchId);
        const query = branchId ? { branchId } : {};
        if (req.query.status) query.status = req.query.status;
        if (req.query.startDate || req.query.endDate) {
            query.createdAt = {
                ...(req.query.startDate ? { $gte: new Date(req.query.startDate) } : {}),
                ...(req.query.endDate ? { $lte: new Date(req.query.endDate) } : {})
            };
        }
        const parsedLimit = Number.parseInt(req.query.limit, 10);
        const limit = Number.isInteger(parsedLimit) && parsedLimit > 0 ? Math.min(parsedLimit, 500) : 200;
        const orders = await Order.find(query)
            .sort({ createdAt: -1 })
            .limit(limit)
            .populate('tableId', 'name')
            .populate('userId', 'name role')
            .populate('items.menuItem', 'name');
        res.status(200).json({ success: true, count: orders.length, data: orders });
    } catch (error) {
        next(error);
    }
};

exports.updateOrderStatus = async (req, res, next) => {
    try {
        let order = await Order.findById(req.params.id);
        if (!order) return res.status(404).json({ success: false, message: 'Order not found' });
        await assertBranchAccess(req.user, order.branchId);
        const nextStatus = req.body.status;
        if (nextStatus === 'Cancelled' && !hasPermission(req.user, 'canCancelOrder', true)) {
            return res.status(403).json({ success: false, message: 'Permission denied: Order cancellation is disabled for your account' });
        }
        if (!canChangeStatus(req.user.role?.name, order.status, nextStatus)) {
            return res.status(403).json({ success: false, message: `Cannot change order from ${order.status} to ${nextStatus}` });
        }
        const paidMealCompleted = nextStatus === 'Served' && order.paymentStatus === 'Paid';
        if (nextStatus === 'Cancelled') {
            if (order.inventoryConsumed) {
                await restockInventoryForOrder(order, req.user._id);
            }
            const cancelReason = String(req.body.reason || req.body.cancelReason || '').trim().slice(0, 300);
            order.status = 'Cancelled';
            order.cancelReason = cancelReason;
            order.cancelledBy = req.user.id;
            await order.save();
            await AuditLog.create({
                branchId: order.branchId,
                actorId: req.user.id,
                actorName: req.user.name || 'Staff',
                actorRole: req.user.role?.name || '',
                action: 'ORDER_CANCELLED',
                entityId: String(order._id),
                amount: Number(order.total || 0),
                reason: cancelReason || `Cancelled order #${String(order._id).slice(-6).toUpperCase()}`
            }).catch(() => {});
            if (order.tableId) {
                const remainingActive = await Order.exists({
                    tableId: order.tableId,
                    _id: { $ne: order._id },
                    status: { $nin: ['Paid', 'Cancelled'] }
                });
                if (!remainingActive) {
                    await Table.findByIdAndUpdate(order.tableId, { status: 'Available' });
                    await TableSession.updateMany({ tableId: order.tableId, status: 'Active' }, { status: 'Cancelled', closedAt: new Date() });
                }
            }
        } else if ((nextStatus === 'Preparing' || nextStatus === 'Ready' || nextStatus === 'Served') && !order.inventoryConsumed) {
            order = await startPreparingWithInventory(order._id, req.user._id);
            if (nextStatus !== 'Preparing') {
                order.status = paidMealCompleted ? 'Paid' : nextStatus;
                await order.save();
            }
        } else {
            order.status = paidMealCompleted ? 'Paid' : nextStatus;
            await order.save();
        }
        if (paidMealCompleted && order.tableId) {
            await Table.findByIdAndUpdate(order.tableId, { status: 'Cleaning' });
            await TableSession.updateMany({ tableId: order.tableId, status: 'Active' }, { status: 'Closed', closedAt: new Date() });
        }
        const io = socketService.getIo();
        io.to(`branch_${order.branchId}`).emit('orderUpdated', order);
        if (order.tableId) io.to(`table_${order.tableId}`).emit('orderStatusChanged', { orderId: order._id, status: order.status, tableId: order.tableId });
        if (nextStatus === 'Ready') io.to(`branch_${order.branchId}`).emit('orderReady', { orderId: order._id, tableId: order.tableId, status: order.status });
        res.status(200).json({ success: true, data: order });
    } catch (error) {
        next(error);
    }
};

exports.createBill = async (req, res, next) => {
    const allowedRoles = new Set(['Super Admin', 'Restaurant Admin', 'Manager', 'Cashier']);
    const validPaymentMethods = new Set(['Cash', 'Card', 'UPI', 'Wallet', 'Split']);
    let session;
    try {
        if (!allowedRoles.has(req.user.role?.name)) return res.status(403).json({ success: false, message: 'Only reception/cashier or admin can create bills' });
        const paymentMethod = String(req.body.paymentMethod || 'Cash');
        if (!validPaymentMethods.has(paymentMethod)) return res.status(400).json({ success: false, message: 'Invalid payment method' });
        const existingOrder = await Order.findById(req.params.id);
        if (!existingOrder) return res.status(404).json({ success: false, message: 'Order not found' });
        await assertBranchAccess(req.user, existingOrder.branchId);
        const billableStatuses = new Set(['Pending', 'Accepted', 'Preparing', 'Ready', 'Served', 'Customer Finished', 'Bill Requested']);
        if (!billableStatuses.has(existingOrder.status)) return res.status(409).json({ success: false, message: 'Cancelled or already completed order cannot be billed' });
        if (existingOrder.paymentStatus === 'Paid') return res.status(409).json({ success: false, message: 'Order is already paid' });
        let splitPayments = [];
        if (paymentMethod === 'Split') {
            splitPayments = Array.isArray(req.body.splitPayments) ? req.body.splitPayments.map((entry) => ({ paymentMethod: String(entry.paymentMethod || ''), amount: Math.round(Number(entry.amount || 0) * 100) / 100, transactionId: String(entry.transactionId || '').trim() })) : [];
            if (splitPayments.length < 2 || splitPayments.some((entry) => !['Cash', 'Card', 'UPI', 'Wallet'].includes(entry.paymentMethod) || entry.amount <= 0)) return res.status(400).json({ success: false, message: 'Provide at least two valid split payments' });
            const splitTotal = Math.round(splitPayments.reduce((sum, entry) => sum + entry.amount, 0) * 100) / 100;
            if (splitTotal !== Math.round(existingOrder.total * 100) / 100) return res.status(400).json({ success: false, message: 'Split payment total must match the bill total' });
        }

        session = await Order.startSession();
        let order;
        let invoice;
        await session.withTransaction(async () => {
            order = await Order.findOne({ _id: existingOrder._id, paymentStatus: 'Unpaid' }).session(session);
            if (!order) {
                const error = new Error('Order is already paid or unavailable');
                error.statusCode = 409;
                throw error;
            }
            const currentYear = new Date().getFullYear();
            const counter = await InvoiceCounter.findOneAndUpdate(
                { branchId: order.branchId, year: currentYear },
                { $inc: { seq: 1 } },
                { new: true, upsert: true, session }
            );
            const invoiceNumber = `INV-${currentYear}-${String(counter.seq).padStart(4, '0')}`;
            invoice = await Invoice.create([{
                branchId: order.branchId,
                invoiceNumber,
                orderId: order._id,
                paymentMethod,
                transactionId: String(req.body.transactionId || '').trim(),
                splitPayments,
                amount: order.total,
                status: 'Paid',
                cashierId: req.user.id
            }], { session }).then((records) => records[0]);
            const mealComplete = ['Served', 'Bill Requested'].includes(order.status);
            order.paymentStatus = 'Paid';
            if (mealComplete) order.status = 'Paid';
            await order.save({ session });
            await recordPaidCustomerOrder(order, session);
            if (order.tableId && mealComplete) {
                const remainingUnpaid = await Order.exists({
                    tableId: order.tableId,
                    _id: { $ne: order._id },
                    paymentStatus: 'Unpaid'
                }).session(session);
                if (!remainingUnpaid) {
                    await Table.findByIdAndUpdate(order.tableId, { status: 'Cleaning' }, { session });
                    await TableSession.updateMany({ tableId: order.tableId, status: 'Active' }, { status: 'Closed', closedAt: new Date() }, { session });
                }
            }
        });
        const io = socketService.getIo();
        io.to(`branch_${order.branchId}`).emit('billPaid', { order, invoice });
        res.status(201).json({ success: true, data: { order, invoice } });
    } catch (error) {
        if (error?.code === 11000 || error?.statusCode === 409) return res.status(409).json({ success: false, message: 'Order has already been billed' });
        next(error);
    } finally {
        if (session) await session.endSession();
    }
};

exports.getKotReceipt = async (req, res, next) => {
    try {
        const order = await Order.findById(req.params.id)
            .populate('tableId', 'name')
            .populate('items.menuItem', 'name');
        if (!order) return res.status(404).json({ success: false, message: 'Order not found' });
        await assertBranchAccess(req.user, order.branchId);

        const Branch = require('../../models/Branch.model');
        const branch = await Branch.findById(order.branchId).lean();
        const { generateKotReceipt } = require('../../utils/thermal-printer');
        const width = req.query.width ? Number(req.query.width) : 80;
        const receipt = generateKotReceipt(order, branch, { width });

        res.status(200).json({ success: true, data: receipt });
    } catch (error) { next(error); }
};

exports.getBillReceipt = async (req, res, next) => {
    try {
        const order = await Order.findById(req.params.id)
            .populate('tableId', 'name')
            .populate('items.menuItem', 'name');
        if (!order) return res.status(404).json({ success: false, message: 'Order not found' });
        await assertBranchAccess(req.user, order.branchId);

        const Branch = require('../../models/Branch.model');
        const Restaurant = require('../../models/Restaurant.model');
        const branch = await Branch.findById(order.branchId).lean();
        const restaurant = branch ? await Restaurant.findById(branch.restaurantId).lean() : null;
        const invoice = await Invoice.findOne({ orderId: order._id }).lean();

        const { generateBillReceipt } = require('../../utils/thermal-printer');
        const width = req.query.width ? Number(req.query.width) : 80;
        const reprint = String(req.query.reprint || '').toLowerCase() === 'true';
        const receipt = generateBillReceipt(order, invoice, branch, restaurant, { width, reprint });

        res.status(200).json({ success: true, data: receipt });
    } catch (error) { next(error); }
};

exports.refundOrder = async (req, res, next) => {
    try {
        const order = await Order.findById(req.params.id);
        if (!order) return res.status(404).json({ success: false, message: 'Order not found' });
        await assertBranchAccess(req.user, order.branchId);
        if (order.paymentStatus === 'Refunded') {
            return res.status(409).json({ success: false, message: 'Order has already been refunded' });
        }
        if (order.paymentStatus !== 'Paid') {
            return res.status(409).json({ success: false, message: 'Only paid orders can be refunded' });
        }
        const reason = String(req.body.reason || '').trim().slice(0, 300);
        if (!reason) {
            return res.status(400).json({ success: false, message: 'Refund reason is required' });
        }

        const invoice = await Invoice.findOne({ orderId: order._id });
        if (invoice) {
            invoice.status = 'Refunded';
            await invoice.save();
        }
        order.paymentStatus = 'Refunded';
        order.cancelReason = `Refunded: ${reason}`;
        await order.save();

        await AuditLog.create({
            branchId: order.branchId,
            actorId: req.user.id,
            actorName: req.user.name || 'Owner',
            actorRole: req.user.role?.name || '',
            action: 'ORDER_REFUNDED',
            entityId: String(order._id),
            amount: Number(order.total || 0),
            reason
        }).catch(() => {});

        res.status(200).json({ success: true, message: 'Order refunded successfully', data: { order, invoice } });
    } catch (error) { next(error); }
};

exports.getWhatsAppBill = async (req, res, next) => {
    try {
        const order = await Order.findById(req.params.id);
        if (!order) return res.status(404).json({ success: false, message: 'Order not found' });
        await assertBranchAccess(req.user, order.branchId);

        const { generateWhatsAppInvoice } = require('../../services/notification.service');
        const result = await generateWhatsAppInvoice(order._id);

        res.status(200).json({ success: true, data: result });
    } catch (error) { next(error); }
};

exports.splitOrder = async (req, res, next) => {
    try {
        const order = await Order.findById(req.params.id);
        if (!order) return res.status(404).json({ success: false, message: 'Order not found' });
        await assertBranchAccess(req.user, order.branchId);
        if (order.paymentStatus === 'Paid' || order.status === 'Cancelled') {
            return res.status(409).json({ success: false, message: 'Only unpaid active orders can be split' });
        }
        const splitItemsReq = Array.isArray(req.body.items) ? req.body.items : [];
        if (!splitItemsReq.length) {
            return res.status(400).json({ success: false, message: 'Select at least one item to split' });
        }

        const moveQtyByIndex = new Map();
        for (const entry of splitItemsReq) {
            const idx = Number.parseInt(entry.index, 10);
            const qty = Math.max(0, Number.parseInt(entry.quantity, 10) || 0);
            if (!Number.isInteger(idx) || idx < 0 || idx >= order.items.length || qty <= 0) continue;
            moveQtyByIndex.set(idx, Math.min(qty, Number(order.items[idx].quantity || 0)));
        }
        if (!moveQtyByIndex.size) {
            return res.status(400).json({ success: false, message: 'Invalid split quantities' });
        }

        const movedItems = [];
        const remainingItems = [];
        order.items.forEach((item, idx) => {
            const plain = item.toObject ? item.toObject() : { ...item };
            const moveQty = moveQtyByIndex.get(idx) || 0;
            const origQty = Number(plain.quantity || 0);
            if (moveQty > 0) {
                movedItems.push({ ...plain, quantity: moveQty });
            }
            if (origQty - moveQty > 0) {
                remainingItems.push({ ...plain, quantity: origQty - moveQty });
            }
        });

        if (!movedItems.length || !remainingItems.length) {
            return res.status(400).json({ success: false, message: 'Split must leave at least one item on both bills' });
        }

        const recalc = (items) => {
            const subTotal = Math.round(items.reduce((s, it) => s + Number(it.price || 0) * Number(it.quantity || 0), 0) * 100) / 100;
            const tax = Math.round(items.reduce((s, it) => s + (Number(it.price || 0) * Number(it.quantity || 0) * Number(it.taxRate || 0) / 100), 0) * 100) / 100;
            const total = Math.round((subTotal + tax) * 100) / 100;
            return { subTotal, tax, total };
        };

        const origTotals = recalc(remainingItems);
        const newTotals = recalc(movedItems);

        order.items = remainingItems;
        order.subTotal = origTotals.subTotal;
        order.tax = origTotals.tax;
        order.discount = 0;
        order.total = origTotals.total;
        await order.save();

        const newOrder = await Order.create({
            restaurantId: order.restaurantId,
            branchId: order.branchId,
            tableId: order.tableId,
            orderType: order.orderType,
            orderSource: order.orderSource || 'POS',
            customerName: String(req.body.customerName || `${order.customerName || 'Guest'} (Split)`).trim().slice(0, 80),
            customerPhone: String(req.body.customerPhone || order.customerPhone || '').trim(),
            items: movedItems,
            subTotal: newTotals.subTotal,
            tax: newTotals.tax,
            discount: 0,
            total: newTotals.total,
            status: order.status,
            paymentStatus: 'Unpaid',
            kitchenNotes: order.kitchenNotes || ''
        });

        await AuditLog.create({
            branchId: order.branchId,
            actorId: req.user.id,
            actorName: req.user.name || 'Staff',
            actorRole: req.user.role?.name || '',
            action: 'ORDER_SPLIT',
            entityId: String(order._id),
            amount: newTotals.total,
            reason: `Split â‚¹${newTotals.total.toFixed(0)} into new order ${newOrder._id}`
        }).catch(() => {});

        res.status(201).json({ success: true, data: { originalOrder: order, splitOrder: newOrder } });
    } catch (error) { next(error); }
};

exports.getKhataLedger = async (req, res, next) => {
    try {
        const branchId = getRequestedBranchId(req);
        if (!branchId) return res.status(400).json({ success: false, message: 'branchId is required' });
        await assertBranchAccess(req.user, branchId);

        const invoices = await Invoice.find({ branchId, paymentMethod: 'Credit', status: 'Paid' })
            .populate('orderId', 'customerName customerPhone total createdAt orderType tableId')
            .sort({ createdAt: -1 })
            .lean();

        const grouped = new Map();
        for (const inv of invoices) {
            const ord = inv.orderId || {};
            const phone = String(ord.customerPhone || 'unknown').trim();
            const key = phone || String(inv._id);
            const cur = grouped.get(key) || {
                customerName: ord.customerName || 'Guest',
                customerPhone: phone === 'unknown' ? '' : phone,
                totalDue: 0,
                invoices: []
            };
            cur.totalDue = Math.round((cur.totalDue + Number(inv.amount || 0)) * 100) / 100;
            cur.invoices.push({
                _id: inv._id,
                invoiceNumber: inv.invoiceNumber || '',
                amount: inv.amount,
                createdAt: inv.createdAt,
                orderId: ord._id || null
            });
            grouped.set(key, cur);
        }

        const ledger = [...grouped.values()].sort((a, b) => b.totalDue - a.totalDue);
        const totalOutstanding = Math.round(ledger.reduce((s, r) => s + r.totalDue, 0) * 100) / 100;
        res.status(200).json({ success: true, data: { totalOutstanding, count: invoices.length, ledger } });
    } catch (error) { next(error); }
};

exports.settleKhataBill = async (req, res, next) => {
    try {
        const invoice = await Invoice.findById(req.params.invoiceId);
        if (!invoice) return res.status(404).json({ success: false, message: 'Credit invoice not found' });
        await assertBranchAccess(req.user, invoice.branchId);
        if (invoice.paymentMethod !== 'Credit') {
            return res.status(409).json({ success: false, message: 'This invoice is already settled' });
        }
        const method = ['Cash', 'UPI', 'Card'].includes(req.body.paymentMethod) ? req.body.paymentMethod : 'Cash';
        invoice.paymentMethod = method;
        invoice.transactionId = String(req.body.transactionId || `KHATA-SETTLED-${Date.now()}`).slice(0, 100);
        await invoice.save();

        await AuditLog.create({
            branchId: invoice.branchId,
            actorId: req.user.id,
            actorName: req.user.name || 'Owner',
            actorRole: req.user.role?.name || '',
            action: 'KHATA_SETTLED',
            entityId: String(invoice._id),
            amount: Number(invoice.amount || 0),
            reason: `Khata due settled via ${method}`
        }).catch(() => {});

        res.status(200).json({ success: true, data: invoice });
    } catch (error) { next(error); }
};

exports.getDailyDigest = async (req, res, next) => {
    try {
        const branchId = getRequestedBranchId(req);
        if (!branchId) return res.status(400).json({ success: false, message: 'branchId is required' });
        await assertBranchAccess(req.user, branchId);

        const { generateDailyOwnerDigest } = require('../../services/notification.service');
        const date = req.query.date ? new Date(req.query.date) : new Date();
        const result = await generateDailyOwnerDigest(req.user.restaurantId, branchId, date);

        res.status(200).json({ success: true, data: result });
    } catch (error) { next(error); }
};
