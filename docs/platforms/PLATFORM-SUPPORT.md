# Platform Support — ROVENTIS RETAIL 0.3.0+1

**Version:** 0.3.0+1 · **Date:** 2026-12-08 · **Branch:** `main`
**Source HEAD:** `7e0768b` (fix commit `bea74f9`)

One shared Flutter codebase, one product, one database schema — with a
native package per OS. A single native binary that runs on both
operating systems is not the goal and is not possible for Flutter
desktop apps.

## Support matrix

| Capability | Linux | Windows |
|---|---|---|
| Shared Flutter source | Implemented | Implemented |
| Native runner | Present | Present |
| Shared business logic | Shared | Shared |
| Database architecture | Shared | Shared |
| Linux AppImage | Built and smoke-tested | N/A |
| Windows portable EXE | N/A | Not yet verified (real Windows host needed) |
| Direct AppImage FUSE launch | Not verified on source VM (no `/dev/fuse`) | N/A |
| Backup/restore service | Tested (Linux) | Not yet verified |
| Cross-OS restoration | Not yet tested | Not yet tested |

## What each status means

- **Shared Flutter source — Implemented / Implemented.** The whole
  application (`apps/retail_app/lib/`) is one codebase. The Phase A
  audit found one Windows-only assumption in shared code (the
  standard-mode data directory — fixed); there are zero hardcoded
  Windows paths and zero `Platform.isWindows` / `isLinux` branches in
  `lib/` except the single-instance guard, which branches on OS only
  to pick the OS locking API and contains no business logic.
- **Native runner — Present / Present.** `apps/retail_app/windows/runner/`
  (Win32 + Flutter, 1280×720, no minimum size set) and
  `apps/retail_app/linux/runner/` (GTK 3 + Flutter, 1280×800, minimum
  1024×640). Each runner owns only startup and window integration.
- **Shared business logic — Shared / Shared.** Catalog, variants,
  barcodes, categories/brands, HSN & GST configuration, POS checkout,
  cart, discounts, GST engine, sales/invoices, payments, receipt
  preview, dashboard, database/migrations, settings, backup/restore —
  identical on both OSes (16 shared modules; see
  `docs/platforms/cross-platform-architecture.md`).
- **Database architecture — Shared / Shared.** One Drift schema (v3),
  one SQLite file format. Money is integer paise, ids are UUID text,
  timestamps are UTC — no OS-specific data representation.
- **Linux AppImage — Built and smoke-tested.** `ROVENTIS-RETAIL-0.3.0-LINUX-x86_64.AppImage`,
  19,585,528 bytes, SHA-256
  `8967dd9dbc810adf8ec4e81e4acc39f20384e7aa5e6f7eb5a26d46b95fdb81e4`,
  built 2026-12-08 07:40 PST from source HEAD `bea74f9` on Ubuntu
  24.04.5 LTS (Flutter 3.35.7 / Dart 3.9.2, GTK 3.24.41). Verified:
  extracted-AppImage launch, database creation + seeding (12 products,
  `integrity_check` ok), persistence across relaunch, single-instance
  lock, dashboard at 1280×800 / 1366×768 / 1920×1080, full test suite
  277/277, POS sales, GST reference values, backup + restore end to
  end.
- **Windows portable EXE — Not yet verified.** The package is
  `ROVENTIS-RETAIL-0.3.0-PORTABLE.exe`, produced by
  `scripts/build_portable_windows.ps1` on a Windows 10/11 machine.
  **It has never been built, launched, or tested** — no Windows host
  exists in this environment. See "The Windows build gap" below.
- **Direct AppImage FUSE launch — Not verified on source VM.**
  AppImages mount through FUSE; this VM has no `/dev/fuse`, so the
  AppImage was tested extracted (`--appimage-extract-and-run`) and
  via the extracted AppDir — same files, same AppRun — never via
  direct FUSE mounting or double-click launch from a file manager.
  On a normal Linux desktop, double-click the AppImage; if FUSE is
  missing there too, run it with `--appimage-extract-and-run`.
