# Phase 2 — Test Report

Date: 2026-12-08 · App version: 0.2.0 · Flutter 3.35.7 / Dart 3.9.2

## Result

**133 / 133 tests passed. `flutter analyze`: no issues found.
`dart format lib test`: clean.**

Phase 1 suite (24 tests) still passes unchanged on the v2 schema:
money 7, cart 3, database 8, widget 3, golden 3.

## Phase 2 tests (109)

| File | Tests | Covers |
|---|---|---|
| `test/barcode_test.dart` | 32 | GS1 check digits, UPC-E expansion, Code 39 / Code 128 detection, normalization, validation |
| `test/migration_test.dart` | 9 | v1 fixture → v2 migration, data preservation, backfills, audit, duplicate rejection |
| `test/csv_test.dart` | 12 | Valid/invalid import, BOM, quoted/multiline fields, duplicates, dry-run, rollback, export escaping, template |
| `test/csv_widget_test.dart` | 5 | Wizard renders, paste → preview + errors, import report, export section |
| `test/phase2_csv_golden_test.dart` | 2 | Import preview-with-errors, import success report |
| `test/products_widget_test.dart` | 7 | Catalog renders/filters, form validation, create persists, details, archive |
| `test/phase2_products_golden_test.dart` | 4 | Catalog light + dark, form, details |
| `test/scanner_test.dart` | 13 | Wedge burst, terminators, slow typing, duplicates, prefix/suffix, max length, lookup found/unknown |
| `test/scanner_widget_test.dart` | 8 | Panel, wedge burst in UI, matched/unknown cards, registry, toggle |
| `test/phase2_scanner_golden_test.dart` | 2 | Barcodes page, matched scan |
| `test/taxonomy_widget_test.dart` | 9 | Hierarchy, create/archive guards, circular parent, brand duplicates, tax/HSN create, split validation, UTC date display |
| `test/phase2_taxonomy_golden_test.dart` | 4 | Categories, brands, tax profiles, HSN |
| `test/performance_test.dart` | 2 | 10,000-record catalog operations, 500-row CSV validation |

## Golden screenshots

12 goldens under `test/goldens/phase_2/` (1280×800, real Inter font
and Material icons). All were read back and visually verified. They
are golden-test output, not live Windows screenshots.

## Performance (measured, not estimated)

Host: this Ubuntu 24.04 VM, in-memory SQLite, Drift batch inserts.
`test/performance_test.dart` inserts 10,000 synthetic products (each
with a SKU-registry entry and a valid EAN-13 barcode) on top of the
12 demo products, then measures:

| Operation | Measured |
|---|---|
| Insert 10,000 products + registry + barcodes | 1,079 ms |
| Catalog page 1 (25 rows) | 8 ms |
| SKU search (`PERF-000123`) | 12 ms |
| Barcode lookup | 4 ms |
| Multi-barcode count | 41 ms |
| CSV parse + validate 500 rows | 223 ms |

These are VM numbers for an in-memory database. A real Windows
machine with a file-backed database will differ; re-measure there
before quoting performance to anyone.

## Failures found and fixed during Phase 2

1. **Migration blocked** — `product_barcodes.created_at` used
   `DEFAULT CURRENT_TIMESTAMP`; SQLite forbids `ADD COLUMN` with a
   non-constant default. Column made nullable; service always supplies
   a value. (See `docs/database/PHASE_2_SCHEMA_CHANGES.md`.)
2. **Code 39 vs Code 128** — case-insensitive detection classified
   mixed-case text as Code 39 and uppercased it. Detection is now
   case-sensitive; lowercase implies Code 128.
3. **Digit codes with separators** — `8901 0308-9500 8` was not
   recognised as EAN-13. Detection/normalisation now strips
   spaces/hyphens before the digit check.
4. **Demo barcodes invalid** — Phase 1 seed barcodes had wrong GS1
   check digits. Seed corrected to check-digit-valid EAN-13; the v1
   fixture keeps the old values to prove migration preserves legacy
   data.
5. **Tax effective dates shifted by timezone** — the seed stores
   `DateTime.utc(2026, 4, 1)` but the tax page formatted in local time,
   so a UTC-8 device showed `2026-03-31`. The tax golden caught it
   (0.08% / 772 px diff). Fixed by treating effective dates as
   date-only UTC values (format in UTC, parse user input to UTC
   midnight) and covered by a regression assertion in
   `taxonomy_widget_test.dart`.
6. **`setState` returning a Future** in the four taxonomy `_reload`
   methods — caught by widget tests, fixed to block-bodied `setState`.
7. **Nested transactions in CSV import** — verified by test, not
   assumed: import calls `CatalogService.createProduct` inside a
   transaction and Drift savepoints make the rollback correct.

## Not verified

- No physical barcode scanner was connected on this host; scanner
  behaviour is proven only by simulated key-event tests.
- No Windows build was run (`WINDOWS_BUILD = NOT RUN — HOST PLATFORM
  LIMITATION`). File-picker save/open dialogs are covered only by code
  path + paste-based tests, not by live dialog interaction.
- Performance was measured on an in-memory database, not the
  file-backed database a real store will use.
