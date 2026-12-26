# Inventory & Warehouse (`inventory`)

Lightweight enterprise WMS/ERP inventory management plugin for DooTask v2 — built with a 100% MoonBit 1.0 Native single binary + SQLite WAL backend and a React 19 + Tailwind v4 + Radix UI SPA frontend.

## Key Capabilities

- **SKU Catalog, Multi-Warehouse & Barcode/QR**: Global SKU uniqueness lock (`HTTP 409 SKU_DUPLICATE`), per-warehouse real-time stock breakdown & total valuation, moving weighted average costing, scannable QR code + Code 128 linear barcode generation, A4 batch shelf/product sticker printing, and `.xlsx` template download & batch SKU import (with formula-injection and XSS protection).
- **4 Standard Stock Order Types with Anti-Oversell Locks (`SQLite BEGIN IMMEDIATE`)**:
  1. **Purchase Inbound**: Links to suppliers and automatically recalculates moving weighted average cost (`(beforeQty * avgCost + inQty * unitPrice) / (beforeQty + inQty)`).
  2. **Sales / Issue Outbound**: Links to customers or internal recipients, records sale price and calculates gross profit & margin; strictly blocks negative stock with `HTTP 409 INSUFFICIENT_STOCK`.
  3. **Cross-Warehouse Transfer**: Atomic source-deduction and target-addition transaction writing paired `transfer_out` / `transfer_in` ledger records.
  4. **Inventory Stocktake**: Records actual counted quantities, computes surplus/deficit quantities and values, and automatically posts `stocktake_gain` / `stocktake_loss` adjustments.
- **Immutable Stock Movement Ledger**: Full audit trail (before qty, delta, after qty, order no, operator, timestamp) filterable by SKU, warehouse, and movement type.
- **Suppliers, Customers & Low-Stock Alerts**: Counterparty management with trade totals, real-time shortage detection with live DooTask menu badge (`badge_clear_on_open: false`), one-click low-stock alert cards to DooTask procurement groups, and one-click `addTask` replenishment task creation.
- **Gross Profit & Turnover Dashboard + 3-Sheet Excel Export**: Total stock value, 7/30-day inbound/outbound trend, gross profit summary, shortage & slow-moving rankings, and lazy-loaded 3-sheet `.xlsx` export (Real-Time Multi-Warehouse Ledger + Stock Movement Ledger + Gross Profit Summary) via 60s one-time short links.
