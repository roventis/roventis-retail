# Cross-Platform Architecture — ROVENTIS RETAIL 0.3.0+1

**Principle:** one Flutter source codebase, one product identity, one
shared UI and business logic, one database schema — with native packages
per OS. A single native binary that runs on both operating systems is
**not** the goal and is not possible for Flutter desktop apps; the goal
is one shared software product with a native Windows package and a
native Linux package built from the same source HEAD.

## One codebase

- Repository: `~/workspace/roventis-retail`, branch `main`.
- App: `apps/retail_app/` — Flutter 3.35.7 / Dart 3.9.2, Clean
  Architecture + Riverpod + GoRouter + Drift/SQLite.
- Version: `0.3.0+1` (`pubspec.yaml`), one version for both packages.
- Phase A audit found **one** Windows-only assumption in shared code
  (the standard-mode data directory — fixed, see below), **zero**
  hardcoded Windows paths, **zero** `Platform.isWindows` / `isLinux`
  branches in `lib/` at audit time. The guard added since then branches
  on OS only to pick the OS locking API (see §3) — it contains no
  business logic.

## Shared modules (never forked)

These 16 modules are identical on Windows and Linux. Native platform
folders contain only startup, window integration, launcher, and
packaging code — no business logic lives there.

1. Product catalog
2. Product variants and attributes
3. Barcode registry
4. Categories and brands
5. HSN/SAC and GST configuration
6. POS checkout
7. Cart management
8. Discounts
9. GST calculation engine (integer paise, half-up)
10. Sales and invoices
11. Payments and split tender
12. Receipt preview
13. Dashboard
14. Database and migrations (schema v3)
15. Settings
16. Backup and restoration (see `docs/platforms/data-portability.md`)

## Data directory

Implemented in `lib/core/storage/data_directory.dart`. Resolution order
is the same on both OSes:

1. **`ROVENTIS_RETAIL_DATA_DIR` environment override** — wins
   everywhere, absolute or relative (relative resolves against the
   working directory).
2. **Portable layout** — if the executable sits under
   `.runtime/<version>/`, data lives next to it in
   `ROVENTIS-RETAIL-DATA/` (`database/`, `product_images/`,
   `backups/`, `exports/`, `logs/`). This is the Windows portable
   layout; the same detection works for POSIX paths.
3. **Standard mode** — this is the one place the OS matters:
   - **Windows:** the documents directory, keeping the Phase 1–3
     legacy flat database path `<documents>/roventis_retail.db`
     (backward compatible — existing installs are not redirected).
   - **Linux:** `$XDG_DATA_HOME/roventis-retail/` when `XDG_DATA_HOME`
     is absolute, else `~/.local/share/roventis-retail/`. Relative or
     empty `XDG_DATA_HOME` is ignored; missing `HOME` falls back to
     the documents directory. The database is
     `<base>/database/roventis_retail.db` — never inside the AppImage
     mount (which is read-only) or a temporary extraction directory.

The app works from the home directory, Downloads, external USB storage,
read-only installation locations, and paths containing spaces or
Unicode characters. `isLikelySyncedFolder` warns in Settings → Data
storage when the data directory sits under a cloud-synced folder
(Dropbox, OneDrive, Google Drive, Nextcloud, Syncthing, pCloud, MEGA,
Box Sync, iCloud Drive) — SQLite locking is unreliable there.

Money is stored as integer paise, IDs are UUID text, timestamps are UTC
— no OS-specific data representation. A database file is byte-identical
in format on Windows and Linux; see
`docs/platforms/data-portability.md`.

## Single-instance guard

`lib/core/storage/single_instance_guard.dart` holds an OS file lock on
`<data>/app.lock` for the lifetime of the process: `flock(LOCK_EX |
LOCK_NB)` on Linux, `LockFileEx` on Windows. A second instance that
cannot take the lock shows an "already running" screen instead of
opening the database.

**Why raw FFI, not `RandomAccessFile.lock()`:** a Dart file object is
closed by the garbage collector when it becomes unreachable, and the
AOT compiler eliminates stores to fields that are never read again. A
`RandomAccessFile`-based guard therefore stopped holding the lock within
seconds of startup — verified live three times (top-level static,
root-widget field, parked `main()` frame all failed the same way): a
second instance could then open the same database. A raw OS file
descriptor obtained through `dart:ffi` has no Dart finalizer — nothing
can close it except an explicit close or process exit, so the lock
survives regardless of what the compiler does with Dart references. The
OS releases the lock automatically if the app crashes, so a stale lock
file can never block a later launch.

