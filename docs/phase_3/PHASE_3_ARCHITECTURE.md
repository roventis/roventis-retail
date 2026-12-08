# Phase 3 Architecture — ROVENTIS RETAIL v0.3.0

Date: 2026-12-08 · Repo: `~/workspace/roventis-retail` · Branch: `main`
Companion docs: `PHASE_3_BASELINE.md`, `PHASE_3_DATABASE_MIGRATION.md`,
`PHASE_3_GST_CALCULATIONS.md`, `PHASE_3_CHECKOUT_TRANSACTION.md`,
`PHASE_3_PAYMENT_RECORDING.md`. Completion report:
`docs/releases/PHASE_3_COMPLETION_REPORT.md`.

Phase 3 adds the checkout engine to the Phase 1/2 foundation without
changing the architecture: Flutter + Dart + Riverpod 2 + GoRouter
(ShellRoute) + Drift/SQLite, offline-first, local-first. No new
project, no new state-management or navigation library, no new
database engine. The new code slots into the existing layering:

- **Domain (pure Dart, no Flutter, no database):**
  `lib/core/checkout/` — `gst_calculation.dart` (tax extraction/split),
  `discount_calculation.dart` (fixed/percent discounts, proportional
  allocation), `cart_calculation.dart` (`calculateBill`, line and bill
  results), `invoice_number.dart` (Indian financial year, invoice
  format, GSTIN state code). Every function is pure and unit-tested in
  isolation; none of them reads a setting, a database row, or a widget.
- **Service (database, no UI):** `lib/features/checkout/` —
  `checkout_service.dart` (`CheckoutService`, the single entry point
  for completing a sale) and `receipt.dart` (`ReceiptModel`).
  `CheckoutService` owns the transaction, the invoice allocation, the
  idempotency check, the live re-read of products/tax, stock validation,
  payment validation, and the audit record. Nothing else in the app
  writes to the `sales`, `sale_items`, `payments`, or
  `invoice_counters` tables.
- **State (Riverpod):** `lib/features/pos/cart.dart` — `PosCartLine`,
  `PosCart`, `PosCartNotifier` (`posCartProvider`), plus
  `taxSnapshotsProvider` (full tax snapshots per profile id). The bill
  is calculated in the notifier on every mutation, never in a widget
  build. `lib/app/providers.dart` — `dashboardMetricsProvider`
  (now fed by real sales aggregates), `salesHistoryProvider`,
  `saleReceiptProvider`, `saleStockMovementsProvider`,
  `localDayRangeUtc` (local-day boundaries as UTC instants).
- **UI (Flutter, no direct database writes):**
  `lib/features/pos/` — `pos_page.dart` (product grid, cart pane,
  supply selector), `payment_dialog.dart` (tender entry),
  `discount_dialog.dart`, `money_input.dart` (integer-only
  rupees↔paise / percent↔bps parsing), `sale_completion_page.dart`,
  `receipt_preview_page.dart`. `lib/features/sales/` —
  `sales_history_page.dart`, `sale_detail_page.dart`,
  `receipt_preview.dart`, `sale_format.dart` (date/method formatting).
  `lib/features/dashboard/dashboard_page.dart` — sales breakdown and
  recent-sales cards. Widgets never modify the database directly; they
  call the cart notifier or `CheckoutService` and render what those
  return.

## Data flow: add to cart → charge → persisted sale

1. The cashier adds a product (tap, search, or barcode via
   `db.findProductByBarcode`, which also resolves variant barcodes to
   the parent product). `PosCartNotifier.addProduct` validates live:
   product/variant active, tax profile present where required, and
   stock available in the parent product's pool (see "Variant stock"
   below). Duplicate adds merge into one line.
2. The cart line snapshots the price and tax that applied when the
   product was added, so the cashier sees a stable bill. The snapshot
   is a display convenience only: the checkout service re-reads live
   product/variant/tax rows inside its transaction and recalculates,
   so a price or profile edit between "add to cart" and "charge" is
   caught there, never silently honoured.
3. The notifier recomputes `calculateBill` on every mutation
   (quantity, discount, supply type). The cart pane renders the
   stored `BillCalculation`: subtotal, item/bill discounts, taxable
   value, CGST/SGST or IGST, total GST, grand total.
4. Charge opens `PaymentDialog` with the already-calculated bill.
   The dialog collects tenders and calls back into the POS page,
   which builds a `CheckoutRequest` from the cart (`PosCart.toRequest`)
   and calls `CheckoutService.completeCheckout`.
5. The service runs one Drift transaction (see
   `PHASE_3_CHECKOUT_TRANSACTION.md`): invoice allocation, sale +
   items + payments, stock movements, audit. It returns a
   `CompletedSale` built by re-reading the persisted rows — the
   completion screen and receipt preview render those persisted
   rows, never the (now cleared) cart.
6. The dashboard and sales history read the same persisted rows
   through `dailySalesSummary` / `recentSales` / `ReceiptModel.load`.
   There is exactly one source of truth for a sale: the `sales` row
   and its children.

