import 'package:equatable/equatable.dart';

/// Paper widths of common thermal receipt printers.
enum ReceiptWidth {
  /// 58 mm paper (about 48 mm printable): 32 characters per line.
  mm58(paperMm: 58, columns: 32, label: '58 mm'),

  /// 80 mm paper (about 72 mm printable): 48 characters per line.
  mm80(paperMm: 80, columns: 48, label: '80 mm');

  const ReceiptWidth({
    required this.paperMm,
    required this.columns,
    required this.label,
  });

  /// Paper width in millimetres.
  final int paperMm;

  /// Characters per line in the printer's standard font.
  final int columns;

  /// Text for menus.
  final String label;

  /// The width stored as [name]; [fallback] when unknown.
  static ReceiptWidth parse(String? name, {ReceiptWidth? fallback}) {
    for (final value in values) {
      if (value.name == name) {
        return value;
      }
    }
    return fallback ?? ReceiptWidth.mm80;
  }
}

/// Which billing screen is offered first.
enum BillingMode {
  /// The detailed sales invoice (the existing New Sale form).
  detailed('Detailed invoice'),

  /// The fast POS screen.
  pos('POS billing');

  const BillingMode(this.label);

  /// Text for menus.
  final String label;

  /// The mode stored as [name]; [detailed] when unknown.
  static BillingMode parse(String? name) {
    for (final value in values) {
      if (value.name == name) {
        return value;
      }
    }
    return BillingMode.detailed;
  }
}

/// How receipts reach paper.
enum PrinterKind {
  /// Nothing is set up. Printing says so instead of pretending.
  none('Not set up'),

  /// A thermal printer paired over Bluetooth (ESC/POS).
  bluetooth('Bluetooth thermal printer'),

  /// A thermal printer on the network (ESC/POS over TCP, port 9100).
  network('Network thermal printer'),

  /// Any printer the operating system knows (USB, Wi-Fi, AirPrint, ...)
  /// through its own print dialog.
  system('System print dialog');

  const PrinterKind(this.label);

  /// Text for menus.
  final String label;

  /// The kind stored as [name]; [none] when unknown.
  static PrinterKind parse(String? name) {
    for (final value in values) {
      if (value.name == name) {
        return value;
      }
    }
    return PrinterKind.none;
  }
}

/// The printer chosen for receipts.
final class PrinterConfig extends Equatable {
  /// Creates a configuration.
  const PrinterConfig({
    this.kind = PrinterKind.none,
    this.address = '',
    this.port = defaultPort,
    this.name = '',
  });

  /// Port most network receipt printers listen on.
  static const int defaultPort = 9100;

  /// Nothing configured.
  static const PrinterConfig none = PrinterConfig();

  /// How the printer is reached.
  final PrinterKind kind;

  /// Bluetooth address (`AA:BB:CC:DD:EE:FF`) or host name / IP address.
  final String address;

  /// TCP port of a network printer.
  final int port;

  /// Name shown to the user.
  final String name;

  /// Whether a printer that can be written to directly is set up
  /// (Bluetooth or network, with an address).
  bool get isDirect =>
      (kind == PrinterKind.bluetooth || kind == PrinterKind.network) &&
      address.trim().isNotEmpty;

  /// Whether printing can start at all.
  bool get isConfigured => kind == PrinterKind.system || isDirect;

  /// Text for lists: the name, else the address.
  String get displayName {
    if (name.trim().isNotEmpty) {
      return name.trim();
    }
    return address.trim().isEmpty ? kind.label : address.trim();
  }

  /// Copy with changes.
  PrinterConfig copyWith({
    PrinterKind? kind,
    String? address,
    int? port,
    String? name,
  }) => PrinterConfig(
    kind: kind ?? this.kind,
    address: address ?? this.address,
    port: port ?? this.port,
    name: name ?? this.name,
  );

  @override
  List<Object?> get props => [kind, address, port, name];
}

/// Settings of the POS billing mode. They only change how the till behaves
/// and how receipts look; nothing here is financial data.
final class PosSettings extends Equatable {
  /// Creates settings; the defaults match a fresh install.
  const PosSettings({
    this.receiptWidth = ReceiptWidth.mm80,
    this.billingMode = BillingMode.detailed,
    this.receiptFooter = defaultFooter,
    this.showBusinessAddress = true,
    this.showBusinessPhone = true,
    this.showTaxId = true,
    this.cashierName = '',
    this.autoStartCamera = true,
    this.sameCodeCooldownMs = defaultCooldownMs,
    this.scanFeedback = true,
    this.allowPriceEdit = true,
    this.autoPrint = false,
    this.cutPaper = true,
    this.printer = PrinterConfig.none,
  });

  /// Footer printed on new installs.
  static const String defaultFooter = 'Thank you! Visit again.';

  /// Longest receipt footer.
  static const int maxFooterLength = 120;

  /// Longest cashier name.
  static const int maxCashierLength = 32;

  /// How long (ms) the same code is ignored after it was accepted.
  static const int defaultCooldownMs = 1500;

  /// Choices offered for [sameCodeCooldownMs].
  static const List<int> cooldownChoices = [800, 1500, 2500, 4000];

