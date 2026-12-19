const test = require('node:test');
const assert = require('node:assert/strict');
const { parseAiAction } = require('../src/services/ai-copilot.service');

test('parseAiAction detects real Hinglish/English app automation commands accurately', () => {
    const addInv = parseAiAction('Paneer 5 kg add karo');
    assert.deepEqual(addInv, {
        type: 'inventory_adjust',
        ingredientName: 'Paneer',
        quantityDelta: 5,
        unit: 'kg',
        movementType: 'Purchase'
    });

    const waste = parseAiAction('Sugar 2 kg wastage karo');
    assert.equal(waste.type, 'inventory_adjust');
    assert.equal(waste.quantityDelta, -2);
    assert.equal(waste.movementType, 'Wastage');

    const coupon = parseAiAction('WELCOME20 coupon banao 20% off min order 300');
    assert.deepEqual(coupon, {
        type: 'coupon_create',
        code: 'WELCOME20',
        discountType: 'percentage',
        discountValue: 20,
        minOrder: 300
    });

    const price = parseAiAction('Butter Naan price 55 karo');
    assert.deepEqual(price, {
        type: 'menu_price',
        dishName: 'Butter Naan',
        price: 55
    });

    const off = parseAiAction('Gulab Jamun band karo');
    assert.deepEqual(off, {
        type: 'menu_toggle',
        dishName: 'Gulab Jamun',
        isAvailable: false
    });

    const table = parseAiAction('Table 15 add karo 6 seat');
    assert.deepEqual(table, {
        type: 'table_create',
        name: 'Table 15',
        capacity: 6
    });

    const clean = parseAiAction('Purane orders clear karo');
    assert.deepEqual(clean, { type: 'clear_stale_orders' });

    const po = parseAiAction('Low stock ka PO banao');
    assert.deepEqual(po, { type: 'create_low_stock_po' });

    const del = parseAiAction('Bhilwara stock delete karo');
    assert.deepEqual(del, { type: 'inventory_delete', ingredientName: 'Bhilwara' });

    // Pure questions should NOT trigger mutating actions
    assert.equal(parseAiAction('Aaj kitna cash vs UPI aaya?'), null);
    assert.equal(parseAiAction('Mera Restaurant Health Score kya hai?'), null);
});

test('parseAiAction handles casual Hinglish spellings and ANY word order', () => {
    assert.deepEqual(parseAiAction('paneer add kro 9kg'), {
        type: 'inventory_adjust',
        ingredientName: 'Paneer',
        quantityDelta: 9,
        unit: 'kg',
        movementType: 'Purchase'
    });

    assert.deepEqual(parseAiAction('add 5.5 ltr milk plz'), {
        type: 'inventory_adjust',
        ingredientName: 'Milk',
        quantityDelta: 5.5,
        unit: 'L',
        movementType: 'Purchase'
    });

    assert.deepEqual(parseAiAction('bhai 2 kg sugar waste ho gaya'), {
        type: 'inventory_adjust',
        ingredientName: 'Sugar',
        quantityDelta: -2,
        unit: 'kg',
        movementType: 'Wastage'
    });

    assert.deepEqual(parseAiAction('butter naan ka rate 50 krdo'), {
        type: 'menu_price',
        dishName: 'Butter Naan',
        price: 50
    });

    assert.deepEqual(parseAiAction('20% off coupon DIWALI20 bna do'), {
        type: 'coupon_create',
        code: 'DIWALI20',
        discountType: 'percentage',
        discountValue: 20,
        minOrder: 0
    });
});
