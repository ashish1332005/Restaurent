const Order = require('../../models/Order.model');
const Invoice = require('../../models/Invoice.model');
const Inventory = require('../../models/Inventory.model');
const InventoryMovement = require('../../models/InventoryMovement.model');
const AuditLog = require('../../models/AuditLog.model');
const CashShift = require('../../models/CashShift.model');
const { assertBranchAccess } = require('../../utils/access-scope');
const { getBranchIntelligence } = require('../../services/intelligence.service');
const { parseAiAction, executeAiAction } = require('../../services/ai-copilot.service');

const round2 = (v) => Math.round(Number(v || 0) * 100) / 100;
const getBranchId = (req) => req.body?.branchId || req.query?.branchId || req.user.branchId;

const buildInventoryForecast = async (branchId) => {
    const lookbackDays = 14;
    const since = new Date(Date.now() - lookbackDays * 24 * 60 * 60 * 1000);

    const [inventory, movements] = await Promise.all([
        Inventory.find({ branchId }).sort({ ingredientName: 1 }).lean(),
        InventoryMovement.find({
            branchId,
            createdAt: { $gte: since },
            quantityDelta: { $lt: 0 }
        }).select('inventoryId ingredientName quantityDelta').lean()
    ]);

    const usageById = new Map();
    for (const m of movements) {
        const key = String(m.inventoryId || m.ingredientName);
        usageById.set(key, (usageById.get(key) || 0) + Math.abs(Number(m.quantityDelta || 0)));
    }

    const items = inventory.map((inv) => {
        const consumed14d = usageById.get(String(inv._id)) || usageById.get(inv.ingredientName) || 0;
        const avgDailyUsage = round2(consumed14d / lookbackDays);
        const currentQty = round2(inv.quantity || 0);
        const threshold = round2(inv.threshold || 0);
        const daysRemaining = avgDailyUsage > 0
            ? round2(currentQty / avgDailyUsage)
            : (currentQty <= threshold ? 0 : 99);

        let status = 'Healthy';
        if (currentQty <= 0 || daysRemaining < 2 || currentQty <= threshold * 0.5) {
            status = 'Critical';
        } else if (daysRemaining < 5 || currentQty <= threshold) {
            status = 'Low';
        }

        // Recommend 7-day buffer or 2x threshold if no usage history yet
        const targetStock = avgDailyUsage > 0 ? Math.ceil(avgDailyUsage * 7) : Math.max(threshold * 2, 10);
        const suggestedOrderQty = Math.max(0, round2(targetStock - currentQty));

        return {
            inventoryId: inv._id,
            ingredientName: inv.ingredientName,
            unit: inv.unit,
            currentQty,
            threshold,
            consumed14d: round2(consumed14d),
            avgDailyUsage,
            daysRemaining,
            status,
            suggestedOrderQty
        };
    });

    const rank = { Critical: 0, Low: 1, Healthy: 2 };
    items.sort((a, b) => (rank[a.status] - rank[b.status]) || (a.daysRemaining - b.daysRemaining));

    return {
        lookbackDays,
        criticalCount: items.filter((i) => i.status === 'Critical').length,
        lowCount: items.filter((i) => i.status === 'Low').length,
        items
    };
};

exports.getInventoryForecast = async (req, res, next) => {
    try {
        const branchId = getBranchId(req);
        if (!branchId) return res.status(400).json({ success: false, message: 'branchId is required' });
        await assertBranchAccess(req.user, branchId);
        const data = await buildInventoryForecast(branchId);
        res.status(200).json({ success: true, data });
    } catch (error) {
        next(error);
    }
};

