#Requires -Version 5.1
<#
.SYNOPSIS
  Builds the ROVENTIS RETAIL portable Windows release:
  a single self-extracting EXE that needs no Flutter, Dart, or installer.

.DESCRIPTION
  Pipeline:
    1. Pre-flight checks (Windows OS, Flutter/Dart, CMake, Visual Studio
       Build Tools with MSVC + Windows SDK, .NET Framework csc.exe).
    2. flutter pub get, dart format check, flutter analyze, flutter test.
    3. flutter build windows --release.
    4. Validates the release directory (exe, flutter_windows.dll,
       flutter_assets, icudtl.dat, plugin DLLs).
    5. Stages the payload (exe renamed to ROVENTIS-RETAIL.exe), writes a
       SHA-256 manifest, and zips it.
    6. Compiles tools/portable-launcher/Launcher.cs with csc.exe, embedding
       the payload ZIP as a resource -> the single portable EXE.
    7. Verifies the EXE (exists, non-empty, starts and exits 0 with
       --version), writes SHA256SUMS.txt, and copies the release docs.
    8. Preserves the raw Flutter release directory as an internal artifact.

  No administrator rights are required. The script writes only under the
  repository (dist\, build\portable\) and %TEMP%. Paths with spaces and
  Unicode characters are supported (-LiteralPath throughout).

  This script is NOT a fake: it never renames an archive to .exe. The
  output EXE is a real compiled launcher with the application embedded.

.PARAMETER SkipTests
  Skip `flutter test` (faster rebuilds). Formatting, analysis, and the
  Windows build still run.

.PARAMETER OutputDir
  Where the distributable is written. Default: <repo>\dist\windows.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\build_portable_windows.ps1

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\build_portable_windows.ps1 -SkipTests
#>

param(
    [switch]$SkipTests,
    [string]$OutputDir = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
function Write-Step {
    param([string]$Message)
    $ts = Get-Date -Format 'HH:mm:ss'
    Write-Host "[$ts] $Message"
}

function Fail {
    param([string]$Message)
    Write-Host ""
    Write-Host "ERROR: $Message" -ForegroundColor Red
    exit 1
}

# Runs a native command and throws when its exit code is non-zero.
# (PowerShell does not throw for native failures on its own.)
function Invoke-Native {
    param(
        [string]$FilePath,
        [string[]]$Arguments,
        [string]$WorkingDirectory = ""
    )
    $display = "$FilePath $($Arguments -join ' ')"
    Write-Step "  > $display"
    $oldLocation = Get-Location
    try {
        if ($WorkingDirectory -ne "") { Set-Location -LiteralPath $WorkingDirectory }
        & $FilePath @Arguments
        if ($LASTEXITCODE -ne 0) {
            throw "Command failed with exit code $LASTEXITCODE : $display"
        }
    }
    finally {
        Set-Location -LiteralPath $oldLocation
    }
}

function Test-Command {
    param([string]$Name)
    return ($null -ne (Get-Command $Name -ErrorAction SilentlyContinue))
}

# ---------------------------------------------------------------------------
# 1. Pre-flight: this script only runs on Windows.
# ---------------------------------------------------------------------------
if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Win32NT) {
    Fail "This script must run on Windows 10/11 x64. It was started on $([System.Environment]::OSVersion.Platform). Run it on the Windows development machine (see docs/release/windows-portable-build.md)."
}

$RepoRoot = (Get-Item $PSScriptRoot).Parent.FullName
$AppDir = Join-Path $RepoRoot 'apps\retail_app'
$LauncherCs = Join-Path $RepoRoot 'tools\portable-launcher\Launcher.cs'
$AppIcon = Join-Path $AppDir 'windows\runner\resources\app_icon.ico'

if ($OutputDir -eq "") { $OutputDir = Join-Path $RepoRoot 'dist\windows' }
$StagingRoot = Join-Path $AppDir 'build\portable'
$PayloadZip = Join-Path $StagingRoot 'payload.zip'
$PortableExeName = ''
$Version = ''

Write-Step "ROVENTIS RETAIL portable Windows build"
Write-Step "Repo root : $RepoRoot"
Write-Step "Output dir: $OutputDir"

# ---------------------------------------------------------------------------
# 2. Pre-flight: tooling.
# ---------------------------------------------------------------------------
Write-Step "Checking prerequisites..."

