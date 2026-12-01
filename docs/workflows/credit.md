# Customer and supplier credit

The ledger itself (invoices, payments, allocations, returns, refunds, advance
credit) is unchanged; see `payments.md` and `returns.md`. Credit adds
**limits**, **enforcement when a document is posted**, **overrides** and
**credit visibility** on top of the same figures. No second ledger, no stored
balance and no "credit" payment exist: everything is computed from the posted
documents.

## Balance (unchanged)
`balance = opening + invoiced - returns - payments + refunds + returnRefunds`
(`GetPartyBalance`). Positive: the party owes (a customer's *receivable*, or
our *payable* to a supplier). Negative: the party holds an **advance** (a
payment not allocated to an invoice, or a return larger than the debt). An
overpayment is never lost: it stays an explicit advance and counts against the
next invoice. `test/data/credit_flow_test.dart` checks
`balance == opening + sum(outstanding) - sum(invoice credit) - unallocated`.

## Credit is an unpaid balance, not a payment
"Pay later (Credit)" is **not** a payment method and creates **no** payment,
no zero-value row and no cash/UPI record. It is the part of an invoice that no
payment covers: the invoice's normal receivable.

* **Credit (unpaid invoice balance):** `invoice total - payments allocated to
  it`. It is owed, shows in outstanding and counts against the limit.
* **Advance (unallocated payment):** money received that settles no invoice.
  It makes the balance negative and reduces what a later invoice leaves owed.

The two are opposite sides of the same balance, so an advance is applied
exactly once: it is already inside the balance the limit is measured against.

## Split payments at billing
Posting a sale to a registered customer (`PostSaleWithPayments`) takes any
number of real payments (cash, UPI/bank, card, ...), one `RecordPayment` per
method, allocated to that invoice, in the **same transaction** as the posting.
What the payments do not cover is the credit amount:

`payments + credit = invoice total`, with `credit = total - payments`.

Example: total 3,000 = Cash 500 + Bank 500 + Credit 2,000 -> money received
1,000, customer outstanding +2,000, two payments in the cash/bank reports,
2,000 on the outstanding report, sales revenue 3,000 (unchanged).

Rules (`PaymentPlan`): each amount is positive and in the current currency,
each method is used once, and the payments never exceed the total (extra money
from a customer is an ordinary payment afterwards, which becomes an advance).
Payment keys are `sale-<invoice id>-pay-<n>`, so repeating a request never
duplicates money. Purchases work the same way with the supplier
(`PostPurchaseWithPayments`, keys `purchase-<invoice id>-pay-<n>`).

## Credit limit
* One optional limit per customer and per supplier, stored with the currency.
  **No limit** (empty) and **unlimited** never block. **Zero** means no credit:
  any unpaid amount that leaves a positive balance is over the limit.
* A customer limit is the most the customer may owe us. A **supplier limit is
  the most *we* agree to owe** that supplier (payables). They are evaluated on
  their own balances and never mixed.
* Order (`CreditLimitResolver`, the only place that decides): own limit, else
  unlimited, else the default of its kind, else none.
* A limit stored in another currency never reads as "no limit": checks fail
  closed with a message asking to set it again.

## When the limit is checked (authoritative)
The limit is checked **when a sale or purchase is posted**, by
`CreditEnforcer`, inside the posting transaction and **before** the document
counts in the balance:

`new unpaid = invoice total - paid at posting`
`projected = current balance + new unpaid`

| Situation | Result |
|---|---|
| No limit, unlimited, or nothing unpaid | allowed |
| `projected <= limit` (exactly at the limit included) | allowed |
| `projected >= 80 %` of the limit | allowed, with an informational warning |
| `projected > limit` | refused (`CreditLimitExceededFailure`) unless approved |

Checking and posting are one transaction, so two sales cannot both use the same
available credit, and a failure anywhere (stock, payment, override) rolls
everything back. `PostSale` / `PostPurchase` always apply the check; a plain
call treats the whole total as unpaid.