- **Backup/restore service — Tested (Linux) / Not yet verified.**
  On Linux: 9/9 `backup_service_test.dart` tests pass; backup creation
  and restore were verified end to end live (manifest generation,
  invalid-backup rejection, restore confirmation, pre-restore safety
  copy, database replacement, restart dialog, restored-state relaunch,
  post-restore `integrity_check` ok). On Windows the service code is
  the same shared code, but it has never been executed on Windows.
- **Cross-OS restoration — Not yet tested / Not yet tested.** The
  backup format is identical on both OSes by design (same schema,
  same SQLite file, same relative image paths), so a backup made on
  one OS is *expected* to restore on the other — but neither direction
  has been tested on real machines. Do not claim it works until both
  directions are verified (see §11 of
  `handoff/final-cross-platform-v0.3.0/WINDOWS-ANTIGRAVITY-HANDOFF.md`).

## The Windows build gap — disclosed plainly

Windows is the one platform in this release that has **no verified
build**. What exists:

- The complete shared application (same code as the verified Linux
  build).
- The Windows runner (`windows/runner/`, stock Flutter template).
- The portable launcher (`tools/portable-launcher/Launcher.cs`, C# 5):
  verified as far as Ubuntu allows — compiles with 0 warnings under
  .NET SDK 8, 25/25 functional harness tests pass (extraction, SHA-256
  verify, runtime reuse/recovery, single-instance mutex behaviour
  simulated, read-only fallback logic, exit codes).
- The build script (`scripts/build_portable_windows.ps1`): parses
  clean under PowerShell 7.7.0; its OS guard fails fast on Linux.
- Docs, manifest, and script are mutually consistent.

What does **not** exist yet (requires a real Windows 10/11 machine):

- `flutter build windows --release` with Flutter 3.35.7 / Dart 3.9.2
  and Visual Studio 2022 Build Tools.
- Compiling the launcher with the real `csc.exe` and embedding the
  payload.
- Launching the EXE, first-run extraction, second-launch runtime
  reuse, update to a new version.
- The in-app single-instance guard's Windows FFI path
  (`CreateFileW` / `LockFileEx`) — implemented, never executed on
  Windows; it is a second layer behind the launcher mutex.
- POS, GST, dashboard live-refresh, persistence, backup/restore, and
  cross-OS restore on Windows.

**Do not label Windows as verified, do not describe the Windows EXE
as built, and do not use Wine as proof of Windows compatibility.**
The Windows verification checklist is in
`docs/platforms/windows.md`; the step-by-step build instructions are
in `handoff/final-cross-platform-v0.3.0/WINDOWS-ANTIGRAVITY-HANDOFF.md`.

## Linux target and requirements

- **Validated target:** Ubuntu 24.04.5 LTS, x86_64, GTK 3. Other
  distributions, desktop environments, and Wayland sessions beyond
  the GTK default path are not tested — do not claim universal Linux
  compatibility.
- **Runtime requirements:** FUSE (for mounting; see above), GTK 3
  runtime library, and a file-dialog helper for `file_picker`
  (`zenity`, `qarma`, or `kdialog` on `PATH`; zenity ships by default
  on Ubuntu/GNOME). 64-bit x86_64 only; no ARM builds are produced.
- **Window behaviour:** title "ROVENTIS RETAIL", default 1280×800,
  minimum 1024×640. On a 1366×768 display the default window is
  taller than the screen — maximise or resize once for the full
  dashboard height.

## Known limitations (both platforms)

- No physical barcode scanner or thermal printer has been tested on
  either OS. Scanner support is keyboard-wedge only (verified in code
  and with simulated input); printing does not exist — receipt preview
  only (Phase 5 scope).
- Theme is not persisted across restarts (known Phase 3 limitation).
- The Windows runner has no minimum window size set (Linux sets
  1024×640); the app itself is responsive down to 1024×640.
- The default Linux window (1280×800) is taller than a 1366×768
  screen (see above).
