import 'dart:convert';

import 'package:equatable/equatable.dart';

/// What kind of code the scanner (or the keyboard) produced.
enum ScanFormat {
  /// A QR code.
  qr,

  /// EAN-13.
  ean13,

  /// EAN-8.
  ean8,

  /// UPC-A.
  upcA,

  /// UPC-E.
  upcE,

  /// Code 128.
  code128,

  /// Any other one-dimensional barcode.
  otherBarcode,

  /// Typed or pasted by the user.
  manual,
}

/// Why a scan cannot be a product code at all.
enum ScanProblem {
  /// Nothing was read.
  empty,

  /// Longer than any barcode or SKU can be.
  tooLong,

  /// Contains control characters or other binary content.
  unreadable,

  /// A QR code (or text) that holds no product code: for example a web
  /// address, a phone number or a payment code.
  notAProductCode,
}

/// The ways a scanned [raw] value may be stored in the product data, best
/// reading first.
final class ScanCandidates extends Equatable {
  /// Creates the result.
  const ScanCandidates({
    required this.raw,
    this.codes = const [],
    this.problem,
  });

  /// The value as read, trimmed.
  final String raw;

  /// Barcodes / SKUs to look for, most exact first. Empty when [problem]
  /// is set.
  final List<String> codes;

  /// Why nothing can be looked up, if so.
  final ScanProblem? problem;

  @override
  List<Object?> get props => [raw, codes, problem];
}

/// Turns what a scanner read into the codes to look up in the products.
///
/// Scanned text is **untrusted input**: it is never executed, opened or
/// stored, only compared with barcodes and SKUs. A QR code does not have to
/// hold a product code, so structured payloads are read defensively:
///
/// * plain text is tried as it is;
/// * JSON objects (`{"sku": "P-000001"}`) and web addresses with a query
///   (`https://shop.example/p?sku=P-000001`) are searched for the keys
///   `barcode`, `sku`, `code`, `ean`, `gtin`, `upc` and `bc`;
/// * `inventrix://product/<code>` and `sku:<code>` / `barcode:<code>` forms
///   are understood;
/// * anything else becomes [ScanProblem.notAProductCode].
///
/// Numeric barcodes also get their equivalent spellings: a UPC-A read as
/// EAN-13 (leading zero), a UPC-E expanded to UPC-A and GTIN-14 with a
/// leading zero.
abstract final class ScanCodeResolver {
  /// Longest barcode or SKU that is looked up.
  static const int maxCodeLength = 64;

  /// Longest QR payload that is inspected.
  static const int maxQrLength = 512;

  static const List<String> _keys = [
    'barcode',
    'sku',
    'code',
    'ean',
    'gtin',
    'upc',
    'bc',
  ];

  static final RegExp _digits = RegExp(r'^\d+$');
  static final RegExp _control = RegExp(
    r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]',
  );
  static final RegExp _plausible = RegExp(r'^[A-Za-z0-9._/\-]+$');
  static final RegExp _prefixed = RegExp(
    r'^(sku|barcode|code|ean|gtin|upc)\s*[:=]\s*(\S+)$',
    caseSensitive: false,
  );

  /// Resolves [raw] read as [format].
  static ScanCandidates resolve(
    String raw, {
    ScanFormat format = ScanFormat.manual,
  }) {
    final text = raw.trim();
    if (text.isEmpty) {
      return ScanCandidates(raw: text, problem: ScanProblem.empty);
    }
    if (_control.hasMatch(text)) {
      return ScanCandidates(raw: text, problem: ScanProblem.unreadable);
    }
    final isQr = format == ScanFormat.qr;
    final limit = isQr ? maxQrLength : maxCodeLength;
    if (text.length > limit) {
      return ScanCandidates(raw: text, problem: ScanProblem.tooLong);
    }

    final codes = <String>[];
    void add(String? value) {
      final code = value?.trim();
      if (code == null ||
          code.isEmpty ||
          code.length > maxCodeLength ||
          !_plausible.hasMatch(code) ||
          codes.contains(code)) {
        return;
      }
      codes.add(code);
    }

    if (isQr) {
      _structured(text).forEach(add);
    }
    add(text);
    for (final code in List<String>.of(codes)) {
      _numericVariants(code).forEach(add);
    }

    if (codes.isEmpty) {
      return ScanCandidates(raw: text, problem: ScanProblem.notAProductCode);
    }
    return ScanCandidates(raw: text, codes: List.unmodifiable(codes));
  }

  static Iterable<String> _structured(String text) sync* {
    final prefixed = _prefixed.firstMatch(text);
    if (prefixed != null) {
      yield prefixed.group(2)!;
    }
    if (text.startsWith('{')) {
      try {
        final decoded = jsonDecode(text);
        if (decoded is Map<String, dynamic>) {
          final lower = {
            for (final entry in decoded.entries)
              entry.key.toLowerCase(): entry.value,
          };
          for (final key in _keys) {
            final value = lower[key];
            if (value is String) {
              yield value;
            } else if (value is int) {
              yield value.toString();
            }
          }
        }
      } on FormatException {
        // Not JSON after all: the plain-text reading still applies.
      }
      return;
    }
    final uri = Uri.tryParse(text);
    if (uri != null && uri.hasScheme) {
      if (uri.scheme == 'inventrix' && uri.pathSegments.isNotEmpty) {
        yield uri.pathSegments.last;
      }
      final query = {
        for (final entry in uri.queryParameters.entries)
          entry.key.toLowerCase(): entry.value,
      };
      for (final key in _keys) {
        final value = query[key];
        if (value != null) {
          yield value;
        }
      }
    }
  }

  static List<String> _numericVariants(String code) {
    if (!_digits.hasMatch(code)) {
      return const [];
    }
    switch (code.length) {
      case 12:
        // UPC-A is an EAN-13 with a leading zero.
        return ['0$code'];
      case 13:
        return code.startsWith('0') ? [code.substring(1)] : const [];
      case 14:
        if (!code.startsWith('0')) {
          return const [];
        }
        final inner = code.substring(1);
        return [inner, ..._numericVariants(inner)];
      case 8:
        final expanded = expandUpcE(code);
        return expanded == null ? const [] : [expanded, '0$expanded'];
    }
    return const [];
  }

  /// The 12-digit UPC-A of an 8-digit UPC-E [code] (number system 0 or 1),
  /// or `null` when [code] is not a UPC-E.
  static String? expandUpcE(String code) {
    if (code.length != 8 ||
        !_digits.hasMatch(code) ||
        (code[0] != '0' && code[0] != '1')) {
      return null;
    }
    final system = code[0];
    final d = code.substring(1, 7);
    final check = code[7];
    final String manufacturer;
    final String product;
    switch (d[5]) {
      case '0':
      case '1':
      case '2':
        manufacturer = '${d[0]}${d[1]}${d[5]}00';
        product = '00${d[2]}${d[3]}${d[4]}';
      case '3':
        manufacturer = '${d[0]}${d[1]}${d[2]}00';
        product = '000${d[3]}${d[4]}';
      case '4':
        manufacturer = '${d[0]}${d[1]}${d[2]}${d[3]}0';
        product = '0000${d[4]}';
      default:
        manufacturer = d.substring(0, 5);
        product = '0000${d[5]}';
    }
    return '$system$manufacturer$product$check';
  }
}