if (-not (Test-Command 'flutter')) {
    Fail "Flutter is not on PATH. Install Flutter 3.35.7 (see docs/release/windows-portable-build.md) and re-run from a terminal where `flutter doctor` works."
}
if (-not (Test-Command 'dart')) {
    Fail "Dart is not on PATH (it ships with Flutter). Check the Flutter installation."
}

# CMake: on PATH, or the copy bundled with Visual Studio.
$cmake = $null
if (Test-Command 'cmake') { $cmake = 'cmake' }
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
if ($null -eq $cmake -and (Test-Path -LiteralPath $vswhere)) {
    $vsCmake = & $vswhere -latest -products * -find 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe' 2>$null
    if ($vsCmake) { $cmake = $vsCmake.Trim() }
}
if ($null -eq $cmake) {
    Fail "CMake was not found. Install Visual Studio 2022 Build Tools with the 'Desktop development with C++' workload (it bundles CMake), or put cmake.exe on PATH."
}

# Visual Studio Build Tools with MSVC (cl.exe) + Windows SDK.
if (-not (Test-Path -LiteralPath $vswhere)) {
    Fail "vswhere.exe was not found at $vswhere. Install Visual Studio 2022 Build Tools with the 'Desktop development with C++' workload."
}
$clExe = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -find 'VC\Tools\MSVC\*\bin\Hostx64\x64\cl.exe' 2>$null
if (-not $clExe) {
    Fail "MSVC (cl.exe) was not found. Install Visual Studio 2022 Build Tools with the 'Desktop development with C++' workload, including the MSVC v143 toolset."
}
Write-Step "  MSVC: $($clExe.Trim())"
$sdkRoot = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots' -ErrorAction SilentlyContinue
if ($null -eq $sdkRoot -or [string]::IsNullOrEmpty($sdkRoot.KitsRoot10)) {
    Fail "Windows SDK 10 was not found. Install it via the Visual Studio Installer ('Windows 10 SDK' / 'Windows 11 SDK')."
}
Write-Step "  Windows SDK: $($sdkRoot.KitsRoot10)"

