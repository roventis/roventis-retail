# Phase 2 — Architecture

Date: 2026-12-08 · App version: 0.2.0

## Layering

```
UI pages (features/products, features/taxonomy, features/barcodes,
          features/import_export)
  │ Riverpod providers (products_providers, scanner_field)
  ▼
Services (features/catalog: CatalogService, TaxonomyService,
          BarcodeService, ProductImageService)
  │ Pure domain (core/barcode, core/catalog, core/csv, core/scanner)
  ▼
Drift database (core/database/app_database.dart, schema v2)
```

Rules that were enforced:

- No SQL in widgets. Widgets read through providers and write through
  services. The only direct `db` calls in UI code are reads for lists
  the service layer does not own (scan history, barcode registry).
- Money is integer paise everywhere. UI text fields parse through
  `parseMoneyToPaise`; tax rates are integer basis points; percents in
  dialogs convert with integer-only parsing (no `double`).
- Every write that touches more than one table runs inside a Drift
  transaction, and writes an `audit_log` row in the same transaction.
- No hardcoded GST law. Rates, splits, inclusivity and effective dates
  are data in `tax_profiles`; the UI carries a "verify with a qualified
  tax professional" note and a CBIC reference link.

## Barcode model

`product_barcodes` is the single barcode table (reused from v1, extended
in place). One row = one registration:

- `barcode` — raw value as scanned/typed.
- `normalized` — canonical form used for uniqueness and lookup:
  spaces/hyphens stripped; Code 39 uppercased; Code 128 case preserved.
- `format` — detected format (`ean8`, `ean13`, `upca`, `upce`, `code39`,
  `code128`, `internal`, `unknown`).
- `product_id` + optional `variant_id` — exactly one owner.
- `is_primary` — one primary per product (service-enforced).
- `is_active` — deactivation frees the normalized value for reuse;
  archiving a product does **not** release its barcodes.

Uniqueness is enforced twice: the service checks before insert, and
the partial unique index `idx_barcodes_normalized_active`
(`ON product_barcodes (normalized) WHERE is_active = 1`) enforces it
in SQLite. Lookup (`findProductByBarcode`) resolves the normalized
active barcode and, for variant barcodes, returns the parent product
plus the variant.

Validation (`core/barcode/barcode.dart`, pure functions, 32 tests):

- GS1 check digits for EAN-8 / EAN-13 / UPC-A, including UPC-E
  expansion to UPC-A.
- Code 39 is uppercase-only by detection: any lowercase letter makes
  the value Code 128, so case is preserved instead of being silently
  uppercased.
- Digit codes are detected after stripping spaces/hyphens, so a wedge
  that emits `8901 0308-9500 8` still resolves as EAN-13.
- Code 128 accepts any printable ASCII; internal codes start with
  `RRT-`.

## SKU model

`sku_registry` is the store-wide uniqueness registry for products and
variants. A SKU is normalized (trim, uppercase, whitespace → `-`) and
registered in the same transaction as its owner; changing a SKU moves
the registry entry; archiving never releases a SKU. Generated SKUs
follow `RRT-<CATEGORY-PREFIX>-<6-digit sequence>` (e.g.
`RRT-GROC-000001`), with the sequence taken from the highest existing
sequence for that prefix + 1.

## Scanner architecture

USB/Bluetooth HID scanners behave as keyboards: characters arrive as
key events, terminated by Enter (or Tab). There is no USB driver and
no global key capture.

- `BarcodeScannerService` (`core/scanner/scanner_service.dart`) owns
  state: `startListening`/`stopListening`, `handleKeyEvent`,
  `handleSubmitted`, config (terminator, prefix/suffix, max length,
  inter-key gap, duplicate window) persisted in `settings` under
  `scanner_config`.
- A scan is a burst of key-down events with inter-key gaps below the
  configured threshold (default 120 ms), ended by the terminator.
  Slow typing is flagged `fromScanner = false` and still delivered as
  a manual entry — never mistaken for a scan.
- Duplicates inside the configured window (default 2 s) are flagged,
  not re-looked-up.
- The UI capture surface is `ScannerCaptureField`: a `TextField` with
  its own `FocusNode`; key events are forwarded via a wrapping
  `Focus.onKeyEvent` (this Flutter version has no `TextField.onKeyEvent`),
  and a consumed terminator suppresses the duplicate `onSubmitted`.
  Capture happens only while the field is focused and listening — app
  shortcuts and normal form typing are untouched.
- Every lookup writes a `scan_events` row (`found`/`unknown`), which
  powers the scan-history list.
- Unknown barcode flow: the panel shows the scanned value, explains it
  is not registered, and offers Create Product, which opens
  `/products/new?barcode=<value>` with the barcode prefilled. Nothing
  is ever created silently.

## CSV

- Parsing uses the maintained `csv` package (RFC 4180: quoted fields,
  commas, embedded newlines, UTF-8 BOM, CRLF/CR normalisation) —
  never line/comma splitting.
- `CsvService` is an instance class: `parse` → `validateRows` →
  `importRows`. Validation is row-level (name/SKU required, SKU and
  barcode duplicates in-file and in-DB, money/HSN/unit/tax checks,
  category/brand existence unless `createMissingTaxonomy`).
- Import is all-or-nothing: `importRows` validates first, then runs
  inside one transaction; any failure rolls everything back. This was
  proven by test, including the nested-transaction case (import calls
  `CatalogService.createProduct`, which opens its own transaction —
  Drift savepoints make this correct).
- Export escapes formula-injection cells (`=`, `+`, `-`, `@`, tab, CR)
  by prefixing `'`; the import/export page documents this visibly.

## Product images

`ProductImageService` stores files under the app documents directory
at `product_images/<productId>/<uuid>.<ext>` and only the relative
path in the DB. Validation: extension jpg/jpeg/png/webp, max 5 MB,
magic-byte header check (JPEG `FF D8 FF`, PNG signature, WebP
`RIFF…WEBP`). First image becomes primary; removing the primary
promotes the next; the product's `imagePath` tracks the primary.
Files are deleted only after the DB transaction commits. Uploaded
files are never executed and never leave the device.

## Navigation

New routes (all inside the shell): `/products`, `/products/new`
(`?barcode=` prefills the barcode section),
`/products/:id`, `/products/:id/edit`, `/categories`, `/brands`,
`/tax`, `/barcodes`, `/import-export`. Sidebar gains Categories,
Brands, Barcodes, HSN & Tax, Import / Export; the same entries are
under More on mobile. In-app product navigation uses
`Navigator.push` (modal form/details over the catalog); the scanner
uses `context.push` for the create-product flow so it can pop back.
POS's stale "add products in Phase 2" hint now points at Products.

## What Phase 2 deliberately does not do

No checkout, payments, invoices, stock deduction/adjustment,
purchases, printing, returns, cloud sync, auth/RBAC, or variant
stock balances. Those remain later phases; the screens for them
still say so honestly.
