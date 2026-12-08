# Sales Workflow

Sales mirror purchases (same `DocumentStatus` model, same numbering and audit mechanics) with stock leaving instead of entering.

```mermaid
stateDiagram-v2
    [*] --> draft
    draft --> pendingApproval: submit (approval on)
    pendingApproval --> approved: approve
    pendingApproval --> draft: reopen
    draft --> posted: post (approval off)
    approved --> posted: post
    draft --> cancelled: cancel
    pendingApproval --> cancelled: cancel
    approved --> cancelled: cancel
    posted --> voided: void (reversal movements)
```

## Customer
A sale may have **no customer** (walk-in / cash sale): `customer_id` is NULL and `customer_name` holds `Walk-in customer`. A chosen customer is snapshotted by name; archived customers are refused at save and at post.

## Drafts and stock availability
Drafts never touch stock or consume a number. When a draft is **saved**, the quantities are checked against stock on hand **cumulatively per product** (two lines of 6 for 10 in stock fail on the second line) so the user sees the shortage next to the line. This is advisory: posting re-checks inside its transaction.

## Posting (single transaction)
1. Load invoice; check status is postable (and approved when approval is on).
2. Re-check totals against the lines (`SalesIntegrity`).
3. Validate customer (if any) and every product (not archived).
3a. **Credit limit** (`CreditEnforcer`): the unpaid part (total minus what is paid at posting) is added to the customer's balance and compared with the effective limit, before this sale counts in the balance. Over the limit the posting is refused unless it carries an approval with a reason (stored in `credit_overrides` + audited in this same transaction). See `credit.md`.
4. Allocate the gap-free number `INV-000001` (rolled back with everything else).
5. Mark `posted`.
6. For each line: **re-read the balance**, `StockCalculator.stockOut` (rejects negative stock with `InsufficientStockFailure` naming the product), insert a `sale` movement (negative quantity, negative cost = quantity x current weighted average cost), update the balance.
7. Audit entry; commit. Any failure rolls back status, number, movements and balances together.

**Paying at posting.** For a registered customer the screen posts through `PostSaleWithPayments`: any number of real payments (one `RecordPayment` per method, allocated to this invoice) are recorded in the same transaction, and whatever they do not cover stays as the invoice's receivable (Pay later / Credit). Credit is not a payment and creates no payment row. Counter sales to the walk-in customer use `PostWalkInSale` (`walk_in_customer.md`).

Cost of goods sold is the weighted average cost at posting (ADR-003); average cost is unchanged by a sale. It is read from the ledger (`stock_movements.total_cost_minor`), not stored on the invoice line, so there is one source of truth.

## Void
`posted` -> `voided` only, with a mandatory reason, through compensating `reversal` movements: each line goes back into stock **at the cost recorded on its original `sale` movement**, so stock value is restored exactly even if the average cost changed meanwhile. The posted document and original movements are untouched. Phase 6/7 will additionally block voiding when payments or returns are linked.

## Snapshots
Each line stores product name, SKU, unit symbol/decimals, quantity, price, price-includes-tax flag, discount, tax name/rate/amount and totals; the header stores currency and the customer name. Product, customer, price and tax edits never change a saved invoice.

## Invoice PDF and sharing
`InvoiceLayout` (pure domain) turns the stored invoice + business profile into the exact text printed. `PdfInvoiceRenderer` (data layer, `pdf` package) only lays it out; `SharePlusInvoiceFileSharer` writes a temp file and opens the system share sheet. Because the PDF comes from the stored invoice, it always matches it. Only posted or voided invoices can be shared (voided ones carry a VOID banner). Amounts print with the ISO currency code (for example `INR 1,180.00`) because the built-in PDF fonts lack the rupee sign. The on-screen detail page is the invoice preview.

### Multi-page invoices (1 to 100+ items)
* **Pagination** is automatic (`pw.MultiPage`, A4, 32 pt margins): the item table header is repeated on every page (`TableRow.repeat`), an item row is never split across pages, later pages carry a compact running header (business, invoice number, "continued"), every page has the footer "Page n of m", and the tax summary, totals and payment summary come after the last item as one block that moves to the next page as a whole. A voided invoice has a VOID watermark on every page and its VOID note. There is no item limit.
* **Columns:** #, Item (name + SKU), HSN/SAC (only when some line has a code), Qty + unit, Rate (marked "incl. tax" for inclusive prices), Discount, Taxable, Tax (rate + amount), Amount.
* **Header block:** business name, address, contact and tax id (labelled **GSTIN** when it has the GST format, otherwise "Tax ID"); bill-to name, address, phone and customer GSTIN; invoice number, date, due date, reference. The invoice stores only the customer's name, so address, phone and tax id are read from the customer record **as it is now** (this needs no migration; it is not a snapshot). The walk-in customer has none.
* **Payment summary** (posted invoices): amount paid (net of refunds), outstanding and the payment status, from the same settlement figures as the settlement card (`InvoiceExtras`, `GetOpenInvoices.settlementOf`).

### Tax summary (component-wise)
`InvoiceTaxSummary` builds it from the **stored `LineTaxSnapshot` of each line** and the stored line amounts; nothing is recalculated from today's tax configuration, so a posted invoice prints the tax it was posted with. All arithmetic is integer minor units.
* Components are added up across lines by type, name, rate and method: CGST 9 % + SGST 9 % for an intra-state sale, only IGST 18 % for an inter-state sale (no CGST / SGST row appears), several rates in one invoice are several rows, a fixed component has no rate. Each row shows the taxable value and the tax amount; the last row is **Total tax** with the single combined rate when all taxed lines share one.
* **Exempt, zero-rated and out-of-scope** lines are listed as "Exempt supplies: amount (n items)" etc. and have no tax rows.
* **Reverse-charge** tax is shown as a note ("payable by the buyer, not included in the total") and is never part of the invoice tax or total.
* **Inclusive prices:** the taxable value is the stored net (price without tax); the table reconciles with the stored total.
* **Old invoices** without snapshots (and any rounding difference between a line's stored tax and its components) appear as one "Tax" row with the stored amount, so `components + stored tax = invoice tax` always holds (`InvoiceTaxSummary.reconciles`).
The detail page shows the same table (`InvoiceTaxSummaryCard`) under the totals, and a compact one-card item list (`InvoiceLinesList`) instead of a card per line.

### Entering large invoices
The sales form builds its lines lazily (`ListView.builder`, one `RepaintBoundary` per line), so a 100-line invoice scrolls and edits like a short one; totals update immediately from the existing calculation (no second calculation engine), and stock checks and validation are unchanged. In the line editor a catalogue of more than 12 products gets a search box (name, SKU or barcode); smaller catalogues keep the plain product choice.

## Receivable
`outstanding = customer opening balance + posted sales` (voided/cancelled/draft excluded). Payments reduce it from Phase 6.
