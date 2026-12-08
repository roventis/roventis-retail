# Development Roadmap — ROVENTIS RETAIL

Version 0.1.0 · Phase-by-phase, each phase independently documented, tested,
verified, and committed. **No phase is marked PASSED while required tests are
missing or failing. No later phase starts without explicit authorisation.**

## Phase 0 — Discovery & Foundation ✅ (2026-12-08)

Environment audit, skill inventory, architecture, database design, design
system, roadmap, security + testing plans. Deliverables in `docs/`.

## Phase 1 — Premium Application Foundation ✅ PASSED WITH LIMITATIONS (2026-12-08)

Flutter project (Windows + Android targets), branding, icon, splash,
onboarding shell, navigation (sidebar + bottom nav), responsive layout, light
+ dark themes, design tokens, reusable components, dashboard from real DB
queries, initial SQLite/Drift integration + migrations, clearly-labelled demo
dataset, cashier screen **interface only** (checkout NOT functional).
Gate: `dart format` clean, `flutter analyze` no issues, `flutter test`
**24/24 passed** (money, cart, database, widget, golden). Linux desktop
build BLOCKED (platform apt lock holds clang/ninja/GTK hostage — see
ENVIRONMENT_AUDIT.md); Windows build BLOCKED (Linux host); Android build
BLOCKED (no SDK/JDK). Visual verification via golden screenshots
(dashboard/POS desktop + dashboard phone, real Inter font + icons).
Full report: `docs/releases/PHASE_1_REPORT.md`. Phase 2 starts only on
explicit authorisation.

## Phase 2 — Product Catalog & Barcode

Product CRUD, categories, brands, variants, SKU, multiple barcodes, search/
filters, CSV import/export, product images, HID wedge + Android camera
scanning. Tests: duplicate-barcode prevention, lookup performance.

**Status: COMPLETE 2026-12-08 — PASSED WITH LIMITATIONS.**
Implemented: everything above except Android camera scanning (not
built — Phase 9 companion scope). 133/133 tests pass (109 Phase 2),
12 goldens, migration preserves all v1 data, perf measured (page
8 ms, barcode lookup 4 ms on 10k records). Not verified: Windows
build (Linux host), physical scanner (simulation only), file-picker
dialogs live on Windows. Full report:
`docs/releases/PHASE_2_COMPLETION_REPORT.md`. Phase 3 starts only on
explicit authorisation.

## Phase 3 — POS Checkout Engine

Cart, discounts, tax engine, customer + payment selection, cash/change,
atomic checkout transaction, invoice generation, keyboard shortcuts.

**Status: COMPLETE 2026-12-08 — PASSED WITH LIMITATIONS.**
Implemented: functional POS cart with item/bill discounts, integer-paise
GST engine (inclusive/exclusive, CGST/SGST/IGST, snapshots), cash/UPI/
card + split tender recording (manually confirmed, no gateway), atomic
idempotent checkout with sequential invoice numbers, transactional
stock deduction through the ledger, sale completion + receipt preview,
sales history, daily dashboard from real sales, schema v2→v3 migration
verified against a genuine v2 fixture. 240/240 tests pass (107 net new),
8 Phase 3 goldens, analyze clean. Not verified: Windows build (Linux
host), physical scanner (simulation only), file-picker dialogs live on
Windows. Held bills were listed in this roadmap line but were not in
the Phase 3 brief's scope and were not built. Full report:
`docs/releases/PHASE_3_COMPLETION_REPORT.md`. Phase 4 starts only on
explicit authorisation.

## Phase 4 — Inventory & Purchases

Ledger, balances, adjustments, reorder alerts, purchase orders, GRN,
suppliers, purchase returns, valuation, stock history + reconciliation tool.

## Phase 5 — Receipts & Hardware

Receipt templates, ESC/POS USB/BT/network printing, test print, reprint,
cash drawer. No hardware claimed compatible before it is tested.

## Phase 6 — Sales, Returns & Cash Register

Sales history, refunds, returns, credit notes, register sessions, opening/
closing cash, cash movements, audit history.

## Phase 7 — Reports & Analytics

Date-filtered sales/profit/product/payment/tax/purchase/inventory reports,
CSV + PDF export.

## Phase 8 — Security & Staff Management

Auth, secure PIN storage, RBAC, session lock, approvals, audit logging.
No plaintext credentials, ever.

## Phase 9 — Android Companion Completion

Mobile dashboard, product/inventory lookup, sales history, reports,
notifications, camera scanner, owner controls.

## Phase 10 — Multi-Device Synchronisation

FastAPI + PostgreSQL, device registration, outbox/inbox, conflict detection,
retry, sync monitoring. Offline checkout preserved.

## Phase 11 — Advanced Enterprise Features

Multi-store, warehouses, forecasting, loyalty, advanced discounts, custom
receipts, automated backup, optional AI insights (never on the checkout path).

## Phase 12 — Final Quality & Release

Full test suites, Windows installer + exe, Android APK + AAB, user/admin/
hardware guides, release notes, licence notices. A platform is verified
only when its actual build + tests succeed.

## Security plan (summary; full SECURITY.md in Phase 8)

No hardcoded secrets · no default admin password · hashed PINs/passwords ·
RBAC at service layer · parameterised queries · input validation · audit
trail · no card numbers/CVV stored · no data uploaded without explicit
configuration + consent · telemetry off by default · dependency review
each phase.

## Testing plan (summary; full TESTING.md in Phase 1)

Unit (money/tax/discounts/permissions/invoice numbering/validation) ·
DB (transactions, rollbacks, FKs, migrations, duplicates, concurrency) ·
widget (navigation, forms, layout, shortcuts) · integration (scan →
checkout → stock → receipt, Phase 3+). Run `dart format .`,
`flutter analyze`, `flutter test` every phase.
