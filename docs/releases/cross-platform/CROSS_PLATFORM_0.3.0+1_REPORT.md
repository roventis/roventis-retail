# Cross-Platform Release Report — ROVENTIS RETAIL 0.3.0+1

**Date:** 2026-12-08
**Version:** 0.3.0+1 (Phase 3 + cross-platform Windows + Linux unification)
**HEAD before:** `58c01d39b571676c495fee6b6a28e0e0a3b78806`
**HEAD after:** the docs commit (5 logical commits — see `git log`).
**Branch:** `main` · **Remote:** none configured — nothing pushed.

## Verdict

**Linux side: COMPLETE. Windows side: NOT VERIFIED — do not ship the
Windows EXE as verified.** One codebase, one database schema, native
packages per OS. The Linux AppImage is built, smoke-tested and
checksummed; backup/restore works across OSes by construction and is
unit-tested, but cross-OS restore has not run on a real Windows host
yet. Phase 4 has not started.

| Area | Verdict |
|---|---|
| Linux AppImage build + launch + persistence | PASSED |
| Full test suite (271/271) + analyze + format | PASSED |
| Single-instance guard (Linux, live) | PASSED |
| Backup / restore (service + UI + tests) | PASSED |
| Windows portable implementation preserved | PASSED (git diff empty) |
| Windows EXE build / launch / verification | NOT TESTED — no Windows host |
| AppImage FUSE mounting | NOT TESTED — this VM has no `/dev/fuse` |
| Physical scanner / printer | NOT TESTED — printing not implemented |
| Other Linux distros / desktops / Wayland | NOT TESTED |
| Cross-OS backup restore (real Windows ↔ Linux) | NOT TESTED |

## What changed

Five logical commits (no history rewrite, no remote push):

1. `refactor(platform): cross-platform data directory` — XDG Linux
   default (`$XDG_DATA_HOME/roventis-retail/`, else
   `~/.local/share/roventis-retail/`), legacy flat Windows DB path
   preserved, portable/env subdirectory layout, synced-folder warning,
   `ffi` added as a direct dependency, unused `shared_preferences`
   removed. 9 new data-directory tests.
2. `feat(platform): FFI single-instance guard + already-running screen`
   — raw-OS-descriptor lock (`flock` on Linux, `LockFileEx` on
   Windows) after a `RandomAccessFile` guard was proven not to hold in
   AOT; Windows `GetLastError` 32/33 mapped to "already running".
   3 guard tests + cross-process lock probe helper.
3. `feat(linux): AppImage packaging + release scripts` — Linux
   runner (title, 1280×800 default, 1024×640 minimum), AppDir/
   `AppRun`/desktop/icon, `scripts/build_linux_portable.sh` (format →
   analyze → test → build → package → checksums → Xvfb smoke test with
   lock gate), `scripts/build_release.sh` (host-OS dispatch, refuses
   to fake a Windows build).
4. `feat(backup): validated backup/restore with safety copy` — service
   + Settings UI + 9 tests (see below).
5. `docs(cross-platform): platform docs, release docs, README, report`
   — `docs/platforms/` (audit, architecture, windows, linux,
   data-portability, dependency-compatibility),
   `docs/release/linux-appimage-build.md`,
   `docs/release/linux-appimage-usage.md`,
   `docs/release/cross-platform-release-checklist.md`, README status,
   correction of a false `synchronous = FULL` claim in two docs,
   this report, verification screenshots.

