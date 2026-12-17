const Inventory = require('../../models/Inventory.model');
const InventoryMovement = require('../../models/InventoryMovement.model');
const PurchaseOrder = require('../../models/PurchaseOrder.model');
const Supplier = require('../../models/Supplier.model');
const { assertBranchAccess, isSuperAdmin } = require('../../utils/access-scope');

const getRequestedBranchId = (req) => req.body?.branchId || req.query?.branchId || req.user.branchId;

const emitInventoryAlert = (branchId, inventory) => {
    try {
        const io = require('../../services/socket.service').getIo();
        io.to(`branch_${branchId}`).emit('inventoryAlert', inventory);
    } catch (_) {
        // Inventory persistence must not depend on the realtime server.
    }
};

exports.getInventory = async (req, res, next) => {
    try {
        const branchId = getRequestedBranchId(req);
        if (!branchId && !isSuperAdmin(req.user)) return res.status(400).json({ success: false, message: 'branchId is required' });
        if (branchId) await assertBranchAccess(req.user, branchId);
        const inventory = await Inventory.find(branchId ? { branchId } : {}).sort({ ingredientName: 1 });
        res.status(200).json({ success: true, count: inventory.length, data: inventory });
    } catch (error) {
        next(error);
    }
};

exports.updateStock = async (req, res, next) => {
    try {
        const branchId = getRequestedBranchId(req);
        await assertBranchAccess(req.user, branchId);
        const ingredientName = String(req.body.ingredientName || '').trim();
        const quantityDelta = Number(req.body.quantityDelta ?? req.body.quantity);
        const unit = req.body.unit === undefined ? undefined : String(req.body.unit).trim();
        const threshold = req.body.threshold === undefined ? undefined : Number(req.body.threshold);
        if (ingredientName.length < 2 || ingredientName.length > 100) return res.status(400).json({ success: false, message: 'Please provide a valid ingredient name' });
        if (!Number.isFinite(quantityDelta) || quantityDelta === 0 || Math.abs(quantityDelta) > 1000000) return res.status(400).json({ success: false, message: 'Please provide a valid stock adjustment' });
        if (unit !== undefined && (!unit || unit.length > 20)) return res.status(400).json({ success: false, message: 'Please provide a valid unit' });
        if (threshold !== undefined && (!Number.isFinite(threshold) || threshold < 0)) return res.status(400).json({ success: false, message: 'Please provide a valid threshold' });

        const existing = await Inventory.findOne({ branchId, ingredientName });
        if (!existing && quantityDelta < 0) return res.status(409).json({ success: false, message: 'Stock cannot go below zero' });
        if (!existing && !unit) return res.status(400).json({ success: false, message: 'unit is required for a new inventory item' });
        const requestedType = String(req.body.type || '').trim();
        const inferredType = quantityDelta > 0 ? (existing ? 'Purchase' : 'Opening') : 'Usage';
        const movementType = requestedType || inferredType;
        if (!['Opening', 'Purchase', 'Usage', 'Wastage', 'Correction'].includes(movementType)) return res.status(400).json({ success: false, message: 'Invalid inventory movement type' });
        if (['Purchase', 'Opening'].includes(movementType) && quantityDelta < 0) return res.status(400).json({ success: false, message: `${movementType} quantity must increase stock` });
        if (['Usage', 'Wastage'].includes(movementType) && quantityDelta > 0) return res.status(400).json({ success: false, message: `${movementType} quantity must reduce stock` });

        const set = {};
        if (unit !== undefined) set.unit = unit;
        if (threshold !== undefined) set.threshold = threshold;
        if (req.body.costPerUnit !== undefined && Number.isFinite(Number(req.body.costPerUnit)) && Number(req.body.costPerUnit) >= 0) {
            set.costPerUnit = Math.round(Number(req.body.costPerUnit) * 100) / 100;
        }
        if (req.body.expiryDate !== undefined) {
            const parsedExp = req.body.expiryDate ? new Date(req.body.expiryDate) : null;
            if (!parsedExp || !Number.isNaN(parsedExp.getTime())) {
                set.expiryDate = parsedExp;
            }
        }
        let inventory;
        if (quantityDelta < 0) {
            inventory = await Inventory.findOneAndUpdate({ branchId, ingredientName, quantity: { $gte: Math.abs(quantityDelta) } }, { $inc: { quantity: quantityDelta }, $set: set }, { new: true, runValidators: true });
            if (!inventory) return res.status(409).json({ success: false, message: 'Stock cannot go below zero' });
        } else {
            inventory = await Inventory.findOneAndUpdate({ branchId, ingredientName }, { $inc: { quantity: quantityDelta }, $set: set, $setOnInsert: { branchId, ingredientName, unit, threshold: threshold ?? 10 } }, { new: true, upsert: true, runValidators: true, setDefaultsOnInsert: true });
        }
        await InventoryMovement.create({ branchId, inventoryId: inventory._id, ingredientName: inventory.ingredientName, type: movementType, quantityDelta, balanceAfter: inventory.quantity, unit: inventory.unit, reason: String(req.body.reason || '').trim().slice(0, 250), createdBy: req.user._id });
        if (inventory.quantity <= inventory.threshold) emitInventoryAlert(branchId, inventory);
        res.status(200).json({ success: true, data: inventory });
    } catch (error) {
        next(error);
    }
};
exports.getMovements = async (req, res, next) => {
    try {
        const branchId = getRequestedBranchId(req);
        if (!branchId && !isSuperAdmin(req.user)) return res.status(400).json({ success: false, message: 'branchId is required' });
        if (branchId) await assertBranchAccess(req.user, branchId);
        const query = branchId ? { branchId } : {};
        if (req.query.inventoryId) query.inventoryId = req.query.inventoryId;
        const records = await InventoryMovement.find(query).populate('createdBy', 'name').sort({ createdAt: -1 }).limit(300).lean();
        res.status(200).json({ success: true, count: records.length, data: records });
    } catch (error) { next(error); }
};

