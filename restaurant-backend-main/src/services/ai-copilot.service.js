const crypto = require('crypto');
const Inventory = require('../models/Inventory.model');
const InventoryMovement = require('../models/InventoryMovement.model');
const MenuItem = require('../models/MenuItem.model');
const Coupon = require('../models/Coupon.model');
const Table = require('../models/Table.model');
const Order = require('../models/Order.model');
const PurchaseOrder = require('../models/PurchaseOrder.model');
const AuditLog = require('../models/AuditLog.model');
const Branch = require('../models/Branch.model');
const { hashTableQrToken } = require('../utils/table-qr');

const round2 = (v) => Math.round(Number(v || 0) * 100) / 100;

const normalizeUnit = (raw = '') => {
    const u = String(raw || '').trim().toLowerCase();
    if (['kg', 'kgs', 'kilo', 'kilogram'].includes(u)) return 'kg';
    if (['g', 'gm', 'gms', 'gram', 'grams'].includes(u)) return 'g';
    if (['l', 'ltr', 'ltrs', 'liter', 'litre'].includes(u)) return 'L';
    if (['ml'].includes(u)) return 'ml';
    if (['pcs', 'pc', 'piece', 'pieces', 'nos', 'no'].includes(u)) return 'pcs';
    if (['pkt', 'pkts', 'pack', 'packet'].includes(u)) return 'pkt';
    if (['dozen', 'doz'].includes(u)) return 'dozen';
    return 'kg';
};

const normalizeHinglish = (raw = '') => String(raw || '')
    .toLowerCase()
    .replace(/\b(krdo|kr\s*do|krde|kr\s*de|kardo|kar\s*do|kro|karo|krna|karna|kijye|kijiye|plz|pls|please|bhai|yaar|zara|jara|me|mein|ko|ka|ki|ke)\b/g, ' ')
    .replace(/\b(daal|dal|daalo|dalo|jodo|jod|badhao|badha|plus|restock|kharida|kharid|purchase|buy)\b/g, ' add ')
    .replace(/\b(ghatao|ghata|nikalo|nikal|km|kam|minus|used|use|waste|wastage|kharab)\b/g, ' minus ')
    .replace(/\b(dlt|del|hatao|hata|htao|remove)\b/g, ' delete ')
    .replace(/\b(bnado|bna\s*do|bnao|bna|banado|bana\s*do|banao|bana|create|make|new)\b/g, ' create ')
    .replace(/\b(rate|daam|kimat|price)\b/g, ' price ')
    .replace(/\b(bnd|band|hide|off|unavailable|out\s*of\s*stock|close)\b/g, ' off ')
    .replace(/\b(chlu|chalu|available|show|enable|open|active)\b/g, ' on ')
    .replace(/\s+/g, ' ')
    .trim();

