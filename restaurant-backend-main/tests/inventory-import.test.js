const test = require('node:test');
const assert = require('node:assert/strict');
const { parseInventoryLines } = require('../src/modules/inventory/inventory.controller');
const { convertUnit } = require('../src/utils/unit-conversion');

test('convertUnit converts kg<->g, L<->ml, dozen<->pcs accurately for kitchen recipes', () => {
    assert.equal(convertUnit(150, 'g', 'kg'), 0.15);
    assert.equal(convertUnit(250, 'ml', 'L'), 0.25);
    assert.equal(convertUnit(2, 'kg', 'g'), 2000);
    assert.equal(convertUnit(1.5, 'L', 'ml'), 1500);
    assert.equal(convertUnit(2, 'dozen', 'pcs'), 24);
    assert.equal(convertUnit(6, 'pcs', 'dozen'), 0.5);
    assert.equal(convertUnit(5, 'kg', 'kg'), 5);
});

test('parseInventoryLines extracts Indian mandi/WhatsApp bill lines and ignores totals/GST headers', () => {
    const sampleBill = `
        Invoice #4421
        Date: 17-12-2026
        1. Paneer 5kg Rs 1800
        2. Tomato 10 kg 400
        Refined Oil 15 L 2100
        Butter 4 pkt
        Milk 20 ltr
        Total Rs 5400
        CGST 2.5%
    `;
    const items = parseInventoryLines(sampleBill);
    assert.equal(items.length, 5);
    assert.equal(items[0].ingredientName, 'Paneer');
    assert.equal(items[0].quantity, 5);
    assert.equal(items[0].unit, 'kg');
    assert.equal(items[0].unitPrice, 1800);

    assert.equal(items[2].ingredientName, 'Refined Oil');
    assert.equal(items[2].quantity, 15);
    assert.equal(items[2].unit, 'L');

    assert.equal(items[3].ingredientName, 'Butter');
    assert.equal(items[3].unit, 'pkt');

    assert.equal(items[4].ingredientName, 'Milk');
    assert.equal(items[4].unit, 'L');
});

test('parseInventoryLines handles comma-separated quick typing', () => {
    const items = parseInventoryLines('Onion 25kg, Potato 20 kg, Ginger 2kg, Garlic 1.5 kg');
    assert.equal(items.length, 4);
    assert.equal(items[3].ingredientName, 'Garlic');
    assert.equal(items[3].quantity, 1.5);
    assert.equal(items[3].unit, 'kg');
});

test('parseInventoryLines handles handwritten Hindi digits, fractions, rate x qty, and OCR tabs', () => {
    const messyBill = `
        Sr No  Item Name  Qty  Amount
        1. पनीर\t५ किलो\t१८००/-
        2) Tomato 2.5kg x 40 = 100
        Ginger 1/2 kg 80
        Milk ½ L 32
        Grand Total 2012
        Net Amount 2012
    `;
    const items = parseInventoryLines(messyBill);
    assert.equal(items.length, 4);
    assert.equal(items[0].quantity, 5);
    assert.equal(items[0].unit, 'kg');
    assert.equal(items[0].unitPrice, 1800);

    assert.equal(items[1].ingredientName, 'Tomato');
    assert.equal(items[1].quantity, 2.5);
    assert.equal(items[1].unit, 'kg');
    assert.equal(items[1].unitPrice, 100);

    assert.equal(items[2].ingredientName, 'Ginger');
    assert.equal(items[2].quantity, 0.5);
    assert.equal(items[2].unit, 'kg');
    assert.equal(items[2].unitPrice, 80);

    assert.equal(items[3].ingredientName, 'Milk');
    assert.equal(items[3].quantity, 0.5);
    assert.equal(items[3].unit, 'L');
});

test('parseInventoryLines strictBill skips Bhilwara/header/footer/tagline garbage and extracts exact table items with comma prices', () => {
    const ocrDump = `
        The Royal Kitchen
        Good Food • Great Mood
        Mehmaan OS
        Purchase Invoice
        Stock Purchase Bill
        Invoice No. : PUR-2026-001
        Supplier Name : Shree Balaji Food Suppliers
        Mobile : 9876543210
        Payment Status
        Paid
        Building a Smarter Restaurant Business
        # Item Name Quantity Unit Rate (₹) GST (%) Total (₹)
        1\tBasmati Rice\t25\tKg\t80.00\t5%\t2,100.00
        2\tCooking Oil\t15\tLitre\t140.00\t5%\t2,205.00
        3\tWheat Flour\t20\tKg\t40.00\t5%\t840.00
        4\tPaneer\t10\tKg\t320.00\t5%\t3,360.00
        5\tSugar\t10\tKg\t45.00\t5%\t472.50
        Subtotal 9,977.50
        GST (5%) 498.88
        Grand Total 10,476.38
        Authorized Signatory
        Thank you for your business!
        The Royal Kitchen, Bhilwara, Rajasthan
        +91 98765 43210
        www.theroyalkitchen.in
    `;
    const items = parseInventoryLines(ocrDump, { strictBill: true });
    assert.equal(items.length, 5);
    assert.equal(items[0].ingredientName, 'Basmati Rice');
    assert.equal(items[0].quantity, 25);
    assert.equal(items[0].unit, 'kg');
    assert.equal(items[0].unitPrice, 2100);

    assert.equal(items[1].ingredientName, 'Cooking Oil');
    assert.equal(items[1].quantity, 15);
    assert.equal(items[1].unit, 'L');
    assert.equal(items[1].unitPrice, 2205);

    assert.equal(items[4].ingredientName, 'Sugar');
    assert.equal(items[4].quantity, 10);
    assert.equal(items[4].unitPrice, 472.5);
});
