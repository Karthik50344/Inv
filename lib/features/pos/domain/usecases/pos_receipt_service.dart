import 'dart:typed_data';

import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/features/pos/domain/entities/pos_saved_receipt.dart';
import 'package:inventrix/features/pos/domain/entities/pos_settings.dart';
import 'package:inventrix/features/pos/domain/printing/receipt_printing.dart';
import 'package:inventrix/features/pos/domain/receipt/escpos_encoder.dart';
import 'package:inventrix/features/pos/domain/receipt/pos_sale_receipt.dart';
import 'package:inventrix/features/pos/domain/receipt/receipt_composer.dart';
import 'package:inventrix/features/pos/domain/receipt/receipt_document.dart';
import 'package:inventrix/features/pos/domain/repositories/pos_receipt_repository.dart';
import 'package:inventrix/features/pos/domain/repositories/pos_settings_repository.dart';
import 'package:inventrix/features/sales/domain/repositories/sales_repository.dart';
import 'package:inventrix/features/sales/domain/services/invoice_pdf.dart';
import 'package:inventrix/features/settings/domain/entities/business_profile.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/shared/domain/value_objects/money.dart';

/// Prints, shares and previews POS receipts.
///
/// **Printing is separate from the sale.** Everything here works on the
/// already posted invoice and returns a [Result]; a printer that is missing,
/// off, out of range or cancelled produces a failure with a clear message
/// and never touches the sale, its stock or its payments. Nothing reports a
/// receipt printed unless the printer (or the system print dialog) accepted
/// it.
final class PosReceiptService {
  /// Creates the service.
  const PosReceiptService({
    required SettingsRepository settings,
    required PosSettingsRepository posSettings,
    required ReceiptComposer composer,
    required ReceiptPdfRenderer pdf,
    required InvoiceFileSharer sharer,
    required ThermalTransport thermal,
    required SystemPrintGateway system,
    required SalesRepository sales,
    required PosReceiptRepository store,
    required Clock clock,
    EscPosEncoder encoder = const EscPosEncoder(),
  }) : _settings = settings,
       _posSettings = posSettings,
       _composer = composer,
       _pdf = pdf,
       _sharer = sharer,
       _thermal = thermal,
       _system = system,
       _sales = sales,
       _store = store,
       _clock = clock,
       _encoder = encoder;

  final SettingsRepository _settings;
  final PosSettingsRepository _posSettings;
  final ReceiptComposer _composer;
  final ReceiptPdfRenderer _pdf;
  final InvoiceFileSharer _sharer;
  final ThermalTransport _thermal;
  final SystemPrintGateway _system;
  final SalesRepository _sales;
  final PosReceiptRepository _store;
  final Clock _clock;
  final EscPosEncoder _encoder;

  /// Remembers the counter details of a completed sale so its receipt can be
  /// printed again later. Best effort: a failure is ignored, the sale is
  /// already saved.
  Future<void> remember(PosSaleReceipt sale) async {
    await _store.save(
      PosReceiptExtras.of(
        sale,
        savedAtMs: _clock.now().toUtc().millisecondsSinceEpoch,
      ),
    );
    // The bill is paid: the saved unpaid cart must not come back after a
    // restart and be billed a second time.
    await _store.saveCart(const PosCartDraft());
  }

  /// The newest remembered sales, newest first.
  Future<Result<List<PosReceiptExtras>>> recent() => _store.recent();

  /// The receipt of an earlier POS sale, with its payment lines, cash
  /// received and change when they were remembered.
  Future<Result<PosSaleReceipt>> load(String invoiceId) async {
    final invoice = await _sales.getById(invoiceId);
    final posted = invoice.valueOrNull;
    if (posted == null) {
      return Result.failure(invoice.failureOrNull!);
    }
    final extras = (await _store.find(invoiceId)).valueOrNull;
    final total = posted.totals.total;
    Money minor(int value) => Money.fromMinor(
      value,
      currencyCode: total.currencyCode,
      decimalPlaces: total.decimalPlaces,
    );
    return Result.success(
      PosSaleReceipt(
        invoice: posted,
        payments: extras?.paymentsIn(total) ?? const [],
        tendered: minor(extras?.tenderedMinor ?? 0),
        change: minor(extras?.changeMinor ?? 0),
        balanceDue: minor(extras?.balanceMinor ?? 0),
      ),
    );
  }

