const mongoose = require('mongoose');

const invoiceCounterSchema = new mongoose.Schema({
    branchId: {
        type: mongoose.Schema.Types.ObjectId,
        ref: 'Branch',
        required: true
    },
    year: {
        type: Number,
        required: true
    },
    seq: {
        type: Number,
        default: 0
    }
});

invoiceCounterSchema.index({ branchId: 1, year: 1 }, { unique: true });

module.exports = mongoose.model('InvoiceCounter', invoiceCounterSchema);