  /// Paper width used for receipts.
  final ReceiptWidth receiptWidth;

  /// Which billing screen is offered first.
  final BillingMode billingMode;

  /// Closing line of the receipt (may be empty).
  final String receiptFooter;

  /// Whether the business address is printed.
  final bool showBusinessAddress;

  /// Whether the business phone number is printed.
  final bool showBusinessPhone;

  /// Whether the tax id (GSTIN) is printed.
  final bool showTaxId;

  /// Name printed as the cashier (the app has no sign-in); empty prints none.
  final String cashierName;

  /// Whether the camera starts as soon as the POS screen opens.
  final bool autoStartCamera;

  /// How long the same code is ignored after it was added to the cart.
  final int sameCodeCooldownMs;

  /// Whether a successful scan gives a short vibration and click.
  final bool scanFeedback;

  /// Whether the unit price and the discount of a cart line may be edited
  /// at the till.
  final bool allowPriceEdit;

  /// Whether the receipt is sent to a direct printer right after a sale.
  final bool autoPrint;

  /// Whether thermal printers cut the paper after each receipt.
  final bool cutPaper;

  /// The receipt printer.
  final PrinterConfig printer;

  /// Copy with changes.
  PosSettings copyWith({
    ReceiptWidth? receiptWidth,
    BillingMode? billingMode,
    String? receiptFooter,
    bool? showBusinessAddress,
    bool? showBusinessPhone,
    bool? showTaxId,
    String? cashierName,
    bool? autoStartCamera,
    int? sameCodeCooldownMs,
    bool? scanFeedback,
    bool? allowPriceEdit,
    bool? autoPrint,
    bool? cutPaper,
    PrinterConfig? printer,
  }) => PosSettings(
    receiptWidth: receiptWidth ?? this.receiptWidth,
    billingMode: billingMode ?? this.billingMode,
    receiptFooter: receiptFooter ?? this.receiptFooter,
    showBusinessAddress: showBusinessAddress ?? this.showBusinessAddress,
    showBusinessPhone: showBusinessPhone ?? this.showBusinessPhone,
    showTaxId: showTaxId ?? this.showTaxId,
    cashierName: cashierName ?? this.cashierName,
    autoStartCamera: autoStartCamera ?? this.autoStartCamera,
    sameCodeCooldownMs: sameCodeCooldownMs ?? this.sameCodeCooldownMs,
    scanFeedback: scanFeedback ?? this.scanFeedback,
    allowPriceEdit: allowPriceEdit ?? this.allowPriceEdit,
    autoPrint: autoPrint ?? this.autoPrint,
    cutPaper: cutPaper ?? this.cutPaper,
    printer: printer ?? this.printer,
  );

  @override
  List<Object?> get props => [
    receiptWidth,
    billingMode,
    receiptFooter,
    showBusinessAddress,
    showBusinessPhone,
    showTaxId,
    cashierName,
    autoStartCamera,
    sameCodeCooldownMs,
    scanFeedback,
    allowPriceEdit,
    autoPrint,
    cutPaper,
    printer,
  ];
}

/// Keys of the `app_settings` table used by the POS settings. Stored on
/// users' devices and in backups: never rename them.
abstract final class PosSettingKeys {
  /// `mm58` or `mm80`.
  static const String receiptWidth = 'pos_receipt_width';

  /// `detailed` or `pos`.
  static const String billingMode = 'pos_billing_mode';

  /// Receipt footer text.
  static const String receiptFooter = 'pos_receipt_footer';

  /// `true`/`false`.
  static const String showAddress = 'pos_show_address';

  /// `true`/`false`.
  static const String showPhone = 'pos_show_phone';

  /// `true`/`false`.
  static const String showTaxId = 'pos_show_tax_id';

  /// Cashier name.
  static const String cashierName = 'pos_cashier_name';

  /// `true`/`false`.
  static const String autoStartCamera = 'pos_auto_start_camera';

  /// Milliseconds.
  static const String cooldownMs = 'pos_scan_cooldown_ms';

  /// `true`/`false`.
  static const String scanFeedback = 'pos_scan_feedback';

  /// `true`/`false`.
  static const String allowPriceEdit = 'pos_allow_price_edit';

  /// `true`/`false`.
  static const String autoPrint = 'pos_auto_print';

  /// `true`/`false`.
  static const String cutPaper = 'pos_cut_paper';

  /// A `PrinterKind` name.
  static const String printerKind = 'pos_printer_kind';

  /// Bluetooth address or host.
  static const String printerAddress = 'pos_printer_address';

  /// TCP port.
  static const String printerPort = 'pos_printer_port';

  /// Printer display name.
  static const String printerName = 'pos_printer_name';

  /// Every key, for reading them in one query.
  static const List<String> all = [
    receiptWidth,
    billingMode,
    receiptFooter,
    showAddress,
    showPhone,
    showTaxId,
    cashierName,
    autoStartCamera,
    cooldownMs,
    scanFeedback,
    allowPriceEdit,
    autoPrint,
    cutPaper,
    printerKind,
    printerAddress,
    printerPort,
    printerName,
  ];
}