exports.askAssistant = async (req, res, next) => {
    try {
        const branchId = getBranchId(req);
        if (!branchId) return res.status(400).json({ success: false, message: 'branchId is required' });
        await assertBranchAccess(req.user, branchId);

        const question = String(req.body.question || '').trim();
        const q = question.toLowerCase();
        const isToday = /\b(today|aaj|abhi|daily)\b/.test(q);
        const days = isToday ? 1 : Math.min(90, Math.max(1, Number(req.body.days || 30)));
        const now = new Date();
        const start = days === 1
            ? new Date(now.getFullYear(), now.getMonth(), now.getDate())
            : new Date(now.getTime() - days * 24 * 60 * 60 * 1000);
        const periodLabel = days === 1 ? 'aaj (Today)' : `pichle ${days} dino me`;

        const [orders, forecast, auditLogs, shifts, intel] = await Promise.all([
            Order.find({ branchId, createdAt: { $gte: start } })
                .populate('items.menuItem', 'name')
                .lean(),
            buildInventoryForecast(branchId),
            AuditLog.find({ branchId, createdAt: { $gte: start } }).sort({ createdAt: -1 }).limit(30).lean(),
            CashShift.find({ branchId, openedAt: { $gte: start } }).select('expenses').lean(),
            getBranchIntelligence(branchId, days)
        ]);

        const paidOrders = orders.filter((o) => o.paymentStatus === 'Paid');
        const cancelledOrders = orders.filter((o) => o.status === 'Cancelled');
        const totalSales = round2(paidOrders.reduce((s, o) => s + Number(o.total || 0), 0));
        const totalDiscounts = round2(paidOrders.reduce((s, o) => s + Number(o.discount || 0), 0));
        const totalTax = round2(paidOrders.reduce((s, o) => s + Number(o.tax || 0), 0));
        const avgBill = paidOrders.length ? round2(totalSales / paidOrders.length) : 0;

        // Dish aggregation
        const dishMap = new Map();
        const hourMap = new Map();
        const guestMap = new Map();

        for (const o of paidOrders) {
            const hr = new Date(o.createdAt).getHours();
            hourMap.set(hr, (hourMap.get(hr) || 0) + 1);
            if (o.customerPhone) {
                const g = guestMap.get(o.customerPhone) || { name: o.customerName || 'Guest', phone: o.customerPhone, visits: 0, spend: 0 };
                g.visits += 1;
                g.spend = round2(g.spend + Number(o.total || 0));
                guestMap.set(o.customerPhone, g);
            }
            for (const line of o.items || []) {
                const name = line.itemName || line.menuItem?.name || 'Dish';
                const qty = Number(line.quantity || 1);
                const rev = round2(Number(line.price || 0) * qty);
                const prev = dishMap.get(name) || { name, qty: 0, revenue: 0 };
                prev.qty += qty;
                prev.revenue = round2(prev.revenue + rev);
                dishMap.set(name, prev);
            }
        }

        const topDishes = [...dishMap.values()].sort((a, b) => b.revenue - a.revenue);
        const lowDishes = [...dishMap.values()].sort((a, b) => a.qty - b.qty);
        const topGuests = [...guestMap.values()].sort((a, b) => b.spend - a.spend);
        const peakHourEntry = [...hourMap.entries()].sort((a, b) => b[1] - a[1])[0];

        // Payment breakdown
        const paidIds = paidOrders.map((o) => o._id);
        const invoices = paidIds.length ? await Invoice.find({ orderId: { $in: paidIds }, status: 'Paid' }).lean() : [];
        const pay = { Cash: 0, UPI: 0, Card: 0 };
        const invoiced = new Set();
        for (const inv of invoices) {
            invoiced.add(String(inv.orderId));
            if (inv.paymentMethod === 'Split' && Array.isArray(inv.splitPayments)) {
                for (const p of inv.splitPayments) {
                    if (pay[p.paymentMethod] !== undefined) pay[p.paymentMethod] = round2(pay[p.paymentMethod] + Number(p.amount || 0));
                }
            } else if (pay[inv.paymentMethod] !== undefined) {
                pay[inv.paymentMethod] = round2(pay[inv.paymentMethod] + Number(inv.amount || 0));
            }
        }
        for (const o of paidOrders) {
            if (!invoiced.has(String(o._id))) pay.Cash = round2(pay.Cash + Number(o.total || 0));
        }

        const pettyExpenses = round2(shifts.reduce((s, sh) => s + (sh.expenses || []).reduce((eSum, e) => eSum + Number(e.amount || 0), 0), 0));

        let answer = '';
        let highlights = [];
        const suggestions = [
            'Paneer 5 kg add karo',
            'WELCOME20 coupon banao 20% off',
            'Low stock ka PO banao',
            'Purane orders clear karo',
            'Mera Restaurant Health Score kya hai?',
            'Kaunse dish ka food cost zyada / loss hai?'
        ];

        // 0. Check if user is asking Mehmaan AI Copilot to EXECUTE a real app action!
        const parsedAction = parseAiAction(question);
        if (parsedAction) {
            const actionResult = await executeAiAction(parsedAction, {
                branchId,
                user: req.user,
                forecast
            });
            if (actionResult) {
                return res.status(200).json({
                    success: true,
                    data: {
                        question,
                        answer: actionResult.answer,
                        highlights: actionResult.highlights || [],
                        executed: Boolean(actionResult.executed),
                        actionType: actionResult.actionType || parsedAction.type,
                        suggestions
                    }
                });
            }
        }

        if (/(health|score|rating|overall|kaisa chal)/.test(q)) {
            const hs = intel.healthScore;
            answer = `Restaurant Health Score: ${hs.total}/100 (${hs.grade})\n` +
                hs.pillars.map((p) => `• ${p.label}: ${p.score}/${p.max} (${p.metric})`).join('\n') +
                (intel.smartAlerts.length ? `\n\nActionable Next Step:\n• ${intel.smartAlerts[0].title} — ${intel.smartAlerts[0].action}` : '');
            highlights = hs.pillars.map((p) => ({ label: p.label, value: `${p.score}/${p.max}` }));
        } else if (/(cost|margin|loss|nuksan|expensive|recipe)/.test(q)) {
            const costed = intel.foodCosting.filter((d) => d.foodCostPct !== null && d.foodCost > 0);
            const risky = costed.filter((d) => d.status === 'High Cost' || d.status === 'Watch').slice(0, 5);
            answer = costed.length
                ? `Real-Time Food Cost Engine (Avg Food Cost: ${intel.avgFoodCostPct}%):\n` +
                  (risky.length
                      ? risky.map((d) => `• ${d.name}: Sell ₹${d.sellingPrice} | Cost ₹${d.foodCost} (${d.foodCostPct}%) | Profit ₹${d.grossMargin}`).join('\n') +
                        '\n\nAction: High-cost dishes ka selling price +₹20–₹30 badhayein ya portion standardize karein.'
                      : 'Badhai ho! Saari recipe-linked dishes healthy margin (≤35% food cost) me hain.')
                : 'Abhi recipes ke saath ingredient cost (`costPerUnit`) link nahi hai. Inventory → Recipe Management aur Smart Import se cost add karein.';
            highlights = [
                { label: 'Avg Food Cost', value: intel.avgFoodCostPct !== null ? `${intel.avgFoodCostPct}%` : 'N/A' },
                { label: 'High Cost Dishes', value: `${costed.filter((d) => d.status === 'High Cost').length}` },
                { label: 'Costed Dishes', value: `${costed.length}` }
            ];
        } else if (/(staff|waiter|cashier|team|employee)/.test(q)) {
            const list = intel.staffIntelligence.slice(0, 5);
            answer = list.length
                ? `${periodLabel} Staff Activity & Void Summary:\n` +
                  list.map((s, i) => `${i + 1}. ${s.name} — ${s.actions} actions | ${s.cancels} cancels (₹${s.cancelAmount}) | ${s.refunds} refunds`).join('\n')
                : `${periodLabel} staff audit log abhi empty hai.`;
            highlights = list.slice(0, 3).map((s) => ({ label: s.name, value: `${s.actions} acts · ${s.cancels} voids` }));
        } else if (/(low|slow|kam|worst).*(dish|item|sell|bik)/.test(q)) {
            const list = lowDishes.slice(0, 5);
            answer = list.length
                ? `${periodLabel} sabse kam bikne wali dishes:\n` + list.map((d, i) => `${i + 1}. ${d.name} — ${d.qty} qty (₹${d.revenue})`).join('\n') + '\n\nTip: In dishes par combo offer ya QR menu me featured badge lagayein.'
                : `${periodLabel} koi paid dish data nahi mila.`;
            highlights = list.slice(0, 3).map((d) => ({ label: d.name, value: `${d.qty} sold · ₹${d.revenue}` }));
        } else if (/(top|best|profit|zyada|hit|star|dish|item|bik)/.test(q)) {
            const list = topDishes.slice(0, 5);
            answer = list.length
                ? `${periodLabel} sabse zyada revenue/profit dene wali Top Dishes:\n` + list.map((d, i) => `${i + 1}. ${d.name} — ₹${d.revenue} (${d.qty} plates)`).join('\n')
                : `${periodLabel} abhi koi paid order record nahi hua hai.`;
            highlights = list.slice(0, 3).map((d) => ({ label: d.name, value: `₹${d.revenue} (${d.qty}x)` }));
        } else if (/(stock|inventory|khatam|purchase|forecast|raw|reorder|paneer)/.test(q)) {
            const urgent = forecast.items.filter((i) => i.status !== 'Healthy').slice(0, 6);
            answer = urgent.length
                ? `AI Inventory Forecast (${forecast.criticalCount} Critical, ${forecast.lowCount} Low):\n` +
                  urgent.map((i) => `• ${i.ingredientName}: ${i.currentQty} ${i.unit} bacha hai (${i.daysRemaining >= 99 ? 'Low threshold' : `${i.daysRemaining} din left`}) → Suggest Order: ${i.suggestedOrderQty} ${i.unit}`).join('\n') +
                  '\n\nInventory → AI Stock Forecast tab se 1 click me Suggested PO bana sakte hain.'
                : 'Badhai ho! Aapke saare raw materials healthy stock level par hain.';
            highlights = [
                { label: 'Critical Items', value: `${forecast.criticalCount}` },
                { label: 'Low Stock Items', value: `${forecast.lowCount}` },
                { label: 'Total Tracked', value: `${forecast.items.length}` }
            ];
        } else if (/(cancel|void|discount|chori|leakage|audit|expense|kharcha)/.test(q)) {
            const cancelAmt = round2(cancelledOrders.reduce((s, o) => s + Number(o.total || 0), 0));
            const recentCancels = auditLogs.filter((l) => l.action === 'ORDER_CANCELLED').slice(0, 3);
            answer = `${periodLabel} Revenue Leakage & Control Summary:\n• Cancelled Orders: ${cancelledOrders.length} (₹${cancelAmt})\n• Discounts Given: ₹${totalDiscounts}\n• Petty Cash Expenses: ₹${pettyExpenses}` +
                (recentCancels.length ? `\n\nRecent Cancellations:\n` + recentCancels.map((c) => `• ${c.actorName}: ₹${c.amount} (${c.reason})`).join('\n') : '');
            highlights = [
                { label: 'Cancelled', value: `${cancelledOrders.length} (₹${cancelAmt})` },
                { label: 'Discounts', value: `₹${totalDiscounts}` },
                { label: 'Petty Expenses', value: `₹${pettyExpenses}` }
            ];
        } else if (/(customer|guest|repeat|loyal|vip)/.test(q)) {
            const list = topGuests.slice(0, 5);
            answer = list.length
                ? `${periodLabel} aapke Top Loyal Customers:\n` + list.map((g, i) => `${i + 1}. ${g.name} (${g.phone}) — ${g.visits} visits, ₹${g.spend}`).join('\n')
                : `${periodLabel} abhi customer phone numbers ke sath orders record nahi hue hain.`;
            highlights = [
                { label: 'Unique Guests', value: `${guestMap.size}` },
                { label: 'Repeat Guests', value: `${[...guestMap.values()].filter((g) => g.visits > 1).length}` }
            ];
        } else if (/(peak|rush|hour|bheed|time)/.test(q)) {
            answer = peakHourEntry
                ? `${periodLabel} sabse zyada rush ${String(peakHourEntry[0]).padStart(2, '0')}:00–${String((peakHourEntry[0] + 1) % 24).padStart(2, '0')}:00 baje ke beech raha (${peakHourEntry[1]} orders).\n\nTip: Is slot me kitchen prep pehle se ready rakhein.`
                : `${periodLabel} peak hour calculate karne ke liye abhi data kam hai.`;
            highlights = peakHourEntry ? [{ label: 'Peak Hour', value: `${String(peakHourEntry[0]).padStart(2, '0')}:00 (${peakHourEntry[1]} orders)` }] : [];
        } else if (/(cash|upi|phonepe|card|sale|revenue|kamai|kitna|today|aaj)/.test(q)) {
            answer = `${periodLabel} Sales & Payment Summary:\n• Total Gross Sales: ₹${totalSales} (${paidOrders.length} paid orders, Avg Bill ₹${avgBill})\n• Cash: ₹${pay.Cash} | UPI/PhonePe: ₹${pay.UPI} | Card: ₹${pay.Card}\n• GST Collected: ₹${totalTax} | Discounts: ₹${totalDiscounts}`;
            highlights = [
                { label: 'Total Sales', value: `₹${totalSales}` },
                { label: 'Cash', value: `₹${pay.Cash}` },
                { label: 'UPI / PhonePe', value: `₹${pay.UPI}` },
                { label: 'Card', value: `₹${pay.Card}` }
            ];
        } else {
            const star = topDishes[0];
            answer = `Mehmaan AI Business Briefing (${periodLabel}):\n• Total Sales: ₹${totalSales} across ${paidOrders.length} paid orders (Avg ₹${avgBill})\n• Payment Split: Cash ₹${pay.Cash} | UPI ₹${pay.UPI} | Card ₹${pay.Card}\n• Top Dish: ${star ? `${star.name} (₹${star.revenue}, ${star.qty}x)` : 'N/A'}\n• Health Score: ${intel.healthScore.total}/100 (${intel.healthScore.grade})\n• Stock Alerts: ${forecast.criticalCount} Critical, ${forecast.lowCount} Low\n• Cancelled Orders: ${cancelledOrders.length} | Petty Expenses: ₹${pettyExpenses}\n\n💡 Tip: Aap mujhe direct kaam bhi bol sakte hain — jaise "Paneer 5 kg add karo", "WELCOME20 coupon banao 20% off", "Butter Naan price 50 karo", ya "Purane orders clear karo"!`;
            highlights = [
                { label: 'Total Sales', value: `₹${totalSales}` },
                { label: 'Health Score', value: `${intel.healthScore.total}/100` },
                { label: 'Critical Stock', value: `${forecast.criticalCount}` },
                { label: 'Cancelled', value: `${cancelledOrders.length}` }
            ];
            // Optional Gemini Flash conversational answer using real live KPIs
            if (process.env.GEMINI_API_KEY && question.length >= 6) {
                try {
                    const contextJson = JSON.stringify({
                        period: periodLabel,
                        totalSales,
                        paidOrders: paidOrders.length,
                        avgBill,
                        payments: pay,
                        pettyExpenses,
                        cancelledOrders: cancelledOrders.length,
                        healthScore: intel.healthScore,
                        topDishes: topDishes.slice(0, 5),
                        lowStockCount: forecast.criticalCount + forecast.lowCount
                    });
                    const gemResp = await fetch(
                        `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=${encodeURIComponent(process.env.GEMINI_API_KEY)}`,
                        {
                            method: 'POST',
                            headers: { 'Content-Type': 'application/json' },
                            body: JSON.stringify({
                                generationConfig: { temperature: 0.2 },
                                contents: [{
                                    parts: [{
                                        text: `You are Mehmaan AI, a crisp Hinglish restaurant copilot. Answer the owner's question ONLY using this live branch data: ${contextJson}. Give 1 short actionable recommendation.\nQuestion: ${question}`
                                    }]
                                }]
                            })
                        }
                    );
                    if (gemResp.ok) {
                        const gemJson = await gemResp.json();
                        const aiText = gemJson?.candidates?.[0]?.content?.parts?.[0]?.text?.trim();
                        if (aiText) answer = aiText;
                    }
                } catch (_) {}
            }
        }

        res.status(200).json({
            success: true,
            data: {
                question: question || 'Business Summary',
                answer,
                highlights,
                suggestions
            }
        });
    } catch (error) {
        next(error);
    }
};
