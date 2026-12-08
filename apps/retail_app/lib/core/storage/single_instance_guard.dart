import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Prevents two copies of ROVENTIS RETAIL from opening the same business
/// database at the same time.
///
/// Holds an OS file lock on `<data>/app.lock` for the lifetime of the
/// process: `flock(LOCK_EX | LOCK_NB)` on Linux, `LockFileEx` on
/// Windows. The lock is held by a **raw OS file descriptor obtained
/// through `dart:ffi`** — deliberately not a `RandomAccessFile`.
///
/// A Dart file object is closed by the garbage collector when it
/// becomes unreachable, and the AOT compiler eliminates stores to
/// fields that are never read again. A `RandomAccessFile`-based guard
/// therefore stopped holding the lock within seconds of startup —
/// verified live three times (top-level static, root-widget field,
/// parked `main()` frame all failed the same way): a second instance
/// could then open the same database. A raw fd has no Dart finalizer:
/// nothing can close it except an explicit close or process exit, so
/// the lock survives regardless of what the compiler does with Dart
/// references. The operating system releases the lock automatically if
/// the app crashes, so a stale lock file can never block a later
/// launch.
///
/// On Windows this is a second layer behind the portable launcher's
/// single-instance mutex (verified: 25/25 launcher tests); on Linux
/// (AppImage, direct binary) it is the only guard. The Windows FFI
/// path is implemented but has not been executed on Windows yet —
/// see docs/platforms/linux.md and docs/platforms/windows.md.
class SingleInstanceGuard {
  SingleInstanceGuard._(this._fd, this._releaseFn);

  /// A guard that holds no lock (used when the real guard cannot be
  /// set up at all; releasing it is a no-op).
  SingleInstanceGuard.disabled() : _fd = -1, _releaseFn = _noopRelease;

  static void _noopRelease(int _) {}

  /// Raw OS descriptor (Linux) or HANDLE (Windows). Never closed by
  /// Dart — only by [release] or process exit.
  final int _fd;

  final void Function(int fd) _releaseFn;

  bool _released = false;

  /// Tries to acquire the lock. Returns the guard on success, or null
  /// when another instance already holds it. Throws [StateError] when
  /// the lock cannot be taken for a reason other than contention (e.g.
  /// the filesystem does not support locking) — callers treat that as
  /// "no guard" and let the database layer surface the real problem
  /// instead of showing a misleading "already running" message.
  static SingleInstanceGuard? tryAcquire(Directory dataDir) {
    final lockFile = File('${dataDir.path}${Platform.pathSeparator}app.lock');
    if (Platform.isWindows) {
      return _tryAcquireWindows(lockFile);
    }
    return _tryAcquirePosix(lockFile);
  }

  /// Releases the lock. Safe to call more than once. The app itself
  /// never calls this — the OS releases the lock on process exit.
  void release() {
    if (_released) return;
    _released = true;
    _releaseFn(_fd);
  }

  // -- POSIX (Linux) ---------------------------------------------------------

  static SingleInstanceGuard? _tryAcquirePosix(File lockFile) {
    final path = lockFile.path.toNativeUtf8();
    try {
      const oRdwr = 2; // O_RDWR
      const oCreat = 64; // O_CREAT
      final fd = _libcOpen(path, oRdwr | oCreat, 420); // 0644
      if (fd < 0) {
        throw StateError('Could not open lock file ${lockFile.path}');
      }
      const lockEx = 2; // LOCK_EX
      const lockNb = 4; // LOCK_NB
      if (_libcFlock(fd, lockEx | lockNb) != 0) {
        final errno = _libcErrno();
        _libcClose(fd);
        // 11 EWOULDBLOCK, 13 EACCES: another instance holds the lock.
        if (errno == 11 || errno == 13) return null;
        throw StateError('Could not lock ${lockFile.path} (errno $errno)');
      }
      return SingleInstanceGuard._(fd, _libcClose);
    } finally {
      calloc.free(path);
    }
  }

  // -- Windows ---------------------------------------------------------------

