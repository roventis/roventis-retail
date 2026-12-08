# Windows portable build — ROVENTIS RETAIL 0.3.0

How the single-file portable Windows release is produced, what it
contains, and how to verify it. The portable EXE is a real compiled
launcher with the Flutter application embedded — never a renamed
archive.

## Result

```text
dist/windows/
    ROVENTIS-RETAIL-0.3.0-PORTABLE.exe   <- the distributable (one file)
    RELEASE_NOTES.md
    SHA256SUMS.txt
    PORTABLE_USAGE.md
    BUILD_INSTRUCTIONS.md                <- this document
    LICENSES.md
    internal/flutter-windows-release-0.3.0/  <- raw Flutter release dir
```

## Layout at run time

```text
<folder you copied the EXE to>/
    ROVENTIS-RETAIL-0.3.0-PORTABLE.exe
    ROVENTIS-RETAIL-DATA/          <- business data (created on 1st run)
        database/roventis_retail.db
        product_images/
        backups/
        exports/
        logs/
    .runtime/                      <- extracted app runtime (hidden-able)
        0.3.0/
            ROVENTIS-RETAIL.exe
            flutter_windows.dll
            data/
            runtime.sha256         <- SHA-256 manifest of every file
```

If the folder containing the EXE is read-only, the launcher falls back
to `%LOCALAPPDATA%\RoventisRetail` for **both** `.runtime` and
`ROVENTIS-RETAIL-DATA`, tells the user once, and the app shows the
location in Settings > Data storage. See
`windows-portable-data-safety.md` for the full data rules.

## How it works

1. `scripts/build_portable_windows.ps1` (run on Windows) checks
   prerequisites, runs `flutter pub get`, the format check,
   `flutter analyze`, and the full test suite.
2. `flutter build windows --release` produces
   `apps/retail_app/build/windows/x64/runner/Release/` containing
   `roventis_retail.exe`, `flutter_windows.dll`, plugin DLLs,
   `data/flutter_assets`, and `data/icudtl.dat`.
3. The script stages that directory, renames the EXE to
   `ROVENTIS-RETAIL.exe`, writes `runtime.sha256` (SHA-256 of every
   staged file), and zips the staging directory to `payload.zip`
   (using .NET `System.IO.Compression` — no third-party archiver).
4. The script compiles `tools/portable-launcher/Launcher.cs` with
   `csc.exe` (ships with the .NET Framework — no SDK needed),
   embedding `payload.zip` as a resource. The output is the portable
   EXE, which is a genuine Windows executable.
5. On launch, the launcher (`Launcher.cs`) verifies the extracted
   runtime against `runtime.sha256` and reuses it when it verifies;
   otherwise it extracts the embedded payload to a temp directory,
   verifies it, and moves it into place. It refuses a second instance
   (named mutex), resolves the data directory, sets
   `ROVENTIS_RETAIL_DATA_DIR` for the app, launches the verified
   `ROVENTIS-RETAIL.exe`, waits, and returns its exit code.

## Why this design (and not 7-Zip SFX)

7-Zip SFX (`7zS.sfx`, LGPL — see `third-party-licenses.md`) was
evaluated first. It is free for commercial redistribution, and the
7-Zip author has confirmed no licence document must accompany it, but
its `License.txt` asks binary redistributions to reproduce the licence
notice. More importantly, a 7-Zip SFX archive **always re-extracts**
its payload on every launch — it cannot skip extraction when the
runtime is already present and valid, and its temp-folder semantics
are wrong for a portable app that must keep a persistent runtime next
to the EXE. The C# launcher uses only the .NET Framework's built-in
ZIP support (part of Windows — no third-party code is bundled at all),
verifies before extracting, and reuses a valid runtime. That satisfies
the brief's requirement for "a properly licensed self-extracting
packaging solution" with the cleanest licensing story.

## Prerequisites (Windows 10/11 x64 build machine)

| Requirement | Minimum | How the script checks it |
|---|---|---|
| Windows | 10 (21H2+) / 11, x64 | OS platform check (fails clearly elsewhere) |
| Flutter | 3.35.7 (Dart 3.9.2) | `flutter --version` via PATH |
| Visual Studio Build Tools 2022 | Desktop development with C++ workload, MSVC v143, Windows 10/11 SDK | `vswhere.exe` + `cl.exe` + SDK registry key |
| CMake | 3.14+ | on PATH or the VS-bundled copy |
| .NET Framework | 4.7.2+ (ships with Windows 10/11) | `csc.exe` + registry `Release >= 461808` |
| PowerShell | 5.1+ | `#Requires -Version 5.1` |

No administrator rights are needed to build or run. Install Flutter
from <https://docs.flutter.dev/get-started/install/windows> and the
Build Tools from
<https://visualstudio.microsoft.com/downloads/#build-tools-for-visual-studio-2022>
(select "Desktop development with C++").

## Build commands (run on Windows)

From the repository root, in PowerShell:

```powershell
# One-time: allow this script (it is not signed).
powershell -ExecutionPolicy Bypass -File scripts\build_portable_windows.ps1
```

Full run (tests included, ~3–5 minutes on a typical machine):

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build_portable_windows.ps1
```

Faster rebuild without the test suite (formatting, analysis, and the
Windows build still run):

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build_portable_windows.ps1 -SkipTests
```

