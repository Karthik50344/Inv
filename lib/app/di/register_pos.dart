import 'package:get_it/get_it.dart';
import 'package:intl/intl.dart';
import 'package:inventrix/core/database/app_database.dart';
import 'package:inventrix/core/formatters/money_formatter.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/core/services/id_generator.dart';
import 'package:inventrix/core/services/transaction_runner.dart';
import 'package:inventrix/features/customers/domain/repositories/customer_repository.dart';
import 'package:inventrix/features/customers/domain/repositories/walk_in_credit_policy.dart';
import 'package:inventrix/features/customers/domain/usecases/ensure_walk_in_customer.dart';
import 'package:inventrix/features/inventory/domain/repositories/inventory_repository.dart';
import 'package:inventrix/features/payments/domain/repositories/payment_method_repository.dart';
import 'package:inventrix/features/pos/data/bluetooth_thermal_transport.dart';
import 'package:inventrix/features/pos/data/drift_pos_receipt_repository.dart';
import 'package:inventrix/features/pos/data/drift_pos_settings_repository.dart';
import 'package:inventrix/features/pos/data/pdf_receipt_renderer.dart';
import 'package:inventrix/features/pos/data/routing_thermal_transport.dart';
import 'package:inventrix/features/pos/data/system_print_gateway_impl.dart';
import 'package:inventrix/features/pos/data/tcp_thermal_transport.dart';
import 'package:inventrix/features/pos/domain/printing/receipt_printing.dart';
import 'package:inventrix/features/pos/domain/receipt/receipt_composer.dart';
import 'package:inventrix/features/pos/domain/repositories/pos_receipt_repository.dart';
import 'package:inventrix/features/pos/domain/repositories/pos_settings_repository.dart';
import 'package:inventrix/features/pos/domain/usecases/lookup_scanned_product.dart';
import 'package:inventrix/features/pos/domain/usecases/pos_receipt_service.dart';
import 'package:inventrix/features/pos/domain/usecases/post_pos_sale.dart';
import 'package:inventrix/features/pos/presentation/bloc/billing_mode_cubit.dart';
import 'package:inventrix/features/pos/presentation/bloc/pos_cart_cubit.dart';
import 'package:inventrix/features/pos/presentation/bloc/pos_checkout_cubit.dart';
import 'package:inventrix/features/pos/presentation/bloc/pos_reprint_cubit.dart';
import 'package:inventrix/features/pos/presentation/bloc/pos_settings_cubit.dart';
import 'package:inventrix/features/products/domain/repositories/product_repository.dart';
import 'package:inventrix/features/products/domain/usecases/assign_product_barcode.dart';
import 'package:inventrix/features/products/presentation/bloc/product_barcode_cubit.dart';
import 'package:inventrix/features/sales/domain/repositories/sales_repository.dart';
import 'package:inventrix/features/sales/domain/services/invoice_pdf.dart';
import 'package:inventrix/features/sales/domain/services/sales_line_builder.dart';
import 'package:inventrix/features/sales/domain/services/sales_stock_check.dart';
import 'package:inventrix/features/sales/domain/usecases/post_sale_with_payments.dart';
import 'package:inventrix/features/sales/domain/usecases/save_sales_draft.dart';
import 'package:inventrix/features/settings/domain/repositories/numbering_repository.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';
import 'package:inventrix/shared/domain/audit/audit_log_repository.dart';

/// Registers the POS billing feature. It adds no tables: settings live in
/// `app_settings`, sales go through the existing sales use cases.
void registerPos(GetIt g) {
  final thermal = BluetoothThermalTransport();
  g
    ..registerLazySingleton<PosSettingsRepository>(
      () => DriftPosSettingsRepository(g<AppDatabase>()),
    )
    ..registerLazySingleton<PosReceiptRepository>(
      () => DriftPosReceiptRepository(g<AppDatabase>()),
    )
    ..registerLazySingleton<BluetoothPrinterScanner>(() => thermal)
    ..registerLazySingleton<ThermalTransport>(
      () => RoutingThermalTransport(
        bluetooth: thermal,
        network: TcpThermalTransport(),
      ),
    )
    ..registerLazySingleton<ReceiptPdfRenderer>(PdfReceiptRenderer.new)
    ..registerLazySingleton<SystemPrintGateway>(SystemPrintGatewayImpl.new)
    ..registerLazySingleton(
      () => ReceiptComposer(
        formatMoney: (money) =>
            const MoneyFormatter().format(money, withSymbol: false),
        formatDateTime: (when) =>
            DateFormat('dd MMM yyyy HH:mm').format(when.toLocal()),
      ),
    )
    ..registerLazySingleton(
      () => PosReceiptService(
        settings: g<SettingsRepository>(),
        posSettings: g<PosSettingsRepository>(),
        composer: g<ReceiptComposer>(),
        pdf: g<ReceiptPdfRenderer>(),
        sharer: g<InvoiceFileSharer>(),
        thermal: g<ThermalTransport>(),
        system: g<SystemPrintGateway>(),
        sales: g<SalesRepository>(),
        store: g<PosReceiptRepository>(),
        clock: g<Clock>(),
      ),
    )
    ..registerLazySingleton(
      () => LookupScannedProduct(
        products: g<ProductRepository>(),
        inventory: g<InventoryRepository>(),
      ),
    )
    ..registerLazySingleton(
      () => AssignProductBarcode(
        products: g<ProductRepository>(),
        audit: g<AuditLogRepository>(),
        transactions: g<TransactionRunner>(),
        ids: g<IdGenerator>(),
        clock: g<Clock>(),
      ),
    )
    ..registerLazySingleton(
      () => PostPosSale(
        saveDraft: g<SaveSalesDraft>(),
        post: g<PostSaleWithPayments>(),
        transactions: g<TransactionRunner>(),
        clock: g<Clock>(),
      ),
    )
    ..registerFactory(
      () => PosCartCubit(
        lookup: g<LookupScannedProduct>(),
        assignBarcode: g<AssignProductBarcode>(),
        builder: g<SalesLineBuilder>(),
        stockCheck: g<SalesStockCheck>(),
        products: g<ProductRepository>(),
        customers: g<CustomerRepository>(),
        ensureWalkIn: g<EnsureWalkInCustomer>(),
        settings: g<SettingsRepository>(),
        numbering: g<NumberingRepository>(),
        posSettings: g<PosSettingsRepository>(),
        drafts: g<PosReceiptRepository>(),
        clock: g<Clock>(),
      ),
    )
    ..registerFactory(
      () => PosCheckoutCubit(
        post: g<PostPosSale>(),
        methods: g<PaymentMethodRepository>(),
        walkInPolicy: g<WalkInCreditPolicy>(),
        settings: g<SettingsRepository>(),
        posSettings: g<PosSettingsRepository>(),
        receipts: g<PosReceiptService>(),
      ),
    )
    ..registerFactory(
      () => PosSettingsCubit(
        repository: g<PosSettingsRepository>(),
        receipts: g<PosReceiptService>(),
        scanner: g<BluetoothPrinterScanner>(),
      ),
    )
    ..registerFactory(() => ProductBarcodeCubit(g<AssignProductBarcode>()))
    ..registerFactory(() => PosReprintCubit(g<PosReceiptService>()))
    ..registerFactory(() => BillingModeCubit(g<PosSettingsRepository>()));
}
