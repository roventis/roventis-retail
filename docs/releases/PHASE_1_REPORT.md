# Phase 1 Report — Premium Application Foundation

- **Date:** 2026-12-08
- **Status:** **PASSED WITH LIMITATIONS**
- **Version:** 0.1.0 (`apps/retail_app`, package `roventis_retail`)
- **Product:** ROVENTIS RETAIL (Roventis Technologies) — professional retail
  POS / inventory / business management, free and open source, INR (₹),
  English (India), offline-first.

## 1. Environment findings

- Host: Ubuntu 24.04.5 LTS, kernel 7.0.0-44-generic x86_64, 4 cores,
  7.8 GiB RAM, 102 GiB disk free, git 2.43.0, Python 3.12.3, cmake 3.28.3.
- **Flutter 3.35.7** (stable, revision adc9010625, 2025-10-21; engine
  035316565a; DevTools 2.48.0) + **Dart 3.9.2** installed at `~/flutter`
  (2.2 GB) from the pinned tarball (verified 1,440,671,984 bytes).
  `flutter config --enable-linux-desktop --enable-android` both set.
  Full log: `docs/engineering/FLUTTER_INSTALL_LOG.md`.
- `flutter doctor -v` (exit 0, "issues in 5 categories"): Flutter ✓, Linux
  desktop device ✓, proxy/network ✓; Android toolchain ✗ (no SDK);
  Chrome ✗ (web only, not a target); Linux toolchain incomplete — cmake ✓,
  pkg-config ✓, but **clang++, ninja, GTK 3.0 dev libraries missing**.
- `flutter devices`: Linux (desktop) • linux • linux-x64 only.
- System sqlite3: `libsqlite3.so.0` present; unversioned `libsqlite3.so`
  absent — see §10 for the test-only consequence.
- Shell runs as root: Flutter prints a "running as root" warning on every
  invocation (cosmetic only).
- No prior `roventis-retail` repo existed; created fresh, nothing overwritten.

## 2. Skills discovered / used

Registry: `~/workspace/custom-skills/` (~16,000 entries) + `/opt/muse/skills/`.
Full inventory: `docs/engineering/SKILL_INVENTORY.md`.

| Skill | How it was used |
|---|---|
| `ui-ux-pro-max` | Read; search script **broken as installed** (`persist_design_system` not exported — `ImportError`). Generator called directly; its glassmorphism/gold landing-page style **rejected for POS**; checklist items adopted (no emoji icons, visible focus, 4.5:1 contrast, reduced motion, breakpoints) |
| `flutter-dev` | Riverpod/GoRouter, const, ListView.builder, 8pt spacing, breakpoints <650 / 650–1100 / >1100, <16 ms frame target |
| `dart-flutter-patterns` | Null safety, sealed state, immutable state/copyWith, GoRouter guard shape, no unguarded `!` |
| `sqlite-development` | `PRAGMA foreign_keys=ON`, WAL + busy_timeout, `BEGIN IMMEDIATE`, integer minor units, ISO-8601 UTC, migration discipline |
| `ui-design-system` | Token-first theming, semantic colours |
| `a11y` / `accessibility-audit` | Contrast, focus visibility, reduced motion (Phase 1 checklist) |
| `flutter-add-widget-test`, `flutter-add-integration-test` | Test structure (integration tests deferred to Phase 3, when a checkout flow exists to test) |
| git / GitHub families | Commit conventions, repo hygiene |

Deferred (their phases): electron/desktop-app-engineer, flutter-animations,
security/pen-test families, sqlite forensics, mobile launch checklist,
broken-access-control.

## 3. Architecture

Full document: `docs/architecture/ARCHITECTURE.md`. Summary:

- Monorepo `roventis-retail/apps/retail_app/` (room for a future backend).
- **Riverpod 2** (not Bloc), **GoRouter** with ShellRoute, **Drift/SQLite**
  with codegen (`app_database.g.dart` committed, so a fresh clone builds
  without running codegen).
