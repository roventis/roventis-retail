# Environment Audit — ROVENTIS RETAIL (Phase 0)

Date: 2026-12-08 (IST; host clock America/Los_Angeles, 2026-12-08 00:07 PST)
Auditor: Muse (Antigravity workspace, Linux VM)

## Host

| Item | Finding |
|---|---|
| OS | Ubuntu 24.04.5 LTS (Noble Numbat), kernel 7.0.0-44-generic, x86_64 |
| CPU | 4 cores |
| RAM | 7.8 GiB total, ~746 MiB available at audit time (7.1 GiB used) |
| Disk | 150 GiB volume, 48 GiB used, **102 GiB free** |
| Working directory | `/home/hatch` (workspace `/home/hatch/workspace`) |
| Shell | bash |
| Git | 2.43.0 |
| Python | 3.12.3 |
| Build tools present | cmake 3.28.3, pkg-config, unzip, curl, git |
| Build tools missing at audit | `flutter`, `dart`, `java`, `clang`, `ninja` |

## Flutter / Dart / Android toolchain — INSTALLED during Phase 1

- **Flutter 3.35.7** (stable, framework revision adc9010625, 2025-10-21; engine 035316565a; DevTools 2.48.0) and **Dart 3.9.2** installed at `~/flutter` (2.2 GB) from the pinned tarball above (verified 1,440,671,984 bytes). Full log: `FLUTTER_INSTALL_LOG.md` in this folder. `flutter config --enable-linux-desktop --enable-android` both set.
- `flutter doctor -v` (exit 0, "issues in 5 categories"): Flutter ✓, connected device Linux desktop ✓, proxy/network ✓; **Android toolchain ✗** (no SDK/Android Studio); **Chrome ✗** (web only, not a target); **Linux toolchain incomplete** — cmake 3.28.3 ✓ and pkg-config 1.8.1 ✓ present, but **clang++, ninja and GTK 3.0 dev libraries missing**.
- **Linux desktop deps — BLOCKED, not installed.** `sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev` failed repeatedly (7 attempts by the install job, 1 more in Phase 1 verification) with `E: Could not get lock /var/lib/dpkg/lock-frontend` — the lock is continuously held by platform-level system `apt-get` processes (os-intent replay, e.g. installing `ghostscript`, `php-cli`; PIDs 818, 3264, 4290, 4628, 4834, 14067, 25169 in sequence), not by anything this project started. Those processes were not killed (system-owned). **Unblock command, to re-run once the lock clears:** `sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev` then `flutter doctor -v` and `flutter build linux`.
- Android SDK / JDK: **not installed.** `flutter build apk` fails with `[!] No Android SDK found. Try setting the ANDROID_HOME environment variable.` Unblock: install OpenJDK 17 + Android cmdline-tools, then `flutter config --android-sdk <path>` + `flutter doctor --android-licenses`.
- Windows: `flutter build windows` fails with `"build windows" only supported on Windows hosts.` — hard platform blocker, not a code defect. Windows verification must run on a Windows 10/11 machine with Visual Studio 2022 (Desktop development with C++) + Flutter Windows desktop enabled.
- `flutter devices` finds 1 device: Linux (desktop) • linux • linux-x64.
- Note: the shell runs as root, so Flutter prints a "running as root" warning on every invocation — cosmetic only.
- System sqlite3: `libsqlite3.so.0` present (`/lib/x86_64-linux-gnu/`); the unversioned `libsqlite3.so` is absent, which is why `flutter test` needed the `test_setup.dart` override (see Phase 1 report §10).

## Repository

- No existing `roventis-retail` repository was present. A new repository was created at `~/workspace/roventis-retail/` in Phase 0. Nothing was overwritten or deleted.
- Git: initialized in Phase 1, branch `main`, one commit `Phase 0+1` (see Phase 1 report §14). No remote configured; no push made (GitHub @roventis exists but no remote was authorized for this repo).
- No existing project configuration was found to preserve.

## Test devices

- No physical Android device, emulator, or Windows machine is attached to this VM.
- `flutter devices`: Linux (desktop) • linux • linux-x64 only.

## Skills registry (summary; full inventory in SKILL_INVENTORY.md)

- Custom skills directory `~/workspace/custom-skills/` contains ~16,000 skill entries (large vendored collection). Relevant skills found and read: `ui-ux-pro-max`, `flutter-dev`, `dart-flutter-patterns`, `sqlite-development`, plus `flutter-expert`, `flutter-add-widget-test`, `flutter-add-integration-test`, `ui-design-system`, `a11y` / `accessibility-audit`, `git` / `github` families.
- UI/UX Pro Max search script is **broken as installed**: `scripts/search.py` imports `persist_design_system` from `design_system.py`, which does not export it (`ImportError`). Worked around by calling `generate_design_system()` directly; see SKILL_INVENTORY.md.

## Blockers carried into Phase 2

1. **Linux desktop deps (clang/ninja/GTK) blocked by the platform apt lock** — `flutter build linux` cannot run on this VM until the lock clears and the packages install.
2. **Android SDK + JDK absent** — Android build unverified; install OpenJDK 17 + cmdline-tools.
3. **Windows toolchain absent (Linux host)** — Windows build must be verified on Windows.
4. **Low free RAM at audit (~746 MiB)** — Flutter builds are memory-hungry. If the VM is replaced, the SDK under `~/flutter` persists (home directory survives), but apt-installed desktop deps do not and must be reinstalled.
