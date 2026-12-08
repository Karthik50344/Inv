import 'package:inventrix/features/customers/domain/entities/customer.dart';
import 'package:inventrix/features/customers/domain/repositories/customer_repository.dart';
import 'package:inventrix/features/payments/domain/usecases/get_open_invoices.dart';
import 'package:inventrix/features/sales/domain/entities/sales_invoice.dart';
import 'package:inventrix/features/sales/domain/services/invoice_layout.dart';
import 'package:inventrix/shared/domain/enums/document_status.dart';
import 'package:inventrix/shared/domain/enums/invoice_kind.dart';

/// Looks up the customer details and the payment position that are printed
/// on an invoice but are not stored on it. Both are optional and read-only:
/// when a lookup fails or is not available the invoice simply prints
/// without that block.
final class InvoiceExtras {
  /// Creates the lookup.
  const InvoiceExtras({
    CustomerRepository? customers,
    GetOpenInvoices? settlements,
  }) : _customers = customers,
       _settlements = settlements;

  final CustomerRepository? _customers;
  final GetOpenInvoices? _settlements;

  /// Address, phone and tax id of the invoice's customer (never for the
  /// built-in walk-in customer).
  Future<InvoiceCustomerInfo?> customerOf(SalesInvoice invoice) async {
    final id = invoice.customerId;
    final repo = _customers;
    if (repo == null || id == null || id == Customer.walkInId) {
      return null;
    }
    final c = (await repo.getById(id)).valueOrNull;
    if (c == null) {
      return null;
    }
    final place = [
      if (c.city != null) c.city!,
      if (c.state != null) c.state!,
      if (c.postalCode != null) c.postalCode!,
    ].join(' ');
    return InvoiceCustomerInfo(
      addressLines: [
        if (c.address != null) ...c.address!.split('\n'),
        if (place.isNotEmpty) place,
      ],
      phone: c.phone,
      taxId: c.taxId,
    );
  }

  /// Paid, outstanding and status of a posted invoice.
  Future<InvoicePaymentInfo?> paymentOf(SalesInvoice invoice) async {
    final settlements = _settlements;
    if (settlements == null || invoice.status != DocumentStatus.posted) {
      return null;
    }
    final view = (await settlements.settlementOf(
      InvoiceKind.sales,
      invoice.id,
    )).valueOrNull;
    if (view == null) {
      return null;
    }
    return InvoicePaymentInfo(
      paid: view.invoice.cashHeld,
      outstanding: view.invoice.outstanding,
      statusLabel: view.status?.label,
    );
  }
}