## Where business rules live

Business rules live in the domain services and in `CheckoutService`,
never in widgets:

- Tax extraction, splitting, and rounding: `gst_calculation.dart`.
- Discount clamping and bill-discount allocation:
  `discount_calculation.dart`.
- Bill assembly and the no-rounding policy: `cart_calculation.dart`.
- Financial-year and invoice-format rules: `invoice_number.dart`.
- Stock sufficiency, payment sufficiency, archived-product and
  missing-tax-profile rejection, inter-state state-code requirement:
  `CheckoutService._validateRequestShape`, `_validatePayments`,
  `_buildLiveLines` (all throw `CheckoutException` with a
  machine-readable `code` and a cashier-safe `message`).
- The payment dialog mirrors the service's payment rules for
  immediate feedback, but the service re-validates against the
  recomputed total regardless. The dialog never talks to the database.

## Money: integer paise, everywhere

All money is integer paise (`int`). No `double` holds money anywhere
in the checkout path — not in calculation, not in storage, not in
parsing. `money_input.dart` parses rupees input (`"28.50"` → 2800)
with string/integer arithmetic and rejects more than two decimal
places, negative values, and non-numeric input. Percentages are
basis points (100 bps = 1%). GST rates are basis points from
`tax_profiles` (see `PHASE_3_GST_CALCULATIONS.md`). Quantities are
integer milli-units (1000 = 1 unit), matching `stock_movements`.

## Receipt model

`ReceiptModel` (`lib/features/checkout/receipt.dart`) is built ONLY
from persisted sale snapshots plus the store row — never from live
product data. A receipt therefore shows what was actually sold, even
after products or tax profiles change. `ReceiptModel.load(db, saleId)`
returns `null` when the sale does not exist. It carries the store,
sale, items, payments, tendered total, change due, and the supply
label (`Intra-state (CGST + SGST)` / `Inter-state (IGST)`). No
printing in Phase 3; the model feeds the on-screen receipt preview
(`features/pos/receipt_preview_page.dart`,
`features/sales/receipt_preview.dart`) and is the input for Phase 5
printing.

## Routing changes

`lib/app/router.dart` (GoRouter + ShellRoute, unchanged structure):

- `/sales` now serves `SalesHistoryPage` (Phase 3). The Phase 1/2
  coming-soon page is gone, along with its "Phase 6" copy.
- `/sales/:id` serves `SaleDetailPage` (sale lines, tax and payment
  breakdown, stock-ledger reference, receipt preview).
- The shell navigation item `Sales` is live; the stale "Phase 6"
  note was removed. Refunds and returns remain a later phase — no
  refund/cancel/delete UI exists anywhere in the sales flow.

No other routes changed. The completion screen is a pushed page, not
a route: it is only reachable after `completeCheckout` returns a
persisted sale.

## Store state and invoice series (settings)

- Store state code: `CheckoutService._resolveStoreStateCode` reads
  the `store_state_code` setting first (when it is a valid 2-digit
  code, 01–38); otherwise it derives the code from the first two
  digits of the store GSTIN (`stateCodeFromGstin`). Demo store GSTIN
  `29ABCDE1234F1Z5` → `29` (Karnataka). State is never inferred from
  a city or address. The resolved code is snapshotted on the sale
  (`storeStateCode`).
- Invoice series: the `invoice_prefix` setting, default `RVT`,
  upper-cased, rejected when it contains spaces or slashes.
  Financial year is derived from the sale date (Indian FY, April 1),
  never hardcoded. Format: `RVT/2026-27/000001` (see
  `PHASE_3_CHECKOUT_TRANSACTION.md`).

## Variant stock limitation (known, documented)

`stock_movements` has no variant column (Phase 2 deferred variant
stock balances to Phase 4). Phase 3 policy, enforced in both the cart
and the checkout service:

- All variants of a product draw from the **parent product's stock
  pool**. The sale item records the variant id and SKU snapshot; the
  stock movement records the parent product id.
- Variant quantities are validated against the parent pool, and the
  cart UI says so when a variant line is present.
- Variant stock is NOT independently tracked. This is a known
  limitation, documented in code (`cart.dart`, `checkout_service.dart`)
  and here — never claimed otherwise.

## What Phase 3 deliberately did not change

- No schema change to any Phase 1/2 table; no Phase 2 service was
  rewritten (`CatalogService`, `TaxonomyService`, `BarcodeService`,
  `BarcodeScannerService`, `CsvService`, `ProductImageService` are
  reused as-is). Barcode lookup, including variant-barcode
  resolution, is unchanged.
- No Phase 4 (inventory management), Phase 5 (printing), or Phase 6
  (refunds/returns) module was built. No placeholder modules for
  out-of-scope features.
- No auth/RBAC (Phase 8); no sync; no gateway. The `payments` table
  records tenders as manually confirmed (see
  `PHASE_3_PAYMENT_RECORDING.md`).
