# Linux AppImage — Build

**Package:** `ROVENTIS-RETAIL-0.3.0-LINUX-x86_64.AppImage`
**Version:** ROVENTIS RETAIL 0.3.0+1 · Flutter 3.35.7 / Dart 3.9.2
**Build host:** Ubuntu 24.04.5 LTS x86_64 (the only host verified so
far — see "Untested" below)

## Build it

From the repository root, on a Linux machine:

```bash
./scripts/build_linux_portable.sh
```

Options:

- `--skip-tests` — skip the test suite (format + analysis still run).
  Only for iterating on packaging; release builds run the full suite.
- `--output-dir <dir>` — put the release tree somewhere else
  (default `dist/releases/0.3.0+1/`).

The script refuses to run on a non-Linux host, and it refuses to
pretend Linux can build the Windows EXE — see
`scripts/build_release.sh` for the host-OS dispatch used by the
unified release flow.

## What the script does, in order

1. **Prerequisites** — checks for `flutter`, `dart`, `cmake`, `ninja`,
   `pkg-config` with GTK 3, `xvfb-run`, `sqlite3`, and `appimagetool`
   (auto-downloaded into `build/tools/` and extracted if missing).
   Flutter is found on `PATH`, else at `~/flutter/bin`.
2. **Version check** — reads the version from `pubspec.yaml`
   (`0.3.0+1`) and warns if the Windows launcher's embedded version
   disagrees.
3. **Quality gates** — `dart format --set-exit-if-changed`,
   `flutter analyze`, `flutter test` (full suite; 262 tests at the
   time of writing). Any failure stops the build.
4. **Flutter build** — `flutter build linux --release` (54 MB bundle).
5. **Bundle validation** — checks the executable, `libapp.so`,
   `libflutter_linux_gtk.so`, `libsqlite3.so`, and `data/` assets are
   present.
6. **AppDir assembly** — from `packaging/linux/`:
   - `AppRun` (launches the bundled `roventis_retail` binary),
   - `roventis-retail.desktop` (name, categories `Office;Finance;`),
   - `roventis-retail.png` (256×256 icon derived from the Windows
     `app_icon.ico`),
   - the Flutter bundle under `usr/`.
   Then `chmod -R a+rX` on the AppDir — appimagetool refuses to package
   files other users cannot read (this failed a build once: the icon
   and its directories had mode `0660`/`2770` from the checkout).
7. **Packaging** — `appimagetool` (continuous build) produces the
   AppImage; the script writes `SHA256SUMS.txt` and copies the shared
   release metadata (`RELEASE_NOTES.md`, `CHANGELOG.md`,
   `LICENSES.md`, `RELEASE_MANIFEST.txt`, `BUILD_ENVIRONMENT.md`)
   into `dist/releases/0.3.0+1/`.
8. **Smoke test** — launches the AppImage under Xvfb with a fresh
   home, waits up to 60 s for the database to be **seeded** (12 demo
   products — file existence alone is not readiness: SQLite creates
   the file before migrations finish), then runs the single-instance
   lock gate: while the app runs, `dart test/helpers/lock_probe.dart
   <data dir>` must exit 2 (`LOCKED`). The build fails if the probe
   can acquire the lock. The app is then killed and the seeded
   database re-checked.

## Output

```
dist/releases/0.3.0+1/
├── RELEASE_NOTES.md
├── CHANGELOG.md
├── LICENSES.md
├── RELEASE_MANIFEST.txt
├── BUILD_ENVIRONMENT.md
└── linux/
    ├── ROVENTIS-RETAIL-0.3.0-LINUX-x86_64.AppImage   (19 MB)
    └── SHA256SUMS.txt
```

Final verified build (this host, 2026-12-08 06:50 PST, source HEAD
`8da7615`): 19,585,528 B,
SHA-256
`03bf16b1026975d731522b82ef8893bcfb388e83c73b601a471ca74d41135f45` —
see `SHA256SUMS.txt` in the release folder and the cross-platform
final report.

## Build-host prerequisites (Ubuntu 24.04)

```bash
sudo apt-get install -y clang cmake ninja-build pkg-config \
  libgtk-3-dev liblzma-dev zenity imagemagick fuse3 sqlite3
```

- `clang`/`ninja`/`libgtk-3-dev` — Flutter Linux embedder build.
- `zenity` — needed at **runtime** by `file_picker` dialogs, and by
  the smoke-test screenshots (`import` comes from `imagemagick`).
- `fuse3` — mounting AppImages. **This VM has no `/dev/fuse`**
  (the kernel module is absent), so AppImages here are tested
  **extracted** (`--appimage-extract` + `squashfs-root/AppRun`) —
  same payload, same AppRun. Mounting through FUSE is untested on
  this host; verify it on a machine with FUSE before claiming it.
- `sqlite3` CLI — the smoke test's readiness check.
- `/tmp` on this VM is a 512 MB tmpfs: run Flutter with
  `TMPDIR="$HOME/tmp-flutter"` and run builds sequentially.

## Troubleshooting (all hit during development)

| Symptom | Cause / fix |
|---|---|
| `Missing required tool: flutter` | `flutter` not on `PATH` and not at `~/flutter/bin`. Export it before running the script. |
| appimagetool permission warnings (mode `2770`/`0660`) | AppDir files must be world-readable. The script now runs `chmod -R a+rX` before packaging. |
| Smoke test: "database was not created within 30s" with a 20 KB DB and a `-journal` file left behind | Readiness was file existence — the check killed the app mid-migration. Readiness is now the seeded product count (12), polled up to 60 s. |
| Smoke test: "demo product count: ?" | The `sqlite3` readiness query ran while the DB was locked by the app's WAL checkpoint. The query now retries via the poll loop. |
| Build exits 2 right after "Smoke test: launching…" with no ERROR line | The lock-gate probe exits **2** when the lock is held (its success code); under `set -e` a bare non-zero exit aborted the script before the code was read. Fixed 2026-12-08: the probe call is now `… || PROBE_CODE=$?`. If you see a bare exit 2 again, check this first. |
| `flutter pub get` reports "40 packages have newer versions incompatible with dependency constraints" | Informational — the lockfile is respected. Do not upgrade to clear it. |

## Untested

- AppImage mounting through FUSE (no `/dev/fuse` on this host).
- Any Linux distribution other than Ubuntu 24.04.5, other desktop
  environments, Wayland sessions beyond the GTK default path.
- Double-click launch from a file manager (terminal/AppRun launch
  verified).
- Launch from a path containing spaces or Unicode characters at the
  AppImage level.
