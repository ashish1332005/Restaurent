const mongoose = require('mongoose');

const mediaFileSchema = new mongoose.Schema({
    mimeType: {
        type: String,
        required: true,
        enum: ['image/jpeg', 'image/png', 'image/webp']
    },
    data: {
        type: Buffer,
        required: true
    },
    size: {
        type: Number,
        required: true
    }
}, {
    timestamps: true
});

module.exports = mongoose.model('MediaFile', mediaFileSchema);
