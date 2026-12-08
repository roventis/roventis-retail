# Roadmap — ROVENTIS RETAIL

> ROVENTIS RETAIL is built phase by phase. A phase is done only when its
> work is implemented, tested, and verified against the real application —
> never when its UI merely exists. This document states what is finished,
> what is verified, and what is still planned. No release dates are
> promised here.

## How to read this roadmap

- **Completed** — implemented, tested, and verified in the packaged
  application (or, where noted, in the test suite).
- **In progress** — work has started but is not verified.
- **Planned** — agreed direction, not started.
- **Not started** — explicitly not begun; do not treat it as committed.

## Completed — Phase 1: Premium Application Foundation (0.1.0)

- Flutter desktop application (Windows + Linux targets, Android later)
- Design system: tokens, light + dark themes, reusable component library
- App shell: desktop sidebar, tablet rail, mobile bottom navigation
- Dashboard with metrics from real SQLite queries + inventory-by-category chart
- POS screen: product search, barcode lookup, category filters, in-memory
  cart with integer-paise totals and GST-inclusive display
- Onboarding store setup (local only)
- Drift/SQLite database v1: stores, users, categories, products, barcodes,
  tax profiles, stock ledger, settings, audit log; WAL + foreign keys
- Demo dataset: 1 store, 4 categories, 12 products, opening stock (labelled DEMO)
- Money domain type (integer paise), tax-inclusive portion maths
- Unit, database, and widget tests

## Completed — Phase 2: Product Catalog & Data (0.2.0)

- Full product CRUD, variants, and the SKU registry
- Multiple barcodes per product with GS1 check-digit validation
- Categories, brands, HSN/SAC and GST profiles (rates in basis points,
  effective dates in UTC)
- Product images: file picker, magic-byte validation, 5 MB limit, stored
  by relative path, primary promotion
- CSV import/export with size limits and encoding checks
- 12 Phase 2 golden screenshots; 10,000-record performance test
  (page 8 ms, barcode lookup 4 ms)

## Completed — Phase 3: Atomic POS Checkout & GST Billing (0.3.0)

- Drift/SQLite schema v3 with additive v2→v3 migration (no data loss),
  proven against a genuine v2 fixture
- GST calculation engine in integer paise: inclusive extraction and
  exclusive tax, half-up rounding, CGST/SGST split and IGST, tax
  snapshots on every sale item so historical invoices never change
- Item and bill discounts (fixed/percent, clamped, proportional
  allocation with largest-remainder distribution)
- `CheckoutService`: a single atomic Drift transaction — validate
  products/variants/tax live, recalculate the bill, validate stock and
  payments, allocate sequential invoice numbers (`RVT/2026-27/000001`),
  insert sale + items + payments + stock movements + audit, return the
  persisted sale; idempotency key with a DB unique constraint
- POS checkout UI: real Riverpod cart, live GST breakdown, intra-state
  (CGST+SGST) / inter-state (IGST) toggle, barcode + search + category
  grid with live stock, payment dialog (cash, UPI, card, split tenders —
  manually confirmed by the cashier, no payment gateway), live
  change-due, sale completion screen and on-screen receipt preview
- Sales history: invoice/customer search, date and payment-method
  filters, sale detail with lines, tax, payments and stock-ledger
  reference
- Daily dashboard fed by real persisted sales (today's sales, bills,
  discounts, GST collected, cash/UPI/card, recent sales) with local-day
  boundaries and honest zero empty states

## Completed — Cross-platform unification (0.3.0+1)

- One shared Flutter codebase, one database schema, native packages per OS
- Cross-platform data-directory resolver (`ROVENTIS_RETAIL_DATA_DIR`
  override, portable `.runtime/<version>/` detection, standard platform
  locations)
- Single-instance guard via FFI (`flock` on Linux, `CreateFileW` /
  `LockFileEx` on Windows)
- Backup & restore: checkpointed database + product images + manifest,
  validation on a temp copy, newer-schema refusal, pre-restore safety
  copy, restart required; a backup made on one OS restores on the other
  (format designed for it; cross-OS restore on real machines is still
  unverified — see Platform status below)
- Linux AppImage packaging (`scripts/build_linux_portable.sh`)
- Windows portable packaging prepared (`tools/portable-launcher/`,
  `scripts/build_portable_windows.ps1`) — EXE build still needs a real
  Windows machine

## Completed — Dashboard live-refresh fix (0.3.0+1, commit `bea74f9`)

- **DEFECT-1 fixed:** after a successful checkout the dashboard now
  refreshes immediately — sales totals, bill count, GST collected,
  payment-method totals, inventory value, low stock, and recent sales
  all update in the same session, no restart needed
- 6 new regression tests (`test/dashboard_refresh_test.dart`); Test A
  verified to fail with the fix reverted
- Verified live in the packaged Linux AppImage (₹28.00 → ₹183.00 across
  two sales, both invoices in recent sales, identical values after restart)

## Platform release status (2026-12-08)

### Linux — built and verified

- Latest AppImage: 19,585,528 bytes, SHA-256
  `8967dd9dbc810adf8ec4e81e4acc39f20384e7aa5e6f7eb5a26d46b95fdb81e4`,
  built 2026-12-08 07:40 PST from source HEAD `bea74f9`
- Full test suite: **277/277 passed** in a single run, `flutter analyze`
  clean, format clean
- POS workflows, GST reference values, sales history, receipt preview,
  persistence, integrity, backup + restore, single-instance — all
  verified live in the packaged app
- **FUSE mounting still requires separate verification** (the build host
  has no `/dev/fuse`; `--appimage-extract-and-run` is the verified path)

### Windows — implementation present, verification pending

- Shared application implementation, Windows runner, portable launcher,
  and build script are all in the repository
- Native Windows build and execution still require a real Windows 10/11
  machine — see `handoff/final-cross-platform-v0.3.0/WINDOWS-ANTIGRAVITY-HANDOFF.md`
  (and `docs/platforms/PLATFORM-SUPPORT.md` for the full matrix)
- Do not treat Windows as verified until that work is done and reported

## Planned — Phase 4: Inventory Management (NOT STARTED)

Phase 4 has **not started**. Planned topics only:

- Independent variant-level inventory
- Stock adjustments
- Stock counts and reconciliation
- Reorder management
- Suppliers
- Purchase orders
- Goods received notes
- Purchase returns
- Inventory valuation

Inventory today is deliberately basic: stock is the append-only
stock-movement ledger, variant stock is parent-pool only, and there is
no purchasing, supplier, or reconciliation workflow. Do not describe
the current inventory support as a complete inventory management suite.

## Planned — later phases (NOT STARTED)

- **Phase 5:** Receipt printing (today: receipt preview only)
- **Phase 6:** Refunds and returns
- **Phase 7:** Reports
- **Phase 8:** Security and RBAC (PIN/password, roles, session locking)
- **Phase 9:** Android companion completion
- **Phase 10:** Sync
- **Phase 12:** Security audit

Screens for unbuilt phases show an honest "coming in Phase N" state —
nothing is faked.

## What this roadmap does not promise

- No release dates. Dates appear only after a phase is verified.
- No feature is "done" because its UI exists. Verification is the gate.
- No platform is "supported" until it has been built, launched, and
  tested on a real machine of that platform.
