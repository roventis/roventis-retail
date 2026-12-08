# Testing — ROVENTIS RETAIL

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
| Unit — cart | `test/cart_test.dart` | Add/increment, totals + embedded GST, setQuantity(0) removal, clear |
| Database | `test/database_test.dart` | Seed (12 products / 4 categories / 4 tax profiles), idempotent seed, barcode lookup, search, duplicate-barcode rejection, ledger sums, settings round-trip, FK enforcement |
| Widget | `test/widget_test.dart` | Dashboard renders real inventory value + DEMO badge; POS lists demo products, adds to cart, checkout button explains Phase 3 |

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
  sync flows in Phase 10.

## Rules

- Never suppress errors to get a green build.
- A phase is never PASSED while required tests are missing or failing.
- Migration changes ship with a migration test first.
- Performance targets are measured, not claimed: 60 FPS, search without
  perceptible lag on ordinary local datasets, no blocking I/O on checkout.
