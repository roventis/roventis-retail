<div align="center">

<img src="docs/assets/logo-retail/roventis-retail-horizontal-light.png" alt="Roventis Retail" width="520">

# ROVENTIS RETAIL

**RETAIL OPERATIONS. SIMPLIFIED. CONTROLLED. CONNECTED.**

An offline-first, cross-platform desktop POS and retail management
application built with Flutter for reliable retail operations.

[![Version](https://img.shields.io/badge/version-0.5.0%2B1-blue)](CHANGELOG.md)
[![Flutter](https://img.shields.io/badge/Flutter-3.35.7-02569B?logo=flutter)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.9.2-0175C2?logo=dart)](https://dart.dev)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Windows](https://img.shields.io/badge/Windows-10%2F11-0078D6?logo=windows)](docs/platforms/PLATFORM-SUPPORT.md)
[![Linux](https://img.shields.io/badge/Linux-AppImage-FCC624?logo=linux)](docs/platforms/PLATFORM-SUPPORT.md)

[![CI](https://github.com/roventis/roventis-retail/actions/workflows/ci.yml/badge.svg)](https://github.com/roventis/roventis-retail/actions/workflows/ci.yml)

*Built by [Roventis Technologies](https://github.com/roventis) · One shared
Flutter codebase · Native packages for Windows and Linux*

</div>

---

<a id="product-overview"></a>
## ROVENTIS RETAIL — Product Overview

Watch the 60-second product overview — the real application in action: a live
dashboard, POS checkout, GST broken down to the paise, and local backups.

[![Watch the ROVENTIS RETAIL product overview](docs/assets/video/roventis-retail-overview-poster.jpg)](docs/assets/video/roventis-retail-overview.mp4)

- [Watch the video (MP4, 60 s, 1920×1080)](docs/assets/video/roventis-retail-overview.mp4)
- [Download the poster](docs/assets/video/roventis-retail-overview-poster.jpg)
- [English captions (SRT)](docs/assets/video/roventis-retail-overview.srt)
- [Web captions (VTT)](docs/assets/video/roventis-retail-overview.vtt)
- [Full narration transcript](docs/assets/video/roventis-retail-overview-transcript.md)
- [Narration script](docs/assets/video/roventis-retail-overview-narration.md)

The video shows the real v0.3.0+1 application with demo data only. Payments are
recorded and manually confirmed by the cashier — there is no payment gateway.
The Linux package is tested; Windows native verification is pending.

*Audio: narration by Kokoro TTS (voice `af_heart`); the music bed and sound
effects are original synthesized audio created for this video.*

---

## Contents

1. [Overview](#overview)
2. [Product Overview](#product-overview)
3. [Features](#features)
4. [Product Screenshots](#product-screenshots)
5. [Technology Stack](#technology-stack)
6. [Architecture](#architecture)
7. [Database](#database)
8. [Cross-Platform Support](#cross-platform-support)
9. [Installation](#installation)
10. [Development Setup](#development-setup)
11. [Testing](#testing)
12. [Portable Builds](#portable-builds)
13. [Data and Privacy](#data-and-privacy)
14. [Known Limitations](#known-limitations)
15. [Roadmap](#roadmap)
16. [Contributing](#contributing)
17. [License](#license)

---

## Overview

ROVENTIS RETAIL is a desktop point-of-sale and retail management
application for small retail shops. It runs entirely offline on the
shop's own computer: no server, no subscription, no internet required
to sell. Sales, stock, GST, and invoices live in a local SQLite
database on the device.

The current release is **0.5.0+1** (printing, reports, inventory, UPI QR; clean big-company UI) — Phase 3 (atomic POS checkout and
GST billing) plus the cross-platform Windows + Linux unification and
the dashboard live-refresh fix. The Linux AppImage is built and
verified (277/277 tests, packaged-app verification); the Windows
portable EXE is prepared but still needs a real Windows build and
verification — see [Cross-Platform Support](#cross-platform-support).

**What it is:** a serious, offline-first retail operations tool.
**What it is not:** a cloud SaaS product, a payment gateway, or a
complete inventory suite — purchasing, suppliers, and stock
reconciliation belong to Phase 4 (not started).

## Features

### Point of sale

- Real cart with item and bill discounts (fixed/percent, clamped,
  proportional allocation)
- Live GST breakdown — inclusive extraction and exclusive tax, CGST/SGST
  split and IGST
- Barcode and search lookup, category grid with live stock
- Payment dialog: cash, UPI, card, and split tenders, live change-due
- UPI/card tender entry is **manually confirmed by the cashier** — there
  is no payment gateway and no online verification
- Sale completion screen and on-screen receipt preview (preview only;
  no printing until Phase 5)

### Checkout integrity

- **Atomic, idempotent checkout** — one database transaction per sale:
  validate products/variants/tax live, recalculate the bill, validate
  stock and payments, allocate a sequential invoice number
  (`RVT/2026-27/000001`), insert sale + items + payments + stock
  movements + audit, return the persisted sale
- Idempotency key with a database unique constraint — a duplicate
  submission returns the original sale, never a second deduction
- **Money is integer paise only** — no floating-point money anywhere

### Catalog

- Product CRUD, variants, and SKU registry
- Multiple barcodes per product with GS1 check-digit validation
- Categories, brands, HSN/SAC and GST profiles (rates in basis points,
  effective dates in UTC)
- Product images with magic-byte validation and a 5 MB limit

### Sales, dashboard, and data

- Sales history: invoice/customer search, date and payment-method
  filters, sale detail with lines, tax, payments, and stock-ledger
  reference
- Daily dashboard fed by real persisted sales — today's sales, bills,
  discounts, GST collected, cash/UPI/card totals, recent sales — with
  local-day boundaries and honest zero empty states
- Dashboard metrics refresh **immediately** after checkout (DEFECT-1
  fix, commit `bea74f9`); no restart needed
- SQLite persistence with WAL mode and foreign keys
- Backup & restore (Settings): checkpointed database + product images +
  manifest, validation on a temp copy, pre-restore safety copy, restart
  required; a backup made on one OS restores on the other
- Cross-platform data-directory support (`ROVENTIS_RETAIL_DATA_DIR`
  override, portable `.runtime/<version>/` detection, standard platform
  locations)
- Single-instance protection — a second launch shows the already-running
  screen instead of opening a second writable database connection

### What is planned, not built

Independent variant-level inventory, stock adjustments, counts and
reconciliation, reorder management, suppliers, purchase orders, goods
received notes, purchase returns, and inventory valuation are **Phase 4
(not started)**. Receipt printing is Phase 5. Refunds/returns are
Phase 6. Reports are Phase 7. Security/RBAC is Phase 8. See
[ROADMAP.md](ROADMAP.md).

## Product Screenshots

v0.4.0 redesign screenshots (golden renders of the real app, demo data):

| Dashboard v0.4.0 | POS v0.4.0 |
|---|---|
| ![Dashboard v0.4.0](docs/assets/screenshots-v4/dashboard.png) | ![POS v0.4.0](docs/assets/screenshots-v4/pos.png) |

Earlier screenshots are of the real packaged application running with the
demo dataset ("Roventis Demo Store"). No mockups, no real customer data.

| Dashboard — live sales after checkout | POS checkout |
|---|---|
| ![Dashboard](docs/assets/screenshots/01-dashboard.png) | ![POS checkout](docs/assets/screenshots/02-pos-checkout.png) |
| Today's sales ₹183.00, 2 bills, GST ₹8.71 — updated immediately after checkout, no restart. | Cart with live GST breakdown, barcode entry, and Charge. |

| Product catalog | Barcode & GST breakdown |
|---|---|
| ![Product catalog](docs/assets/screenshots/03-product-catalog.png) | ![Barcode and GST](docs/assets/screenshots/04-barcode-gst.png) |
| Products, variants, categories, and brands. | Barcode scan adds the item; taxable value, CGST, and SGST are exact integer-paise figures. |

| Sales history | Receipt preview |
|---|---|
| ![Sales history](docs/assets/screenshots/05-sales-history.png) | ![Receipt preview](docs/assets/screenshots/06-receipt-preview.png) |
| Invoices with search, date, and payment-method filters. | On-screen tax invoice from persisted snapshots. 80mm print + A4 invoice PDF. |

| Backup & restore | Settings |
|---|---|
| ![Backup and restore](docs/assets/screenshots/07-backup-restore.png) | ![Settings](docs/assets/screenshots/08-settings.png) |
| Checkpointed backup with manifest; restore keeps a safety copy. | Store details, appearance, data location, and backup controls. |

| Single-instance protection |
|---|
| ![Single-instance](docs/assets/screenshots/09-single-instance.png) |
| A second launch on the same business data shows the already-running screen. |

## Technology Stack

| Technology | Purpose in this application |
|---|---|
| Flutter 3.35.7 | Cross-platform desktop UI (Windows + Linux from one codebase) |
| Dart 3.9.2 | Application language |
| Riverpod 2.6.1 | State management (cached providers for dashboard, sales history, catalog) |
| GoRouter 14.8.1 | Navigation and deep-linkable routes (`/sales`, `/sales/:id`) |
| Drift 2.20.0 | Type-safe SQLite ORM, schema and migrations |
| SQLite (sqlite3 2.9.0) | Local database — WAL mode, foreign keys, integer-paise money |
| FFI 2.2.0 | Single-instance guard (`flock` on Linux, `CreateFileW`/`LockFileEx` on Windows) |
| CMake / GTK 3 | Linux runner build and native window |
| MSVC / Windows SDK | Windows runner build |
| AppImage / portable EXE | Native packaging per OS |

Full details: [docs/development/TECH-STACK.md](docs/development/TECH-STACK.md).
No cloud services, no backend, no analytics SDK — the app is local-first
by design.

## Architecture

Clean Architecture with a clear presentation / service / repository /
persistence boundary:

- **Presentation:** Flutter widgets + Riverpod providers + GoRouter
- **Services:** `CheckoutService`, GST engine, discount allocation,
  backup service — pure, testable, platform-independent
- **Persistence:** Drift DAOs over SQLite (schema v3), append-only
  stock-movement ledger as the source of truth for stock
- **Platform:** data-directory resolver, single-instance guard (FFI),
  native Windows and Linux runners — startup and packaging only

Diagrams (Mermaid): [docs/architecture/DIAGRAMS.md](docs/architecture/DIAGRAMS.md)
— system context, application architecture, POS checkout sequence,
database persistence and stock-movement flow, backup and restore flow,
cross-platform packaging.

Background: [docs/architecture/ARCHITECTURE.md](docs/architecture/ARCHITECTURE.md),
[docs/phase_3/PHASE_3_ARCHITECTURE.md](docs/phase_3/PHASE_3_ARCHITECTURE.md).

## Database

- **Engine:** SQLite via Drift, schema **v3**
- **Tables:** stores, users, categories, products, variants, barcodes,
  tax profiles, stock ledger, sales, sale items, payments, invoice
  counters, settings, audit log
- **Migrations:** additive v2→v3 migration verified against a genuine
  v2 fixture — no data loss
- **Money:** integer paise everywhere; GST rates in basis points
- **Integrity:** WAL mode, foreign keys enabled, append-only audit log
- **Fixtures:** `apps/retail_app/test/fixtures/` (`v1_demo.db`,
  `v2_demo.db`) — demo data only

Details: [docs/database/DATABASE_DESIGN.md](docs/database/DATABASE_DESIGN.md).

## Cross-Platform Support

| Capability | Linux | Windows |
|---|---|---|
| Shared Flutter source | Implemented | Implemented |
| Native runner | Present | Present |
| Shared business logic | Shared | Shared |
| Database architecture | Shared | Shared |
| Linux AppImage | Built and smoke-tested | N/A |
| Windows portable EXE | N/A | **Not yet verified** |
| Direct AppImage FUSE launch | Not verified on source VM | N/A |
| Backup/restore service | Tested | Not yet verified |
| Cross-OS restoration | Not yet tested | Not yet tested |

- **Linux (verified):** AppImage 19,585,528 bytes, SHA-256
  `8967dd9dbc810adf8ec4e81e4acc39f20384e7aa5e6f7eb5a26d46b95fdb81e4`,
  built 2026-12-08 from source HEAD `bea74f9`. 277/277 tests, packaged-app
  verification, backup + restore, single-instance.
- **Windows (not verified):** the runner, portable launcher, and build
  script are in the repository, but the EXE has never been built,
  launched, or verified on a real Windows machine. The Windows handoff
  is `handoff/final-cross-platform-v0.3.0/WINDOWS-ANTIGRAVITY-HANDOFF.md`.
- **FUSE:** direct AppImage mounting was not verified on the build host
  (no `/dev/fuse`); `--appimage-extract-and-run` is the verified path.

Full matrix: [docs/platforms/PLATFORM-SUPPORT.md](docs/platforms/PLATFORM-SUPPORT.md).

## Installation

### Linux

Download the AppImage from the repository's release assets (GitHub
Releases — binaries are not committed to Git history):

```bash
chmod +x ROVENTIS-RETAIL-0.3.0-LINUX-x86_64.AppImage
./ROVENTIS-RETAIL-0.3.0-LINUX-x86_64.AppImage --appimage-extract-and-run
```

Verify the checksum first:

```bash
sha256sum ROVENTIS-RETAIL-0.3.0-LINUX-x86_64.AppImage
# expect 8967dd9dbc810adf8ec4e81e4acc39f20384e7aa5e6f7eb5a26d46b95fdb81e4
```

Target: Ubuntu 24.04 x86_64 with GTK 3. Usage notes:
`docs/release/linux-appimage-usage.md`.

### Windows

No verified EXE is published yet. Build it from this source on a real
Windows 10/11 machine — see [Portable Builds](#portable-builds) and
`docs/release/windows-portable-build.md`. Do not trust an EXE built by
any other route.

## Development Setup

```bash
git clone https://github.com/roventis/roventis-retail.git
cd roventis-retail/apps/retail_app
flutter pub get
flutter run -d linux     # or -d windows
```

Requirements: Flutter **3.35.7**, Dart **3.9.2**. Linux needs GTK 3 dev
packages, CMake, Ninja, Clang (`docs/platforms/linux.md`). Windows
needs Visual Studio 2022 with "Desktop development with C++"
(`docs/platforms/windows.md`).

## Testing

```bash
cd apps/retail_app
flutter test                 # full suite: 277 tests, single run
flutter test test/dashboard_refresh_test.dart   # DEFECT-1 regression: 6 tests
dart format --set-exit-if-changed lib test
flutter analyze              # must report no issues
```

Test layout: unit tests (money, GST, discounts), database tests (seed,
migration, FK, idempotency), widget tests (dashboard, POS), golden
screenshots. A regression fix must include a regression test that fails
without the fix.

## Portable Builds

```bash
# Linux (this host): builds + packages the AppImage
./scripts/build_linux_portable.sh

# Windows (real Windows 10/11 machine only):
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build_portable_windows.ps1
# -> dist/windows/ROVENTIS-RETAIL-0.3.0-PORTABLE.exe

# Unified entry point (builds for the host OS):
./scripts/build_release.sh
```

The build scripts run format, analyze, and the full test suite before
packaging. Release binaries are delivered through GitHub Releases, never
committed to Git history.

## Data and Privacy

- All business data stays **on the device**. There is no server, no
  sync, and no telemetry by default.
- Data location (Linux): `$XDG_DATA_HOME/roventis-retail/` (fallback
  `~/.local/share/roventis-retail/`); shown in Settings → Data storage.
- Override with the `ROVENTIS_RETAIL_DATA_DIR` environment variable.
- Backups contain the database and product images in the clear — store
  them where only trusted people can read them.
- The app records payment *modes and references* only — never card
  numbers or CVV.
- No hardcoded secrets, no default admin password.

See [SECURITY.md](SECURITY.md) and [SUPPORT.md](SUPPORT.md).

## Known Limitations

- **Windows not verified.** The portable EXE is not built, launched, or
  verified. Do not treat Windows as supported until a real Windows build
  and test run is reported.
- **FUSE mounting not tested** on the build host (no `/dev/fuse`).
- **Cross-OS backup restore not tested** on real machines.
- **Theme is not persisted** across restarts.
- **Printing** — 80mm/A4 PDF via OS print dialog; physical printer unverified.
- **No authentication / RBAC yet** (Phase 8) — do not share a device
  with untrusted users and expect access control.
- **Inventory is basic** — stock is the append-only ledger, variant
  stock is parent-pool only; purchasing, suppliers, and reconciliation
  are Phase 4 (not started).
- GST correctness is a data/configuration matter; validate tax treatment
  with a tax professional. Passing tests are not statutory GST compliance.

## Roadmap

Completed: Phases 1–3, cross-platform unification, dashboard
live-refresh fix. Planned: Phase 4 inventory (not started), Phase 5
printing, Phase 6 refunds/returns, Phase 7 reports, Phase 8 security/
RBAC, Phase 9 Android, Phase 10 sync. Full detail:
[ROADMAP.md](ROADMAP.md). No release dates are promised.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) — environment, branch naming,
commit conventions, formatting, testing requirements, and the
non-negotiable product rules (integer paise, atomic checkout, no silent
data deletion, no card data). Issues and pull requests use the templates
in `.github/`.

## License

MIT License — see [LICENSE](LICENSE). Copyright © 2026 Roventis
Technologies.


## About Roventis Technologies

ROVENTIS RETAIL is built by [Roventis Technologies](https://roventis.dpdns.org), based in Mandya, Karnataka, India. Visit our website to learn more about our retail, e-commerce, and custom software work, or email roventistechnologies@gmail.com.


## Support

For help or questions about ROVENTIS RETAIL, see [SUPPORT.md](SUPPORT.md) or email roventistechnologies@gmail.com. To contribute, please read [CONTRIBUTING.md](CONTRIBUTING.md); security issues should be reported as described in [SECURITY.md](SECURITY.md).
