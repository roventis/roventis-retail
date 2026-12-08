# Phase 2 — Schema Changes (v1 → v2)

Date: 2026-12-08 · App version: 0.2.0 · Drift `schemaVersion`: 2

## Principles

- **Additive only.** No table was dropped, renamed, or recreated. No row
  was deleted. Every change is a new table, a new column, or a new index.
- **One transaction.** The whole migration runs inside Drift's migration
  transaction. A failure at any step rolls the database back to v1.
- **Backfill, don't re-seed.** Existing rows are migrated in place and
  linked to the new tables; `seedIfEmpty` still runs after migration but
  finds a populated database and inserts nothing.
- **Money unchanged.** All money stays integer paise; no column type or
  value conversion touched money, stock (milli-units), or tax basis points.

## New tables

| Table | Purpose | Key constraints |
|---|---|---|
| `brands` | Brand records, migrated from `products.brand` text | Unique `{storeId, normalizedName}` |
| `sku_registry` | Store-wide SKU uniqueness across products + variants | Unique `{storeId, sku}`; `ownerType` is `product` or `variant` |
| `product_variants` | Product variants (size, colour, pack, …) | Unique `{productId, sku}`; FK to `products` |
| `hsn_classifications` | HSN / SAC codes with description, type, notes | Unique `{storeId, code}` |
| `product_images` | Product images (relative paths only) | FK to `products`; one primary per product (service-enforced) |
| `scan_events` | Scanner lookup history (barcode, found/unknown, product) | FK to `products` (nullable) |

## Columns added to existing tables

| Table | Columns |
|---|---|
| `categories` | `description` (nullable), `icon` (nullable), `updated_at` (nullable) |
| `products` | `brand_id` (nullable FK → brands), `product_type` (`simple`/`variable`, default `simple`), `image_path` (nullable), `hsn_classification_id` (nullable FK → hsn_classifications) |
| `product_barcodes` | `normalized` (default `''`), `format` (default `unknown`), `variant_id` (nullable FK → product_variants), `is_active` (default true), `created_at` (nullable) |
| `tax_profiles` | `is_active` (default true), `updated_at` (nullable) |

Retained for compatibility: `products.brand` (plain text, now a display
cache synced from `brand_id`) and `products.hsn` (plain text, linked to
`hsn_classification_id`). Nothing reads them as the source of truth any
more, but they are never blanked by the migration.

## New index

- `idx_barcodes_normalized_active` — partial unique index
  `ON product_barcodes (normalized) WHERE is_active = 1`.
  One normalized barcode belongs to exactly one active catalog identity
  (product or variant). Deactivating a barcode frees its normalized value;
  archiving a product does **not** release its barcodes.

## Backfill (migration `_migrateV1ToV2`)

1. **Brands** — distinct `products.brand` values, deduplicated by
   normalized name (trim, collapse whitespace, lowercase). 11 brands
   from the demo data. Each product is linked to its brand row.
2. **HSN classifications** — distinct `products.hsn` codes (12 in demo
   data), type `HSN`. Each product is linked to its classification row.
3. **SKU registry** — one entry per existing product, ownerType `product`,
   using the product's normalized SKU (12 entries).
4. **Barcodes** — every existing barcode gets `normalized` (spaces/hyphens
   stripped, Code 39 uppercased), `format` detected from the value
   (all 12 demo barcodes are 13 digits → `ean13`), `is_active = true`,
   `created_at = now`.
5. **Audit** — one `audit_log` row, action `migrate_schema_v1_to_v2`,
   with the migrated counts, so the migration is visible in history.

## The `createdAt` trap

`product_barcodes.created_at` was first declared with
`.withDefault(currentDateAndTime)`. SQLite rejects
`ALTER TABLE ADD COLUMN` with a non-constant default
(`CURRENT_TIMESTAMP`), so the migration failed on every v1 database with
`SqliteException(1): Cannot add a column with non-constant default`.
The column is nullable instead; the barcode service always supplies a
value for new barcodes, and the migration backfills existing rows.
This is the only schema decision in Phase 2 forced by a SQLite rule —
recorded here so nobody "fixes" it back.

## Verification

- Fixture: `apps/retail_app/test/fixtures/v1_demo.db` — a genuine
  Phase 1 database (user_version 1, 12 products, 12 barcodes,
  12 stock movements, 49 rows total), built before any schema change.
- Exact v1 DDL: `docs/database/v1_schema.sql`.
- Migration tests (`test/migration_test.dart`, 9 tests) open the fixture,
  run the real migration, and assert: user_version becomes 2; all 12
  products, 4 categories, 4 tax profiles, 12 barcodes, 12 stock movements
  and the demo setting survive; stock total stays 795,000 milli-units;
  11 brands / 12 HSN / 12 registry entries are backfilled; every barcode
  is active, normalized and `ean13`; Tata Salt is still findable by its
  barcode; the migration audit event exists; re-running `seedIfEmpty`
  inserts nothing; inserting a duplicate normalized barcode is rejected.
- Fresh v2 databases seed the same 12 products plus the 11 brands,
  12 HSN classifications and 12 registry entries directly.

## Demo barcode check digits (known data issue)

The Phase 1 demo barcodes were synthetic sequences whose GS1 check
digits were never validated — e.g. `8901030895008` has check digit 8
where GS1 requires 5. The migration **preserves them unchanged** (the
user required no silent reassignment). The Phase 2 seed corrects all
12 demo barcodes to check-digit-valid EAN-13 values
(`8901030895005`, `8901030895128`, …). The v1 fixture deliberately keeps
the old values, which also proves the migration does not reject legacy
data that fails strict validation. New barcodes must pass
`validateBarcode` (including check digits) before they are stored.
