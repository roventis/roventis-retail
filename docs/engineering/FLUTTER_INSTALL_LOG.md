# Flutter SDK Install Log — ROVENTIS RETAIL

Date: 2026-12-08 (installed 08:08–08:24 UTC)
Host: Ubuntu 24.04.5 LTS (kernel 7.0.0-44-generic), x86_64
Install method: official tarball (no snap, no apt Flutter package)

## Download

- URL: https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.35.7-stable.tar.xz
- File: `~/flutter.tar.xz`
- Size verified: **1,440,671,984 bytes** (exact match to expected size)
- Download took ~5m41s (fast start ~30–40 MB/s, then throttled to ~2.4 MB/s)

## Extraction

- Extracted to `~/flutter` (`~/flutter/bin/flutter` present, install dir 2.2 GB)
- `tar` exited 2 with repeated warnings only: `Cannot change ownership to uid 1000, gid 1000: Operation not permitted` (user-namespace chown restriction). All files extracted; harmless.
- Note: shell runs as root, so Flutter prints "You appear to be trying to run flutter as root" on every invocation. Functional, but the project should ideally run Flutter as a non-root user later.

## Versions (verified)

- **Flutter 3.35.7** • channel stable • Framework revision adc9010625 (2025-10-21)
- Engine revision 035316565a
- **Dart 3.9.2** (stable, Wed Aug 27 2025) on linux_x64
- DevTools 2.48.0

Commands run: `~/flutter/bin/flutter --version` (exit 0), `~/flutter/bin/dart --version` (exit 0).

## Flutter config

- `flutter config --enable-linux-desktop --enable-android` → both set to `true` (exit 0).
- Doctor feature flags already listed enable-web, enable-linux-desktop, enable-macos-desktop, enable-windows-desktop, enable-android, enable-ios.

## `flutter doctor -v` summary (exit 0, "Doctor found issues in 5 categories")

- [✓] Flutter 3.35.7 on channel stable at /home/hatch/flutter (warnings only: flutter/dart binaries not on PATH — add `/home/hatch/flutter/bin` to PATH)
- [✗] **Android toolchain — Unable to locate Android SDK.** No Android Studio, no SDK. Android builds NOT possible yet.
- [✗] **Chrome — not found** (web dev needs Chrome or CHROME_EXECUTABLE; not required for this project)
- [✗] **Linux toolchain — INCOMPLETE:**
  - ✗ clang++ missing (required)
  - ✓ cmake 3.28.3 present
  - ✗ ninja missing (required)
  - ✓ pkg-config 1.8.1 present
  - ✗ GTK 3.0 dev libraries missing (required)
  - ! `eglinfo` unavailable (mesa-utils not installed; informational only)
- [!] Android Studio (not installed)
- [✓] Proxy Configuration (HTTP_PROXY set, NO_PROXY includes localhost)
- [✓] Connected device (1 available): Linux (desktop) • linux • linux-x64
- [✓] Network resources — all expected network resources available

## `flutter devices` (exit 0)

- Found 1 connected device: Linux (desktop) • linux • linux-x64 • Ubuntu 24.04.5 LTS 7.0.0-44-generic. No Android/emulator devices (no SDK).

## Linux desktop build deps — BLOCKED, NOT INSTALLED

Attempted: `sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev`
(sudo works passwordless; cmake + pkg-config were already installed.)

**Blocker:** every apt attempt failed with `E: Could not get lock /var/lib/dpkg/lock-frontend`
— the lock is continuously held by platform-level `apt-get` processes (PIDs 818, 3264, 4290, 4628, 4834 observed in sequence), which are system "os-intent replay" runs (e.g. installing `bsdextrautils`), not user processes. 6 retry attempts over ~6 minutes (08:18–08:24) all failed with exit 100. Retrying was stopped per the 10-minute bound; the locking processes were NOT killed (system-owned).

Currently installed (pre-existing): cmake 3.28.3-1build7, pkg-config 1.8.1.
Still missing: **clang, ninja-build, libgtk-3-dev, liblzma-dev**.

**To unblock:** once the dpkg lock is free, run:
`sudo apt-get update && sudo DEBIAN_FRONTEND=noninteractive apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev`
then re-run `~/flutter/bin/flutter doctor -v` — the Linux toolchain section should turn green. A Linux desktop build (`flutter build linux`) cannot succeed until then.

## Android SDK — NOT ATTEMPTED / NOT INSTALLED

No Android SDK, cmdline-tools, or Java/JDK on the VM. Not attempted: the Flutter install itself finished, but the apt lock contention above blocks the usual OpenJDK route, and a manual cmdline-tools + JDK download was out of the bounded scope for this step.
Next step when needed: install OpenJDK 17, download Android cmdline-tools, then
`flutter config --android-sdk <path>` + `flutter doctor --android-licenses`.

## Windows build

Not attempted — impossible on Linux, as expected. Windows builds need a Windows machine or CI.

## Status

- Flutter + Dart: **INSTALLED AND WORKING** (`~/flutter/bin/flutter`, `~/flutter/bin/dart`)
- Linux desktop target: **BLOCKED on missing apt packages** (clang/ninja/libgtk-3-dev/liblzma-dev) — retry apt once the system lock clears
- Android target: **BLOCKED on missing Android SDK + JDK**
- No Flutter app project was created in this step (parent's task).
