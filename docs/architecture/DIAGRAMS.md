# Architecture Diagrams — ROVENTIS RETAIL 0.3.0+1

**Version:** 0.3.0+1 · **Date:** 2026-12-08 · **Branch:** `main`
**Stack:** Flutter 3.35.7 / Dart 3.9.2 · Riverpod 2 · GoRouter · Drift / SQLite
**Status:** Phase 3 complete (checkout, GST, invoices, payments, dashboard,
sales history, backup/restore). Phase 4 not started.

All diagrams describe the implementation as it exists in
`apps/retail_app/lib/` at HEAD `7e0768b` (fix commit `bea74f9`). Nothing
here is aspirational: features that do not exist yet (printing, refunds,
sync, auth/RBAC) are labelled as not built. Companion docs:
`ARCHITECTURE.md`, `../database/DATABASE_DESIGN.md`,
`../phase_3/PHASE_3_ARCHITECTURE.md`,
`../phase_3/PHASE_3_CHECKOUT_TRANSACTION.md`,
`../platforms/cross-platform-architecture.md`.

## 1. System context

```mermaid
flowchart TB
    Cashier["Cashier\n(shop staff)"]
    Owner["Store owner / manager\n(setup, tax, backups)"]
    App["ROVENTIS RETAIL 0.3.0+1\nFlutter desktop app\n(Windows portable EXE /\nLinux AppImage)"]
    DB[("SQLite database\nroventis_retail.db\n(schema v3)")]
    Images["Product images\n<data>/product_images/"]
    Backups["Backup folders\n<data>/backups/\n(manifest.json + db + images)"]
    Scanner["Barcode scanner\nUSB HID keyboard wedge\n(plain keyboard input + Enter)"]
    Dialogs["OS file dialogs\n(zenity / qarma / kdialog\non Linux; native on Windows)"]

    Cashier -->|"POS, products, sales"| App
    Owner -->|"Settings, tax profiles,\nbackup & restore"| App
    Scanner -->|"barcode text"| App
    App -->|"reads / writes"| DB
    App -->|"reads / writes"| Images
    App -->|"creates / restores"| Backups
    App -->|"open / save"| Dialogs

    style App fill:#1e2a4a,stroke:#7c6cff,color:#ffffff
```

**Notes.**

- The app is **offline-first**: every ordinary POS operation runs against
  the local SQLite database. No network call is on the checkout path,
  and there is no backend, cloud service, or sync server in this
  release (sync is a Phase 10 design, not built).
- The barcode scanner is a keyboard wedge — the app reads it as plain
  keyboard input. No scanner SDK is used, and no physical scanner has
  been tested (simulated input only).
- There is no printing in this release: the receipt is an on-screen
  preview only (Phase 5 scope).
- All business data stays on the device unless the user explicitly
  exports or backs it up. No telemetry by default.

## 2. Application architecture

