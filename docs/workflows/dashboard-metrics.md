# Dashboard metrics

Every figure of the dashboard, where it comes from, and how it is defined.
Period figures follow the selected range; "as of now" figures ignore it.

| Metric | Scope | Definition | Source |
|---|---|---|---|
| Net sales | period | Posted sales invoices by invoice date, excl. tax, minus sales returns by return date | `ReportRepository.salesFigures` |
| Net purchases | period | Same for purchase invoices and purchase returns | `ReportRepository.purchaseFigures` |
| Collected from customers | period | Active (not reversed) customer payments by payment date | `CashFigures.customerPayments` |
| Paid to suppliers | period | Active supplier payments by payment date | `CashFigures.supplierPayments` |
| Net cash | period | Cash in minus cash out (payments, refunds, cash handed back through returns) | `CashFigures.net` |
| Customers owe | as of now | Sum of the **positive** customer balances | `GetPartyDues` / `GetPartyBalance` |
| You owe suppliers | as of now | Sum of the positive supplier balances | `GetPartyDues` / `GetPartyBalance` |
| Overdue (customers / suppliers) | as of now | Outstanding amount of posted invoices whose due date is before today | `OverdueCalculator` |
| Part-paid invoices | as of now | Open invoices that already received a payment, and what is left on them | `InvoiceLedger` |
| Pending documents | as of now | Sales/purchase documents that are draft or in an approval step (not posted) | `ReportRepository.pendingDocuments` |

## One definition of the balance

`balance = opening + posted invoices - returns - active payments + active refunds + cash handed back through returns`

The dashboard, the outstanding reports and the customer/supplier screens all use `GetPartyBalance`. Drafts, cancelled and voided
documents never count. Reversed payments are ignored, so a reversal recalculates every figure. Credit balances (advances) are
**not** netted against other parties' debts; they are shown apart as `advances`.

## Credit exposure

`GetCreditExposure(type)` (customers or suppliers) returns credit outstanding (sum of the positive balances), the credit still
available (sum of `limit - balance` over parties that have a limit) and the parties over their limit, from `GetPartyBalance` and
`CreditLimitResolver`, so it matches the credit card and the posting check (`credit.md`). Credit sold on invoices is **not** cash
received: "Collected from customers" above counts real payments only, and an unpaid invoice balance is only in "Customers owe".
The dashboard shows it in the **Credit** section (customer credit
outstanding / available / over limit, supplier payable / over limit, credit
sales and money collected this month; see `credit.md` for the definitions).

## Overdue

Invoice level: an invoice is overdue when something is still outstanding on it and its due date is before today (UTC day).
The opening balance has no due date and is never overdue. An advance that was not allocated to an invoice is not netted against it,
so a party with an advance can still have an overdue invoice. `GetPartyCreditSummary` and the dashboard share `OverdueCalculator`.

## Freshness

The dashboard tab is kept alive by the shell. It reloads when the tab is shown again (`RefreshOnActivate`), when a pushed
screen (quick action, outstanding report) is closed, and on pull-to-refresh or the refresh button.

## Known limits

- Invoices in a currency other than the configured one are excluded from every balance.
- Walk-in sales (no customer) are not receivable; walk-in credit is handled in Issue 4.
