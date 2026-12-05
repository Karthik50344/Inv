# Import & Export Center: architecture

Feature folder `lib/features/data_exchange/`. It does **not** use the auditor
export package (`auditor_exports`), which stays a separate read-only evidence
export; only the same libraries (`archive`, `file_picker`, `share_plus`) are
used.

```
presentation  DataCenterPage / DataExportPage / DataImportPage / DataHistoryPage
              DataCenterCubit / DataExportCubit / DataImportCubit
domain        use cases: ExportData, BuildTemplate, LoadImportFile, PlanImport,
                         CommitImport, history use cases
              services: ImportPlanner, HeaderMatcher, RecordFilter, CsvCodec,
                        ErrorReport, ImportLimits, DatasetRegistry
              ports: DatasetAdapter, SpreadsheetCodec, DataFileGateway,
                     DataExchangeHistoryRepository
data          adapters (category, unit, party, product), ArchiveSpreadsheetCodec,
              PlatformDataFileGateway, DriftDataExchangeHistoryRepository
```

## Dataset adapters
A `DatasetAdapter` gives the engine the dataset's `DatasetSpec` (fields, keys,
required / clearable / importable flags), its existing records as canonical
text, row validation with the **existing validators**, unique keys, and
create / update through the **existing use cases** (`CreateProduct`,
`UpdateProduct`, `CreateCustomer`, ...). Imports therefore get the same
validation, audit entries and uniqueness rules as the screens, and the UI never
touches tables. Adding a dataset means adding one adapter and registering it
in `register_data_exchange.dart` (dependency order matters for the list).

## Import pipeline
`LoadImportFile` (content sniffing, limits) -> `ImportPlanner` (mapping,
matching, partial-update merge, validation, duplicate detection, diff) ->
**dry-run `ImportPlan`** -> user selection -> `CommitImport`.

Parsing, validation, matching, planning and persistence are separate; the plan
is plain data and writes nothing.

## Commit semantics (full-file atomic)
`CommitImport` runs **one transaction** (`TransactionRunner`) that
1. re-reads the dataset and checks that every record to be updated still has
   the version (update time) it had in the preview, otherwise it aborts;
2. creates / updates every selected row through the adapter;
3. writes the history entry and an audit entry `data_import`.

Any failure throws, the transaction rolls back and **no row is kept**. A
second history entry with status `failed` and the reason (with the row number)
is then written outside the transaction. Because the whole file is one
transaction there is no partially imported state. Row count is limited to
5,000 for that reason; there is no chunked mode. Concurrent imports are
serialised by the database; the second one fails on the stale-version check or
on uniqueness, never silently overwriting.

## Untrusted input
10 MB, 5,000 rows, 60 columns, 2,000 characters per cell; XLSX / ZIP: 60 MB
unpacked, 200 entries, 30 sheets, path traversal / absolute paths refused,
XML with `<!DOCTYPE` / `<!ENTITY` refused, macro workbooks refused, external
links never followed, formulas never evaluated (the cached value is read and
the user is told). CSV and XLSX are read by `CsvCodec` / `ArchiveSpreadsheetCodec`
(no spreadsheet package). Exports guard formula-like text (see `export.md`).

## History table
`data_exchange_history` (schema 17, raw SQL in `schema_extras.dart`
`kSchemaExtraStatementsV17`, created in `onCreate` and `from < 17`, no
generated Drift code): kind, datasets, file name, status, times, mode, format,
counts, message and the error report (CSV text, max 200 KB). The imported file
itself is never stored.

## Protected data
Stock, stock movements, balances / opening balances, payments, credit limits,
record status, tax classification, settings, ids and historical documents are
not part of any import contract (`importable: false` or absent), so an import
cannot change them even with a crafted file.

## Datasets
Master data (import and export): categories, units, products, product
classifications, payment methods, customers, suppliers (with credit limits),
tax categories, tax rules, tax components. Export only: sales / purchase
invoices, sales / purchase returns, payments, expenses, stock movements
(`SqlExportAdapter`, `DatasetSpec.exportOnly`; the planner, template builder
and commit refuse them). Tax adapters read `TaxRepository` and write through
`TaxConfigEditor`; party adapters use `SetCreditLimit` and the archive /
restore use cases.

## Limitations (deliberate)
* **No undo.** Created records cannot be deleted (other documents may refer to
  them) and restoring old values could overwrite later edits, so an import is
  not reversed automatically; the history, the audit entry and the before/after
  preview show what was done. Wrong records can be fixed by a new import,
  archived, or switched off.
* A tax component file needs its rules to exist already (import rules first).
* Payment methods cannot be renamed, classifications cannot be moved to
  another product or lose their primary flag, by import.
* There is no warehouse or storage-location module.
* Roles do not exist in the app, so there is no role check on imports (the
  operator label of the audit trail is used).
