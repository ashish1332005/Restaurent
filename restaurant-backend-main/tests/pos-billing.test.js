const test = require('node:test');
const assert = require('node:assert/strict');

const { generateBillReceipt, generateKotReceipt } = require('../src/utils/thermal-printer');
const { hasPermission } = require('../src/middlewares/rbac.middleware');
const { hasSlotConflict } = require('../src/modules/reservations/reservations.controller');

test('GST Thermal Bill splits tax evenly into CGST/SGST, shows sequential invoiceNumber, UPI QR, and Reprint header', () => {
    const order = {
        _id: '65f123456789abcdef012345',
        orderType: 'Dine-In',
        tableId: { name: 'A15' },
        items: [
            { menuItem: { name: 'Paneer Butter Masala' }, quantity: 2, price: 280 },
            { menuItem: { name: 'Butter Naan' }, quantity: 4, price: 45 }
        ],
        subTotal: 740,
        discount: 40,
        tax: 35,
        total: 735,
        paymentStatus: 'Paid',
        createdAt: new Date('2026-12-17T10:00:00Z')
    };
    const invoice = { invoiceNumber: 'INV-2026-0042', paymentMethod: 'UPI' };
    const branch = { name: 'Main Branch', gstNumber: '08ABCDE1234F1Z5', upiId: 'mehmaan@ybl' };
    const restaurant = { name: 'Royal Bites' };

    const receipt = generateBillReceipt(order, invoice, branch, restaurant, { width: 80, reprint: true });
    assert.equal(receipt.cgst, 17.5);
    assert.equal(receipt.sgst, 17.5);
    assert.equal(receipt.grandTotal, 735);
    assert.match(receipt.rawText, /DUPLICATE \/ REPRINT/);
    assert.match(receipt.rawText, /INV-2026-0042/);
    assert.match(receipt.rawText, /CGST:/);
    assert.match(receipt.rawText, /SGST:/);
    assert.match(receipt.upiString, /upi:\/\/pay\?pa=mehmaan%40ybl/);
});

test('KOT Receipt counts total items and prints table name', () => {
    const order = {
        _id: '65f123456789abcdef012346',
        orderType: 'Dine-In',
        tableId: { name: 'T4' },
        items: [
            { menuItem: { name: 'Veg Biryani' }, quantity: 2, price: 240, notes: 'Less spicy' }
        ],
        createdAt: new Date('2026-12-17T10:05:00Z')
    };
    const kot = generateKotReceipt(order, {}, { width: 80 });
    assert.equal(kot.totalItems, 2);
    assert.match(kot.rawText, /Table: T4/);
    assert.match(kot.rawText, /Less spicy/);
});

test('RBAC hasPermission enforces staff toggles while always allowing Restaurant Admin & Super Admin', () => {
    const owner = { role: { name: 'Restaurant Admin' }, permissions: { canCancelOrder: false } };
    const restrictedCashier = { role: { name: 'Cashier' }, permissions: { canCancelOrder: false, canGiveDiscount: false, canManageCashRegister: true } };
    const allowedCashier = { role: { name: 'Cashier' }, permissions: { canCancelOrder: true, canGiveDiscount: true } };

    assert.equal(hasPermission(owner, 'canCancelOrder', true), true);
    assert.equal(hasPermission(restrictedCashier, 'canCancelOrder', true), false);
    assert.equal(hasPermission(restrictedCashier, 'canGiveDiscount', true), false);
    assert.equal(hasPermission(restrictedCashier, 'canManageCashRegister', false), true);
    assert.equal(hasPermission(allowedCashier, 'canCancelOrder', true), true);
});

test('Reservation slot conflict detection blocks double-booking same table/slot but allows cancelled or other slots', () => {
    const existing = [
        { tableId: 'tbl1', timeSlot: '20:00 - 21:30', status: 'Confirmed' },
        { tableId: 'tbl2', timeSlot: '20:00 - 21:30', status: 'Cancelled' }
    ];
    assert.equal(hasSlotConflict(existing, 'tbl1', '20:00 - 21:30'), true);
    assert.equal(hasSlotConflict(existing, 'tbl1', '18:00 - 19:30'), false);
    assert.equal(hasSlotConflict(existing, 'tbl2', '20:00 - 21:30'), false);
    assert.equal(hasSlotConflict(existing, null, '20:00 - 21:30'), false);
});

test('Multi-KOT Split Payment allocation preserves exact Cash + UPI totals across multiple orders', () => {
    const allocateSplit = (orderTotals, totalCash) => {
        let remainingCash = totalCash;
        let allocatedCash = 0;
        let allocatedUpi = 0;
        for (const oTotal of orderTotals) {
            if (remainingCash >= oTotal - 0.005) {
                allocatedCash += oTotal;
                remainingCash -= oTotal;
            } else if (remainingCash <= 0.005) {
                allocatedUpi += oTotal;
            } else {
                const cashPart = Number(remainingCash.toFixed(2));
                const upiPart = Number((oTotal - cashPart).toFixed(2));
                allocatedCash += cashPart;
                allocatedUpi += upiPart;
                remainingCash = 0;
            }
        }
        return { cash: Number(allocatedCash.toFixed(2)), upi: Number(allocatedUpi.toFixed(2)) };
    };

    // 2 KOTs: 300 + 300 = 600, customer pays 400 Cash + 200 UPI
    const res1 = allocateSplit([300, 300], 400);
    assert.deepEqual(res1, { cash: 400, upi: 200 });

    // 3 KOTs: 150 + 250 + 100 = 500, customer pays 175.50 Cash + 324.50 UPI
    const res2 = allocateSplit([150, 250, 100], 175.5);
    assert.deepEqual(res2, { cash: 175.5, upi: 324.5 });
});
