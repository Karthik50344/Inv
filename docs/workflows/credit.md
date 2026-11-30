# Customer and supplier credit (hardening Issue 2)

The ledger itself (invoices, payments, allocations, returns, refunds, advance
credit) already existed and is unchanged; see `payments.md` and `returns.md`.
Issue 2 adds credit **limits**, **enforcement**, **overrides** and **credit
visibility** on top of the same figures. No second ledger and no stored
balance exist: everything is computed from the posted documents.

## Balance (unchanged)
`balance = opening + invoiced - returns - payments + refunds + returnRefunds`
(`GetPartyBalance`). Positive: the party owes. Negative: the party holds an
**advance** (a payment not allocated to an invoice, or a return larger than the
debt). An overpayment is therefore never lost: it stays as an explicit advance
and counts against the next invoice. `test/data/credit_flow_test.dart` checks
`balance == opening + sum(outstanding) - sum(invoice credit) - unallocated`
after partial, over-, refunded and reversed payments, so nothing is counted
twice.

## Credit limit
* One optional limit per customer and per supplier, stored with the currency.
  **No limit** (empty) never blocks. **Zero** means no credit: anything that
  would leave a positive balance is over the limit.
* Rule (`CreditPolicy`): `projected = balance + document total`. Exceeded when
  the document adds something and `projected > limit`. Exactly at the limit is
  allowed. **Warning** from 80 % of the limit. Integer minor units only.
* Checked when a **sale or purchase is posted**, inside the posting
  transaction and before the document counts in the balance. Walk-in sales
  have no customer and no limit. Payments, refunds, reversals and returns are
  never blocked (they correct reality); a reversed payment can therefore take a
  balance over a limit, which then blocks new credit only.
* Lowering a limit below the current balance changes no existing invoice or
  balance; new credit is blocked until the balance falls under it (the card
  shows "over the credit limit by ...").
* A limit stored in a different currency than the current one is never read as
  "no limit": checks fail closed and the user is asked to set it again.

### Supplier limit: payables, not receivables
The supplier limit is the most **we** agree to owe that supplier (their credit
line to us, or our own ceiling on exposure to them). A purchase that would
take what we owe over it is blocked unless overridden. It is evaluated on the
supplier payable (`GetPartyBalance` for a supplier), never mixed with customer
receivables, and uses its own wording on screen.

## Overrides
A blocked posting can be repeated with an override: a mandatory reason (5-200
characters). The override is stored in the append-only `credit_overrides` table
(party, document type and id, limit, balance before, document amount, balance
after, reason, time; one per document) and as an audit entry
(`credit_limit_overridden`) in the same transaction as the posting, so either
all of it happens or none. **Authorization:** Inventrix has no sign-in or roles,
so "authorized" means an explicit confirmation with a reason; who did it is the
operator label of the audit trail. If roles are added later, `enforce` is the
single place to require one.

## Credit visibility
`PartyCreditCard` on the customer and supplier screens (from
`GetPartyCreditSummary`): credit limit, available credit, total invoiced,
total paid (net of refunds), outstanding, **overdue** (posted invoices past
their due date; the opening balance has no due date and is not counted),
advance held, outstanding invoices, payment history (reference, date, method)
and overrides. Before posting, the sale/purchase screen shows a warning or an
"over limit" banner from the same check.

## Settlement
Full, partial and multi-invoice settlement, allocation, payment date, method,
receipt/reference, audit trail and reversal already exist in `RecordPayment`
and the settlement screens. They feed the card through the same ledger.

## Default credit limits

Settings -> **Default credit limits** holds one default for customers and one for suppliers (empty = no default).

A customer or supplier is in one of three states (`CreditLimitResolver` is the only place that decides):

| State | Stored as | Effect |
|---|---|---|
| Follows the default (the normal state, also for every existing party) | no own limit, `credit_limit_unlimited = 0` | the default of its kind applies; no default means no limit |
| Own limit | `credit_limit_minor` set | that limit, even if higher or lower than the default; `0` means no credit |
| Unlimited | `credit_limit_unlimited = 1` | no limit, whatever the default is |

Order: own limit, else unlimited, else default, else none. Customers and suppliers never share a default.
Changing a default affects only documents posted afterwards and only parties that follow it; existing invoices and balances are
never touched, so lowering a default below a balance simply blocks further credit (as for an own limit).
The default is stored in `app_settings` with its currency; if the currency was changed since, reading it fails with a clear
message instead of silently meaning "no limit". Schema 16 adds the `credit_limit_unlimited` column. Changes are audited
(`default_credit_limit_set/removed`, `credit_limit_unlimited`).

## When the limit is checked (supersedes the posting rules above)

The limit is **no longer checked, blocked or overridden when a sale or purchase is posted.** Posting confirms the document;
how much of it stays unpaid is only known when the payment is recorded.

The check is made on the **payment** (`CreditLimitGuard.previewPayment`, `CreditPolicy.evaluateAfterPayment`):

`still owed after the payment = balance - payment`, compared with the limit that applies (own, unlimited or default).

Example: a sale of 5,250 with 250 received leaves 5,000 owed; with a limit of 2,000 the payment form warns
"... would still owe 5,000.00 after this payment, over the credit limit of 2,000.00 by 3,000.00". With 4,000 received 1,250 is
left, which is within the limit, so there is no warning.

* **Status:** exceeded when the amount still owed is over the limit (a limit of zero means no credit); warning from 80 % of the
  limit; otherwise nothing is shown. No limit or "unlimited" never warns.
* **Where:** a banner on the payment form while the amount is typed (receipts from customers and payments to suppliers), and a
  note after saving when the party still owes more than the limit.
* **It never blocks.** The invoice already exists and a payment only reduces what is owed. Overrides (reason, user, time) are no
  longer created; the append-only `credit_overrides` history written by earlier versions stays and is still listed on the
  credit card.
* The credit card still shows the limit, where it comes from, the available credit and the over-limit amount, from the posted
  documents and payments.
