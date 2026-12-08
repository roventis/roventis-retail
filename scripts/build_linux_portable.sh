#!/usr/bin/env bash
# ROVENTIS RETAIL — Linux portable AppImage build.
#
# Builds the Flutter Linux release and packages it as a portable AppImage:
#   dist/releases/0.3.0+1/linux/ROVENTIS-RETAIL-0.3.0-LINUX-x86_64.AppImage
#
# The AppImage runs the SAME shared Flutter application as the Windows
# portable EXE (same source HEAD, same version). It needs no Flutter,
# Dart, or development tools on the target machine — only a Linux x86_64
# system with GTK 3 and a file-dialog helper (zenity/qarma/kdialog) for
# the in-app file picker.
#
# Usage:
#   scripts/build_linux_portable.sh [--skip-tests] [--output-dir DIR]
#
# Prerequisites: Linux x86_64, Flutter 3.35.7, Dart 3.9.2, CMake, Ninja,
# pkg-config, GTK 3 dev files (libgtk-3-dev), appimagetool (downloaded
# automatically when missing). See docs/release/linux-appimage-build.md.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_DIR="$REPO_ROOT/apps/retail_app"
PACKAGING_DIR="$REPO_ROOT/packaging/linux"
BUILD_DIR="$APP_DIR/build/appimage"
SKIP_TESTS=0
OUTPUT_DIR=""

say() { printf '%s\n' "==> $*"; }
warn() { printf '%s\n' "WARNING: $*" >&2; }
fail() { printf '%s\n' "ERROR: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --skip-tests) SKIP_TESTS=1; shift ;;
    --output-dir) OUTPUT_DIR="$2"; shift 2 ;;
    -h|--help)
      sed -n '2,20p' "$0"
      exit 0 ;;
    *) fail "Unknown argument: $1 (use --skip-tests or --output-dir DIR)" ;;
  esac
done

# --- 0. Host -----------------------------------------------------------------
[ "$(uname -s)" = "Linux" ] || fail "This script builds the Linux AppImage and must run on Linux."
[ "$(uname -m)" = "x86_64" ] || fail "Only x86_64 is supported (got $(uname -m))."

# --- 1. Version (single source of truth: pubspec.yaml) -----------------------
VERSION="$(grep -E '^version:' "$APP_DIR/pubspec.yaml" | sed 's/version:[[:space:]]*//;s/+.*//')"
BUILD_NUMBER="$(grep -E '^version:' "$APP_DIR/pubspec.yaml" | sed 's/.*+//')"
[ -n "$VERSION" ] || fail "Could not read version from pubspec.yaml."
APPIMAGE_NAME="ROVENTIS-RETAIL-${VERSION}-LINUX-x86_64.AppImage"
RELEASE_DIR="${OUTPUT_DIR:-$REPO_ROOT/dist/releases/${VERSION}+${BUILD_NUMBER}}"
LINUX_DIR="$RELEASE_DIR/linux"
say "ROVENTIS RETAIL $VERSION+$BUILD_NUMBER — Linux AppImage build"

# Cross-check against the Windows launcher version (unified release).
LAUNCHER_VERSION="$(grep -E 'Version = ' "$REPO_ROOT/tools/portable-launcher/Launcher.cs" | sed 's/.*"\([0-9.]*\)".*/\1/')"
if [ "$LAUNCHER_VERSION" != "$VERSION" ]; then
  warn "Windows launcher version ($LAUNCHER_VERSION) != pubspec version ($VERSION); the two releases would not match."
fi

# --- 2. Prerequisites --------------------------------------------------------
# Flutter is commonly installed at ~/flutter without being on PATH.
if ! command -v flutter >/dev/null 2>&1; then
  for candidate in "$HOME/flutter/bin" /opt/flutter/bin; do
    if [ -x "$candidate/flutter" ]; then
      export PATH="$candidate:$PATH"
      break
    fi
  done