const round2 = (v) => Math.round(Number(v || 0) * 100) / 100;

const receivePoLinesIntoStock = async (po, userId) => {
    for (const line of po.items || []) {
        const setFields = {};
        if (Number(line.unitPrice || 0) > 0) setFields.costPerUnit = round2(line.unitPrice);
        const inventory = await Inventory.findOneAndUpdate(
            { branchId: po.branchId, ingredientName: line.ingredientName },
            {
                $inc: { quantity: line.quantity },
                ...(Object.keys(setFields).length ? { $set: setFields } : {}),
                $setOnInsert: { branchId: po.branchId, ingredientName: line.ingredientName, unit: line.unit, threshold: 10 }
            },
            { new: true, upsert: true, runValidators: true, setDefaultsOnInsert: true }
        );
        await InventoryMovement.create({
            branchId: po.branchId,
            inventoryId: inventory._id,
            ingredientName: inventory.ingredientName,
            type: 'Purchase',
            quantityDelta: line.quantity,
            balanceAfter: inventory.quantity,
            unit: inventory.unit,
            reason: `PO ${po.poNumber} from ${po.vendorName}`,
            createdBy: userId
        });
    }
};

exports.getPurchaseOrders = async (req, res, next) => {
    try {
        const branchId = getRequestedBranchId(req);
        if (!branchId && !isSuperAdmin(req.user)) return res.status(400).json({ success: false, message: 'branchId is required' });
        if (branchId) await assertBranchAccess(req.user, branchId);
        const orders = await PurchaseOrder.find(branchId ? { branchId } : {}).sort({ createdAt: -1 }).limit(100).lean();
        res.status(200).json({ success: true, count: orders.length, data: orders });
    } catch (error) { next(error); }
};

exports.createPurchaseOrder = async (req, res, next) => {
    try {
        const branchId = getRequestedBranchId(req);
        if (!branchId) return res.status(400).json({ success: false, message: 'branchId is required' });
        await assertBranchAccess(req.user, branchId);

        const vendorName = String(req.body.vendorName || '').trim().slice(0, 120);
        if (!vendorName) return res.status(400).json({ success: false, message: 'Vendor name is required' });
        const rawItems = Array.isArray(req.body.items) ? req.body.items : [];
        if (!rawItems.length) return res.status(400).json({ success: false, message: 'Add at least one raw material item' });

        const items = rawItems.map((entry) => {
            const ingredientName = String(entry.ingredientName || '').trim().slice(0, 100);
            const quantity = Number(entry.quantity || 0);
            const unit = String(entry.unit || 'kg').trim().slice(0, 20);
            const unitPrice = Math.max(0, Number(entry.unitPrice || 0));
            const amount = round2(quantity * unitPrice);
            return { inventoryId: entry.inventoryId || null, ingredientName, quantity, unit, unitPrice, amount };
        }).filter((e) => e.ingredientName && e.quantity > 0);

        if (!items.length) return res.status(400).json({ success: false, message: 'Valid raw material items are required' });

        const subTotal = round2(items.reduce((s, e) => s + e.amount, 0));
        const deliveryCharges = Math.max(0, round2(req.body.deliveryCharges || 0));
        const grandTotal = round2(subTotal + deliveryCharges);
        const receiveNow = Boolean(req.body.receiveNow);
        const poNumber = `PO-${Date.now().toString().slice(-6)}`;

        const po = await PurchaseOrder.create({
            branchId,
            poNumber,
            vendorName,
            vendorPhone: String(req.body.vendorPhone || '').trim().slice(0, 20),
            items,
            subTotal,
            deliveryCharges,
            grandTotal,
            status: receiveNow ? 'Received' : 'Pending',
            receivedAt: receiveNow ? new Date() : null,
            notes: String(req.body.notes || '').trim().slice(0, 300),
            createdBy: req.user._id,
            createdByName: req.user.name || 'Owner'
        });

        if (receiveNow) {
            await receivePoLinesIntoStock(po, req.user._id);
        }

        res.status(201).json({ success: true, data: po });
    } catch (error) { next(error); }
};

