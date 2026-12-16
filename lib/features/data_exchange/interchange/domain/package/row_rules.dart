/// One failed cross-column rule of a row.
final class RuleViolation {
  /// Creates a violation.
  const RuleViolation(this.column, this.message);

  /// The column to blame.
  final String column;

  /// What is wrong.
  final String message;
}

typedef _Rule = List<RuleViolation> Function(Map<String, Object?> r);

int? _i(Map<String, Object?> r, String c) {
  final v = r[c];
  return v is int ? v : null;
}

bool _b(Map<String, Object?> r, String c) => r[c] == true;

/// The CHECK constraints of the database that involve several columns,
/// repeated here so a bad file is reported with its row before anything is
/// written. The database remains the final authority: a constraint missed
/// here still rolls the whole import back.
final Map<String, List<_Rule>> kRowRules = {
  'sales_invoices': [_documentStatus, _documentTotals],
  'purchase_invoices': [_documentStatus, _documentTotals],
  'expenses': [
    _documentStatus,
    _netPlusTax('total_minor', 'net_minor', 'tax_minor'),
  ],
  'sales_invoice_items': [_itemTotals],
  'purchase_invoice_items': [_itemTotals],
  'sales_returns': [_returnTotals],
  'purchase_returns': [_returnTotals],
  'sales_return_items': [
    _netPlusTax('total_minor', 'net_minor', 'tax_minor'),
    (r) => !_b(r, 'restocked') && (_i(r, 'stock_cost_minor') ?? 0) != 0
        ? const [
            RuleViolation(
              'stock_cost_minor',
              'Must be 0 when the line was not restocked.',
            ),
          ]
        : const [],
  ],
  'purchase_return_items': [
    _netPlusTax('total_minor', 'net_minor', 'tax_minor'),
  ],
  'payments': [_payment],
  'payment_allocations': [
    (r) => (r['sales_invoice_id'] == null) == (r['purchase_invoice_id'] == null)
        ? const [
            RuleViolation(
              'sales_invoice_id',
              'Exactly one of sales_invoice_id and purchase_invoice_id must '
                  'be set.',
            ),
          ]
        : const [],
    (r) => (_i(r, 'amount_minor') ?? 1) == 0
        ? const [RuleViolation('amount_minor', 'Must not be 0.')]
        : const [],
  ],
  'tax_rates': [
    (r) => _b(r, 'is_exempt') && (_i(r, 'rate_bp') ?? 0) != 0
        ? const [RuleViolation('rate_bp', 'An exempt rate must be 0.')]
        : const [],
  ],
  'tax_rules': [
    (r) {
      final from = _i(r, 'effective_from');
      final until = _i(r, 'effective_until');
      return from != null && until != null && until < from
          ? const [
              RuleViolation(
                'effective_until',
                'Must not be before effective_from.',
              ),
            ]
          : const [];
    },
  ],
  'tax_overrides': [
    (r) => (r['reason']?.toString().trim().isEmpty ?? true)
        ? const [RuleViolation('reason', 'A reason is required.')]
        : const [],
  ],
  'product_classifications': [
    (r) => [
      if ((r['classification_system']?.toString().trim().isEmpty ?? true))
        const RuleViolation('classification_system', 'A value is required.'),
      if ((r['classification_code']?.toString().trim().isEmpty ?? true))
        const RuleViolation('classification_code', 'A value is required.'),
    ],
  ],
  'inventory_balances': [
    (r) =>
        (_i(r, 'quantity_on_hand_milli') ?? 1) <= 0 &&
            (_i(r, 'inventory_value_minor') ?? 0) != 0
        ? const [
            RuleViolation(
              'inventory_value_minor',
              'Must be 0 when no stock is on hand.',
            ),
          ]
        : const [],
  ],
  'stock_movements': [
    (r) => (_i(r, 'quantity_delta_milli') ?? 1) == 0
        ? const [RuleViolation('quantity_delta_milli', 'Must not be 0.')]
        : const [],
    (r) => (r['source_type'] == null) != (r['source_id'] == null)
        ? const [
            RuleViolation(
              'source_id',
              'source_type and source_id must both be set or both empty.',
            ),
          ]
        : r['source_id'] != null && r['source_line_id'] == null
        ? const [RuleViolation('source_line_id', 'A value is required.')]
        : const [],
  ],
};

List<RuleViolation> _documentStatus(Map<String, Object?> r) {
  final status = r['status'];
  final out = <RuleViolation>[];
  final finalState = status == 'posted' || status == 'voided';
  if ((r['number'] != null) != finalState) {
    out.add(
      RuleViolation(
        'number',
        finalState
            ? 'A posted or voided document needs a number.'
            : 'Only posted or voided documents have a number.',
      ),
    );
  }
  if (finalState && r['posted_at'] == null) {
    out.add(const RuleViolation('posted_at', 'A value is required.'));
  }
  if (status == 'voided' &&
      (r['voided_at'] == null || r['void_reason'] == null)) {
    out.add(
      const RuleViolation(
        'void_reason',
        'A voided document needs voided_at and void_reason.',
      ),
    );
  }
  return out;
}

List<RuleViolation> _documentTotals(Map<String, Object?> r) =>
    _netPlusTax('total_minor', 'net_total_minor', 'tax_total_minor')(r);

_Rule _netPlusTax(String total, String net, String tax) => (r) {
  final t = _i(r, total);
  final n = _i(r, net);
  final x = _i(r, tax);
  if (t == null || n == null || x == null || t == n + x) {
    return const [];
  }
  return [RuleViolation(total, 'Must equal $net + $tax.')];
};

List<RuleViolation> _itemTotals(Map<String, Object?> r) {
  final out = [..._netPlusTax('total_minor', 'net_minor', 'tax_minor')(r)];
  final gross = _i(r, 'gross_minor');
  final disc = _i(r, 'discount_minor');
  if (gross != null && disc != null && disc > gross) {
    out.add(
      const RuleViolation('discount_minor', 'Must not exceed gross_minor.'),
    );
  }
  return out;
}

List<RuleViolation> _returnTotals(Map<String, Object?> r) {
  final out = [
    ..._netPlusTax('total_minor', 'net_total_minor', 'tax_total_minor')(r),
  ];
  final refund = _i(r, 'refund_amount_minor');
  final total = _i(r, 'total_minor');
  if (refund != null && total != null && refund > total) {
    out.add(
      const RuleViolation(
        'refund_amount_minor',
        'Must not exceed total_minor.',
      ),
    );
  }
  if (refund != null && (refund > 0) != (r['refund_method_id'] != null)) {
    out.add(
      const RuleViolation(
        'refund_method_id',
        'Set exactly when refund_amount_minor is above 0.',
      ),
    );
  }
  return out;
}

List<RuleViolation> _payment(Map<String, Object?> r) {
  final out = <RuleViolation>[];
  final type = r['party_type'];
  if (type == 'customer' &&
      (r['customer_id'] == null || r['supplier_id'] != null)) {
    out.add(
      const RuleViolation(
        'customer_id',
        'A customer payment needs customer_id and no supplier_id.',
      ),
    );
  }
  if (type == 'supplier' &&
      (r['supplier_id'] == null || r['customer_id'] != null)) {
    out.add(
      const RuleViolation(
        'supplier_id',
        'A supplier payment needs supplier_id and no customer_id.',
      ),
    );
  }
  if ((r['kind'] == 'refund') != (r['refund_of_payment_id'] != null)) {
    out.add(
      const RuleViolation('refund_of_payment_id', 'Set exactly for refunds.'),
    );
  }
  return out;
}
