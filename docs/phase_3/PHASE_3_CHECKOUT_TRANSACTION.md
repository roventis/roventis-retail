# Phase 3 Checkout Transaction

Date: 2026-12-08 · Repo: `~/workspace/roventis-retail` · Branch: `main`
Implementation: `apps/retail_app/lib/features/checkout/checkout_service.dart`
(`CheckoutService`). Tests: `test/checkout_test.dart`. Companion
docs: `PHASE_3_ARCHITECTURE.md`, `PHASE_3_DATABASE_MIGRATION.md`,
`PHASE_3_GST_CALCULATIONS.md`, `PHASE_3_PAYMENT_RECORDING.md`.
Completion report: `docs/releases/PHASE_3_COMPLETION_REPORT.md`.

## Contract

One logical checkout = one `CheckoutRequest` with a stable
`idempotencyKey`. The caller (POS page) generates one key per cart
(`PosCart.idempotencyKey`, a UUID) and reuses it for retries of that
same cart; a new cart gets a new key (`PosCart.clear()` rotates it).
Re-submitting the same key returns the already-created sale instead
of creating a second one.

`completeCheckout` returns a `CompletedSale` (persisted `Sale` +
items + payments + `changeDuePaise`) built by **re-reading the
persisted rows** — never from the request or the cart. Every failure
is a `CheckoutException` with a machine-readable `code` and a
cashier-safe `message` shown as-is.

## Transaction flow (in order, inside one Drift transaction)

`completeCheckout` first validates the request shape outside the
transaction (non-empty key, non-empty lines, positive quantities,
discounts within range, inter-state state code present, at least one
payment, every payment amount > 0), then runs
`_completeInTransaction` inside `db.transaction(...)`:

1. **Load the store.** No store configured → `no_store`. The sale
   timestamp is `request.at ?? now`, converted to UTC (`at` exists so
   tests can pin the date for invoice financial year and dashboard
   boundaries).
2. **Invoice counter FIRST.** The series is resolved from the
   `invoice_prefix` setting (default `RVT`, upper-cased, rejected
   when it contains spaces or slashes) and the financial year from
   the sale date. The counter row is then allocated (see below).
   The store read and the series read happen before it, but the
   counter increment is the **first write** inside the transaction,
   so the write lock is held before any stock or idempotency read is
   trusted.
3. **Idempotency check.** `saleByIdempotencyKey` — if a sale already
   exists for the key, an internal `_DuplicateCheckout` marker is
   thrown. The throw rolls this transaction back (counter increment
   undone) and the caller loads and returns the original sale.
4. **Re-read live data and recalculate.** `_buildLiveLines` re-reads
   every product, variant, and tax profile from the database and
   builds priced lines from **current** values. Nothing from the cart
   UI is trusted: prices, tax, and names come from live rows. A
   missing product → `product_missing`; an archived product →
   `product_archived`; a missing or wrong-product variant →
   `variant_missing`; an archived variant → `variant_archived`; a
   missing or inactive tax profile → `tax_profile_missing`. A product
   with no profile is treated as 0% GST. The bill is then
   recalculated with `calculateBill` (see
   `PHASE_3_GST_CALCULATIONS.md`).
