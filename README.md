# ROVENTIS RETAIL

Professional retail POS, inventory and business management system by
**Roventis Technologies**. Free and open source. Offline-first, local-first,
synchronisation-ready.

- **Platforms:** Windows 10/11 Desktop + Android (shared Flutter codebase)
- **Language:** Dart · **Framework:** Flutter 3.35
- **Currency:** INR (₹) · **Locale:** English (India)
- **Version:** 0.2.0 (Phase 2 — product catalog & barcode)

## Status

**Phase 2 complete (2026-12-08) — PASSED WITH LIMITATIONS.** See
[`docs/releases/PHASE_2_COMPLETION_REPORT.md`](docs/releases/PHASE_2_COMPLETION_REPORT.md).

What works now: everything from Phase 1, plus a full product catalog
(create/view/edit/archive, variants, SKU registry, multiple barcodes
with GS1 validation, categories, brands, HSN classifications, GST tax
profiles), a Windows HID barcode-scanner test screen (simulated wedge
input — no physical scanner verified), CSV import (all-or-nothing,
row-level errors) and export (formula-injection-safe), product images
stored in the app data directory, and a v1→v2 database migration that
preserves all demo data.

What does **not** work yet: checkout (Phase 3), inventory/purchases
(Phase 4), printing (Phase 5), sales/returns (Phase 6), reports
(Phase 7), security/RBAC (Phase 8), Android companion completion
(Phase 9), sync (Phase 10). Those screens show an honest
"coming in Phase N" state — nothing is faked. The Windows build was
not run on this Linux host, and no physical scanner was tested.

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