  static SingleInstanceGuard? _tryAcquireWindows(File lockFile) {
    final path = lockFile.path.toNativeUtf16();
    try {
      // Force the FFI bindings to initialize BEFORE the first Win32 call.
      // They are lazily initialized top-level finals, and a lookup
      // (GetProcAddress) between a failing CreateFileW and the GetLastError
      // read can clobber the thread's last-error, turning lock contention
      // into a StateError. Observed on Windows CI: the second-process probe
      // exited 255 (unhandled StateError) instead of reporting LOCKED.
      final createFileW = _createFileW;
      final lockFileEx = _lockFileEx;
      final closeHandle = _closeHandle;
      final getLastError = _getLastError;
      const genericRead = 0x80000000;
      const genericWrite = 0x40000000;
      const openAlways = 4;
      const fileAttributeNormal = 0x80;
      final handle = createFileW(
        path,
        genericRead | genericWrite,
        0, // dwShareMode: no sharing
        ffi.nullptr,
        openAlways,
        fileAttributeNormal,
        -1, // hTemplateFile: none
      );
      if (handle == -1) {
        final error = getLastError();
        // 32 ERROR_SHARING_VIOLATION, 33 ERROR_LOCK_VIOLATION: another
        // instance already holds the lock file open (share mode 0), so
        // this is contention, not a broken guard.
        if (error == 32 || error == 33) return null;
        throw StateError(
          'Could not open lock file ${lockFile.path} (error $error)',
        );
      }
      const lockfileExclusiveLock = 0x2;
      const lockfileFailImmediately = 0x1;
      final overlapped = calloc<ffi.Uint8>(32);
      try {
        final ok = lockFileEx(
          handle,
          lockfileExclusiveLock | lockfileFailImmediately,
          0,
          1, // lock one byte
          0,
          overlapped.cast(),
        );
        if (ok == 0) {
          final error = getLastError();
          closeHandle(handle);
          // 33 ERROR_LOCK_VIOLATION: the byte range is already locked
          // by another instance. Anything else is a real failure, so
          // report it as "guard unavailable" rather than "already
          // running".
          if (error == 33) return null;
          throw StateError('Could not lock ${lockFile.path} (error $error)');
        }
      } finally {
        calloc.free(overlapped);
      }
      return SingleInstanceGuard._(handle, _closeHandle);
    } finally {
      calloc.free(path);
    }
  }
}

// -- POSIX bindings (libc) ---------------------------------------------------
// Lazily loaded: opening libc.so.6 on Windows (or kernel32.dll on Linux)
// would throw at startup, so each library is opened only on its own OS.

ffi.DynamicLibrary? _libcLib;
ffi.DynamicLibrary get _libc =>
    _libcLib ??= ffi.DynamicLibrary.open('libc.so.6');

typedef _COpenC = ffi.Int32 Function(ffi.Pointer<Utf8>, ffi.Int32, ffi.Int32);
typedef _COpenDart = int Function(ffi.Pointer<Utf8>, int, int);
typedef _CFlockC = ffi.Int32 Function(ffi.Int32, ffi.Int32);
typedef _CFlockDart = int Function(int, int);
typedef _CCloseC = ffi.Int32 Function(ffi.Int32);
typedef _CCloseDart = int Function(int);
typedef _CErrnoLocationC = ffi.Pointer<ffi.Int32> Function();
typedef _CErrnoLocationDart = ffi.Pointer<ffi.Int32> Function();

// Static fields are lazily initialized by Dart (each on first read),
// so the libc bindings are only looked up when the POSIX path runs —
// no eager open of libc.so.6 on Windows, and vice versa for kernel32.
final _libcOpen = _libc.lookupFunction<_COpenC, _COpenDart>('open');
final _libcFlock = _libc.lookupFunction<_CFlockC, _CFlockDart>('flock');
final _libcClose = _libc.lookupFunction<_CCloseC, _CCloseDart>('close');
final _libcErrnoLocation = _libc
    .lookupFunction<_CErrnoLocationC, _CErrnoLocationDart>('__errno_location');

int _libcErrno() => _libcErrnoLocation().value;

// -- Windows bindings (kernel32) ---------------------------------------------

ffi.DynamicLibrary? _kernel32Lib;
ffi.DynamicLibrary get _kernel32 =>
    _kernel32Lib ??= ffi.DynamicLibrary.open('kernel32.dll');

typedef _CCreateFileWC =
    ffi.IntPtr Function(
      ffi.Pointer<Utf16>,
      ffi.Uint32,
      ffi.Uint32,
      ffi.Pointer<ffi.Void>,
      ffi.Uint32,
      ffi.Uint32,
      ffi.IntPtr,
    );
typedef _CCreateFileWDart =
    int Function(
      ffi.Pointer<Utf16>,
      int,
      int,
      ffi.Pointer<ffi.Void>,
      int,
      int,
      int,
    );
typedef _CLockFileExC =
    ffi.Int32 Function(
      ffi.IntPtr,
      ffi.Uint32,
      ffi.Uint32,
      ffi.Uint32,
      ffi.Uint32,
      ffi.Pointer<ffi.Void>,
    );
typedef _CLockFileExDart =
    int Function(int, int, int, int, int, ffi.Pointer<ffi.Void>);
typedef _CCloseHandleC = ffi.Int32 Function(ffi.IntPtr);
typedef _CCloseHandleDart = int Function(int);
typedef _CGetLastErrorC = ffi.Uint32 Function();
typedef _CGetLastErrorDart = int Function();

final _createFileW = _kernel32
    .lookupFunction<_CCreateFileWC, _CCreateFileWDart>('CreateFileW');
final _lockFileEx = _kernel32.lookupFunction<_CLockFileExC, _CLockFileExDart>(
  'LockFileEx',
);
final _closeHandle = _kernel32
    .lookupFunction<_CCloseHandleC, _CCloseHandleDart>('CloseHandle');
final _getLastError = _kernel32
    .lookupFunction<_CGetLastErrorC, _CGetLastErrorDart>('GetLastError');
