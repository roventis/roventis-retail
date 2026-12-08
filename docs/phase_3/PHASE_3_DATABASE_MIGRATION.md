# Phase 3 Database Migration — Schema v2 → v3

Date: 2026-12-08 · Repo: `~/workspace/roventis-retail` · Branch: `main`
Schema file: `apps/retail_app/lib/core/database/app_database.dart`
(generated code `app_database.g.dart` is committed and regenerated with
`dart run build_runner build`). Companion docs:
`PHASE_3_BASELINE.md`, `PHASE_3_ARCHITECTURE.md`,
`PHASE_3_CHECKOUT_TRANSACTION.md`. Completion report:
`docs/releases/PHASE_3_COMPLETION_REPORT.md`.

## Summary

Schema version is now **3**. The v2 → v3 migration is additive only:
it creates four new tables and touches no existing table and no
existing row. A database created at v1 upgrades through v1 → v2 and
then v2 → v3 in one `onUpgrade` chain; a database created at v2
upgrades directly. Fresh databases are created at v3 by `onCreate`.

## New tables

All money is integer paise. All ids are UUID strings (`text()`).
Timestamps are UTC (`dateTime()`).

### `sales` — one row per completed checkout

| Column | Type / constraint | Meaning |
| --- | --- | --- |
| `id` | text, PK | Sale id (UUID) |
| `storeId` | text, FK → `stores.id` | Store the sale belongs to |
| `invoiceNumber` | text, **unique** | e.g. `RVT/2026-27/000001` |
| `financialYear` | text | e.g. `2026-27` |
| `invoiceSeries` | text | Configurable prefix, e.g. `RVT` |
| `customerName` | text, nullable | Snapshot (trimmed; null when blank) |
| `subtotalPaise` | integer | Sum of line gross amounts |
| `itemDiscountPaise` | integer | Sum of item discounts |
| `billDiscountPaise` | integer | Bill-level discount |
| `taxablePaise` | integer | Sum of line taxable values |
| `cgstPaise` / `sgstPaise` / `igstPaise` | integer | Tax split totals |
| `totalTaxPaise` | integer | `cgst + sgst + igst` |
| `roundOffPaise` | integer | Always 0 in Phase 3 (see below) |
| `grandTotalPaise` | integer | Amount payable |
| `paidPaise` | integer | Stored as the grand total, not the tendered amount |
| `paymentStatus` | text, default `paid` | |
| `saleStatus` | text, default `completed` | |
| `idempotencyKey` | text, **unique** | Stable key per logical cart |
| `supplyType` | text, default `intra` | `intra` (CGST+SGST) or `inter` (IGST) |
| `storeStateCode` | text, nullable | Resolved store state code |
| `customerStateCode` | text, nullable | Required for inter-state sales |
| `createdAt` | datetime (UTC) | Sale timestamp |

`roundOffPaise` is stored explicitly so the rounding policy is
visible in the data: Phase 3 applies no bill-level rupee rounding —
the grand total is the exact sum of rounded line totals, so the value
is always 0. See `PHASE_3_GST_CALCULATIONS.md`.

A sale is immutable by convention: no update or delete path exists
in Phase 3 code. Refunds/credit notes are a later phase and must be
modelled as new records, never by editing a completed sale.

### `sale_items` — one row per sold line, fully snapshotted

| Column | Type / constraint | Meaning |
| --- | --- | --- |
| `id` | text, PK | |
| `saleId` | text, FK → `sales.id` | |
| `productId` | text, FK → `products.id` | Parent product |
| `variantId` | text, nullable, FK → `product_variants.id` | Null for non-variant lines |
| `productName` | text | Snapshot at sale time |
| `sku` | text | Snapshot (variant SKU when applicable) |
| `quantityMilli` | integer | Milli-units, 1000 = 1 unit |
| `unitPricePaise` | integer | Snapshot of the selling price |
| `discountPaise` | integer | Item discount + allocated bill discount |
| `taxablePaise` | integer | |
| `rateBps` | integer | Snapshot of the applied GST rate |
| `taxProfileId` | text, nullable | Snapshot id only — **no FK** |
| `hsn` | text, nullable | Snapshot |
| `cgstPaise` / `sgstPaise` / `igstPaise` | integer | Line tax split |
| `lineTotalPaise` | integer | `taxable + tax` |

`taxProfileId` deliberately has no foreign key: it is a historical
snapshot, and a later profile edit or deletion must never rewrite —
or be blocked by — a completed sale. The same reasoning applies to
the name/SKU/price/HSN snapshots. The `productId` and `variantId`
foreign keys are enforced (see "Migration tests").

### `payments` — one row per tender

| Column | Type / constraint | Meaning |
| --- | --- | --- |
| `id` | text, PK | |
| `saleId` | text, FK → `sales.id` | |
| `method` | text | `cash`, `upi`, or `card` |
| `amountPaise` | integer | Tendered amount for this method |
| `reference` | text, nullable | Optional UPI/card reference (trimmed; never a card number, CVV, or PIN — no such field exists) |
| `status` | text, default `recorded` | |
| `confirmationType` | text, default `manual` | Manually confirmed by the cashier; no gateway exists |
| `createdAt` | datetime (UTC) | Same instant as the sale |

Payment rows are written inside the same transaction as the sale
(see `PHASE_3_CHECKOUT_TRANSACTION.md`); a payment without its sale
cannot exist.

### `invoice_counters` — sequential invoice allocation

| Column | Type / constraint | Meaning |
| --- | --- | --- |
| `id` | text, PK | |
| `series` | text | e.g. `RVT` |
| `financialYear` | text | e.g. `2026-27` |
| `lastSequence` | integer, default 0 | Last allocated sequence |

