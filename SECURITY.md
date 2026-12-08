# Security Policy — ROVENTIS RETAIL

## Supported versions

| Version | Supported |
|---|---|
| 0.3.0+1 (current) | Yes — security fixes accepted |
| Older | No — upgrade to the current release |

## Reporting a vulnerability

If you find a security issue, **do not open a public GitHub issue**.

Report it through a **private GitHub security advisory** on this
repository (Security → Advisories → Report a vulnerability), or contact
the maintainers through the repository's support channels (see
`SUPPORT.md`). Include:

- A description of the issue and its impact
- Steps to reproduce
- The affected version and platform
- Any suggested fix, if you have one

We will acknowledge the report, investigate, and coordinate a fix and
disclosure with you. Please allow reasonable time for a fix before any
public disclosure.

## Security baseline (what the application already does)

- **No hardcoded secrets.** None exist in the codebase; none may be added.
- **No default admin password.** The seeded demo owner has no PIN.
- **Parameterised queries only.** All data access goes through Drift;
  no string-built SQL with user input anywhere.
- **Input validation** on onboarding forms (required store name, 15-char
  GSTIN), file-picker magic-byte validation, 5 MB product-image limit.
- **Money integrity:** integer paise; no floating-point money.
- **Audit log table** (`audit_log`, append-only); mutations record events.
- **No telemetry by default.** No analytics SDK is included.
- **No payment card data.** The app records payment *modes and
  references* only — never card numbers or CVV. This is a hard rule.

## Known limitations (honest, not yet implemented)

- **No authentication / RBAC yet** (Phase 8). There is no PIN/password
  login, no roles, and no session locking in 0.3.0+1. Do not deploy the
  app where untrusted users share a device and expect access control.
- **Backups are not encrypted.** A backup folder contains the database
  and product images in the clear. Store backups where only trusted
  people can read them.
- **Local-first by design.** All business data stays on the device
  unless the user explicitly exports or backs it up. There is no sync
  (Phase 10) and no server component to secure.

## Dependency security

- Dependencies are reviewed at every phase gate.
- Dependabot checks Pub packages and GitHub Actions monthly
  (`.github/dependabot.yml`); major-version upgrades are not automatic.
- CI runs `flutter analyze` and the full test suite on Linux and Windows.

## What not to do

- Do not post credentials, database files, or customer data in issues,
  pull requests, or discussions.
- Do not test vulnerabilities against anyone else's deployment.
