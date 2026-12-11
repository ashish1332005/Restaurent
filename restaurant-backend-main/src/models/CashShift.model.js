const mongoose = require('mongoose');

const pettyExpenseSchema = new mongoose.Schema({
    title: {
        type: String,
        required: true,
        trim: true,
        maxlength: 120
    },
    amount: {
        type: Number,
        required: true,
        min: 0
    },
    category: {
        type: String,
        trim: true,
        default: 'Supplies'
    },
    addedByName: {
        type: String,
        trim: true,
        default: 'Staff'
    },
    addedAt: {
        type: Date,
        default: Date.now
    }
});

const cashShiftSchema = new mongoose.Schema({
    branchId: {
        type: mongoose.Schema.Types.ObjectId,
        ref: 'Branch',
        required: true,
        index: true
    },
    status: {
        type: String,
        enum: ['Open', 'Closed'],
        default: 'Open'
    },
    openedBy: {
        type: mongoose.Schema.Types.ObjectId,
        ref: 'User'
    },
    openedByName: {
        type: String,
        trim: true,
        default: 'Owner'
    },
    openedAt: {
        type: Date,
        default: Date.now
    },
    openingCash: {
        type: Number,
        default: 0,
        min: 0
    },
    expenses: {
        type: [pettyExpenseSchema],
        default: []
    },
    closedBy: {
        type: mongoose.Schema.Types.ObjectId,
        ref: 'User',
        default: null
    },
    closedByName: {
        type: String,
        trim: true,
        default: ''
    },
    closedAt: {
        type: Date,
        default: null
    },
    cashSales: { type: Number, default: 0 },
    upiSales: { type: Number, default: 0 },
    cardSales: { type: Number, default: 0 },
    otherSales: { type: Number, default: 0 },
    totalSales: { type: Number, default: 0 },
    totalDiscounts: { type: Number, default: 0 },
    totalExpenses: { type: Number, default: 0 },
    totalOrders: { type: Number, default: 0 },
    cancelledOrders: { type: Number, default: 0 },
    expectedClosingCash: { type: Number, default: 0 },
    actualClosingCash: { type: Number, default: 0 },
    variance: { type: Number, default: 0 },
    notes: {
        type: String,
        trim: true,
        default: '',
        maxlength: 400
    }
}, { timestamps: true });

cashShiftSchema.index({ branchId: 1, status: 1, openedAt: -1 });

module.exports = mongoose.model('CashShift', cashShiftSchema);