# .NET Framework csc.exe (ships with Windows; no SDK needed).
$csc = $null
foreach ($candidate in @(
    (Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'),
    (Join-Path $env:SystemRoot 'Microsoft.NET\Framework\v4.0.30319\csc.exe')
)) {
    if (Test-Path -LiteralPath $candidate) { $csc = $candidate; break }
}
if ($null -eq $csc) {
    Fail "csc.exe was not found. The .NET Framework 4.7.2+ compiler ships with Windows 10/11; enable the .NET Framework 4.8 feature (Windows Features) and re-run."
}
$netRelease = (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full' -ErrorAction SilentlyContinue).Release
if ($null -eq $netRelease -or $netRelease -lt 461808) {
    Fail ".NET Framework 4.7.2 or later is required (registry Release >= 461808). Install it from Microsoft and re-run."
}
$compressionDll = Join-Path (Split-Path $csc -Parent) 'System.IO.Compression.dll'
if (-not (Test-Path -LiteralPath $compressionDll)) {
    Fail "System.IO.Compression.dll was not found next to csc.exe ($compressionDll). Repair the .NET Framework installation."
}
Write-Step "  csc.exe: $csc"

# ---------------------------------------------------------------------------
# 3. Version consistency: pubspec.yaml vs Launcher.cs.
# ---------------------------------------------------------------------------
$pubspec = Get-Content -LiteralPath (Join-Path $AppDir 'pubspec.yaml') -Raw
if ($pubspec -notmatch '(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+') {
    Fail "Could not read the version from apps/retail_app/pubspec.yaml."
}
$Version = $Matches[1]
$PortableExeName = "ROVENTIS-RETAIL-$Version-PORTABLE.exe"
$launcherSource = Get-Content -LiteralPath $LauncherCs -Raw
if ($launcherSource -notmatch 'private const string Version = "([^"]+)";') {
    Fail "Could not read the Version constant from tools/portable-launcher/Launcher.cs."
}
if ($Matches[1] -ne $Version) {
    Fail "Version mismatch: pubspec.yaml says $Version but Launcher.cs says $($Matches[1]). Update the launcher constant and re-run."
}
Write-Step "Version: $Version (pubspec.yaml and Launcher.cs agree)"

# ---------------------------------------------------------------------------
# 4. Flutter checks + tests.
# ---------------------------------------------------------------------------
Write-Step "Running flutter pub get..."
Invoke-Native -FilePath 'flutter' -Arguments @('pub', 'get') -WorkingDirectory $AppDir

Write-Step "Checking formatting (dart format --set-exit-if-changed)..."
Invoke-Native -FilePath 'dart' -Arguments @('format', '--set-exit-if-changed', 'lib', 'test') -WorkingDirectory $AppDir

Write-Step "Running flutter analyze..."
Invoke-Native -FilePath 'flutter' -Arguments @('analyze') -WorkingDirectory $AppDir

if (-not $SkipTests) {
    Write-Step "Running the full test suite (flutter test)..."
    Invoke-Native -FilePath 'flutter' -Arguments @('test') -WorkingDirectory $AppDir
}
else {
    Write-Step "Skipping flutter test (-SkipTests)."
}

# ---------------------------------------------------------------------------
# 5. Windows release build.
# ---------------------------------------------------------------------------
Write-Step "Building the Windows release (flutter build windows --release)..."
Invoke-Native -FilePath 'flutter' -Arguments @('build', 'windows', '--release') -WorkingDirectory $AppDir

$ReleaseDir = Join-Path $AppDir 'build\windows\x64\runner\Release'
$ReleaseExe = Join-Path $ReleaseDir 'roventis_retail.exe'
$requiredFiles = @(
    'roventis_retail.exe',
    'flutter_windows.dll',
    (Join-Path 'data' 'flutter_assets'),
    (Join-Path 'data' 'icudtl.dat')
)
Write-Step "Validating the release directory: $ReleaseDir"
foreach ($required in $requiredFiles) {
    $path = Join-Path $ReleaseDir $required
    if (-not (Test-Path -LiteralPath $path)) {
        Fail "Required runtime file is missing from the release directory: $required"
    }
}
$dlls = Get-ChildItem -LiteralPath $ReleaseDir -Filter '*.dll' -File
Write-Step "  Release OK: roventis_retail.exe + flutter_windows.dll + $($dlls.Count) DLL(s) + data/flutter_assets + data/icudtl.dat"

# ---------------------------------------------------------------------------
# 6. Stage the payload and write the SHA-256 manifest.
# ---------------------------------------------------------------------------
Write-Step "Staging the portable payload..."
$StagingDir = Join-Path $StagingRoot $Version
if (Test-Path -LiteralPath $StagingRoot) { Remove-Item -LiteralPath $StagingRoot -Recurse -Force }
New-Item -ItemType Directory -Force -Path $StagingDir | Out-Null
Copy-Item -Path (Join-Path $ReleaseDir '*') -Destination $StagingDir -Recurse -Force
$StagedExe = Join-Path $StagingDir 'roventis_retail.exe'
$PortableRuntimeExe = Join-Path $StagingDir 'ROVENTIS-RETAIL.exe'
Move-Item -LiteralPath $StagedExe -Destination $PortableRuntimeExe -Force

Write-Step "Writing the SHA-256 manifest..."
$manifestPath = Join-Path $StagingDir 'runtime.sha256'
$manifestLines = New-Object System.Collections.Generic.List[string]
$manifestLines.Add("# ROVENTIS RETAIL $Version runtime manifest")
$manifestLines.Add("# Generated by scripts/build_portable_windows.ps1 — do not edit by hand.")
$files = Get-ChildItem -LiteralPath $StagingDir -Recurse -File | Sort-Object FullName
foreach ($file in $files) {
    if ($file.FullName -eq $manifestPath) { continue }
    $relative = $file.FullName.Substring($StagingDir.Length + 1) -replace '\\', '/'
    $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    $manifestLines.Add("$hash  $relative")
}
[System.IO.File]::WriteAllLines($manifestPath, $manifestLines, (New-Object System.Text.UTF8Encoding($false)))
Write-Step "  Manifest: $($manifestLines.Count - 2) files"

Write-Step "Creating payload.zip..."
Add-Type -AssemblyName System.IO.Compression.FileSystem
if (Test-Path -LiteralPath $PayloadZip) { Remove-Item -LiteralPath $PayloadZip -Force }
[System.IO.Compression.ZipFile]::CreateFromDirectory($StagingDir, $PayloadZip, [System.IO.Compression.CompressionLevel]::Optimal, $false)
$zipSizeMb = [math]::Round((Get-Item -LiteralPath $PayloadZip).Length / 1MB, 1)
Write-Step "  payload.zip: $zipSizeMb MB"

# ---------------------------------------------------------------------------
# 7. Compile the launcher with the embedded payload.
# ---------------------------------------------------------------------------
Write-Step "Compiling the portable launcher (csc.exe + embedded payload)..."
if (Test-Path -LiteralPath $OutputDir) {
    # Keep previous dist/ contents except the exe we are about to replace.
    $oldExe = Join-Path $OutputDir $PortableExeName
    if (Test-Path -LiteralPath $oldExe) { Remove-Item -LiteralPath $oldExe -Force }
}
else {
    New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
}
$PortableExe = Join-Path $OutputDir $PortableExeName
$cscArgs = @(
    '/nologo', '/target:winexe', '/optimize',
    "/reference:$compressionDll",
    "/resource:$PayloadZip,payload.zip",
    "/out:$PortableExe",
    $LauncherCs
)
if (Test-Path -LiteralPath $AppIcon) {
    $cscArgs = @('/win32icon:' + $AppIcon) + $cscArgs
}
Invoke-Native -FilePath $csc -Arguments $cscArgs -WorkingDirectory $RepoRoot

# ---------------------------------------------------------------------------
# 8. Verify the output EXE.
# ---------------------------------------------------------------------------
Write-Step "Verifying the portable EXE..."
if (-not (Test-Path -LiteralPath $PortableExe)) {
    Fail "The portable EXE was not produced: $PortableExe"
}
$exeInfo = Get-Item -LiteralPath $PortableExe
if ($exeInfo.Length -lt 1MB) {
    Fail "The portable EXE is suspiciously small ($($exeInfo.Length) bytes) — the payload was probably not embedded."
}
$exeSizeMb = [math]::Round($exeInfo.Length / 1MB, 1)
Write-Step "  $PortableExeName : $exeSizeMb MB"

Write-Step "Smoke check: the launcher starts and exits 0 with --version..."
$proc = Start-Process -FilePath $PortableExe -ArgumentList '--version' -Wait -PassThru -NoNewWindow
if ($proc.ExitCode -ne 0) {
    Fail "Smoke check failed: the portable EXE exited with code $($proc.ExitCode) for --version."
}

# ---------------------------------------------------------------------------
# 9. Checksums, docs, and the preserved raw release directory.
# ---------------------------------------------------------------------------
Write-Step "Writing SHA256SUMS.txt..."
$hash = (Get-FileHash -LiteralPath $PortableExe -Algorithm SHA256).Hash.ToLowerInvariant()
$shaPath = Join-Path $OutputDir 'SHA256SUMS.txt'
[System.IO.File]::WriteAllText($shaPath, "$hash  $PortableExeName`n", (New-Object System.Text.UTF8Encoding($false)))

Write-Step "Copying release documents..."
$docCopies = @{
    (Join-Path $RepoRoot 'docs\release\0.3.0-release-notes.md') = (Join-Path $OutputDir 'RELEASE_NOTES.md')
    (Join-Path $RepoRoot 'docs\release\windows-portable-usage.md') = (Join-Path $OutputDir 'PORTABLE_USAGE.md')
    (Join-Path $RepoRoot 'docs\release\windows-portable-build.md') = (Join-Path $OutputDir 'BUILD_INSTRUCTIONS.md')
    (Join-Path $RepoRoot 'docs\release\third-party-licenses.md') = (Join-Path $OutputDir 'LICENSES.md')
}
foreach ($entry in $docCopies.GetEnumerator()) {
    if (-not (Test-Path -LiteralPath $entry.Key)) {
        Fail "Release document is missing from the repository: $($entry.Key)"
    }
    Copy-Item -LiteralPath $entry.Key -Destination $entry.Value -Force
}

Write-Step "Preserving the raw Flutter release directory..."
$internalDir = Join-Path $OutputDir 'internal\flutter-windows-release-0.3.0'
if (Test-Path -LiteralPath $internalDir) { Remove-Item -LiteralPath $internalDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $internalDir | Out-Null
Copy-Item -Path (Join-Path $ReleaseDir '*') -Destination $internalDir -Recurse -Force

# ---------------------------------------------------------------------------
# 10. Summary.
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "Portable release built successfully." -ForegroundColor Green
Write-Host "  EXE      : $PortableExe ($exeSizeMb MB)"
Write-Host "  SHA-256  : $hash"
Write-Host "  Docs     : RELEASE_NOTES.md, PORTABLE_USAGE.md, BUILD_INSTRUCTIONS.md, LICENSES.md"
Write-Host "  Internal : internal\flutter-windows-release-0.3.0\ (raw Flutter release dir)"
Write-Host ""
Write-Host "Next: verify on Windows using the checklist in docs/release/windows-portable-build.md"
Write-Host "(launch the EXE, complete a sale, restart, and confirm the data survives)."
exit 0
