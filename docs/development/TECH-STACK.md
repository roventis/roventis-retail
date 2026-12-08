# Technology Stack — ROVENTIS RETAIL 0.3.0+1

**Version:** 0.3.0+1 · **Date:** 2026-12-08 · **Branch:** `main`
**Source of truth:** `apps/retail_app/pubspec.yaml` (constraints) and
`apps/retail_app/pubspec.lock` (resolved versions). Where the two
differ, both are shown: constraint (resolved). This document lists
only what the codebase actually uses — no cloud services, no backend,
no framework that is not in `pubspec.yaml` or the native runners.

## Runtime

### Flutter 3.35.7

The UI framework for the whole application. Every screen — dashboard,
POS, catalog, sales history, settings — is a Flutter widget tree
running on the desktop embedders (Win32 on Windows, GTK 3 on Linux).
One codebase produces both native packages.

### Dart 3.9.2

The language the entire application is written in: UI, domain
services, and database access. SDK constraint in `pubspec.yaml` is
`^3.9.0` with Flutter `>=3.35.0`; the verified toolchain is Flutter
3.35.7 / Dart 3.9.2.

### flutter_riverpod 2.6.1

State management. Providers own the single database instance
(`databaseProvider`), the cart (`posCartProvider`), and the async
reads the UI watches: `dashboardMetricsProvider` and
`salesHistoryProvider` are cached `FutureProvider`s over Drift
queries. The DEFECT-1 fix (commit `bea74f9`) is a Riverpod
invalidation: after a successful checkout, `PosPage._openPayment`
calls `ref.invalidate(dashboardMetricsProvider)` and
`ref.invalidate(salesHistoryProvider)` so the next visit re-queries
the persisted records.

### go_router 14.8.1

Declarative routing. `lib/app/router.dart` defines a `GoRouter` with
a `ShellRoute` (`AppShell`) and the routes `/dashboard`, `/pos`,
`/onboarding`, `/settings`, `/products` (+ `/new`, `/:id`, `/:id/edit`),
`/categories`, `/brands`, `/tax`, `/barcodes`, `/import-export`,
`/inventory` (honest "coming in Phase 4" state), `/sales`,
`/sales/:id`, `/reports` (honest "coming in Phase 7" state), and
`/more`. There is no auth redirect guard yet (auth/RBAC is Phase 8).

### drift 2.20.0 (resolved 2.31.0)

The ORM over SQLite. `AppDatabase` (Drift) defines all tables
(stores, products, variants, barcodes, tax profiles, stock movements,
sales, sale items, payments, invoice counters, audit log), the DAOs,
and the versioned migrations (schema v3: v1 → v2 → v3, additive only).
Checkout runs inside a single Drift `transaction { }`, so a failed
sale rolls back the sale, items, payments, stock movements, and the
invoice-counter increment together.

### sqlite3 2.9.0 (resolved 2.9.4)

The low-level SQLite binding Drift sits on. Used directly in two
places: `CheckoutService` catches `SqliteException` result codes 5
(`SQLITE_BUSY`) and 6 (`SQLITE_LOCKED`) to retry the whole checkout
transaction at the Dart level, and the database opens its connections
through it. Per-connection pragmas are set in
`AppDatabase.migration.beforeOpen`: `foreign_keys = ON`,
`journal_mode = WAL`, `busy_timeout = 5000`. No `synchronous` pragma
is set (WAL default NORMAL applies).

### sqlite3_flutter_libs 0.5.0 (resolved 0.5.42)

Ships the native SQLite library inside the app on both desktop
platforms, so the app needs no system SQLite installation. It is the
only native plugin in the project; it ships both the Windows and the
Linux binaries.

### path_provider 2.1.0 (resolved 2.1.5)

Resolves platform directories. Used by the data-directory resolver
for the standard-mode documents directory (the Windows legacy flat
database path) and as a fallback when `HOME` is missing on Linux.

### path 1.9.0 (resolved 1.9.1)

