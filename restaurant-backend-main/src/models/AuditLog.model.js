const mongoose = require('mongoose');

const auditLogSchema = new mongoose.Schema({
    branchId: {
        type: mongoose.Schema.Types.ObjectId,
        ref: 'Branch',
        required: true,
        index: true
    },
    actorId: {
        type: mongoose.Schema.Types.ObjectId,
        ref: 'User',
        default: null
    },
    actorName: {
        type: String,
        trim: true,
        default: 'Staff'
    },
    actorRole: {
        type: String,
        trim: true,
        default: ''
    },
    action: {
        type: String,
        enum: [
            'ORDER_CANCELLED',
            'ORDER_REFUNDED',
            'MANUAL_DISCOUNT',
            'TABLE_MERGED',
            'SHIFT_OPENED',
            'SHIFT_CLOSED',
            'PETTY_EXPENSE'
        ],
        required: true
    },
    entityId: {
        type: String,
        default: ''
    },
    amount: {
        type: Number,
        default: 0
    },
    reason: {
        type: String,
        trim: true,
        default: ''
    },
    meta: {
        type: mongoose.Schema.Types.Mixed,
        default: {}
    }
}, { timestamps: true });

auditLogSchema.index({ branchId: 1, createdAt: -1 });

module.exports = mongoose.model('AuditLog', auditLogSchema);
