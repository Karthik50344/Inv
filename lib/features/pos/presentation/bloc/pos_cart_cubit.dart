import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/features/customers/domain/entities/customer.dart';
import 'package:inventrix/features/customers/domain/repositories/customer_repository.dart';
import 'package:inventrix/features/customers/domain/usecases/ensure_walk_in_customer.dart';
import 'package:inventrix/features/pos/domain/entities/pos_saved_receipt.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';
import 'package:inventrix/features/pos/domain/repositories/pos_receipt_repository.dart';
import 'package:inventrix/features/pos/domain/repositories/pos_settings_repository.dart';
import 'package:inventrix/features/pos/domain/services/scan_code_resolver.dart';
import 'package:inventrix/features/pos/domain/services/scan_gate.dart';
import 'package:inventrix/features/pos/domain/usecases/lookup_scanned_product.dart';
import 'package:inventrix/features/products/domain/entities/product.dart';
import 'package:inventrix/features/products/domain/entities/product_filter.dart';
import 'package:inventrix/features/products/domain/repositories/product_repository.dart';
import 'package:inventrix/features/products/domain/usecases/assign_product_barcode.dart';
import 'package:inventrix/features/sales/domain/entities/sales_input.dart';
import 'package:inventrix/features/sales/domain/entities/sales_invoice.dart';
import 'package:inventrix/features/sales/domain/entities/sales_line.dart';
import 'package:inventrix/features/sales/domain/entities/sales_totals.dart';
import 'package:inventrix/features/sales/domain/services/invoice_tax_summary.dart';
import 'package:inventrix/features/sales/domain/services/sales_line_builder.dart';
import 'package:inventrix/features/sales/domain/services/sales_stock_check.dart';
import 'package:inventrix/features/settings/domain/repositories/numbering_repository.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';
import 'package:inventrix/shared/domain/services/document_kind.dart';
import 'package:inventrix/shared/domain/enums/document_status.dart';
import 'package:inventrix/shared/domain/value_objects/currency_config.dart';
import 'package:inventrix/shared/domain/value_objects/discount.dart';
import 'package:inventrix/shared/domain/value_objects/quantity.dart';
import 'package:inventrix/shared/presentation/view_status.dart';

/// One product in the cart. There is at most one line per product; scanning
/// the same product again raises its quantity.
final class PosCartLine extends Equatable {
  /// Creates a line.
  const PosCartLine({required this.input, required this.product, this.preview});

  /// What is sent to the sales workflow.
  final SalesLineInput input;

  /// The product, for names and codes on screen.
  final Product product;

  /// The calculated line (price, discount, tax, total).
  final SalesLine? preview;

  /// Key of the line.
  String get key => input.productId;

  @override
  List<Object?> get props => [input, product, preview];
}

/// What a scan or a tap led to, shown once as a message.
enum PosNoticeKind {
  /// A product was added or its quantity raised.
  added,

  /// Something the cashier should look at (unknown code, no stock, ...).
  problem,
}

/// A one-off message for the screen. [serial] makes two equal messages
/// distinct, so a repeated scan of an unknown code shows again.
final class PosNotice extends Equatable {
  /// Creates a notice.
  const PosNotice({
    required this.serial,
    required this.kind,
    required this.message,
    this.unknownCode,
  });

  /// Counts up with every notice.
  final int serial;

  /// Good or bad news.
  final PosNoticeKind kind;

  /// Text to show.
  final String message;

  /// Set when a code matched no product: the screen offers to assign it.
  final String? unknownCode;

  @override
  List<Object?> get props => [serial, kind, message, unknownCode];
}

/// State of the POS cart.
final class PosCartState extends Equatable {
  /// Creates a state.
  const PosCartState({
    this.status = ViewStatus.loading,
    this.error,
    this.currency,
    this.settings = const PosSettings(),
    this.lines = const [],
    this.totals,
    this.taxSummary,
    this.customers = const [],
    this.customerId,
    this.recent = const [],
    this.notice,
    this.query = '',
    this.results = const [],
    this.searching = false,
    this.scannerPaused = false,
    this.businessName = '',
    this.nextNumber,
  });

  /// Loading status of the screen.
  final ViewStatus status;

  /// Why loading failed.
  final String? error;

  /// Currency of the business.
  final CurrencyConfig? currency;

  /// Till settings.
  final PosSettings settings;

