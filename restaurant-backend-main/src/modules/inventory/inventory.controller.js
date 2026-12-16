const Inventory = require('../../models/Inventory.model');
const InventoryMovement = require('../../models/InventoryMovement.model');
const PurchaseOrder = require('../../models/PurchaseOrder.model');
const { assertBranchAccess, isSuperAdmin } = require('../../utils/access-scope');

const getRequestedBranchId = (req) => req.body?.branchId || req.query?.branchId || req.user.branchId;

const emitInventoryAlert = (branchId, inventory) => {
    try {
        const io = require('../../services/socket.service').getIo();
        io.to(`branch_${branchId}`).emit('inventoryAlert', inventory);
    } catch (_) {
        // Inventory persistence must not depend on the realtime server.
    }
};

exports.getInventory = async (req, res, next) => {
    try {
        const branchId = getRequestedBranchId(req);
        if (!branchId && !isSuperAdmin(req.user)) return res.status(400).json({ success: false, message: 'branchId is required' });
        if (branchId) await assertBranchAccess(req.user, branchId);
        const inventory = await Inventory.find(branchId ? { branchId } : {}).sort({ ingredientName: 1 });
        res.status(200).json({ success: true, count: inventory.length, data: inventory });
    } catch (error) {
        next(error);
    }
};

exports.updateStock = async (req, res, next) => {
    try {
        const branchId = getRequestedBranchId(req);
        await assertBranchAccess(req.user, branchId);
        const ingredientName = String(req.body.ingredientName || '').trim();
        const quantityDelta = Number(req.body.quantityDelta ?? req.body.quantity);
        const unit = req.body.unit === undefined ? undefined : String(req.body.unit).trim();
        const threshold = req.body.threshold === undefined ? undefined : Number(req.body.threshold);
        if (ingredientName.length < 2 || ingredientName.length > 100) return res.status(400).json({ success: false, message: 'Please provide a valid ingredient name' });
        if (!Number.isFinite(quantityDelta) || quantityDelta === 0 || Math.abs(quantityDelta) > 1000000) return res.status(400).json({ success: false, message: 'Please provide a valid stock adjustment' });
        if (unit !== undefined && (!unit || unit.length > 20)) return res.status(400).json({ success: false, message: 'Please provide a valid unit' });
        if (threshold !== undefined && (!Number.isFinite(threshold) || threshold < 0)) return res.status(400).json({ success: false, message: 'Please provide a valid threshold' });

        const existing = await Inventory.findOne({ branchId, ingredientName });
        if (!existing && quantityDelta < 0) return res.status(409).json({ success: false, message: 'Stock cannot go below zero' });
        if (!existing && !unit) return res.status(400).json({ success: false, message: 'unit is required for a new inventory item' });
        const requestedType = String(req.body.type || '').trim();
        const inferredType = quantityDelta > 0 ? (existing ? 'Purchase' : 'Opening') : 'Usage';
        const movementType = requestedType || inferredType;
        if (!['Opening', 'Purchase', 'Usage', 'Wastage', 'Correction'].includes(movementType)) return res.status(400).json({ success: false, message: 'Invalid inventory movement type' });
        if (['Purchase', 'Opening'].includes(movementType) && quantityDelta < 0) return res.status(400).json({ success: false, message: `${movementType} quantity must increase stock` });
        if (['Usage', 'Wastage'].includes(movementType) && quantityDelta > 0) return res.status(400).json({ success: false, message: `${movementType} quantity must reduce stock` });

        const set = {};
        if (unit !== undefined) set.unit = unit;
        if (threshold !== undefined) set.threshold = threshold;
        let inventory;
        if (quantityDelta < 0) {
            inventory = await Inventory.findOneAndUpdate({ branchId, ingredientName, quantity: { $gte: Math.abs(quantityDelta) } }, { $inc: { quantity: quantityDelta }, $set: set }, { new: true, runValidators: true });
            if (!inventory) return res.status(409).json({ success: false, message: 'Stock cannot go below zero' });
        } else {
            inventory = await Inventory.findOneAndUpdate({ branchId, ingredientName }, { $inc: { quantity: quantityDelta }, $set: set, $setOnInsert: { branchId, ingredientName, unit, threshold: threshold ?? 10 } }, { new: true, upsert: true, runValidators: true, setDefaultsOnInsert: true });
        }
        await InventoryMovement.create({ branchId, inventoryId: inventory._id, ingredientName: inventory.ingredientName, type: movementType, quantityDelta, balanceAfter: inventory.quantity, unit: inventory.unit, reason: String(req.body.reason || '').trim().slice(0, 250), createdBy: req.user._id });
        if (inventory.quantity <= inventory.threshold) emitInventoryAlert(branchId, inventory);
        res.status(200).json({ success: true, data: inventory });
    } catch (error) {
        next(error);
    }
};
exports.getMovements = async (req, res, next) => {
    try {
        const branchId = getRequestedBranchId(req);
        if (!branchId && !isSuperAdmin(req.user)) return res.status(400).json({ success: false, message: 'branchId is required' });
        if (branchId) await assertBranchAccess(req.user, branchId);
        const query = branchId ? { branchId } : {};
        if (req.query.inventoryId) query.inventoryId = req.query.inventoryId;
        const records = await InventoryMovement.find(query).populate('createdBy', 'name').sort({ createdAt: -1 }).limit(300).lean();
        res.status(200).json({ success: true, count: records.length, data: records });
    } catch (error) { next(error); }
};

