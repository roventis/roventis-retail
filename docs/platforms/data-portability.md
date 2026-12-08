# Data Portability — ROVENTIS RETAIL 0.3.0+1

One product, one database schema, two operating systems. This
document is the contract for moving a shop's data between Windows and
Linux — and for the cases where it does not move.

## What is portable

Everything the app stores is ordinary files under the data directory:

```text
<data>/
├── database/roventis_retail.db   (SQLite, schema v3)
├── product_images/<id>/<file>   (relative paths in the database)
├── backups/                     (in-app backups, see below)
├── exports/
└── logs/
```

- **Same SQLite file on both OSes.** The database is a single
  SQLite file, schema v3, with `journal_mode = WAL`. SQLite files are
  platform-independent; the same file opens on Windows and Linux.
  (Standard-mode Windows installs from Phase 1–3 keep the legacy flat
  path `<data>/roventis_retail.db` instead of `<data>/database/…` —
  see `docs/platforms/cross-platform-architecture.md`. A backup made
  from such an install restores into the same layout on the other OS.)
- **Same relative image paths.** The database stores paths such as
  `product_images/<id>/<file>`; the files travel with the database.
- **Same migrations.** Schema v1 → v2 → v3 is the same migration
  history on both OSes; opening an older database runs the same
  migrations.
- **Same money and tax data.** Integer paise, GST profiles in basis
  points, invoice counters — all ordinary rows, no OS-specific
  encoding.

## Data locations

| OS | Default location |
|---|---|
| Windows (standard) | `%USERPROFILE%\Documents\` (legacy flat DB path) |
| Windows (portable EXE) | `ROVENTIS-RETAIL-DATA\` next to the EXE |
| Linux (AppImage) | `~/.local/share/roventis-retail/` (or `$XDG_DATA_HOME/roventis-retail/`) |
| Either (override) | `ROVENTIS_RETAIL_DATA_DIR` |

The current location is shown in the app under
**Settings → Data storage**. Never point the data directory at a
cloud-synced folder (Dropbox, OneDrive, Google Drive, Nextcloud, …):
SQLite locking is unreliable there and the app warns you if it
detects one.

## Moving data: the supported way (in-app backup)

**Settings → Backup & restore → Create backup** writes a folder
under `<data>/backups/`:

```text
backup-20261208-053000/
├── manifest.json          (app version, schema version, UTC time,
│                          product/sale counts)
├── roventis_retail.db     (checkpointed — WAL flushed, self-contained)
└── product_images/        (copied recursively, when present)
```

To move to the other OS: copy that folder to the other machine (USB
stick, network share, any file transfer) and use
**Settings → Backup & restore → Restore from folder…** (or the
Restore button next to a listed backup). The same folder also
restores on the same OS — it is the ordinary way to recover from a
bad day.

Restore guarantees, enforced by the service
(`lib/core/storage/backup_service.dart`, tested in
`test/backup_service_test.dart`):

1. **Validate before touching anything.** The backup's manifest must
   parse, the database file must be present, and a temporary copy is
   opened through the normal database path: `PRAGMA integrity_check`
   must pass, the schema must end up at the current version, and the
   manifest's product/sale counts must match the database. An invalid
   backup is refused and the live data is untouched.
2. **Older backups migrate; newer backups are refused.** A backup
   from an older app version runs the normal migration when it is
   opened for validation. A backup from a newer app version (manifest
   schema above the current one) is refused — Drift does not reject a
   newer schema on open, so the service checks the manifest first.
3. **No silent overwrite.** Restore requires an explicit confirmation
   in the UI, and the service itself refuses to run without it.
4. **A safety copy is always kept.** Before replacing anything, the
   current database and images are copied to
   `<data>/backups/pre-restore-<timestamp>/` — with its own manifest,
   so it appears in the backup list and can itself be restored.
5. **Restart after restore.** The database connection is closed
   before the files are replaced and the app asks you to restart;
   replacing a database under a live connection would corrupt on
   Windows (locked file) and silently diverge on Linux.

## Moving data: manual copy

Copying the whole data directory works too, because it is just files:

- **Windows → Linux:** copy `ROVENTIS-RETAIL-DATA\` (portable) or
  the documents folder contents (standard) into
  `~/.local/share/roventis-retail/`, keeping the `database/` and
  `product_images/` subfolders. Watch the legacy flat path: a
  standard Windows install keeps its database at the top level
  (`<data>/roventis_retail.db`), but Linux expects
  `<data>/database/roventis_retail.db`, so move the flat file into
  `database/` when copying to Linux. The portable Windows layout
  already uses `database/`, so it copies as-is. When in doubt, use
  the in-app backup instead — it handles the layout for you.
- **Linux → Windows:** the reverse — and the reverse flat-path
  move too: for a standard Windows install, take the database out
  of `database/` and put it at the top level of the data folder.
  Or restore a backup (preferred).
- **Never copy while the app is running** on either side: the WAL
  file may hold un-checkpointed writes. Close the app first, or use
  the in-app backup (it checkpoints first).

## What is NOT portable

- **The portable launcher layout itself** (`.runtime/`, the EXE,
  the AppImage) — those are per-OS packaging, not data.
- **Settings that live in the OS**, e.g. window size/position and
  the file-picker's last folder — cosmetic only.
- **Backups from a newer app version** (see above) — update the app
  first.
- **A database that fails `PRAGMA integrity_check`** — restore
  refuses it. Recover from an older backup instead.

## Verified

- Backup/restore unit tests: 9/9 in `test/backup_service_test.dart`
  (create, validate, corrupt rejection, newer-schema refusal,
  no-confirmation refusal, restore with safety copy, newest-first
  listing) — run on Linux 2026-12-08.
- Cross-OS restore (Windows backup → Linux app and vice versa) has
  **not** been tested yet: it needs a real Windows host. The format
  is byte-identical by construction (same SQLite file, same schema,
  same relative paths), but do not claim it verified until a Windows
  backup has actually been restored on Linux and back.
