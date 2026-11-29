# Money in exports

## The problem

Money is stored as integers in minor units (`total_minor = 130000` for 1,300.00). The auditor export wrote the table
columns as they were stored, so 1300.00 appeared as `130000` in the CSV, Excel sheet, ZIP and PDF tables.

Not affected (they already format from `Money`, which knows its own decimal places): the on-screen reports, the report CSV
(`MoneyCell` -> `Money.toPlainString()`), the invoice PDF (`MoneyFormatter`) and the dashboard.

## The fix

`ExportMoneyColumns.convert` runs on every table the export data source reads:

1. A column named `*_minor` holds a stored amount. Each integer becomes an `ExportMoney(minorUnits, decimalPlaces)` and the
   header loses the suffix (`total_minor` -> `total`, `amount_minor` -> `amount`). A rename never overwrites an existing column.
2. The decimal places are never assumed to be 2:
   - a table with both `currency_code` and `decimal_places` uses the row's own value (documents, payments, expenses, and
     the lines, allocations and tax components, whose queries now join their document's `currency_code` and `decimal_places`);
   - everything else (products, customers, suppliers, stock values, tax summaries) uses the configured precision.
3. Text is produced only when a file is written, by integer text arithmetic (`formatScaledDecimal`), never by dividing:

| Stored | Decimals | Written |
|---|---|---|
| 130000 | 2 | 1300.00 |
| 12550 | 2 | 125.50 |
| 75 | 2 | 0.75 |
| 10000000 | 2 | 100000.00 |
| 1300 | 0 | 1300 |
| 1300000 | 3 | 1300.000 |
| -130000 | 2 | -1300.00 |

## Formats

- **CSV / ZIP**: plain decimal text, no symbol, no grouping. Negative amounts are numbers (not apostrophe-guarded text).
- **Excel**: a real numeric cell with a number format of the right precision (`0`, `0.0`, `0.00`, `0.000`, `0.0000`), not text.
  The currency is in the `currency_code` column of the row where the table has one.
- **PDF**: the same decimal text.
- **JSON**: the manifest holds no amounts.

The database values are never changed, and no floating point is used.

## Known limits

- Summaries across documents (tax, HSN) and master data use the configured precision. If the precision was changed after
  documents were created, sums of documents with different precisions are not meaningful (as before).
- `tax_snapshot_json` (the stored tax calculation of a line) is exported verbatim for audit integrity, so it still contains
  `...Minor` integer fields inside the JSON text.
- Quantity columns (`*_milli`) are still thousandths and rates (`*_bp`) basis points; the manifest says so.
- Excel stores numbers as doubles, so amounts above 15 significant digits lose precision in the spreadsheet (not in CSV).