exports.receivePurchaseOrder = async (req, res, next) => {
    try {
        const po = await PurchaseOrder.findById(req.params.id);
        if (!po) return res.status(404).json({ success: false, message: 'Purchase order not found' });
        await assertBranchAccess(req.user, po.branchId);
        if (po.status === 'Received') return res.status(409).json({ success: false, message: 'Purchase order is already received' });

        await receivePoLinesIntoStock(po, req.user._id);
        po.status = 'Received';
        po.receivedAt = new Date();
        await po.save();

        res.status(200).json({ success: true, data: po });
    } catch (error) { next(error); }
};

const normalizeUnit = (raw = '') => {
    const u = String(raw || '').trim().toLowerCase();
    if (['kg', 'kgs', 'kilo', 'kilogram', 'kilograms'].includes(u)) return 'kg';
    if (['g', 'gm', 'gms', 'gram', 'grams'].includes(u)) return 'g';
    if (['l', 'ltr', 'ltrs', 'liter', 'litre', 'liters', 'litres'].includes(u)) return 'L';
    if (['ml', 'milliliter', 'millilitre'].includes(u)) return 'ml';
    if (['pcs', 'pc', 'piece', 'pieces', 'nos', 'no', 'unit', 'units'].includes(u)) return 'pcs';
    if (['pkt', 'pkts', 'pack', 'packs', 'packet', 'packets', 'bag', 'bags'].includes(u)) return 'pkt';
    if (['box', 'boxes', 'tin', 'tins', 'bottle', 'bottles', 'btl', 'can', 'cans'].includes(u)) return u.replace(/es$|s$/, '') || 'box';
    if (['dozen', 'doz', 'dz'].includes(u)) return 'dozen';
    return 'kg';
};

