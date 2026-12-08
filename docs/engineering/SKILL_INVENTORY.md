# Skill Inventory — ROVENTIS RETAIL (Phase 0)

Date: 2026-12-08. Registry searched: `~/workspace/custom-skills/` (~16,000 entries)
and `/opt/muse/skills/` (bundled product skills). Only skills actually inspected are
listed. Nothing was invented; absence from this list means not found or not inspected.

## Used in Phase 0 / Phase 1

| Skill | Location | Purpose | Available | Applicable | How it was used |
|---|---|---|---|---|---|
| ui-ux-pro-max | `~/workspace/custom-skills/ui-ux-pro-max/SKILL.md` | Design intelligence: styles, palettes, fonts, UX guidelines, stack guidance | Yes, but **broken script** (see below) | Partially | `generate_design_system("retail POS dashboard fintech")` run directly (the CLI `--design-system` path crashes). Its landing-page-oriented output (Glassmorphism, gold #F59E0B + purple, dark background) was **deliberately not adopted**: a dense, keyboard-first POS needs the brief's light enterprise palette and high contrast, not frosted-glass marketing styling. Adopted from it: typography pairing guidance (clean geometric sans), the pre-delivery checklist (no emoji icons, visible focus states, 4.5:1 contrast, reduced-motion, responsive breakpoints 375/768/1024/1440). Recorded in `docs/design/DESIGN_SYSTEM.md`. |
| flutter-dev | `~/workspace/custom-skills/flutter-dev/SKILL.md` | Flutter 3 + Dart guide: widget patterns, Riverpod/Bloc, GoRouter, performance, testing | Yes | Yes | Applied throughout Phase 1: Riverpod `NotifierProvider`/`ConsumerWidget`, GoRouter with shell route, `const` constructors, `ListView.builder`, 8pt spacing, breakpoints mobile <650 / tablet 650–1100 / desktop >1100, `<16ms` frame target, widget + unit + integration test split. |
| dart-flutter-patterns | `~/workspace/custom-skills/dart-flutter-patterns/SKILL.md` | Production Dart/Flutter idioms: null safety, sealed state, Riverpod, GoRouter auth guards, Dio, testing | Yes | Yes | Sealed `AsyncState` pattern, immutable state + `copyWith`, GoRouter redirect/guard shape (auth guard stubbed for Phase 8), no `!` without a guard, `select()` for granular rebuilds. |
| sqlite-development | `~/workspace/custom-skills/sqlite-development/SKILL.md` | Production SQLite: WAL, FK enforcement, STRICT tables, FTS5, safe migrations | Yes | Yes | Applied in the Drift layer: `PRAGMA foreign_keys = ON` per connection, WAL + `busy_timeout`, `BEGIN IMMEDIATE` for writes, money as integer paise, ISO-8601 UTC timestamps, 12-step rebuild rule for destructive migrations. See `docs/database/DATABASE_DESIGN.md`. |
| ui-design-system | `~/workspace/custom-skills/ui-design-system/SKILL.md` | Design-token / component-library discipline | Yes | Yes | Token-first approach: all colours/spacing/typography live in `lib/app/theme/` tokens; no hardcoded colours in widgets. |
| a11y / accessibility-audit | `~/workspace/custom-skills/a11y/SKILL.md`, `accessibility-audit` | Accessibility audit + WCAG | Yes | Yes | Phase 1 checklist only (semantic labels on icon buttons, focus order, contrast ≥ 4.5:1, minimum 48dp touch targets on Android). Full audit is a Phase 12 gate. |
| flutter-add-widget-test, flutter-add-integration-test | `~/workspace/custom-skills/flutter-add-widget-test/SKILL.md`, `flutter-add-integration-test/SKILL.md` | Widget + integration test authoring | Yes | Yes | Test layout in `apps/retail_app/test/` and `integration_test/`; widget tests for dashboard + POS shell, unit tests for money/tax. |
| git / github families | `~/workspace/custom-skills/git*/`, `github*/` | Git workflow, commits, releases | Yes | Yes | Phase gates commit per phase on `main`; conventional commit messages. No remote configured yet — push is a user decision (repo `roventis` org exists on GitHub, not yet used for this project). |

## Inspected, not applicable in Phase 0/1 (deferred to their phase)

| Skill | Why deferred |
|---|---|
| electron-dev, agency-desktop-app-engineer | Electron is not the stack; Flutter desktop is. |
| flutter-animations | Animation polish is Phase 1 light-touch only (150–300ms transitions); full motion spec later. |
| security-audit / penetration-testing families | Full audit is Phase 8/12; Phase 1 applies the baseline only (no secrets, parameterised queries via Drift, input validation). |
| performing-sqlite-database-forensics | Forensics tooling; not needed for a greenfield DB. |
| mobile-app-launch-checklist | Phase 12 release gate. |
| testing-for-broken-access-control | Phase 8 (RBAC) gate. |

## Defects found in installed skills

- **ui-ux-pro-max `scripts/search.py` is broken as installed:** line 19 imports
  `persist_design_system` from `design_system.py`, which defines no such function
  (it defines `PersistenceManager` and `generate_design_system`). Any `--design-system`
  / `--persist` / `--stack` invocation crashes with `ImportError`. Workaround used:
  call `generate_design_system(query, project)` directly from `design_system.py`.
  The skill file itself was **not** modified (vendored skill, read-only in practice).
