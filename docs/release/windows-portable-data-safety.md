# Portable data safety — ROVENTIS RETAIL 0.3.0

How business data is stored, preserved, and moved in the portable
Windows release. The governing principle: **the launcher and the app
never delete, reset, or silently replace an existing database.**

## Data layout

```text
<portable base>/
    ROVENTIS-RETAIL-DATA/
        database/roventis_retail.db       (+ -wal / -shm sidecars while running)
        product_images/<productId>/<uuid>.<ext>
        backups/
        exports/
        logs/
    .runtime/0.3.0/                       (application files only — no data)
```

The portable base is the folder containing the portable EXE when it
is writable; otherwise `%LOCALAPPDATA%\RoventisRetail` (see
"Read-only locations" below). The app resolves the same location in
two independent ways, so it can never silently switch databases:

1. `ROVENTIS_RETAIL_DATA_DIR` environment variable, set by the
   launcher to the resolved data directory.
2. Portable-layout detection in the app itself
   (`lib/core/storage/data_directory.dart`): if the running executable
   sits in `<base>/.runtime/<version>/`, the data directory is
   `<base>/ROVENTIS-RETAIL-DATA` even when the app is started directly.
3. Otherwise the platform documents directory (the Phase 1–3
   behaviour for non-portable installs).

The resolved location is printed once at database open
(`flutter run` / `flutter logs`) and shown in the app under
**Settings > Data storage**, with a label (Portable / Portable
(launcher) / Standard).

## Preservation rules (enforced by design)

- **Extraction never touches data.** The launcher only writes under
  `.runtime/`. It never creates, deletes, or overwrites anything in
  `ROVENTIS-RETAIL-DATA/`, except creating the folder and its five
  subdirectories when they do not exist yet.
- **No reset on startup.** The app opens the existing database file
  if present. Demo products are seeded **only** when the database is
  empty (first run). An existing database is never re-seeded.
- **No destructive migration.** Schema upgrades are additive
  (`docs/phase_3/PHASE_3_DATABASE_MIGRATION.md`); no migration drops
  a table or deletes rows. Migration history is preserved in the
  database itself (SQLite `user_version`).
- **Updates keep data.** A newer portable EXE extracts to a new
  versioned runtime folder (`.runtime/0.4.0/`) and keeps using the
  same `ROVENTIS-RETAIL-DATA/`. The old runtime folder is inert and
  can be deleted by hand after the new version is confirmed working.
- **The launcher never executes anything from the data directory.**
  The only process it starts is the SHA-256-verified
  `.runtime/<version>/ROVENTIS-RETAIL.exe`.
- **Single instance.** A named mutex refuses a second launch while
  the app runs, so two processes can never write to the same database
  file at once.

## Fresh install

First launch with no `ROVENTIS-RETAIL-DATA/` present:

1. The launcher creates the data folder and subdirectories.
2. The app creates `database/roventis_retail.db`, runs the schema
   (v3), and seeds the demo store + 12 demo products (clearly badged
   DEMO in the UI).
3. Sales, products, and images added from then on are real business
   data in the same database.

## Repeated launches

The launcher verifies the extracted runtime against
`.runtime/0.3.0/runtime.sha256` (SHA-256 of every file). When it
verifies, the runtime is reused unchanged — no re-extraction, no
touching the database. Launch time after the first run is just the
integrity check plus app startup.

## Interrupted extraction

Extraction always targets a temp directory (`.runtime/0.3.0.tmp`),
which is verified **before** it replaces the live runtime. If the
process is killed, the machine loses power, or the disk fills up
mid-extraction:

- the live `.runtime/0.3.0/` is untouched (the old version still
  launches), and
- the stale `.tmp` directory is deleted on the next launch.

The database is never open during extraction, so an interrupted
extraction cannot corrupt it.

## Shutdown and database integrity

The database runs in SQLite WAL mode (`journal_mode = WAL`,
`foreign_keys = ON`, `busy_timeout = 5000` — see
`docs/database/DATABASE_DESIGN.md`). `synchronous` is not set by the
app, so SQLite uses its WAL-mode default (NORMAL). Earlier versions of
this document claimed `synchronous = FULL`; that was incorrect and was
fixed on 2026-12-08. A sale is one transaction: it either commits
completely (sale + items + payments + stock movements) or not at all.
If the app is killed or the machine loses power:

- on the next open, SQLite replays the WAL file and the database is
  consistent;
- a sale that was in flight is either fully present or fully absent —
  never half-recorded.

The `-wal` and `-shm` sidecar files next to `roventis_retail.db`
while the app runs are normal. **Never delete them while the app is
running.** After a clean shutdown they disappear on their own; if
they remain after a crash, leave them — SQLite needs them for recovery.

## Read-only locations

When the folder containing the EXE is not writable (read-only share,
DVD, locked-down folder), the launcher uses
`%LOCALAPPDATA%\RoventisRetail` as the portable base for **both** the
runtime and the data directory, so the layout stays consistent. It
shows a one-time notice with the actual path, and the app shows it in
Settings > Data storage. Nothing is hidden: the user always knows
where the data lives.

## Backup and restore

**Backup:** close the app, then copy the whole
`ROVENTIS-RETAIL-DATA/` folder somewhere safe (USB drive, second
disk, cloud folder of your choice). The database file alone is enough
to restore products, sales, and payments, but the full folder also
keeps product images.

**Restore / move to another computer:**

1. Close the app on both machines.
2. Copy the portable folder (EXE + `ROVENTIS-RETAIL-DATA` +
   `.runtime`) to the new machine, or copy just
   `ROVENTIS-RETAIL-DATA` next to a fresh copy of the EXE.
3. Launch the EXE. The app opens the copied database, runs any
   pending additive migration, and continues where it left off.

**Restore from a backup:** close the app, rename the current
`ROVENTIS-RETAIL-DATA` to `ROVENTIS-RETAIL-DATA-old` (do not delete
it until the restore is confirmed), copy the backup folder into
place as `ROVENTIS-RETAIL-DATA`, and relaunch.

**Moving existing (non-portable) data into the portable layout:** the
Phase 1–3 app stored its database in the platform documents
directory. To move it:

1. Close the app.
2. Find the current database: on Windows it is
   `%USERPROFILE%\Documents\roventis_retail.db` (verify via the old
   install's Settings > Data storage, which shows "Standard").
3. Copy `roventis_retail.db` (and `roventis_retail.db-wal` /
   `-shm` if present) into the portable
   `ROVENTIS-RETAIL-DATA\database\` folder, and copy the
   `product_images` folder contents into
   `ROVENTIS-RETAIL-DATA\product_images\`.
4. Launch the portable EXE. The app opens the moved database —
   products, sales, and history are all there.

## What is NOT done automatically

- No automatic backups (the `backups/` folder is reserved for the
  backup/restore UI in a later phase; until then, copy the folder by
  hand).
- No cloud sync or upload — the app is offline-first and never sends
  business data anywhere.
- No automatic migration of a standard-install database into the
  portable layout — the manual copy above is the supported path, so
  no data is ever moved without the owner choosing to move it.