  /// The cart.
  final List<PosCartLine> lines;

  /// Totals of the cart.
  final SalesTotals? totals;

  /// Tax by component.
  final InvoiceTaxSummary? taxSummary;

  /// Registered customers to choose from.
  final List<Customer> customers;

  /// The chosen registered customer; `null` is a walk-in sale.
  final String? customerId;

  /// Products added recently, newest first.
  final List<Product> recent;

  /// The latest message.
  final PosNotice? notice;

  /// Text in the search box.
  final String query;

  /// Search matches.
  final List<Product> results;

  /// Whether a search is running.
  final bool searching;

  /// Whether the camera is paused.
  final bool scannerPaused;

  /// Name shown in the header.
  final String businessName;

  /// The receipt number the next sale will get (a preview; the number is
  /// only issued when the sale is posted).
  final String? nextNumber;

  /// Whether the cart is empty.
  bool get isEmpty => lines.isEmpty;

  /// Number of different products.
  int get lineCount => lines.length;

  /// Whether every line was calculated.
  bool get isCalculated => lines.every((l) => l.preview != null);

  /// Whether the sale can go to checkout.
  bool get canCheckout =>
      status == ViewStatus.loaded && !isEmpty && isCalculated && totals != null;

  /// The chosen customer, if registered.
  Customer? get customer {
    for (final c in customers) {
      if (c.id == customerId) {
        return c;
      }
    }
    return null;
  }

  /// State of the customer: decides intra- or inter-state tax.
  String? get customerState => customer?.state;

  /// Copy with changes.
  PosCartState copyWith({
    ViewStatus? status,
    String? error,
    CurrencyConfig? currency,
    PosSettings? settings,
    List<PosCartLine>? lines,
    SalesTotals? totals,
    InvoiceTaxSummary? taxSummary,
    bool clearTotals = false,
    List<Customer>? customers,
    String? customerId,
    bool clearCustomer = false,
    List<Product>? recent,
    PosNotice? notice,
    String? query,
    List<Product>? results,
    bool? searching,
    bool? scannerPaused,
    String? businessName,
    String? nextNumber,
  }) => PosCartState(
    status: status ?? this.status,
    error: error ?? this.error,
    currency: currency ?? this.currency,
    settings: settings ?? this.settings,
    lines: lines ?? this.lines,
    totals: clearTotals ? null : (totals ?? this.totals),
    taxSummary: clearTotals ? null : (taxSummary ?? this.taxSummary),
    customers: customers ?? this.customers,
    customerId: clearCustomer ? null : (customerId ?? this.customerId),
    recent: recent ?? this.recent,
    notice: notice ?? this.notice,
    query: query ?? this.query,
    results: results ?? this.results,
    searching: searching ?? this.searching,
    scannerPaused: scannerPaused ?? this.scannerPaused,
    businessName: businessName ?? this.businessName,
    nextNumber: nextNumber ?? this.nextNumber,
  );

  @override
  List<Object?> get props => [
    status,
    error,
    currency,
    settings,
    lines,
    totals,
    taxSummary,
    customers,
    customerId,
    recent,
    notice,
    query,
    results,
    searching,
    scannerPaused,
    businessName,
    nextNumber,
  ];
}

/// Runs the POS cart: scanning, searching, quantities and the live totals.
///
/// Prices, discounts, tax and stock checks come from the existing sales
/// services ([SalesLineBuilder], [SalesStockCheck]); this cubit only keeps
/// the cart. All changes run one after another (a queue), so a burst of
/// scans can never lose an update or add a product twice.
class PosCartCubit extends Cubit<PosCartState> {
  /// Creates the cubit.
  PosCartCubit({
    required LookupScannedProduct lookup,
    required AssignProductBarcode assignBarcode,
    required SalesLineBuilder builder,
    required SalesStockCheck stockCheck,
    required ProductRepository products,
    required CustomerRepository customers,
    required EnsureWalkInCustomer ensureWalkIn,
    required SettingsRepository settings,
    required NumberingRepository numbering,
    required PosSettingsRepository posSettings,
    required PosReceiptRepository drafts,
    required Clock clock,
  }) : _lookup = lookup,
       _assignBarcode = assignBarcode,
       _builder = builder,
       _stockCheck = stockCheck,
       _products = products,
       _customers = customers,
       _ensureWalkIn = ensureWalkIn,
       _settings = settings,
       _numbering = numbering,
       _posSettings = posSettings,
       _drafts = drafts,
       _clock = clock,
       super(const PosCartState());

