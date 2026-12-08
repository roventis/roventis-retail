// ROVENTIS RETAIL — portable launcher.
//
// A single-file, dependency-free launcher for the portable Windows
// release. It is compiled with the C# compiler that ships with the
// .NET Framework (csc.exe) — no SDK, no NuGet packages, no third-party
// code — and the Flutter runtime is embedded into the final EXE as a
// ZIP resource by scripts/build_portable_windows.ps1.
//
// Behaviour:
//   1. Resolves the portable base directory: the folder containing this
//      EXE when it is writable, otherwise %LOCALAPPDATA%\RoventisRetail
//      (the user is told once, and the app shows the location in
//      Settings > Data storage).
//   2. Resolves the data directory (<base>\ROVENTIS-RETAIL-DATA) and
//      passes it to the app via ROVENTIS_RETAIL_DATA_DIR. The database
//      never lives inside the runtime or a temp directory.
//   3. Verifies the extracted runtime (<base>\.runtime\<version>\) by
//      SHA-256 against runtime.sha256. When it verifies, the runtime is
//      reused as-is; otherwise the embedded payload is extracted to a
//      temporary directory, verified, and moved into place atomically.
//      Interrupted extraction only ever leaves a stale .tmp directory,
//      which is cleaned up on the next launch.
//   4. Prevents duplicate instances with a named mutex.
//   5. Launches the verified runtime EXE with the runtime directory as
//      its working directory, waits for it, and returns its exit code.
//
// The launcher only ever starts the hash-verified runtime EXE from the
// versioned runtime directory. It never executes anything from the
// business data directory.
//
// Written in C# 5 on purpose: the csc.exe that ships with the .NET
// Framework only supports C# 5 language features (no string
// interpolation, no null-conditional operators, no expression-bodied
// members). Keep it that way.

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Threading;

internal static class Launcher
{
    // ------------------------------------------------------------------
    // Constants. Version MUST match pubspec.yaml — the build script
    // verifies this before compiling.
    // ------------------------------------------------------------------
    private const string Version = "0.3.0";
    private const string RuntimeExeName = "ROVENTIS-RETAIL.exe";
    private const string PayloadResourceName = "payload.zip";
    private const string ManifestFileName = "runtime.sha256";
    private const string DataDirEnvVar = "ROVENTIS_RETAIL_DATA_DIR";
    private const string DataFolderName = "ROVENTIS-RETAIL-DATA";
    private const string RuntimeFolderName = ".runtime";
    private const string FallbackRootName = "RoventisRetail";
    private const string MutexName = "Local\\RoventisRetailPortable030";

    // Exit codes (also documented in docs/release/windows-portable-build.md).
    private const int ExitOk = 0;
    private const int ExitExtractionFailed = 1;
    private const int ExitAlreadyRunning = 2;
    private const int ExitDataDirUnavailable = 3;
    private const int ExitLaunchFailed = 4;
    private const int ExitUsageError = 5;

    private static Mutex _instanceMutex;

