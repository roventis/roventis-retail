# Phase 3 Payment Recording

Date: 2026-12-08 · Repo: `~/workspace/roventis-retail` · Branch: `main`
Implementation: `apps/retail_app/lib/features/checkout/checkout_service.dart`
(`_validatePayments`, `_changeDue`), `apps/retail_app/lib/features/pos/payment_dialog.dart`
(`PaymentDialog`), schema: `payments` table in
`apps/retail_app/lib/core/database/app_database.dart`. Tests:
`test/checkout_test.dart`, `test/pos_ui_test.dart`. Companion docs:
`PHASE_3_ARCHITECTURE.md`, `PHASE_3_CHECKOUT_TRANSACTION.md`,
`PHASE_3_DATABASE_MIGRATION.md`. Completion report:
`docs/releases/PHASE_3_COMPLETION_REPORT.md`.

## What a payment is in Phase 3

A payment is a **record of a tender**, not a processed transaction.
Phase 3 has no payment gateway, no UPI intent, no card terminal,
and no bank integration of any kind. The three methods are:

| Method | Meaning in Phase 3 |
| --- | --- |
| `cash` | Cash taken at the till |
| `upi` | UPI payment the cashier has seen succeed (app, SMS, sound-box) |
| `card` | Card payment the cashier has seen succeed (POS terminal) |

Every UPI and card payment is recorded as **manually confirmed by
the cashier**. The payment dialog says so explicitly — "UPI and card
payments are recorded as manually confirmed by the cashier. No bank
or payment gateway verification is performed." — and the `payments`
table stores `confirmationType = 'manual'` (default) on every row.
Nothing in Phase 3 verifies a payment with a bank, and nothing
anywhere in the app may claim that it does.

**No sensitive card data is stored.** There is no field for a card
number, CVV, or PIN anywhere in the schema, and none is collected:
the only optional extra on a payment is a free-text `reference`
(e.g. a UPI transaction id or a card-terminal receipt number),
trimmed, and stored as null when blank.

## The `payments` row

One row per tender, written inside the same atomic transaction as
the sale (a payment without its sale cannot exist):

- `saleId` → `sales.id` (FK, enforced).
- `method`: `cash`, `upi`, or `card`.
- `amountPaise`: integer paise tendered by this method.
- `reference`: nullable, trimmed; UPI/card only in practice.
- `status`: `recorded` (default). No other status exists in Phase 3.
- `confirmationType`: `manual` (default).
- `createdAt`: the sale instant (UTC), same as the sale row.

## Validation rules (service — authoritative)

`CheckoutService._validatePayments` runs against the **recomputed**
grand total, inside the transaction:

1. **Non-cash tenders must not exceed the bill.** UPI + card total
   > grand total → `invalid_payment` ("UPI/card payments exceed the
   bill total."). Only cash can over-tender; the excess is change.
   The rule exists because there is no mechanism to return change on
   a UPI or card payment.
2. **Cash must cover the remainder.** `cash < grandTotal − nonCash`
   → `payment_mismatch`, with the tendered and bill totals in the
   message ("Payments total ₹X but the bill is ₹Y. Please review the
   bill and the payments.").
3. Every payment amount must be > 0 and at least one payment must
   exist (checked in `_validateRequestShape`, before the transaction).

`paidPaise` on the sale is stored as the **grand total**, not the
tendered amount: it is the amount the sale is paid for, and it is
what the dashboard sums.

## Change due

```
cashShareDue = grandTotal − nonCashTotal
changeDue    = max(0, cashTendered − cashShareDue)
```

Only cash produces change. If no cash was tendered, change is 0. If
cash exactly covers its share, change is 0. `changeDuePaise` is
returned on the `CompletedSale`, recomputed from the stored payments
when a duplicate idempotency key returns the original sale, and
shown on the completion screen and the receipt preview.

## Worked examples (verified by tests)

**Split payment — Tata Gold Tea 250 g, ₹155.00:**

```
cash ₹100.00 + UPI ₹40.00 (reference 'UPI-REF-1') + card ₹15.00
tendered ₹155.00 = grand total → change ₹0.00
three payment rows; paidPaise = 15500
```

**Excess cash — Tata Salt 1 kg, ₹28.00, paid ₹60.00 cash:**

```
cash share due ₹28.00; cash tendered ₹60.00 → change ₹32.00
paidPaise = 2800 (the bill), not 6000 (the tender)
```

**UPI-only inter-state sale — tea, ₹155.00, paid by UPI:**

```
non-cash ₹155.00 = grand total → valid, change ₹0.00
```

## The payment dialog (`PaymentDialog`)

The dialog takes the already-calculated bill and an `onSubmit`
callback; it never talks to the database itself. Behaviour:

- **Rows.** Opens with a single cash row, prefilled with the grand
  total. "Add UPI" / "Add Card" buttons appear only for methods not
  already present — **one row per method maximum**. A row can be
  removed unless it is the only row.
- **References.** UPI and card rows have an optional reference
  field ("UPI ref (optional)" / "Card ref (optional)"). Cash rows
  have none.
- **Live figures.** Tendered, remaining (shown in red while the
  bill is underpaid), and change due (shown in green once the bill
  is covered) update on every keystroke. Amounts are parsed with
  integer-only rupees↔paise parsing (`money_input.dart`); an
  unparseable amount is a validation error, not a silent zero.
- **Validation (mirrors the service).** "Enter a valid amount for
  each payment." / "Payment amounts must be greater than zero." /
  "UPI/card payments exceed the bill total." / "Received is short by
  ₹X." The service re-validates regardless — the dialog's checks
  exist only so the cashier gets feedback before the transaction is
  attempted.
- **Submission safety.** While a checkout is in progress the
  Complete sale button shows a loading state and is disabled, the
  dialog cannot be dismissed (`PopScope(canPop: false)`), and the
  tender buttons are disabled. A double tap cannot submit twice.
- **Failure handling.** A `CheckoutException` from the service shows
  its cashier-safe message inline in the dialog; the dialog stays
  open and the cart behind it stays intact, so the cashier can fix
  the problem and retry **with the same idempotency key**. An
  unexpected error shows a generic message ("Checkout failed. The
  sale was not recorded — check the bill and try again."). Success
  closes the dialog with the `CompletedSale`, and only then does the
  POS page show the completion screen — the success screen is never
  shown before the database commit returns.

## Reporting: what the dashboard sums

`dailySalesSummary` sums payment amounts per method over the sales
in the range (`cashPaise`, `upiPaise`, `cardPaise`), joining
`payments` to `sales` on the sale's timestamp — so a split payment
contributes its cash part to cash, its UPI part to UPI, and its card
part to card. `paidPaise` (the grand total) is what the daily sales
total sums; tendered cash above the total (change) is **not**
counted as sales. The sales-history method filter matches any sale
having at least one payment of the chosen method.

## Out of scope (explicitly not built)

Real UPI/card gateways, card-terminal integration, payment links,
refunds, partial payments carried as customer credit, and cash
register sessions (opening/closing cash, cash movements) are all
out of Phase 3 scope. A sale is either fully paid at checkout or it
does not exist — there is no partially-paid sale state.
