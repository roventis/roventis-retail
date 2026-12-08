# Phase A — Cross-Platform Audit: ROVENTIS RETAIL v0.3.0 (Windows + Linux)

**Audit date:** 2026-12-08
**Auditor:** Phase A (read-only; no repo file was modified except this report)
**Scope:** repository state, dependency compatibility, Windows-specific
assumptions in shared code, `linux/` runner status, usage of file-picker /
path-provider / SQLite / image / printing code, recommendations for Phases B–D.

**Headline verdict:** the codebase is already effectively cross-platform.
There is **one** shared-code assumption to fix in Phase C (the standard-mode
data directory), **zero** hardcoded Windows paths, **zero** `Platform.isWindows`
branches, and **no dependency that lacks Linux support**. The Linux runner
exists and is the stock Flutter template. The work ahead is: Linux data-dir
semantics, Linux packaging (AppImage), desktop metadata, and tests — not a
rewrite.

---

## 1. Repository state

| Item | Value |
|---|---|
| Repository root | `~/workspace/roventis-retail` |
| Branch | `main` |
| HEAD | `58c01d39b571676c495fee6b6a28e0e0a3b78806` |
| HEAD commit | `feat(portable): add Windows portable packaging (launcher, build script, docs)`, 2026-12-08 03:43:07 -0800 |
| Expected HEAD | `58c01d39b571676c495fee6b6a28e0e0a3b78806` — **matches, no discrepancy** |
| Working tree | Clean except untracked `handoff/` (the v0.3.0 source-handoff delivery folder, not source) |
| Flutter (this host) | 3.35.7 stable (framework revision `adc9010625`, 2025-10-21), Dart 3.9.2 |
| App version | `0.3.0+1` (`apps/retail_app/pubspec.yaml`) |
| Dart files in `lib/` | 53 |
| Test files | 25 (`*_test.dart`) |
| No remote configured | Nothing pushed; GitHub `@roventis` not authorized for this repo |

Recent history (`git log --oneline -8`):

```text
58c01d3 feat(portable): add Windows portable packaging (launcher, build script, docs)
2551140 feat(portable): support portable data directory in the app
5c2c643 docs(phase-3): record commit hash e9a1db1 in the Phase 3 report
e9a1db1 feat(phase-3): implement atomic POS checkout and GST billing
5afa63e docs(phase-2): record commit hash 9d6103c in the Phase 2 report
9d6103c feat(phase-2): implement product catalog and barcode management
787e1b6 feat(phase-2): schema v2 migration + catalog domain services
3f44cb6 chore(phase-2): stage 1 checkpoint — v1 migration fixture, v1 DDL dump, version 0.2.0
```

---

## 2. Dependency compatibility matrix

Method: read `pubspec.yaml` + `pubspec.lock`, then confirmed platform
support in the pub cache (`~/.pub-cache/hosted/pub.dev/<pkg>-<ver>/`) by
reading each package's `pubspec.yaml` `flutter.plugin.platforms` section
and its `lib/` / `linux/` / `windows/` contents. Nothing below is guessed
from memory.

### 2.1 Direct dependencies (runtime)

