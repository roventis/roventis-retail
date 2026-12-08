# Cross-Platform Release Checklist — ROVENTIS RETAIL 0.3.0+1

One codebase, one version, native packages per OS. Each artifact must
be built and validated **on its target OS** — Linux cannot produce a
genuine Windows executable and Windows cannot produce a verified Linux
release. This checklist is the gate for calling 0.3.0+1 a
cross-platform release.

## Release layout

```
dist/releases/0.3.0+1/
├── RELEASE_NOTES.md
├── CHANGELOG.md
├── LICENSES.md
├── RELEASE_MANIFEST.txt
├── BUILD_ENVIRONMENT.md
├── linux/
│   ├── ROVENTIS-RETAIL-0.3.0-LINUX-x86_64.AppImage
│   └── SHA256SUMS.txt
└── windows/
    ├── ROVENTIS-RETAIL-0.3.0-PORTABLE.exe
    └── SHA256SUMS.txt
```

**Naming note:** the brief suggests
`ROVENTIS-RETAIL-0.3.0-WINDOWS-x64-PORTABLE.exe` under
`dist/releases/0.3.0+1/windows/`. The preserved Windows build script
produces `ROVENTIS-RETAIL-0.3.0-PORTABLE.exe` under `dist/windows/`.
Phase H requires the script unchanged, so the script was not renamed;
the Windows verification session should report the actual produced
filename, and any rename must be a deliberate script change with its
docs updated together. The Linux name matches the brief exactly.

## Shared gates (both OSes, same source HEAD)

- [ ] HEAD is the release commit; working tree clean except the
      release output itself; no uncommitted source changes.
- [ ] Version `0.3.0+1` in `pubspec.yaml` matches the launcher's
      embedded version and both packages' displayed version.
- [ ] `dart format --set-exit-if-changed` clean.
- [ ] `flutter analyze` — no issues.
- [ ] Full test suite passes (262 tests at the time of writing,
      including the 9 data-directory and 3 single-instance-guard
      tests).
- [ ] Phase 3 functionality intact (POS checkout, GST, sales history,
      dashboard) — verified by the test suite and the smoke tests.
- [ ] No Phase 4 work included.

## Linux gate (Ubuntu 24.04.5, Flutter 3.35.7)

Build: `./scripts/build_linux_portable.sh` (see
`docs/release/linux-appimage-build.md`).

- [ ] AppImage produced: `ROVENTIS-RETAIL-0.3.0-LINUX-x86_64.AppImage`,
      ~19 MB; SHA-256 recorded in `linux/SHA256SUMS.txt` and in the
      final report.
- [ ] Smoke test passed: extracted AppImage launched under Xvfb,
      database created and seeded (12 products), single-instance lock
      held while running (probe LOCKED), persistence across relaunch.
- [ ] Dashboard screenshots at 1280×800, 1366×768, 1920×1080 reviewed
      — no clipping.
- [ ] Second-instance "already running" screen verified.
- [ ] Data location confirmed as `~/.local/share/roventis-retail/`
      (or `$XDG_DATA_HOME`), never inside the AppImage mount.
- [ ] `RELEASE_MANIFEST.txt` and `BUILD_ENVIRONMENT.md` present in the
      release folder.

Known Linux limits (do not claim otherwise): AppImage mounting through
FUSE untested on this host (no `/dev/fuse` — extracted payload tested
instead); only Ubuntu 24.04.5 tested; no physical scanner/printer
tested; file dialogs need zenity/qarma/kdialog on the target machine.

## Windows gate (real Windows 10/11 machine — NOT verified yet)

Build: `powershell -NoProfile -ExecutionPolicy Bypass -File
scripts\build_portable_windows.ps1` (see
`docs/release/windows-portable-build.md` and
`docs/platforms/windows.md`).

- [ ] Flutter 3.35.7 / Dart 3.9.2 confirmed (`flutter doctor -v`);
      mismatch stops the build, it is not silently worked around.
- [ ] Visual Studio 2022 Build Tools (Desktop development with C++),
      MSVC, Windows 10/11 SDK, CMake, .NET Framework 4.7.2+.
- [ ] Build script completes: format, analysis, tests, Flutter
      build, payload staging, launcher compile, checksums.
- [ ] EXE launches: first-run extraction, dashboard with demo data
      (12 products, inventory value ₹85,642.00),
      `ROVENTIS-RETAIL-DATA\database\roventis_retail.db` created.
- [ ] Second launch reuses the runtime (no re-extraction); data
      persists across relaunch.
- [ ] Second copy while the first runs shows the already-running
      behaviour (launcher mutex and/or in-app screen).
- [ ] Full POS sale (cash + split cash/UPI): invoice number, GST
      split, dashboard update.
- [ ] EXE size and SHA-256 recorded.
- [ ] SmartScreen / antivirus behaviour noted.
- [ ] Read-only-location fallback verified on a real read-only folder.

## Cross-platform gate

- [ ] Windows backup restores on Linux and Linux backup restores on
      Windows (same schema, `integrity_check ok`, images and sales
      history preserved) — see
      `docs/platforms/data-portability.md`.
- [ ] Both packages display version 0.3.0+1 and the same demo data.

## Release sign-off

- [ ] Final report written with PASSED / FAILED / NOT TESTED / BLOCKED
      per item, exact build commands, test counts, and the Windows
      items still outstanding.
- [ ] The report does **not** claim both OSes are fully verified if
      only Linux was tested.
- [ ] Phase 4 has not started.
