# Import & Export packages

Complete, self-describing module packages. Generated sheet lists come from `kInterchangeModules`; the column lists from `kInterchangeTables`, which `interchange_schema_test.dart` checks against the Drift schema.

## Versioning

* `schema_version` = 1 (sheet and column layout). `format_version` = 1 (container: `_meta` sheet / `manifest.json`).
* A file with a newer schema or format version is rejected with a message naming the version this app understands. Raise `kInterchangeSchemaVersion` whenever a sheet or column changes and add a migration for older files.

## Serialization

| Stored as | Written as |
|---|---|
| money (integer minor units) | exact decimal with the row `decimal_places` (tables without it: `currency_decimal_places` from the manifest), e.g. `12550` -> `125.50`; numeric cell in XLSX |
| quantity (milli) | exact decimal, 3 places |
| rate (basis points) | percent, 2 places (`1800` -> `18.00`) |
| date (UTC midnight ms) | `yyyy-mm-dd`; a non-midnight value is written as a timestamp |
| timestamp (ms) | `2026-12-09T10:20:30.123Z` |
| boolean | `true` / `false` |
| NULL / empty string | empty cell / `[empty]` |
| text | text cell; leading `= + - @ tab CR '` gets a leading `'`; leading `\` is doubled |

Import never rounds: more decimals than the scale allows is an error.

## Products (`products`, master data)

Products with their units, categories, tax rates and HSN / SAC classifications.

* **Units** (`units`): id, name, symbol, decimal_places, archived_at, created_at, updated_at
* **Categories** (`categories`): id, name, description, parent_id, archived_at, created_at, updated_at
* **Tax_Rates** (`tax_rates`): id, name, rate_percent, is_exempt, archived_at, created_at, updated_at
* **Products** (`products`): id, sku, barcode, name, description, category_id, unit_id, purchase_price, selling_price, price_includes_tax, tax_rate_id, tax_category_id, tax_override_id, reorder_level, image_path, archived_at, created_at, updated_at
* **Product_Classifications** (`product_classifications`): id, product_id, classification_system, classification_code, classification_description, country_code, classification_type, is_primary, created_at, updated_at

> Tax categories and tax overrides referenced by products belong to the Tax Configuration package; import that first on a new device.

> This app has no brands, variants or attribute tables, so none are exported.

## Customers (`customers`, master data)

Customers with address, tax id and opening balance.

* **Customers** (`customers`): id, name, phone, email, address, city, state, postal_code, tax_id, notes, opening_balance, archived_at, created_at, updated_at

## Suppliers (`suppliers`, master data)

Suppliers with address, tax id and opening balance.

* **Suppliers** (`suppliers`): id, name, phone, email, address, city, state, postal_code, tax_id, notes, opening_balance, archived_at, created_at, updated_at

## Payment Methods (`payment_methods`, master data)

Cash, card, UPI and other payment methods.

* **Payment_Methods** (`payment_methods`): id, name, created_at, archived_at

## Tax Configuration (`tax`, master data)

The complete tax set-up: regimes, jurisdictions, categories, profiles, rules, components, overrides and tax rates.

* **Tax_Regimes** (`tax_regimes`): id, name, country_code, description, currency_code, is_active, created_at, updated_at
* **Tax_Jurisdictions** (`tax_jurisdictions`): id, regime_id, country_code, region_code, region_name, jurisdiction_type, parent_jurisdiction_id, is_active, created_at, updated_at
* **Tax_Categories** (`tax_categories`): id, name, code, description, default_tax_treatment, is_active, created_at, updated_at
* **Tax_Profiles** (`tax_profiles`): id, name, regime_id, description, is_default, default_tax_category_id, is_active, created_at, updated_at
* **Tax_Rules** (`tax_rules`): id, tax_profile_id, tax_category_id, jurisdiction_id, transaction_type, customer_tax_status, supply_type, supply_relation, calculation_method, is_stackable, effective_from, effective_until, priority, is_active, created_at, updated_at
* **Tax_Components** (`tax_components`): id, tax_rule_id, name, component_type, rate_percent, fixed_amount, calculation_order, is_compound, is_recoverable, is_active, created_at, updated_at
* **Tax_Overrides** (`tax_overrides`): id, name, tax_category_id, reason, is_active, created_at, updated_at
* **Tax_Rates** (`tax_rates`): id, name, rate_percent, is_exempt, archived_at, created_at, updated_at

> Historical invoice tax snapshots are never touched by a tax import.

> This app has no separate tax place, rule condition or HSN master tables; those concepts live in the sheets above and in Product Classifications.

## Expenses (`expenses`, historical restore)

Expenses and their categories.

* **Expense_Categories** (`expense_categories`): id, name, description, created_at, updated_at, archived_at
* **Expenses** (`expenses`): id, number, status, expense_date, category_id, category_name, description, payee, method_id, method_name, reference, notes, currency_code, decimal_places, amount_includes_tax, tax_rate_id, tax_name, tax_rate_percent, net, tax, total, posted_at, cancelled_at, voided_at, void_reason, created_at, updated_at

> Payment methods referenced by expenses must already exist.

## Sales (`sales`, historical restore)

Sales invoices with lines, tax component snapshots, returns and return lines.

* **Sales** (`sales_invoices`): id, number, customer_id, customer_name, status, invoice_date, due_date, customer_reference, notes, currency_code, decimal_places, subtotal, discount_total, net_total, tax_total, total, posted_at, cancelled_at, voided_at, void_reason, created_at, updated_at
* **Sales_Items** (`sales_invoice_items`): id, invoice_id, line_no, product_id, product_name, sku, unit_symbol, unit_decimal_places, quantity, unit_price, price_includes_tax, discount_type, discount_value, tax_rate_percent, tax_name, gross, discount, net, tax, total, tax_treatment, tax_category_id, tax_snapshot_json, classification_system, classification_code, classification_description
* **Sales_Tax_Details** (`invoice_item_tax_components`): id, document_type, item_id, component_no, rule_id, component_id, name, component_type, calculation_method, rate_percent, fixed_amount, taxable, amount, is_compound, is_recoverable
* **Sales_Returns** (`sales_returns`): id, number, invoice_id, invoice_number, customer_id, customer_name, return_date, reason, notes, currency_code, decimal_places, net_total, tax_total, total, refund_amount, refund_method_id, refund_method_name, refund_reference, idempotency_key, created_at
* **Sales_Return_Items** (`sales_return_items`): id, return_id, line_no, invoice_item_id, product_id, product_name, sku, unit_symbol, unit_decimal_places, quantity, net, tax, total, restocked, stock_cost, note

> Payments and allocations are in the Payments package; stock is in the Inventory package. Importing sales never changes stock or payments.

## Purchases (`purchases`, historical restore)

Purchase invoices with lines, tax component snapshots, returns and return lines.

* **Purchases** (`purchase_invoices`): id, number, supplier_id, supplier_name, status, invoice_date, due_date, supplier_reference, notes, currency_code, decimal_places, subtotal, discount_total, net_total, tax_total, total, posted_at, cancelled_at, voided_at, void_reason, created_at, updated_at
* **Purchase_Items** (`purchase_invoice_items`): id, invoice_id, line_no, product_id, product_name, sku, unit_symbol, unit_decimal_places, quantity, unit_price, price_includes_tax, discount_type, discount_value, tax_rate_percent, tax_name, gross, discount, net, tax, total, tax_treatment, tax_category_id, tax_snapshot_json, classification_system, classification_code, classification_description
* **Purchase_Tax_Details** (`invoice_item_tax_components`): id, document_type, item_id, component_no, rule_id, component_id, name, component_type, calculation_method, rate_percent, fixed_amount, taxable, amount, is_compound, is_recoverable
* **Purchase_Returns** (`purchase_returns`): id, number, invoice_id, invoice_number, supplier_id, supplier_name, return_date, reason, notes, currency_code, decimal_places, net_total, tax_total, total, refund_amount, refund_method_id, refund_method_name, refund_reference, idempotency_key, created_at
* **Purchase_Return_Items** (`purchase_return_items`): id, return_id, line_no, invoice_item_id, product_id, product_name, sku, unit_symbol, unit_decimal_places, quantity, net, tax, total, stock_cost, note

> Importing purchases never changes stock or payments.

## Payments (`payments`, historical restore)

Customer / supplier payments and refunds, their allocations to invoices and reversals.

* **Payment_Methods** (`payment_methods`): id, name, created_at, archived_at
* **Payments** (`payments`): id, number, kind, party_type, customer_id, supplier_id, party_name, method_id, method_name, payment_date, amount, currency_code, decimal_places, reference, notes, refund_of_payment_id, idempotency_key, created_at
* **Payment_Allocations** (`payment_allocations`): id, payment_id, sales_invoice_id, purchase_invoice_id, invoice_number, amount, created_at
* **Payment_Reversals** (`payment_reversals`): id, payment_id, reason, reversed_at

> Invoices that allocations refer to must already exist (import Sales and Purchases first).

## Inventory (`inventory`, historical restore)

The stock ledger and current stock balances.

* **Stock_Movements** (`stock_movements`): id, product_id, movement_type, quantity_delta, total_cost, unit_cost_snapshot, source_type, source_id, source_line_id, reason, occurred_at, created_at
* **Inventory_Balances** (`inventory_balances`): product_id, quantity_on_hand, inventory_value, updated_at

> This is the only package that writes stock. Restore it once; the ledger and balances are restored together, never re-posted.

## Business Settings (`settings`, master data)

Business profile, preferences and document numbering sequences.

* **Business_Profile** (`business_profiles`): id, name, address, phone, email, tax_id, logo_path, created_at, updated_at
* **App_Settings** (`app_settings`): key, value, updated_at
* **Document_Sequences** (`document_sequences`): key, last_value

## Import behaviour

* The importer reads the manifest, checks format/schema version, module, sheet names (exact, case-sensitive), headers (missing, unexpected, duplicate, empty; never mapped), every value's type and range, the database's cross-column rules, unique keys (including the partial indexes), and every relationship against the file and the database. Nothing is written when any error exists. A validation report (CSV) can be saved.
* Write order is derived from the foreign keys (`DependencyResolver`), plus explicit hints where triggers need it (`SheetDef.after`): reversals before allocations; tax details after lines.
* **Master data**: *Keep existing* adds only new rows; *Update existing* overwrites rows with the same primary key.
* **Historical modules** (sales, purchases, payments, expenses, inventory) are insert-only. Existing records are skipped, never changed. They are written with plain SQL, never through the posting use cases, so stock, payments and numbering are not re-run. Invoices are inserted as drafts, their lines and tax components are added, and the header is then updated to its exported status (the only path the immutability triggers allow). Stock is restored only by the Inventory package.
* The whole package is written in one database transaction; any failure or cancel rolls everything back.

## Not included

Audit trail tables (hash chained, device bound), backup history and attachments (binary files) are not part of any package. Product images and expense attachments are therefore not exported. The database has no brands, variants, product attributes, tax places or rule-condition tables, so none are exported.

## Empty templates

Each module card has a **Template** button: the same workbook / CSV ZIP as an export, with every sheet and its exact headers but no rows, and `template=true` in the metadata. Fill it in and import it like any export; because it is flagged as a template, the row counts in its metadata are not enforced. Templates are not written to the history.
