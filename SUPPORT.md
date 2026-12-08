# Support — ROVENTIS RETAIL

## Getting help

- **Read the docs first:** `README.md` (quick start), `docs/` (architecture,
  database, platforms, release), and `ROADMAP.md` (what exists vs what is
  planned).
- **Installation problems:** see `docs/release/` and the platform guides
  in `docs/platforms/`.
- **Known limitations:** see the README and `ROADMAP.md` — several
  behaviours (printing, refunds, RBAC, sync) are explicitly planned
  future phases, not bugs.

## Reporting a problem

Open a GitHub issue using the matching template:

- **Bug report** — something that exists does not work as documented.
  Include: app version, OS and version, exact steps to reproduce,
  expected vs actual behaviour, and relevant logs. Screenshots help.
- **Feature request** — something that does not exist yet. Check the
  roadmap first; if it is a planned phase, say so.
- **Documentation problem** — a doc is wrong, missing, or unclear.

**Do not include** real customer data, real database files, credentials,
or secrets in any issue. Use the demo dataset for reproduction steps.

## Security issues

Do **not** open a public issue for a vulnerability. Follow `SECURITY.md`
(private GitHub security advisory).

## What support does not cover

- GST or tax advice. GST rates are configurable data; passing tests are
  not statutory GST compliance. Validate tax treatment with a tax
  professional.
- Recovery of deleted business data. The app never silently deletes
  data, but it cannot restore data you deleted or overwrote outside the
  app. Use Settings → Backup & restore regularly.
- Windows verification questions are answered by the verification report
  in the repository; the Windows EXE is unverified until a real Windows
  build and test run is reported.
