# Security — ROVENTIS RETAIL

Status: Phase 1 baseline. Full implementation in Phase 8; audit in Phase 12.

## Baseline already in place (Phase 1)

- **No hardcoded secrets.** None exist in the codebase; none may be added.
- **No default admin password.** The seeded demo owner has no PIN at all.
- **Parameterised queries only.** All data access goes through Drift; no
  string-built SQL with user input anywhere.
- **Input validation** on onboarding forms (required store name, 15-char GSTIN).
- **Money integrity:** integer paise; no floating-point money.
- **Audit log table** exists (`audit_log`, append-only); seed + store setup
  already write to it. Mutations from Phase 3 onward must record an event.
- **No telemetry** by default. No analytics SDK is included.
- **No payment card data.** The app records payment *modes and references*
  only — never card numbers or CVV. This is a hard rule for all phases.

## Phase 8 requirements (normative, not yet implemented)

- PIN/password storage: salted, memory-hard hash (Argon2id via a vetted
  package, or platform secure storage + server-side equivalent); never
  plaintext, never reversible.
- RBAC at the **service layer**, not only in the UI: owner / admin / manager /
  cashier / inventory manager / accountant, with permission checks on every
  sensitive operation (tax settings, deleting completed transactions, refunds,
  cash drawer, backups).
- Session locking, administrative approvals for sensitive actions, security
  event history.
- Safe file import (CSV import in Phase 2: size limits, encoding checks,
  no formula injection into exports without quoting).
- Database backups with permission control; backups must not contain
  plaintext credentials.
- Dependency vulnerability review at every phase gate.
- Sync authentication (Phase 10): per-device credentials, TLS, server-side
  validation of every synced record.

## Data handling

- All business data stays on the device unless the user explicitly configures
  sync (Phase 10) and consents. Nothing is uploaded in Phase 1.
- Logs must never contain PINs, passwords, tokens, or full customer PII.
