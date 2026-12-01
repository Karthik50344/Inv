# Walk-in customer

Counter sales to people who are not registered go to one built-in customer.

## The customer

| | |
|---|---|
| Id | `sys-walk-in` (`Customer.walkInId`), the same on every installation |
| Name | Walk-in Customer |
| Details | none: no phone, e-mail, address or tax id is needed |
| Created | on demand by `EnsureWalkInCustomer` (app start, sales form). A migration never inserts it, so existing data is untouched |

Because the id is fixed, calling `EnsureWalkInCustomer` any number of times never creates a duplicate and never touches
another customer, even one that happens to be called "Walk-in Customer".

**Protection.** The use cases refuse to archive or edit it, and schema 15 adds two triggers: it cannot be deleted
(`trg_customers_walk_in_no_delete`) and nothing but its credit limit can change (`trg_customers_walk_in_protect`).
Invoices and payments also reference it with `ON DELETE RESTRICT`.

**Tenant / branch.** Inventrix keeps one business per database file (offline, single device), so "one walk-in customer
per tenant and branch" is "one per database". It travels with backups and restores; a pre-15 backup gets it at the next start.

## Billing

The sales form starts as **Walk-in** (a segmented switch next to **Registered customer**). No customer form is needed.
Posting a walk-in sale (`PostWalkInSale`) asks how the customer paid (any active payment method) and, in one transaction,
posts the invoice and records one payment for the whole total allocated to it (`idempotencyKey = walk-in-sale-<invoice id>`).
If anything fails, neither happens.

## Credit

Off by default. A walk-in sale must be paid when it is posted. The owner can switch **Allow sales on credit** on the
walk-in customer's screen (`WalkInCreditPolicy`); only then may a sale be posted unpaid, and its total is a receivable of the
walk-in account (dashboard and outstanding report show it). A credit sale is checked against the walk-in customer's credit limit
when it is posted, like for any customer, and needs an approval with a reason when it would go over it (see `credit.md`). A
counter sale that is paid leaves nothing unpaid and is never blocked by the limit.

## Restrictions

- **No unidentified credit.** A payment from the walk-in customer must be allocated to invoices in full (no advance).
- **Refunds** of walk-in payments are made by returning the items. A standalone refund is refused.
- **Returns** hand back what was paid for the returned items. An unpaid credit sale is written off the balance instead.
  Returns of sales recorded before this feature (no customer) still hand back the whole value.
- **Posted invoices** cannot be edited (as for every customer). Voiding needs the counter payment to be reversed first, which
  is the existing payment guard.

## Older data

Sales recorded before this feature have `customer_id = NULL`. Posted invoices are immutable (trigger), so they are not
rewritten. They keep behaving as before: paid at the counter, no payment record, never a receivable. New drafts and sales
always use the built-in customer.