Unique key on `{series, financialYear}`: one counter row per series
per financial year. The counter row is updated first inside the
checkout transaction (see `PHASE_3_CHECKOUT_TRANSACTION.md`).

## Migration implementation

`MigrationStrategy.onUpgrade` in `app_database.dart`:

```dart
if (from == 1 && to >= 2) {
  await _migrateV1ToV2(m);
}
if (from <= 2 && to >= 3) {
  await _migrateV2ToV3(m);
}
```

`_migrateV2ToV3` creates the four tables (`m.createTable`) and
records one audit row (`migrate_schema_v2_to_v3`, entity type
`database`, listing the four tables). It runs inside Drift's
migration transaction. No existing table is altered, no column is
added to a v2 table, no row is inserted, updated, or deleted outside
the audit record, and no table is dropped. `onCreate` (fresh
databases) creates all tables at v3 directly.

Per-connection pragmas are unchanged from Phase 2:
`PRAGMA foreign_keys = ON`, `PRAGMA journal_mode = WAL`,
`PRAGMA busy_timeout = 5000` (see the concurrency note in
`PHASE_3_CHECKOUT_TRANSACTION.md` — the C-level busy timeout is not
honoured by the `sqlite3` build in this environment, so the service
retries at the Dart level).

## `stock_movements` — reused, not changed

No schema change to `stock_movements` was needed: the reference
fields already existed. A sale writes one movement per parent
product (see `PHASE_3_CHECKOUT_TRANSACTION.md`):

- `movementType = 'sale'`
- `referenceType = 'sale'`, `referenceId = <sale id>`
- `quantityDeltaMilli = -(quantity × 1000)`
- `balanceAfterMilli` = running balance after the deduction
- `note = 'Sale <invoice number>'`

Stock remains derived from the append-only ledger: current balance
per product is `SUM(quantity_delta_milli)` grouped by product
(`stockByProduct()`), and `stockBalanceMilli(productId)` reads a
single product's balance. Variant stock is not tracked separately —
movements record the parent product id (see
`PHASE_3_ARCHITECTURE.md`).

## New query helpers (`AppDatabase`)

Sale lookups:

- `saleByIdempotencyKey(key)` → `Sale?` — the idempotency check and
  the duplicate-sale return path.
- `saleByInvoiceNumber(number)` → `Sale?` — invoice lookup (unique
  index makes this a single-row read).
- `saleItemsForSale(saleId)` → items ordered by product name.
- `paymentsForSale(saleId)` → payments ordered by creation time.
- `stockMovementsForSale(saleId)` → the sale's ledger movements
  (`referenceType='sale'`, `referenceId=saleId`), oldest first — the
  proof that the sale actually deducted stock.
- `paymentMethodsBySale(saleIds)` → `saleId → [methods]`, one query
  for a list of sales, duplicates removed, payment order preserved.

History and aggregates:

- `recentSales({limit, offset, query, from, to, method})` → `({items,
  total})`, newest first. `query` matches invoice number or customer
  name (`LIKE`); `from`/`to` are UTC instants (callers convert
  local-day boundaries); `method` filters to sales having at least
  one payment of that method, via a `payments` subquery. `total` is
  the filtered count, so the UI can page and report "N sales match
  these filters".
- `dailySalesSummary(start, end)` → `DailySalesSummary` for a UTC
  range: sale count, grand total, item discount, bill discount,
  total tax, cash/UPI/card totals (joined payments, grouped by
  method), and `itemsSoldMilli` (sum of `sale_items.quantity_milli`
  over sales in range). `DailySalesSummary.empty()` is the all-zero
  value used when there are no sales.

## Fixtures

`apps/retail_app/test/fixtures/` holds genuine database files
generated from seeded databases before the relevant schema bump
(same pattern as Phase 2):

- `v1_demo.db` (90,112 bytes, `user_version = 1`) — Phase 1 fixture,
  unchanged.
- `v2_demo.db` (167,936 bytes, `user_version = 2`) — generated from
  a seeded v2 in-memory database with `VACUUM INTO` before the
  schema v3 bump. Contents verified at generation: 12 products,
  1 store, 4 categories, 4 tax profiles, 12 barcodes, 12 stock
  movements, 11 brands, 12 HSN classifications, 12 SKU registry
  rows, demo mode on, 795,000 milli-units of opening stock.

The temporary generator test used to produce `v2_demo.db` was
deleted after the fixture was created; the fixture itself is
committed so the migration test is reproducible without a v2
codebase.

## Migration tests

`test/migration_test.dart` (v1 → v3 chain) and
`test/migration_v3_test.dart` (genuine v2 → v3) cover, qualitatively:

- v1 upgrades to v3 and v2 upgrades to v3; the four new tables exist
  and start empty.
- All v2 data is preserved: product, store, category, tax profile,
  barcode, stock movement, brand, HSN, and SKU registry counts, and
  the 795,000 milli-unit stock total — verified field by field
  against the fixture before migration.
- The `migrate_schema_v2_to_v3` audit row is recorded.
- Reopening a migrated database works, and `seedIfEmpty` is a no-op
  on it (no duplicate demo data).
- Duplicate invoice number is rejected by the unique constraint.
- Duplicate idempotency key is rejected by the unique constraint.
- Sale-item foreign keys are enforced (`productId`, `saleId`).
- A fresh v3 database has empty sales tables.

No test count is quoted here; totals live in
`docs/phase_3/PHASE_3_TEST_REPORT.md` and the completion report.

## Rollback / downgrade

There is no downgrade path: Drift migrations only run forward, and
no Phase 3 code can open a v3 database with a v2 schema. A v3
database file must be restored from a pre-migration backup to go
back — the migration itself never deletes data, so a file-level
backup taken before first launch at v3 is the recovery route.
