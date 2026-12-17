const Reservation = require('../../models/Reservation.model');
const Table = require('../../models/Table.model');
const { assertBranchAccess, isSuperAdmin } = require('../../utils/access-scope');

const getBranchId = (req) => req.body?.branchId || req.query?.branchId || req.user.branchId;

const hasSlotConflict = (existingList, targetTableId, targetSlot) => {
    if (!targetTableId) return false;
    const normalizedSlot = String(targetSlot || '').trim().toLowerCase();
    return existingList.some(
        (r) =>
            String(r.tableId || '') === String(targetTableId) &&
            String(r.timeSlot || '').trim().toLowerCase() === normalizedSlot &&
            ['Pending', 'Confirmed', 'Seated'].includes(r.status)
    );
};

exports.hasSlotConflict = hasSlotConflict;

exports.getReservations = async (req, res, next) => {
    try {
        const branchId = getBranchId(req);
        if (!branchId && !isSuperAdmin(req.user)) {
            return res.status(400).json({ success: false, message: 'branchId is required' });
        }
        if (branchId) await assertBranchAccess(req.user, branchId);
        const query = branchId ? { branchId } : {};
        if (req.query.status) query.status = req.query.status;
        if (req.query.date) {
            const d = new Date(req.query.date);
            if (!Number.isNaN(d.getTime())) {
                const start = new Date(d.getFullYear(), d.getMonth(), d.getDate());
                const end = new Date(start.getTime() + 24 * 60 * 60 * 1000);
                query.date = { $gte: start, $lt: end };
            }
        }
        const rows = await Reservation.find(query)
            .populate('tableId', 'name section capacity status')
            .sort({ date: 1, createdAt: -1 })
            .limit(150)
            .lean();
        res.status(200).json({ success: true, count: rows.length, data: rows });
    } catch (error) {
        next(error);
    }
};

exports.createReservation = async (req, res, next) => {
    try {
        const branchId = getBranchId(req);
        if (!branchId) return res.status(400).json({ success: false, message: 'branchId is required' });
        await assertBranchAccess(req.user, branchId);

        const customerName = String(req.body.customerName || '').trim().slice(0, 100);
        const customerPhone = String(req.body.customerPhone || '').replace(/\D/g, '').slice(-10);
        const timeSlot = String(req.body.timeSlot || '').trim().slice(0, 40);
        const guests = Number.parseInt(req.body.guests, 10) || 2;
        const rawDate = req.body.date ? new Date(req.body.date) : new Date();
        if (!customerName || !timeSlot || Number.isNaN(rawDate.getTime()) || guests < 1) {
            return res.status(400).json({ success: false, message: 'Guest name, valid date, time slot, and party size are required.' });
        }

        const dayStart = new Date(rawDate.getFullYear(), rawDate.getMonth(), rawDate.getDate());
        const dayEnd = new Date(dayStart.getTime() + 24 * 60 * 60 * 1000);
        const tableId = req.body.tableId || null;

        if (tableId) {
            const table = await Table.findById(tableId);
            if (!table || String(table.branchId) !== String(branchId)) {
                return res.status(400).json({ success: false, message: 'Invalid table for this branch.' });
            }
            const sameDay = await Reservation.find({
                branchId,
                tableId,
                date: { $gte: dayStart, $lt: dayEnd }
            }).lean();
            if (hasSlotConflict(sameDay, tableId, timeSlot)) {
                return res.status(409).json({ success: false, message: `Table ${table.name} is already reserved for ${timeSlot}.` });
            }
            if (table.status === 'Available') {
                table.status = 'Reserved';
                await table.save();
            }
        }

        const reservation = await Reservation.create({
            branchId,
            userId: req.user.id,
            customerName,
            customerPhone,
            tableId,
            date: dayStart,
            timeSlot,
            guests,
            status: 'Confirmed',
            specialRequests: String(req.body.specialRequests || '').trim().slice(0, 300)
        });

        const populated = await Reservation.findById(reservation._id).populate('tableId', 'name section capacity status');
        res.status(201).json({ success: true, data: populated });
    } catch (error) {
        next(error);
    }
};

exports.updateReservationStatus = async (req, res, next) => {
    try {
        const reservation = await Reservation.findById(req.params.id);
        if (!reservation) return res.status(404).json({ success: false, message: 'Reservation not found.' });
        await assertBranchAccess(req.user, reservation.branchId);

        const nextStatus = String(req.body.status || '').trim();
        if (!['Confirmed', 'Seated', 'Completed', 'Cancelled'].includes(nextStatus)) {
            return res.status(400).json({ success: false, message: 'Invalid reservation status.' });
        }

        reservation.status = nextStatus;
        await reservation.save();

        if (reservation.tableId) {
            if (nextStatus === 'Seated') {
                await Table.findByIdAndUpdate(reservation.tableId, { status: 'Occupied' });
            } else if (nextStatus === 'Cancelled' || nextStatus === 'Completed') {
                const table = await Table.findById(reservation.tableId);
                if (table && table.status === 'Reserved') {
                    table.status = 'Available';
                    await table.save();
                }
            }
        }

        const populated = await Reservation.findById(reservation._id).populate('tableId', 'name section capacity status');
        res.status(200).json({ success: true, data: populated });
    } catch (error) {
        next(error);
    }
};
