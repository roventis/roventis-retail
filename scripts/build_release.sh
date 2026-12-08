#!/usr/bin/env bash
# ROVENTIS RETAIL — unified release entry point.
#
# Runs the native build for THIS host OS. A Linux host builds the Linux
# AppImage; a Windows host must run the PowerShell script instead (this
# entry point cannot build a genuine Windows EXE from Linux, and it does
# not pretend otherwise).
#
#   Linux:   scripts/build_release.sh [--skip-tests]
#   Windows: powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build_portable_windows.ps1
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

case "$(uname -s)" in
  Linux)
    exec "$SCRIPT_DIR/build_linux_portable.sh" "$@"
    ;;
  MINGW*|MSYS*|CYGWIN*)
    echo "On Windows, run the native PowerShell build instead:"
    echo "  powershell -NoProfile -ExecutionPolicy Bypass -File scripts\\build_portable_windows.ps1"
    exit 1
    ;;
  Darwin)
    echo "macOS is not a ROVENTIS RETAIL target."
    exit 1
    ;;
  *)
    echo "Unsupported OS: $(uname -s)"
    exit 1
    ;;
esac
