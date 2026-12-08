# Phase 3 GST Calculations

Date: 2026-12-08 · Repo: `~/workspace/roventis-retail` · Branch: `main`
Implementation: `apps/retail_app/lib/core/checkout/gst_calculation.dart`,
`discount_calculation.dart`, `cart_calculation.dart`,
`invoice_number.dart`. Tests: `test/gst_calculation_test.dart`.
Companion docs: `PHASE_3_ARCHITECTURE.md`,
`PHASE_3_CHECKOUT_TRANSACTION.md`. Completion report:
`docs/releases/PHASE_3_COMPLETION_REPORT.md`.

## Rules of the engine

1. **All money is integer paise.** No `double` holds money anywhere
   in the calculation path. Rates are basis points (100 bps = 1%).
2. **Half-up rounding everywhere.** `roundHalfUpDiv(n, d)` computes
   `(n + d ~/ 2) ~/ d` for non-negative `n`. Every rounding step in
   this document is half-up; there is no banker's rounding and no
   truncation.
3. **Tax is computed first, then split.** The tax amount is rounded
   once; the CGST/SGST split is derived from that already-rounded tax
   so the components always sum to exactly the tax. Components are
   never independently rounded in a way that could break the sum.
4. **Rates are configurable data, never hardcoded law.** Every
   calculation function takes the rate and the split from the caller's
   tax-profile snapshot. The engine knows no rate table.
5. **No bill-level rupee rounding.** The grand total is the exact sum
   of rounded line totals. `roundOffPaise` is always 0 and is stored
   explicitly on the sale so the policy is visible in the data. Tax
   values are never altered to force a total.

## Tax profiles (seeded data)

`tax_profiles` rows seeded by `seedDemoData` (`effectiveFrom`
2026-04-01 UTC, CGST = SGST = rate/2, IGST = rate):

| Profile | rateBps | cgstBps | sgstBps | igstBps |
| --- | --- | --- | --- | --- |
| GST Exempt (0%) | 0 | 0 | 0 | 0 |
| GST 5% | 500 | 250 | 250 | 500 |
| GST 12% | 1200 | 600 | 600 | 1200 |
| GST 18% | 1800 | 900 | 900 | 1800 |

`isInclusive` is not set in the seed, so the table default applies:
**true** — all demo products are tax-inclusive priced. Profiles are
editable in the app (HSN & Tax screen); a 28% profile, for example,
is user-creatable but is **not** seeded. (An earlier draft of the
Phase 3 baseline listed 28% among the seeded profiles; that was
wrong — the seed contains 0/5/12/18% only. The calculation engine
itself supports any rate in 0–10000 bps, and 28% is covered by the
pure-function tests.)

A product with no tax profile (`products.taxProfileId` null) is
treated as 0% GST (`TaxSnapshot.zero`). A product whose referenced
profile is missing or inactive cannot be sold — the checkout service
rejects it (see `PHASE_3_CHECKOUT_TRANSACTION.md`).

## Inclusive vs exclusive

Each tax profile carries `isInclusive`. The selling price is either
tax-inclusive (the tax is embedded in the price) or tax-exclusive
(the tax is added on top).

**Exclusive** — tax is added to the taxable amount:

```
tax = round_half_up(taxable × rateBps / 10000)
taxable = net amount after discounts
line total = taxable + tax
```

**Inclusive** — the tax is extracted from the price:

```
taxable = round_half_up(price × 10000 / (10000 + rateBps))
tax     = price − taxable
line total = price   (taxable + tax, by construction)
```

At 0% the tax is 0 either way. Invalid inputs throw `ArgumentError`
(negative amount, rate outside 0–10000 bps).

## Splitting the tax

`splitTax` derives the components from the already-rounded tax:

```
intra-state (CGST + SGST):
  CGST = round_half_up(tax × cgstBps / rateBps)
  SGST = tax − CGST
  IGST = 0

inter-state (IGST):
  IGST = tax
  CGST = SGST = 0
```

Because SGST is the remainder, CGST + SGST always equals the tax
exactly. The split uses the profile's own `cgstBps`/`rateBps`
ratio, not an assumed 50/50 — profiles are validated in Phase 2 so
`cgstBps + sgstBps == rateBps` and `igstBps == rateBps`, but the
calculation does not depend on that assumption.

**Supply type.** `SupplyType.intra` (CGST+SGST) is the default.
`SupplyType.inter` (IGST) requires a valid 2-digit customer state
code (01–38); the checkout service rejects an inter-state sale
without one (`missing_customer_state`). The store state code is
derived from the store GSTIN (first two digits) or the
`store_state_code` setting — see `PHASE_3_ARCHITECTURE.md`.

