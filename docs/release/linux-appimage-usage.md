# Linux AppImage — Usage

**Package:** `ROVENTIS-RETAIL-0.3.0-LINUX-x86_64.AppImage`
**Version:** ROVENTIS RETAIL 0.3.0+1 · Flutter 3.35.7
**Built on:** Ubuntu 24.04.5 LTS x86_64 (see
`docs/release/linux-appimage-build.md` for how it was built and what
was verified)

## Install (there is none)

The AppImage is one portable file. No installation, no admin rights,
no Flutter or Dart needed.

1. Download `ROVENTIS-RETAIL-0.3.0-LINUX-x86_64.AppImage`.
2. Make it executable (once):
   - In the file manager: right-click → Properties → Permissions →
     "Allow executing file as program", or
   - In a terminal: `chmod +x ROVENTIS-RETAIL-0.3.0-LINUX-x86_64.AppImage`
3. Double-click it, or run it from a terminal:
   `./ROVENTIS-RETAIL-0.3.0-LINUX-x86_64.AppImage`

Verify the download first if you have the published checksum:

```bash
sha256sum ROVENTIS-RETAIL-0.3.0-LINUX-x86_64.AppImage
# compare with SHA256SUMS.txt in the release folder
```

## Requirements on your machine

- **64-bit x86_64 Linux** (Ubuntu 24.04 tested; other distributions
  untested — see `docs/platforms/linux.md`).
- **FUSE** — AppImages mount through FUSE. Most desktop distributions
  ship it. If launching fails with a FUSE error, install your
  distribution's FUSE package (`fuse3` on Ubuntu/Debian,
  `fuse`/`fuse3` elsewhere).
- **GTK 3** — present by default on Ubuntu/GNOME desktops.
- **zenity, qarma, or kdialog** on `PATH` — needed for the app's
  open/save file dialogs (product images, import/export). Zenity
  ships by default on Ubuntu/GNOME. Without one, file dialogs fail
  with an error; install zenity and try again. No data is lost.

## Where your data lives

Business data is stored **outside** the AppImage, in your home
directory — the AppImage file itself never holds your data, so
replacing it with a newer version cannot delete your shop data:

```
~/.local/share/roventis-retail/
├── database/roventis_retail.db
├── product_images/
├── backups/
├── exports/
└── logs/
```

If `XDG_DATA_HOME` is set, the data goes to
`$XDG_DATA_HOME/roventis-retail/` instead. Override the location with
the `ROVENTIS_RETAIL_DATA_DIR` environment variable. The current
location is shown in the app under **Settings → Data storage**.

- **Move the AppImage anywhere** — home, Downloads, a USB stick. Your
  data stays in the location above.
- **Do not put the data folder on a cloud-synced drive** (Dropbox,
  OneDrive, Google Drive, Nextcloud, …). SQLite locking is unreliable
  there; the app warns you in Settings if it detects such a folder.
- **Back up** by copying `~/.local/share/roventis-retail/` (or your
  override folder) to a safe place. See
  `docs/platforms/data-portability.md` for moving data between Windows
  and Linux.

## Running two copies

Only one copy of the app can use a data folder at a time. Starting a
second copy while the first is running shows an "already running"
screen instead of opening your database — close the first window,
then start the app again. If the app crashes, the lock is released by
the operating system automatically, so a later launch is never
blocked by a stale lock.

## If the AppImage does not mount

On systems without FUSE you can still run the extracted payload:

```bash
./ROVENTIS-RETAIL-0.3.0-LINUX-x86_64.AppImage --appimage-extract
./squashfs-root/AppRun
```

This is the same application and the same data location.

## Uninstall

Delete the AppImage file. Your data stays in
`~/.local/share/roventis-retail/` until you delete that folder too —
removing the app never deletes your business data.

## Known limitations

- Physical barcode scanners (USB keyboard-wedge) work through the
  normal keyboard path but no physical scanner has been tested on
  Linux. Printing is not implemented — receipt preview only.
- The default window (1280×800) is taller than a 1366×768 display;
  maximise or resize once for the full dashboard height.
- Other Linux distributions, desktop environments, and Wayland
  sessions beyond the GTK default path are untested.
