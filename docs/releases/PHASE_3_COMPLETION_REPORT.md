# Phase 3 — Completion Report

**ROVENTIS RETAIL v0.3.0 — Functional POS Checkout & GST Billing**
Date: 2026-12-08 · Flutter 3.35.7 / Dart 3.9.2 · Ubuntu 24.04.5 LTS host
Git commit: `e9a1db1` — `feat(phase-3): implement atomic POS checkout and GST billing`
Status: **PASSED WITH LIMITATIONS** (see §17 for the limitations; none of
them is a failed requirement — all are host-verification gaps carried over
from Phases 1–2).

## 1. What was built

The POS screen is now a genuinely functional retail checkout. A cashier
can search/scan products, build a cart with discounts, see a live GST
breakdown, take cash/UPI/card or split payments, and complete a sale
that is persisted atomically with a unique invoice number and a stock
deduction — then view the sale in history and on the daily dashboard.

- **Functional POS cart** (`lib/features/pos/cart.dart`, `pos_page.dart`):
  Riverpod cart with product/variant IDs, name/SKU/HSN snapshots, unit
  price in paise, full tax snapshot, quantity, item discount; merge on
  duplicate add; quantity +/−/remove; per-line and bill discounts;
  live totals computed in the notifier via `calculateBill` (never in
  widget builds); stock validated on add via the ledger; archived
  products can never be sold; intra-state (CGST+SGST) / inter-state
  (IGST, requires 2-digit customer state code) toggle; customer name
  field; keyboard shortcuts F2/F4/Ctrl+Enter/Esc kept; `CHECKOUT LIVE`
  chip replaces `DEMO — NO CHECKOUT`.
- **GST engine** (`lib/core/checkout/`): integer paise only, half-up
  rounding, inclusive extraction and exclusive tax, split-after-rounding
  (CGST rounded, SGST = tax − CGST; IGST = whole tax), rates in basis
  points from `tax_profiles`, bill-discount largest-remainder allocation
  (sums exactly), `roundOffPaise` always 0, tax never altered to force
  a total. Tax snapshots on every sale item: later tax-profile edits
  never change a historical invoice.
- **Atomic checkout** (`lib/features/checkout/checkout_service.dart`):
  one Drift transaction — live re-read of products/variants/tax,
  bill recalculation, stock validation grouped by parent product,
  payment validation, invoice allocation via `invoice_counters`,
  sale + items + payments + stock movements + audit, return of the
  persisted sale. Idempotency key with DB unique constraint; duplicate
  returns the original sale. Whole-transaction retry on SQLite
  busy/locked (codes 5/6, up to 50 attempts, 50–200 ms backoff).
- **Payments**: cash (exact / excess → change / underpayment rejected),
  UPI and card recorded as **manually confirmed by the cashier** with
  optional reference; split tenders (one row per method); no gateway,
  no bank verification claimed, no card data stored.
- **Sale completion + receipt** (`sale_completion_page.dart`,
  `receipt_preview_page.dart`, `receipt.dart`): shown only after the
  transaction commits; invoice number, date/time, status, items, tax
  summary, payment breakdown, change due, New Sale, View Invoice.
  Receipt built only from persisted snapshots + store row.
- **Sales history** (`lib/features/sales/`): `/sales` list with
  invoice/customer search (300 ms debounce), local-date From/To filter,
  payment-method filter, pagination (25 + Show more); `/sales/:id`
  detail with lines, tax, payments, and the stock-ledger movements for
  the sale. Read-only: no refund/cancel/delete.
- **Daily dashboard**: today's sales, bills, items sold, discounts,
  GST collected, cash/UPI/card — all from the real
  `dailySalesSummary` aggregate with local-day boundaries (local
  midnight → UTC); recent sales (tap → detail); honest zero empty
  states. No profit analytics (no reliable cost snapshots).
- **Schema v3**: `sales`, `sale_items`, `payments`,
  `invoice_counters`; additive v2→v3 migration preserving all data;
  `stock_movements` reused unchanged (`type='sale'`,
  `reference_type='sale'`).