```mermaid
flowchart TB
    subgraph Native["Native runners (window integration only)"]
        WinRunner["windows/runner/\nWin32 + Flutter\n1280x720, no min size"]
        LinRunner["linux/runner/\nGTK 3 + Flutter\n1280x800, min 1024x640"]
    end

    subgraph Presentation["Presentation — Flutter widgets (no business logic, no SQL)"]
        Shell["AppShell\n(ShellRoute shell)"]
        Dash["DashboardPage"]
        Pos["PosPage\n(product grid, cart pane)"]
        PayDlg["PaymentDialog"]
        Pages["Products / Categories / Brands /\nHSN & Tax / Barcodes /\nSales history & detail /\nSettings / Onboarding"]
    end

    subgraph Routing["Routing"]
        GoRouter["GoRouter + ShellRoute\ninitialLocation: /dashboard\n(no auth redirect guard yet)"]
    end

    subgraph State["State — Riverpod 2"]
        CartProv["posCartProvider\n(PosCartNotifier)"]
        DashProv["dashboardMetricsProvider\n(FutureProvider)"]
        HistProv["salesHistoryProvider\n(FutureProvider.family)"]
        DBProv["databaseProvider\n(single AppDatabase)"]
    end

    subgraph Services["Services (database, no UI)"]
        CheckoutSvc["CheckoutService\n(single checkout entry point)"]
        CatalogSvc["CatalogService\nTaxonomyService\nBarcodeService\nBarcodeScannerService\nCsvService\nProductImageService"]
        BackupSvc["BackupService"]
        DataDir["DataDirectory\n(data-directory resolver)"]
        Guard["SingleInstanceGuard\n(FFI file lock)"]
    end

    subgraph Domain["Domain — pure Dart (no Flutter, no database)"]
        Money["Money\n(int paise)"]
        Gst["gst_calculation.dart"]
        Disc["discount_calculation.dart"]
        CartCalc["cart_calculation.dart"]
        Invoice["invoice_number.dart"]
    end

    subgraph Data["Data — Drift / SQLite"]
        Drift["AppDatabase (Drift)\nschema v3, migrations v1→v2→v3\ntables + DAOs"]
        SQLite[("SQLite file\nroventis_retail.db\nWAL, FK ON, busy_timeout 5000")]
    end

    WinRunner --> Presentation
    LinRunner --> Presentation
    Presentation --> GoRouter
    Presentation --> CartProv
    Presentation --> DashProv
    Presentation --> HistProv
    CartProv --> CartCalc
    CartProv --> CheckoutSvc
    Pos --> PayDlg
    PayDlg --> CheckoutSvc
    CheckoutSvc --> Gst
    CheckoutSvc --> Disc
    CheckoutSvc --> CartCalc
    CheckoutSvc --> Invoice
    CheckoutSvc --> Drift
    CatalogSvc --> Drift
    BackupSvc --> Drift
    BackupSvc --> DataDir
    DashProv --> Drift
    HistProv --> Drift
    DBProv --> Drift
    Drift --> SQLite
    Guard --> DataDir

    style Presentation fill:#1e2a4a,stroke:#7c6cff,color:#ffffff
    style State fill:#24304d,stroke:#7c6cff,color:#ffffff
    style Services fill:#24304d,stroke:#7c6cff,color:#ffffff
    style Domain fill:#24304d,stroke:#7c6cff,color:#ffffff
    style Data fill:#24304d,stroke:#7c6cff,color:#ffffff
```

**Layer rules (enforced by the code, not just by convention).**

- Widgets never contain business logic or SQL. They call the cart
  notifier or `CheckoutService` and render what those return.
- Domain functions in `lib/core/checkout/` are pure: they read no
  setting, no database row, and no widget. Every one is unit-tested in
  isolation.
- `CheckoutService` is the **only** writer of the `sales`,
  `sale_items`, `payments`, and `invoice_counters` tables. Nothing
  else in the app writes to them.
- The native runners contain only startup and window integration —
  no business logic lives in `windows/runner/` or `linux/runner/`.
- Navigation is GoRouter with a `ShellRoute` (`AppShell`). There is
  **no auth redirect guard** in `lib/app/router.dart` yet (auth/RBAC
  is Phase 8); the older claim that a guard is "stubbed" is not
  accurate — no redirect exists at all.

## 3. POS checkout sequence

```mermaid
sequenceDiagram
    actor Cashier
    participant Pos as PosPage
    participant Cart as PosCartNotifier
    participant Dlg as PaymentDialog
    participant Svc as CheckoutService
    participant DB as AppDatabase (Drift/SQLite)
    participant Dash as DashboardPage

    Cashier->>Pos: tap / scan / search product
    Pos->>Cart: addProduct (live validation)
    Cart->>Cart: calculateBill on every mutation
    Cashier->>Pos: Charge (F4)
    Pos->>Dlg: open with calculated bill
    Dlg->>Cashier: collect tenders (cash / UPI / card / split)
    Dlg->>Pos: onSubmit(payments)
    Pos->>Svc: completeCheckout(CheckoutRequest)
    Note over Svc,DB: ONE Drift transaction (see §4)<br/>validate → allocate invoice →<br/>idempotency → re-read live rows →<br/>stock check → payment check →<br/>persist sale/items/payments/<br/>stock movements/audit → commit
    alt duplicate idempotency key
        Svc-->>Pos: original CompletedSale (no second sale)
    else SQLITE_BUSY / LOCKED (codes 5/6)
        Svc->>Svc: retry whole transaction<br/>(≤50 attempts, 50–200 ms backoff)
    else any failure
        DB-->>Svc: rollback — no partial sale
        Svc-->>Dlg: CheckoutException (cashier-safe message)
    end
    Svc-->>Pos: CompletedSale (re-read from persisted rows)
    Pos->>Pos: ref.invalidate(dashboardMetricsProvider)<br/>ref.invalidate(salesHistoryProvider)
    Pos->>Cashier: SaleCompletionPage (invoice, totals, change due)
    Cashier->>Dash: visit dashboard
    Dash->>DB: re-query (providers were invalidated)
    DB-->>Dash: live totals incl. the new sale
```