fi
for tool in flutter dart cmake ninja pkg-config; do
  command -v "$tool" >/dev/null 2>&1 || fail "Missing required tool: $tool"
done
pkg-config --exists gtk+-3.0 || fail "GTK 3 development files missing (install libgtk-3-dev)."

# appimagetool: $APPIMAGETOOL, PATH, or download the continuous build.
APPIMAGETOOL="${APPIMAGETOOL:-}"
if [ -z "$APPIMAGETOOL" ] && command -v appimagetool >/dev/null 2>&1; then
  APPIMAGETOOL="$(command -v appimagetool)"
fi
if [ -z "$APPIMAGETOOL" ]; then
  TOOLS_DIR="$REPO_ROOT/build/tools"
  mkdir -p "$TOOLS_DIR"
  CANDIDATE="$TOOLS_DIR/appimagetool-x86_64.AppImage"
  if [ ! -x "$CANDIDATE" ]; then
    say "Downloading appimagetool (continuous build, MIT)..."
    command -v curl >/dev/null 2>&1 || fail "curl is required to download appimagetool."
    curl -sSL --max-time 300 -o "$CANDIDATE" \
      https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage \
      || fail "appimagetool download failed."
    chmod +x "$CANDIDATE"
  fi
  # No FUSE on minimal systems: extract and run the AppRun directly.
  if [ ! -x "$TOOLS_DIR/squashfs-root/AppRun" ]; then
    (cd "$TOOLS_DIR" && "$CANDIDATE" --appimage-extract >/dev/null 2>&1) \
      || fail "Could not extract appimagetool."
  fi
  APPIMAGETOOL="$TOOLS_DIR/squashfs-root/AppRun"
fi
say "appimagetool: $APPIMAGETOOL"

# --- 3. Checks ----------------------------------------------------------------
cd "$APP_DIR"
export TMPDIR="${TMPDIR:-$HOME/tmp-flutter}"
mkdir -p "$TMPDIR"
say "Format check..."
dart format --set-exit-if-changed lib test
say "Static analysis..."
flutter analyze
if [ "$SKIP_TESTS" -eq 0 ]; then
  say "Test suite..."
  flutter test
else
  warn "Tests skipped (--skip-tests)."
fi

# --- 4. Build -----------------------------------------------------------------
say "Building Flutter Linux release..."
flutter build linux --release

BUNDLE="$APP_DIR/build/linux/x64/release/bundle"
for f in "$BUNDLE/roventis_retail" "$BUNDLE/lib/libflutter_linux_gtk.so" \
         "$BUNDLE/data/flutter_assets" "$BUNDLE/data/icudtl.dat"; do
  [ -e "$f" ] || fail "Missing release file: $f"
done
say "Release bundle OK: $(du -sh "$BUNDLE" | cut -f1)"

# --- 5. Assemble the AppDir ---------------------------------------------------
APPDIR="$BUILD_DIR/AppDir"
rm -rf "$APPDIR"
mkdir -p "$APPDIR/usr/bin" "$APPDIR/usr/share/applications" \
         "$APPDIR/usr/share/icons/hicolor/256x256/apps"
cp "$BUNDLE/roventis_retail" "$APPDIR/usr/bin/"
cp -r "$BUNDLE/lib" "$APPDIR/usr/bin/"
cp -r "$BUNDLE/data" "$APPDIR/usr/bin/"
cp "$PACKAGING_DIR/roventis-retail.desktop" "$APPDIR/usr/share/applications/"
cp "$PACKAGING_DIR/roventis-retail.desktop" "$APPDIR/roventis-retail.desktop"
cp "$PACKAGING_DIR/roventis-retail.png" "$APPDIR/usr/share/icons/hicolor/256x256/apps/roventis-retail.png"
cp "$PACKAGING_DIR/roventis-retail.png" "$APPDIR/roventis-retail.png"
cp "$PACKAGING_DIR/AppRun" "$APPDIR/AppRun"
chmod +x "$APPDIR/AppRun" "$APPDIR/usr/bin/roventis_retail"
[ -x "$APPDIR/usr/bin/roventis_retail" ] || fail "AppDir binary is not executable."
# AppImages are run by other users: every file must be world-readable and
# every directory world-executable, or appimagetool refuses to package.
chmod -R a+rX "$APPDIR"

