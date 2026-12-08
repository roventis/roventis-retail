# Design System — ROVENTIS RETAIL

Product: ROVENTIS RETAIL · Version 0.1.0 · Direction: premium enterprise /
modern financial software / minimalist retail management.
Source of truth in code: `apps/retail_app/lib/app/theme/tokens.dart` —
**no colour, spacing, radius or type value is hardcoded in any widget.**

## Tokens

### Colour (light theme — default)

| Token | Value | Use |
|---|---|---|
| `bg` | #F5F7FA | Primary background |
| `bgSecondary` | #EEF2F7 | Secondary background / table header |
| `surface` | #FFFFFF | Cards, dialogs, inputs |
| `sidebarBg` | #101828 | Desktop sidebar |
| `textPrimary` | #172033 | Headings, body |
| `textSecondary` | #667085 | Descriptions, captions |
| `accent` | #315CF5 | Primary actions, links, focus |
| `accentTeal` | #12B8A6 | Secondary accent, success-adjacent highlights |
| `success` | #16A36A | Positive, in-stock |
| `warning` | #E9A23B | Low stock, caution |
| `danger` | #E5484D | Errors, delete, out of stock |
| `info` | #3687DB | Informational |
| `border` | #E4E9F0 | Borders, dividers |

### Colour (dark theme)

Background #0F172A, surface #182230, sidebar #0B1220, text #EDF3FA /
#8793A5, accent #5B7CFF (lightened for 4.5:1 on dark), same semantic
success/warning/danger/info. All semantic tokens exist in both themes.

### Spacing — 8pt grid

4, 8, 12, 16, 24, 32, 48. Component padding 12/16, page padding 24 (desktop)
or 16 (mobile), card gap 16, section gap 24.

### Radii

Small 6, medium 10, large 14, pill 999. Cards 14, inputs/buttons 10.

### Typography — Inter (SIL OFL, via `google_fonts` if available offline-safe
fallback: system sans; Phase 1 bundles Inter through the Flutter default
until the font asset is added — see limitations)

| Style | Size / Weight / Use |
|---|---|
| Display | 28 / 700 — page titles (desktop) |
| H1 | 22 / 700 — page titles (mobile) |
| H2 | 17 / 600 — section headings |
| H3 | 15 / 600 — card titles |
| Body | 14 / 400 — primary text |
| Body small | 13 / 400 — secondary text |
| Caption | 12 / 500 — labels, table headers (uppercase, letter-spaced) |
| Money | 20–28 / 700, tabular numerals — totals, metric values |
| Mono/numeric | tabular figures everywhere money, qty or analytics appear |

Line height 1.4 body, 1.2 headings. Minimum body text 13px on desktop,
14px on mobile. Contrast ≥ 4.5:1 for text in both themes.

## Components (Phase 1 library, `shared/widgets/`)PrimaryButton / SecondaryButton / DangerButton / IconButton (48dp touch
target on mobile, 36dp desktop), SearchField, BarcodeField (HID wedge ready),
AppTextField, AppDropdown, DataTable shell with pagination, Dialog /
ConfirmDialog, MetricCard, StatusChip, AppSidebar, TopBar, Tabs, FilterChip,
EmptyState, LoadingState, ErrorState, Toast (SnackBar wrapper), ProductCard,
MiniBarChart (custom-painted, no chart dependency in Phase 1).

Rules: buttons show a visible focus ring; destructive actions always confirm;
forms validate inline with the error under the field; empty states explain
what to do next; loading states never block the sidebar.

## Phase 2 additions (2026-12-08)

No new colours, type scale, or spacing ramp. Phase 2 screens reuse the
Phase 1 tokens and components only: catalog DataTable with metric
chips and filters, 7-section product form, hierarchy tree, tabbed
HSN & Tax page, scanner test panel, 5-step CSV wizard. New sidebar
items: Categories, Brands, Barcodes, HSN & Tax, Import / Export.
Detail: `docs/design/PHASE_2_DESIGN_NOTES.md`.

## Layout

- **Desktop (≥1100px):** fixed dark sidebar 248px (collapsible to 72px icon
  rail), top bar with store switcher/search/user, content max-width 1440px.
- **Tablet (650–1100px):** collapsible sidebar, 2-column grids.
- **Mobile (<650px):** bottom navigation (Dashboard, POS, Products, Sales,
  More), full-width cards, 48dp targets, thumb-reachable primary actions.
- POS cashier layout (desktop): left product grid + search, right cart column
  380px with sticky totals; keyboard-first (F2 search, F3 customer, F4 pay,
  F6 hold, F7 retrieve, Ctrl+Enter checkout — wired in Phase 3).

## Motion & accessibility

- Transitions 150–300ms, ease-out; `prefers-reduced-motion` respected via
  Flutter's `MediaQuery.disableAnimations` where applicable.
- All icon buttons have semantic labels; focus order follows visual order;
  keyboard shortcuts are listed in-app (POS help). WCAG 2.1 AA target;
  full audit is a Phase 12 gate.

## UI/UX Pro Max note

The skill's generated system (Glassmorphism, gold/purple, dark landing-page
palette) was evaluated and **not adopted** for the product UI: it optimises
marketing conversion, not dense transactional work. Its checklist items
(no emoji icons, focus states, 4.5:1 contrast, reduced motion, responsive
breakpoints) were adopted and are reflected above.