**Transaction boundaries.** `completeCheckout` first validates the
request shape outside the transaction, then runs
`_completeInTransaction` inside a single `db.transaction(...)`. The
invoice-counter increment is the **first write** inside the
transaction, so the write lock is held before any stock or idempotency
read is trusted. Persist order inside the transaction: `sales` row →
one `sale_items` row per line (with price/tax snapshots) → one
`payments` row per tender → one `stock_movements` row per parent
product → one audit row (`sale_completed`). The returned
`CompletedSale` is built by re-reading the persisted rows — never
from the request or the cart. Any failure rolls everything back,
including the counter increment, so a failed attempt never consumes
an invoice number. A test-only `failureInjection` hook proves
rollback after each persist step.

**Idempotency.** One stable key per cart (`PosCart.idempotencyKey`, a
UUID), reused across retries of that cart and rotated only when the
cart is cleared. `sales.idempotencyKey` is unique at the database
level, so even a caller that bypassed the service check could not
create a second sale with the same key.

**Concurrency.** Drift serialises checkouts on one connection. On
`SQLITE_BUSY` / `SQLITE_LOCKED` the whole transaction is retried at
the Dart level (up to 50 attempts, 50–200 ms backoff) because the
C-level `PRAGMA busy_timeout = 5000` is **not** honoured by the
`sqlite3` build in this environment (verified by experiment: a second
writer failed after ~70 ms despite the pragma). A two-connection test
proves exactly one of two simultaneous checkouts for the last units
wins; the loser fails with `insufficient_stock`.

**DEFECT-1 fix (commit `bea74f9`, 2026-12-08).** `PosPage._openPayment`
invalidates `dashboardMetricsProvider` and `salesHistoryProvider`
immediately after `completeCheckout` returns a persisted sale, and
before the completion page opens. Both are cached `FutureProvider`s
whose only watched dependency is the (unchanging) database instance,
so without the invalidation they kept showing pre-sale values until
the app restarted. A failed checkout never reaches the invalidation
(the payment dialog stays open), so no fictitious sale can appear;
an idempotent repeat returns the original sale, so re-querying can
never double-count. Metrics are never fabricated — the providers
recompute them from the database. Regression tests:
`test/dashboard_refresh_test.dart` (6 tests: cash, split, stock,
failure, idempotency, multiple sales); Test A was verified to fail
with the fix reverted.

## 4. Database persistence + stock-movement flow

```mermaid
flowchart LR
    subgraph Txn["One Drift transaction (CheckoutService)"]
        Sale["sales\n(invoice, totals, idempotency_key)"]
        Items["sale_items\n(price/tax snapshots per line)"]
        Pay["payments\n(method, amount, reference)"]
        Counter["invoice_counters\n(series, FY, last_sequence)"]
        Move["stock_movements\n(type='sale', negative delta)"]
        Audit["audit_log\n(action='sale_completed')"]
    end

    Ledger[("stock_movements\nappend-only ledger\n(source of truth)")]
    Dash[("Dashboard inventory value\n= Σ ledger balance × purchase cost")]
    Hist[("Sales history\n(recentSales + paymentMethodsBySale)")]

    Sale --> Ledger
    Items --> Ledger
    Move --> Ledger
    Ledger --> Dash
    Sale --> Hist
    Pay --> Hist

    style Txn fill:#1e2a4a,stroke:#7c6cff,color:#ffffff
```