    // ------------------------------------------------------------------
    // Entry point.
    // ------------------------------------------------------------------
    private static int Main(string[] args)
    {
        string dataDirOverride = null;
        for (int i = 0; i < args.Length; i++)
        {
            if (args[i] == "--data-dir")
            {
                if (i + 1 >= args.Length)
                {
                    ShowError("The --data-dir option needs a directory path.");
                    return ExitUsageError;
                }
                dataDirOverride = args[i + 1];
                i++;
            }
            else if (args[i] == "--version")
            {
                Console.WriteLine("ROVENTIS RETAIL portable launcher " + Version);
                return ExitOk;
            }
            else if (args[i] == "--help")
            {
                Console.WriteLine("Usage: ROVENTIS-RETAIL-" + Version +
                    "-PORTABLE.exe [--data-dir <path>]");
                return ExitOk;
            }
            else
            {
                ShowError("Unknown option: " + args[i]);
                return ExitUsageError;
            }
        }

        string launcherPath;
        try
        {
            launcherPath = Assembly.GetExecutingAssembly().Location;
        }
        catch (Exception ex)
        {
            return Fail("Could not determine the launcher location: " + ex.Message,
                ExitLaunchFailed);
        }

        string exeDir = Path.GetDirectoryName(launcherPath);

        // Single instance: hold the mutex for the whole lifetime of the
        // launcher (it waits for the app), so a second launch is refused
        // instead of starting a duplicate app against the same database.
        bool createdNew;
        try
        {
            _instanceMutex = new Mutex(true, MutexName, out createdNew);
        }
        catch (Exception ex)
        {
            return Fail("Could not check for a running instance: " + ex.Message,
                ExitLaunchFailed);
        }
        if (!createdNew)
        {
            ShowInfo("ROVENTIS RETAIL is already running.");
            return ExitAlreadyRunning;
        }

        // Resolve the portable base: beside the EXE when writable,
        // otherwise %LOCALAPPDATA%\RoventisRetail (data + runtime both
        // move there together, so the layout stays consistent).
        string portableBase;
        bool usingFallback;
        try
        {
            portableBase = ResolvePortableBase(exeDir, out usingFallback);
        }
        catch (Exception ex)
        {
            return Fail("Could not determine a writable location for the " +
                "application data: " + ex.Message, ExitDataDirUnavailable);
        }

        string dataDir;
        try
        {
            dataDir = ResolveDataDirectory(portableBase, dataDirOverride);
        }
        catch (Exception ex)
        {
            return Fail("Could not prepare the data directory: " + ex.Message,
                ExitDataDirUnavailable);
        }

        if (usingFallback)
        {
            NotifyFallbackOnce(dataDir);
        }

        string runtimeDir = Path.Combine(portableBase, RuntimeFolderName, Version);
        string runtimeExe = Path.Combine(runtimeDir, RuntimeExeName);

        try
        {
            CleanStaleTempDirs(Path.Combine(portableBase, RuntimeFolderName));
            if (!VerifyRuntime(runtimeDir))
            {
                ExtractRuntime(portableBase, runtimeDir);
            }
        }
        catch (PathTooLongException)
        {
            return Fail("The portable folder path is too long. Move the " +
                "ROVENTIS RETAIL folder closer to the drive root (for " +
                "example C:\\RoventisRetail) and try again.",
                ExitExtractionFailed);
        }
        catch (Exception ex)
        {
            return Fail("The application runtime could not be prepared: " +
                ex.Message + "\n\nYour business data was not touched. " +
                "Try running the portable EXE again; if the problem " +
                "persists, delete the '" + RuntimeFolderName +
                "' folder next to the EXE and try again.",
                ExitExtractionFailed);
        }

        int childExit;
        try
        {
            childExit = Launch(runtimeExe, runtimeDir, dataDir);
        }
        catch (Exception ex)
        {
            return Fail("The application could not be started: " + ex.Message,
                ExitLaunchFailed);
        }

        return childExit;
    }

    // ------------------------------------------------------------------
    // Directory resolution.
    // ------------------------------------------------------------------
    private static string ResolvePortableBase(string exeDir, out bool fallback)
    {
        fallback = false;
        if (IsWritable(exeDir))
        {
            return exeDir;
        }

        string localAppData = Environment.GetFolderPath(
            Environment.SpecialFolder.LocalApplicationData);
        if (string.IsNullOrEmpty(localAppData))
        {
            throw new IOException(
                "The folder next to the EXE is read-only and the local " +
                "application-data folder could not be found.");
        }
        string fallbackBase = Path.Combine(localAppData, FallbackRootName);
        Directory.CreateDirectory(fallbackBase);
        if (!IsWritable(fallbackBase))
        {
            throw new IOException(
                "Neither the folder next to the EXE nor " + fallbackBase +
                " is writable. Run the EXE from a writable folder.");
        }
        fallback = true;
        return fallbackBase;
    }

    private static string ResolveDataDirectory(string portableBase, string overrideDir)
    {
        string dataDir = overrideDir;
        if (string.IsNullOrEmpty(dataDir))
        {
            dataDir = Path.Combine(portableBase, DataFolderName);
        }
        else if (!Path.IsPathRooted(dataDir))
        {
            dataDir = Path.GetFullPath(dataDir);
        }

        Directory.CreateDirectory(dataDir);
        foreach (string sub in new[] { "database", "product_images", "backups", "exports", "logs" })
        {
            Directory.CreateDirectory(Path.Combine(dataDir, sub));
        }
        if (!IsWritable(dataDir))
        {
            throw new IOException("The data directory is not writable: " + dataDir);
        }
        return dataDir;
    }

    private static bool IsWritable(string dir)
    {
        string probe = Path.Combine(dir, ".write-test-" + Guid.NewGuid().ToString("N"));
        try
        {
            Directory.CreateDirectory(dir);
            using (File.Create(probe))
            {
            }
            File.Delete(probe);
            return true;
        }
        catch
        {
            try { File.Delete(probe); } catch { /* best effort */ }
            return false;
        }
    }

