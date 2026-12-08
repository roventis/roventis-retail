# Contributing to ROVENTIS RETAIL

Thank you for considering a contribution. ROVENTIS RETAIL is developed by
Roventis Technologies as a serious offline-first retail product. The
rules below keep the codebase honest: verified over claimed, shared over
forked, and no feature called done because its UI exists.

## Development environment

- **Flutter 3.35.7** and **Dart 3.9.2** — the release is pinned to these
  versions. Do not upgrade Flutter "to the latest" in a drive-by commit.
- Linux: Ubuntu 24.04 (or equivalent) with GTK 3 development packages,
  CMake, Ninja, Clang. See `docs/platforms/linux.md`.
- Windows: Windows 10/11 with Visual Studio 2022 ("Desktop development
  with C++"). See `docs/platforms/windows.md`.
- Git, and the Flutter SDK on `PATH`.

```bash
git clone https://github.com/roventis/roventis-retail.git
cd roventis-retail/apps/retail_app
flutter pub get
flutter test
```

## Repository structure

```text
apps/retail_app/        Flutter application (lib/, test/, windows/, linux/)
tools/portable-launcher/  Dependency-free C# portable launcher (Windows)
scripts/                Linux AppImage build, Windows portable build, release entry
packaging/linux/        AppImage metadata (desktop entry, icon, AppRun)
docs/                   Architecture, database, platforms, release, security, testing
.github/workflows/      CI (Linux + Windows)
```

Keep the Flutter project inside `apps/retail_app/`. Do not move build
paths. Native platform folders are only for startup, window handling,
launcher, and packaging — catalog, variants, barcodes, categories,
brands, HSN/GST, POS, cart, discounts, GST engine, sales, invoices,
payments, receipt preview, dashboard, database, migrations, settings,
and backup/restore must remain shared, never forked per OS.

## Branch naming

- `feature/<short-topic>` — new functionality
- `fix/<short-topic>` — bug fixes
- `docs/<short-topic>` — documentation only
- `chore/<short-topic>` — tooling, CI, housekeeping

Work from `main`, keep branches short-lived, and open a pull request
against `main`.

## Commit message conventions

Use Conventional Commits, one logical change per commit:

```text
feat(pos): add split tender validation
fix(dashboard): refresh metrics after successful checkout
docs(architecture): add checkout sequence diagram
ci: add Windows build job
chore(github): configure dependabot
```

- `feat`, `fix`, `docs`, `ci`, `chore`, `test`, `refactor` are the
  usual types.
- The subject is imperative and specific. Explain the *why* in the body
  when it is not obvious.
- Never rewrite published history. Never force-push.

## Formatting rules

```bash
cd apps/retail_app
dart format --set-exit-if-changed lib test
flutter analyze
```

- `dart format` is mandatory; CI enforces it.
- `flutter analyze` must report no issues.
- Follow the existing code style (Riverpod providers, Drift DAOs,
  integer-paise money — never floating-point money).

## Testing requirements

```bash
cd apps/retail_app
flutter test
```

- The full suite must pass in a single run (currently 277 tests).
- New behaviour needs a test. A regression fix needs a regression test
  that fails without the fix (a negative control — see
  `test/dashboard_refresh_test.dart` Test A).
- Do not delete tests, skip tests, or weaken assertions to obtain a pass.
- Golden tests render dates in the ambient timezone; keep that in mind
  when adding goldens.
- The single-instance guard test spawns `dart` from `PATH` — keep
  `dart` on `PATH` when running tests.

## Product rules (non-negotiable)

- **Free/open tooling, INR, English (India), offline/local-first.**
- **Money is integer paise only.** GST rates are configurable data in
  basis points, never hardcoded law. Passing tests are not statutory GST
  compliance — validate with a tax professional.
- **No fake e-invoice or e-way-bill functionality.**
- **No hardcoded secrets, no default production admin password, no
  plaintext PIN/password, never store card numbers/CVV/PIN.**
- **Telemetry off by default.**
- **Financial records are never silently deleted.**
- **Stock is never silently overwritten.** The append-only
  stock-movement ledger is the source of truth; quantities are in
  milli-units.
- **Checkout is atomic and idempotent.**
- **Existing business data must never be deleted, reset, destructively
  migrated, or silently replaced.**
- UPI/card tender entry is manually confirmed by the cashier. There is
  no payment gateway; do not add one without explicit direction.
- Receipt preview only — no printing until Phase 5.

## Pull request process

1. Open an issue first for anything larger than a typo, and link it.
2. Keep the PR focused: one feature or fix, no unrelated changes.
3. Fill in the pull request template (summary, changes, testing,
   screenshots for UI changes, regression risk, platform affected).
4. Make sure format, analyze, and the full test suite pass locally.
5. Add or update documentation for user-visible changes.
6. A maintainer reviews; address feedback in new commits on the same
   branch (do not rewrite the branch).

## Reporting bugs

Use the bug-report issue template and include: app version, OS and
version, exact steps to reproduce, expected vs actual behaviour, and
relevant logs. Screenshots help. Never include real customer data,
real database files, or credentials in an issue.