- Clean feature-first layers: `app/` (shell/router/providers/theme),
  `core/` (money, errors, database), `features/` (dashboard, pos,
  onboarding, settings), `shared/widgets/`.
- **Money is integer paise — never `double`.** `Money` type with half-up
  percent and inclusive-tax portion maths; `en_IN` ₹ formatting.
- Stock-movement ledger is the source of truth (append-only); product stock
  is always `SUM(quantity_delta_milli)` over the ledger.
- Offline-first, local-first, sync-ready (Phase 10). No network code, no
  telemetry, no secrets in the codebase. No default admin password; the demo
  owner has no PIN.
- GST: configurable tax profiles (0/5/12/18% seeded, effective 2026-04-01),
  CGST/SGST/IGST split, inclusive/exclusive — rates are data, never hardcoded.
  No claim of GST legal compliance; no fake e-invoice/e-way bill.

## 4. Features implemented

- **App shell:** desktop sidebar (248px), tablet rail (72px), mobile bottom
  navigation (5 destinations + More page); "R" logo block, ROVENTIS RETAIL
  v0.1.0, "Offline-first • INR • en-IN".
- **Design system + themes:** light + dark ThemeData built only from tokens
  (exact brief palette), Inter font bundled, tabular numerals for money.
- **Dashboard:** real metrics from DB queries — Today's Sales ₹0 (honestly
  labelled "Sales start in Phase 3"), Transactions 0, Inventory Value
  **₹85,642.00** (Σ opening stock × purchase cost), Low Stock 0, inventory
  value by category (custom-painted bar chart, no chart dependency),
  low-stock list, DEMO DATA chip + banner, Open POS / Set up my store.
- **POS screen (interface only):** product search, HID barcode lookup
  (Enter-terminated wedge), category filter chips, product grid (name/SKU/
  price/stock/LOW chip), in-memory cart with qty +/-, Subtotal / GST included
  / TOTAL in integer paise, keyboard shortcuts F2 (focus search), F4
  (payment), Ctrl+Enter (checkout dialog), Esc (clear search). **Checkout is
  NOT functional:** the Charge button opens a dialog stating "Checkout
  arrives in Phase 3". F3/F6/F7/Delete are not yet wired.
- **Onboarding:** store setup form (name/address/phone/GSTIN 15-char
  validation), saves the store row + `store_setup_done=1` + audit event;
  skip-to-demo option. No forced redirect yet (Phase 8).
- **Settings:** store summary (read-only), theme system/light/dark
  (RadioGroup), About 0.1.0.
- **Future modules** (Products Phase 2, Inventory Phase 4, Sales Phase 6,
  Reports Phase 7) are honest "coming in Phase N" scaffolds — nothing faked.
- **App icon:** default Flutter launcher icon (scaffold) — a branded Roventis
  icon is a Phase 2 polish item (see §13).

## 5. Files created / modified

Repo: `~/workspace/roventis-retail/` — **98 files** tracked (excluding
`build/` and `.dart_tool/`). 18 hand-written Dart files in `lib/` + 5 test
files, **12,428 lines of Dart** (lib + test, including generated
`app_database.g.dart`, 290 KB). Key files:

- `apps/retail_app/pubspec.yaml` — `roventis_retail` 0.1.0+1, sdk ^3.9.0,
  flutter_riverpod ^2.6.1, go_router ^14.8.1, drift ^2.20.0, sqlite3 ^2.9.0,
  sqlite3_flutter_libs ^0.5.0, path_provider, intl, uuid,
  shared_preferences; dev: flutter_lints, drift_dev, build_runner
- `apps/retail_app/lib/main.dart`, `lib/app/{app,router,shell,providers}.dart`,
  `lib/app/theme/{tokens,app_theme}.dart`
- `lib/core/money/money.dart`, `lib/core/errors/app_error.dart`,
  `lib/core/database/{app_database,seed}.dart`
  (+ generated `app_database.g.dart`)