Files changed (excluding build output, which is git-ignored):
`README.md`, `apps/retail_app/lib/core/database/app_database.dart`
(1 line: mode-aware database path),
`apps/retail_app/lib/core/storage/data_directory.dart`,
`apps/retail_app/lib/core/storage/single_instance_guard.dart` (new),
`apps/retail_app/lib/core/storage/backup_service.dart` (new),
`apps/retail_app/lib/features/settings/settings_page.dart`,
`apps/retail_app/lib/main.dart`,
`apps/retail_app/linux/runner/my_application.cc`,
`apps/retail_app/pubspec.yaml`, `apps/retail_app/pubspec.lock`,
`apps/retail_app/test/data_directory_test.dart`,
`apps/retail_app/test/single_instance_guard_test.dart` (new),
`apps/retail_app/test/backup_service_test.dart` (new),
`apps/retail_app/test/helpers/lock_probe.dart` (new),
`docs/database/DATABASE_DESIGN.md`,
`docs/platforms/` (new), `docs/release/linux-appimage-build.md`,
`docs/release/linux-appimage-usage.md`,
`docs/release/cross-platform-release-checklist.md`,
`docs/release/windows-portable-data-safety.md`,
`packaging/linux/` (new), `scripts/build_linux_portable.sh` (new),
`scripts/build_release.sh` (new).

The `handoff/v0.3.0/` source package (ZIP + bundle, delivered
2026-12-08) was deliberately left uncommitted — it is a delivery
artifact, not source.

## Dependency matrix (summary)

Full matrix: `docs/platforms/dependency-compatibility.md`. No
dependency lacks Linux support. Changes in this release:

- `ffi ^2.2.0` — **added, direct** (single-instance guard).
- `shared_preferences` — **removed** (declared but unused).
- `sqlite3_flutter_libs` — only native plugin; ships Windows and
  Linux binaries.
- `file_picker` — Linux shells out to zenity/qarma/kdialog (zenity
  required on the target machine for file dialogs).
- Backup/restore added **no new dependency** (`dart:io`,
  `dart:convert`, `package:path`).

## Database compatibility

- Schema v3, identical on both OSes; same migration history
  (v1 → v2 → v3, additive). WAL mode, `foreign_keys = ON`,
  `busy_timeout = 5000`. `synchronous` is **not** set — SQLite uses
  its WAL-mode default (NORMAL); two docs previously claimed
  `synchronous = FULL` and were corrected in this release.
- Standard-mode Windows keeps the legacy flat path
  `<data>/roventis_retail.db`; portable/env/Linux use
  `<data>/database/roventis_retail.db`. The mode-aware
  `ResolvedDataDirectory.databaseFile()` applies the rule.
- A backup is one folder (`manifest.json` + checkpointed
  `roventis_retail.db` + `product_images/`); the format is
  byte-identical on both OSes by construction. Cross-OS restore has
  not run on a real Windows host yet — see NOT TESTED above.

## Linux build — verified output

Build host: Ubuntu 24.04.5 LTS x86_64, Flutter 3.35.7 / Dart 3.9.2,
kernel `7.0.0-44-generic`. Build command:

```bash
./scripts/build_linux_portable.sh
```

Final build (2026-12-08 05:16 PST, log `/tmp/linux-build-final3.log`):

- `dart format`: 82 files, 0 changed.
- `flutter analyze`: **No issues found.**
- Full test suite: **271/271 passed** (262 baseline + 9 backup/restore).
- `flutter build linux --release`: ~54 MB bundle.
- AppImage: **19,585,528 bytes**,
  SHA-256
  `03bf16b1026975d731522b82ef8893bcfb388e83c73b601a471ca74d41135f45`.
- Release layout: `dist/releases/0.3.0+1/` (shared metadata +
  `linux/ROVENTIS-RETAIL-0.3.0-LINUX-x86_64.AppImage` +
  `linux/SHA256SUMS.txt`). The `windows/` folder is absent until a
  Windows build runs; the manifest records it as not built here and
  names the file the Windows script actually produces
  (`ROVENTIS-RETAIL-0.3.0-PORTABLE.exe`).
- Smoke test **PASSED**: extracted AppImage launched under Xvfb,
  database created and seeded (12 products, `integrity_check ok`),
  single-instance lock held while the app ran (probe returned
  `LOCKED`, exit 2).
- A build-script bug found during this work (the lock probe's exit 2
  aborted the script under `set -e` before its code was read) was
  fixed and the full build re-run to verify.

Launch / persistence (manual, same host):