Custom output directory:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build_portable_windows.ps1 -OutputDir C:\Release\Retail
```

The script exits non-zero on any failure (missing prerequisite, format
violation, analysis issue, failing test, missing runtime file, or
packaging error) and prints what went wrong.

Expected output on success:

```text
Portable release built successfully.
  EXE      : ...\dist\windows\ROVENTIS-RETAIL-0.3.0-PORTABLE.exe (XX.X MB)
  SHA-256  : <64 hex chars>
  ...
```

## Windows verification checklist

Run this on a real Windows 10/11 x64 machine (not Wine — Wine is not
Windows verification). Tick each item and record the result.

**Build machine**

- [ ] `flutter doctor -v` shows no errors for the Windows toolchain.
- [ ] The build script exits 0 and prints the success summary.
- [ ] `dist\windows\ROVENTIS-RETAIL-0.3.0-PORTABLE.exe` exists and is
      > 1 MB (the payload is embedded).
- [ ] `SHA256SUMS.txt` matches: `Get-FileHash -Algorithm SHA256
      ROVENTIS-RETAIL-0.3.0-PORTABLE.exe`.
- [ ] The launcher smoke check passes (the script runs the EXE with
      `--version` and expects exit code 0).

**First launch (clean folder, e.g. a new folder on the Desktop)**

- [ ] Double-click the EXE: the app opens (allow the SmartScreen
      prompt — the EXE is unsigned; see Limitations).
- [ ] `.runtime\0.3.0\` appears next to the EXE with
      `ROVENTIS-RETAIL.exe`, `flutter_windows.dll`, `data\`.
- [ ] `ROVENTIS-RETAIL-DATA\` appears with `database\`,
      `product_images\`, `backups\`, `exports\`, `logs\`.
- [ ] The app seeds the demo store/products on first run and the
      dashboard shows the demo inventory (₹85,642.00, 12 products).
- [ ] Settings > Data storage shows the portable data location.

**Workflows**

- [ ] Dashboard loads with real figures.
- [ ] Product catalog: browse, search, open a product.
- [ ] Barcode registry: look up a product by barcode.
- [ ] POS checkout: add products, see the GST breakdown, complete a
      cash sale; invoice number `RVT/2026-27/000001` appears.
- [ ] Split payment: cash + UPI sale completes with the reference saved.
- [ ] GST invoice calculation: salt ₹28.00 shows taxable ₹26.67,
      CGST ₹0.67, SGST ₹0.66.
- [ ] Sales history lists the sale; receipt preview renders.
- [ ] Product image loading (add an image to a product, reopen it).

**Persistence and relaunch**

- [ ] Close the app, relaunch the EXE: the sale is still in history
      and the dashboard still shows it (data survived the restart).
- [ ] Second launch is fast (the runtime is reused, not re-extracted).
- [ ] Kill the app mid-sale (Task Manager) and relaunch: the database
      opens cleanly (SQLite WAL recovery) with no corruption error.
- [ ] Copy the whole folder (EXE + data + runtime) to a second Windows
      machine or second user account and launch: the data travels with
      the folder and the app works without Flutter/Dart installed.

**Update behaviour (when a 0.3.1/0.4.0 EXE exists)**

- [ ] Replace only the EXE with the newer version and launch: a new
      `.runtime\<new-version>\` folder appears, the old one is left
      alone, and `ROVENTIS-RETAIL-DATA` (including all sales) is
      untouched.

**Keyboard and window**

- [ ] F2 focuses search, F4 opens payment, Ctrl+Enter charges,
      Esc clears search.
- [ ] Window resizes cleanly at 1280×800, 1366×768, 1920×1080.

## Known limitations

- **Not yet built or launched on Windows.** This preparation was done
  on Ubuntu: the script, launcher, and docs are written and statically
  validated there, but `flutter build windows`, the packaging run, and
  every checklist item above still need a real Windows machine. Do not
  treat this document as proof that the EXE works.
- **Unsigned EXE.** No code-signing certificate is held, so Windows
  SmartScreen shows a warning on first launch ("Windows protected your
  PC" → More info → Run anyway). Signing is a future step when a
  certificate is available.
- **Long paths.** Windows' 260-character path limit can break
  extraction if the portable folder sits in a very deep path. The
  launcher reports this clearly and asks the user to move the folder
  closer to the drive root (e.g. `C:\RoventisRetail`).
- **Single instance is per Windows session.** The mutex is
  `Local\...`, so a second user on the same machine (fast user
  switching) could start a second copy against the same data folder.
  Do not run the portable app from two sessions at once.
- **Antivirus false positives.** Unsigned, self-extracting EXEs are
  sometimes flagged heuristically. The SHA-256 in `SHA256SUMS.txt`
  lets the user confirm the file is the one that was built.

## Files

| File | Purpose |
|---|---|
| `scripts/build_portable_windows.ps1` | The build + packaging script |
| `tools/portable-launcher/Launcher.cs` | Launcher source (C# 5, no dependencies) |
| `tools/portable-launcher/Launcher.csproj` | SDK build file (`dotnet build`) |
| `tools/portable-launcher/README.md` | Launcher design, exit codes, options |
| `docs/release/windows-portable-usage.md` | End-user guide (also shipped as `PORTABLE_USAGE.md`) |
| `docs/release/windows-portable-data-safety.md` | Data preservation and update rules |
| `docs/release/0.3.0-release-notes.md` | Release notes (also shipped as `RELEASE_NOTES.md`) |
| `docs/release/third-party-licenses.md` | Dependency licences (also shipped as `LICENSES.md`) |