- `lib/shared/widgets/app_widgets.dart` (buttons, fields, MetricCard,
  StatusChip, states, MiniBarChart, ComingSoonPage)
- `lib/features/dashboard/dashboard_page.dart`,
  `lib/features/pos/{pos_page,cart}.dart`,
  `lib/features/onboarding/onboarding_page.dart`,
  `lib/features/settings/settings_page.dart`
- `apps/retail_app/{android,windows,linux}/` — platform scaffolding from
  `flutter create --platforms=linux,windows,android --org com.roventis.retail`
  (hand-written `lib/` and `pubspec.yaml` preserved untouched)
- `apps/retail_app/assets/fonts/Inter-Variable.ttf` (876 KB, OFL),
  `assets/images/`, `assets/icons/` (empty, reserved)
- `apps/retail_app/test/{money,cart,database,widget,golden}_test.dart`,
  `test/test_setup.dart`, `test/goldens/{dashboard_desktop,pos_desktop,
  dashboard_phone}.png`
- Docs: `README.md`, `LICENSE` (MIT), `CHANGELOG.md`, `.gitignore`,
  `docs/{architecture/ARCHITECTURE, database/DATABASE_DESIGN,
  design/DESIGN_SYSTEM, engineering/{ENVIRONMENT_AUDIT, SKILL_INVENTORY,
  DEVELOPMENT_ROADMAP, FLUTTER_INSTALL_LOG}, security/SECURITY,
  testing/TESTING, releases/{PHASE_0_REPORT, PHASE_1_REPORT}}.md`

## 6. Database foundation

- Drift schema **v1** (`AppDatabase`, `schemaVersion: 1`, `onCreate: createAll`,
  `beforeOpen` sets `foreign_keys=ON`, `journal_mode=WAL`, `busy_timeout`):
  `stores`, `users`, `categories`, `products`, `product_barcodes` (barcode
  UNIQUE), `tax_profiles` (rate_bps, CGST/SGST/IGST split, inclusive flag,
  effective dates), `stock_movements` (append-only ledger,
  `quantity_delta_milli` / `balance_after_milli`), `settings` (key/value),
  `audit_log`. UUID text ids, INTEGER paise, UTC timestamps, FK references,
  unique keys (store+category name, store+SKU).
- File: `roventis_retail.db` in the app documents directory
  (`LazyDatabase`); `AppDatabase.memory()` for tests.
- **Demo dataset (seeded once, idempotent, labelled DEMO everywhere):**
  1 demo store "Roventis Demo Store" (MG Road, Bengaluru; demo GSTIN
  `29ABCDE1234F1Z5`), 4 tax profiles (0/5/12/18%), 4 categories
  (Grocery/Beverages/Personal Care/Household), **12 products**
  (Tata Salt, Aashirvaad Atta, Basmati Rice, Sugar, Tata Gold Tea, Coca-Cola,
  Maggi 12-pack, Amul Ghee, Colgate, Dove Soap, Surf Excel, Parle-G) with
  SKU/brand/unit/cost/price/MRP paise/tax/HSN/reorder/opening stock/barcodes
  `8901030895xxx`, opening stock movements, demo owner (role owner, no PIN),
  settings `demo_mode=1`, `store_setup_done=0`, seed audit event.
  Inventory value ₹85,642.00. No sales seeded — sales start in Phase 3.
- Migration discipline: schema v1 only; later phases add versions + migration
  tests (see `docs/database/DATABASE_DESIGN.md`).

## 7. UI / design system

- Tokens in `lib/app/theme/tokens.dart`, themes in `app_theme.dart` — light
  palette exactly per brief (`#F5F7FA` bg, `#101828` sidebar, `#315CF5`
  accent, `#12B8A6` secondary, `#16A36A`/`#E9A23B`/`#E5484D`/`#3687DB`
  status colours, `#E4E9F0` border) + dark theme (`#0F172A` bg, `#182230`
  surface, `#0B1220` sidebar, `#5B7CFF` accent).
