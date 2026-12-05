# Export (Import & Export Center)

More -> **Import & Export**. This is the business data export for editing in
Excel and importing again. It is separate from the **auditor export** package
(`docs/architecture/auditor_export.md`), which stays read-only and unchanged.

## Datasets
| Dataset | Id | Notes |
|---|---|---|
| Product categories | `categories` | key: name |
| Units of measurement | `units` | key: symbol |
| Products | `products` | key: SKU; category by name, unit by symbol, tax rate by name |
| Product classifications (HSN/SAC) | `classifications` | key: product SKU + system + code |
| Payment methods | `payment_methods` | key: name |
| Customers | `customers` | the built-in walk-in customer is never exported; includes `credit_limit`, `credit_unlimited` |
| Suppliers | `suppliers` | same, payable limits |
| Tax categories (tax codes) | `tax_categories` | key: tax code |
| Tax rules | `tax_rules` | profile by name, tax code, region code, dates; read-only `rule_key` |
| Tax components and rates | `tax_components` | points at a rule by `rule_key`; rate in percent |

**Business transactions (export only, never importable):** `sales_invoices`,
`purchase_invoices`, `sales_returns`, `purchase_returns`, `payments`,
`expenses`, `stock_movements`. They are financial records, read with one query
and written with the decimals of each document; they have no template and the
import refuses them. The app has no warehouse or storage-location module, so
there is nothing to export there.

## Wizard
1. **Select data**: one or more datasets.
2. **Select records**: per dataset all matching records (default), or exactly
   the records ticked; search text; status filter (all / active / inactive);
   select all / clear. At most 200 rows are listed at a time, "All matching"
   exports every match.
3. **Select columns**: any subset of the fields.
4. **Format**: Excel (.xlsx, one sheet per dataset) or CSV (UTF-8 with BOM; a
   ZIP of one CSV per dataset when several are exported).
5. **Review and export**: counts per dataset, then **Share** or **Save to
   device**. Every export is written to the history (file name, datasets,
   record count, format, time).

## File layout
* The **`id` column is always written**, even when columns are unselected, so
  the file can be imported again. Headers are the stable field keys
  (`purchase_price`), not display names.
* References are names, never database ids of another installation.
* **Money** is written with the decimals of the configured currency
  (`120.50`) and as exact numbers in Excel. A `currency` column documents the
  currency; an import in a different currency is refused.
* Reference-only columns (`status`, `currency`, `opening_balance`) are
  exported but never imported.
* CSV cells starting with `=`, `+`, `-`, `@`, tab or CR (text columns only) get
  a leading apostrophe so a spreadsheet cannot run them as formulas; import
  removes exactly that apostrophe, so text round-trips unchanged.

## Templates
Center -> **Blank templates**: header row only (so importing an untouched
template changes nothing) plus a **Guide** (column, name, required, type,
example, how to fill, template version). Excel: sheets `Template` and `Guide`;
CSV: a ZIP with `<dataset>.csv` and `<dataset>_guide.csv`.
