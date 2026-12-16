
import 'interchange_fakes.dart';

const int _day = 86400000;
final int d1 = DateTime.utc(2026, 4, 1).millisecondsSinceEpoch;
final int t1 = DateTime.utc(2026, 4, 1, 9, 30, 15, 123).millisecondsSinceEpoch;

/// Representative data for every module, valid against the schema rules.
void seedMaster(FakeStore s) {
  s.table('units').addAll([
    {
      'id': 'u-pcs',
      'name': 'Pieces',
      'symbol': 'pcs',
      'decimal_places': 0,
      'archived_at': null,
      'created_at': t1,
      'updated_at': t1,
    },
    {
      'id': 'u-kg',
      'name': 'Kilogram',
      'symbol': 'kg',
      'decimal_places': 3,
      'archived_at': t1,
      'created_at': t1,
      'updated_at': t1,
    },
  ]);
  s.table('categories').addAll([
    // child listed before parent on purpose
    {
      'id': 'c-child',
      'name': 'Fruit',
      'description': '',
      'parent_id': 'c-root',
      'archived_at': null,
      'created_at': t1,
      'updated_at': t1,
    },
    {
      'id': 'c-root',
      'name': 'Grocery',
      'description': null,
      'parent_id': null,
      'archived_at': null,
      'created_at': t1,
      'updated_at': t1,
    },
  ]);
  s.table('tax_rates').addAll([
    {
      'id': 'tr-18',
      'name': 'GST 18%',
      'rate_bp': 1800,
      'is_exempt': 0,
      'archived_at': null,
      'created_at': t1,
      'updated_at': t1,
    },
    {
      'id': 'tr-0',
      'name': 'Exempt',
      'rate_bp': 0,
      'is_exempt': 1,
      'archived_at': null,
      'created_at': t1,
      'updated_at': t1,
    },
  ]);
  s.table('tax_regimes').add({
    'id': 'rg1',
    'name': 'India GST',
    'country_code': 'IN',
    'description': null,
    'currency_code': 'INR',
    'is_active': 1,
    'created_at': t1,
    'updated_at': t1,
  });
  s.table('tax_jurisdictions').addAll([
    {
      'id': 'j-st',
      'regime_id': 'rg1',
      'country_code': 'IN',
      'region_code': '33',
      'region_name': 'Tamil Nadu',
      'jurisdiction_type': 'state',
      'parent_jurisdiction_id': 'j-in',
      'is_active': 1,
      'created_at': t1,
      'updated_at': t1,
    },
    {
      'id': 'j-in',
      'regime_id': 'rg1',
      'country_code': 'IN',
      'region_code': null,
      'region_name': null,
      'jurisdiction_type': 'country',
      'parent_jurisdiction_id': null,
      'is_active': 1,
      'created_at': t1,
      'updated_at': t1,
    },
  ]);
  s.table('tax_categories').add({
    'id': 'tc1',
    'name': 'Standard',
    'code': 'STD',
    'description': null,
    'default_tax_treatment': 'standard_rated',
    'is_active': 1,
    'created_at': t1,
    'updated_at': t1,
  });
  s.table('tax_profiles').add({
    'id': 'tp1',
    'name': 'Default',
    'regime_id': 'rg1',
    'description': null,
    'is_default': 1,
    'default_tax_category_id': 'tc1',
    'is_active': 1,
    'created_at': t1,
    'updated_at': t1,
  });
  s.table('tax_rules').add({
    'id': 'rule1',
    'tax_profile_id': 'tp1',
    'tax_category_id': 'tc1',
    'jurisdiction_id': 'j-st',
    'transaction_type': 'sale',
    'customer_tax_status': null,
    'supply_type': null,
    'supply_relation': 'intra',
    'calculation_method': 'percentage',
    'is_stackable': 1,
    'effective_from': d1,
    'effective_until': null,
    'priority': 10,
    'is_active': 1,
    'created_at': t1,
    'updated_at': t1,
  });
  s.table('tax_components').addAll([
    for (final (i, n) in [(1, 'CGST'), (2, 'SGST')])
      {
        'id': 'tcomp$i',
        'tax_rule_id': 'rule1',
        'name': n,
        'component_type': n.toLowerCase(),
        'rate_basis_points': 900,
        'fixed_amount_minor': null,
        'calculation_order': i,
        'is_compound': 0,
        'is_recoverable': 1,
        'is_active': 1,
        'created_at': t1,
        'updated_at': t1,
      },
  ]);
  s.table('tax_overrides').add({
    'id': 'ov1',
    'name': 'Books',
    'tax_category_id': 'tc1',
    'reason': 'Zero rated books',
    'is_active': 1,
    'created_at': t1,
    'updated_at': t1,
  });
  s.table('products').addAll([
    {
      'id': 'p1',
      'sku': '00123',
      'barcode': '0012345678905',
      'name': '=SUM(A1) Apple',
      'description': '',
      'category_id': 'c-child',
      'unit_id': 'u-kg',
      'purchase_price_minor': 0,
      'selling_price_minor': 12550,
      'price_includes_tax': 1,
      'tax_rate_id': 'tr-18',
      'tax_category_id': 'tc1',
      'tax_override_id': 'ov1',
      'reorder_level_milli': 2500,
      'image_path': null,
      'archived_at': null,
      'created_at': t1,
      'updated_at': t1,
    },
    {
      'id': 'p2',
      'sku': 'SKU-2',
      'barcode': null,
      'name': "'quoted \\ back\nnew line",
      'description': '[empty]',
      'category_id': null,
      'unit_id': 'u-pcs',
      'purchase_price_minor': 100,
      'selling_price_minor': 500,
      'price_includes_tax': 0,
      'tax_rate_id': null,
      'tax_category_id': null,
      'tax_override_id': null,
      'reorder_level_milli': 0,
      'image_path': null,
      'archived_at': t1,
      'created_at': t1,
      'updated_at': t1,
    },
  ]);
  s.table('product_classifications').add({
    'id': 'pc1',
    'product_id': 'p1',
    'classification_system': 'HSN',
    'classification_code': '08081000',
    'classification_description': 'Apples',
    'country_code': 'IN',
    'classification_type': 'goods',
    'is_primary': 1,
    'created_at': t1,
    'updated_at': t1,
  });
  s.table('customers').add({
    'id': 'cu1',
    'name': 'Asha',
    'phone': '09876543210',
    'email': null,
    'address': 'Line 1\nLine 2',
    'city': 'Chennai',
    'state': 'TN',
    'postal_code': '00600',
    'tax_id': '33AAAAA0000A1Z5',
    'notes': null,
    'opening_balance_minor': -150050,
    'archived_at': null,
    'created_at': t1,
    'updated_at': t1,
  });
  s.table('suppliers').add({
    'id': 'su1',
    'name': 'Farm Co',
    'phone': null,
    'email': 'a@b.c',
    'address': null,
    'city': null,
    'state': null,
    'postal_code': null,
    'tax_id': null,
    'notes': null,
    'opening_balance_minor': 0,
    'archived_at': null,
    'created_at': t1,
    'updated_at': t1,
  });
  s.table('payment_methods').add({
    'id': 'pm1',
    'name': 'Cash',
    'created_at': t1,
    'archived_at': null,
  });
}