const parseInventoryLines = (rawText = '') => {
    const lines = String(rawText || '')
        .split(/\r?\n|,|;/)
        .map((l) => l.trim().replace(/^(?:\d+[.)]|\*|-|•)\s+/, '').trim())
        .filter((l) => l.length >= 2);

    const ignorePattern = /^(total|sub\s*total|grand\s*total|gst|cgst|sgst|tax|invoice|bill\s*no|date|phone|mobile|address|thank|cash|upi|balance|discount|qty|item|rate|amount)/i;
    const unitRegex = /(\d+(?:\.\d+)?)\s*(kgs?|kilos?|kilograms?|gms?|grams?|g|ltrs?|liters?|litres?|l|ml|pcs?|pieces?|nos?|pkts?|packs?|packets?|bags?|boxes?|tins?|bottles?|btl|cans?|dozens?|doz|dz)\b/i;

    const results = [];
    const seen = new Set();

    for (const line of lines) {
        if (ignorePattern.test(line)) continue;
        let ingredientName = '';
        let quantity = 1;
        let unit = 'kg';
        let unitPrice = 0;

        const match = line.match(unitRegex);
        if (match) {
            quantity = Number(match[1]) || 1;
            unit = normalizeUnit(match[2]);
            const before = line.slice(0, match.index).replace(/[-:–]+$/, '').trim();
            const after = line.slice(match.index + match[0].length).trim();
            ingredientName = before || after.replace(/(?:rs\.?|₹)\s*\d+(?:\.\d+)?/gi, '').trim();
            const priceMatch = after.match(/(?:rs\.?|₹)?\s*(\d+(?:\.\d+)?)/i);
            if (priceMatch) unitPrice = Number(priceMatch[1]) || 0;
        } else {
            // Fallback: "Paneer 5" or "Tomato - 10"
            const simple = line.match(/^([a-zA-Z][a-zA-Z\s&/'-]{1,50}?)\s*[-:]?\s+(\d+(?:\.\d+)?)(?:\s+(?:rs\.?|₹)?(\d+(?:\.\d+)?))?$/);
            if (simple) {
                ingredientName = simple[1].trim();
                quantity = Number(simple[2]) || 1;
                unitPrice = Number(simple[3]) || 0;
            } else if (/^[a-zA-Z][a-zA-Z\s&/'-]{1,40}$/.test(line)) {
                ingredientName = line;
                quantity = 1;
            }
        }

        ingredientName = ingredientName.replace(/[^a-zA-Z0-9\s&/'()-]/g, '').replace(/\s+/g, ' ').trim();
        if (ingredientName.length < 2 || ignorePattern.test(ingredientName)) continue;

        const key = ingredientName.toLowerCase();
        if (seen.has(key)) continue;
        seen.add(key);

        results.push({
            ingredientName: ingredientName.replace(/\b\w/g, (ch) => ch.toUpperCase()),
            quantity: round2(quantity),
            unit,
            unitPrice: round2(unitPrice),
            threshold: unit === 'g' || unit === 'ml' ? 500 : Math.max(2, Math.round(quantity * 0.25))
        });
    }

    return results.slice(0, 80);
};

exports.parseInventoryLines = parseInventoryLines;

exports.smartParseInventory = async (req, res, next) => {
    try {
        const text = String(req.body.text || '').trim();
        const imageBase64 = String(req.body.imageBase64 || '').trim();
        const mimeType = String(req.body.mimeType || 'image/jpeg').trim();

        if (!text && !imageBase64) {
            return res.status(400).json({ success: false, message: 'Provide bill text or upload a bill image.' });
        }

        if (text && !imageBase64) {
            const items = parseInventoryLines(text);
            return res.status(200).json({ success: true, data: { source: 'text_parser', rawText: text, items } });
        }

        const cleanBase64 = imageBase64.replace(/^data:image\/[a-zA-Z0-9.+-]+;base64,/, '');

        // 1. Prefer Gemini Vision if GEMINI_API_KEY is configured
        if (process.env.GEMINI_API_KEY) {
            try {
                const geminiUrl = `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key=${encodeURIComponent(process.env.GEMINI_API_KEY)}`;
                const gemResp = await fetch(geminiUrl, {
                    method: 'POST',
                    headers: { 'Content-Type': 'application/json' },
                    body: JSON.stringify({
                        contents: [{
                            parts: [
                                { text: 'Extract all restaurant raw materials / grocery items from this supplier bill image. Return ONLY valid JSON array: [{"ingredientName":"Paneer","quantity":5,"unit":"kg","unitPrice":1800}]. Use units from kg, g, L, ml, pcs, pkt, box, dozen. Ignore totals, taxes, store headers.' },
                                { inline_data: { mime_type: mimeType, data: cleanBase64 } }
                            ]
                        }]
                    })
                });
                const gemJson = await gemResp.json();
                const rawOut = gemJson?.candidates?.[0]?.content?.parts?.[0]?.text || '';
                const jsonMatch = rawOut.match(/\[[\s\S]*\]/);
                if (jsonMatch) {
                    const parsed = JSON.parse(jsonMatch[0]);
                    if (Array.isArray(parsed) && parsed.length) {
                        const items = parsed
                            .map((e) => ({
                                ingredientName: String(e.ingredientName || '').trim().slice(0, 100),
                                quantity: round2(Number(e.quantity || 1)),
                                unit: normalizeUnit(e.unit || 'kg'),
                                unitPrice: round2(Number(e.unitPrice || 0)),
                                threshold: Math.max(2, Math.round(Number(e.quantity || 4) * 0.25))
                            }))
                            .filter((e) => e.ingredientName.length >= 2 && e.quantity > 0);
                        if (items.length) {
                            return res.status(200).json({ success: true, data: { source: 'gemini_vision', rawText: rawOut, items } });
                        }
                    }
                }
            } catch (_) {
                // Fall through to free OCR.space fallback
            }
        }

        // 2. Free OCR.space fallback (works out-of-the-box without billing)
        const ocrKey = process.env.OCR_SPACE_API_KEY || 'helloworld';
        const form = new URLSearchParams();
        form.append('base64Image', `data:${mimeType};base64,${cleanBase64}`);
        form.append('language', 'eng');
        form.append('isTable', 'true');
        form.append('OCREngine', '2');

        const ocrResp = await fetch('https://api.ocr.space/parse/image', {
            method: 'POST',
            headers: { apikey: ocrKey, 'Content-Type': 'application/x-www-form-urlencoded' },
            body: form.toString()
        });
        const ocrJson = await ocrResp.json();
        const extractedText = (ocrJson?.ParsedResults || []).map((r) => r.ParsedText || '').join('\n').trim();
        const items = parseInventoryLines(extractedText);

        res.status(200).json({
            success: true,
            data: {
                source: 'ocr_space',
                rawText: extractedText,
                items
            }
        });
    } catch (error) {
        next(error);
    }
};

exports.bulkImportInventory = async (req, res, next) => {
    try {
        const branchId = getRequestedBranchId(req);
        if (!branchId) return res.status(400).json({ success: false, message: 'branchId is required' });
        await assertBranchAccess(req.user, branchId);

        const rawItems = Array.isArray(req.body.items) ? req.body.items : [];
        if (!rawItems.length || rawItems.length > 100) {
            return res.status(400).json({ success: false, message: 'Provide between 1 and 100 inventory items to import.' });
        }

        const movementType = ['Opening', 'Purchase'].includes(String(req.body.type || '')) ? String(req.body.type) : 'Purchase';
        const reason = String(req.body.reason || 'Smart Bulk Import').trim().slice(0, 250);
        const imported = [];

        for (const entry of rawItems) {
            const ingredientName = String(entry.ingredientName || '').trim().slice(0, 100);
            const quantity = round2(Number(entry.quantity || 0));
            const unit = normalizeUnit(entry.unit || 'kg');
            const threshold = Math.max(0, round2(Number(entry.threshold ?? 5)));
            if (ingredientName.length < 2 || !Number.isFinite(quantity) || quantity <= 0) continue;

            const inv = await Inventory.findOneAndUpdate(
                { branchId, ingredientName },
                {
                    $inc: { quantity },
                    $set: { unit },
                    $setOnInsert: { branchId, ingredientName, threshold }
                },
                { new: true, upsert: true, runValidators: true, setDefaultsOnInsert: true }
            );
            await InventoryMovement.create({
                branchId,
                inventoryId: inv._id,
                ingredientName: inv.ingredientName,
                type: movementType,
                quantityDelta: quantity,
                balanceAfter: inv.quantity,
                unit: inv.unit,
                reason,
                createdBy: req.user._id
            });
            imported.push(inv);
        }

        res.status(201).json({
            success: true,
            count: imported.length,
            message: `Imported ${imported.length} item(s) into inventory.`,
            data: imported
        });
    } catch (error) {
        next(error);
    }
};

exports.getSuppliers = async (req, res, next) => {
    try {
        const branchId = getRequestedBranchId(req);
        if (!branchId && !isSuperAdmin(req.user)) return res.status(400).json({ success: false, message: 'branchId is required' });
        if (branchId) await assertBranchAccess(req.user, branchId);
        const suppliers = await Supplier.find(branchId ? { branchId, isActive: true } : { isActive: true }).sort({ name: 1 }).lean();
        res.status(200).json({ success: true, count: suppliers.length, data: suppliers });
    } catch (error) { next(error); }
};

exports.createSupplier = async (req, res, next) => {
    try {
        const branchId = getRequestedBranchId(req);
        if (!branchId) return res.status(400).json({ success: false, message: 'branchId is required' });
        await assertBranchAccess(req.user, branchId);
        const name = String(req.body.name || '').trim().slice(0, 120);
        if (name.length < 2) return res.status(400).json({ success: false, message: 'Supplier name is required' });
        const supplier = await Supplier.create({
            branchId,
            name,
            phone: String(req.body.phone || '').trim().slice(0, 20),
            gstNumber: String(req.body.gstNumber || '').trim().slice(0, 30),
            category: String(req.body.category || 'General Groceries').trim().slice(0, 60),
            notes: String(req.body.notes || '').trim().slice(0, 300)
        });
        res.status(201).json({ success: true, data: supplier });
    } catch (error) { next(error); }
};

exports.deleteSupplier = async (req, res, next) => {
    try {
        const supplier = await Supplier.findById(req.params.id);
        if (!supplier) return res.status(404).json({ success: false, message: 'Supplier not found' });
        await assertBranchAccess(req.user, supplier.branchId);
        supplier.isActive = false;
        await supplier.save();
        res.status(200).json({ success: true, message: 'Supplier removed' });
    } catch (error) { next(error); }
};
