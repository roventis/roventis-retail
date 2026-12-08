# ROVENTIS RETAIL 0.3.0 — Portable usage guide

## What this is

A single file, `ROVENTIS-RETAIL-0.3.0-PORTABLE.exe`, containing the
whole ROVENTIS RETAIL application. No installation, no Flutter, no
Dart, no administrator rights. Copy it to any Windows 10/11 (64-bit)
computer and double-click it.

## First run

1. Copy the EXE to a folder you own — for example `C:\RoventisRetail`
   or a folder on your Desktop. Avoid very deep paths (see below).
2. Double-click the EXE. The first launch takes a few seconds while
   the application unpacks itself.
3. Windows SmartScreen may warn that the app is from an unknown
   publisher (the EXE is not code-signed yet): click **More info**,
   then **Run anyway**.
4. The app opens with demo data (a demo store and 12 demo products)
   so you can try everything safely.

After the first launch the folder looks like this:

```text
ROVENTIS-RETAIL-0.3.0-PORTABLE.exe
ROVENTIS-RETAIL-DATA/          <- your business data — back this up
    database/roventis_retail.db
    product_images/
    backups/
    exports/
    logs/
.runtime/                      <- the application itself (leave alone)
    0.3.0/
```

## Your data

Everything that matters lives in `ROVENTIS-RETAIL-DATA/`:

- `database/roventis_retail.db` — products, sales, payments, stock.
- `product_images/` — photos you attach to products.
- `backups/`, `exports/`, `logs/` — for backups, exported files, and
  logs.

**Back up `ROVENTIS-RETAIL-DATA/`** — copy the whole folder to a USB
drive or another disk regularly. That folder alone is your business.

To move the shop to another computer, copy the **entire folder**
(EXE + `ROVENTIS-RETAIL-DATA` + `.runtime`) to the new machine and
run the EXE there. Nothing else is needed.

### If the app says it is using a different location

If the folder containing the EXE is read-only (for example a shared
drive you cannot write to, or a DVD), the app stores its data in
`%LOCALAPPDATA%\RoventisRetail` instead — that is
`C:\Users\<your name>\AppData\Local\RoventisRetail`. It tells you the
first time, and you can always see the actual location in the app
under **Settings > Data storage**.

To use a portable data folder again, move the EXE to a folder you can
write to and copy your `ROVENTIS-RETAIL-DATA` folder next to it.

## Updating to a newer version

When a newer portable EXE is released:

1. Close the app.
2. Replace **only the EXE file** with the new version (keep the same
   folder and name pattern).
3. Run the new EXE. It unpacks its own runtime next to the old one
   and uses your existing data — your sales and products are not
   touched.

Never delete `ROVENTIS-RETAIL-DATA/` during an update. The old
`.runtime\<old-version>\` folder can be deleted after you have
confirmed the new version works, to save disk space.

## Troubleshooting

| Problem | What to do |
|---|---|
| SmartScreen warning on first launch | Click **More info → Run anyway**. The EXE is not code-signed yet. Verify the file with `Get-FileHash -Algorithm SHA256` against `SHA256SUMS.txt`. |
| "ROVENTIS RETAIL is already running" | The app is already open (check the taskbar / system tray). Close it first — two copies must never write to the same database. |
| "The portable folder path is too long" | Move the whole folder closer to the drive root, e.g. `C:\RoventisRetail`, and try again. |
| The app opens but my data is gone | Check **Settings > Data storage** — you may be looking at a different data folder (for example the `%LOCALAPPDATA%` fallback). Close the app and copy your `ROVENTIS-RETAIL-DATA` folder next to the EXE. |
| The app was closed while a sale was being saved | Just relaunch it. The database recovers automatically; a sale either completed fully or not at all. |
| Antivirus flags the EXE | This is a heuristic false positive on unsigned self-extracting files. Verify the SHA-256, then allow the file in your antivirus. |
| The app is slow on second launch | The first launch unpacks the runtime; later launches reuse it. On a slow USB stick the integrity check takes a few seconds — that is normal. |

## Uninstalling

Close the app and delete the folder. If the app was using the
`%LOCALAPPDATA%\RoventisRetail` fallback, delete that folder too.
There is no installer, so nothing else is left behind (no registry
entries, no Program Files).

## Getting help

Keep the file `ROVENTIS-RETAIL-DATA\database\roventis_retail.db` safe
and never send it to anyone you do not trust — it contains your whole
business. When reporting a problem, note the data location shown in
**Settings > Data storage** and the contents of
`ROVENTIS-RETAIL-DATA\logs\` if any log files exist.