- 8pt spacing, radii, breakpoints 650/1100/1440, Inter (bundled variable
  font) with tabular money numerals, Material 3.
- Responsive: sidebar / rail / bottom-nav by width; dashboard 4→2 metric
  columns; POS desktop Row (grid + 380px cart) / mobile stacked scroll;
  demo banner stacks on phones.
- Accessibility: visible focus, 4.5:1 contrast targets, semantic labels on
  icon buttons, reduced-motion respected via theme defaults.
- Two real responsive defects were found by the golden tests and fixed in
  this phase: dashboard metric cards overflowed on 390px phones (fixed by
  fixed-height grid cells + ellipsis guards), and the demo banner squeezed
  its text on phones (now stacks).

## 8. Screenshots / visual verification

No live desktop run was possible on this VM (no Linux toolchain — see §11),
so visual verification is via **golden tests** that render the real pages
against the real seeded database, with the real Inter font and Material
icons loaded (`test/golden_test.dart`):

- `apps/retail_app/test/goldens/dashboard_desktop.png` — 1280×800 dashboard:
  banner, 4 metric cards (₹0.00 / 0 / ₹85,642.00 / 0), category bar chart,
  low-stock card. Visually inspected: clean, no overflow, correct values.
- `apps/retail_app/test/goldens/pos_desktop.png` — 1280×800 POS: search bar
  with (F2) hint, category chips, 12 product cards with prices/stock, cart
  pane with empty state, totals, Charge • F4 button, shortcuts line.
  Visually inspected: looks like a real POS.
- `apps/retail_app/test/goldens/dashboard_phone.png` — 390×844 dashboard:
  stacked banner, 2-column metrics, chart. Visually inspected after the
  banner/metric fixes.

Limitations of this method (honest): goldens render pages in isolation
(no sidebar shell, no navigation between pages); they prove layout +
content, not the feel of the running app on Windows/Android. A live run
on Windows (or Linux once the toolchain lands) is still owed.

## 9. Commands executed

```bash
# SDK install (background job; full log in FLUTTER_INSTALL_LOG.md)
curl -sI https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.35.7-stable.tar.xz
# download 1,440,671,984 bytes -> ~/flutter.tar.xz, extract -> ~/flutter
~/flutter/bin/flutter --version        # Flutter 3.35.7, Dart 3.9.2
~/flutter/bin/flutter doctor -v        # exit 0, issues in 5 categories
~/flutter/bin/flutter devices          # Linux desktop only
~/flutter/bin/flutter config --enable-linux-desktop --enable-android

# Platform scaffolding (temp project, folders copied in; lib/ untouched)
flutter create --project-name roventis_retail --org com.roventis.retail \
  --platforms linux,windows,android /tmp/rr-scaffold

cd ~/workspace/roventis-retail/apps/retail_app
flutter pub get                        # 98 dependencies resolved
dart run build_runner build --delete-conflicting-outputs  # Drift codegen, 43 outputs
dart format lib test                   # 24 files, 0 issues after final pass
flutter analyze                        # No issues found!
flutter test                           # 24/24 passed (see §10)
flutter test --update-goldens test/golden_test.dart
flutter build linux                    # FAILED — CMake: Ninja not found (see §11)
flutter build windows                  # "build windows" only supported on Windows hosts
flutter build apk                      # [!] No Android SDK found
sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev
                                       # FAILED every attempt — dpkg lock held by
                                       # platform os-intent replay (PIDs 818, 3264,
                                       # 4290, 4628, 4834, 14067, 25169)
# Fresh-clone check after `flutter clean`:
flutter pub get && dart format lib test && flutter analyze && flutter test
                                       # all green WITHOUT re-running build_runner
                                       # (committed app_database.g.dart suffices)
```

## 10. Test results

**`flutter test`: 24/24 passed, 0 failed** (final run, after `flutter clean`
+ fresh `pub get`, no codegen re-run).