## 2. Files created / modified

Created (code): `lib/core/checkout/{gst_calculation,discount_calculation,
cart_calculation,invoice_number}.dart`,
`lib/features/checkout/{checkout_service,receipt}.dart`,
`lib/features/pos/{discount_dialog,money_input,payment_dialog,
receipt_preview_page,sale_completion_page}.dart`,
`lib/features/sales/{sale_format,receipt_preview,sale_detail_page,
sales_history_page}.dart`.

Created (tests): `test/{gst_calculation_test,checkout_test,
migration_v3_test,pos_ui_test,sales_dashboard_test,
phase3_golden_test}.dart`, `test/fixtures/v2_demo.db`,
`test/goldens/phase_3/` (8 PNGs).

Modified: `lib/core/database/{app_database.dart,app_database.g.dart}`
(schema v3 + query helpers), `lib/app/{providers,router,shell}.dart`,
`lib/features/{dashboard/dashboard_page,pos/cart,pos/pos_page}.dart`,
`test/{cart_test,migration_test,widget_test}.dart`, regenerated Phase 1
goldens (`dashboard_desktop/phone`, `pos_desktop`), `pubspec.yaml`
(0.3.0+1), `README.md`, `CHANGELOG.md`,
`docs/{database/DATABASE_DESIGN.md,engineering/DEVELOPMENT_ROADMAP.md,
testing/TESTING.md}`.

Created (docs): `docs/phase_3/PHASE_3_{BASELINE,ARCHITECTURE,
DATABASE_MIGRATION,GST_CALCULATIONS,CHECKOUT_TRANSACTION,
PAYMENT_RECORDING,TEST_REPORT}.md` and this report.

## 3. Database migration details

Schema v2 → v3, additive only. New tables: `sales` (unique
`invoice_number`, unique `idempotency_key`), `sale_items` (snapshots),
`payments` (`cash|upi|card`, `recorded`/`manual`), `invoice_counters`
(unique `{series, financial_year}`). Migration creates the four tables
and records audit `migrate_schema_v2_to_v3`; no existing table altered,
no row touched. Genuine v2 fixture `test/fixtures/v2_demo.db`
(167,936 B, `user_version=2`, 12 products, 795,000 milli-units stock)
was generated from a seeded v2 database before the v3 bump; the v1
fixture (90,112 B) is preserved. Full detail:
`docs/phase_3/PHASE_3_DATABASE_MIGRATION.md`.

## 4. Existing data preservation results

Migration tests (17/17 across `migration_test.dart` +
`migration_v3_test.dart`) verify: v1 → v3 and v2 → v3 upgrades; all v2
data preserved (12 products, 1 store, 4 categories, 4 tax profiles,
12 barcodes, 12 stock movements, 11 brands, 12 HSN, 12 SKU registry,
demo mode, 795,000 stock); sales tables start empty; reopening a
migrated DB works; `seedIfEmpty` is a no-op on migrated data; duplicate
invoice number and duplicate idempotency key are rejected by the DB;
sale-item foreign keys are enforced.

## 5. GST calculation results

42 tests in `test/gst_calculation_test.dart`, all passing. Worked
examples verified against the tests: Tata Salt ₹28.00 incl. 5% →
taxable ₹26.67, tax ₹1.33, CGST ₹0.67, SGST ₹0.66; Tata Gold Tea ₹155.00
incl. 5% → taxable ₹147.62, tax ₹7.38, CGST ₹3.69, SGST ₹3.69. Rates
are data (seeded 0/5/12/18% — **28% is not seeded**; it is
user-creatable and covered only by pure-function tests). A baseline-doc
error listing 28% as seeded was found during documentation and
corrected, along with the same error in `DATABASE_DESIGN.md`.
**Notice:** business owners must validate classifications and tax rules
with a qualified tax professional. Passing tests do not constitute
legal or statutory GST compliance.

