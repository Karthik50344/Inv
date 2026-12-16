import 'package:inventrix/features/data_exchange/interchange/domain/schema/column_def.dart';
import 'package:inventrix/features/data_exchange/interchange/domain/schema/interchange_tables.dart';

/// Version of the file layout of every module. Raise it when a sheet or
/// column changes; the importer rejects newer versions and names the version
/// it understands.
const int kInterchangeSchemaVersion = 1;

/// Version of the container (meta sheet / manifest) itself.
const int kInterchangeFormatVersion = 1;

/// Format identifier written to every package.
const String kInterchangeFormatId = 'inventrix-interchange';

/// One sheet (or CSV file) of a module package.
final class SheetDef {
  /// Creates a sheet definition.
  const SheetDef(
    this.sheet,
    this.table, {
    this.where,
    this.orderBy,
    this.description = '',
    this.after = const [],
  });

  /// Sheet and CSV file name.
  final String sheet;

  /// SQL table name.
  final String table;

  /// Optional SQL filter (a constant, never user input).
  final String? where;

  /// SQL ORDER BY, so exports are deterministic.
  final String? orderBy;

  /// What the sheet holds.
  final String description;

  /// Tables that must be written before this one even though no foreign
  /// key says so (database triggers depend on the order).
  final List<String> after;

  /// The table definition.
  TableDef get def => kInterchangeTables[table]!;
}

/// How a module is restored.
enum ModuleKind {
  /// Master data and configuration, written through plain inserts / updates.
  master,

  /// Posted historical records (documents, payments, stock ledger). Restored
  /// exactly as exported, with no posting side effects.
  historical,
}

/// One business module: everything needed to restore it, as one package.
final class ModuleDef {
  /// Creates a module definition.
  const ModuleDef({
    required this.id,
    required this.label,
    required this.description,
    required this.kind,
    required this.sheets,
    this.notes = const [],
  });

  /// Stable id (`products`).
  final String id;

  /// Display name.
  final String label;

  /// One-line description.
  final String description;

  /// Restore behaviour.
  final ModuleKind kind;

  /// The sheets, in an arbitrary order; the import order is derived from the
  /// foreign keys.
  final List<SheetDef> sheets;

  /// Remarks shown with the module.
  final List<String> notes;

  /// The sheet called [name] (exact), or `null`.
  SheetDef? sheetNamed(String name) {
    for (final s in sheets) {
      if (s.sheet == name) {
        return s;
      }
    }
    return null;
  }

  /// The sheet for SQL table [table], or `null`.
  SheetDef? sheetForTable(String table) {
    for (final s in sheets) {
      if (s.table == table) {
        return s;
      }
    }
    return null;
  }
}

const _byId = ' ORDER BY id';

