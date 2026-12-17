const mongoose = require('mongoose');

const supplierSchema = new mongoose.Schema({
    branchId: {
        type: mongoose.Schema.Types.ObjectId,
        ref: 'Branch',
        required: true,
        index: true
    },
    name: {
        type: String,
        required: [true, 'Supplier name is required'],
        trim: true,
        maxlength: 120
    },
    phone: {
        type: String,
        trim: true,
        default: '',
        maxlength: 20
    },
    gstNumber: {
        type: String,
        trim: true,
        default: '',
        maxlength: 30
    },
    category: {
        type: String,
        trim: true,
        default: 'General Groceries',
        maxlength: 60
    },
    notes: {
        type: String,
        trim: true,
        default: '',
        maxlength: 300
    },
    isActive: {
        type: Boolean,
        default: true
    }
}, { timestamps: true });

supplierSchema.index({ branchId: 1, name: 1 });

module.exports = mongoose.model('Supplier', supplierSchema);
