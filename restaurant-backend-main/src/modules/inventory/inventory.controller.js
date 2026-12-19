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

const normalizeHindiAndSymbols = (raw = '') => {
    const devanagariDigits = { '०': '0', '१': '1', '२': '2', '३': '3', '४': '4', '५': '5', '६': '6', '७': '7', '८': '8', '९': '9' };
    return String(raw || '')
        .replace(/[०-९]/g, (d) => devanagariDigits[d] ?? d)
        .replace(/(\d)\s*½/g, '$1.5')
        .replace(/½/g, '0.5')
        .replace(/(\d)\s*¼/g, '$1.25')
        .replace(/¼/g, '0.25')
        .replace(/(\d)\s*¾/g, '$1.75')
        .replace(/¾/g, '0.75')
        .replace(/[×✕]/g, 'x')
        .replace(/(\d+)\s*\/\s*2\b/g, (_, n) => (Number(n) / 2).toString())
        .replace(/(\d+)\s*\/\s*4\b/g, (_, n) => (Number(n) / 4).toString())
        .replace(/किलो(?:ग्राम)?/g, 'kg')
        .replace(/ग्राम/g, 'g')
        .replace(/लीटर/g, 'L')
        .replace(/दर्जन/g, 'dozen')
        .replace(/पैकेट/g, 'pkt')
        .replace(/नग|पीस/g, 'pcs')
        .replace(/\/-/g, '');
};

const normalizeUnit = (raw = '') => {
    const u = String(raw || '').trim().toLowerCase();
    if (['kg', 'kgs', 'kilo', 'kilogram', 'kilograms', 'k.g', 'k.g.'].includes(u)) return 'kg';
    if (['g', 'gm', 'gms', 'gram', 'grams', 'gr'].includes(u)) return 'g';
    if (['l', 'ltr', 'ltrs', 'liter', 'litre', 'liters', 'litres', 'lt'].includes(u)) return 'L';
    if (['ml', 'milliliter', 'millilitre', 'm.l'].includes(u)) return 'ml';
    if (['pcs', 'pc', 'piece', 'pieces', 'nos', 'no', 'unit', 'units', 'nag'].includes(u)) return 'pcs';
    if (['pkt', 'pkts', 'pack', 'packs', 'packet', 'packets', 'bag', 'bags', 'pouch'].includes(u)) return 'pkt';
    if (['box', 'boxes', 'tin', 'tins', 'bottle', 'bottles', 'btl', 'can', 'cans', 'jar'].includes(u)) return u.replace(/es$|s$/, '') || 'box';
    if (['dozen', 'doz', 'dz'].includes(u)) return 'dozen';
    return 'kg';
};