    // Shows the fallback notice once per fallback location.
    private static void NotifyFallbackOnce(string dataDir)
    {
        string marker = Path.Combine(dataDir, "fallback-notice-shown.txt");
        try
        {
            if (File.Exists(marker))
            {
                return;
            }
            File.WriteAllText(marker,
                "ROVENTIS RETAIL is using this folder because the folder " +
                "containing the portable EXE is read-only.\n" +
                "Your business data lives here. Back up this folder to " +
                "keep your data safe.\n");
            ShowInfo(
                "The folder containing the portable EXE is read-only, so " +
                "your business data is stored here instead:\n\n" + dataDir +
                "\n\nYou can see this location any time in the app under " +
                "Settings > Data storage. To use a portable data folder, " +
                "move the EXE to a writable folder.");
        }
        catch
        {
            // The notice is informational only; never block startup.
        }
    }

    // ------------------------------------------------------------------
    // Runtime verification and extraction.
    // ------------------------------------------------------------------
    // True when the runtime directory contains exactly the files listed
    // in runtime.sha256 with matching SHA-256 hashes.
    private static bool VerifyRuntime(string runtimeDir)
    {
        string manifestPath = Path.Combine(runtimeDir, ManifestFileName);
        if (!File.Exists(manifestPath))
        {
            return false;
        }
        Dictionary<string, string> expected;
        try
        {
            expected = ReadManifest(manifestPath);
        }
        catch
        {
            return false;
        }
        if (expected.Count == 0 || !expected.ContainsKey(RuntimeExeName))
        {
            return false;
        }
        foreach (KeyValuePair<string, string> entry in expected)
        {
            string filePath = Path.Combine(runtimeDir, entry.Key);
            if (!File.Exists(filePath))
            {
                return false;
            }
            string actual;
            try
            {
                actual = Sha256Hex(filePath);
            }
            catch
            {
                return false;
            }
            if (!string.Equals(actual, entry.Value, StringComparison.OrdinalIgnoreCase))
            {
                return false;
            }
        }
        return true;
    }

    private static Dictionary<string, string> ReadManifest(string manifestPath)
    {
        var result = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (string rawLine in File.ReadAllLines(manifestPath, Encoding.UTF8))
        {
            string line = rawLine.Trim();
            if (line.Length == 0 || line.StartsWith("#"))
            {
                continue;
            }
            int split = line.IndexOf("  ", StringComparison.Ordinal);
            if (split < 0)
            {
                split = line.IndexOf(' ');
            }
            if (split <= 0)
            {
                throw new InvalidDataException("Malformed manifest line: " + line);
            }
            string hash = line.Substring(0, split).Trim().ToLowerInvariant();
            string relative = line.Substring(split).Trim().Replace('/', Path.DirectorySeparatorChar);
            result[relative] = hash;
        }
        return result;
    }

    private static string Sha256Hex(string filePath)
    {
        using (SHA256 sha = SHA256.Create())
        using (FileStream stream = File.OpenRead(filePath))
        {
            byte[] hash = sha.ComputeHash(stream);
            return BitConverter.ToString(hash).Replace("-", "").ToLowerInvariant();
        }
    }

    // Extracts the embedded payload into a temp directory, verifies it,
    // then moves it into place. A failed or interrupted extraction only
    // ever leaves a stale .tmp directory behind.
    private static void ExtractRuntime(string portableBase, string runtimeDir)
    {
        string runtimeRoot = Path.Combine(portableBase, RuntimeFolderName);
        Directory.CreateDirectory(runtimeRoot);
        string tmpDir = Path.Combine(runtimeRoot, Version + ".tmp");
        if (Directory.Exists(tmpDir))
        {
            Directory.Delete(tmpDir, true);
        }
        Directory.CreateDirectory(tmpDir);
        try
        {
            using (Stream payload = GetPayloadStream())
            using (var archive = new ZipArchive(payload, ZipArchiveMode.Read))
            {
                foreach (ZipArchiveEntry entry in archive.Entries)
                {
                    ExtractEntry(entry, tmpDir);
                }
            }

            if (!VerifyRuntime(tmpDir))
            {
                throw new InvalidDataException(
                    "The extracted runtime failed its integrity check.");
            }

            if (Directory.Exists(runtimeDir))
            {
                Directory.Delete(runtimeDir, true);
            }
            Directory.Move(tmpDir, runtimeDir);
        }
        catch
        {
            try
            {
                if (Directory.Exists(tmpDir))
                {
                    Directory.Delete(tmpDir, true);
                }
            }
            catch { /* best effort cleanup */ }
            throw;
        }
    }

    private static Stream GetPayloadStream()
    {
        Stream stream = Assembly.GetExecutingAssembly()
            .GetManifestResourceStream(PayloadResourceName);
        if (stream == null)
        {
            throw new InvalidDataException(
                "The portable EXE is missing its embedded application " +
                "payload. Rebuild it with scripts/build_portable_windows.ps1.");
        }
        return stream;
    }

