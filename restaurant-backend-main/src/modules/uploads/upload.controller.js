const MediaFile = require('../../models/MediaFile.model');

const extensions = Object.freeze({
    'image/jpeg': '.jpg',
    'image/png': '.png',
    'image/webp': '.webp'
});

exports.saveImage = async (req, res, next) => {
    try {
        if (!req.file) return res.status(400).json({ success: false, message: 'Choose a JPEG, PNG or WebP image' });
        const extension = extensions[req.file.mimetype];
        if (!extension) return res.status(415).json({ success: false, message: 'Only JPEG, PNG and WebP images are allowed' });
        const saved = await MediaFile.create({
            mimeType: req.file.mimetype,
            data: req.file.buffer,
            size: req.file.buffer.length
        });
        res.status(201).json({ success: true, data: { url: '/api/v1/media/' + saved._id } });
    } catch (error) {
        next(error);
    }
};

exports.serveMedia = async (req, res, next) => {
    try {
        const file = await MediaFile.findById(req.params.id).lean();
        if (!file) return res.status(404).json({ success: false, message: 'Image not found' });
        res.set('Content-Type', file.mimeType);
        res.set('Cross-Origin-Resource-Policy', 'cross-origin');
        res.set('Access-Control-Allow-Origin', '*');
        res.set('Cache-Control', 'public, max-age=31536000, immutable');
        res.send(Buffer.isBuffer(file.data) ? file.data : Buffer.from(file.data.buffer || file.data));
    } catch (error) {
        next(error);
    }
};