This check is **never** applied to payments, refunds, payment reversals or
returns (the payment form only shows an informational banner of what would
still be owed against the limit). They correct existing money, are never blocked, and always update the
balance. A reversal can therefore take a party over its limit; that only blocks
**new** credit until the balance falls under the limit or an approval is given.
Lowering a limit below the current balance changes no invoice or balance either.

## Approval (override)
An over-limit document is posted only with an explicit approval and a
**mandatory reason of 5-200 characters**. The billing dialog shows the party,
limit, outstanding now, available credit, new credit, projected outstanding and
the excess before asking. The approval is stored in the append-only
`credit_overrides` table (party, document, limit, balance before, new credit,
balance after, reason, time; one per document) and as the audit entry
`credit_limit_overridden` (with the reason), **in the same transaction as the
posting**, so both exist or neither does. A missing or out-of-range reason is
refused and nothing is kept.

**Authorization:** Inventrix has no sign-in or roles, so "authorized" means an
explicit confirmation with a reason; who did it is the operator label of the
audit trail. If roles are added later, `CreditEnforcer.enforce` is the single
place to require one.

## Billing screen
Posting a sale (or purchase) opens **Post sale**: *Pay now* amounts per payment
method (with a **Full** shortcut), the derived **Credit Amount** (Pay Later),
and, for a party with a limit, **Credit Limit**, **Outstanding now**,
**Available Credit**, **New credit requested** and **Outstanding after this
sale**. It updates on every keystroke from the same rule that is enforced
(`PostingTermsCubit` -> `CreditEnforcer.preview`); the screen does no credit
arithmetic of its own. For suppliers the labels are payable-oriented ("We owe
now", "Payable limit", "We would owe after").

## Walk-in customer
Walk-in sales keep their own flow (`PostWalkInSale`, `walk_in_customer.md`).
A counter sale paid at the counter leaves nothing unpaid, so it is never
blocked. Only a credit sale (when the owner allows it) is checked, against the
walk-in customer's limit (own, else the default customer limit) and needs an
approval when over it; the walk-in customer is never unlimited by accident and
no ordinary customer is created. Split payments are not offered for counter
sales.

## Credit visibility
`PartyCreditCard` on the customer and supplier screens (`GetPartyCreditSummary`):
credit limit and where it comes from, available credit, total invoiced, total
paid (net of refunds), outstanding, **overdue** (posted invoices past their due
date; the opening balance has no due date), advance held, outstanding
invoices, payment history and overrides. Outstanding, overdue, advance and
available credit are different figures and are labelled separately.

## Settlement
Full, partial and multi-invoice settlement, allocation, payment date, method,
receipt/reference, audit trail and reversal already exist in `RecordPayment`
and the settlement screens. A later payment lowers the balance and so frees
credit again; a payment above what is owed leaves an advance, applied once to
later invoices; refunds and reversals follow the existing ledger rules.

## Default credit limits
Settings -> **Default credit limits** holds one default for customers and one
for suppliers (empty = no default).

| State | Stored as | Effect |
|---|---|---|
| Follows the default (normal, also for every existing party) | no own limit, `credit_limit_unlimited = 0` | the default of its kind applies; no default means no limit |
| Own limit | `credit_limit_minor` set | that limit; `0` means no credit |
| Unlimited | `credit_limit_unlimited = 1` | no limit, whatever the default is |

Changing a default affects only documents posted afterwards and only parties
that follow it; existing invoices and balances are never touched. The default
is stored in `app_settings` with its currency; if the currency changed since,
reading it fails with a clear message instead of meaning "no limit". Changes
are audited (`default_credit_limit_set/removed`, `credit_limit_unlimited`).

## Schema
No schema change: the existing `credit_overrides` table (schema 14) and the
credit columns (schema 14/16) already hold everything. Overrides written by
earlier versions stay and are still listed on the credit card.
