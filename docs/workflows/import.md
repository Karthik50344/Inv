# Import (Import & Export Center)

More -> **Import & Export** -> **Import Data**. Datasets and file layout:
`export.md`. Design and guarantees: `docs/architecture/import_export.md`.

## Steps
1. **File**: .csv, .xlsx or a .zip of CSV files, up to 10 MB, 5,000 rows,
   60 columns, 2,000 characters per cell. The kind is decided by the content,
   not the extension (an .xlsx renamed .csv is still read as a workbook).
   CSV must be UTF-8 ("CSV UTF-8" in Excel).
2. **Dataset / sheet**: the user says what the file is (a dataset is suggested
   from the headers but never assumed). For a workbook or ZIP the user picks
   the sheet. Nothing is imported automatically.
3. **Column mapping**: headers are matched by key, label and aliases ignoring
   case and punctuation (`Product Name`, `product_name`); any field can be
   mapped by hand. Required fields and reference-only fields are marked.
4. **Mode**
   * *Add new only*: existing records are skipped, never overwritten.
   * *Update existing only*: unknown records are skipped.
   * *Add new and update existing* (default).
   Nothing is ever deleted.
5. **Review**: totals (file rows, valid, new, updates, unchanged, invalid,
   skipped), every file-level finding, and one line per row (row number,
   title, action, errors with suggestions, before -> after of each changed
   field). Filter (all / new / updates / invalid / skipped), search, select
   shown / clear shown, tick single rows. An **error report (CSV)** can be
   shared. **Nothing is written during the review.**
6. **Confirm** and import only the ticked rows.

## Matching
1. The `id` column (an id that belongs to no record is an error; an imported
   id can never replace another record's id).
2. The dataset's business key: category name, unit symbol, product SKU
   (case and spacing ignored).
3. Customers and suppliers have no unique key: a new row whose phone number,
   e-mail or tax id equals an existing party is reported as **ambiguous** and
   not imported; put the id in the file to update it. Names alone never match.

Also detected: the same record twice in the file, identical new rows, a
rename onto another record's SKU / barcode / name / symbol, and a different
currency.

## Partial updates
* A column that is **not mapped is never touched**.
* An **empty cell on an existing record keeps its value** (on a new record
  it means "not given").
* **`[clear]`** removes a value, only for fields that may be empty (barcode,
  description, category, tax rate, party contact fields).
* Never imported, whatever the file says: stock quantity and every stock
  movement, balances and opening balances, payments, credit limits and
  overrides, record status (archive / restore), product tax classification
  (category / override), settings, ids, and past documents. Mapping such a
  column only gives a warning.

## Relationships
Products refer to a category by **name**, a unit by **symbol** and a tax rate
by **name**. An unknown reference is an error with the advice to import the
dependency first (categories, units, then products); an archived reference is
only used when no active one has that name. No unrelated record is ever
attached silently.

## Validation
Rows are validated with the same code as the normal screens
(`ProductValidator`, party validation, category / unit validation): required
fields, money precision of the currency, negative prices, e-mail and phone
rules, SKU / barcode uniqueness, reorder level precision. Each finding has the
row, field, code, message, severity and a suggestion.

## Commit
All or nothing in one database transaction (see the architecture note). If any
row fails nothing is kept and the history shows a failed import with the row
and reason. Records changed after the preview are never overwritten: the
import stops and asks for a new preview.

## History
**Import & export history** (two tabs): file, datasets, mode, time, added,
updated, skipped, failed, status, and the stored error report. Completed
imports are not reversed automatically; undo is not offered.