**How persistence works.**

- All money columns are `INTEGER` paise; all ids are UUID text; all
  timestamps are ISO-8601 UTC text. Schema version 3 (Drift
  `MigrationStrategy`: `onCreate` creates all tables; `onUpgrade`
  migrates v1→v2 and v2→v3 additively — no table dropped, no row
  deleted).
- The `stock_movements` ledger is the source of truth for inventory.
  It is append-only — never updated or deleted. Each sale writes one
  movement per parent product: `type='sale'`,
  `reference_type='sale'`, `reference_id=<sale id>`, negative
  `quantity_delta_milli`, and `balance_after_milli` (the ledger
  balance after the deduction, so it can be audited line by line).
  There is no `stock_balances` table.
- Variant sales deduct from the **parent product's stock pool** —
  variant stock is not independently tracked (Phase 4). The sale
  item records the variant id and SKU snapshot; the stock movement
  records the parent product id.
- Sale items persist full snapshots (`unitPricePaise`, `rateBps`,
  `taxProfileId`, `hsn`, `taxablePaise`, CGST/SGST/IGST,
  `discountPaise`, `lineTotalPaise`), so a later price or tax-profile
  edit never changes a completed sale or its invoice. The receipt is
  built from those snapshots only.
- The dashboard's inventory value is computed from the same ledger
  (`stockByProduct` × purchase cost), so a completed sale is
  immediately reflected there — once the DEFECT-1 invalidation fires
  (see §3).

**SQLite settings — verified in code** (`lib/core/database/app_database.dart`,
`MigrationStrategy.beforeOpen`, applied per connection):

```dart
await customStatement('PRAGMA foreign_keys = ON');
await customStatement('PRAGMA journal_mode = WAL');
await customStatement('PRAGMA busy_timeout = 5000');
```

- `foreign_keys = ON` — foreign-key constraints are enforced.
- `journal_mode = WAL` — write-ahead logging.
- `busy_timeout = 5000` — set, but **not honoured** by the `sqlite3`
  build in this environment (see §3); contention is retried in Dart.
- **`synchronous` is NOT set by the app** — no `synchronous` pragma
  exists anywhere in `lib/`. SQLite therefore uses its WAL-mode
  default, **NORMAL**. An earlier version of the architecture doc
  claimed `synchronous = FULL`; that was wrong and is corrected in
  `docs/database/DATABASE_DESIGN.md` and in `ARCHITECTURE.md`
  (2026-12-08). Sales are still atomic single transactions and WAL
  replay still applies on the next open; FULL durability across a
  power cut is a hardening item for a later pass, not current
  behaviour.

**Money — integer paise, everywhere.** `Money` (`lib/core/money/money.dart`)
wraps `int paise`; no `double` ever holds money — not in calculation,
not in storage, not in parsing. Arithmetic is integer; rounding is
explicit half-up (`roundHalfUpDiv`: `(n + d ~/ 2) ~/ d`). Percentages
and GST rates are basis points (100 bps = 1%). Quantities are integer
milli-units (1000 = 1 unit), matching `stock_movements`. The only place
a decimal string appears is display formatting, via `intl`
`NumberFormat.currency(locale: 'en_IN', symbol: '₹')`. `round_off_paise`
is always 0 in Phase 3 — no rupee rounding is applied, and tax values
are never altered to force a total.

## 5. Backup & restore flow

