/// Reads dates written by people and by spreadsheets and writes them as
/// `yyyy-mm-dd`.
abstract final class DateText {
  /// `yyyy-mm-dd` for [text], or `null` when it is not a real date.
  ///
  /// Accepted: `2026-03-31`, `31/03/2026`, `31-03-2026`, `31.03.2026`
  /// (day first, as in India) and an Excel date number (`46112`, days since
  /// 1899-12-30; only values for the years 1950-2100 are taken as dates).
  static String? normalize(String text) {
    final t = text.trim();
    if (t.isEmpty) {
      return null;
    }
    final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(t);
    if (iso != null) {
      return _build(
        int.parse(iso.group(1)!),
        int.parse(iso.group(2)!),
        int.parse(iso.group(3)!),
      );
    }
    final dmy = RegExp(r'^(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{4})$').firstMatch(t);
    if (dmy != null) {
      return _build(
        int.parse(dmy.group(3)!),
        int.parse(dmy.group(2)!),
        int.parse(dmy.group(1)!),
      );
    }
    final serial = double.tryParse(t);
    if (serial != null && RegExp(r'^\d+(\.\d+)?$').hasMatch(t)) {
      // 18264 = 1950-01-01, 73415 = 2100-12-31
      if (serial >= 18264 && serial < 73416) {
        final day = DateTime.utc(1899, 12, 30).add(
          Duration(days: serial.floor()),
        );
        return _build(day.year, day.month, day.day);
      }
    }
    return null;
  }

  static String? _build(int y, int m, int d) {
    if (m < 1 || m > 12 || d < 1 || d > 31 || y < 1900 || y > 2200) {
      return null;
    }
    final date = DateTime.utc(y, m, d);
    if (date.year != y || date.month != m || date.day != d) {
      return null;
    }
    String two(int v) => v.toString().padLeft(2, '0');
    return '$y-${two(m)}-${two(d)}';
  }

  /// The [DateTime] (UTC midnight) of a normalised `yyyy-mm-dd`.
  static DateTime parse(String iso) {
    final p = iso.split('-');
    return DateTime.utc(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
  }

  /// `yyyy-mm-dd` of [date] (its UTC calendar day).
  static String format(DateTime date) {
    final d = date.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }
}
