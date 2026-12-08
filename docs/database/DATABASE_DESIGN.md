# Database Design — ROVENTIS RETAIL

Engine: SQLite via Drift · File: local app database (`roventis_retail.db`)
Conventions: UUID text ids · INTEGER paise for all money · ISO-8601 UTC text
timestamps · `PRAGMA foreign_keys = ON`, `journal_mode = WAL`,
`busy_timeout = 5000`, `synchronous = FULL` on financial writes.

## Phase 2 schema (v2 — implemented 2026-12-08)

Additive migration from v1 (full detail:
`docs/database/PHASE_2_SCHEMA_CHANGES.md`).

| Table | Key columns | Notes |
|---|---|---|
| `brands` | `id`, `store_id` FK, `name`, `normalized_name`, `description`, `logo_path`, `is_active`, `created_at`, `updated_at` | Unique `{store_id, normalized_name}`. Backfilled from distinct `products.brand`. |
| `sku_registry` | `id`, `store_id` FK, `sku`, `owner_type` (`product`/`variant`), `owner_id`, `created_at` | Unique `{store_id, sku}`. Store-wide SKU uniqueness. |
| `product_variants` | `id`, `product_id` FK, `name`, `sku`, `attributes_json`, `purchase_cost_paise`, `selling_price_paise`, `mrp_paise`, `is_active`, `created_at`, `updated_at` | Unique `{product_id, sku}`. No stock balances (Phase 4). |
| `hsn_classifications` | `id`, `store_id` FK, `code`, `description`, `type` (`HSN`/`SAC`), `notes`, `is_active`, `created_at`, `updated_at` | Unique `{store_id, code}`. |
| `product_images` | `id`, `product_id` FK, `file_name`, `relative_path`, `is_primary`, `created_at` | Relative paths only; files under app documents. |
| `scan_events` | `id`, `store_id` FK, `barcode_normalized`, `result` (`found`/`unknown`), `product_id` nullable FK, `created_at` | Scanner lookup history. |

Columns added: `categories` (description, icon, updated_at);
`products` (brand_id FK, product_type `simple`/`variable`, image_path,
hsn_classification_id FK); `product_barcodes` (normalized, format,
variant_id FK, is_active, created_at — nullable: SQLite forbids
`ADD COLUMN` with a non-constant default); `tax_profiles` (is_active,
updated_at). New partial unique index
`idx_barcodes_normalized_active` on `product_barcodes (normalized)
WHERE is_active = 1`.

## Phase 1 schema (v1 — implemented)

| Table | Key columns | Notes |
|---|---|---|
| `stores` | `id`, `name`, `address`, `phone`, `email`, `gstin` (nullable), `currency` ('INR'), `created_at` | One row in Phase 1 (single store). Multi-store is Phase 11. |
| `users` | `id`, `name`, `pin_hash` (nullable until Phase 8), `role` (owner/admin/manager/cashier/inventory/accountant), `is_active`, `created_at` | Seed: one `owner` demo user, **no password/PIN set** — Phase 8 adds secure auth. |
| `categories` | `id`, `store_id` FK, `name` (unique per store), `parent_id` nullable, `is_active` | |
| `products` | `id`, `store_id` FK, `category_id` FK nullable, `name`, `sku` (unique per store), `description`, `brand`, `unit` (pcs/kg/ltr…), `purchase_cost_paise`, `selling_price_paise`, `mrp_paise`, `tax_profile_id` FK, `hsn`, `reorder_level`, `is_active`, `created_at`, `updated_at` | Money in paise. v2 adds `brand_id` FK, `product_type`, `image_path`, `hsn_classification_id` FK. Variants live in `product_variants` (Phase 2). |
| `product_barcodes` | `id`, `product_id` FK, `barcode` (unique globally), `is_primary` | v2 adds `normalized`, `format`, `variant_id` FK, `is_active`, `created_at`; uniqueness is on normalized value for active rows (partial unique index). Duplicate barcodes rejected by unique index + service check. |
| `tax_profiles` | `id`, `name`, `rate_bps` (basis points, e.g. 1800 = 18%), `cgst_bps`, `sgst_bps`, `igst_bps`, `is_inclusive`, `effective_from`, `effective_to` nullable | Rates are **data, not code**. Seed: 0%, 5%, 12%, 18%, 28% profiles (standard Indian slabs as configurable defaults — verify with a tax professional before live use). |
| `stock_movements` | `id`, `store_id` FK, `product_id` FK, `type` (opening/in/out/adjustment/damage/expired/transfer/sale/purchase/return), `quantity_delta_milli` (integer milli-units, supports weighted goods), `balance_after_milli`, `reference_type`, `reference_id`, `note`, `created_by` FK, `created_at` | **Append-only ledger.** Never updated or deleted. Balances are derived from this ledger. |
| `settings` | `key` PK, `value`, `updated_at` | Store profile, invoice series, tax defaults, demo-mode flag. |
| `audit_log` | `id`, `actor_id` FK nullable, `action`, `entity_type`, `entity_id`, `details_json`, `created_at` | Append-only. |

Indexes: `products(store_id, is_active)`, `products(sku)`, `product_barcodes(barcode)`,
`stock_movements(product_id, created_at)`, `audit_log(created_at)`.
Migrations: Drift `MigrationStrategy`, v1 `onCreate` creates all tables above;
future versions use `onUpgrade` with the 12-step rebuild rule for destructive
changes (see sqlite-development skill). A migration test must exist before any
`schemaVersion` bump ships.

## Later-phase schema (specified now, created in its phase — NOT in v2)

- **Phase 3:** `sales` (id, invoice_number unique per FY+series, store, customer,
  status, subtotal/tax/discount/roundoff/total paise, payment_status, idempotency_key
  unique, held flag), `sale_items`, `payments` (method, reference, amount_paise).
- **Phase 4:** `suppliers`, `purchase_orders`, `purchase_items`, `goods_received_notes`,
  `stock_balances` (derived cache, reconciled against the ledger).
- **Phase 6:** `refunds`, `credit_notes`, `cash_registers` (sessions),
  `cash_movements`.
- **Phase 10:** `sync_outbox`, `sync_state` (device id, last ack, conflicts).

## Money & rounding rules

- All amounts integer paise. Tax per line = `round_half_up(taxable * rate_bps / 10000)`.
- Bill total = Σ lines; round-off = nearest rupee adjustment only if the store
  enables it, recorded as its own line so the ledger always reconciles.
- Never use `double` for money anywhere (UI formatting converts paise → string only).

## Checkout transaction (Phase 3, normative)

One Drift `transaction { }` (BEGIN IMMEDIATE): validate products/qty → validate
stock per store policy → price + discounts → tax → validate payments → generate
invoice number (FY + series, unique) → insert sale + items + payments →
insert stock movements + update balances → audit event → commit. Any failure
rolls back everything. Duplicate submission with the same idempotency key
returns the original sale instead of creating a second one.

## Demo data (Phase 1 seed, clearly labelled)

Seeded only when the DB is empty and `demo_mode` is on: 1 demo store
("Roventis Demo Store"), 5 categories, 12 Indian retail products with realistic
MRP/prices and barcodes, opening stock movements, standard tax profiles.
The UI badges demo data as **DEMO** and the seed can be wiped from Settings.
No sales are seeded — dashboard sales figures start at ₹0 honestly.
