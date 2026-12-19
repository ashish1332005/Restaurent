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

const parseAiAction = (rawQuestion = '') => {
    const text = String(rawQuestion || '').trim();
    const q = text.toLowerCase();
    if (text.length < 4) return null;

    // 1. Clear stale unpaid orders (>18h old)
    if (/(puran|old|stale|atke|abandoned).*(order|kot).*(clear|clean|hata|cancel|delete|band)|((clear|clean|cancel)\s+(puran|old|stale)\s+order)/.test(q)) {
        return { type: 'clear_stale_orders' };
    }

    // 2. Auto-create Purchase Order for low stock items
    if (/(low\s*stock|khatam|critical|reorder).*(po|purchase\s*order|order\s*banao|list\s*banao)|((po|purchase\s*order)\s*(banao|create|generate))/.test(q)) {
        return { type: 'create_low_stock_po' };
    }

    // 3. Create Coupon: "WELCOME20 coupon banao 20% off" or "create coupon SAVE50 flat 50"
    if (/coupon|offer|promo/.test(q) && /(banao|create|add|new|start|launch)/.test(q)) {
        const codeMatch = text.match(/\b([A-Z0-9_-]{3,20})\b/g)?.find((w) => !/^(CREATE|COUPON|OFFER|PROMO|FLAT|OFF|ADD|NEW|BANAO|START|LAUNCH|MIN|ORDER|FOR|RS|INR)$/i.test(w));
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

    // 4. Add Table: "Table 15 add karo 6 seat"
    const tableMatch = text.match(/table\s+([a-z0-9-]+)\s+(?:add|banao|create|jodo)(?:\s+karo)?(?:.*?(\d{1,2})\s*(?:seat|seater|chair|person))?/i)
        || text.match(/(?:add|create|banao)\s+table\s+([a-z0-9-]+)(?:.*?(\d{1,2})\s*(?:seat|seater|chair|person))?/i);
    if (tableMatch) {
        return {
            type: 'table_create',
            name: `Table ${tableMatch[1].replace(/^table\s*/i, '')}`.trim(),
            capacity: Math.max(1, Math.min(20, Number(tableMatch[2] || 4)))
        };
    }

    // 5. Update Menu Item Price: "Butter Naan price 50 karo" or "Paneer Tikka rate 280 set karo"
    const priceMatch = text.match(/^(.+?)\s+(?:ka\s+)?(?:price|rate|cost|daam)\s*(?:rs\.?|₹)?\s*(\d+(?:\.\d+)?)\s*(?:karo|set|update|kar\s*do|rakh\s*do)?$/i);
    if (priceMatch && priceMatch[1].trim().length >= 2) {
        return {
            type: 'menu_price',
            dishName: priceMatch[1].replace(/^(?:menu\s+me\s+|change\s+|set\s+|update\s+)/i, '').trim(),
            price: round2(Number(priceMatch[2]))
        };
    }

    // 6. Toggle Dish Availability: "Gulab Jamun band karo" / "Butter Naan available karo" / "Paneer Tikka out of stock karo"
    const offMatch = text.match(/^(.+?)\s+(?:ko\s+)?(?:band|hide|off|unavailable|out\s*of\s*stock|khatam)\s*(?:karo|kar\s*do|mark\s*karo)?$/i);
    if (offMatch && !/(order|table|stock|shift|coupon)/i.test(offMatch[1]) && offMatch[1].trim().length >= 2) {
        return {
            type: 'menu_toggle',
            dishName: offMatch[1].replace(/^(?:menu\s+me\s+|dish\s+)/i, '').trim(),
            isAvailable: false
        };
    }
    const onMatch = text.match(/^(.+?)\s+(?:ko\s+)?(?:chalu|on|available|show|enable|active)\s*(?:karo|kar\s*do|mark\s*karo)?$/i);
    if (onMatch && !/(order|table|stock|shift|coupon|sound)/i.test(onMatch[1]) && onMatch[1].trim().length >= 2) {
        return {
            type: 'menu_toggle',
            dishName: onMatch[1].replace(/^(?:menu\s+me\s+|dish\s+)/i, '').trim(),
            isAvailable: true
        };
    }

    // 7. Delete Inventory Item: "Bhilwara stock delete karo"
    const delInvMatch = text.match(/^(?:delete|remove|hatao)\s+(?:stock\s+|inventory\s+)?([a-zA-Z0-9\s&'-]{2,40})$/i)
        || text.match(/^([a-zA-Z0-9\s&'-]{2,40}?)\s+(?:stock|inventory|item)\s+(?:delete|remove|hatao)(?:\s+karo|\s+kar\s*do)?$/i);
    if (delInvMatch && delInvMatch[1].trim().length >= 2 && !/(order|table|coupon)/i.test(delInvMatch[1])) {
        return {
            type: 'inventory_delete',
            ingredientName: delInvMatch[1].trim()
        };
    }

    // 8. Add / Deduct Inventory Stock: "Paneer 10 kg add karo" or "Sugar 2 kg wastage/kam karo"
    const invMatch = text.match(/^(?:add\s+|stock\s+)?([a-zA-Z][a-zA-Z\s&'-]{1,35}?)\s+(\d+(?:\.\d+)?)\s*(kgs?|gms?|g|ltrs?|l|ml|pcs?|pkts?|dozen)\b(?:\s+(?:stock\s+me\s+|inventory\s+me\s+)?(add|daal|dalo|jodo|plus|restock|buy|purchase|kam|minus|use|used|wastage|waste|ghatao)(?:\s+karo|\s+kar\s*do)?)?/i);
    if (invMatch && (invMatch[4] || /^(?:add|stock)\s+/i.test(text))) {
        const isMinus = /^(kam|minus|use|used|wastage|waste|ghatao)$/i.test(invMatch[4] || '');
        const qty = round2(Number(invMatch[2]));
        if (qty > 0) {
            return {
                type: 'inventory_adjust',
                ingredientName: invMatch[1].trim().replace(/\b\w/g, (c) => c.toUpperCase()),
                quantityDelta: isMinus ? -qty : qty,
                unit: normalizeUnit(invMatch[3]),
                movementType: isMinus ? (/(wast)/i.test(invMatch[4] || '') ? 'Wastage' : 'Usage') : 'Purchase'
            };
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