# --- 6. Build the AppImage ----------------------------------------------------
mkdir -p "$LINUX_DIR"
APPIMAGE_PATH="$LINUX_DIR/$APPIMAGE_NAME"
rm -f "$APPIMAGE_PATH"
say "Packaging AppImage..."
ARCH=x86_64 "$APPIMAGETOOL" --no-appstream "$APPDIR" "$APPIMAGE_PATH" \
  || fail "appimagetool failed."
chmod +x "$APPIMAGE_PATH"
[ -s "$APPIMAGE_PATH" ] || fail "AppImage is empty."
say "AppImage: $(du -h "$APPIMAGE_PATH" | cut -f1)"

# --- 7. Checksums + shared release metadata ----------------------------------
(cd "$LINUX_DIR" && sha256sum "$APPIMAGE_NAME" > SHA256SUMS.txt)
cp "$REPO_ROOT/docs/release/0.3.0-release-notes.md" "$RELEASE_DIR/RELEASE_NOTES.md"
cp "$REPO_ROOT/CHANGELOG.md" "$RELEASE_DIR/CHANGELOG.md"
cp "$REPO_ROOT/docs/release/third-party-licenses.md" "$RELEASE_DIR/LICENSES.md"
{
  echo "ROVENTIS RETAIL $VERSION+$BUILD_NUMBER — release manifest"
  echo "Built: $(date -u +%Y-%m-%dT%H:%M:%SZ) on $(uname -s) $(uname -m)"
  echo "Source HEAD: $(cd "$REPO_ROOT" && git rev-parse HEAD 2>/dev/null || echo unknown)"
  echo "Flutter: $(flutter --version 2>/dev/null | head -1)"
  echo
  echo "Linux:   linux/$APPIMAGE_NAME  sha256 $(sha256sum "$APPIMAGE_PATH" | cut -d' ' -f1)"
  echo "Windows: windows/ROVENTIS-RETAIL-${VERSION}-PORTABLE.exe  (NOT BUILT HERE — build on Windows with scripts/build_portable_windows.ps1; this is the filename that script produces)"
} > "$RELEASE_DIR/RELEASE_MANIFEST.txt"
{
  echo "ROVENTIS RETAIL $VERSION+$BUILD_NUMBER — build environment (Linux)"
  echo "OS: $(uname -srvmo) ($(lsb_release -ds 2>/dev/null || grep PRETTY_NAME /etc/os-release | cut -d= -f2))"
  echo "Flutter: $(flutter --version 2>/dev/null | head -1)"
  echo "Dart: $(dart --version 2>&1 | head -1)"
  echo "CMake: $(cmake --version | head -1)"
  echo "Ninja: $(ninja --version)"
  echo "GTK: $(pkg-config --modversion gtk+-3.0)"
  echo "appimagetool: $("$APPIMAGETOOL" --version 2>&1 | head -1)"
  echo "Build date (UTC): $(date -u +%Y-%m-%dT%H:%M:%SZ)"
} > "$RELEASE_DIR/BUILD_ENVIRONMENT.md"