const round2 = (v) => Math.round(Number(v || 0) * 100) / 100;

const receivePoLinesIntoStock = async (po, userId) => {
    for (const line of po.items || []) {
        const inventory = await Inventory.findOneAndUpdate(
            { branchId: po.branchId, ingredientName: line.ingredientName },
            {
                $inc: { quantity: line.quantity },
                $setOnInsert: { branchId: po.branchId, ingredientName: line.ingredientName, unit: line.unit, threshold: 10 }
            },
            { new: true, upsert: true, runValidators: true, setDefaultsOnInsert: true }
        );
        await InventoryMovement.create({
            branchId: po.branchId,
            inventoryId: inventory._id,
            ingredientName: inventory.ingredientName,
            type: 'Purchase',
            quantityDelta: line.quantity,
            balanceAfter: inventory.quantity,
            unit: inventory.unit,
            reason: `PO ${po.poNumber} from ${po.vendorName}`,
            createdBy: userId
        });
    }
};

exports.getPurchaseOrders = async (req, res, next) => {
    try {
        const branchId = getRequestedBranchId(req);
        if (!branchId && !isSuperAdmin(req.user)) return res.status(400).json({ success: false, message: 'branchId is required' });
        if (branchId) await assertBranchAccess(req.user, branchId);
        const orders = await PurchaseOrder.find(branchId ? { branchId } : {}).sort({ createdAt: -1 }).limit(100).lean();
        res.status(200).json({ success: true, count: orders.length, data: orders });
    } catch (error) { next(error); }
};

exports.createPurchaseOrder = async (req, res, next) => {
    try {
        const branchId = getRequestedBranchId(req);
        if (!branchId) return res.status(400).json({ success: false, message: 'branchId is required' });
        await assertBranchAccess(req.user, branchId);

        const vendorName = String(req.body.vendorName || '').trim().slice(0, 120);
        if (!vendorName) return res.status(400).json({ success: false, message: 'Vendor name is required' });
        const rawItems = Array.isArray(req.body.items) ? req.body.items : [];
        if (!rawItems.length) return res.status(400).json({ success: false, message: 'Add at least one raw material item' });

        const items = rawItems.map((entry) => {
            const ingredientName = String(entry.ingredientName || '').trim().slice(0, 100);
            const quantity = Number(entry.quantity || 0);
            const unit = String(entry.unit || 'kg').trim().slice(0, 20);
            const unitPrice = Math.max(0, Number(entry.unitPrice || 0));
            const amount = round2(quantity * unitPrice);
            return { inventoryId: entry.inventoryId || null, ingredientName, quantity, unit, unitPrice, amount };
        }).filter((e) => e.ingredientName && e.quantity > 0);

        if (!items.length) return res.status(400).json({ success: false, message: 'Valid raw material items are required' });

        const subTotal = round2(items.reduce((s, e) => s + e.amount, 0));
        const deliveryCharges = Math.max(0, round2(req.body.deliveryCharges || 0));
        const grandTotal = round2(subTotal + deliveryCharges);
        const receiveNow = Boolean(req.body.receiveNow);
        const poNumber = `PO-${Date.now().toString().slice(-6)}`;

        const po = await PurchaseOrder.create({
            branchId,
            poNumber,
            vendorName,
            vendorPhone: String(req.body.vendorPhone || '').trim().slice(0, 20),
            items,
            subTotal,
            deliveryCharges,
            grandTotal,
            status: receiveNow ? 'Received' : 'Pending',
            receivedAt: receiveNow ? new Date() : null,
            notes: String(req.body.notes || '').trim().slice(0, 300),
            createdBy: req.user._id,
            createdByName: req.user.name || 'Owner'
        });

        if (receiveNow) {
            await receivePoLinesIntoStock(po, req.user._id);
        }

        res.status(201).json({ success: true, data: po });
    } catch (error) { next(error); }
};

exports.receivePurchaseOrder = async (req, res, next) => {
    try {
        const po = await PurchaseOrder.findById(req.params.id);
        if (!po) return res.status(404).json({ success: false, message: 'Purchase order not found' });
        await assertBranchAccess(req.user, po.branchId);
        if (po.status === 'Received') return res.status(409).json({ success: false, message: 'Purchase order is already received' });

        await receivePoLinesIntoStock(po, req.user._id);
        po.status = 'Received';
        po.receivedAt = new Date();
        await po.save();

        res.status(200).json({ success: true, data: po });
    } catch (error) { next(error); }
};