```mermaid
flowchart TB
    subgraph Create["Create backup — BackupService.createBackup"]
        C1["PRAGMA wal_checkpoint(TRUNCATE)\non live connection\n(flush WAL into main file)"]
        C2["Copy roventis_retail.db\n+ product_images/ into\n<data>/backups/backup-<timestamp>/"]
        C3["Inspect copied DB\n(product/sale counts, schema)"]
        C4["Write manifest.json\n(appVersion, schemaVersion,\ncounts, timestamp, hasImages)"]
        C1 --> C2 --> C3 --> C4
    end

    subgraph Validate["Validate — BackupService.validateBackup"]
        V1["Read manifest.json\n(+ database file must exist)"]
        V2["Open temp copy via normal\nAppDatabase path"]
        V3["PRAGMA integrity_check\non the temp copy"]
        V4["Schema check: older migrates,\nnewer is refused"]
        V5["Counts in manifest must\nmatch the database"]
        V1 --> V2 --> V3 --> V4 --> V5
    end

    subgraph Restore["Restore — BackupService.restoreBackup"]
        R1["Require overwriteConfirmed\n(never silent)"]
        R2["validateBackup first"]
        R3["Safety copy of current data\n→ <data>/backups/pre-restore-<time>/\n(with its own manifest)"]
        R4["Delete old WAL/-shm/-journal\nsidecars; replace db file\n+ product images"]
        R5["Caller closes live connection\nBEFORE restore; user restarts\nthe app after"]
        R1 --> R2 --> R3 --> R4 --> R5
    end

    Create --> Validate --> Restore
```

**Rules the service enforces (read from
`lib/core/storage/backup_service.dart`).**

- The format is identical on Windows and Linux — same schema, same
  SQLite file, same relative image paths — so a backup made on one OS
  restores on the other. Cross-OS restore itself has **not yet been
  tested** on real machines.
- Create runs a WAL checkpoint on the live connection first, so the
  copied file is complete; the manifest is built from the copied
  files, not the live database, so it describes exactly what was
  stored. A half-written backup is deleted, never left looking valid.
- Validate opens a **temporary copy** through the normal `AppDatabase`
  path: integrity must check out, the schema must end up at the
  current version (older backups run the usual migration; newer ones
  are refused), and the recorded counts must match the database.
  Nothing in the backup folder is modified.
- Restore never overwrites without explicit confirmation and always
  keeps a safety copy of the data it replaces (itself a valid backup
  with a manifest). The live database connection must already be
  closed by the caller — restoring under a live connection would
  corrupt on Windows (the file is locked) and silently diverge on
  Linux (writes would go to the replaced inode). The Settings UI
  closes the app database before restoring and then asks the user to
  restart.
- `BackupService.appVersion` is `0.3.0+1` and `expectedSchemaVersion`
  is `3`, kept in sync with `pubspec.yaml` and
  `AppDatabase.schemaVersion` (tested in `backup_service_test.dart`).

## 6. Cross-platform packaging architecture

```mermaid
flowchart TB
    subgraph Source["One shared source — branch main, HEAD 7e0768b"]
        Lib["apps/retail_app/lib/\n(shared Flutter/Dart)"]
        Pub["pubspec.yaml / pubspec.lock\n(version 0.3.0+1)"]
        WinSrc["apps/retail_app/windows/\n(Win32 runner)"]
        LinSrc["apps/retail_app/linux/\n(GTK 3 runner)"]
    end

    subgraph LinuxBuild["Linux build (on Ubuntu 24.04.5)"]
        FL["flutter build linux --release"]
        AppImg["appimagetool\nAppImage assembly\npackaging/linux/\n(AppRun, .desktop, icon)"]
        AI["ROVENTIS-RETAIL-0.3.0-\nLINUX-x86_64.AppImage\n19,585,528 B · SHA-256 8967dd9d…\nbuilt 2026-12-08 07:40 PST"]
        FL --> AppImg --> AI
    end

    subgraph WinBuild["Windows build (on a real Windows 10/11 machine)"]
        FW["flutter build windows --release"]
        Launcher["C# 5 launcher\ntools/portable-launcher/\n(SHA-256 verify, .runtime/<version>/,\n%LOCALAPPDATA% fallback, mutex)"]
        EXE["ROVENTIS-RETAIL-0.3.0-\nPORTABLE.exe\n(NOT YET BUILT / VERIFIED)"]
        FW --> Launcher --> EXE
    end

    subgraph Data["One data format, both OSes"]
        DBF[("roventis_retail.db\nSQLite, schema v3\nbyte-identical format")]
        Bkp["Backup folders\n(manifest.json + db + images)\nportable across OSes"]
    end

    Lib --> FL
    Lib --> FW
    WinSrc --> FW
    LinSrc --> FL
    AI --> DBF
    EXE --> DBF
    AI --> Bkp
    EXE --> Bkp

    style Source fill:#1e2a4a,stroke:#7c6cff,color:#ffffff
    style LinuxBuild fill:#24304d,stroke:#7c6cff,color:#ffffff
    style WinBuild fill:#24304d,stroke:#7c6cff,color:#ffffff
    style Data fill:#24304d,stroke:#7c6cff,color:#ffffff
```