const parseInventoryLines = (rawText = '', { strictBill = false } = {}) => {
    const normalized = normalizeHindiAndSymbols(rawText)
        // Remove thousands commas inside currency numbers: 2,100.00 -> 2100.00
        .replace(/(\d),(\d{3})(?=\D|$)/g, '$1$2');
    const lines = normalized
        .split(/\r?\n|,|;/)
        .map((l) => l.replace(/\t+/g, '  ').trim().replace(/^(?:sr\.?\s*)?(?:\d{1,3}[.)]|\*|-|•)\s*/i, '').trim())
        .filter((l) => l.length >= 2);

    const ignorePattern = /^(total|sub\s*total|grand\s*total|net\s*amount|amount\s*paid|balance|gst|gstin|cgst|sgst|igst|tax|invoice|pur-\d|bill\s*(?:no|number|date)?|memo|cash\s*memo|purchase\s*(?:invoice|date|bill)|date|time|phone|mobile|mob|tel|address|thank|thanks|visit|together|cash|upi|paid|payment|status|discount|extra\s*charges|round\s*off|authorized|signatory|signature|sign|sr\.?\s*no|s\.?\s*no|particulars|description|qty|quantity|item\s*name|item|rate|price|amount|hsn|sac|supplier|vendor|stock\s*(?:in|update)|inventory|building|restaurant|kitchen|good\s*food|mehmaan|www\.|http|@)/i;
    const rejectContainsPattern = /(www\.|\.com\b|\.in\b|@|suppliers?|authorized\s+signatory|purchase\s+invoice|payment\s+status|inventory\s+has\s+been|thank\s+you|good\s+food|restaurant\s+management|rajasthan|bhilwara|jaipur|udaipur|kota|bhopal|indore|delhi|mumbai|gujarat|maharashtra|grand\s+total|amount\s+paid|balance\s+due|extra\s+charges)/i;
    const unitRegex = /(\d+(?:\.\d+)?)\s*(kgs?|kilos?|kilograms?|k\.g\.?|gms?|grams?|gr|g|ltrs?|liters?|litres?|lt|l|ml|m\.l|pcs?|pieces?|nos?|nag|pkts?|packs?|packets?|bags?|pouch|boxes?|tins?|bottles?|btl|cans?|jar|dozens?|doz|dz)\b/i;

    const results = [];
    const seen = new Set();

    for (const line of lines) {
        if (ignorePattern.test(line) || rejectContainsPattern.test(line)) continue;
        if (/^\d{1,2}[-/]\d{1,2}[-/]\d{2,4}$/.test(line)) continue;
        if (/^\+?\d[\d\s-]{7,}$/.test(line)) continue; // Phone numbers

        let ingredientName = '';
        let quantity = 1;
        let unit = 'kg';
        let unitPrice = 0;
        let matchedStructured = false;

        // Check for "Item 5kg x 360 = 1800" pattern
        const mulMatch = line.match(/^(.*?)\s+(\d+(?:\.\d+)?)\s*(kgs?|gms?|g|ltrs?|l|ml|pcs?|pkts?|dozen|box|tin)?\s*(?:x|@)\s*(\d+(?:\.\d+)?)(?:\s*=\s*(\d+(?:\.\d+)?))?/i);
        const match = line.match(unitRegex);
        if (mulMatch && mulMatch[1].trim().length >= 2) {
            ingredientName = mulMatch[1].trim();
            quantity = Number(mulMatch[2]) || 1;
            unit = mulMatch[3] ? normalizeUnit(mulMatch[3]) : 'kg';
            const rate = Number(mulMatch[4]) || 0;
            const total = Number(mulMatch[5]) || 0;
            unitPrice = total > 0 ? total : (rate * quantity);
            matchedStructured = true;
        } else if (match) {
            quantity = Number(match[1]) || 1;
            unit = normalizeUnit(match[2]);
            const before = line.slice(0, match.index).replace(/[-:–=|]+$/, '').trim();
            const after = line.slice(match.index + match[0].length).replace(/^[-:–=|]+/, '').trim();
            ingredientName = before || after.replace(/(?:rs\.?|₹)\s*\d+(?:\.\d+)?/gi, '').trim();
            // Remove tax % tokens like "5%" or "18%" before extracting total price
            const afterNoPct = after.replace(/\d+(?:\.\d+)?\s*%/g, ' ');
            const nums = [...afterNoPct.matchAll(/(?:rs\.?|₹)?\s*(\d+(?:\.\d+)?)/gi)].map((m) => Number(m[1])).filter((n) => Number.isFinite(n) && n > 0);
            if (nums.length) unitPrice = nums[nums.length - 1];
            matchedStructured = true;
        } else {
            // Fallback: "Paneer 5 1800" or "Tomato - 10"
            const simple = line.match(/^([^\d\-:=]{2,50}?)\s*[-:=]?\s+(\d+(?:\.\d+)?)(?:\s+(?:rs\.?|₹)?(\d+(?:\.\d+)?))?(?:\s+(?:rs\.?|₹)?(\d+(?:\.\d+)?))?$/i);
            if (simple) {
                ingredientName = simple[1].trim();
                quantity = Number(simple[2]) || 1;
                unitPrice = Number(simple[4] || simple[3] || 0);
                matchedStructured = true;
            } else if (!strictBill && /^[^\d]{2,40}$/.test(line)) {
                ingredientName = line;
                quantity = 1;
                matchedStructured = true;
            }
        }

        if (!matchedStructured) continue;

        ingredientName = ingredientName
            .replace(/^\d{1,3}\s+/, '') // strip leading serial number without dot ("1 Basmati Rice")
            .replace(/[^\p{L}\p{M}0-9\s&/'()-]/gu, '')
            .replace(/\s+/g, ' ')
            .trim();
        if (ingredientName.length < 2 || ignorePattern.test(ingredientName) || rejectContainsPattern.test(ingredientName)) continue;
        // Skip OCR artifacts that are just headers/words with no reasonable name
        if (strictBill && /^\d+$/.test(ingredientName)) continue;
        if (strictBill && unit === 'kg' && quantity > 500 && unitPrice === 0) continue;

        const key = ingredientName.toLowerCase();
        if (seen.has(key)) continue;
        seen.add(key);

        results.push({
            ingredientName: ingredientName.replace(/\b[a-z]/g, (ch) => ch.toUpperCase()),
            quantity: round2(quantity),
            unit,
            unitPrice: round2(unitPrice),
            threshold: unit === 'g' || unit === 'ml' ? 500 : Math.max(2, Math.round(quantity * 0.25))
        });
    }

    return results.slice(0, 80);
};

exports.parseInventoryLines = parseInventoryLines;

const HANDWRITTEN_BILL_PROMPT = `You are an expert OCR assistant for Indian restaurant supplier bills, including HANDWRITTEN (pen-written) mandi/kirana slips, faded thermal receipts, WhatsApp photos, and printed GST invoices.
Carefully read EVERY line item even if handwriting is messy, tilted, in Hindi/Devanagari, or Hinglish.
Convert Hindi item names and Devanagari numerals (०-९) into clean English names and standard digits.
Examples:
- "पनीर 5 किलो 1800" -> {"ingredientName":"Paneer","quantity":5,"unit":"kg","unitPrice":1800}
- "टमाटर 2.5 kg x 40 = 100" -> {"ingredientName":"Tomato","quantity":2.5,"unit":"kg","unitPrice":100}
- "1/2 kg अदरक 80" -> {"ingredientName":"Ginger","quantity":0.5,"unit":"kg","unitPrice":80}
- "दूध 10 ltr 620" -> {"ingredientName":"Milk","quantity":10,"unit":"L","unitPrice":620}
- "Butter 4 pkt 240" -> {"ingredientName":"Butter","quantity":4,"unit":"pkt","unitPrice":240}
Rules:
1. Return ONLY a valid JSON array of objects with keys: ingredientName (string), quantity (number), unit (one of: kg, g, L, ml, pcs, pkt, box, dozen, tin, bottle), unitPrice (number, total line amount in INR, 0 if not written).
2. Ignore headers, shop name, phone numbers, dates, GST/CGST/SGST rows, totals, signatures, balances, and discounts.
3. If quantity is missing, use 1. If a line has Rate and Amount columns, use the Amount as unitPrice.`;

const callOcrSpace = async (dataUri, ocrKey, engine = '2') => {
    const form = new URLSearchParams();
    form.append('base64Image', dataUri);
    form.append('language', 'eng');
    form.append('isTable', 'true');
    form.append('scale', 'true');
    form.append('detectOrientation', 'true');
    form.append('OCREngine', engine);
    const ocrResp = await fetch('https://api.ocr.space/parse/image', {
        method: 'POST',
        headers: { apikey: ocrKey, 'Content-Type': 'application/x-www-form-urlencoded' },
        body: form.toString()
    });
    const ocrJson = await ocrResp.json();
    return (ocrJson?.ParsedResults || []).map((r) => r.ParsedText || '').join('\n').trim();
};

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

        // 1. Prefer Gemini Vision (best accuracy for handwritten pen-written & Hindi/English bills)
        if (process.env.GEMINI_API_KEY) {
            const models = ['gemini-2.5-flash', 'gemini-2.0-flash', 'gemini-1.5-flash'];
            for (const model of models) {
                try {
                    const geminiUrl = `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent?key=${encodeURIComponent(process.env.GEMINI_API_KEY)}`;
                    const gemResp = await fetch(geminiUrl, {
                        method: 'POST',
                        headers: { 'Content-Type': 'application/json' },
                        body: JSON.stringify({
                            generationConfig: {
                                temperature: 0,
                                responseMimeType: 'application/json'
                            },
                            contents: [{
                                parts: [
                                    { text: HANDWRITTEN_BILL_PROMPT },
                                    { inline_data: { mime_type: mimeType, data: cleanBase64 } }
                                ]
                            }]
                        })
                    });
                    if (!gemResp.ok) continue;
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
                                    threshold: normalizeUnit(e.unit || 'kg') === 'g' || normalizeUnit(e.unit || 'kg') === 'ml'
                                        ? 500
                                        : Math.max(2, Math.round(Number(e.quantity || 4) * 0.25))
                                }))
                                .filter((e) => e.ingredientName.length >= 2 && e.quantity > 0);
                            if (items.length) {
                                return res.status(200).json({
                                    success: true,
                                    data: { source: `gemini_vision:${model}`, rawText: rawOut, items }
                                });
                            }
                        }
                    }
                } catch (_) {
                    // Try next Gemini model
                }
            }
        }

        // 2. OCR.space fallback (tries Engine 2 for photos/handwriting, then Engine 1 for printed tables)
        const ocrKey = process.env.OCR_SPACE_API_KEY || 'helloworld';
        const dataUri = `data:${mimeType};base64,${cleanBase64}`;
        let extractedText = '';
        try {
            extractedText = await callOcrSpace(dataUri, ocrKey, '2');
            if (!extractedText) {
                extractedText = await callOcrSpace(dataUri, ocrKey, '1');
            }
        } catch (_) {
            extractedText = '';
        }
        const items = parseInventoryLines(extractedText, { strictBill: true });

        res.status(200).json({
            success: true,
            data: {
                source: 'ocr_space',
                rawText: extractedText,
                items,
                warning: !process.env.GEMINI_API_KEY
                    ? 'Tip: Handwritten bills work with highest accuracy when GEMINI_API_KEY is added in Render Environment.'
                    : ''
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
            const unitPrice = Math.max(0, round2(Number(entry.unitPrice ?? 0)));
            const costPerUnit = unitPrice > 0 && quantity > 0 ? round2(unitPrice / quantity) : 0;
            if (ingredientName.length < 2 || !Number.isFinite(quantity) || quantity <= 0) continue;

            const setFields = { unit };
            if (costPerUnit > 0) setFields.costPerUnit = costPerUnit;

            const inv = await Inventory.findOneAndUpdate(
                { branchId, ingredientName },
                {
                    $inc: { quantity },
                    $set: setFields,
                    $setOnInsert: { branchId, ingredientName, threshold }
                },
                { returnDocument: 'after', upsert: true, runValidators: true, setDefaultsOnInsert: true }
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

exports.deleteInventoryItem = async (req, res, next) => {
    try {
        const item = await Inventory.findById(req.params.id);
        if (!item) return res.status(404).json({ success: false, message: 'Inventory item not found' });
        await assertBranchAccess(req.user, item.branchId);
        await Inventory.findByIdAndDelete(item._id);
        res.status(200).json({ success: true, message: 'Inventory item deleted' });
    } catch (error) { next(error); }
};