| Suite | File | Tests | What is covered |
|---|---|---|---|
| Money | `test/money_test.dart` | 7 | Exact paise arithmetic, half-up percent, inclusive-tax portion, `en_IN` formatting, negatives |
| Cart | `test/cart_test.dart` | 3 | Add/increment, totals + embedded GST (₹80 @ 18% → ₹12.20 tax), setQuantity(0) removal, clear |
| Database | `test/database_test.dart` | 8 | Seed (12 products / 4 categories / 4 tax profiles), idempotent seed, barcode lookup, search, duplicate-barcode rejection, ledger sums, settings round-trip, FK enforcement |
| Widget | `test/widget_test.dart` | 3 | Dashboard renders real inventory value + DEMO badge; POS lists demo products, adds to cart, checkout button explains Phase 3 |
| Golden | `test/golden_test.dart` | 3 | Dashboard desktop 1280×800, POS desktop 1280×800, dashboard phone 390×844 (real Inter + icons) |

- `flutter analyze`: **No issues found!** (0 errors, 0 warnings, 0 infos)
- `dart format lib test`: clean (24 files).
- **Bugs found by the tests and fixed in this phase (not hidden):**
  1. Drift companion `insert` requires `Value(...)` for columns with
     defaults (`unit`, `reorderLevel`) — 2 analyze errors, fixed.
  2. `Column` name clash (drift vs Flutter) in onboarding — fixed with
     `hide Column`.
  3. `isNull`/`isNotNull` matcher clash (drift vs flutter_test) — drift
     import removed from the test.
  4. Deprecated `RadioListTile groupValue/onChanged` — migrated to
     `RadioGroup`.
  5. `flutter test` could not load `libsqlite3.so` (system ships only the
     versioned `libsqlite3.so.0`) — fixed with `test/test_setup.dart`
     (`open.overrideFor` to `libsqlite3.so.0`); production app unaffected
     (`sqlite3_flutter_libs` bundles the library).
  6. POS product cards overflowed 17px on the first frame (fallback font
     metrics + Card margin + padding) — fixed with taller cells
     (`mainAxisExtent: 176`) and a `Wrap` for the stock row.
  7. Dashboard metric cards overflowed up to 60px on 390px phones —
     fixed with fixed-height grid cells (160) + ellipsis guards on
     value/label/subtitle.
  8. `scrollUntilVisible` needs a `Scrollable` finder, not a
     `SingleChildScrollView` — tests switched to `ensureVisible`.
  9. Golden text initially rendered as Ahem blocks — fixed by loading the
     real Inter font (and MaterialIcons from the SDK cache) in `setUpAll`,
     and by using the real `AppTheme.light` in the golden pumps.
  10. "TRANSACTIONS TODAY" broke mid-word on phone cards — label shortened
      to "TRANSACTIONS".

## 11. Windows build result

**BLOCKED — not a code defect.** `flutter build windows` on this Linux VM:
`"build windows" only supported on Windows hosts.` A Windows 10/11 machine
with Visual Studio 2022 (Desktop development with C++) + Flutter Windows
desktop enabled is required. The `windows/` runner folder is scaffolded and
present; nothing about the Dart code is Windows-specific, but that claim is
**unverified** until a real Windows build runs.

## 12. Android build result

**BLOCKED — not a code defect.** `flutter build apk`:
`[!] No Android SDK found. Try setting the ANDROID_HOME environment variable.`
No Android SDK, cmdline-tools, or JDK exists on this VM. Unblock: install
OpenJDK 17 + Android cmdline-tools, then
`flutter config --android-sdk <path>` + `flutter doctor --android-licenses`.
The `android/` folder is scaffolded (`com.roventis.retail`, Kotlin
MainActivity); the APK itself is unverified.

## 13. Known limitations

1. **Windows build unverified** (Linux host) and **Android build unverified**
   (no SDK/JDK) — see §11/§12.