  final LookupScannedProduct _lookup;
  final AssignProductBarcode _assignBarcode;
  final SalesLineBuilder _builder;
  final SalesStockCheck _stockCheck;
  final ProductRepository _products;
  final CustomerRepository _customers;
  final EnsureWalkInCustomer _ensureWalkIn;
  final SettingsRepository _settings;
  final NumberingRepository _numbering;
  final PosSettingsRepository _posSettings;
  final PosReceiptRepository _drafts;
  final Clock _clock;

  ScanGate _gate = ScanGate();
  Future<void> _tail = Future<void>.value();
  int _noticeSerial = 0;
  int _searchToken = 0;

  static const int _maxRecent = 8;
  static const int _maxResults = 30;

  /// Loads currency, settings and customers.
  Future<void> load() async {
    emit(state.copyWith(status: ViewStatus.loading));
    final walkIn = await _ensureWalkIn();
    final currency = await _settings.getCurrencyConfig();
    final pos = await _posSettings.load();
    final customers = await _customers.search();
    final profile = await _settings.getBusinessProfile();
    final numbering = await _numbering.load();
    final failure =
        walkIn.failureOrNull ??
        currency.failureOrNull ??
        pos.failureOrNull ??
        customers.failureOrNull;
    if (failure != null) {
      emit(
        state.copyWith(status: ViewStatus.failure, error: failure.userMessage),
      );
      return;
    }
    final settings = pos.valueOrNull!;
    _gate = _newGate(settings);
    emit(
      state.copyWith(
        status: ViewStatus.loaded,
        businessName: profile.valueOrNull?.name ?? '',
        nextNumber: numbering.valueOrNull?.preview(DocumentKind.salesInvoice),
        currency: currency.valueOrNull,
        settings: settings,
        customers: [
          for (final c in customers.valueOrNull!)
            if (!c.isWalkIn) c,
        ],
      ),
    );
    await _restoreSavedCart();
  }

  /// Puts back the bill that was in progress when the app was closed. Lines
  /// whose product is gone, archived or out of stock are dropped, and the
  /// cashier is told.
  Future<void> _restoreSavedCart() => _serial(() async {
    final draft = (await _drafts.loadCart()).valueOrNull;
    if (draft == null || draft.lines.isEmpty || state.currency == null) {
      return;
    }
    final known = state.customers.any((c) => c.id == draft.customerId);
    if (known) {
      emit(state.copyWith(customerId: draft.customerId));
    }
    var dropped = 0;
    for (final saved in draft.lines) {
      final product = (await _products.getById(saved.productId)).valueOrNull;
      if (product == null || product.isArchived) {
        dropped++;
        continue;
      }
      final input = SalesLineInput(
        productId: saved.productId,
        quantity: saved.quantity,
        unitPrice: state.settings.allowPriceEdit ? saved.unitPrice : '',
        discountKind: DiscountKind.values.firstWhere(
          (k) => k.name == saved.discountKind,
          orElse: () => DiscountKind.none,
        ),
        discountValue: state.settings.allowPriceEdit ? saved.discountValue : '',
      );
      final errors = await _apply(input, product);
      if (errors.isNotEmpty) {
        dropped++;
      }
    }
    _notice(
      PosNoticeKind.added,
      dropped == 0
          ? 'Bill in progress restored.'
          : 'Bill restored. $dropped item(s) could not be added again '
                '(removed, archived or out of stock).',
    );
  });

  void _persist() {
    final draft = PosCartDraft(
      customerId: state.customerId,
      lines: [
        for (final l in state.lines)
          (
            productId: l.input.productId,
            quantity: l.input.quantity,
            unitPrice: l.input.unitPrice,
            discountKind: l.input.discountKind.name,
            discountValue: l.input.discountValue,
          ),
      ],
    );
    unawaited(_drafts.saveCart(draft));
  }

  /// Applies changed POS settings (for example after the settings page).
  Future<void> reloadSettings() async {
    final pos = await _posSettings.load();
    final settings = pos.valueOrNull;
    if (settings != null && !isClosed) {
      _gate = _newGate(settings);
      emit(state.copyWith(settings: settings));
    }
  }

