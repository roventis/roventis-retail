# ROVENTIS RETAIL

Professional retail POS, inventory and business management system by
**Roventis Technologies**. Free and open source. Offline-first, local-first,
synchronisation-ready.

- **Platforms:** Windows 10/11 and Linux desktop (one shared Flutter codebase, native package per OS) + Android later (shared codebase)
- **Language:** Dart · **Framework:** Flutter 3.35
- **Currency:** INR (₹) · **Locale:** English (India)
- **Version:** 0.3.0+1 (Phase 3 — atomic POS checkout & GST billing, plus cross-platform Windows + Linux unification)

## Status

**Phase 3 complete (2026-12-08) — PASSED WITH LIMITATIONS.** See
[`docs/releases/PHASE_3_COMPLETION_REPORT.md`](docs/releases/PHASE_3_COMPLETION_REPORT.md).

What works now: everything from Phases 1–2, plus a functional POS
checkout: real cart with item/bill discounts, integer-paise GST
calculation (inclusive/exclusive, CGST/SGST/IGST), cash/UPI/card and
split tender recording (manually confirmed — no gateway), atomic
idempotent checkout with sequential invoice numbers
(`RVT/2026-27/000001`), transactional stock deduction through the
stock-movement ledger, sale completion screen with on-screen receipt
preview, sales history, and a daily sales dashboard fed by real
persisted sales. Database schema v3 with a verified v2→v3 migration
that preserves all demo data.

What does **not** work yet: inventory/purchases (Phase 4), printing
(Phase 5), refunds/returns (Phase 6), reports (Phase 7),
security/RBAC (Phase 8), Android companion completion (Phase 9), sync
(Phase 10). Those screens show an honest "coming in Phase N" state —
nothing is faked. The Windows build was not run on this Linux host,
and no physical scanner or printer was tested.

**Cross-platform (Windows + Linux) unification — Linux side complete
(2026-12-08).** One codebase, one database schema, native packages per
OS. Linux is built and verified on Ubuntu 24.04.5: AppImage
19,585,528 bytes, SHA-256 `8967dd9dbc810adf8ec4e81e4acc39f20384e7aa5e6f7eb5a26d46b95fdb81e4`
(final Linux build from source HEAD `bea74f9`, 2026-12-08 07:40 PST),
277/277 tests, smoke test passed (see below). The DEFECT-1 dashboard
fix is included (commit `bea74f9`): metrics refresh immediately after
checkout, no restart needed. Backup/restore is implemented in Settings
and works across OSes. The Windows EXE still needs a real Windows
machine to build and verify.
Details: `docs/platforms/cross-platform-architecture.md`.

## Quick start

```bash
cd apps/retail_app
flutter pub get
dart run build_runner build --delete-conflicting-outputs  # Drift codegen
flutter analyze
flutter test
flutter run -d linux    # desktop proxy on Linux
flutter run -d windows  # on a Windows machine
flutter run -d android  # with Android SDK installed
```

## Windows portable release (single EXE)

The portable release is built **on Windows** — it cannot be built
from Linux. On a Windows 10/11 x64 machine with Flutter 3.35.7 and
Visual Studio 2022 Build Tools (Desktop development with C++):

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build_portable_windows.ps1
```

This produces `dist/windows/ROVENTIS-RETAIL-0.3.0-PORTABLE.exe` — one
self-extracting EXE with the Flutter app embedded. Copy it to any
Windows 10/11 computer and run it; business data lives in
`ROVENTIS-RETAIL-DATA/` next to the EXE (or
`%LOCALAPPDATA%\RoventisRetail` when the EXE folder is read-only).
Full build instructions, the verification checklist, and the data
safety rules: `docs/release/windows-portable-build.md`,
`docs/release/windows-portable-usage.md`,
`docs/release/windows-portable-data-safety.md`.

Requirements: Flutter 3.35 stable, Dart 3.9. Windows builds need Visual
Studio 2022 (Desktop development with C++). Android builds need the
Android SDK + JDK 17.

## Linux portable release (AppImage)

The Linux release is built **on Linux**. On Ubuntu 24.04 (or a
compatible distro) with Flutter 3.35.7, clang, ninja, GTK 3 dev
libraries, and `appimagetool` (auto-downloaded by the script if
missing):

```bash
./scripts/build_linux_portable.sh
```

This produces
`dist/releases/0.3.0+1/linux/ROVENTIS-RETAIL-0.3.0-LINUX-x86_64.AppImage`
— one portable file, no installation, no Flutter needed on the target
machine. Launch it with a double-click after `chmod +x`, or from a
terminal. Business data lives in
`$XDG_DATA_HOME/roventis-retail/` (default
`~/.local/share/roventis-retail/`), never inside the AppImage.
Override with `ROVENTIS_RETAIL_DATA_DIR`.

Target-machine requirements: FUSE (to mount the AppImage), GTK 3, and
zenity/qarma/kdialog on `PATH` for the file dialogs. The database file
is identical to the Windows one — back up on one OS and restore on the
other (Settings → Backup & restore; see
`docs/platforms/data-portability.md`). Full build and usage
docs: `docs/release/linux-appimage-build.md`,
`docs/release/linux-appimage-usage.md`.

## Data portability (Windows ↔ Linux)

Same database schema, same SQLite format, same integer-paise money,
relative product-image paths — a backup made on Windows restores on
Linux and vice versa. Validate with `PRAGMA integrity_check` before
restoring, and never overwrite an existing database without explicit
confirmation. See `docs/platforms/data-portability.md`.

## Documentation

- Architecture: `docs/architecture/ARCHITECTURE.md`
- Database design: `docs/database/DATABASE_DESIGN.md`
- Design system: `docs/design/DESIGN_SYSTEM.md`
- Roadmap: `docs/engineering/DEVELOPMENT_ROADMAP.md`
- Environment audit: `docs/engineering/ENVIRONMENT_AUDIT.md`
- Skill inventory: `docs/engineering/SKILL_INVENTORY.md`
- Cross-platform architecture: `docs/platforms/cross-platform-architecture.md`
- Windows: `docs/platforms/windows.md`
- Linux: `docs/platforms/linux.md`
- Data portability (Windows ↔ Linux backup/restore): `docs/platforms/data-portability.md`
- Dependency compatibility: `docs/platforms/dependency-compatibility.md`
- Cross-platform release checklist: `docs/release/cross-platform-release-checklist.md`

## Money

All money is integer paise — never `double`. See
`apps/retail_app/lib/core/money/money.dart`.

## Licence

MIT — see `LICENSE`. No warranty; GST field coverage is not a claim of
legal compliance. Tax settings must be verified by a qualified Indian tax
professional before live use.
