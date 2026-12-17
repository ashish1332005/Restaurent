const mongoose = require('mongoose');

const reservationSchema = new mongoose.Schema({
    branchId: {
        type: mongoose.Schema.Types.ObjectId,
        ref: 'Branch',
        required: true
    },
    userId: {
        type: mongoose.Schema.Types.ObjectId,
        ref: 'User',
        default: null
    },
    customerName: {
        type: String,
        required: [true, 'Guest name is required'],
        trim: true,
        maxlength: 100
    },
    customerPhone: {
        type: String,
        trim: true,
        default: '',
        maxlength: 20
    },
    tableId: {
        type: mongoose.Schema.Types.ObjectId,
        ref: 'Table',
        default: null
    },
    date: {
        type: Date,
        required: true
    },
    timeSlot: {
        type: String,
        required: true,
        trim: true,
        maxlength: 40
    },
    guests: {
        type: Number,
        required: true,
        min: 1,
        max: 100
    },
    status: {
        type: String,
        enum: ['Pending', 'Confirmed', 'Seated', 'Completed', 'Cancelled'],
        default: 'Confirmed'
    },
    specialRequests: {
        type: String,
        trim: true,
        default: '',
        maxlength: 300
    }
}, {
    timestamps: true
});

reservationSchema.index({ branchId: 1, date: 1, status: 1 });
reservationSchema.index({ tableId: 1, date: 1, timeSlot: 1 });

module.exports = mongoose.model('Reservation', reservationSchema);