/// A posted sales invoice with [lines] lines, tax components, one payment.
void seedSales(FakeStore s, {int lines = 60}) {
  var net = 0, tax = 0;
  for (var i = 1; i <= lines; i++) {
    final n = 10000 + i; // 100.01 ...
    final x = (n * 18 / 100).round();
    net += n;
    tax += x;
    s.table('sales_invoice_items').add({
      'id': 'si-$i',
      'invoice_id': 'inv1',
      'line_no': i,
      'product_id': 'p1',
      'product_name': 'Apple',
      'sku': '00123',
      'unit_symbol': 'kg',
      'unit_decimal_places': 3,
      'quantity_milli': 1500,
      'unit_price_minor': n,
      'price_includes_tax': 0,
      'discount_type': 'none',
      'discount_value': 0,
      'tax_rate_bp': 1800,
      'tax_name': 'GST',
      'gross_minor': n,
      'discount_minor': 0,
      'net_minor': n,
      'tax_minor': x,
      'total_minor': n + x,
      'tax_treatment': 'standard_rated',
      'tax_category_id': 'tc1',
      'tax_snapshot_json': '{"rule":"rule1","note":"${'x' * 2500}"}',
      'classification_system': 'HSN',
      'classification_code': '08081000',
      'classification_description': null,
    });
    for (var c = 1; c <= 2; c++) {
      s.table('invoice_item_tax_components').add({
        'id': 'itc-$i-$c',
        'document_type': 'sales',
        'item_id': 'si-$i',
        'component_no': c,
        'rule_id': 'rule1',
        'component_id': 'tcomp$c',
        'name': c == 1 ? 'CGST' : 'SGST',
        'component_type': c == 1 ? 'cgst' : 'sgst',
        'calculation_method': 'percentage',
        'rate_basis_points': 900,
        'fixed_amount_minor': null,
        'taxable_minor': n,
        'amount_minor': x ~/ 2,
        'is_compound': 0,
        'is_recoverable': 1,
      });
    }
  }
  s.table('sales_invoices').add({
    'id': 'inv1',
    'number': 'INV-00001',
    'customer_id': 'cu1',
    'customer_name': 'Asha',
    'status': 'posted',
    'invoice_date': d1,
    'due_date': d1 + 30 * _day,
    'customer_reference': null,
    'notes': null,
    'currency_code': 'INR',
    'decimal_places': 2,
    'subtotal_minor': net,
    'discount_total_minor': 0,
    'net_total_minor': net,
    'tax_total_minor': tax,
    'total_minor': net + tax,
    'posted_at': t1,
    'cancelled_at': null,
    'voided_at': null,
    'void_reason': null,
    'created_at': t1,
    'updated_at': t1,
  });
  s.table('payments').add({
    'id': 'pay1',
    'number': 'PAY-1',
    'kind': 'payment',
    'party_type': 'customer',
    'customer_id': 'cu1',
    'supplier_id': null,
    'party_name': 'Asha',
    'method_id': 'pm1',
    'method_name': 'Cash',
    'payment_date': d1,
    'amount_minor': 100000,
    'currency_code': 'INR',
    'decimal_places': 2,
    'reference': '000777',
    'notes': null,
    'refund_of_payment_id': null,
    'idempotency_key': 'k1',
    'created_at': t1,
  });
  s.table('payment_allocations').add({
    'id': 'al1',
    'payment_id': 'pay1',
    'sales_invoice_id': 'inv1',
    'purchase_invoice_id': null,
    'invoice_number': 'INV-00001',
    'amount_minor': 100000,
    'created_at': t1,
  });
  s.table('stock_movements').add({
    'id': 'sm1',
    'product_id': 'p1',
    'movement_type': 'sale',
    'quantity_delta_milli': -1500,
    'total_cost_minor': -1,
    'unit_cost_minor_snapshot': 1,
    'source_type': 'sales',
    'source_id': 'inv1',
    'source_line_id': 'si-1',
    'reason': null,
    'occurred_at': t1,
    'created_at': t1,
  });
  s.table('inventory_balances').add({
    'product_id': 'p1',
    'quantity_on_hand_milli': 98500,
    'inventory_value_minor': 12345,
    'updated_at': t1,
  });
}