## Discounts

Supported in Phase 3 (no promotion/coupon engine):

- Fixed item discount — paise off the line.
- Percentage item discount — basis points of the line gross.
- Fixed bill discount — paise off the whole bill.
- Percentage bill discount — basis points of the post-item-discount
  subtotal.

Rules:

- A discount is never negative and never exceeds the amount it
  applies to; the taxable base can never go negative. The pure
  functions clamp (`amountOn` returns a value in `[0, base]`); the
  service layer additionally rejects negative discounts and
  percentages outside 0–100% with a user-facing error before
  calculation.
- Percentage discounts round half-up: 10% of ₹100 is ₹10.00.
- **Bill discount allocation** is proportional across lines in
  integer paise, largest-remainder distribution: every line gets
  `floor(billDiscount × base / totalBase)`; the leftover paise
  (fewer than the number of lines) go one each to the lines with the
  largest fractional remainders, ties broken by line order. The
  allocations always sum to exactly the bill discount. A zero total
  base allocates nothing; a bill discount larger than the base is
  clamped to the base.

## Bill assembly (`calculateBill`)

One pass per line, in this order:

1. `gross = unit price × quantity` (the listed selling price,
   inclusive or exclusive per the line's tax profile).
2. Item discount → net.
3. Bill discount (allocated proportionally across lines) → net after
   bill discount.
4. Tax from the adjusted net: inclusive profiles extract the tax,
   exclusive profiles add it. The tax is split CGST/SGST or IGST.
5. `line total = taxable + tax`.

The bill total is the exact sum of line totals. `calculateBill`
throws `ArgumentError` on an empty bill, a negative price, or a
non-positive quantity. Every line result (`LineCalculation`) is a
snapshot that is persisted on the sale item, so a later price or
profile edit never changes a completed bill.

## Worked examples (real seed prices, verified by tests)

All demo prices are tax-inclusive at 5% unless noted.

**Tata Salt 1 kg — ₹28.00, 5% inclusive, quantity 1:**

```
taxable = round_half_up(2800 × 10000 / 10500) = 2667
tax     = 2800 − 2667 = 133
CGST    = round_half_up(133 × 250 / 500) = 67
SGST    = 133 − 67 = 66
line total = ₹28.00
```

**Tata Gold Tea 250 g — ₹155.00, 5% inclusive, quantity 1:**

```
taxable = round_half_up(15500 × 10000 / 10500) = 14762
tax     = 15500 − 14762 = 738
CGST    = round_half_up(738 × 250 / 500) = 369
SGST    = 738 − 369 = 369
line total = ₹155.00
```

**Clean rates — ₹118.00 at 18% inclusive:**

```
taxable = round_half_up(11800 × 10000 / 11800) = 10000
tax     = 11800 − 10000 = 1800   (CGST 900 + SGST 900)
```

**Rounding — ₹100.00 at 5% inclusive:**

```
taxable = round_half_up(10000 × 10000 / 10500) = 9524
tax     = 10000 − 9524 = 476
```

**Exclusive — ₹100.00 × 2 at 18% exclusive:**

```
taxable = 20000
tax     = round_half_up(20000 × 1800 / 10000) = 3600
total   = 23600   (₹236.00)
```

**Odd-paise split — tax of 5 paise, intra-state 5%:**

```
CGST = round_half_up(5 × 250 / 500) = 3
SGST = 5 − 3 = 2
```

**Variant price — ₹300.00 × 2 at 5% inclusive:**

```
per unit: taxable 28571, tax 1429
totals:   taxable 57142, tax 2858, grand total ₹600.00
```

## Snapshots: history never rewrites

Each sale item persists `unitPricePaise`, `rateBps`, `taxProfileId`,
`hsn`, `taxablePaise`, `cgstPaise`, `sgstPaise`, `igstPaise`,
`discountPaise`, and `lineTotalPaise`. The receipt is built from
those snapshots, not from live product or profile rows. Editing a
tax profile, changing a price, or archiving a product therefore has
no effect on any completed sale or its invoice. The `taxProfileId`
snapshot has no foreign key for exactly this reason (see
`PHASE_3_DATABASE_MIGRATION.md`).

## What this document does NOT claim

Passing calculation tests do **not** constitute GST legal or
statutory compliance. Rates, classifications (HSN/SAC), place-of-
supply rules, and invoice requirements change; the engine computes
whatever the configured profiles say, and a misconfigured profile
produces a precisely wrong invoice. **Business owners must validate
classifications and tax rules with a qualified tax professional
before live use.** The seed profiles carry the same warning in code.
No e-invoice or e-way-bill is generated in Phase 3, and no GST
return is filed.
