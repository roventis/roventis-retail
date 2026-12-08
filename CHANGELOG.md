# Changelog — ROVENTIS RETAIL

All notable changes, per phase. Versions follow the phase plan, not SemVer
hype: 0.1.0 is the Phase 1 foundation.

## [0.2.0] — 2026-12-08 — Phase 2: Product Catalog & Barcode Management

### Added
- Drift/SQLite schema v2 with additive migration from v1 (no data loss):
  `brands`, `sku_registry`, `product_variants`, `hsn_classifications`,
  `product_images`, `scan_events`; partial unique index enforces one
  normalized barcode per active catalog identity
- Product catalog: CRUD, archive/restore, debounced search, filters,
  sorting, 25-row pagination, bulk archive, metric chips
- Variants with structured attributes, store-wide SKU uniqueness via
  registry, generated SKUs (`RRT-<PREFIX>-000001`)
- Categories (hierarchy, circular-parent protection), brands
  (normalized duplicate prevention), HSN/SAC classifications, GST tax
  profiles (bps, CGST/SGST/IGST splits, effective dates as UTC date-only)
- Barcode formats + GS1/Code 39/Code 128 validation; multiple barcodes
  per product, primary selection, deactivate/reassign with audit
- Windows HID scanner service + test screen (wedge simulation, Enter/Tab
  terminators, duplicate detection, unknown-barcode create flow)
- CSV import wizard (RFC 4180 parse, mapping, dry-run, row-level errors,
  all-or-nothing commit) and export (products/categories/brands/barcodes/
  tax/HSN, formula-injection escaping)
- Product images: file picker, magic-byte validation, 5 MB limit, stored
  under app documents by relative path, primary promotion
- 109 new tests (133 total, all passing); 12 Phase 2 golden screenshots;
  10,000-record performance test (page 8 ms, barcode lookup 4 ms)

### Fixed
- Demo seed barcodes corrected to GS1-valid check digits (legacy v1
  fixture values preserved by migration)
- Tax effective dates no longer shift with device timezone (UTC date-only)

### Known limitations
- Windows build not run on the Linux host; no physical scanner tested
  (simulation only); file-picker dialogs unverified live on Windows
- Checkout is NOT functional (Phase 3)

## [0.1.0] — 2026-12-08 — Phase 1: Premium Application Foundation

### Added
- Flutter project (Windows + Android targets) at `apps/retail_app/`
- Design system: tokens, light + dark themes, reusable component library
- App shell: desktop sidebar, tablet rail, mobile bottom navigation
- Dashboard with metrics from real SQLite queries + inventory-by-category chart
- POS screen interface: product search, barcode lookup (HID wedge), category
  filters, in-memory cart with integer-paise totals and GST-inclusive display
- Onboarding store setup (local only)
- Drift/SQLite database v1: stores, users, categories, products, barcodes,
  tax profiles, stock ledger, settings, audit log; WAL + foreign keys
- Demo dataset: 1 store, 4 categories, 12 products, opening stock (labelled DEMO)
- Money domain type (integer paise), tax-inclusive portion maths
- Unit tests (money, cart), database tests (seed, barcode, FK, duplicates),
  widget tests (dashboard, POS)
- Docs: architecture, database design, design system, roadmap, environment
  audit, skill inventory

### Known limitations
- Checkout is NOT functional (Phase 3). The POS "Charge" button explains this.
- Windows build cannot be verified on the Linux build VM (needs Windows).
- Android build needs the Android SDK + JDK (not installed in Phase 1).
- Inter font asset not yet bundled; system sans is used as fallback.
- No authentication/RBAC yet (Phase 8); demo owner has no PIN.
