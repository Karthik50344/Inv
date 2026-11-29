# Business state and place of supply

## The problem

The tax engine decides between a local supply (for example CGST + SGST) and an inter-state supply (IGST) by comparing
the seller's state with the place of supply. Two things were missing:

1. The business state was not part of the company details. It was a hidden text field under *Tax > Calculation preferences*.
2. The place of supply was always the business's own location (`placeOfSupply: context.sellerLocation`), so every
   sale looked local whatever the customer's state was.

## The fix

**Company details** (Settings > Business profile, and the first-run Company details) now have **City**, **State** and
**Postal code**. They are saved with the profile (in `app_settings`, keys `business_city`, `business_state`,
`business_postal_code`, so no schema change), audited by field name only, and printed on invoices under the address.
An older value entered as *State or region code* in the tax preferences is still used (and shown as the state) until a
state is saved in the profile; the profile state wins once it is set.

**Place of supply** is now taken from the other party (`TaxLineService.calculate(counterpartyState: ...)`):

| Document | Seller | Place of supply |
|---|---|---|
| Sale, sales return | the business | the customer's state |
| Purchase, purchase return | the supplier's state | the business |

A blank customer or supplier state, and every walk-in sale, counts as the business state (local), which is also the
previous behaviour, so nothing changes until states are recorded on customers and suppliers.

**Comparing states.** `RegionResolver` turns a typed state into one code before comparing, so "Karnataka", "karnataka ",
"KA" are the same. It uses (1) the tax jurisdictions of the country (region code or name), (2) for India the built-in
list of 36 states and union territories with common aliases (`IndiaStates`, reference data only, no rates), and
(3) otherwise the trimmed, upper-cased text.

The sales and purchase forms recalculate the totals when the customer or supplier changes, and the frozen tax snapshot of
each line records the place of supply and the supply relation (`intra` / `inter`).

## Limits

- The state is free text with a hint; there is no state picker yet. Unknown spellings outside India are compared as
  upper-cased text.
- Country stays a tax preference (`tax_country_code`); the customer's or supplier's country is assumed to be the same.
- Posted documents keep the tax they were posted with.
- Rules still carry the rates: define a local rule (supply relation *intra*) and an inter-state rule (*inter*) for each
  category, otherwise the engine reports a missing rule instead of assuming zero tax.
