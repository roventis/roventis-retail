# ROVENTIS RETAIL

Professional retail POS, inventory and business management system by
**Roventis Technologies**. Free and open source. Offline-first, local-first,
synchronisation-ready.

- **Platforms:** Windows 10/11 Desktop + Android (shared Flutter codebase)
- **Language:** Dart · **Framework:** Flutter 3.35
- **Currency:** INR (₹) · **Locale:** English (India)
- **Version:** 0.1.0 (Phase 1 — application foundation)

## Status

**Phase 1 complete (2026-12-08).** See
[`docs/releases/PHASE_1_REPORT.md`](docs/releases/PHASE_1_REPORT.md).

What works now: premium app shell (sidebar / bottom nav, light + dark
themes, design tokens), dashboard with metrics from real database queries,
POS screen interface with live product search, barcode lookup and an
in-memory cart, onboarding store setup, and a Drift/SQLite database with
migrations and a clearly-labelled demo dataset.

What does **not** work yet: checkout (Phase 3), product management
(Phase 2), inventory/purchases (Phase 4), printing (Phase 5), sales/returns
(Phase 6), reports (Phase 7), security/RBAC (Phase 8), Android companion
completion (Phase 9), sync (Phase 10). Those screens show an honest
"coming in Phase N" state — nothing is faked.

## Quick start

```bash
cd apps/retail_app
flutter pub get
dart run build_runner build --delete-conflicting-outputs  # Drift codegen
flutter analyze
flutter test
flutter run -d linux    # desktop proxy on Linux
flutter run -d windows  # on a Windows machine
flutter run -d android  # with Android SDK installed
```

Requirements: Flutter 3.35 stable, Dart 3.9. Windows builds need Visual
Studio 2022 (Desktop development with C++). Android builds need the
Android SDK + JDK 17.

## Documentation

- Architecture: `docs/architecture/ARCHITECTURE.md`
- Database design: `docs/database/DATABASE_DESIGN.md`
- Design system: `docs/design/DESIGN_SYSTEM.md`
- Roadmap: `docs/engineering/DEVELOPMENT_ROADMAP.md`
- Environment audit: `docs/engineering/ENVIRONMENT_AUDIT.md`
- Skill inventory: `docs/engineering/SKILL_INVENTORY.md`

## Money

All money is integer paise — never `double`. See
`apps/retail_app/lib/core/money/money.dart`.

## Licence

MIT — see `LICENSE`. No warranty; GST field coverage is not a claim of
legal compliance. Tax settings must be verified by a qualified Indian tax
professional before live use.
