# Testing — ROVENTIS RETAIL

## What exists in Phase 3 (240 tests, all passing)

Phase 1–2 suites still pass on the v3 schema. Phase 3 adds:
GST/discount/cart calculation (42), migration v3 (8), checkout service
(15), POS cart state (8, rewritten — the Phase 1 cart API was replaced
by design), POS widgets (11), sales history + dashboard (18), Phase 3
goldens (8). Full detail: `docs/testing/PHASE_3_TEST_REPORT.md`.
Golden screenshots: `test/goldens/phase_3/` (8 PNGs, 1280×800) plus
the regenerated Phase 1 dashboard/POS goldens (POS now shows the live
checkout UI; dashboard shows the sales breakdown and recent sales).

**Test-run note (this VM):** `/tmp` is a 512 MB tmpfs and fills
under concurrent test runs — run with `TMPDIR=$HOME/tmp-flutter`.
Run test files sequentially; do not run multiple `flutter test`
processes at once against the shared build cache.

## What exists in Phase 2 (133 tests, all passing)

Phase 1 suites still pass on the v2 schema. Phase 2 adds:
barcode (32), migration (9), CSV service (12), CSV widget (5),
CSV golden (2), products widget (7), products golden (4), scanner
service (13), scanner widget (8), scanner golden (2), taxonomy
widget (9), taxonomy golden (4), performance (2). Full detail:
`docs/testing/PHASE_2_TEST_REPORT.md`. Golden screenshots:
`test/goldens/phase_2/` (12 PNGs, 1280×800).

**Test-run note (this VM):** `/tmp` is a 512 MB tmpfs and fills
under concurrent test runs — run with `TMPDIR=$HOME/tmp-flutter`.

## What exists in Phase 1

| Suite | File | Coverage |
|---|---|---|
| Unit — money | `test/money_test.dart` | Exact paise arithmetic, half-up percent, inclusive-tax portion, `en_IN` formatting, negatives |
| Unit — cart | `test/cart_test.dart` | Merge on duplicate add, GST-inclusive totals, setQuantity(0) removal, clear, item + bill discounts, invalid-discount rejection, stock-limit rejection, inter-state IGST split, idempotency-key stability |
| Database | `test/database_test.dart` | Seed (12 products / 4 categories / 4 tax profiles), idempotent seed, barcode lookup, search, duplicate-barcode rejection, ledger sums, settings round-trip, FK enforcement |
| Widget | `test/widget_test.dart` | Dashboard renders real inventory value + DEMO badge; POS lists demo products, adds to cart, checkout button opens the live payment dialog (Phase 3) |

## Commands (run from `apps/retail_app/`)

```bash
dart format .
flutter analyze
flutter test
dart run build_runner build --delete-conflicting-outputs  # after schema changes
```

## Per-phase expectations

- **Unit:** financial maths, tax, discounts, stock maths, permissions,
  invoice numbering, validation.
- **Database:** transactions, rollbacks, FKs, migration upgrades, duplicate
  prevention, concurrent inventory changes.
- **Widget:** navigation, forms, validation, responsive layout, dialogs,
  keyboard shortcuts.
- **Integration (Phase 3+):** scan → checkout → stock update → receipt;
  sync flows in Phase 10. Phase 3 integration coverage lives in
  `test/pos_ui_test.dart` (full cash sale end-to-end: completion screen,
  persisted sale, stock 120 → 119) and `test/checkout_test.dart`
  (two-connection concurrency: exactly one checkout wins).

## Rules

- Never suppress errors to get a green build.
- A phase is never PASSED while required tests are missing or failing.
- Migration changes ship with a migration test first.
- Performance targets are measured, not claimed: 60 FPS, search without
  perceptible lag on ordinary local datasets, no blocking I/O on checkout.
