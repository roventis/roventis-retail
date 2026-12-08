## Summary

<!-- What does this pull request do, and why? One or two paragraphs. -->

## Changes made

<!-- List the main changes. Keep it factual; link related issues with
`Fixes #123` or `Relates to #123` where applicable. -->

-
-

## Testing performed

<!-- How was this verified? Be specific: commands run, exact results,
platforms. Do not claim a test passed unless it actually ran. -->

- [ ] `dart format --set-exit-if-changed lib test` — clean
- [ ] `flutter analyze` — no issues
- [ ] `flutter test` — all tests pass (___ / ___)
- [ ] Packaged-app check (Linux AppImage / Windows portable EXE)
- [ ] Manual steps: <!-- describe, or "not applicable" -->

## Screenshots

<!-- Add before/after screenshots for any UI change. Delete this section
if the change has no visible effect. -->

## Regression risk

<!-- What could this break? Which existing behaviour did you check?
Call out GST, checkout, invoice numbering, stock ledger, backup/restore,
and the single-instance guard explicitly if they are anywhere near the
change. -->

## Platform affected

- [ ] Shared code (Windows + Linux)
- [ ] Linux only
- [ ] Windows only
- [ ] Documentation / CI only

## Checklist

- [ ] No Phase 4 scope creep: this change does not start or smuggle in
      Phase 4 inventory work (variant-level stock, suppliers, purchase
      orders, stock reconciliation).
- [ ] No business logic changed unless the PR summary says so and the
      tests cover it.
- [ ] Money stays in integer paise; no floating-point money math added.
- [ ] No secrets, credentials, real customer data, or real databases
      included.
- [ ] No AppImage, EXE, or other binaries committed.
- [ ] New/changed behaviour is covered by tests where applicable.