2. **Linux desktop build unverified** — `flutter build linux` fails at the
   CMake step: `CMake was unable to find a build program corresponding to
   "Ninja"` / `CMAKE_CXX_COMPILER not set`. Cause: the platform apt lock
   (system os-intent replay) blocks installing clang/ninja/GTK. The Dart
   side of the build succeeds (it reaches the native build step). Unblock:
   `sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev
   liblzma-dev` once the lock clears, then `flutter doctor -v` +
   `flutter build linux`.
3. **Checkout is NOT functional** (by design — Phase 3). POS Charge button
   explains this; no sale, payment, stock deduction, or receipt exists yet.
4. **No authentication / RBAC** (Phase 8). Demo owner has no PIN; onboarding
   is not enforced (no forced redirect).
5. **App icon / splash are Flutter defaults** (scaffolded launcher icon);
   branded Roventis icon + splash are a Phase 2 polish item.
6. **No product management yet** (Phase 2) — Products/Inventory/Sales/
   Reports are honest "coming soon" screens.
7. Golden screenshots render pages in isolation (no sidebar shell); a live
   run on Windows/Linux is still owed (§8).
8. `flutter doctor` still reports 5 issue categories (Android toolchain,
   Chrome, Linux toolchain) — none affect the Phase 1 Dart code.
9. 38 packages have newer versions incompatible with current constraints
   (`flutter pub outdated`) — not upgraded in Phase 1; dependency refresh is
   a Phase 2 housekeeping item.

## 14. Git checkpoint

- Repo: `~/workspace/roventis-retail/`, branch `main`.
- Commit: **`64ccdff` — `feat(phase-1): premium application foundation`**
  (90 files, clean working tree) — Phase 0
  discovery docs + Phase 1 Flutter app (see §5), including the generated
  `app_database.g.dart` (deliberately committed so a fresh clone builds
  without codegen) and the golden PNGs.
- No remote configured; **no push** — pushing to GitHub (@roventis) was not
  authorized for this repo. Remote setup is a user decision for Phase 2.

## 15. Exact recommended Phase 2 tasks

(Do **not** start until explicit authorisation. This is the Phase 2 brief.)

1. **Product CRUD** — create/edit/delete products with name, SKU, brand,
   unit, cost/price/MRP (paise), tax profile, HSN, reorder level, active flag;
   all mutations validated + audit-logged; soft-delete only (never hard-delete
   a product referenced by stock/sales).
2. **Categories & brands** — category CRUD (nested categories), brand list;
   category assignment on products; category filter already exists in POS.
3. **Variants** — product variants (e.g. size/flavour) with own SKU/price/
   stock; variant picker in POS.
4. **Multiple barcodes per product** — add/remove barcodes; duplicate-barcode
   rejection already tested at DB level — extend to the UI with a clear error.
5. **Search & filters** — extend POS search to barcode/SKU/name/brand;
   product-list screen with search, category/brand/stock filters, sorting.
6. **CSV import/export** — import products (with validation report + dry-run),
   export products/stock; size limits, encoding checks, quoted CSV (no formula
   injection).
7. **Product images** — capture/pick image, store locally (app documents),
   thumbnail in grid/list; placeholder when absent.
8. **HID wedge + Android camera scanning** — HID path already works via the
   search field (Enter-terminated); add Android camera scanning (ML Kit or
   equivalent) with a scan button in POS + product screens.
9. **Branded app icon + splash** — Roventis "R" icon (all densities) +
   splash screen for Windows/Android.
10. **Housekeeping** — dependency refresh (`flutter pub outdated` 38 items),
    set up the GitHub remote on @roventis (user decision), re-run the
    unblocked builds: `flutter build linux` (after apt lock clears),
    `flutter build apk` (after SDK install), `flutter build windows`
    (on a Windows machine); record results in the Phase 2 report.
11. **Tests (required, Phase 2 gate):** product CRUD + validation, variant
    stock separation, CSV import happy path + malformed rows, duplicate
    barcode UI error, camera-scan flow (mocked), golden updates for the
    product screens.