| Package | Locked | Windows | Linux | Used by app? | Native libs? | Limitations / notes | Replacement needed? |
|---|---|---|---|---|---|---|---|
| `flutter_riverpod` | 2.6.1 | ✓ | ✓ | Yes — state mgmt everywhere (`lib/main.dart`, all feature pages) | No (pure Dart) | None | No |
| `go_router` | 14.8.1 | ✓ | ✓ | Yes — navigation (`lib/app/router.dart`, onboarding, dashboard) | No (pure Dart) | None | No |
| `drift` | 2.31.0 | ✓ | ✓ | Yes — DB layer (`lib/core/database/app_database.dart`, all services) | No (pure Dart; talks to SQLite via `sqlite3` FFI) | None | No |
| `sqlite3` | 2.9.4 | ✓ | ✓ | Yes — via Drift; also imported directly in `lib/features/checkout/checkout_service.dart` | No (Dart FFI bindings; ships the SQLite amalgamation source, compiled per platform) | None | No |
| `sqlite3_flutter_libs` | 0.5.42 | ✓ | ✓ | Yes — **the only native plugin registered** in both `windows/flutter/generated_plugin_registrant.cc` and `linux/flutter/generated_plugin_registrant.cc` (`Sqlite3FlutterLibsPlugin`) | Yes — builds/ships `sqlite3.dll` / `libsqlite3.so` for the target | None. Its `linux/` and `windows/` dirs are both present in the pub cache. | No |
| `path_provider` | 2.1.5 | ✓ | ✓ | Yes — exactly **one** call site: `DataDirectory.resolve()` → `getApplicationDocumentsDirectory()` (`lib/core/storage/data_directory.dart:100`) | No (Dart plugin; delegates to `path_provider_windows` / `path_provider_linux`) | See finding A-1: the *documents* directory is the wrong Linux data home. The plugin itself is fine. | No |
| `path` | 1.9.1 | ✓ | ✓ | Yes — path joins everywhere (`data_directory.dart`, `image_service.dart`) | No (pure Dart) | None — `p.Context()` defaults to the host OS style, which is exactly the correct behaviour. | No |
| `intl` | 0.20.3 | ✓ | ✓ | Yes — currency/date formatting (`sale_format.dart`, product pages, receipt preview) | No (pure Dart) | None | No |
| `uuid` | 4.6.0 | ✓ | ✓ | Yes — IDs (`cart.dart`, `checkout_service.dart`, catalog services, DB seed) | No (pure Dart) | None | No |
| `shared_preferences` | 2.5.5 | ✓ | ✓ | **No — declared but never imported in `lib/` or `test/`** | No (Dart plugin; `shared_preferences_windows` / `shared_preferences_linux` exist) | Dead dependency. Harmless, but it pulls two platform packages for nothing. Phase B cleanup candidate: remove it (or start using it for theme persistence, which is currently unpersisted). | No (remove, don't replace) |
| `csv` | 6.0.0 | ✓ | ✓ | Yes — import/export (`lib/features/import_export/import_export_page.dart`) | No (pure Dart) | None | No |
| `file_picker` | 8.3.7 | ✓ | ✓ | Yes — 3 call sites: `lib/features/products/products_page.dart:190` (`saveFile`), `lib/features/products/product_form_page.dart:370` (`pickFiles`), `lib/features/import_export/import_export_page.dart:77,193,311` (`pickFiles`/`saveFile`) | No (Dart plugin; `dartPluginClass: FilePickerWindows` / `FilePickerLinux`) | **Linux runtime dependency:** the Linux implementation shells out to an external dialog tool — `qarma`, `zenity`, or `kdialog` (checked in `lib/src/linux/`). If none is on `PATH`, file dialogs fail. Zenity is pre-installed on stock Ubuntu/GNOME. The AppImage (Phase G) must document this or declare the dependency; it cannot be bundled as a library. Windows impl uses `win32` FFI (native file dialog, no extra dependency). | No |

### 2.2 Dev dependencies

| Package | Locked | Notes |
|---|---|---|
| `flutter_test` (SDK) | — | Host-side test runner; platform-neutral. |
| `flutter_lints` | 5.0.0 | Static analysis only. |
| `drift_dev` | 2.31.0 | Code generation (`build_runner`); host-side only. |
| `build_runner` | 2.15.1 | Code generation; host-side only. |

No dev dependency affects the shipped application on either OS.

### 2.3 Transitive packages with platform-specific code

| Package | Locked | Windows | Linux | Role | Notes |
|---|---|---|---|---|---|
| `path_provider_windows` | 2.3.0 | ✓ (dartPluginClass, FFI) | n/a (not compiled) | `path_provider` Windows impl | Uses `dart:ffi` directly, no `win32` dep. |
| `path_provider_linux` | 2.2.1 | n/a | ✓ (dartPluginClass) | `path_provider` Linux impl | Pure Dart + FFI; uses `xdg_directories`. `getApplicationSupportDirectory()` → `$XDG_DATA_HOME/<app-id>` (creates it); `getApplicationDocumentsDirectory()` → XDG `DOCUMENTS` user dir (`~/Documents`). This distinction is the Phase C fix. |
| `path_provider_android` / `path_provider_foundation` | 2.3.1 / 2.5.1 | n/a | n/a | Android / iOS+macOS impls | Present in the lockfile only; never compiled into desktop builds. |
| `path_provider_platform_interface` | 2.1.2 | ✓ | ✓ | Dart interface | Pure Dart. |
| `shared_preferences_windows` | 2.4.1 | ✓ | n/a | Only pulled in because `shared_preferences` is declared | Unused (see 2.1). |
| `shared_preferences_linux` | 2.4.1 | n/a | ✓ | Same | Unused (see 2.1). |
| `shared_preferences_android` / `_foundation` / `_web` / `_platform_interface` | — | n/a | n/a | Other-OS impls / interface | Never compiled into desktop builds. |
| `flutter_plugin_android_lifecycle` | 2.0.34 | n/a | n/a | Android-only | Never compiled into desktop builds. |
| `win32` | 5.15.0 | ✓ (Windows-only package) | n/a (not compiled) | **Only** depended on by `file_picker` (its Windows FFI impl) — verified by scanning all pubspecs in the cache | Harmless on Linux: it is only linked into Windows builds. |
| `ffi` | 2.2.0 | ✓ | ✓ | Dart FFI bindings used by `sqlite3`, `path_provider_*`, `file_picker` (Windows) | Pure Dart package; no platform limitation. |
| `xdg_directories` | 1.1.0 | n/a | ✓ (Linux-only) | Transitive via `path_provider_linux`; also directly usable by Phase C for XDG paths | Pure Dart. Already in the lockfile — Phase C can import it with no new dependency. |
| `cross_file` | 0.3.5+2 | ✓ | ✓ | Transitive via `file_picker` | Pure Dart. |
| `web`, `web_socket`, `web_socket_channel`, `flutter_web_plugins` | — | n/a | n/a | Web-only transitive deps | Never compiled into desktop builds. |
| `jni`, `jni_flutter`, `jni_util` | — | n/a | n/a | Android-only transitive deps | Never compiled into desktop builds. |

### 2.4 Remaining transitive packages — pure Dart, all platforms

The following lockfile packages contain no native code, no platform
channels, and no OS-specific behaviour; they build identically on Windows
and Linux. Listed here so every lockfile entry is accounted for:

`_fe_analyzer_shared`, `analyzer`, `args`, `async`, `boolean_selector`,
`build`, `build_config`, `build_daemon`, `built_collection`, `built_value`,
`characters`, `charcode`, `checked_yaml`, `cli_util`, `clock`, `collection`,
`convert`, `crypto`, `dart_style`, `fake_async`, `file`, `fixnum`, `glob`,
`graphs`, `http_multi_server`, `http_parser`, `io`, `json_annotation`,
`leak_tracker`, `leak_tracker_flutter_testing`, `leak_tracker_testing`,
`lints`, `logging`, `matcher`, `material_color_utilities`, `meta`, `mime`,
`package_config`, `platform`, `plugin_platform_interface`, `pool`,
`pub_semver`, `pubspec_parse`, `recase`, `riverpod`, `shelf`,
`shelf_web_socket`, `source_gen`, `source_span`, `sqlparser`, `stack_trace`,
`state_notifier`, `stream_channel`, `stream_transform`, `string_scanner`,
`term_glyph`, `test_api`, `typed_data`, `vector_math`, `vm_service`,
`watcher`, `yaml`.

### 2.5 Matrix verdict

- **No dependency lacks Linux support. No replacement is needed.**
- The only plugin with a native library (`sqlite3_flutter_libs`) ships
  both Windows and Linux binaries.
- The only Windows-only package in the tree (`win32`) is scoped to the
  Windows build by `file_picker` and is never compiled on Linux.
- The only Linux-only package in the tree (`xdg_directories`) is scoped
  to the Linux build by `path_provider_linux` and is already available
  for Phase C to use directly.
- One dead dependency (`shared_preferences`) should be removed in Phase B.

---

## 3. Windows-specific assumptions in shared code

Searched `lib/` and `test/` for: `Platform.isWindows` / `isLinux` /
`isMacOS`, drive letters (`C:\`), backslash literals, `%VAR%` env vars,
`getApplicationDocumentsDirectory` / `getApplicationSupportDirectory` /
`getDownloadsDirectory` / `getTemporaryDirectory`, hardcoded `/home/`,
`AppData`, `Documents`, `XDG`, and Windows-only APIs.

### Finding A-1 — THE one real assumption (Phase C fix)

**File:** `lib/core/storage/data_directory.dart:100`

```dart
final legacy =
    await (legacyDirectory ?? getApplicationDocumentsDirectory)();
```

The standard-mode fallback resolves to the platform **documents**
directory. On Windows that is `%USERPROFILE%\Documents` (acceptable,
Phase 1–3 behaviour). On Linux `path_provider_linux` resolves it to the
XDG user-documents directory (`~/Documents`). That is the wrong home for
application data on Linux: the brief requires
`$XDG_DATA_HOME/roventis-retail/` (fallback `~/.local/share/roventis-retail/`).
Storing the SQLite database in `~/Documents` would also expose it to user
file management and cloud-sync tools, which the brief explicitly warns
against for SQLite locking.

**Fix (Phase C):** in standard mode, branch on the OS: Windows keeps
`getApplicationDocumentsDirectory()` (backward compatibility with existing
installs); Linux uses `getApplicationSupportDirectory()` (which
`path_provider_linux` already implements as `$XDG_DATA_HOME/<app-id>`,
creating the directory) or `xdg_directories` directly. Everything else in
`DataDirectory` is already platform-neutral.

### Finding A-2 — Documentation-only Windows references (no code change)

- `lib/core/storage/data_directory.dart:14` — doc comment mentions the
  `%LOCALAPPDATA%` fallback (correct: that fallback lives in the Windows
  launcher, not in this file).
- `lib/core/storage/data_directory.dart:122` — doc comment: `'C:/Shop/...'`
  normalises to `'C:\Shop\...'` (illustrates the `p.Context` normalisation;
  the code itself is context-driven and works with POSIX paths unchanged).

### Finding A-3 — Test gap, not app code

- `test/data_directory_test.dart` — all 10 tests use a Windows path
  context only (`p.Context(style: p.Style.windows)`, line 8). There is
  **no POSIX/Linux coverage** of `DataDirectory.resolve()`,
  `portableBaseFor()`, `databaseFile()` or `ensureDirectories()`. Phase J
  must add the POSIX counterparts (XDG paths, `~/.local/share`, forward
  slashes, AppImage mount paths). The resolver itself is already written
  to accept an injectable `p.Context`, so the tests are easy to add.

### What was NOT found (verified absent)

- `Platform.isWindows` / `Platform.isLinux` / `Platform.isMacOS`:
  **0 occurrences** in `lib/` and `test/`. The app has no OS branching.
- Hardcoded drive letters, backslash path construction, `%VAR%`
  expansions, `/home/`, `AppData`, `.local/share`, `XDG` strings in `lib/`:
  **none**. (Grep hits for `AppData` were false positives on the class
  name `AppDatabase`.)
- Windows-only APIs / process handling: **none** in `lib/`.
- Windows-only keyboard handling: **none**. Shortcuts are Flutter
  `CallbackShortcuts` (`F2` search, `F4` payment, `Ctrl+Enter` charge,
  `Esc` clear — `lib/features/pos/pos_page.dart:201-208`), and the
  scanner consumes platform-neutral `KeyEvent`/`LogicalKeyboardKey.enter`
  /`.tab` (`lib/core/scanner/scanner_service.dart:152-161`). Both work
  unchanged on Linux.
- Windows-only file-picker functionality: **none**. All three `file_picker`
  call sites use the cross-platform `FilePicker.platform` API.

**Count for the report: 1 runtime Windows-only assumption in shared code
(A-1), 0 hardcoded Windows paths, 0 OS branches. The intentionally
Windows-only components (launcher + PowerShell build script) are packaging,
not application code — see §6.**

---

## 4. Database architecture — platform-neutral by construction

- `lib/core/database/app_database.dart`:
  - Drift `NativeDatabase(file)` opened lazily via `LazyDatabase`
    (`_openConnection()`, bottom of file). No OS-specific open logic.
  - PRAGMAs on every connection: `foreign_keys = ON`,
    `journal_mode = WAL`, `busy_timeout = 5000`. WAL sidecars (`-wal`/`-shm`)
    live next to the DB file in `<data>/database/` on both OSes.
  - Schema version **3**; migrations v1→v2 and v2→v3 are additive only
    (new tables/columns, no drops, no row deletes); a genuine v2 fixture
    is tested (`test/migration_test.dart`, `test/migration_v3_test.dart`).
  - Money: integer paise everywhere; IDs: UUID text; timestamps: UTC
    `DateTime`. No OS-specific data representation — a database file is
    byte-identical in format on Windows and Linux, so Windows↔Linux
    backup/restore is a file copy plus an integrity check.
  - `AppDatabase.file(File)` and `AppDatabase.memory()` constructors
    already exist — the backup/restore work in Phase C can open a candidate
    file for validation before swapping it in.
  - Single-instance safety: **no** in-app locking. On Windows the launcher
    holds a named mutex; on Linux nothing prevents two instances opening
    the same DB today. SQLite `busy_timeout = 5000` will surface contention
    as errors rather than corruption, but Phase C should add a Linux
    single-instance guard (e.g. a lock file in the data directory) and
    document the behaviour.
- `lib/core/storage/data_directory.dart` (full file read):
  - Resolution order: (1) `ROVENTIS_RETAIL_DATA_DIR` env override,
    (2) portable `.runtime/<version>/` layout detection via pure path
    logic (`portableBaseFor`, injectable `p.Context`), (3) standard
    documents directory. All three steps are OS-agnostic except A-1.
  - Subdirectories created: `database/`, `product_images/`, `backups/`,
    `exports/`, `logs/` — the exact structure the brief requires on Linux.
  - `databaseFile()` → `<base>/database/roventis_retail.db`;
    `imagesDirectory()` → `<base>/product_images`.
  - On a Linux AppImage launch, `Platform.resolvedExecutable` points
    inside the AppImage mount (`/tmp/.mount_…/`), which contains no
    `.runtime/` folder, so portable detection correctly does **not**
    trigger — standard mode applies. The DB therefore never lands inside
    the read-only mount, provided Phase C points standard mode at
    `$XDG_DATA_HOME`.
- `lib/features/catalog/image_service.dart`: images are validated by magic
  bytes (JPEG/PNG/WebP, 5 MB limit), copied under
  `<data>/product_images/<productId>/<uuid>.<ext>`, and only the **relative**
  path is stored in the DB (`product_images` table, `relativePath`).
  Relative paths are OS-independent, so images survive a Windows→Linux
  restore. `Image.file` rendering is platform-neutral.
- Settings (`lib/features/settings/settings_page.dart:81-107`): displays
  the resolved data location and mode label with backup guidance text.
  No backup/restore **feature** exists yet — the only "restore" hits in
  `lib/` are un-archive actions for products/categories/brands/HSN/tax
  profiles, and `backups/` is a reserved (empty) directory. Database
  backup/restore is new work for Phase C, not a port.

---

## 5. Linux runner status — present, stock template, needs metadata

`apps/retail_app/linux/` **exists** (stock Flutter template, generated at
project creation). Tracked files:

```text
linux/.gitignore            (ignores flutter/ephemeral only)
linux/CMakeLists.txt        (BINARY_NAME "roventis_retail",
                             APPLICATION_ID "com.roventis.retail.roventis_retail",
                             GTK 3 via pkg_check_modules, RPATH $ORIGIN/lib)
linux/flutter/CMakeLists.txt
linux/flutter/generated_plugins.cmake   (FLUTTER_PLUGIN_LIST: sqlite3_flutter_libs only)
linux/runner/CMakeLists.txt
linux/runner/main.cc        (g_application_run)
linux/runner/my_application.cc / .h
```

Notes (generated-plugin registrant files are **not** tracked — regenerated
by `flutter pub get` / build; only `sqlite3_flutter_libs` is registered,
because every other plugin is Dart-only):

- GTK 3 integration is the standard template (`gtk+-3.0`, header-bar logic
  for GNOME vs other WMs, X11/Wayland handling).
- Default window **1280×720** (`my_application.cc`, `gtk_window_set_default_size`).
  **No minimum window size is set on either runner** (Windows:
  `windows/runner/main.cpp`, `Win32Window::Size size(1280, 720)` — also no
  minimum). Phase E should add one.
- Window title is the unbranded string `"roventis_retail"` on both runners
  (Linux header bar *and* `gtk_window_set_title`; Windows `window.Create`).
  Phase D/E should set the display name to "ROVENTIS RETAIL".
- **Missing for Linux distribution:** no `.desktop` file, no application
  icon in `linux/` (Windows has `windows/runner/resources/app_icon.ico`;
  `assets/` contains only the Inter font — no icon asset exists anywhere
  in the repo), no AppStream metainfo. All three are required for the
  AppImage (Phase G) and for a professional desktop entry.
- No Linux-specific business logic exists anywhere in the runner — it is
  purely startup/window code, as the brief requires.

For comparison, `apps/retail_app/windows/` is the equivalent stock template
(`BINARY_NAME "roventis_retail"`, `main.cpp`, `flutter_window.*`,
`win32_window.*`, `Runner.rc`, `app_icon.ico`, `runner.exe.manifest`).

---

## 6. Windows packaging — intact, intentionally Windows-only

- `scripts/build_portable_windows.ps1` — PowerShell 5.1 build script with
  an OS guard (refuses non-Windows). Preserved as-is for Phase H.
- `tools/portable-launcher/` — `Launcher.cs` (610 lines, dependency-free
  C# 5), `Launcher.csproj`, `README.md`. Windows-only by design: .NET
  Framework `csc.exe`, P/Invoke `MessageBoxW`, named mutex
  (`Local\RoventisRetailPortable030`), `%LOCALAPPDATA%\RoventisRetail`
  fallback, SHA-256 runtime verify/reuse, extract-to-temp-then-move.
  **Not** to be ported — Linux packaging is a separate, native solution
  (AppImage); the shared part is the Flutter application it launches.
- `docs/release/` — `windows-portable-build.md`,
  `windows-portable-usage.md`, `windows-portable-data-safety.md`,
  `0.3.0-release-notes.md`, `third-party-licenses.md` (Windows-portable
  focused: runtime components shipped in the EXE, build-time components,
  7-Zip SFX evaluated-not-used). Linux redistribution licensing (GTK,
  system libraries) is **not** yet covered — Phase K must extend it.

---

## 7. Feature usage check (what the app actually uses)

| Capability | Status | Evidence |
|---|---|---|
| `file_picker` | Used (3 call sites) | §2.1. Linux needs zenity/qarma/kdialog on PATH. |
| `path_provider` | Used (1 call site) | §2.1, finding A-1. |
| `sqlite3` / Drift | Used (entire DB layer) | §4. Same schema/format both OSes. |
| Image handling | Used | `Image.file` + `ProductImageService` (§4). Relative paths in DB. |
| Printing | **Not implemented** | No printing plugin, no print code. Receipt preview only (`lib/features/pos/receipt_preview_page.dart`, `lib/features/sales/receipt_preview.dart` — both state "No printing in Phase 3; this is the input for Phase 5 printing"). Do not claim printer support. |
| Barcode scanner | Keyboard-wedge only | `lib/core/scanner/scanner_service.dart` — inter-key timing, Enter/Tab terminators, burst-vs-manual detection; `lib/features/barcodes/scanner_field.dart` wraps a `Focus.onKeyEvent`. Platform-neutral; physical-scanner verification still required on both OSes. |
| Backup / restore | **Not implemented** | Reserved `backups/` dir + guidance text only. New work for Phase C. |
| Single instance | Windows only (launcher mutex) | No in-app guard; Linux gap. |
| Theme persistence | Not persisted | `themeModeProvider` exists; `shared_preferences` is declared but unused. |

---

## 8. Recommendations for Phases B–D

### Phase B — shared architecture (small, targeted)

1. **Remove the dead `shared_preferences` dependency** (or use it for
   theme persistence). It is the only declared dependency with zero usage.
2. **No dependency changes otherwise.** Do not upgrade Flutter
   (3.35.7 matches `pubspec.yaml` `>=3.35.0` and the lockfile
   `>=3.35.6`) and do not replace any plugin — the matrix shows no gap.
3. **No shared-code changes needed** for path handling: all path
   construction already goes through `package:path` with injectable
   contexts, and there are no OS branches to abstract.
4. Add a minimum window size and the "ROVENTIS RETAIL" display title in
   **both** runners (small runner-only change, no business logic).

### Phase C — data directory (the substantive change)

5. **Fix A-1:** standard mode on Linux → `getApplicationSupportDirectory()`
   (`$XDG_DATA_HOME/roventis-retail/`, fallback
   `~/.local/share/roventis-retail/`); Windows keeps
   `getApplicationDocumentsDirectory()` for backward compatibility.
   `xdg_directories` is already a transitive dependency if direct XDG
   access is preferred.
6. Keep `ROVENTIS_RETAIL_DATA_DIR` override and the Windows portable
   layout byte-for-byte; add the Linux equivalent only as the *default*
   standard location, never as a redirect of an existing database.
7. Add a Linux single-instance guard (lock file in the data directory)
   and a warning when the data directory is on a network/cloud-synced
   path (SQLite locking).
8. Implement database backup/restore as a feature (copy + `PRAGMA
   integrity_check` before restore + explicit user confirmation before
   overwriting). The pieces already exist: `AppDatabase.file()`,
   relative image paths, identical schema.
9. Add POSIX/Linux tests to `test/data_directory_test.dart` (the file is
   Windows-only today) plus backup/restore round-trip tests.

### Phase D — Linux desktop support (packaging + metadata, not app code)

10. `linux/` needs **no application changes** — it is a complete stock
    runner. It needs: a `.desktop` file, an application icon (none exists
    in the repo — one must be created; Windows has `app_icon.ico` to
    derive it from), and AppStream metainfo for the AppImage.
11. Verify the Linux build on this host (`flutter build linux --release`)
    and confirm `sqlite3_flutter_libs` links and the app launches from
    the bundle before packaging.
12. `file_picker` on Linux requires zenity/qarma/kdialog: decide the
    AppImage story (document as a dependency — zenity ships by default on
    Ubuntu/GNOME — or add a graceful in-app fallback message when no
    dialog tool is found).
13. Document untested distributions explicitly in the Phase G report;
    Ubuntu 24.04.5 is the only host available here.
14. Extend `docs/release/third-party-licenses.md` for Linux
    redistribution (GTK 3, system libraries, zenity).

### What Phase B–D must NOT do

- Do not fork any of the 16 shared modules listed in the brief; none
  contains OS-specific code.
- Do not rewrite the Windows launcher or build script.
- Do not claim Windows verification from Linux work; Windows build/launch
  still requires a real Windows host.
- Do not start Phase 4.