const parseAiAction = (rawQuestion = '') => {
    const text = String(rawQuestion || '').trim();
    if (text.length < 4) return null;
    const rawLower = text.toLowerCase();
    const q = normalizeHinglish(text);

    // 1. Clear stale unpaid orders (>18h old)
    if (/(puran|old|stale|atke|abandoned).*(order|kot).*(clear|clean|delete|cancel|off)|((clear|clean|cancel|delete)\s+(puran|old|stale)\s+order)/.test(q)) {
        return { type: 'clear_stale_orders' };
    }

    // 2. Auto-create Purchase Order for low stock items
    if (/(low\s*stock|khatam|critical|reorder).*\b(po|purchase\s*order|create)\b|(\b(po|purchase\s*order)\b.*(create|add))/.test(q)) {
        return { type: 'create_low_stock_po' };
    }

    // 3. Create Coupon in ANY word order: "WELCOME20 coupon banao 20% off" / "20% coupon WELCOME20 bna do"
    if (/coupon|offer|promo/.test(q) && /create|add|start|launch/.test(q)) {
        const codeMatch = text.match(/\b([A-Za-z0-9_-]{3,20})\b/g)?.find((w) => {
            if (!/\d/.test(w) && w !== w.toUpperCase()) return false;
            return !/^(CREATE|COUPON|OFFER|PROMO|FLAT|OFF|ADD|NEW|BANAO|BNA|BNADO|KRO|KARO|KRDO|START|LAUNCH|MIN|ORDER|FOR|RS|INR|WITH|AND|ON)$/i.test(w);
        });
        const pctMatch = text.match(/(\d{1,3})\s*%/);
        const flatMatch = text.match(/(?:flat|rs\.?|₹)\s*(\d{1,5})/i) || text.match(/(\d{1,5})\s*(?:rs\.?|₹|flat|off)/i);
        if (codeMatch && (pctMatch || flatMatch)) {
            const isPct = Boolean(pctMatch);
            const val = isPct ? Math.min(100, Math.max(1, Number(pctMatch[1]))) : Math.max(1, Number(flatMatch[1]));
            const minMatch = text.match(/min(?:imum)?\s*(?:order)?\s*(?:rs\.?|₹)?\s*(\d{1,6})/i);
            return {
                type: 'coupon_create',
                code: codeMatch.toUpperCase(),
                discountType: isPct ? 'percentage' : 'flat',
                discountValue: val,
                minOrder: minMatch ? Number(minMatch[1]) : 0
            };
        }
    }

    // 4. Add Table in ANY word order: "Table 15 add karo 6 seat" / "6 seater table 15 banao"
    const tableNum = q.match(/table\s*([a-z0-9-]+)/i);
    if (tableNum && /\b(add|create)\b/.test(q)) {
        const capMatch = q.match(/(\d{1,2})\s*(?:seat|seater|chair|person|log)/i);
        return {
            type: 'table_create',
            name: `Table ${tableNum[1].toUpperCase()}`,
            capacity: Math.max(1, Math.min(20, Number(capMatch ? capMatch[1] : 4)))
        };
    }

    // 5. Update Menu Item Price in ANY word order: "Butter Naan price 55 kro" / "55 price butter naan"
    if (/\bprice\b/.test(q)) {
        const numMatch = q.match(/(?:rs\.?|₹)?\s*(\d+(?:\.\d+)?)/);
        if (numMatch) {
            const dish = q
                .replace(/(?:rs\.?|₹)?\s*\d+(?:\.\d+)?/, ' ')
                .replace(/\b(price|set|update|change|menu|dish|karo|rakh)\b/g, ' ')
                .replace(/\s+/g, ' ')
                .trim();
            if (dish.length >= 2) {
                return {
                    type: 'menu_price',
                    dishName: dish.replace(/\b\w/g, (c) => c.toUpperCase()),
                    price: round2(Number(numMatch[1]))
                };
            }
        }
    }

    // 6. Toggle Dish Availability: "Gulab Jamun band kro" / "off gulab jamun" / "butter naan on krdo"
    if (/\b(off|on)\b/.test(q) && !/(order|table|stock|shift|coupon|sound|battery|light|wifi|price|%|flat)/.test(q)) {
        const isOn = /\bon\b/.test(q);
        const dish = q
            .replace(/\b(off|on|menu|dish|mark|karo|kro|khatam)\b/g, ' ')
            .replace(/\s+/g, ' ')
            .trim();
        if (dish.length >= 2) {
            return {
                type: 'menu_toggle',
                dishName: dish.replace(/\b\w/g, (c) => c.toUpperCase()),
                isAvailable: isOn
            };
        }
    }

    // 7. Delete Inventory Item: "Bhilwara stock delete kro" / "delete bhilwara"
    if (/\bdelete\b/.test(q) && !/(order|table|coupon)/.test(q)) {
        const item = q
            .replace(/\b(delete|stock|inventory|item|se|from)\b/g, ' ')
            .replace(/\s+/g, ' ')
            .trim();
        if (item.length >= 2) {
            return {
                type: 'inventory_delete',
                ingredientName: item.replace(/\b\w/g, (c) => c.toUpperCase())
            };
        }
    }

    // 8. Order-independent Inventory Add/Deduct:
    // Works for: "paneer add kro 9kg", "9kg paneer add", "add 5 kg paneer", "sugar 2 kg waste ho gaya"
    if (/\b(add|minus)\b/.test(q) && !/(table|coupon|order|offer|promo|price|%)/.test(q)) {
        const qtyUnit = q.match(/(\d+(?:\.\d+)?)\s*(kgs?|kilos?|kilograms?|gms?|grams?|g|ltrs?|liters?|litres?|l|ml|pcs?|pieces?|nos?|pkts?|packs?|packets?|dozens?|doz)\b/i);
        if (qtyUnit) {
            const isMinus = /\bminus\b/.test(q);
            const qty = round2(Number(qtyUnit[1]));
            const cleanedName = q
                .replace(qtyUnit[0], ' ')
                .replace(/\b(add|minus|stock|inventory|item|ho|gaya|gayi|diya|dijiye|kardo|save|update|in|to)\b/g, ' ')
                .replace(/[^a-z0-9\s&'-]/g, ' ')
                .replace(/\s+/g, ' ')
                .trim();
            if (qty > 0 && cleanedName.length >= 2) {
                const isWaste = /(waste|wastage|kharab)/.test(rawLower);
                return {
                    type: 'inventory_adjust',
                    ingredientName: cleanedName.replace(/\b\w/g, (c) => c.toUpperCase()),
                    quantityDelta: isMinus ? -qty : qty,
                    unit: normalizeUnit(qtyUnit[2]),
                    movementType: isMinus ? (isWaste ? 'Wastage' : 'Usage') : 'Purchase'
                };
            }
        }
    }

    return null;
};

const escapeRegex = (s) => String(s || '').replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

const executeAiAction = async (action, { branchId, user, forecast }) => {
    const actorName = user.name || 'Owner';
    const actorRole = user.role?.name || '';

    if (action.type === 'inventory_adjust') {
        const existing = await Inventory.findOne({ branchId, ingredientName: new RegExp(`^${escapeRegex(action.ingredientName)}$`, 'i') });
        if (action.quantityDelta < 0 && (!existing || existing.quantity < Math.abs(action.quantityDelta))) {
            return {
                executed: false,
                answer: `Cannot deduct ${Math.abs(action.quantityDelta)} ${action.unit} of ${action.ingredientName} — current stock is ${existing ? `${existing.quantity} ${existing.unit}` : '0'}.`,
                highlights: []
            };
        }
        const inv = await Inventory.findOneAndUpdate(
            { branchId, ingredientName: existing ? existing.ingredientName : action.ingredientName },
            {
                $inc: { quantity: action.quantityDelta },
                $setOnInsert: { branchId, ingredientName: action.ingredientName, unit: action.unit, threshold: 5 }
            },
            { returnDocument: 'after', upsert: true, runValidators: true, setDefaultsOnInsert: true }
        );
        await InventoryMovement.create({
            branchId,
            inventoryId: inv._id,
            ingredientName: inv.ingredientName,
            type: action.movementType,
            quantityDelta: action.quantityDelta,
            balanceAfter: inv.quantity,
            unit: inv.unit,
            reason: `Mehmaan AI Copilot command`,
            createdBy: user._id
        });
        await AuditLog.create({
            branchId,
            actorId: user._id,
            actorName,
            actorRole,
            action: 'AI_INVENTORY_UPDATE',
            entityId: String(inv._id),
            amount: action.quantityDelta,
            reason: `${inv.ingredientName} ${action.quantityDelta > 0 ? '+' : ''}${action.quantityDelta} ${inv.unit}`
        }).catch(() => {});
        return {
            executed: true,
            actionType: 'inventory_adjust',
            answer: `✅ Stock Updated!\n• Item: ${inv.ingredientName}\n• Change: ${action.quantityDelta > 0 ? '+' : ''}${action.quantityDelta} ${action.unit}\n• New Balance: ${inv.quantity} ${inv.unit}`,
            highlights: [
                { label: inv.ingredientName, value: `${inv.quantity} ${inv.unit}` },
                { label: 'Change', value: `${action.quantityDelta > 0 ? '+' : ''}${action.quantityDelta} ${action.unit}` }
            ]
        };
    }

    if (action.type === 'inventory_delete') {
        const inv = await Inventory.findOneAndDelete({
            branchId,
            ingredientName: new RegExp(`^${escapeRegex(action.ingredientName)}$`, 'i')
        });
        if (!inv) {
            return {
                executed: false,
                answer: `"${action.ingredientName}" naam ka koi item stock me nahi mila.`,
                highlights: []
            };
        }
        return {
            executed: true,
            actionType: 'inventory_delete',
            answer: `🗑️ Stock item "${inv.ingredientName}" inventory se delete kar diya gaya hai.`,
            highlights: [{ label: 'Deleted', value: inv.ingredientName }]
        };
    }

    if (action.type === 'coupon_create') {
        const exists = await Coupon.findOne({ restaurantId: user.restaurantId, code: action.code });
        if (exists) {
            return {
                executed: false,
                answer: `Coupon "${action.code}" pehle se bana hua hai.`,
                highlights: [{ label: 'Existing Code', value: action.code }]
            };
        }
        const now = new Date();
        const expiresAt = new Date(now.getTime() + 30 * 24 * 60 * 60 * 1000);
        const desc = action.discountType === 'percentage'
            ? `${action.discountValue}% off via AI Copilot`
            : `Flat ₹${action.discountValue} off via AI Copilot`;
        await Coupon.create({
            restaurantId: user.restaurantId,
            branchId,
            code: action.code,
            description: desc,
            discountType: action.discountType,
            discountValue: action.discountValue,
            minOrder: action.minOrder || 0,
            startsAt: now,
            expiresAt,
            isActive: true,
            createdBy: user._id
        });
        return {
            executed: true,
            actionType: 'coupon_create',
            answer: `✅ Coupon Created & LIVE (30 Days)!\n• Code: ${action.code}\n• Offer: ${desc}\n• Min Order: ₹${action.minOrder || 0}\n\nCustomers QR Menu cart me direct apply kar sakte hain.`,
            highlights: [
                { label: 'Code', value: action.code },
                { label: 'Offer', value: action.discountType === 'percentage' ? `${action.discountValue}% OFF` : `₹${action.discountValue} OFF` }
            ]
        };
    }

    if (action.type === 'menu_price') {
        const dish = await MenuItem.findOne({ branchId, name: new RegExp(escapeRegex(action.dishName), 'i') });
        if (!dish) {
            return {
                executed: false,
                answer: `Menu me "${action.dishName}" naam ki dish nahi mili.`,
                highlights: []
            };
        }
        const oldPrice = dish.basePrice;
        dish.basePrice = action.price;
        await dish.save();
        return {
            executed: true,
            actionType: 'menu_price',
            answer: `✅ Price Updated!\n• Dish: ${dish.name}\n• Old Price: ₹${oldPrice}\n• New Price: ₹${dish.basePrice}\n\nPOS aur Customer QR Menu dono par update ho gaya hai.`,
            highlights: [
                { label: dish.name, value: `₹${dish.basePrice}` },
                { label: 'Old Price', value: `₹${oldPrice}` }
            ]
        };
    }

    if (action.type === 'menu_toggle') {
        const dish = await MenuItem.findOne({ branchId, name: new RegExp(escapeRegex(action.dishName), 'i') });
        if (!dish) {
            return {
                executed: false,
                answer: `Menu me "${action.dishName}" naam ki dish nahi mili.`,
                highlights: []
            };
        }
        dish.isAvailable = action.isAvailable;
        await dish.save();
        return {
            executed: true,
            actionType: 'menu_toggle',
            answer: `✅ ${dish.name} ab **${dish.isAvailable ? 'AVAILABLE (Live)' : 'OUT OF STOCK (Hidden)'}** kar diya gaya hai.`,
            highlights: [{ label: dish.name, value: dish.isAvailable ? 'Available' : 'Out of Stock' }]
        };
    }

    if (action.type === 'table_create') {
        const exists = await Table.findOne({ branchId, name: new RegExp(`^${escapeRegex(action.name)}$`, 'i') });
        if (exists) {
            return {
                executed: false,
                answer: `"${action.name}" pehle se maujood hai.`,
                highlights: [{ label: 'Table', value: action.name }]
            };
        }
        const qrToken = crypto.randomBytes(18).toString('base64url');
        const table = await Table.create({
            branchId,
            name: action.name,
            capacity: action.capacity,
            section: 'Main Hall',
            status: 'Available',
            qrToken,
            qrTokenHash: hashTableQrToken(qrToken),
            qrTokenCreatedAt: new Date(),
            qrTokenActive: true
        });
        return {
            executed: true,
            actionType: 'table_create',
            answer: `✅ New Table Created!\n• Name: ${table.name}\n• Capacity: ${table.capacity} seats\n• QR Code: Ready (Tables page se print/copy karein)`,
            highlights: [
                { label: 'Table', value: table.name },
                { label: 'Seats', value: `${table.capacity}` }
            ]
        };
    }

    if (action.type === 'clear_stale_orders') {
        const cutoff = new Date(Date.now() - 18 * 60 * 60 * 1000);
        const result = await Order.updateMany(
            {
                branchId,
                paymentStatus: { $ne: 'Paid' },
                status: { $nin: ['Cancelled', 'Paid'] },
                createdAt: { $lt: cutoff }
            },
            {
                $set: {
                    status: 'Cancelled',
                    cancelReason: 'Auto-cleared stale unpaid order (>18h) via Mehmaan AI'
                }
            }
        );
        const count = result.modifiedCount || 0;
        if (count > 0) {
            await AuditLog.create({
                branchId,
                actorId: user._id,
                actorName,
                actorRole,
                action: 'AI_CLEAR_STALE_ORDERS',
                entityId: String(branchId),
                amount: count,
                reason: `Cleared ${count} stale (>18h) unpaid orders`
            }).catch(() => {});
        }
        return {
            executed: true,
            actionType: 'clear_stale_orders',
            answer: count > 0
                ? `✅ Cleanup Complete! **${count}** purane (>18h) unpaid orders cancel karke KDS/Dashboard/Waiter clean kar diye gaye hain.`
                : 'Koi purana (>18h) unpaid order nahi mila — aapka restaurant pehle se clean hai! 🎉',
            highlights: [{ label: 'Cleared Orders', value: `${count}` }]
        };
    }

    if (action.type === 'create_low_stock_po') {
        const urgent = (forecast?.items || []).filter((i) => i.status !== 'Healthy' && i.suggestedOrderQty > 0);
        if (!urgent.length) {
            return {
                executed: false,
                answer: 'Abhi koi bhi item low stock nahi hai — naye PO ki zaroorat nahi hai! ✅',
                highlights: []
            };
        }
        const items = urgent.map((i) => ({
            inventoryId: i.inventoryId,
            ingredientName: i.ingredientName,
            quantity: i.suggestedOrderQty,
            unit: i.unit,
            unitPrice: 0,
            amount: 0
        }));
        const poNumber = `PO-AI-${Date.now().toString().slice(-5)}`;
        await PurchaseOrder.create({
            branchId,
            poNumber,
            vendorName: 'AI Suggested Reorder',
            items,
            subTotal: 0,
            deliveryCharges: 0,
            grandTotal: 0,
            status: 'Pending',
            notes: 'Auto-generated by Mehmaan AI Copilot from low stock forecast',
            createdBy: user._id,
            createdByName: actorName
        });
        return {
            executed: true,
            actionType: 'create_low_stock_po',
            answer: `✅ Suggested Purchase Order Created!\n• PO Number: ${poNumber}\n• Items: ${items.length} low-stock ingredient(s)\n` +
                items.slice(0, 6).map((e) => `  - ${e.ingredientName}: ${e.quantity} ${e.unit}`).join('\n') +
                '\n\nInventory → Purchase Orders me prices update karke 1-click Receive karein.',
            highlights: [
                { label: 'PO Number', value: poNumber },
                { label: 'Items', value: `${items.length}` }
            ]
        };
    }

    return null;
};

module.exports = { parseAiAction, executeAiAction };