**Packaging facts.**

- One Flutter codebase, one version (`0.3.0+1`), one database schema
  (v3), native packages per OS. A single native binary that runs on
  both OSes is not the goal and is not possible for Flutter desktop
  apps.
- Linux: `./scripts/build_linux_portable.sh` (format, analyze, tests,
  `flutter build linux --release`, AppImage assembly with
  `appimagetool`, smoke test). The AppImage contains the Flutter
  engine, the app, its assets, and `libsqlite3.so`; system libraries
  (GTK 3, glibc) come from the host. AppImages mount through FUSE;
  this VM has no `/dev/fuse`, so the AppImage was tested extracted
  (`--appimage-extract-and-run`), never via direct FUSE mounting.
- Windows: `scripts/build_portable_windows.ps1` (PowerShell 5.1,
  Windows-only guard) builds the Flutter release and packages the
  self-extracting portable EXE: the C# 5 launcher verifies the
  embedded `payload.zip` against a SHA-256 manifest, extracts the
  Flutter runtime once into a versioned `.runtime/0.3.0/` folder and
  reuses it, keeps business data in `ROVENTIS-RETAIL-DATA/` next to
  the EXE, falls back to `%LOCALAPPDATA%\RoventisRetail` in a
  read-only location, and enforces single-instance with the named
  mutex `Local\RoventisRetailPortable030`. **The Windows EXE has never
  been built, launched, or verified** — no Windows host exists in
  this environment. The launcher was verified as far as Ubuntu
  allows (compiles as C# 5, 25/25 harness tests); the Windows FFI
  single-instance path is implemented but has never executed on
  Windows.
- `scripts/build_release.sh` dispatches to the supported native build
  for the host OS and refuses to fake a Windows build on Linux or
  vice versa. Each artifact must be built and validated on its target
  OS.
- Data directory resolution (`lib/core/storage/data_directory.dart`)
  is the same on both OSes: `ROVENTIS_RETAIL_DATA_DIR` env override
  wins everywhere; then portable layout (executable under
  `.runtime/<version>/` → data in `ROVENTIS-RETAIL-DATA/` next to
  it); then standard mode — Windows keeps the legacy flat
  `<Documents>\roventis_retail.db`, Linux uses
  `$XDG_DATA_HOME/roventis-retail/` (else `~/.local/share/roventis-retail/`)
  with the database at `<base>/database/roventis_retail.db`.
- Single-instance guard (`lib/core/storage/single_instance_guard.dart`)
  holds an OS file lock on `<data>/app.lock` for the process lifetime:
  `flock(LOCK_EX | LOCK_NB)` via `libc.so.6` on Linux, `LockFileEx`
  via `kernel32.dll` on Windows. The lock is held by a raw OS file
  descriptor obtained through `dart:ffi` — deliberately not a
  `RandomAccessFile`, because the Dart GC/AOT compiler closed that
  lock within seconds of startup (verified live three times). The OS
  releases the lock on crash, so a stale lock file can never block a
  later launch. On Windows the guard is a second layer behind the
  launcher mutex; on Linux it is the only guard. Verified live on
  Linux 2026-12-08 and enforced by the build script's smoke test.

## What is NOT in these diagrams (not built)

- Printing / thermal printers (Phase 5) — receipt preview only.
- Refunds / returns (Phase 6) — no refund/cancel/delete UI exists.
- Reports (Phase 7) — route shows an honest "coming in Phase 7" state.
- Auth / RBAC / PINs (Phase 8) — the seeded demo owner has no PIN.
- Sync / backend (Phase 10) — no server, no outbox, no device
  registration.
- Inventory management (Phase 4) — independent variant stock,
  adjustments, suppliers, purchase orders. The `/inventory` route
  shows an honest "coming in Phase 4" state.
