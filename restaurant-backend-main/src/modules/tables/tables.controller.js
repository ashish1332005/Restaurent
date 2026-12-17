const mongoose = require('mongoose');
const Table = require('../../models/Table.model');
const TableSession = require('../../models/TableSession.model');
const Order = require('../../models/Order.model');
const { assertBranchAccess, isSuperAdmin } = require('../../utils/access-scope');
const { createTableQrToken } = require('../../utils/table-qr');

const getRequestedBranchId = (req) => req.body?.branchId || req.query?.branchId || req.user.branchId;

exports.createTable = async (req, res, next) => {
    try {
        const branchId = getRequestedBranchId(req);
        await assertBranchAccess(req.user, branchId);
        const qr = createTableQrToken();
        const table = await Table.create({
            branchId,
            name: req.body.name,
            section: String(req.body.section || '').trim() || 'Main Hall',
            capacity: req.body.capacity,
            positionX: req.body.positionX,
            positionY: req.body.positionY,
            width: req.body.width,
            height: req.body.height,
            shape: req.body.shape,
            qrToken: qr.token,
            qrTokenHash: qr.tokenHash,
            qrTokenCreatedAt: new Date(),
            qrTokenActive: true
        });
        res.status(201).json({ success: true, data: { ...table.toObject(), qrToken: qr.token } });
    } catch (error) {
        next(error);
    }
};

exports.getTables = async (req, res, next) => {
    try {
        const branchId = getRequestedBranchId(req);
        if (!branchId && !isSuperAdmin(req.user)) {
            return res.status(400).json({ success: false, message: 'branchId is required' });
        }
        if (branchId) await assertBranchAccess(req.user, branchId);
        const tables = await Table.find(branchId ? { branchId } : {});

        // Auto-heal missing qrToken for legacy tables
        for (const table of tables) {
            if (!table.qrToken) {
                const qr = createTableQrToken();
                table.qrToken = qr.token;
                table.qrTokenHash = qr.tokenHash;
                table.qrTokenCreatedAt = new Date();
                table.qrTokenActive = table.qrTokenActive !== false;
                await table.save();
            }
        }

        res.status(200).json({ success: true, count: tables.length, data: tables });
    } catch (error) {
        next(error);
    }
};

exports.updateTableStatus = async (req, res, next) => {
    try {
        const existing = await Table.findById(req.params.id).select('branchId');
        if (!existing) return res.status(404).json({ success: false, message: 'Table not found' });
        await assertBranchAccess(req.user, existing.branchId);
        const table = await Table.findByIdAndUpdate(req.params.id, { status: req.body.status }, { new: true, runValidators: true });
        const io = require('../../services/socket.service').getIo();
        io.to(`branch_${table.branchId}`).emit('tableStatusChanged', table);
        res.status(200).json({ success: true, data: table });
    } catch (error) {
        next(error);
    }
};
exports.rotateTableQr = async (req, res, next) => {
    try {
        const table = await Table.findById(req.params.id).select('+qrTokenHash branchId name');
        if (!table) return res.status(404).json({ success: false, message: 'Table not found' });
        await assertBranchAccess(req.user, table.branchId);
        const qr = createTableQrToken();
        table.qrToken = qr.token;
        table.qrTokenHash = qr.tokenHash;
        table.qrTokenCreatedAt = new Date();
        table.qrTokenActive = true;
        await table.save();
        res.status(200).json({ success: true, data: { tableId: table._id, tableName: table.name, qrToken: qr.token, rotatedAt: table.qrTokenCreatedAt } });
    } catch (error) {
        next(error);
    }
};
exports.setTableQrActive = async (req, res, next) => {
    try {
        if (typeof req.body.isActive !== 'boolean') return res.status(400).json({ success: false, message: 'isActive must be a boolean' });
        const table = await Table.findById(req.params.id).select('branchId name qrTokenActive');
        if (!table) return res.status(404).json({ success: false, message: 'Table not found' });
        await assertBranchAccess(req.user, table.branchId);
        table.qrTokenActive = req.body.isActive;
        await table.save();
        res.status(200).json({ success: true, data: { tableId: table._id, tableName: table.name, qrTokenActive: table.qrTokenActive } });
    } catch (error) {
        next(error);
    }
};
exports.updateTable = async (req, res, next) => {
    try {
        const table = await Table.findById(req.params.id);
        if (!table) return res.status(404).json({ success: false, message: 'Table not found' });
        await assertBranchAccess(req.user, table.branchId);
        const updates = {};
        for (const key of ['name', 'section', 'capacity', 'positionX', 'positionY', 'width', 'height', 'shape']) if (req.body[key] !== undefined) updates[key] = req.body[key];
        const updated = await Table.findByIdAndUpdate(table._id, updates, { new: true, runValidators: true });
        res.status(200).json({ success: true, data: updated });
    } catch (error) { next(error); }
};

exports.deleteTable = async (req, res, next) => {
    try {
        const table = await Table.findById(req.params.id);
        if (!table) return res.status(404).json({ success: false, message: 'Table not found' });
        await assertBranchAccess(req.user, table.branchId);
        if (table.status !== 'Available') return res.status(409).json({ success: false, message: 'Only an available table can be deleted' });
        if (await TableSession.exists({ tableId: table._id, status: 'Active' })) return res.status(409).json({ success: false, message: 'Close the active customer session before deleting this table' });
        await table.deleteOne();
        res.status(200).json({ success: true, message: 'Table deleted' });
    } catch (error) { next(error); }
};

