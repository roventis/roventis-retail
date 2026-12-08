# Third-party licences — ROVENTIS RETAIL portable release

This file lists the third-party components that are redistributed with
(or used to build) the portable Windows release, and the licence each
one is distributed under. ROVENTIS RETAIL itself is released under the
MIT License — see `LICENSE` at the repository root. The portable
launcher (`tools/portable-launcher/Launcher.cs`) is original project
source under the same MIT licence.

## Runtime components (shipped inside the portable EXE)

| Component | Licence | Notes |
|---|---|---|
| Flutter engine + framework (`flutter_windows.dll`, `data/flutter_assets`, `data/icudtl.dat`) | BSD 3-clause | Built from the Flutter SDK as part of `flutter build windows`. The engine is redistributable; see <https://github.com/flutter/flutter/blob/main/LICENSE>. |
| Dart runtime (embedded in the Flutter app) | BSD 3-clause | See <https://github.com/dart-lang/sdk/blob/main/LICENSE>. |
| SQLite (via the `sqlite3` / `sqlite3_flutter_libs` packages) | Public domain | SQLite itself is public domain; the Dart bindings are BSD/MIT — see the package licences in `pubspec.lock`. |
| ICU data (`icudtl.dat`) | ICU / Unicode licence | Unicode-licensed data file shipped by Flutter. |
| Plugin DLLs (e.g. `path_provider`, `file_picker` native parts) | BSD / MIT (per plugin) | Each Flutter plugin carries its own licence; all are permissive. No GPL/LGPL plugin code is bundled. |

## Build-time components (used to produce the EXE, not shipped in it)

| Component | Licence | Notes |
|---|---|---|
| Flutter SDK 3.35.7 / Dart 3.9.2 | BSD 3-clause | Build tool only. |
| Visual Studio Build Tools 2022 (MSVC, Windows SDK, CMake) | Microsoft proprietary (free Build Tools licence) | Build tool only; its output (the compiled app) is ours to distribute. |
| .NET Framework 4.7.2+ (`csc.exe`, `System.IO.Compression`) | Microsoft proprietary (part of Windows) | Build tool + runtime library. The launcher is compiled against the Framework that ships with Windows; no .NET code is bundled beyond the Framework's own libraries, which are part of the OS. |
| PowerShell 5.1+ (build script host) | Microsoft proprietary (part of Windows) | Build tool only. |

## Evaluated but NOT used

| Component | Licence | Why not used |
|---|---|---|
| 7-Zip SFX modules (`7zS.sfx` / `7zSD.sfx`, 7-Zip Extra package) | GNU LGPL 2.1 (+ AES code licence) | 7-Zip is free for commercial use and its author has confirmed no licence document must accompany SFX distributions, although `License.txt` asks binary redistributions to reproduce the licence notice. It was not used because a 7-Zip SFX archive always re-extracts its payload on every launch and cannot reuse an already-valid runtime — see `docs/release/windows-portable-build.md`. If it is adopted later, include the 7-Zip `License.txt` notice in the distribution and record the SFX module version used. |

## What this means for redistribution

- The portable EXE may be copied freely: every component inside it
  is under a permissive licence (BSD/MIT/public domain) or is part of
  Windows itself.
- No source-code disclosure is required for the Flutter/Dart/SQLite
  components, and no copyleft code is included.
- Keep this file (`LICENSES.md`) with the distribution.
