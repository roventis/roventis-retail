# Phase 3 Test Report — ROVENTIS RETAIL

Date: 2026-12-08 · App version: 0.3.0 · Flutter 3.35.7 / Dart 3.9.2
Environment: Ubuntu 24.04.5 LTS x86_64 (Muse workspace), `TMPDIR=$HOME/tmp-flutter`
(`/tmp` is a 512 MB tmpfs — concurrent test runs exhaust it; run tests
sequentially, one `flutter test` process at a time).

**240 / 240 tests passed. `flutter analyze`: no issues found.
`dart format`: clean.**

## Totals

| | Count |
|---|---:|
| Phase 2 baseline (2026-12-08) | 133 |
| Phase 3 net new | +107 |
| **Phase 3 total** | **240** |

Phase 3 added 102 brand-new tests and rewrote `cart_test.dart`
(3 Phase 1 tests → 8 new tests, +5 net) for the replaced cart API.

## New / changed suites

| Suite | File | Tests | Coverage |
|---|---|---|---|
| GST/discount/cart calc | `test/gst_calculation_test.dart` | 42 | Inclusive extraction and exclusive tax at 0/5/12/18/28%; half-up rounding boundaries; CGST/SGST split exactness; IGST; fixed + percent discounts; discount clamping; bill-discount largest-remainder allocation (exact sum); multi-rate inclusive/exclusive/inter-state carts; mixed discounts; zero-value edges; invalid inputs; FY boundaries; invoice format; GSTIN state code |
| Migration v3 | `test/migration_v3_test.dart` | 8 | Genuine v2 fixture → v3; all v2 data preserved (12 products, 1 store, 4 categories, 4 tax profiles, 12 barcodes, 12 stock movements, 11 brands, 12 HSN, 12 SKU registry, 795,000 milli-units stock); sales tables start empty; audit `migrate_schema_v2_to_v3`; reopen migrated DB; `seedIfEmpty` no-op; duplicate invoice rejection; duplicate idempotency-key rejection; sale-item FK enforcement; fresh v3 DB |
| Checkout service | `test/checkout_test.dart` | 15 | Cash sale persists sale/items/payments/stock/audit; invoice sequencing + FY restart; duplicate idempotency returns original (one deduction, no number consumed); excess-cash change + split payment; IGST + missing-state rejection; insufficient stock (no partial records); payment mismatch (no partial records); archived-product rejection; rollback after sale / after items / after payments / after stock (forced failures leave nothing); item + bill discounts persist; same-connection concurrency (exactly one wins); **two-connection/two-isolate concurrency (exactly one wins)**; variant sale uses variant price, deducts parent stock; receipt model loads from persisted sale |
| POS cart state | `test/cart_test.dart` | 8 | Merge on duplicate add; GST-inclusive totals; setQuantity(0)/clear; item + bill discounts; invalid-discount rejection; stock-limit rejection; inter-state IGST split; idempotency-key stability across edits (rewritten — Phase 1 cart API was replaced by design; same behaviors plus new coverage) |
| POS widgets | `test/pos_ui_test.dart` | 11 | POS loads; search filters grid; add + GST breakdown; quantity/remove; payment dialog rejects insufficient cash (no sale recorded); full cash sale end-to-end (completion screen, invoice `RVT/…`, sale persisted, salt stock 120 → 119, receipt preview, New Sale clears cart); split cash+UPI with reference persisted; inter-state state-code gate; money-parser unit tests |
| Sales + dashboard | `test/sales_dashboard_test.dart` | 18 | Summary all-zeros with no sales; one cash sale; 4 sales with split payments aggregating by method (cash ₹173.90, UPI ₹195.00, card ₹15.00, discounts ₹10.10, GST ₹18.28); local-midnight boundary (23:30 yesterday excluded, 00:30 today included); historical sale excluded; invoice/customer search; method filter; provider date filter; split-sale methods + one stock movement; dashboard empty state; dashboard with sale + tap-through to detail; history list/search/filter/empty state/tap-through; receipt preview (change ₹32.00, CGST/SGST, manual-confirmation note); unknown sale → not-found |
| Phase 3 goldens | `test/phase3_golden_test.dart` | 8 | POS checkout screen; POS cart with products; payment dialog; sale completion screen; receipt preview; sales history; dashboard with sales; dashboard empty state — all 1280×800, real Inter + MaterialIcons, real seeded DB, real checkouts at a fixed timestamp (2026-12-08 10:30 UTC) so invoice numbers and dates never change between runs |

