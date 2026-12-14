const mongoose = require('mongoose');

const poLineSchema = new mongoose.Schema({
    inventoryId: { type: mongoose.Schema.Types.ObjectId, ref: 'Inventory', default: null },
    ingredientName: { type: String, required: true, trim: true, maxlength: 100 },
    quantity: { type: Number, required: true, min: 0.01 },
    unit: { type: String, required: true, trim: true, maxlength: 20 },
    unitPrice: { type: Number, required: true, min: 0 },
    amount: { type: Number, required: true, min: 0 }
}, { _id: false });

const purchaseOrderSchema = new mongoose.Schema({
    branchId: { type: mongoose.Schema.Types.ObjectId, ref: 'Branch', required: true, index: true },
    poNumber: { type: String, required: true, trim: true },
    vendorName: { type: String, required: true, trim: true, maxlength: 120 },
    vendorPhone: { type: String, trim: true, default: '', maxlength: 20 },
    items: { type: [poLineSchema], default: [] },
    subTotal: { type: Number, default: 0, min: 0 },
    deliveryCharges: { type: Number, default: 0, min: 0 },
    grandTotal: { type: Number, default: 0, min: 0 },
    status: { type: String, enum: ['Pending', 'Received'], default: 'Pending' },
    receivedAt: { type: Date, default: null },
    notes: { type: String, trim: true, default: '', maxlength: 300 },
    createdBy: { type: mongoose.Schema.Types.ObjectId, ref: 'User', default: null },
    createdByName: { type: String, trim: true, default: 'Owner' }
}, { timestamps: true });

purchaseOrderSchema.index({ branchId: 1, createdAt: -1 });

module.exports = mongoose.model('PurchaseOrder', purchaseOrderSchema);
