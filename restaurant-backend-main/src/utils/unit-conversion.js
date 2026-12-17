const normalizeUnit = (raw = '') => {
    const u = String(raw || '').trim().toLowerCase();
    if (['kg', 'kgs', 'kilo', 'kilogram', 'kilograms'].includes(u)) return 'kg';
    if (['g', 'gm', 'gms', 'gram', 'grams'].includes(u)) return 'g';
    if (['l', 'ltr', 'ltrs', 'liter', 'litre', 'liters', 'litres'].includes(u)) return 'L';
    if (['ml', 'milliliter', 'millilitre'].includes(u)) return 'ml';
    if (['pcs', 'pc', 'piece', 'pieces', 'nos', 'no', 'unit', 'units'].includes(u)) return 'pcs';
    if (['dozen', 'doz', 'dz'].includes(u)) return 'dozen';
    return String(raw || '').trim() || 'kg';
};

/**
 * Converts a quantity from `fromUnit` into `toUnit`.
 * Supports kg <-> g, L <-> ml, dozen <-> pcs.
 * Returns original quantity if units are identical or incompatible.
 */
const convertUnit = (quantity, fromUnit, toUnit) => {
    const qty = Number(quantity || 0);
    if (!Number.isFinite(qty) || qty === 0) return 0;
    const from = normalizeUnit(fromUnit);
    const to = normalizeUnit(toUnit);
    if (!from || !to || from === to) return qty;

    if (from === 'g' && to === 'kg') return Math.round((qty / 1000) * 100000) / 100000;
    if (from === 'kg' && to === 'g') return Math.round((qty * 1000) * 100000) / 100000;
    if (from === 'ml' && to === 'L') return Math.round((qty / 1000) * 100000) / 100000;
    if (from === 'L' && to === 'ml') return Math.round((qty * 1000) * 100000) / 100000;
    if (from === 'pcs' && to === 'dozen') return Math.round((qty / 12) * 100000) / 100000;
    if (from === 'dozen' && to === 'pcs') return Math.round((qty * 12) * 100000) / 100000;
    return qty;
};

module.exports = { normalizeUnit, convertUnit };
