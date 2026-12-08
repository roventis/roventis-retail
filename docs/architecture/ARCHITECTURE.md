# Architecture — ROVENTIS RETAIL

Version: 0.3.0+1 (Phase 3) · Status: Phase 3 checkout, GST, invoices,
payments, dashboard, sales history, backup/restore — complete
2026-12-08 · Dashboard live-refresh fix (commit `bea74f9`) included
Stack: Flutter 3.35.7 / Dart 3.9.2 · Windows 10/11 + Linux · offline-first, local-first

> **Corrections — 2026-12-08.** This document was written for Phase 2
> (v0.2.0) and parts of it are now stale; the corrections below apply
> until the document is rewritten. (1) The header above is updated:
> the app is now 0.3.0+1 with Phase 3 complete. (2) The Data layer
> section below previously claimed `synchronous = FULL` — that was
> wrong: no `synchronous` pragma is set anywhere in `lib/`; SQLite
> uses its WAL-mode default, NORMAL (see
> `docs/database/DATABASE_DESIGN.md`, corrected 2026-12-08). (3) The
> module map's "checkout NOT functional until Phase 3" is outdated —
> checkout is functional since Phase 3 (2026-12-08); `sales/`,
> `settings/`, and backup are live, while `inventory/` (Phase 4) and
> `reports/` (Phase 7) still show honest coming-soon states. (4) The
> State management section's "auth redirect guard is stubbed" is not
> accurate — `lib/app/router.dart` contains no redirect guard at all;
> auth/RBAC remains Phase 8. The rest of this document (principles,
> money rules, testing strategy, decisions log) still stands.

## Principles

1. **Offline-first.** Every ordinary POS operation runs against the local SQLite
   database. No network call is on the checkout path. Sync (Phase 10) is an
   additive layer, never a dependency.
2. **Money is integer paise.** No `double` ever holds money. `Money` (core/money)
   wraps `int paise`; all arithmetic is integer; rounding is explicit
   (half-up, per line then per bill — see `docs/database/DATABASE_DESIGN.md`).
3. **One atomic transaction per sale.** Checkout (Phase 3) validates, prices,
   taxes, numbers the invoice, writes sale + items + payments + stock movements
   + audit event, and commits — or rolls everything back. Idempotency key per
   checkout attempt.
4. **Clean architecture, feature-first.** UI widgets never contain business logic
   or SQL. Layers: `features/` (UI + Riverpod notifiers) → `core/` domain
   services (money, tax, invoice numbering) → `core/database/` (Drift).
5. **Permission checks at the service layer**, not only in the UI (Phase 8).
6. **No secrets in code, no telemetry by default, no card data stored ever.**

## Module map (Phase 1: only the shaded parts exist)

```
apps/retail_app/
  lib/
    main.dart                  entry: ensures DB, seeds demo data, runs App
    app/
      app.dart                 MaterialApp.router, theme mode, ProviderScope
      router.dart              GoRouter: ShellRoute (sidebar/bottom nav)
      theme/
        tokens.dart            colours, spacing, radii, typography (single source)
        app_theme.dart         light + dark ThemeData built ONLY from tokens
    core/
      money/money.dart         Money (int paise), formatting (en_IN, ₹)
      errors/app_error.dart    typed errors (validation, not-found, db)
      database/
        app_database.dart      Drift database, tables, DAOs, migrations
        seed.dart              clearly-labelled DEMO dataset
      security/                (Phase 8: PIN hashing, RBAC — stub only)
      utilities/               formatters, validators, id generator (UUID v4)
    shared/
      widgets/                 buttons, fields, metric card, data table shell,
                               empty/loading/error states, sidebar, top bar
      services/                (Phase 5+: printer, scanner — interfaces only)
    features/
      onboarding/              first-run store setup (Phase 1: functional)
      dashboard/               metrics from real DB queries (Phase 1: live)
      pos/                     cashier shell (Phase 1: UI + in-memory cart;
                               checkout NOT functional until Phase 3)
      products/                (Phase 2: catalog, form, details — live)
      taxonomy/                (Phase 2: categories, brands, HSN & tax — live)
      barcodes/                (Phase 2: registry + HID scanner test — live)
      import_export/           (Phase 2: CSV wizard + export — live)
      catalog/                 (Phase 2: Catalog/Taxonomy/Barcode/Image services)
      inventory/ purchases/ sales/ customers/ suppliers/ employees/
      reports/ printers/ settings/ backup/ sync/   (later phases; routes
                               show an honest "coming in Phase N" state)
  test/                        unit + widget tests
  integration_test/            (Phase 3+ flows)
```

## State management

