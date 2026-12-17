/// Spells a non-negative amount, using lakh and crore for INR.
String amountInWords(int minorUnits, String currencyCode, int decimalPlaces) {
  var scale = 1;
  for (var i = 0; i < decimalPlaces; i++) {
    scale *= 10;
  }
  final value = minorUnits.abs();
  final whole = value ~/ scale;
  final fraction = value % scale;
  final indian = currencyCode == 'INR';
  final words = StringBuffer('$currencyCode ${_spell(whole, indian)}');
  if (fraction > 0) {
    words.write(
      indian
          ? ' and ${_spell(fraction, indian)} Paise'
          : ' and $fraction/$scale',
    );
  }
  words.write(' Only');
  return words.toString();
}

const List<String> _ones = [
  'Zero', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight',
  'Nine', 'Ten', 'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen',
  'Sixteen', 'Seventeen', 'Eighteen', 'Nineteen',
];

const List<String> _tens = [
  '', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty',
  'Ninety',
];

String _spell(int n, bool indian) {
  if (n < 20) {
    return _ones[n];
  }
  if (n < 100) {
    return n % 10 == 0 ? _tens[n ~/ 10] : '${_tens[n ~/ 10]} ${_ones[n % 10]}';
  }
  final units = indian
      ? const {10000000: 'Crore', 100000: 'Lakh', 1000: 'Thousand'}
      : const {1000000000: 'Billion', 1000000: 'Million', 1000: 'Thousand'};
  for (final unit in {...units, 100: 'Hundred'}.entries) {
    if (n >= unit.key) {
      final rest = n % unit.key;
      final head = '${_spell(n ~/ unit.key, indian)} ${unit.value}';
      return rest == 0 ? head : '$head ${_spell(rest, indian)}';
    }
  }
  return '$n';
}
