# Changelog — ROVENTIS RETAIL

All notable changes, per phase. Versions follow the phase plan, not SemVer
hype: 0.1.0 is the Phase 1 foundation.

## [0.5.0+1] — 2027-01-01 — Printing, reports, inventory, UPI QR
- Receipt printing: 80mm thermal-style PDF via OS print dialog, A4 tax invoice PDF, share PDF (sale detail)
- Reports page: Today/7/30/all, KPI, sales-by-day, GST by rate, top products, inventory, CSV + PDF export
- Inventory page: live stock, low-stock, value, search, stock in/out adjustment via append-only ledger
- UPI QR checkout: store UPI ID in Settings, QR with amount in payment dialog, manual confirmation only, no gateway
- Big-POS UI research applied (Square/Shopify/Lightspeed/Toast/Zoho patterns, learn not copy): docs/UI-RESEARCH-BIG-POS.md
- Packaging: Inno Setup script, GitHub release workflow (Windows + Linux artifacts)
- Honest limits: Windows real-PC + physical printer unverified, unsigned, refunds/RBAC not yet

## [0.4.0+1] — 2027-01-01 — Clean redesign + new logo

- New Roventis Retail logo kit: Roventis R family, cobalt leg split into barcode stripes; SVG/PNG light/dark/white/mono, app icons 16–1024, Windows ICO
- Full clean design system: navy #0A0D14 / cobalt #1754EE, larger radii, tighter typography, themed buttons/chips/dialogs/tables/navigation/scrollbars, logo in sidebar + onboarding, selected nav pill, offline status
- Functionality unchanged: POS/GST/catalog/sales/receipt preview/backup/settings; payments manually confirmed, printing Phase 5, reports Phase 7, Windows verification pending

## [0.3.0+1] — 2026-12-08 — Cross-platform unification + dashboard live-refresh fix

### Added
- Cross-platform data-directory resolver (`ROVENTIS_RETAIL_DATA_DIR`
  override, portable `.runtime/<version>/` detection, standard platform
  locations); database and images live under the resolved data directory,
  shown in Settings > Data storage
- Single-instance guard via FFI (`flock` on Linux, `CreateFileW` /
  `LockFileEx` on Windows); a second launch shows the already-running
  screen instead of opening a second writable database connection
- Backup & restore (Settings): checkpointed database + product images +
  manifest, validation on a temp copy, newer-schema refusal, pre-restore
  safety copy, restart required; a backup made on one OS restores on the
  other (format designed for it; cross-OS restore on real machines still
  unverified)
- Linux AppImage packaging (`scripts/build_linux_portable.sh`): final
  AppImage 19,585,528 bytes, SHA-256
  `8967dd9dbc810adf8ec4e81e4acc39f20384e7aa5e6f7eb5a26d46b95fdb81e4`,
  built 2026-12-08 07:40 PST from source HEAD `bea74f9`
- Windows portable packaging prepared: `tools/portable-launcher/Launcher.cs`
  (dependency-free C# launcher — verify/extract/launch, single-instance,
  data-dir fallback) and `scripts/build_portable_windows.ps1`
- 6 new dashboard regression tests (`test/dashboard_refresh_test.dart`);
  full suite 277/277 in a single run, `flutter analyze` clean

### Fixed
- **DEFECT-1 — dashboard staleness within a session.** After a sale
  completed, the dashboard kept showing pre-sale figures until the app
  restarted (cached Riverpod providers were never invalidated after
  checkout). The fix invalidates `dashboardMetricsProvider` and
  `salesHistoryProvider` as soon as a checkout succeeds
  (`PosPage._openPayment`, commit `bea74f9`). Verified live in the
  packaged AppImage: sale 1 (₹28.00) → dashboard ₹28.00 / 1 bill
  immediately; sale 2 (₹155.00) → ₹183.00 / 2 bills, GST ₹8.71, cash
  ₹183.00, inventory ₹85,483.00; identical values after restart. No GST,
  checkout, invoice, or schema code was changed.

### Known limitations
- Direct AppImage FUSE mounting not verified on the build host
  (no `/dev/fuse`); `--appimage-extract-and-run` is the verified path
- Windows portable EXE not built, launched, or verified — needs a real
  Windows 10/11 machine
- Cross-OS backup restore not tested on real machines
- Theme not persisted across restarts (known Phase 3 limitation)
- No printing (receipt preview only); no physical scanner/printer tested