/// The modules of this app that have an exchange package. A module is listed
/// only when its tables exist in the schema.
const List<ModuleDef> kInterchangeModules = [
  ModuleDef(
    id: 'products',
    label: 'Products',
    description:
        'Products with their units, categories, tax rates and HSN / SAC '
        'classifications.',
    kind: ModuleKind.master,
    sheets: [
      SheetDef('Units', 'units', orderBy: _byId),
      SheetDef('Categories', 'categories', orderBy: _byId),
      SheetDef('Tax_Rates', 'tax_rates', orderBy: _byId),
      SheetDef('Products', 'products', orderBy: _byId),
      SheetDef(
        'Product_Classifications',
        'product_classifications',
        orderBy: _byId,
        description: 'HSN / SAC and other product classification codes.',
      ),
    ],
    notes: [
      'Tax categories and tax overrides referenced by products belong to '
          'the Tax Configuration package; import that first on a new '
          'device.',
      'This app has no brands, variants or attribute tables, so none are '
          'exported.',
    ],
  ),
  ModuleDef(
    id: 'customers',
    label: 'Customers',
    description: 'Customers with address, tax id and opening balance.',
    kind: ModuleKind.master,
    sheets: [SheetDef('Customers', 'customers', orderBy: _byId)],
  ),
  ModuleDef(
    id: 'suppliers',
    label: 'Suppliers',
    description: 'Suppliers with address, tax id and opening balance.',
    kind: ModuleKind.master,
    sheets: [SheetDef('Suppliers', 'suppliers', orderBy: _byId)],
  ),
  ModuleDef(
    id: 'payment_methods',
    label: 'Payment Methods',
    description: 'Cash, card, UPI and other payment methods.',
    kind: ModuleKind.master,
    sheets: [SheetDef('Payment_Methods', 'payment_methods', orderBy: _byId)],
  ),
  ModuleDef(
    id: 'tax',
    label: 'Tax Configuration',
    description:
        'The complete tax set-up: regimes, jurisdictions, categories, '
        'profiles, rules, components, overrides and tax rates.',
    kind: ModuleKind.master,
    sheets: [
      SheetDef('Tax_Regimes', 'tax_regimes', orderBy: _byId),
      SheetDef('Tax_Jurisdictions', 'tax_jurisdictions', orderBy: _byId),
      SheetDef('Tax_Categories', 'tax_categories', orderBy: _byId),
      SheetDef('Tax_Profiles', 'tax_profiles', orderBy: _byId),
      SheetDef(
        'Tax_Rules',
        'tax_rules',
        orderBy: _byId,
        description:
            'Rule conditions (transaction type, customer status, supply '
            'type and relation, dates, priority) are columns of the rule.',
      ),
      SheetDef(
        'Tax_Components',
        'tax_components',
        orderBy: ' ORDER BY tax_rule_id, calculation_order, id',
        description: 'CGST / SGST / IGST and other components of each rule.',
      ),
      SheetDef('Tax_Overrides', 'tax_overrides', orderBy: _byId),
      SheetDef('Tax_Rates', 'tax_rates', orderBy: _byId),
    ],
    notes: [
      'Historical invoice tax snapshots are never touched by a tax import.',
      'This app has no separate tax place, rule condition or HSN master '
          'tables; those concepts live in the sheets above and in '
          'Product Classifications.',
    ],
  ),
  ModuleDef(
    id: 'expenses',
    label: 'Expenses',
    description: 'Expenses and their categories.',
    kind: ModuleKind.historical,
    sheets: [
      SheetDef('Expense_Categories', 'expense_categories', orderBy: _byId),
      SheetDef('Expenses', 'expenses', orderBy: _byId),
    ],
    notes: ['Payment methods referenced by expenses must already exist.'],
  ),
  ModuleDef(
    id: 'sales',
    label: 'Sales',
    description:
        'Sales invoices with lines, tax component snapshots, returns and '
        'return lines.',
    kind: ModuleKind.historical,
    sheets: [
      SheetDef('Sales', 'sales_invoices', orderBy: _byId),
      SheetDef(
        'Sales_Items',
        'sales_invoice_items',
        orderBy: ' ORDER BY invoice_id, line_no',
        description:
            'Lines, with discounts, tax and the stored tax snapshot JSON.',
      ),
      SheetDef(
        'Sales_Tax_Details',
        'invoice_item_tax_components',
        where: " WHERE document_type = 'sales'",
        orderBy: ' ORDER BY item_id, component_no',
        // item_id is polymorphic (no foreign key), but the trigger needs
        // the line to exist while the invoice is still a draft.
        after: ['sales_invoice_items'],
        description: 'Per-line tax components (CGST / SGST / IGST ...).',
      ),
      SheetDef('Sales_Returns', 'sales_returns', orderBy: _byId),
      SheetDef(
        'Sales_Return_Items',
        'sales_return_items',
        orderBy: ' ORDER BY return_id, line_no',
      ),
    ],
    notes: [
      'Payments and allocations are in the Payments package; stock is in '
          'the Inventory package. Importing sales never changes stock or '
          'payments.',
    ],
  ),
  ModuleDef(
    id: 'purchases',
    label: 'Purchases',
    description:
        'Purchase invoices with lines, tax component snapshots, returns and '
        'return lines.',
    kind: ModuleKind.historical,
    sheets: [
      SheetDef('Purchases', 'purchase_invoices', orderBy: _byId),
      SheetDef(
        'Purchase_Items',
        'purchase_invoice_items',
        orderBy: ' ORDER BY invoice_id, line_no',
      ),
      SheetDef(
        'Purchase_Tax_Details',
        'invoice_item_tax_components',
        where: " WHERE document_type = 'purchase'",
        orderBy: ' ORDER BY item_id, component_no',
        after: ['purchase_invoice_items'],
      ),
      SheetDef('Purchase_Returns', 'purchase_returns', orderBy: _byId),
      SheetDef(
        'Purchase_Return_Items',
        'purchase_return_items',
        orderBy: ' ORDER BY return_id, line_no',
      ),
    ],
    notes: ['Importing purchases never changes stock or payments.'],
  ),
  ModuleDef(
    id: 'payments',
    label: 'Payments',
    description:
        'Customer / supplier payments and refunds, their allocations to '
        'invoices and reversals.',
    kind: ModuleKind.historical,
    sheets: [
      SheetDef('Payment_Methods', 'payment_methods', orderBy: _byId),
      SheetDef('Payments', 'payments', orderBy: _byId),
      SheetDef(
        'Payment_Allocations',
        'payment_allocations',
        orderBy: _byId,
        description: 'Which invoice each payment was applied to.',
        // The over-allocation trigger ignores reversed payments, so the
        // reversals must exist before the allocations are written.
        after: ['payment_reversals'],
      ),
      SheetDef('Payment_Reversals', 'payment_reversals', orderBy: _byId),
    ],
    notes: [
      'Invoices that allocations refer to must already exist (import Sales '
          'and Purchases first).',
    ],
  ),
  ModuleDef(
    id: 'inventory',
    label: 'Inventory',
    description: 'The stock ledger and current stock balances.',
    kind: ModuleKind.historical,
    sheets: [
      SheetDef(
        'Stock_Movements',
        'stock_movements',
        orderBy: ' ORDER BY occurred_at, id',
      ),
      SheetDef(
        'Inventory_Balances',
        'inventory_balances',
        orderBy: ' ORDER BY product_id',
      ),
    ],
    notes: [
      'This is the only package that writes stock. Restore it once; the '
          'ledger and balances are restored together, never re-posted.',
    ],
  ),
  ModuleDef(
    id: 'settings',
    label: 'Business Settings',
    description:
        'Business profile, preferences and document numbering sequences.',
    kind: ModuleKind.master,
    sheets: [
      SheetDef('Business_Profile', 'business_profiles', orderBy: _byId),
      SheetDef('App_Settings', 'app_settings', orderBy: ' ORDER BY key'),
      SheetDef(
        'Document_Sequences',
        'document_sequences',
        orderBy: ' ORDER BY key',
      ),
    ],
  ),
];

/// The module with [id], or `null`.
ModuleDef? interchangeModule(String id) {
  for (final m in kInterchangeModules) {
    if (m.id == id) {
      return m;
    }
  }
  return null;
}

/// Whether [kind] values are numbers in a workbook.
bool isNumericKind(ColumnKind kind) =>
    kind == ColumnKind.integer ||
    kind == ColumnKind.money ||
    kind == ColumnKind.quantity ||
    kind == ColumnKind.percent;
