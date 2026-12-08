# Windows — ROVENTIS RETAIL 0.3.0+1

**Package:** `ROVENTIS-RETAIL-0.3.0-PORTABLE.exe`
(see the naming note below)
**Build command (on a Windows 10/11 machine):**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build_portable_windows.ps1
```

**Status: NOT VERIFIED.** The Windows executable has never been built,
launched, or tested — no Windows host exists in this environment. The
packaging was prepared and verified as far as Ubuntu allows (see
below). Everything in this document that depends on running Windows is
a requirement for the Windows verification session, not a claim.

## What the Windows build is

The same Flutter application as the Linux build, packaged as a
self-extracting portable EXE. One file, no installation, no admin
rights, no Flutter/Dart needed on the target machine. The launcher is
a dependency-free C# 5 program (`tools/portable-launcher/Launcher.cs`)
that:

- verifies the embedded `payload.zip` against a SHA-256 manifest,
- extracts the Flutter runtime once into a versioned
  `.runtime/0.3.0/` folder next to the EXE and **reuses** it on later
  launches (a 7-Zip SFX was evaluated and rejected because it always
  re-extracts),
- recovers from a corrupt or partial runtime by re-extracting,
- keeps business data in `ROVENTIS-RETAIL-DATA/` next to the EXE
  (`database/`, `product_images/`, `backups/`, `exports/`, `logs/`),
- falls back to `%LOCALAPPDATA%\RoventisRetail` with a one-time notice
  when the EXE sits in a read-only location,
- enforces single-instance with the named mutex
  `Local\RoventisRetailPortable030`,
- exits with codes 0–5 for success and the documented failure modes.

Full details: `docs/release/windows-portable-build.md`,
`docs/release/windows-portable-usage.md`,
`docs/release/windows-portable-data-safety.md`,
`tools/portable-launcher/README.md`.

## Data location

Standard (installed/extracted) mode keeps the Phase 1–3 legacy flat
database path `<Documents>\roventis_retail.db` for backward
compatibility. Portable mode (EXE next to `.runtime/`) and the
`ROVENTIS_RETAIL_DATA_DIR` override use
`<base>\database\roventis_retail.db`. The database format is identical
to Linux — see `docs/platforms/data-portability.md`.

## What was verified on Ubuntu (and what was not)

**Verified:**

- Launcher compiles as C# 5 under .NET SDK 8.0.428 with 0 warnings;
  25/25 functional harness tests pass (extraction, SHA-256 verify,
  runtime reuse/recovery, single-instance mutex behaviour simulated,
  read-only fallback logic, exit codes).
- `build_portable_windows.ps1` parses clean under PowerShell 7.7.0;
  its OS guard fails fast on Linux.
- Docs, manifest, and script are mutually consistent.

**Not verified (requires a real Windows 10/11 machine):**

- `flutter build windows --release` with Flutter 3.35.7 / Dart 3.9.2
  and Visual Studio 2022 Build Tools (Desktop development with C++
  workload, MSVC, Windows 10/11 SDK, CMake, .NET Framework 4.7.2+).
- Compiling the launcher with the real `csc.exe` and embedding the
  payload.
- Launching the EXE, first-run extraction, second-launch runtime
  reuse, update to a new version (new `.runtime/<version>/` folder,
  data preserved).
- Read-only-location fallback on a real read-only folder.
- Second machine / second Windows user.
- SmartScreen / antivirus behaviour.
- Long paths, paths with spaces or Unicode characters.
- The in-app single-instance guard's Windows FFI path
  (`CreateFileW`/`LockFileEx` in
  `lib/core/storage/single_instance_guard.dart`) — implemented but
  never executed on Windows; it is a second layer behind the launcher
  mutex.
- Physical barcode scanner / thermal printer (printing is not
  implemented — receipt preview only, Phase 5).

## Windows verification checklist (for the Windows session)

1. Confirm the repository: branch `main`, HEAD
   `58c01d39b571676c495fee6b6a28e0e0a3b78806` or later, working tree
   clean; commits `2551140` and `58c01d3` present.
2. `flutter doctor -v`, `flutter --version` (3.35.7), `dart --version`
   (3.9.2). Do not silently build with a different SDK — report a
   mismatch instead.
3. Run `scripts\build_portable_windows.ps1` from the repository root.
   It runs format, analysis, tests, the Flutter build, payload
   staging, launcher compile, checksums, and docs copying.
4. Launch the EXE: confirm first-run extraction, the dashboard with
   demo data (12 products, inventory value ₹85,642.00), and that
   `ROVENTIS-RETAIL-DATA\database\roventis_retail.db` is created.
5. Close and relaunch: confirm runtime reuse (no re-extraction) and
   that data persists.
6. Launch a second copy while the first runs: confirm the
   already-running behaviour (launcher mutex and/or the in-app screen).
7. Run a full POS sale (cash + split cash/UPI) and confirm the invoice
   number, GST split, and dashboard update.
8. Copy `ROVENTIS-RETAIL-DATA` to the Linux machine and restore it
   there (see `docs/platforms/data-portability.md`) — and vice versa.
9. Record the EXE size and SHA-256, and report PASSED / FAILED /
   NOT TESTED per item. Do not claim verification for items not run.

## Naming / layout note

The cross-platform brief suggests the release name
`ROVENTIS-RETAIL-0.3.0-WINDOWS-x64-PORTABLE.exe` under
`dist/releases/0.3.0+1/windows/`. The preserved build script produces
`ROVENTIS-RETAIL-0.3.0-PORTABLE.exe` under `dist/windows/` (with the
raw Flutter release preserved under
`dist/windows/internal/flutter-windows-release-0.3.0/`). Phase H
requires the script to be preserved unchanged, so the script was **not**
renamed to match the suggestion — the release layout is documented in
`docs/release/cross-platform-release-checklist.md`, and the Windows
verification session should report the actual produced filename. If
the name is aligned later, it must be a deliberate change to the
script with its docs updated together, not a silent rename.

## Runner note

The Windows runner (`windows/runner/`) is the stock Flutter template:
title "ROVENTIS RETAIL", default 1280×720, **no minimum window size
set** (Linux sets 1024×640). The app is responsive down to 1024×640;
adding a Windows minimum size is a small runner-only change for a
later pass, not part of this work.
