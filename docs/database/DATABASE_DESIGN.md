# Database Design — ROVENTIS RETAIL

Engine: SQLite via Drift · File: local app database (`roventis_retail.db`)
Conventions: UUID text ids · INTEGER paise for all money · ISO-8601 UTC text
timestamps · `PRAGMA foreign_keys = ON`, `journal_mode = WAL`,
`busy_timeout = 5000`. (`synchronous` is **not** set by the app, so
SQLite uses its WAL-mode default, NORMAL — earlier versions of this
document and of `docs/release/windows-portable-data-safety.md`
incorrectly claimed `synchronous = FULL`. Corrected 2026-12-08. Sales
are still atomic single transactions and WAL replay still applies on
the next open; FULL durability across a power cut is a hardening item
for a later pass, not current behaviour.)

## Phase 3 schema (v3 — implemented 2026-12-08)

Additive migration from v2 (full detail:
`docs/phase_3/PHASE_3_DATABASE_MIGRATION.md`). No existing table was
altered and no row touched; the migration records audit action
`migrate_schema_v2_to_v3`.

| Table | Key columns | Notes |
|---|---|---|
| `sales` | `id`, `store_id` FK, `invoice_number` unique, `financial_year`, `invoice_series`, `customer_name` nullable snapshot, `subtotal_paise`, `item_discount_paise`, `bill_discount_paise`, `taxable_paise`, `cgst_paise`, `sgst_paise`, `igst_paise`, `total_tax_paise`, `round_off_paise`, `grand_total_paise`, `paid_paise`, `payment_status` (default `paid`), `sale_status` (default `completed`), `idempotency_key` unique, `supply_type` (default `intra`), `store_state_code` nullable, `customer_state_code` nullable, `created_at` | One row per completed sale. `paid_paise` = grand total (cash over-tender is change, not extra paid). `round_off_paise` is always 0 in Phase 3 — no rupee rounding is applied. |
| `sale_items` | `id`, `sale_id` FK, `product_id` FK, `variant_id` nullable FK, `product_name` snapshot, `sku` snapshot, `quantity_milli`, `unit_price_paise`, `discount_paise`, `taxable_paise`, `rate_bps`, `tax_profile_id` nullable snapshot, `hsn` nullable snapshot, `cgst_paise`, `sgst_paise`, `igst_paise`, `line_total_paise` | Product/tax snapshots: later product or tax-profile edits never change a historical invoice. |
| `payments` | `id`, `sale_id` FK, `method` (`cash`/`upi`/`card`), `amount_paise`, `reference` nullable, `status` (default `recorded`), `confirmation_type` (default `manual`), `created_at` | No card number/CVV/PIN columns exist. UPI/card are manually confirmed by the cashier; no gateway verification. |
| `invoice_counters` | `id`, `series`, `financial_year`, `last_sequence` (default 0) | Unique `{series, financial_year}`. Invoice numbers are `RVT/2026-27/000001` (prefix from setting `invoice_prefix`, FY derived from sale date). Failed transactions roll back, so they do not consume a number; numbering is sequential but not claimed gapless. |

`stock_movements` needed no schema change: a sale writes
`type='sale'`, `reference_type='sale'`, `reference_id=<sale id>`,
negative `quantity_delta_milli`, and `balance_after_milli`. Variant
sales deduct from the parent product's stock pool (no independent
variant balances — Phase 4).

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
| `tax_profiles` | `id`, `name`, `rate_bps` (basis points, e.g. 1800 = 18%), `cgst_bps`, `sgst_bps`, `igst_bps`, `is_inclusive`, `effective_from`, `effective_to` nullable | Rates are **data, not code**. Seed: 0%, 5%, 12%, 18% profiles (28% is user-creatable, not seeded — verify any rate with a tax professional before live use). |
| `stock_movements` | `id`, `store_id` FK, `product_id` FK, `type` (opening/in/out/adjustment/damage/expired/transfer/sale/purchase/return), `quantity_delta_milli` (integer milli-units, supports weighted goods), `balance_after_milli`, `reference_type`, `reference_id`, `note`, `created_by` FK, `created_at` | **Append-only ledger.** Never updated or deleted. Balances are derived from this ledger. |
| `settings` | `key` PK, `value`, `updated_at` | Store profile, invoice series, tax defaults, demo-mode flag. |
| `audit_log` | `id`, `actor_id` FK nullable, `action`, `entity_type`, `entity_id`, `details_json`, `created_at` | Append-only. |

Indexes: `products(store_id, is_active)`, `products(sku)`, `product_barcodes(barcode)`,
`stock_movements(product_id, created_at)`, `audit_log(created_at)`.
Migrations: Drift `MigrationStrategy`, v1 `onCreate` creates all tables above;
future versions use `onUpgrade` with the 12-step rebuild rule for destructive
changes (see sqlite-development skill). A migration test must exist before any
`schemaVersion` bump ships.

## Later-phase schema (specified now, created in its phase — NOT in v3)

- **Phase 4:** `suppliers`, `purchase_orders`, `purchase_items`, `goods_received_notes`,
  `stock_balances` (derived cache, reconciled against the ledger).
- **Phase 6:** `refunds`, `credit_notes`, `cash_registers` (sessions),
  `cash_movements`.
- **Phase 10:** `sync_outbox`, `sync_state` (device id, last ack, conflicts).

## Money & rounding rules

- All amounts integer paise. Tax per line = `round_half_up(taxable * rate_bps / 10000)` for exclusive pricing; inclusive prices extract the tax portion first (taxable = `round_half_up(price * 10000 / (10000 + rate))`, tax = price − taxable), then split CGST/SGST (CGST rounded half-up, SGST = tax − CGST) or IGST (whole tax). Bill total = Σ rounded line totals; `round_off_paise` is always 0 in Phase 3 — no rupee rounding is applied and tax values are never altered to force a total.
- Never use `double` for money anywhere (UI formatting converts paise → string only).

## Checkout transaction (Phase 3, as implemented 2026-12-08)

One Drift `transaction { }`: load store → resolve invoice series/FY →
allocate invoice sequence via `invoice_counters` → idempotency check
→ re-read products/variants/tax profiles live → validate (active,
sellable, tax profile present) → recalculate bill with the GST/discount
engine → group stock by parent product and validate → validate
payments (non-cash must not exceed total; cash covers the remainder;
excess cash is change) → insert sale + items + payments → insert stock
movements → audit event (`sale_completed`) → commit and return the
persisted sale. Any failure rolls back everything; a duplicate
submission with the same idempotency key returns the original sale
instead of creating a second one. Full detail:
`docs/phase_3/PHASE_3_CHECKOUT_TRANSACTION.md`. Concurrency note:
Drift serializes checkouts on one connection; the whole transaction is
retried (up to 50 attempts, 50–200 ms backoff) on SQLite busy/locked
(codes 5/6), and a two-connection test proves exactly one of two
simultaneous checkouts for the last units wins while the loser fails
with insufficient stock.

## Demo data (Phase 1 seed, clearly labelled)

Seeded only when the DB is empty and `demo_mode` is on: 1 demo store
("Roventis Demo Store"), 5 categories, 12 Indian retail products with realistic
MRP/prices and barcodes, opening stock movements, standard tax profiles.
The UI badges demo data as **DEMO** and the seed can be wiped from Settings.
No sales are seeded — dashboard sales figures start at ₹0 honestly.
