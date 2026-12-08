# Linux — ROVENTIS RETAIL 0.3.0+1

**Package:** `ROVENTIS-RETAIL-0.3.0-LINUX-x86_64.AppImage` (19 MB)
**Built and tested on:** Ubuntu 24.04.5 LTS x86_64, Flutter 3.35.7 /
Dart 3.9.2, GTK 3.24.41
**Build command:** `./scripts/build_linux_portable.sh`
(see `docs/release/linux-appimage-build.md` for the full procedure)

## What the Linux build is

The same Flutter application as the Windows build, packaged as a
portable AppImage: one file, no installation, no Flutter/Dart needed on
the target machine. Double-click after `chmod +x`, or run from a
terminal. The AppImage contains the Flutter engine, the app, its
assets, and `libsqlite3.so`; system libraries (GTK 3, glibc) come from
the host, as AppImage convention requires.

## Data location

Default persistent data location (never inside the AppImage mount,
which is read-only):

```
$XDG_DATA_HOME/roventis-retail/      (e.g. ~/.local/share/roventis-retail/)
├── database/roventis_retail.db      (+ -wal / -shm sidecars while running)
├── product_images/<product-id>/<file>
├── backups/
├── exports/
└── logs/
```

Override with `ROVENTIS_RETAIL_DATA_DIR`. A warning appears in
Settings → Data storage when the data directory is on a cloud-synced
folder (SQLite locking is unreliable there). The database format is
identical to Windows — see `docs/platforms/data-portability.md`.

## Runtime requirements on the target machine

- **FUSE** — AppImages mount through FUSE (`fuse3` / `libfuse2`
  depending on the AppImage runtime). Most desktop distributions ship
  it; if mounting fails with a FUSE error, install the distribution's
  FUSE package. The AppImage can also be run extracted
  (`./ROVENTIS-RETAIL-0.3.0-LINUX-x86_64.AppImage --appimage-extract`
  then `squashfs-root/AppRun`) — that is how it is tested on hosts
  without `/dev/fuse`, including this VM.
- **GTK 3** — required by the Flutter Linux embedder
  (`libgtk-3-dev` at build time; the `libgtk-3-0` runtime library on
  the target). Present by default on Ubuntu/GNOME desktops.
- **A file-dialog helper for `file_picker`** — `zenity`, `qarma`, or
  `kdialog` must be on `PATH` for the app's open/save dialogs (product
  images, import/export). Zenity ships by default on Ubuntu/GNOME. If
  none is present, file dialogs fail with an error instead of opening
  silently — no data is lost; install zenity and try again.
- **64-bit x86_64 Linux.** ARM builds are not produced.

## Single-instance guard

On Linux the in-app guard (`lib/core/storage/single_instance_guard.dart`)
is the **only** single-instance protection — there is no launcher mutex
as on Windows. It holds an `flock(LOCK_EX | LOCK_NB)` on
`<data>/app.lock` via a raw OS file descriptor obtained through
`dart:ffi` (see `docs/platforms/cross-platform-architecture.md` for why
a Dart `RandomAccessFile` lock does not work in AOT builds). A second
instance shows an "already running" screen instead of opening the
database. The OS releases the lock on crash, so a stale lock file can
never block a later launch. Verified live 2026-12-08 (lock fd held for
the whole process lifetime; cross-process probe LOCKED while running,
ACQUIRED after exit; second instance shows the screen). The build
script's smoke test enforces this on every build.

## Window behaviour

- Title "ROVENTIS RETAIL", default 1280×800, minimum 1024×640.
- Verified at 1280×800, 1366×768, and 1920×1080 — same layout as
  Windows, no clipping. On a 1366×768 display the default window is
  taller than the screen; maximise or resize once for the full
  dashboard height.
- Full-screen, dialogs, tables, keyboard navigation, tooltips, and
  context menus work as on Windows (same Flutter code).

## Hardware

- **Barcode scanners:** standard USB HID keyboard-wedge scanners work
  through the normal keyboard path (rapid-input handling, Enter/Tab
  suffix, unknown-barcode handling). Verified in code and with
  simulated input; **no physical scanner has been tested on Linux.**
- **Printing:** not implemented — receipt preview only (Phase 5).
  Do not claim thermal-printer support.
- **File/image handling:** image pick (via zenity dialog), validation
  by magic bytes, storage under `<data>/product_images/` with relative
  paths in the database — same as Windows.

## Tested / not tested

**Tested on this host (Ubuntu 24.04.5):**

- `flutter build linux --release` (54 MB bundle), AppImage packaging
  (19,585,528 bytes, SHA-256
  `8967dd9dbc810adf8ec4e81e4acc39f20384e7aa5e6f7eb5a26d46b95fdb81e4`,
  built 2026-12-08 07:40 PST from source HEAD `bea74f9`), extracted-AppImage launch under Xvfb,
  database creation + seeding (12 products, `integrity_check ok`),
  persistence across relaunch, single-instance lock (see above),
  dashboard screenshots at 1280×800 / 1366×768 / 1920×1080, full test
  suite 277/277 (271 + 6 DEFECT-1 dashboard regression tests).

**Not tested:**

- Mounting the AppImage through FUSE (this VM has no `/dev/fuse`;
  extracted payload tested instead — same files, same AppRun).
- Any distribution other than Ubuntu 24.04.5 (Fedora, Debian, Arch,
  Linux Mint, etc.), other desktop environments (KDE, XFCE), or
  Wayland sessions beyond the GTK default path.
- Double-click launch from a file manager (launch verified from the
  terminal and via AppRun; the `.desktop` entry is included in the
  AppImage for menu integration).
- Physical scanner / printer.
- Launch from a path containing spaces or Unicode characters at the
  AppImage level (the app's data paths handle them; the AppImage
  mount path itself is untested with such names).