## Preserved suites (all still passing)

`barcode_test` (32), `csv_test` (12), `csv_widget_test` (5),
`database_test` (8), `golden_test` (3), `migration_test` (9),
`money_test` (7), `performance_test` (2), `phase2_csv_golden_test` (2),
`phase2_products_golden_test` (4), `phase2_scanner_golden_test` (2),
`phase2_taxonomy_golden_test` (4), `products_widget_test` (7),
`scanner_test` (13), `scanner_widget_test` (8),
`taxonomy_widget_test` (9), `widget_test` (3).

Two Phase 1 tests were updated, not weakened, for intentional Phase 3
behavior changes (see below); no test was deleted to hide a failure.

## Failures found and fixed during Phase 3

1. **Full suite, 5 failures after Stages 4–5.** Root causes, all in
   stale Phase 1 expectations, not in new code:
   - `widget_test.dart` (2): `find.byType(TextField)` matched multiple
     fields after the POS page gained a barcode field → scoped to
     `.first`. The "checkout button explains Phase 3" test expected the
     old placeholder dialog; checkout is live in Phase 3, so the test
     now asserts the payment dialog opens (`Payment` / `Amount due`).
     The old behavior is superseded, and the full flow is covered by
     `pos_ui_test.dart`.
   - `golden_test.dart` (3): Phase 1 dashboard/POS goldens differed
     because the UI legitimately changed (live checkout, sales
     breakdown, recent sales). Regenerated with `--update-goldens`
     after visual inspection of each image.
2. **Full suite, 2 failures after the `BILLS` label fix.** The two
   dashboard goldens changed by exactly that label (`TRANSACTIONS` →
   `BILLS`); regenerated after inspection.
3. **`phase3_golden_test.dart`, cart golden.** Tapping `Tata Salt 1 kg`
   a second time was ambiguous (name appears in grid and cart) → tap
   `.first` (the grid tile).
4. **Checkout concurrency test.** Two-connection race initially failed
   with SQLite `BUSY_SNAPSHOT` (code 517) at invoice-counter insert.
   Root cause: Drift caches a failed open/migration on a connection
   object, and a connection that raced an open stays wedged — retrying
   on it never recovers. Fix (test harness only, not the service):
   recreate the connection on busy errors and retry the checkout on a
   fresh connection; the loser then correctly fails
   `insufficient_stock`. The service itself retries whole transactions
   on busy/locked (codes 5/6). See
   `docs/phase_3/PHASE_3_CHECKOUT_TRANSACTION.md`.
5. **Two real UI defects caught by goldens and fixed in source:**
   - Dashboard metric label `TRANSACTIONS` broke mid-word on
     phone-width cards → renamed `BILLS`.
   - POS cart lines used a `ListTile` whose ~280 px trailing control
     row squeezed product names into a 4-line wrap → restructured to
     two rows (name + total, then price × qty + controls).

## Golden policy

Goldens are test-rendered screenshots (1280×800, real fonts), not live
Windows captures. A golden is regenerated only after the visual
difference is inspected and judged to be the intended UI change —
never to conceal a broken render. The Phase 3 goldens use fixed sale
timestamps so they are stable across runs; rendered dates use the
ambient local timezone (America/Los_Angeles on this host).

## Not run / not claimed

- Windows build: **NOT RUN — WINDOWS HOST UNAVAILABLE**. No Windows
  executable was produced or verified.
- Physical USB barcode scanner: not tested (simulated wedge input only).
- Physical printer: not tested (no printing in Phase 3).
- Performance numbers from Phase 2 (page 8 ms, barcode lookup 4 ms)
  were measured on this Ubuntu VM with in-memory SQLite and are not
  Windows/file-backed production benchmarks; no new performance run
  was done in Phase 3.