- Extracted-AppImage launch, dashboard at 1280×800 / 1366×768 /
  1920×1080 — screenshots in `screenshots/` next to this report.
  At 1366×768 the default 1280×800 window is taller than the screen;
  it is resizable.
- Second instance shows the "already running" screen; after the first
  exits, the probe returns `ACQUIRED` and the DB still reports 12
  products, `integrity_check ok`.
- Relaunch persistence verified: counts unchanged.

## Backup / restore — implemented and tested

Settings → Backup & restore. `lib/core/storage/backup_service.dart`,
9/9 tests in `test/backup_service_test.dart` (run 2026-12-08):

- Create: WAL checkpoint, then database + images copied into a
  timestamped folder with a manifest (app version, schema, UTC time,
  product/sale counts). A half-written backup is deleted, never left
  looking valid.
- Validate: manifest must parse, database must be present, a
  temporary copy is opened through the normal database path —
  `integrity_check` must pass, schema must end at the current
  version, manifest counts must match. Corrupt and manifest-less
  backups are refused.
- Newer-schema backups are refused from the manifest (Drift does not
  reject a newer schema on open — its upgrade path would silently
  stamp the current version — so the service checks first). Older
  backups migrate on open, as usual.
- Restore: explicit confirmation required (service refuses without
  it), safety copy of the current data kept in
  `backups/pre-restore-<time>/` with its own manifest (restorable
  like any backup), WAL sidecars removed, restart required — the
  database connection is closed before the files are replaced.

## Windows status — NOT VERIFIED

No Windows host exists in this environment; nothing below was run.

- Portable launcher, build script and Windows runner are
  **unchanged** (`git diff` empty on `tools/portable-launcher/`,
  `scripts/build_portable_windows.ps1`, `apps/retail_app/windows/`).
  The launcher was verified on Ubuntu only (C# 5 compile, 25/25
  functional harness, PowerShell parse clean).
- The Windows FFI guard path (including the new `GetLastError`
  32/33 mapping) is **implemented but never executed** — it is a
  second layer behind the launcher mutex. `dart analyze` checks the
  FFI signatures; execution needs Windows.
- Windows EXE name/layout discrepancy, resolved in documentation:
  the brief suggests
  `ROVENTIS-RETAIL-0.3.0-WINDOWS-x64-PORTABLE.exe` under
  `dist/releases/0.3.0+1/windows/`; the preserved script produces
  `ROVENTIS-RETAIL-0.3.0-PORTABLE.exe` under `dist/windows/`. The
  release manifest now names the script's real output. Renaming
  must be a deliberate script change with its docs updated together.

Remaining Windows work (full list in
`docs/release/cross-platform-release-checklist.md` and
`docs/platforms/windows.md`): build with Flutter 3.35.7 + VS2022
Build Tools, first-run extraction, runtime reuse, persistence,
second-instance behaviour, a full POS sale (cash + split cash/UPI),
EXE size + SHA-256, SmartScreen/antivirus behaviour, read-only
fallback, cross-OS backup restore in both directions.

Windows build command (on a real Windows 10/11 machine):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build_portable_windows.ps1
```

## Limitations (unchanged from Phase 3, plus new ones)

- Held bills not built; variant stock is parent-pool only.
- No printing implementation; no physical scanner/printer tested.
- No auth/RBAC until Phase 8; theme not persisted; selected-products
  export not implemented.
- Goldens render dates in the ambient timezone.
- Linux runner defaults to 1280×800 with a 1024×640 minimum; the
  Windows runner defaults to 1280×720 with no minimum set.
- `synchronous = FULL` is **not** set (see Database compatibility);
  full durability across a power cut is a hardening item, not current
  behaviour.
- The Windows FFI guard path and the cross-OS restore path are
  implemented but unexecuted.
- AppImage FUSE mounting untested on this host (no `/dev/fuse`);
  extracted payload tested instead.

## Phase 4

Not started. It must not start until the Windows portable
verification above is reported and the user explicitly authorizes it.
