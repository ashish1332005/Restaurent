const test = require('node:test');
const assert = require('node:assert/strict');
const { computeDishCosting, computeHealthScore } = require('../src/services/intelligence.service');

test('computeDishCosting calculates real food cost, gross margin, and High Cost alerts using unit conversion', () => {
    const invMap = new Map([
        ['inv-paneer', { _id: 'inv-paneer', ingredientName: 'Paneer', unit: 'kg', costPerUnit: 360 }],
        ['inv-butter', { _id: 'inv-butter', ingredientName: 'Butter', unit: 'kg', costPerUnit: 500 }],
        ['inv-oil', { _id: 'inv-oil', ingredientName: 'Oil', unit: 'L', costPerUnit: 160 }]
    ]);
    const menuItems = [
        {
            _id: 'dish-1',
            name: 'Paneer Butter Masala',
            basePrice: 280,
            recipe: [
                { inventoryId: 'inv-paneer', quantityPerServing: 200, unit: 'g' }, // ₹72
                { inventoryId: 'inv-butter', quantityPerServing: 20, unit: 'g' },  // ₹10
                { inventoryId: 'inv-oil', quantityPerServing: 30, unit: 'ml' }     // ₹4.8
            ]
        },
        {
            _id: 'dish-2',
            name: 'Overloaded Paneer Platter',
            basePrice: 200,
            recipe: [
                { inventoryId: 'inv-paneer', quantityPerServing: 300, unit: 'g' }  // ₹108 (54%!)
            ]
        }
    ];
    const soldMap = new Map([
        ['dish-1', { qty: 10, revenue: 2800 }],
        ['dish-2', { qty: 4, revenue: 800 }]
    ]);

    const rows = computeDishCosting(menuItems, invMap, soldMap);
    assert.equal(rows.length, 2);
    // High Cost dish sorted first
    assert.equal(rows[0].name, 'Overloaded Paneer Platter');
    assert.equal(rows[0].foodCost, 108);
    assert.equal(rows[0].foodCostPct, 54);
    assert.equal(rows[0].status, 'High Cost');
    assert.equal(rows[0].grossMargin, 92);

    assert.equal(rows[1].name, 'Paneer Butter Masala');
    assert.equal(rows[1].foodCost, 86.8);
    assert.equal(rows[1].grossMargin, 193.2);
    assert.equal(rows[1].status, 'Healthy');
    assert.equal(rows[1].profitContribution, 1932);
});

test('computeHealthScore produces bounded 0-100 score with 4 operational pillars', () => {
    const hs = computeHealthScore({
        avgFoodCostPct: 29,
        totalInventory: 20,
        healthyInventory: 19,
        totalOrders: 100,
        cancelledOrders: 1,
        uniqueCustomers: 40,
        repeatCustomers: 18
    });
    assert.equal(hs.pillars.length, 4);
    assert.ok(hs.total >= 90 && hs.total <= 100);
    assert.equal(hs.grade, 'Excellent');

    const weak = computeHealthScore({
        avgFoodCostPct: 58,
        totalInventory: 10,
        healthyInventory: 2,
        totalOrders: 20,
        cancelledOrders: 5,
        uniqueCustomers: 10,
        repeatCustomers: 0
    });
    assert.ok(weak.total < 50);
    assert.equal(weak.grade, 'Critical');
});