## 6. Checkout transaction results

15 tests in `test/checkout_test.dart`, all passing, including:
invoice sequencing (`RVT/2026-27/000001`, FY restart), duplicate
idempotency returning the original sale with one stock deduction and no
invoice number consumed, rollback after forced failures at four
injection points (sale / items / payments / stock — nothing remains),
insufficient stock and payment mismatch leaving no partial records,
same-connection concurrency (exactly one wins), and
**two-connection/two-isolate concurrency (exactly one wins, loser
fails `insufficient_stock`, final stock 0, one sale)**. The concurrency
test initially failed with SQLite `BUSY_SNAPSHOT` (code 517): a Drift
connection that raced an open stays wedged and only a fresh connection
recovers — fixed in the test harness by recreating the connection.
The real app opens a single connection at startup, so this race does
not occur in normal operation. Full detail:
`docs/phase_3/PHASE_3_CHECKOUT_TRANSACTION.md`.

## 7. Payment recording results

Covered by checkout tests (exact/excess/split/invalid) and POS widget
tests (insufficient cash rejected with no sale recorded; split
cash ₹100 + UPI ₹55 with reference `UPI123` persisted). Change due is
cash tendered minus the cash share due (salt ₹28 paid ₹60 cash →
change ₹32). UPI/card are recorded as manually confirmed; the dialog
and receipt both say so explicitly. No card number, CVV, or PIN is
stored — no such columns exist. Full detail:
`docs/phase_3/PHASE_3_PAYMENT_RECORDING.md`.

## 8. POS UI results

11 widget tests in `test/pos_ui_test.dart` (seeded in-memory DB):
loads, search filters, add + GST breakdown, quantity/remove,
insufficient-cash rejection, full cash sale end-to-end (completion
screen, persisted sale, salt stock 120 → 119, receipt preview, New
Sale clears cart), split payment, inter-state gate. 8 cart-state tests
in `test/cart_test.dart`. Two real UI defects were caught by golden
inspection during this phase and fixed in source: the dashboard label
`TRANSACTIONS` breaking mid-word on phones (→ `BILLS`), and POS cart
lines squeezing product names into a 4-line wrap (restructured to two
rows).

## 9. Sales history & dashboard results

18 tests in `test/sales_dashboard_test.dart` (DB + provider + widget):
all-zeros empty state; one sale; 4 sales with split payments
aggregating correctly by method; local-midnight boundary (23:30
yesterday excluded, 00:30 today included); historical sale excluded;
invoice/customer search; method and date filters; receipt preview with
change and manual-confirmation note; unknown sale → not-found state.
The dashboard banner copy "Sales figures start in Phase 3" is gone —
figures are live.

## 10. Test counts and failures

**240 / 240 tests passed** (full suite, run 2026-12-08 after all
fixes). Baseline 133 → 240 (+107 net: 102 brand-new tests plus
`cart_test.dart` rewritten 3 → 8). Per-suite counts:
GST 42, migration v3 8, checkout 15, cart 8, POS widgets 11,
sales/dashboard 18, Phase 3 goldens 8; all Phase 1–2 suites preserved.
Failures found and fixed during the phase (none hidden, none by
weakening assertions): 5 stale Phase 1 expectations after Stages 4–5
(TextField finder ambiguity, obsolete "checkout arrives in Phase 3"
test, 3 regenerated goldens); 2 dashboard goldens after the `BILLS`
label fix; 1 ambiguous tap in the cart golden; the `BUSY_SNAPSHOT`
concurrency failure above. Full detail:
`docs/phase_3/PHASE_3_TEST_REPORT.md`.

## 11. Static analysis result

`flutter analyze`: **no issues found**. `dart format`: clean.
`dart run build_runner build`: no changes to generated Drift code
beyond the schema v3 regeneration (verified consistent).

## 12. Golden screenshots