- **Riverpod 2** (`flutter_riverpod`). `NotifierProvider` for cart/settings,
  `FutureProvider`/`StreamProvider` for DB reads (Drift streams). `select()` for
  granular rebuilds. No `StatefulWidget` business state.
- Navigation: **GoRouter** with a `ShellRoute` for the app shell; typed routes
  (`/dashboard`, `/pos`, `/products`, `/inventory`, `/sales`, `/reports`,
  `/settings`). Auth redirect guard is stubbed (always passes in Phase 1;
  enforced in Phase 8).

## Data layer

- **Drift** over SQLite (`sqlite3_flutter_libs` on all platforms).
  Per-connection pragmas: `foreign_keys = ON`, `journal_mode = WAL`,
  `busy_timeout = 5000`. (`synchronous` is **not** set — SQLite uses
  its WAL-mode default, NORMAL. An earlier version of this document
  incorrectly claimed `synchronous = FULL`; corrected 2026-12-08, see
  `docs/database/DATABASE_DESIGN.md`.)
- Schema versioned with Drift migrations; v2 (Phase 2) adds `brands`,
  `sku_registry`, `product_variants`, `hsn_classifications`,
  `product_images`, `scan_events` plus new columns/indexes — see
  `docs/database/PHASE_2_SCHEMA_CHANGES.md`. Full Phase 3+ schema (sales,
  payments, purchases, registers…) is specified in DATABASE_DESIGN.md and is
  **not** created until its phase. Phase 2 architecture detail:
  `docs/architecture/PHASE_2_ARCHITECTURE.md`.
- All money columns are `INTEGER` paise; all ids are UUID text; all timestamps
  are ISO-8601 UTC text.
- The stock-movement ledger is the source of truth for inventory; stored
  balances are derived and reconciled (Phase 4 tooling).

## Money & tax (domain services, `core/`)

- `Money`: integer paise, `+ - *`, percentage with explicit rounding, `format()`
  via `intl` `NumberFormat.currency(locale: 'en_IN', symbol: '₹')`.
- Tax engine (Phase 3): tax-inclusive and tax-exclusive pricing, CGST/SGST/IGST
  split by place-of-supply, configurable `tax_profiles` with rates + effective
  dates — **never hardcoded GST rates in code**. GST field coverage per CBIC
  invoice rules; legal compliance is explicitly **not claimed** — settings that
  need a qualified Indian tax professional are flagged in the UI and docs.

## Hardware (interfaces only until Phase 5)

- Barcode: HID keyboard-wedge scanners are plain keyboard input + Enter — no
  SDK needed. A `BarcodeInputService` isolates wedge vs camera input so camera
  scanning (Android, Phase 2/9) plugs in behind the same interface.
- Printing: ESC/POS behind a `PrinterService` interface (USB/BT/network in
  Phase 5). No hardware compatibility is claimed before it is tested.

## Sync (Phase 10, not built)

- FastAPI + PostgreSQL backend, device registration, outbox/inbox, conflict
  detection, retry with backoff, server acknowledgements. Offline checkout is
  preserved by design; sync never blocks a sale.

## Security baseline (Phase 1)

- No hardcoded secrets or default admin password. No PIN/password storage yet
  (Phase 8: Argon2/bcrypt-equivalent via platform-secure storage; PINs hashed,
  never plaintext). Drift queries are parameterised — no string-built SQL with
  user input. Audit log records who/what/when for every mutation from Phase 3.

## Testing strategy

- Unit: money, tax, discounts, invoice numbering, permissions, validation.
- DB: transactions, rollbacks, FK enforcement, migrations, duplicate-barcode
  prevention, concurrent stock updates.
- Widget: navigation, forms, validation, responsive layout, keyboard shortcuts.
- Integration: scan → checkout → stock update → receipt (Phase 3+).
- Gates per phase: `dart format`, `flutter analyze`, `flutter test`, platform
  builds where the toolchain exists. A platform is never reported verified
  unless its build + tests actually ran.

## Decisions log

| Date | Decision | Rationale |
|---|---|---|
| 2026-12-08 | Riverpod 2 over Bloc | Simpler DI + async providers; matches flutter-dev guidance. |
| 2026-12-08 | Drift over raw sqlite3 / sqflite | Type-safe, migration-controlled, cross-platform (incl. Windows). |
| 2026-12-08 | No fl_chart in Phase 1 | Dashboard charts are custom lightweight bar widgets; avoids an extra dependency and version risk before the toolchain exists. Revisit in Phase 7. |
| 2026-12-08 | UI/UX Pro Max glassmorphism rejected | Landing-page style is wrong for a dense POS; brief's enterprise palette adopted instead (see DESIGN_SYSTEM.md). |
| 2026-12-08 | Repo layout `apps/retail_app/` | Leaves room for a future backend (`services/api/`) and shared packages in the same monorepo. |