    // Extracts one ZIP entry, rejecting any entry whose destination
    // would escape the target directory (zip-slip protection).
    private static void ExtractEntry(ZipArchiveEntry entry, string targetDir)
    {
        string entryPath = entry.FullName.Replace('/', Path.DirectorySeparatorChar);
        string destination = Path.GetFullPath(Path.Combine(targetDir, entryPath));
        string targetRoot = Path.GetFullPath(targetDir);
        if (!destination.StartsWith(targetRoot, StringComparison.OrdinalIgnoreCase))
        {
            throw new InvalidDataException(
                "Unsafe entry in the application payload: " + entry.FullName);
        }
        if (entryPath.EndsWith(Path.DirectorySeparatorChar.ToString(),
                StringComparison.Ordinal) || entry.Name.Length == 0)
        {
            Directory.CreateDirectory(destination);
            return;
        }
        Directory.CreateDirectory(Path.GetDirectoryName(destination));
        using (Stream source = entry.Open())
        using (FileStream target = File.Create(destination))
        {
            source.CopyTo(target);
        }
        RestoreUnixExecutePermission(entry, destination);
    }

    // On Unix-like systems a file is only runnable when its execute bit
    // is set. The ZIP format stores the Unix mode in the high 16 bits
    // of the entry's external attributes; restore the execute bits so
    // an extracted runtime can actually be started. This code never
    // runs on Windows (where executability comes from the .exe
    // extension, not from a mode bit) and is best-effort: if it fails,
    // the launch step reports a clear error instead.
    private static void RestoreUnixExecutePermission(ZipArchiveEntry entry, string destination)
    {
        try
        {
            PlatformID platform = Environment.OSVersion.Platform;
            if (platform != PlatformID.Unix && platform != PlatformID.MacOSX)
            {
                return;
            }
            int unixMode = (entry.ExternalAttributes >> 16) & 0xFFFF;
            const int ownerExecute = 0x40; // 0100 octal
            const int groupExecute = 0x8; // 0010 octal
            const int otherExecute = 0x1; // 0001 octal
            if (unixMode == 0 ||
                ((unixMode & ownerExecute) == 0 &&
                 (unixMode & groupExecute) == 0 &&
                 (unixMode & otherExecute) == 0))
            {
                return;
            }
            chmod(destination, unixMode & 0x1FF);
        }
        catch
        {
            // Best effort only.
        }
    }

    [DllImport("libc", EntryPoint = "chmod", SetLastError = true)]
    private static extern int chmod(string path, int mode);

    private static void CleanStaleTempDirs(string runtimeRoot)
    {
        try
        {
            if (!Directory.Exists(runtimeRoot))
            {
                return;
            }
            foreach (string dir in Directory.GetDirectories(runtimeRoot, "*.tmp"))
            {
                try { Directory.Delete(dir, true); } catch { /* best effort */ }
            }
        }
        catch { /* best effort */ }
    }

    // ------------------------------------------------------------------
    // Launch.
    // ------------------------------------------------------------------
    private static int Launch(string runtimeExe, string runtimeDir, string dataDir)
    {
        if (!File.Exists(runtimeExe))
        {
            throw new FileNotFoundException(
                "The verified application executable was not found: " + runtimeExe);
        }
        var startInfo = new ProcessStartInfo();
        startInfo.FileName = runtimeExe;
        startInfo.WorkingDirectory = runtimeDir;
        startInfo.UseShellExecute = false;
        startInfo.EnvironmentVariables[DataDirEnvVar] = dataDir;
        using (Process process = Process.Start(startInfo))
        {
            if (process == null)
            {
                throw new InvalidOperationException("The application process could not be started.");
            }
            process.WaitForExit();
            return process.ExitCode;
        }
    }

    // ------------------------------------------------------------------
    // User feedback and failures.
    // ------------------------------------------------------------------
    private static int Fail(string message, int exitCode)
    {
        ShowError("ROVENTIS RETAIL could not start.\n\n" + message);
        return exitCode;
    }

    private static void ShowError(string message)
    {
        ShowMessage(message, "ROVENTIS RETAIL", 0x10u);
    }

    private static void ShowInfo(string message)
    {
        ShowMessage(message, "ROVENTIS RETAIL", 0x40u);
    }

    // MessageBox via P/Invoke (no WinForms dependency). Falls back to
    // the console when user32 is unavailable (e.g. non-Windows hosts).
    private static void ShowMessage(string message, string title, uint icon)
    {
        try
        {
            MessageBox(IntPtr.Zero, message, title, icon);
        }
        catch (DllNotFoundException)
        {
            Console.Error.WriteLine(title + ": " + message);
        }
        catch (EntryPointNotFoundException)
        {
            Console.Error.WriteLine(title + ": " + message);
        }
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern int MessageBox(IntPtr hWnd, string lpText, string lpCaption, uint uType);
}