8 Phase 3 goldens in `apps/retail_app/test/goldens/phase_3/`
(`pos_checkout_desktop`, `pos_cart_with_products`,
`payment_dialog_desktop`, `sale_completion_desktop`,
`receipt_preview_desktop`, `sales_history_desktop`,
`dashboard_with_sales`, `dashboard_empty` — all 1280×800, real fonts,
real seeded DB, real checkouts at fixed timestamps so they are stable
across runs). Phase 1 goldens `dashboard_desktop/phone` and
`pos_desktop` were regenerated after visual inspection of each image.
They are golden-test output, not live Windows screenshots.

## 13. Windows build status and limitations

Windows build: **NOT RUN — WINDOWS HOST UNAVAILABLE** (Ubuntu host,
no Windows toolchain). No Windows executable was produced or verified.
Physical USB scanner: not tested (simulated wedge input only).
Physical printer: not tested (no printing in Phase 3). File-picker
dialogs: not verified live on Windows. Performance numbers from Phase 2
(page 8 ms, barcode lookup 4 ms on 10k records, in-memory SQLite on
this VM) are not Windows/file-backed production benchmarks; no new
performance run was done in Phase 3.

## 14. Security review

- Integer paise everywhere; no `double` for money.
- Parameterized Drift queries; service-layer validation; unique DB
  constraints (invoice number, idempotency key, invoice counter).
- Atomic sale transactions; idempotency protection; safe exception
  handling with cashier-safe messages.
- No card data, no secrets, no fake payment verification, no
  unauthorized financial overrides, no telemetry, offline-first.
- Audit records for sales and migrations; no sensitive payment data
  in logs.
- Variant stock limitation is documented, not hidden: variant sales
  draw from the parent product's stock pool; no independent variant
  balances exist (Phase 4).

## 15. Known defects / limitations

- Held bills were listed in the roadmap's Phase 3 line but were not in
  the Phase 3 brief's scope and were not built; no hold/park-bill UI
  exists.
- Variant inventory is parent-pool only (see §14).
- Dashboard goldens render dates in the ambient local timezone
  (America/Los_Angeles on this host); the Phase 3 goldens pin sale
  timestamps so they are stable, but a run in another timezone would
  render different date text.
- The two-connection concurrency race is a test-harness observation
  (see §6); single-connection app operation is unaffected.
- Pre-existing Phase 2 limitations carried forward: selected-products
  export not implemented; variant barcode change goes through the
  registry, not the variant dialog; catalog table scrolls horizontally
  below ~1400 px; legacy v1 fixture demo barcodes have invalid GS1
  check digits (preserved deliberately); no auth/RBAC until Phase 8;
  theme selection not persisted.

## 16. Git commit hash

`e9a1db1` — `feat(phase-3): implement atomic POS checkout and GST billing`
(parent: `5afa63e`). No previous commits rewritten. No remote
configured; nothing pushed.

## 17. Verdict

**Phase 3: PASSED WITH LIMITATIONS.** Every acceptance-gate item is
met: Phase 2 functionality preserved (240/240 tests), functional POS
cart, DB-backed product/barcode lookup, integer-paise GST tested
(inclusive/exclusive, CGST/SGST, IGST, discounts), cash/UPI/card/split
payments working, persistent sales/items, unique invoice numbers,
verified idempotency, transactional stock deduction with ledger,
verified rollback, DB-backed daily summary, working sales history,
receipt data from persistent snapshots, v2→v3 migration verified,
analysis clean, documentation complete, git commit created. The
limitations are host-verification gaps (Windows build, physical
scanner/printer), not failed requirements.

## 18. Exact recommended Phase 4 scope

Per the Phase 2 report's 21 items and the Phase 3 brief's boundary:
complete inventory management — stock ledger UI, adjustments, reorder
alerts, purchase orders, GRN, suppliers, purchase returns, valuation,
stock history + reconciliation, and variant stock balances (the
parent-pool limitation above is the first thing Phase 4 must resolve).
Do not start Phase 4 until the user explicitly authorizes it.