# --- 8. Launch smoke test -----------------------------------------------------
if command -v xvfb-run >/dev/null 2>&1; then
  say "Smoke test: launching under Xvfb..."
  SMOKE_HOME="$BUILD_DIR/smoke-home"
  rm -rf "$SMOKE_HOME" "$BUILD_DIR/smoke-extract"
  mkdir -p "$SMOKE_HOME"
  SMOKE_DB="$SMOKE_HOME/.local/share/roventis-retail/database/roventis_retail.db"
  # AppImages need FUSE to mount. Hosts without /dev/fuse (e.g. this VM)
  # cannot mount one, so the extracted AppImage is tested instead — same
  # payload, same AppRun. Extraction succeeding is itself a check.
  SMOKE_TARGET="$APPIMAGE_PATH"
  if [ ! -e /dev/fuse ]; then
    warn "No /dev/fuse on this host: smoke-testing the extracted AppImage instead of the mounted one."
    (cd "$BUILD_DIR" && "$APPIMAGE_PATH" --appimage-extract >/dev/null 2>&1) \
      || fail "AppImage extraction failed."
    mv "$BUILD_DIR/squashfs-root" "$BUILD_DIR/smoke-extract"
    SMOKE_TARGET="$BUILD_DIR/smoke-extract/AppRun"
  fi
  xvfb-run -a env HOME="$SMOKE_HOME" XDG_DATA_HOME="$SMOKE_HOME/.local/share" \
    "$SMOKE_TARGET" >"$BUILD_DIR/smoke.log" 2>&1 &
  SMOKE_PID=$!
  # Readiness is the seeded database (12 demo products), not mere file
  # existence: SQLite creates the file before schema creation + seeding
  # finish, so a file check alone kills the app mid-migration.
  smoke_ready() {
    [ -f "$SMOKE_DB" ] || return 1
    if command -v sqlite3 >/dev/null 2>&1; then
      local count
      count="$(sqlite3 "$SMOKE_DB" 'SELECT COUNT(*) FROM products;' 2>/dev/null)" || return 1
      [ "$count" = "12" ]
    else
      sleep 10
      [ -s "$SMOKE_DB" ]
    fi
  }
  WAITED=0
  while [ $WAITED -lt 60 ]; do
    smoke_ready && break
    sleep 1
    WAITED=$((WAITED + 1))
  done
  # Single-instance gate, checked WHILE the app is still running: a
  # second process must not be able to take the data-directory lock.
  # lock_probe.dart exits 2 with LOCKED when the lock is held, 0 when
  # it could acquire it. NOTE: the probe's success code is 2, so the
  # call must not run bare under `set -e` — a bare non-zero exit would
  # abort the script before PROBE_CODE is read. The `||` assignment
  # captures the code and keeps the script alive.
  # (The guard holds the lock on a raw OS fd via dart:ffi — see
  # lib/core/storage/single_instance_guard.dart — so it survives the
  # AOT compiler; no widget-tree or static-field lifetime tricks.)
  if [ -f "$APP_DIR/test/helpers/lock_probe.dart" ]; then
    PROBE_CODE=0
    (cd "$APP_DIR" && dart test/helpers/lock_probe.dart \
      "$SMOKE_HOME/.local/share/roventis-retail" >/dev/null 2>&1) || PROBE_CODE=$?
    if [ "$PROBE_CODE" -eq 2 ]; then
      say "Smoke test: single-instance lock is held while the app runs."
    else
      kill "$SMOKE_PID" 2>/dev/null || true
      pkill -x roventis_retail 2>/dev/null || true
      fail "Smoke test FAILED: single-instance lock is NOT held (probe exit $PROBE_CODE) — a second instance could open the same database."
    fi
  fi
  kill "$SMOKE_PID" 2>/dev/null || true
  pkill -x roventis_retail 2>/dev/null || true
  wait "$SMOKE_PID" 2>/dev/null || true
  if smoke_ready; then
    say "Smoke test PASSED: app launched, database created and seeded."
  else
    fail "Smoke test FAILED: database was not seeded within 60s (see $BUILD_DIR/smoke.log)."
  fi
else
  warn "xvfb-run not found; skipping launch smoke test."
fi

say "Done."
say "AppImage: $APPIMAGE_PATH"
say "SHA-256:  $(sha256sum "$APPIMAGE_PATH" | cut -d' ' -f1)"
say "Release dir: $RELEASE_DIR"
say "Windows build (on a Windows machine): powershell -NoProfile -ExecutionPolicy Bypass -File scripts\\build_portable_windows.ps1"