Details:

- Libraries are opened lazily per OS (`libc.so.6` on Linux,
  `kernel32.dll` on Windows); eager top-level opens would crash the
  other OS.
- POSIX `open` is variadic; the binding uses a fixed 3-argument FFI
  signature (`O_RDWR | O_CREAT`, mode `0644`). Errno 11
  (`EWOULDBLOCK`) / 13 (`EACCES`) mean contention → return null;
  other failures throw `StateError` and startup continues without a
  guard (the database layer surfaces the real error).
- Windows `CreateFileW` uses share mode 0, so a second instance fails
  at open; a sharing/lock violation is mapped to null (already
  running), other failures throw.
- The Windows FFI path is implemented but **has not been executed on
  Windows yet** — it is a second layer behind the portable launcher's
  single-instance mutex (verified: 25/25 launcher tests). On Linux
  (AppImage, direct binary) it is the only guard.
- Verified live on Linux (2026-12-08): the app process holds the
  `app.lock` fd for its whole lifetime, a cross-process probe reports
  LOCKED (exit 2) while it runs and ACQUIRED (exit 0) after it exits,
  and a second instance shows the "already running" screen.
  The build script's smoke test enforces this on every Linux build
  (the build fails if the probe does not report LOCKED while the app
  runs).

## Desktop runners (window integration only)

| | Windows (`windows/runner/`) | Linux (`linux/runner/`) |
|---|---|---|
| Title | `ROVENTIS RETAIL` | `ROVENTIS RETAIL` (header bar + window) |
| Default size | 1280×720 | 1280×800 |
| Minimum size | Not set (stock template) | 1024×640 (`gtk_widget_set_size_request`) |
| Framework | Win32 + Flutter | GTK 3 + Flutter |

No Dart window-manager code; each runner owns its window. The minimum
size asymmetry (Linux has one, Windows does not) is a known cosmetic
gap — the app itself is responsive down to 1024×640 and was verified
at 1280×800, 1366×768, and 1920×1080 on Linux.

## What is intentionally platform-specific

| Component | OS | Why it is separate |
|---|---|---|
| `tools/portable-launcher/` (C# 5 launcher) | Windows | Self-extracting portable EXE: SHA-256 runtime verify/reuse, versioned `.runtime/`, `%LOCALAPPDATA%` fallback, single-instance mutex. Preserved unchanged (Phase H). |
| `scripts/build_portable_windows.ps1` | Windows | PowerShell 5.1 build; refuses non-Windows. Preserved unchanged. |
| `packaging/linux/` (AppRun, `.desktop`, icon) + `scripts/build_linux_portable.sh` | Linux | AppImage assembly; `appimagetool` + `linuxdeploy` tooling. |
| `scripts/build_release.sh` | Both (dispatch) | Detects the host OS and invokes only the supported native build; refuses to fake a Windows build on Linux or vice versa. |

Each artifact **must be built and validated on its target OS**. Linux
cannot produce a genuine Windows executable; Windows cannot produce a
verified Linux release. Any script that pretends otherwise is a bug.

## Dependency compatibility

See `docs/platforms/dependency-compatibility.md`. Summary: no
dependency lacks Linux support; the only native plugin
(`sqlite3_flutter_libs`) ships both binaries; `ffi` is a direct
dependency for the single-instance guard; `file_picker` on Linux needs
zenity/qarma/kdialog on `PATH`.

## Known limitations

- **Windows build/launch has never been verified** — no Windows host
  exists in this environment. The Windows EXE must be built and tested
  on a real Windows 10/11 machine; see
  `docs/platforms/windows.md` for the checklist.
- **No physical barcode scanner or thermal printer has been tested**
  on either OS. Scanner support is keyboard-wedge only (verified in
  code, simulated input); printing does not exist — receipt preview
  only (Phase 5 scope).
- **Backup/restore:** see `docs/platforms/data-portability.md` for the
  current status — the file format is portable, but the in-app
  backup/restore feature status is stated there, not assumed here.
- AppImage mounting requires FUSE on the target machine; this VM has
  no `/dev/fuse`, so AppImages here are tested extracted. See
  `docs/platforms/linux.md`.
- The default Linux window (1280×800) is taller than a 1366×768
  screen; the window is resizable and the content is not clipped
  horizontally, but the first open on a 768-tall display needs a
  resize or maximise for the full dashboard height.
