# Portable launcher — ROVENTIS RETAIL

A single-file, dependency-free C# launcher for the portable Windows
release. It is **not** an installer: it never writes to Program Files,
never touches the registry, and never requires administrator rights.

## What it does

1. Finds the portable base directory — the folder containing the
   portable EXE when writable, otherwise `%LOCALAPPDATA%\RoventisRetail`
   (the user is told once via a notice; the app also shows the location
   in Settings > Data storage).
2. Prepares `<base>\ROVENTIS-RETAIL-DATA` (database, product_images,
   backups, exports, logs) and passes it to the app via the
   `ROVENTIS_RETAIL_DATA_DIR` environment variable.
3. Verifies the extracted runtime `<base>\.runtime\0.3.0\` by SHA-256
   against `runtime.sha256`. If it verifies, the runtime is reused;
   otherwise the embedded `payload.zip` is extracted to a temp
   directory, verified, and moved into place. A failed or interrupted
   extraction only leaves a stale `.tmp` directory, cleaned up on the
   next launch.
4. Refuses to start a second instance while one is running (named
   mutex), so two processes can never write to the same database.
5. Launches the verified `ROVENTIS-RETAIL.exe` with the runtime
   directory as its working directory, waits, and returns the app's
   exit code.

The launcher only ever starts the hash-verified runtime EXE. It never
executes anything from the business data directory.

## Source

- `Launcher.cs` — the whole launcher (C# 5 on purpose: the csc.exe
  that ships with the .NET Framework only supports C# 5 features).
- `Launcher.csproj` — SDK build file (`dotnet build`), for developers
  and for syntax-checking on non-Windows hosts. It does **not** embed
  the payload; the production build uses the script below.

## Production build

`scripts/build_portable_windows.ps1` (run on Windows) compiles the
launcher with csc.exe and embeds the Flutter release payload:

```powershell
csc.exe /nologo /target:winexe /optimize `
  /win32icon:apps\retail_app\windows\runner\resources\app_icon.ico `
  /resource:payload.zip,payload.zip `
  /out:dist\windows\ROVENTIS-RETAIL-0.3.0-PORTABLE.exe `
  tools\portable-launcher\Launcher.cs
```

The script verifies the `Version` constant in `Launcher.cs` matches
`pubspec.yaml` before compiling.

## Exit codes

| Code | Meaning |
|-----:|---------|
| 0 | The app exited normally (the launcher returns the app's exit code) |
| 1 | Runtime extraction or integrity verification failed |
| 2 | ROVENTIS RETAIL is already running |
| 3 | No writable data directory could be prepared |
| 4 | The verified application could not be started |
| 5 | Invalid command-line usage |

## Options

- `--data-dir <path>` — use a different data directory (for testing
  or multi-shop setups). Overrides the portable/fallback resolution.
- `--version` — print the launcher version and exit.
- `--help` — print usage and exit.
