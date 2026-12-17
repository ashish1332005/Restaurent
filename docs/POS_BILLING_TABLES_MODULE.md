# POS, Billing & Tables Module — Technical Specification

## 1. Endpoints Implemented / Hardened

| Method & Route | Roles & Permissions | Description |
| :--- | :--- | :--- |
| `POST /api/v1/orders` | Admin, Manager, Cashier, Waiter (`canGiveDiscount` checked on discount/comp) | Creates Dine-In/Delivery/Takeaway order with immutable item snapshots (`itemName`, `taxRate`), `areaPrices` override, and `clientOrderId` idempotency. |
| `GET /api/v1/orders` | Staff | Bounded newest-first query (`limit` default 200, max 500) using compound indexes. |
| `POST /api/v1/orders/:id/bill` | Admin, Manager, Cashier | Atomic MongoDB transaction generating sequential GST `invoiceNumber` (`INV-YYYY-XXXX`), `Cash/UPI/Card/Wallet/Split` payment, and table closure. |
| `POST /api/v1/orders/:id/refund` | Super Admin, Restaurant Admin, Manager | Verified refund with mandatory reason; marks Order & Invoice `Refunded` (prevents double refund) and logs `ORDER_REFUNDED` in `AuditLog`. |
| `GET /api/v1/orders/:id/bill-receipt?width=80&reprint=true` | Staff | Returns 58mm/80mm GST thermal receipt with CGST/SGST bifurcation, sequential `invoiceNumber`, bottom UPI QR data, and `*** DUPLICATE / REPRINT ***` header when `reprint=true`. |
| `POST /api/v1/tables/:id/transfer` | Admin, Manager, Cashier, Waiter | Moves active unpaid orders & QR session to a target table. |
| `POST /api/v1/tables/:id/merge` | Admin, Manager, Cashier | Merges 1+ occupied source tables into target table `:id`, closes source QR sessions, frees source tables, and logs `TABLE_MERGED` in `AuditLog`. |
| `GET/POST /api/v1/reservations` | Admin, Manager, Cashier, Waiter | Lists & creates table reservations with slot-conflict detection (`409` on double-booking) and automatic `Reserved` table status. |
| `PATCH /api/v1/reservations/:id/status` | Admin, Manager, Cashier, Waiter | Transitions reservation to `Seated` (`Table → Occupied`), `Completed`, or `Cancelled` (`Reserved → Available`). |

## 2. Database Changes

- **`Order.model.js`:** Added `itemName`, `taxRate` snapshots; `clientOrderId` unique sparse index; compound indexes `{ branchId: 1, createdAt: -1 }`, `{ branchId: 1, status: 1, paymentStatus: 1 }`, `{ tableId: 1, paymentStatus: 1 }`, `{ branchId: 1, customerPhone: 1 }`.
- **`Invoice.model.js` & `InvoiceCounter.model.js`:** Added `branchId` + atomic sequential `invoiceNumber` (`INV-YYYY-XXXX`).
- **`Reservation.model.js`:** Added `customerName`, `customerPhone`, `Seated` status, and `{ branchId: 1, date: 1, status: 1 }` / `{ tableId: 1, date: 1, timeSlot: 1 }` indexes.
- **`AuditLog.model.js`:** Added `TABLE_MERGED` and `ORDER_REFUNDED` actions.

## 3. Automated Tests Verified

Run via `node --test tests/pos-billing.test.js`:
- 5/5 tests passing (CGST/SGST & Reprint thermal receipt, KOT receipt, RBAC `hasPermission` enforcement, Reservation double-booking conflict detection, and Multi-KOT Split Payment exact allocation).