  /// The receipt laid out with the current settings (for the preview).
  Future<Result<ReceiptDocument>> compose(PosSaleReceipt sale) async {
    final loaded = await _load();
    if (loaded.isFailure) {
      return Result.failure(loaded.failureOrNull!);
    }
    final (business, pos) = loaded.valueOrNull!;
    return Result.success(
      _composer.compose(sale, business: business, settings: pos),
    );
  }

  /// Sends the receipt to the configured printer.
  Future<Result<void>> print(PosSaleReceipt sale) async {
    final loaded = await _load();
    if (loaded.isFailure) {
      return Result.failure(loaded.failureOrNull!);
    }
    final (business, pos) = loaded.valueOrNull!;
    final document = _composer.compose(sale, business: business, settings: pos);
    return _send(document, pos);
  }

  /// Prints a short test page on the configured printer.
  Future<Result<void>> testPrint() async {
    final pos = await _posSettings.load();
    final settings = pos.valueOrNull;
    if (settings == null) {
      return Result.failure(pos.failureOrNull!);
    }
    final document = _composer.testPage(
      width: settings.receiptWidth,
      printerName: settings.printer.displayName,
      now: DateTime.now(),
    );
    return _send(document, settings);
  }

  /// Shares the receipt as a PDF (the fallback when no printer is set up).
  Future<Result<void>> share(PosSaleReceipt sale) async {
    final loaded = await _load();
    if (loaded.isFailure) {
      return Result.failure(loaded.failureOrNull!);
    }
    final (business, pos) = loaded.valueOrNull!;
    final document = _composer.compose(sale, business: business, settings: pos);
    final bytes = await _pdf.render(document);
    final pdf = bytes.valueOrNull;
    if (pdf == null) {
      return Result.failure(bytes.failureOrNull!);
    }
    return _sharer.share(
      bytes: pdf,
      fileName: 'receipt-${_fileSafe(document.title)}.pdf',
      subject: 'Receipt ${document.title}',
    );
  }

  Future<Result<(BusinessProfile, PosSettings)>> _load() async {
    final profile = await _settings.getBusinessProfile();
    final business = profile.valueOrNull;
    if (business == null) {
      return Result.failure(profile.failureOrNull!);
    }
    final pos = await _posSettings.load();
    final settings = pos.valueOrNull;
    if (settings == null) {
      return Result.failure(pos.failureOrNull!);
    }
    return Result.success((business, settings));
  }

  Future<Result<void>> _send(ReceiptDocument document, PosSettings pos) async {
    final printer = pos.printer;
    switch (printer.kind) {
      case PrinterKind.none:
        return const Result.failure(
          ValidationFailure(
            'No receipt printer is set up. Choose one in the POS settings, '
            'or share the receipt as a PDF.',
          ),
        );
      case PrinterKind.system:
        final rendered = await _pdf.render(document);
        final pdf = rendered.valueOrNull;
        if (pdf == null) {
          return Result.failure(rendered.failureOrNull!);
        }
        return _system.printPdf(
          pdf,
          jobName: 'Receipt ${document.title}',
          widthMm: document.width.paperMm,
        );
      case PrinterKind.bluetooth:
      case PrinterKind.network:
        if (!printer.isDirect) {
          return const Result.failure(
            ValidationFailure(
              'The receipt printer has no address. Choose it again in the '
              'POS settings.',
            ),
          );
        }
        final bytes = _encoder.encode(document, cut: pos.cutPaper);
        return _writeWithReconnect(printer, bytes);
    }
  }

  /// Connects, writes and, if that fails, reconnects and writes once more
  /// (a Bluetooth link that dropped since the last receipt is the usual
  /// cause).
  Future<Result<void>> _writeWithReconnect(
    PrinterConfig printer,
    Uint8List bytes,
  ) async {
    Failure? last;
    for (var attempt = 0; attempt < 2; attempt++) {
      if (attempt > 0) {
        await _thermal.disconnect();
      }
      final connected = await _thermal.connect(printer);
      if (connected.isFailure) {
        last = connected.failureOrNull;
        continue;
      }
      // A printer that reports "out of paper" or "cover open" will not get
      // better by reconnecting: say so at once.
      final ready = await _thermal.checkReady();
      if (ready.isFailure) {
        await _thermal.disconnect();
        return ready;
      }
      final written = await _thermal.write(bytes);
      if (written.isSuccess) {
        return written;
      }
      last = written.failureOrNull;
    }
    await _thermal.disconnect();
    return Result.failure(
      last ?? const ValidationFailure('Could not reach the receipt printer.'),
    );
  }

  String _fileSafe(String value) =>
      value.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
}
