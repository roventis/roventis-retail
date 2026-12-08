# Phase 3 Baseline — ROVENTIS RETAIL v0.2.0

Date: 2026-12-08 · Repo: `~/workspace/roventis-retail` · Branch: `main`
Head commit: `5afa63e` (docs(phase-2): record commit hash 9d6103c)
Phase 2 commits: `3f44cb6`, `787e1b6`, `9d6103c` · Phase 1: `64ccdff`
Toolchain: Flutter 3.35.7 stable, Dart 3.9.2, Ubuntu 24.04.5 LTS.
Baseline verification (2026-12-08): `flutter test` **133/133 passed**,
`flutter analyze` clean (re-verified in Phase 2; re-run before commit).

## Architecture (unchanged)

Flutter + Dart + Riverpod 2 + GoRouter (ShellRoute) + Drift/SQLite.
Offline-first, local-first. Money is integer paise (`core/money/money.dart`:
`Money.percent(rateBps)` half-up, `Money.inclusiveTaxPortion(rateBps)`).
No `double` holds money anywhere. Design tokens in `app/theme/tokens.dart`;
Inter bundled; light + dark themes. No remote configured; nothing pushed.

## Schema version: 2

`lib/core/database/app_database.dart`, `schemaVersion => 2`.
Tables: stores, users, categories, brands, products, sku_registry,
product_variants, product_barcodes, tax_profiles, hsn_classifications,
product_images, scan_events, stock_movements, settings, audit_log.
Migration v1→v2 additive, in `_migrateV1ToV2`. Generated code
`app_database.g.dart` is committed. Per-connection pragmas:
`foreign_keys = ON`, `journal_mode = WAL`, `busy_timeout = 5000`.

## Existing stock model (the key Phase 3 input)

There is **no `stock_balances` table**. Stock is derived from the
append-only `stock_movements` ledger:

- `stock_movements`: id, storeId, productId (FK, **no variant column**),
  movementType (`opening|in|out|adjustment|damage|expired|transfer|sale|
  purchase|return`), `quantityDeltaMilli` (integer milli-units,
  1000 = 1 unit), `balanceAfterMilli`, `referenceType` (nullable),
  `referenceId` (nullable), `note`, `createdBy`, `createdAt`.
- Current balance per product = `SUM(quantity_delta_milli)` grouped by
  product (`AppDatabase.stockByProduct()`). Seed opening stock:
  movementType `opening`, balanceAfter = opening qty × 1000.
- Demo opening stock: 795 units total (795,000 milli-units),
  inventory value ₹85,642.00 (purchase cost × units).

Consequences for Phase 3:
- A sale movement is `movementType = 'sale'`, `referenceType = 'sale'`,
  `referenceId = <sale id>`, `quantityDeltaMilli = -qty × 1000`,
  `balanceAfterMilli` = running balance after deduction. **No schema
  change to `stock_movements` is needed** — the reference fields already
  exist.
- Concurrency: checkout reads the balance, validates, and writes the
  movement inside one Drift transaction. The invoice-counter row is
  updated FIRST inside the transaction so the write lock is acquired
  before any stock read is trusted (see PHASE_3_CHECKOUT_TRANSACTION.md).
- **Variant stock:** `stock_movements` has no variant column and Phase 2
  deferred variant stock balances to Phase 4. Phase 3 policy: all
  variants of a product draw from the **parent product's stock pool**;
  the sale item records the variant id + SKU snapshot, the movement
  records the parent product id. Variant stock is NOT independently
  tracked — documented as a known limitation, never claimed otherwise.

## Existing tax profile model

`tax_profiles`: id, name, rateBps (e.g. 1800 = 18%), cgstBps, sgstBps,
igstBps, isInclusive (default **true**), effectiveFrom (UTC date-only),
effectiveTo (nullable), isActive, updatedAt.
Seed: GST 0/5/12/18% (profiles named `GST Exempt (0%)`, `GST 5%`,
`GST 12%`, `GST 18%`), effective 2026-04-01, CGST = SGST = rate/2,
IGST = rate, `isInclusive` **not set in seed → default true**. (The
28% rate is NOT seeded — it is user-creatable and covered only by the
pure-function GST tests. An earlier draft of this doc wrongly listed
28% as seeded; corrected 2026-12-08.) All demo products are therefore
tax-INCLUSIVE priced. `products.taxProfileId` is nullable;
products without a profile are treated as 0% GST (no tax).
`products.hsn` text cache + `hsnClassificationId` FK (Phase 2).

## Store / place of supply

`stores`: id, name, address, phone, email, gstin (nullable),
currency `INR`, createdAt. Demo store: "Roventis Demo Store",
MG Road, Bengaluru, GSTIN `29ABCDE1234F1Z5` → state code **29**
(Karnataka, from the first two GSTIN digits — a defined GSTIN
structure, not inferred from a city name). No state column exists.
Phase 3: store state code is derived from the GSTIN when present,
overridable via settings key `store_state_code`; the checkout screen
offers an intra-state (CGST+SGST) / inter-state (IGST) selector, and
an inter-state sale requires a 2-digit customer state code.
Walk-in sales default to intra-state at the store's state.

## Existing POS implementation

`lib/features/pos/pos_page.dart` + `cart.dart` (Phase 1, in-memory only):
- Cart is a `NotifierProvider<List<CartLine>>`; `CartLine` holds
  productId, name, sku, `Money unitPrice` (selling price, assumed
  tax-inclusive), taxRateBps, quantity. No variant, no discount, no
  stock validation on add, no persistence.