Cross-platform path joining and normalisation. Used throughout the
storage layer (`DataDirectory`, `BackupService`, the single-instance
guard) so the same code builds correct paths on Windows (`\`) and
Linux (`/`), including the portable-layout detection.

### intl 0.20.0 (resolved 0.20.3)

Locale-aware formatting. Its only money use is display-only:
`Money.format()` renders integer paise as `₹` amounts with
`NumberFormat.currency(locale: 'en_IN', symbol: '₹')`. No `double`
ever holds money; formatting converts paise to a string and nothing
else.

### uuid 4.0.0 (resolved 4.6.0)

UUID v4 generation. Every id in the database is UUID text — sales,
sale items, payments, stock movements, products, and the per-cart
checkout idempotency key (`PosCart.idempotencyKey`).

### ffi 2.2.0

Dart foreign-function interface. Used by the single-instance guard
(`lib/core/storage/single_instance_guard.dart`) to hold a raw OS file
lock on `<data>/app.lock`: `flock(LOCK_EX | LOCK_NB)` via `libc.so.6`
on Linux, `CreateFileW` / `LockFileEx` via `kernel32.dll` on Windows.
A raw OS descriptor is used deliberately — a `RandomAccessFile` lock
was closed by the Dart GC/AOT compiler within seconds of startup
(verified live three times). Libraries are opened lazily per OS so
opening `libc.so.6` on Windows (or `kernel32.dll` on Linux) cannot
crash startup.

### csv 6.0.0

CSV parsing and generation for the import/export feature
(`lib/core/csv/csv_service.dart`, `features/import_export/`): product
catalog import via the CSV wizard and catalog export. No other CSV
handling exists in the app.

### file_picker 8.3.0 (resolved 8.3.7)

Native open/save file dialogs, used for product-image picking and
import/export file selection. On Linux it needs a dialog helper on
`PATH` (`zenity`, `qarma`, or `kdialog`); if none is present, dialogs
fail with an error instead of opening silently.

## Development dependencies

### flutter_test (Flutter SDK)

The test framework. The suite is 277 tests in a single run (29 test
files under `apps/retail_app/test/`), covering money, GST, discounts,
invoice numbering, checkout transactions and rollbacks, idempotency,
concurrency, migrations, database integrity, backup/restore (9 tests),
the single-instance guard, the data-directory resolver, and widget
tests including the 6 DEFECT-1 dashboard-refresh regression tests.

### flutter_lints 5.0.0

The lint ruleset enforced by `flutter analyze`, which must report
"No issues found" at every phase gate. `analysis_options.yaml` at the
repository root is the configuration.

### drift_dev 2.20.0 (resolved 2.31.0)

Drift's code generator. It generates `app_database.g.dart` (tables,
companions, DAOs) from the Drift table definitions. The generated file
**is** committed, so a fresh clone builds without running codegen
first; regenerate after schema changes with
`dart run build_runner build --delete-conflicting-outputs`.

### build_runner 2.4.13 (resolved 2.15.1)

The code-generation runner that executes `drift_dev` (and any other
generators). Used only at development/build time, never at runtime.

## Native build tooling

### CMake

The native build system for both desktop runners. Flutter's desktop
builds invoke CMake to compile the C++ runner code and link the
Flutter engine. Required on the build machine for both platforms
(Linux: `cmake` package; Windows: via the Visual Studio C++ workload).

### GTK 3.24.41 (Linux runner)

The Linux desktop embedder. `apps/retail_app/linux/runner/` is a GTK 3
+ Flutter application: title "ROVENTIS RETAIL", default window
1280×800, minimum size 1024×640. GTK 3 is a build-time dependency
(`libgtk-3-dev`) and a runtime dependency (`libgtk-3-0`) on the target
machine; the AppImage bundles the Flutter engine and `libsqlite3.so`
but expects GTK 3 and glibc from the host.

### MSVC — Visual Studio 2022 Build Tools (Windows runner)

The Windows desktop toolchain. `apps/retail_app/windows/runner/` is a
Win32 + Flutter application (stock Flutter template): title "ROVENTIS
RETAIL", default window 1280×720, no minimum size set. Building it
requires the "Desktop development with C++" workload (MSVC v143,
Windows 10/11 SDK). The portable EXE itself is assembled by the
PowerShell build script around the Flutter release output and a
dependency-free C# 5 launcher (`tools/portable-launcher/`).

## What is deliberately NOT in the stack

- **No backend, no cloud service, no sync server.** The app is
  offline-first and local-first; all business data lives in the local
  SQLite file. Sync is a Phase 10 design, not built.
- **No payment gateway.** UPI/card tenders are recorded as manually
  confirmed by the cashier; no bank or gateway verification is
  performed.
- **No charting library.** Dashboard charts are custom lightweight
  bar widgets (a deliberate decision to avoid an extra dependency).
- **No printing library.** Receipt preview only; printing is Phase 5.
- **No auth library.** No PIN/password storage yet (Phase 8).
- **No analytics/telemetry SDK.** Telemetry is off by default and no
  analytics package is included.
