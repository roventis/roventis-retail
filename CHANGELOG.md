# Changelog — ROVENTIS RETAIL

All notable changes, per phase. Versions follow the phase plan, not SemVer
hype: 0.1.0 is the Phase 1 foundation.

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
