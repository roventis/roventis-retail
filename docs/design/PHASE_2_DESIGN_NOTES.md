# Phase 2 — Design Notes

Date: 2026-12-08 · App version: 0.2.0

## What changed visually

Phase 2 adds five screen groups, all built from the Phase 1 design
system (tokens in `lib/app/theme/tokens.dart`, components in
`lib/shared/widgets/app_widgets.dart`). No new colours, no new type
scale, no new spacing ramp.

- **Products** — catalog table (thumbnail, name, SKU, primary barcode,
  category, brand, cost, price, MRP, tax, status, updated, actions),
  metric chips (Total / Active / Archived / Multi-barcode), debounced
  search, category/brand/status/sort filters, 25-row pagination, bulk
  archive. The table is wider than 1280 px, so it scrolls horizontally
  on smaller desktop windows — the same as a real POS back office.
- **Product form** — seven grouped sections (Basic, Classification,
  Pricing, Tax & HSN, Barcodes, Variants, Images), inline validation,
  service errors in a banner, archived-product warning with disabled
  Save + Restore.
- **Product details** — image/placeholder, facts grid, barcode and
  variant lists, audit history with readable action labels.
- **Categories** — hierarchy tree with indent + expand/collapse,
  product counts, Active/Archived/All chips.
- **Brands / HSN & Tax** — searchable tables with the same row-action
  pattern; tax page carries the "verify rates with a qualified tax
  professional" note and CBIC reference link.
- **Barcodes** — scanner test panel (capture field, config, last-scan
  card, scan history) above the registry table.
- **Import / Export** — five-step wizard with a visible step indicator,
  mapping dropdowns, preview table, full inline error list, and a
  report step; export section with entity/scope selectors and the
  formula-injection note.

## Navigation

Sidebar (desktop): Dashboard, POS, Products, Categories, Brands,
Barcodes, HSN & Tax, Import / Export, Inventory (Phase 4), Sales
(Phase 6), Reports (Phase 7), Settings. Mobile keeps five bottom
destinations (Dashboard, POS, Products, Sales, More); the new pages
live under More.

## Golden screenshots

12 goldens under `test/goldens/phase_2/` (1280×800, real Inter font
and Material icons, plus one dark-theme catalog golden). They are
golden-test output — labelled as such in the test files — not live
Windows screenshots. The catalog golden shows the table's left
portion with horizontal scroll, as on a real desktop window; the
brands/HSN goldens show the last row (Tata / 3402) reachable by
scroll, not cut off by overflow.

## Known visual limitations

- Product thumbnails are placeholders until a real image is added
  (image picker is a Windows file dialog — unverified on this host).
- The catalog table needs horizontal scroll below ~1400 px width.
- The import wizard's preview golden has the wizard header scrolled
  off-screen because the test scrolls to the preview content; the
  preview table and error list — the point of that golden — are fully
  visible.