  ScanGate _newGate(PosSettings s) =>
      ScanGate(sameCodeCooldown: Duration(milliseconds: s.sameCodeCooldownMs));

  Future<T> _serial<T>(Future<T> Function() action) {
    final done = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        done.complete(await action());
      } on Object catch (error, stackTrace) {
        done.completeError(error, stackTrace);
      }
    });
    return done.future;
  }

  // ---------------------------------------------------------------- scan

  /// A code read by the camera. Repeated callbacks for the same physical
  /// scan are dropped (see [ScanGate]).
  Future<void> onScan(String raw, ScanFormat format) async {
    final code = raw.trim();
    if (code.isEmpty ||
        state.scannerPaused ||
        !_gate.accept(code, _clock.now())) {
      return;
    }
    await _handleCode(code, format);
  }

  /// A code typed by hand, or sent by a keyboard-style barcode scanner. An
  /// explicit entry is never swallowed by the duplicate guard.
  Future<void> submitCode(String raw) async {
    final code = raw.trim();
    if (code.isEmpty) {
      return;
    }
    _gate.reset();
    await _handleCode(code, ScanFormat.manual);
  }

  Future<void> _handleCode(String code, ScanFormat format) => _serial(() async {
    if (state.status != ViewStatus.loaded) {
      return;
    }
    final result = await _lookup(code, format: format);
    final failure = result.failureOrNull;
    if (failure != null) {
      _notice(PosNoticeKind.problem, failure.userMessage);
      return;
    }
    switch (result.valueOrNull!) {
      case ScanFound(:final product):
        await _add(product);
      case ScanNotFound(:final code):
        _notice(
          PosNoticeKind.problem,
          'No product found for "$code".',
          unknownCode: code,
        );
      case ScanNotAProductCode(:final problem):
        _notice(
          PosNoticeKind.problem,
          problem == ScanProblem.notAProductCode
              ? 'This code is not a product code.'
              : 'This code could not be read. Try again.',
        );
      case ScanProductArchived(:final product):
        _notice(
          PosNoticeKind.problem,
          '${product.name} is archived and cannot be sold.',
        );
      case ScanOutOfStock(:final product):
        _notice(PosNoticeKind.problem, '${product.name} is out of stock.');
    }
  });

  // ---------------------------------------------------------------- cart

  /// Adds one of [product] (from the search list or the recent chips).
  Future<void> addProduct(Product product) => _serial(() => _add(product));

  Future<void> _add(Product product) async {
    final index = _indexOf(product.id);
    final SalesLineInput input;
    if (index < 0) {
      input = SalesLineInput(productId: product.id, quantity: '1');
    } else {
      final current = Quantity.tryParse(state.lines[index].input.quantity);
      final next = (current ?? Quantity.zero) + Quantity.fromUnits(1);
      input = _withQuantity(state.lines[index].input, next.toDecimalString());
    }
    final errors = await _apply(
      input,
      product,
      index: index < 0 ? null : index,
    );
    if (errors.isNotEmpty) {
      _notice(PosNoticeKind.problem, _firstMessage(errors));
      return;
    }
    final recent = [
      product,
      for (final p in state.recent)
        if (p.id != product.id) p,
    ].take(_maxRecent).toList();
    emit(state.copyWith(recent: recent));
    final line = state.lines[_indexOf(product.id)];
    _notice(PosNoticeKind.added, '${product.name} × ${line.input.quantity}');
  }

  /// Raises the quantity of the line by one.
  Future<void> increment(String key) => _serial(() async {
    final index = _indexOf(key);
    if (index < 0) {
      return;
    }
    final line = state.lines[index];
    final current = Quantity.tryParse(line.input.quantity) ?? Quantity.zero;
    final errors = await _apply(
      _withQuantity(
        line.input,
        (current + Quantity.fromUnits(1)).toDecimalString(),
      ),
      line.product,
      index: index,
    );
    if (errors.isNotEmpty) {
      _notice(PosNoticeKind.problem, _firstMessage(errors));
    }
  });

  /// Lowers the quantity by one; a line at one or less is removed.
  Future<void> decrement(String key) => _serial(() async {
    final index = _indexOf(key);
    if (index < 0) {
      return;
    }
    final line = state.lines[index];
    final current = Quantity.tryParse(line.input.quantity) ?? Quantity.zero;
    final next = current - Quantity.fromUnits(1);
    if (!next.isPositive) {
      await _remove(key);
      return;
    }
    final errors = await _apply(
      _withQuantity(line.input, next.toDecimalString()),
      line.product,
      index: index,
    );
    if (errors.isNotEmpty) {
      _notice(PosNoticeKind.problem, _firstMessage(errors));
    }
  });

  /// Edits a line. Returns field errors (`quantity`, `unitPrice`,
  /// `discount`) or an empty map. The price and discount of a line are only
  /// changed when the POS settings allow it; the quantity always can be.
  Future<Map<String, String>> updateLine(
    String key, {
    required String quantity,
    String? unitPrice,
    DiscountKind? discountKind,
    String? discountValue,
  }) => _serial(() async {
    final index = _indexOf(key);
    if (index < 0) {
      return const {'product': 'This line no longer exists.'};
    }
    final line = state.lines[index];
    var input = _withQuantity(line.input, quantity.trim());
    final priceChanged =
        (unitPrice != null &&
            unitPrice.trim() != line.input.unitPrice.trim()) ||
        (discountKind != null && discountKind != line.input.discountKind) ||
        (discountValue != null &&
            discountValue.trim() != line.input.discountValue.trim());
    if (priceChanged) {
      if (!state.settings.allowPriceEdit) {
        return const {
          'unitPrice':
              'Price and discount changes are turned off in the POS settings.',
        };
      }
      input = SalesLineInput(
        productId: input.productId,
        quantity: input.quantity,
        unitPrice: (unitPrice ?? input.unitPrice).trim(),
        discountKind: discountKind ?? input.discountKind,
        discountValue: (discountValue ?? input.discountValue).trim(),
      );
    }
    return _apply(input, line.product, index: index);
  });

  /// Removes a line.
  Future<void> remove(String key) => _serial(() => _remove(key));

  Future<void> _remove(String key) async {
    final index = _indexOf(key);
    if (index < 0) {
      return;
    }
    final lines = [...state.lines]..removeAt(index);
    _emitLines(lines);
  }

  /// Empties the cart (the screen asks for confirmation first).
  Future<void> clear() => _serial(() async {
    _gate.reset();
    emit(
      state.copyWith(
        lines: const [],
        clearTotals: true,
        clearCustomer: true,
        query: '',
        results: const [],
      ),
    );
    _emitLines(const []);
  });

  /// Starts the next sale after a completed one.
  Future<void> startNewSale() async {
    await clear();
    final numbering = await _numbering.load();
    final next = numbering.valueOrNull?.preview(DocumentKind.salesInvoice);
    if (next != null && !isClosed) {
      emit(state.copyWith(nextNumber: next));
    }
  }

  /// Chooses a registered customer, or the walk-in customer with `null`.
  /// Tax is worked out again because it can depend on the customer's state.
  Future<void> setCustomer(String? id) => _serial(() async {
    emit(
      id == null
          ? state.copyWith(clearCustomer: true)
          : state.copyWith(customerId: id),
    );
    final currency = state.currency;
    if (currency == null) {
      return;
    }
    final lines = <PosCartLine>[];
    for (final line in state.lines) {
      final built = await _build(line.input, currency, lines.length);
      lines.add(
        PosCartLine(
          input: line.input,
          product: line.product,
          preview: built.valueOrNull,
        ),
      );
    }
    _emitLines(lines);
  });

  // -------------------------------------------------------------- search

  /// Searches products by name, SKU or barcode.
  Future<void> search(String query) async {
    final text = query.trim();
    final token = ++_searchToken;
    if (text.isEmpty) {
      emit(state.copyWith(query: '', results: const [], searching: false));
      return;
    }
    emit(state.copyWith(query: text, searching: true));
    final result = await _products.search(ProductFilter(query: text));
    if (token != _searchToken || isClosed) {
      return;
    }
    emit(
      state.copyWith(
        searching: false,
        results: result.valueOrNull?.take(_maxResults).toList() ?? const [],
      ),
    );
  }

  /// Products matching [query] for the "assign a barcode" picker. Does not
  /// touch the cart or the main search list.
  Future<List<Product>> findProducts(String query) async {
    final text = query.trim();
    if (text.isEmpty) {
      return const [];
    }
    final result = await _products.search(ProductFilter(query: text));
    return result.valueOrNull?.take(_maxResults).toList() ?? const [];
  }

  /// Gives product [productId] the barcode [code] (an unknown code that was
  /// just scanned) and puts the product in the cart. Returns an error
  /// message, or `null` when it worked. A barcode already used by another
  /// product is refused.
  Future<String?> assignBarcode(String productId, String code) async {
    final result = await _assignBarcode(productId, code);
    final failure = result.failureOrNull;
    if (failure != null) {
      return failure is ValidationFailure && failure.fieldErrors.isNotEmpty
          ? failure.fieldErrors.values.first
          : failure.userMessage;
    }
    final product = result.valueOrNull!;
    await addProduct(product);
    return null;
  }

  // --------------------------------------------------------------- misc

  /// Pauses or resumes taking scans (the camera itself is stopped by the
  /// screen).
  void setScannerPaused({required bool paused}) {
    if (state.scannerPaused != paused) {
      _gate.reset();
      emit(state.copyWith(scannerPaused: paused));
    }
  }

  /// Shows [message] as a problem (used by the screen for camera errors).
  void report(String message) => _notice(PosNoticeKind.problem, message);

  // ------------------------------------------------------------ internals

  int _indexOf(String key) => state.lines.indexWhere((l) => l.key == key);

  SalesLineInput _withQuantity(SalesLineInput input, String quantity) =>
      SalesLineInput(
        productId: input.productId,
        quantity: quantity,
        unitPrice: input.unitPrice,
        discountKind: input.discountKind,
        discountValue: input.discountValue,
      );

  Future<Result<SalesLine>> _build(
    SalesLineInput input,
    CurrencyConfig currency,
    int index,
  ) {
    final now = _clock.now();
    return _builder.build(
      input: input,
      lineNo: index + 1,
      lineId: 'preview-$index',
      currency: currency,
      date: DateTime.utc(now.year, now.month, now.day),
      customerState: state.customerState,
    );
  }

  /// Builds and stock-checks [input], then puts it in the cart. Returns
  /// field errors, or an empty map on success.
  Future<Map<String, String>> _apply(
    SalesLineInput input,
    Product product, {
    int? index,
  }) async {
    final currency = state.currency;
    if (currency == null) {
      return const {'product': 'The till is not ready.'};
    }
    final built = await _build(input, currency, index ?? state.lines.length);
    final failure = built.failureOrNull;
    if (failure != null) {
      return failure is ValidationFailure && failure.fieldErrors.isNotEmpty
          ? failure.fieldErrors
          : {'product': failure.userMessage};
    }
    final line = built.valueOrNull!;
    final shortages = await _stockCheck.findShortages([line]);
    final shortage = shortages.valueOrNull?[0];
    if (shortage != null) {
      return {'quantity': shortage};
    }
    final fresh = PosCartLine(input: input, product: product, preview: line);
    final lines = [...state.lines];
    if (index == null) {
      lines.add(fresh);
    } else {
      lines[index] = fresh;
    }
    _emitLines(lines);
    return const {};
  }

  void _emitLines(List<PosCartLine> lines) {
    final currency = state.currency;
    if (currency == null || isClosed) {
      return;
    }
    final previews = [
      for (final l in lines)
        if (l.preview != null) l.preview!,
    ];
    final totals = SalesTotals.fromLines(previews, zero: currency.zero());
    final now = _clock.now();
    final invoice = SalesInvoice(
      id: 'preview',
      customerName: state.customer?.name ?? Customer.walkInName,
      status: DocumentStatus.draft,
      invoiceDate: DateTime.utc(now.year, now.month, now.day),
      lines: previews,
      totals: totals,
      createdAt: now,
      updatedAt: now,
    );
    emit(
      state.copyWith(
        lines: List.unmodifiable(lines),
        totals: totals,
        taxSummary: InvoiceTaxSummary.fromInvoice(invoice),
      ),
    );
    _persist();
  }

  void _notice(PosNoticeKind kind, String message, {String? unknownCode}) {
    if (isClosed) {
      return;
    }
    emit(
      state.copyWith(
        notice: PosNotice(
          serial: ++_noticeSerial,
          kind: kind,
          message: message,
          unknownCode: unknownCode,
        ),
      ),
    );
  }

  String _firstMessage(Map<String, String> errors) =>
      errors['quantity'] ?? errors.values.first;

  /// The line's input as the sales workflow expects it, for checkout.
  List<SalesLineInput> get inputs => [for (final l in state.lines) l.input];
}
