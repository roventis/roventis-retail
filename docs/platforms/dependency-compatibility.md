# Dependency Compatibility — Windows + Linux

**Applies to:** ROVENTIS RETAIL 0.3.0+1, Flutter 3.35.7 / Dart 3.9.2
**Source of truth:** `apps/retail_app/pubspec.yaml` + `pubspec.lock`,
verified against the pub cache (`~/.pub-cache/hosted/pub.dev/<pkg>-<ver>/`)
by reading each package's `flutter.plugin.platforms` section — not from
memory. Full audit: `docs/platforms/phase-a-audit.md` §2.

## Verdict

**No dependency lacks Linux support. No replacement is needed.** The only
plugin with a native library (`sqlite3_flutter_libs`) ships both Windows
and Linux binaries. The only Windows-only package in the tree (`win32`)
is scoped to `file_picker`'s Windows build and is never compiled on
Linux. The only Linux-only package (`xdg_directories`) is scoped to the
Linux build and is already in the tree.

## Direct dependencies (runtime)

| Package | Locked | Windows | Linux | Used by app? | Native libs? | Limitations / notes |
|---|---|---|---|---|---|---|
| `flutter_riverpod` | 2.6.1 | ✓ | ✓ | Yes — state management everywhere | No (pure Dart) | None |
| `go_router` | 14.8.1 | ✓ | ✓ | Yes — navigation | No (pure Dart) | None |
| `drift` | 2.31.0 | ✓ | ✓ | Yes — DB layer | No (pure Dart; SQLite via `sqlite3` FFI) | None |
| `sqlite3` | 2.9.4 | ✓ | ✓ | Yes — via Drift; also imported directly in `checkout_service.dart` | No (Dart FFI bindings; SQLite amalgamation compiled per platform) | None |
| `sqlite3_flutter_libs` | 0.5.42 | ✓ | ✓ | Yes — **the only native plugin registered** in both `windows/flutter/generated_plugin_registrant.cc` and `linux/flutter/generated_plugin_registrant.cc` | Yes — ships `sqlite3.dll` / `libsqlite3.so` | None |
| `path_provider` | 2.1.5 | ✓ | ✓ | Yes — one call site: `DataDirectory.resolve()` | No (delegates to `path_provider_windows` / `path_provider_linux`) | See `docs/platforms/cross-platform-architecture.md` — documents dir is the wrong Linux data home; the plugin itself is fine |
| `path` | 1.9.1 | ✓ | ✓ | Yes — path joins everywhere | No (pure Dart) | `p.Context()` defaults to the host OS style — exactly the correct behaviour |
| `intl` | 0.20.3 | ✓ | ✓ | Yes — currency/date formatting | No (pure Dart) | None |
| `uuid` | 4.6.0 | ✓ | ✓ | Yes — IDs | No (pure Dart) | None |
| `ffi` | 2.2.0 | ✓ | ✓ | Yes — **direct dependency since the cross-platform work**: the single-instance guard (`lib/core/storage/single_instance_guard.dart`) calls `flock` on Linux and `LockFileEx` on Windows through it | No (pure Dart FFI bindings) | Libraries are opened lazily per OS (`libc.so.6` on Linux, `kernel32.dll` on Windows) so the other OS never tries to load them |
| `csv` | 6.0.0 | ✓ | ✓ | Yes — import/export | No (pure Dart) | None |
| `file_picker` | 8.3.7 | ✓ | ✓ | Yes — 3 call sites (products, product form, import/export) | No (Dart plugin) | **Linux runtime dependency:** the Linux implementation shells out to `qarma`, `zenity`, or `kdialog` — one must be on `PATH`. Zenity is pre-installed on stock Ubuntu/GNOME. It cannot be bundled inside the AppImage as a library; see `docs/platforms/linux.md` |

## Removed dependency

| Package | Why removed |
|---|---|
| `shared_preferences` 2.5.5 | Declared but **never imported** in `lib/` or `test/` (Phase A finding). Removed in the cross-platform work; theme persistence is still unpersisted (Phase 8 scope, not this work). Removing it also drops the unused `shared_preferences_windows` / `shared_preferences_linux` platform packages from the build. |

## Dev dependencies

| Package | Notes |
|---|---|
| `flutter_test` (SDK) | Host-side test runner; platform-neutral. |
| `flutter_lints` 5.0.0 | Static analysis only. |
| `drift_dev` 2.31.0 | Code generation (`build_runner`); host-side only. |
| `build_runner` 2.15.1 | Code generation; host-side only. |

No dev dependency affects the shipped application on either OS.

## Transitive packages with platform-specific code

| Package | Locked | Windows | Linux | Role |
|---|---|---|---|---|
| `path_provider_windows` | 2.3.0 | ✓ | n/a | `path_provider` Windows implementation (FFI) |
| `path_provider_linux` | 2.2.1 | n/a | ✓ | `path_provider` Linux implementation; `getApplicationSupportDirectory()` → `$XDG_DATA_HOME/<app-id>` |
| `path_provider_android` / `path_provider_foundation` | 2.3.1 / 2.5.1 | n/a | n/a | Android / iOS+macOS implementations; lockfile-only, never compiled into desktop builds |
| `win32` | 5.15.0 | ✓ (Windows-only) | n/a (not compiled) | Only depended on by `file_picker` (Windows FFI implementation) |
| `xdg_directories` | 1.1.0 | n/a | ✓ (Linux-only) | Transitive via `path_provider_linux`; also directly usable for XDG paths |
| `cross_file` | 0.3.5+2 | ✓ | ✓ | Transitive via `file_picker` (pure Dart) |

Web-only (`web`, `web_socket`, `flutter_web_plugins`) and Android-only
(`jni`, `flutter_plugin_android_lifecycle`) transitive packages are never
compiled into desktop builds. All remaining lockfile packages are pure
Dart with no native code and no OS-specific behaviour; the full list is
in `docs/platforms/phase-a-audit.md` §2.4.

## Version policy

- **Do not upgrade Flutter or replace dependencies without a verified
  reason.** The pinned versions are Flutter 3.35.7 / Dart 3.9.2
  (matching `pubspec.yaml` `>=3.35.0` / SDK `^3.9.0` and the lockfile).
- `flutter pub outdated` reports newer versions for ~40 packages; those
  are informational. The lockfile is respected — newer versions are
  incompatible with the declared constraints and must not be pulled in
  silently.
- Adding a dependency that lacks Windows **or** Linux support breaks the
  one-codebase rule. Check the matrix above (and the pub cache) before
  adding anything with a native plugin.