exports.transferTable = async (req, res, next) => {
    try {
        const sourceId = req.params.id;
        const targetId = String(req.body.targetTableId || '').trim();
        if (!mongoose.Types.ObjectId.isValid(sourceId) || !mongoose.Types.ObjectId.isValid(targetId)) {
            return res.status(400).json({ success: false, message: 'Valid source and target table IDs are required.' });
        }
        if (sourceId === targetId) {
            return res.status(400).json({ success: false, message: 'Source and target tables must be different.' });
        }

        const [sourceTable, targetTable] = await Promise.all([
            Table.findById(sourceId),
            Table.findById(targetId)
        ]);
        if (!sourceTable || !targetTable) {
            return res.status(404).json({ success: false, message: 'Source or target table not found.' });
        }
        await assertBranchAccess(req.user, sourceTable.branchId);
        if (String(sourceTable.branchId) !== String(targetTable.branchId)) {
            return res.status(403).json({ success: false, message: 'Cannot transfer orders across different branches.' });
        }

        const moveResult = await Order.updateMany(
            { tableId: sourceTable._id, paymentStatus: 'Unpaid', status: { $ne: 'Cancelled' } },
            { $set: { tableId: targetTable._id } }
        );

        // Move active QR table session if target has no active session
        const targetActiveSession = await TableSession.findOne({ tableId: targetTable._id, status: 'Active' });
        if (!targetActiveSession) {
            await TableSession.updateMany(
                { tableId: sourceTable._id, status: 'Active' },
                { $set: { tableId: targetTable._id } }
            );
        } else {
            await TableSession.updateMany(
                { tableId: sourceTable._id, status: 'Active' },
                { $set: { status: 'Closed' } }
            );
        }

        sourceTable.status = 'Available';
        targetTable.status = 'Occupied';
        await Promise.all([sourceTable.save(), targetTable.save()]);

        try {
            const io = require('../../services/socket.service').getIo();
            io.to(`branch_${sourceTable.branchId}`).emit('tableStatusChanged', sourceTable);
            io.to(`branch_${targetTable.branchId}`).emit('tableStatusChanged', targetTable);
        } catch (_) {}

        res.status(200).json({
            success: true,
            message: `Moved ${moveResult.modifiedCount} active order(s) from ${sourceTable.name} to ${targetTable.name}.`,
            data: { sourceTable, targetTable, movedOrders: moveResult.modifiedCount }
        });
    } catch (error) {
        next(error);
    }
};

exports.mergeTables = async (req, res, next) => {
    try {
        const targetId = req.params.id;
        const rawSources = Array.isArray(req.body.sourceTableIds) ? req.body.sourceTableIds : [];
        const sourceIds = [...new Set(rawSources.map((id) => String(id || '').trim()).filter((id) => id && id !== targetId))];
        if (!mongoose.Types.ObjectId.isValid(targetId) || !sourceIds.length || sourceIds.some((id) => !mongoose.Types.ObjectId.isValid(id))) {
            return res.status(400).json({ success: false, message: 'Provide a valid target table and at least one other source table to merge.' });
        }

        const targetTable = await Table.findById(targetId);
        if (!targetTable) return res.status(404).json({ success: false, message: 'Target table not found.' });
        await assertBranchAccess(req.user, targetTable.branchId);

        const sourceTables = await Table.find({ _id: { $in: sourceIds }, branchId: targetTable.branchId });
        if (sourceTables.length !== sourceIds.length) {
            return res.status(400).json({ success: false, message: 'One or more source tables are invalid or outside this branch.' });
        }

        const moveResult = await Order.updateMany(
            { tableId: { $in: sourceIds }, paymentStatus: 'Unpaid', status: { $ne: 'Cancelled' } },
            { $set: { tableId: targetTable._id } }
        );

        await TableSession.updateMany(
            { tableId: { $in: sourceIds }, status: 'Active' },
            { $set: { status: 'Closed', closedAt: new Date() } }
        );

        await Table.updateMany({ _id: { $in: sourceIds } }, { $set: { status: 'Available' } });
        targetTable.status = 'Occupied';
        await targetTable.save();

        const AuditLog = require('../../models/AuditLog.model');
        await AuditLog.create({
            branchId: targetTable.branchId,
            actorId: req.user.id,
            actorName: req.user.name || 'Staff',
            actorRole: req.user.role?.name || '',
            action: 'TABLE_MERGED',
            entityId: String(targetTable._id),
            amount: 0,
            reason: `Merged ${sourceTables.map((t) => t.name).join(', ')} into ${targetTable.name} (${moveResult.modifiedCount} active order(s))`
        }).catch(() => {});

        res.status(200).json({
            success: true,
            message: `Merged ${sourceTables.map((t) => t.name).join(', ')} into ${targetTable.name}.`,
            data: { targetTable, mergedFrom: sourceTables.map((t) => t.name), movedOrders: moveResult.modifiedCount }
        });
    } catch (error) {
        next(error);
    }
};