## [0.3.0] — 2026-12-08 — Phase 3: Atomic POS Checkout & GST Billing

### Added
- Drift/SQLite schema v3 with additive migration from v2 (no data loss):
  `sales`, `sale_items`, `payments`, `invoice_counters`; genuine v2
  fixture (`test/fixtures/v2_demo.db`) proves the migration preserves
  all demo data (12 products, 795,000 milli-units stock)
- GST calculation engine in integer paise: inclusive extraction and
  exclusive tax, half-up rounding, CGST/SGST split and IGST, rates in
  basis points from `tax_profiles` (seeded 0/5/12/18%; 28% is
  user-creatable, not seeded), tax snapshots on every sale item so
  historical invoices never change when a tax profile is edited
- Discounts: fixed/percent item and bill discounts, clamped, bill
  discount allocated proportionally with largest-remainder distribution
  (allocations sum exactly); no bill-level rupee rounding
- `CheckoutService`: single atomic Drift transaction — validate
  products/variants/tax live, recalculate bill, validate stock and
  payments, allocate sequential invoice numbers (`RVT/2026-27/000001`,
  prefix setting `invoice_prefix`), insert sale + items + payments +
  stock movements + audit, return the persisted sale; idempotency key
  with DB unique constraint (duplicate returns the original sale, no
  second deduction); whole-transaction retry on SQLite busy/locked
- POS checkout UI: real Riverpod cart (merge on duplicate, quantity
  +/-/remove, per-line and bill discounts, live GST breakdown),
  intra-state (CGST+SGST) / inter-state (IGST, requires 2-digit
  customer state code) toggle, barcode + search + category grid with
  live stock, payment dialog with cash/UPI/card and split tenders,
  live change-due, manual-confirmation wording (no gateway), sale
  completion screen and on-screen receipt preview from persisted
  snapshots only
- Sales history (`/sales` + `/sales/:id`): invoice/customer search,
  date and payment-method filters, sale detail with lines, tax,
  payments and stock-ledger reference; daily dashboard now fed by real
  persisted sales (today's sales, bills, discounts, GST collected,
  cash/UPI/card, recent sales) with local-day boundaries and honest
  zero empty states
- 107 net new tests (240 total, all passing); 8 Phase 3 golden
  screenshots; Phase 1 dashboard/POS goldens regenerated for the new UI

### Portable packaging (0.3.0, prepared 2026-12-08 — Windows build pending)
- Portable data-directory support: `ROVENTIS_RETAIL_DATA_DIR` override
  and `.runtime/<version>/` layout detection (`lib/core/storage/data_directory.dart`,
  10 tests); the database and product images now live under the resolved
  data directory, shown in Settings > Data storage. Default (documents
  directory) behaviour is unchanged when neither is present.
- Windows packaging: `tools/portable-launcher/Launcher.cs` (dependency-free
  C# launcher — verify/extract/launch, single-instance, data-dir fallback)
  and `scripts/build_portable_windows.ps1` (prerequisites, tests, Windows
  build, payload manifest, embedded-resource EXE, SHA-256). Docs in
  `docs/release/`. **The portable EXE itself has not been built or
  launched** — that requires a real Windows 10/11 machine.

### Changed
- `test/widget_test.dart`: POS checkout button now opens the live
  payment dialog instead of the "Checkout arrives in Phase 3"
  placeholder; search-field finder scoped to the first TextField (the
  POS page now has a barcode field too)
- `test/cart_test.dart`: rewritten for the new cart API (same behaviors
  plus discount/stock/supply/key coverage)
- Dashboard metric label `TRANSACTIONS` → `BILLS` (the long word broke
  mid-word on phone-width cards)
- POS cart lines restructured to two rows (name + total, then price ×
  qty + controls) — the ListTile layout squeezed names into a 4-line wrap
- Corrected two seeded-data facts: tax profiles seeded are 0/5/12/18%
  only (28% is not seeded); `DATABASE_DESIGN.md` rounding section now
  describes the as-built policy (round-off always 0)

### Not in this release
- Held bills (listed in the roadmap's Phase 3 line) were not in the
  Phase 3 brief's scope and were not built; no hold/park-bill UI exists
- No printing (Phase 5), no refunds/returns (Phase 6), no variant stock
  balances (Phase 4 — variant sales draw from the parent product pool)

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