5. **Stock validation.** Required quantities are grouped by parent
   product — variant stock is NOT tracked separately; all variants
   draw from the parent pool. Each product's balance is read from
   the ledger (`stockBalanceMilli`) inside the transaction, after
   the counter write, so the balance is current. Requested >
   available → `insufficient_stock` ("Not enough stock for X: N
   requested, M available."). Stock can never go negative through
   checkout.
6. **Payment validation** against the recomputed total (see
   `PHASE_3_PAYMENT_RECORDING.md`): non-cash tenders must not exceed
   the total; cash must cover the remainder; excess cash is change.
7. **Persist, in this order:** the `sales` row; one `sale_items` row
   per line (with full snapshots); one `payments` row per tender;
   one `stock_movements` row per parent product
   (`movementType='sale'`, `referenceType='sale'`,
   `referenceId=<sale id>`, negative milli-unit delta,
   `balanceAfterMilli` recorded); one audit row (`sale_completed`,
   entity type `sale`, details JSON with invoice, total paise, item
   count, and payment methods).
8. **Return** the sale re-read by idempotency key, with its items
   and payments.

Any failure at any step rolls the whole transaction back: no partial
sale, no orphaned items, payments, or stock movements can exist.
Failed transactions also roll back the counter increment, so failed
attempts never consume an invoice number — verified by the
duplicate-idempotency and rollback tests.

## Invoice allocation

`_allocateSequence(series, fy)`:

1. Insert the counter row if absent — `INSERT ... ON CONFLICT
   DO NOTHING` with the conflict target on the `{series,
   financialYear}` unique key (not the row id; targeting the row id
   was a bug found during development, fixed before completion).
2. A single `UPDATE invoice_counters SET last_sequence =
   last_sequence + 1 WHERE series = ? AND financial_year = ?` — the
   increment reads the committed value, so concurrent allocators
   cannot return the same sequence.
3. Read the row back and return `lastSequence`.

The invoice number is formatted as `<SERIES>/<FY>/<SEQUENCE>`,
sequence zero-padded to 6 digits, e.g. `RVT/2026-27/000001`. The
financial year is the Indian FY (April 1 start): 2026-12-08 →
`2026-27`, 2027-04-01 → `2027-28`.

**Numbering is sequential but NOT claimed gapless under all failure
modes.** Within a single committed transaction the counter and the
sale commit together, and a rolled-back attempt consumes nothing;
the code makes no stronger guarantee (for example about behaviour
under a process crash mid-transaction), and no gapless-numbering
claim should be made to users.

## Idempotency

- The `sales.idempotencyKey` column is unique at the database level,
  so even a caller that bypassed the service check could not create
  a second sale with the same key.
- A duplicate submission returns the original `CompletedSale`
  (re-loaded from the database, with change due recomputed from the
  stored payments) — the cart is not charged twice and stock is not
  deducted twice.
- The key is stable per logical cart: the POS page reuses it across
  retries of the same cart (including after a `CheckoutException`
  such as insufficient stock, once the cashier fixes the cart), and
  rotates it only when the cart is cleared for a new sale.

## Rollback verification

`CheckoutService.failureInjection` is a test-only hook
(`CheckoutFailurePoint.none | afterSale | afterItems |
afterPayments | afterStock`). Production code never sets it. When
set, the service throws inside the transaction after the named step.
The tests assert that a failure after the sale insert, after items,
after payments, and after stock movements each leaves **nothing**
behind: no sale row, no items, no payments, no stock movement, no
consumed invoice number. Payment-mismatch and insufficient-stock
failures are likewise asserted to leave no partial records.

## Concurrency

The requirement: if two sales race for the same final units, exactly
one succeeds and the loser fails safely with insufficient stock.

**Same connection.** Drift serialises operations on one connection.
The test runs two checkouts of all 120 Tata Salt units concurrently
on the same database: exactly one returns a `CompletedSale`, the
other fails with `insufficient_stock`, one sale row exists, and the
stock balance is 0.

**Two connections.** The test uses a file-backed database with two
independent connections in two separate isolates (isolates are
required: in one isolate, a busy-waiting writer would block the only
thread that could release the lock). Each isolate buys all 120 salt
units. Result: exactly one succeeds, the other fails with
`insufficient_stock`, one sale row exists, stock is 0. The
serialization comes from the counter-first write lock plus the
in-transaction stock re-read.

**Busy handling.** The service retries the whole transaction on
SQLite result codes 5 (`SQLITE_BUSY`) and 6 (`SQLITE_LOCKED`), up
to 50 attempts with 50–200 ms backoff (50 + (attempt−1)×10 ms,
capped at 200 ms). Retrying is safe: a failed attempt rolled back,
and idempotency makes a retry safe even if an earlier attempt
actually committed (the key then returns the original sale). The
retry exists because the C-level `PRAGMA busy_timeout = 5000` is
**not** honoured by the `sqlite3` build in this environment —
verified by experiment, a second writer failed after ~70 ms despite
the pragma — so contention is retried at the Dart level.

**Connection wedging (test-environment observation).** During
development, a losing isolate repeatedly failed with extended code
517 (`SQLITE_BUSY_SNAPSHOT`) at the invoice-counter insert on every
retry, long after the winner had committed and closed. Investigation
showed the failure is connection-local Drift state left by racing
an open: Drift caches a failed open/migration on a connection
object permanently, so a poisoned connection never recovers by
retrying — only a fresh connection does. The two-connection test
therefore opens connections through a helper that recreates the
connection when the open races (up to 50 attempts, 100 ms apart),
and retries the checkout on a fresh connection (up to 3 rounds)
when the service's own retries still end in a busy error. With
that, the loser recovers and correctly fails with
`insufficient_stock`. This is a test-harness behaviour, not app
behaviour: the real app opens its single connection once at startup,
so this race does not occur in normal single-app operation.

## Stock safety

- The stock-movement ledger is the source of truth; there is no
  `stock_balances` table. Every sale movement carries
  `balanceAfterMilli`, so the ledger can be audited line by line.
- Checkout is the only Phase 3 writer of `sale` movements, and it
  writes them inside the sale transaction. Stock is never deducted
  outside a sale transaction, and never silently overwritten.
- The dashboard's inventory value is computed from the same ledger
  (`stockByProduct` × purchase cost), so a completed sale is
  immediately reflected there.