- Search by name/SKU (`db.searchProducts`), barcode lookup via
  `db.findProductByBarcode` (resolves variant barcodes to the parent
  product), category filter chips, product grid with live stock qty
  (`stockByProduct() ~/ 1000`) and LOW chip at/below reorder level.
- Cart pane shows subtotal + "GST included" (inclusive extraction only),
  TOTAL, and a Charge button that opens an explanatory "Checkout
  arrives in Phase 3" dialog. Shortcuts: F2 search, F4/ Ctrl+Enter
  charge (dialog), Esc clear search. `DEMO — NO CHECKOUT` chip.
- `taxRatesProvider` (app/providers.dart): profile id → rateBps map.

## Dashboard (Phase 1/2)

`lib/app/providers.dart` `dashboardMetricsProvider`: inventory value,
product count, low stock, value by category — all from real DB queries.
`todaySales`, `transactionsToday`, `itemsSoldToday` are **real zeros**
(no sales tables exist yet); the UI says "Sales figures start in
Phase 3". Phase 3 wires these to `sales` aggregates with local-day
boundaries.

## Navigation

`lib/app/router.dart` (GoRouter + ShellRoute) + `lib/app/shell.dart`:
Dashboard, POS, Products, Categories, Brands, Barcodes, HSN & Tax,
Import/Export, Inventory (Phase 4), **Sales (Phase 6 coming-soon)**,
Reports (Phase 7), Settings. `/sales` currently shows the Phase 6
coming-soon page ("Sales history, refunds, returns and cash register…
Phase 3 checkout engine records real sales"). Phase 3 replaces it
with the sales-history page; refunds/returns stay out of scope.

## Services reused as-is

- `CatalogService` (create/update/archive product & variants),
  `TaxonomyService`, `BarcodeService` (lookup/add/primary/deactivate/
  reassign), `BarcodeScannerService` (wedge capture, terminators,
  duplicate window, `scan_events`), `CsvService`, `ProductImageService`.
- `AppDatabase.recordAudit` / `auditForEntity`, `getSetting`/`setSetting`.
- `core/barcode/barcode.dart` (format detection, GS1 check digits),
  `core/catalog/sku.dart`, `core/catalog/validation.dart`
  (`parseMoneyToPaise`).

## Baseline test results

133/133 passed (Phase 1: 24; Phase 2: 109 — barcode 32, migration 9,
CSV 12+5+2, products widget 7 + golden 4, scanner 13+8+2, taxonomy
9+4, performance 2). 12 Phase 2 goldens in `test/goldens/phase_2/`.
Fixture: `test/fixtures/v1_demo.db` (genuine v1, 49 rows).

## Known limitations carried in

- Windows build NOT RUN (Linux host); no physical scanner/printer.
- `/tmp` is a 512 MB tmpfs — run tests with `TMPDIR=$HOME/tmp-flutter`.
- Checkout non-functional by design (this phase fixes it).
- No auth/RBAC (Phase 8); theme selection not persisted.
- Selected-products export not implemented (Phase 2 defect).
- Variant barcode change goes through the barcode registry, not the
  variant dialog (Phase 2 defect).

## Proposed schema changes (v2 → v3, additive only)

New tables (see PHASE_3_DATABASE_MIGRATION.md):
- `sales`: id, storeId, invoiceNumber (unique), financialYear,
  invoiceSeries, customerName (nullable snapshot), subtotalPaise,
  itemDiscountPaise, billDiscountPaise, taxablePaise, cgstPaise,
  sgstPaise, igstPaise, totalTaxPaise, roundOffPaise, grandTotalPaise,
  paidPaise, paymentStatus (`paid`), saleStatus (`completed`),
  idempotencyKey (unique), supplyType (`intra|inter`),
  storeStateCode, customerStateCode (nullable), createdAt.
- `sale_items`: id, saleId FK, productId FK, variantId nullable FK,
  productName, sku, quantityMilli (int, 1000 = 1 unit), unitPricePaise,
  discountPaise, taxablePaise, rateBps, taxProfileId (nullable snapshot
  id), hsn, cgstPaise, sgstPaise, igstPaise, lineTotalPaise.
- `payments`: id, saleId FK, method (`cash|upi|card`), amountPaise,
  reference (nullable), status (`recorded`), confirmationType
  (`manual`), createdAt.
- `invoice_counters`: id, series, financialYear, lastSequence,
  unique(series, financialYear).
- No changes to `stock_movements` (reference fields exist) or any v2
  table. Migration: `onUpgrade` from 2 → 3 creates the four tables +
  unique indexes; v1 → v3 chains through the existing v1 → v2 step.
  A genuine v2 fixture DB is built for the migration test (same pattern
  as the v1 fixture: generate a seeded v2 DB, copy it to a file, set
  `user_version = 2`).

## Rounding policy (decided now, implemented in Stage 2)

- All money integer paise; half-up rounding (`Money.percent` semantics).
- Exclusive: tax = round_half_up(taxable × rate / 10000); CGST =
  round_half_up(tax / 2), SGST = tax − CGST (sum exact); IGST = tax.
- Inclusive: taxable = round_half_up(price × 10000 / (10000 + rate));
  tax = price − taxable; split as above.
- Bill-level discount: proportional allocation across lines, integer
  paise, largest-remainder distribution (ties by line order); the sum
  of allocations equals the bill discount exactly.
- **No bill-level rupee rounding in Phase 3**: the grand total is the
  exact sum of rounded line totals; `roundOffPaise` is always 0 and is
  stored explicitly so the policy is visible in the data. Line-level
  half-up rounding only; tax values are never altered to force a total.
