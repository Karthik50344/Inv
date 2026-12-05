import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/data_exchange/domain/services/date_text.dart';

void main() {
  group('DateText', () {
    test('accepts ISO, day-first and Excel numbers', () {
      expect(DateText.normalize('2026-03-31'), '2026-03-31');
      expect(DateText.normalize('2026-3-1'), '2026-03-01');
      expect(DateText.normalize('31/03/2026'), '2026-03-31');
      expect(DateText.normalize('31-03-2026'), '2026-03-31');
      expect(DateText.normalize('31.03.2026'), '2026-03-31');
      expect(DateText.normalize(' 46112 '), '2026-03-31');
      expect(DateText.normalize('46112.75'), '2026-03-31');
    });

    test('rejects what is not a real date', () {
      for (final bad in [
        '',
        'tomorrow',
        '2026-02-30',
        '31/02/2026',
        '2026-13-01',
        '12',
        '999999999',
        '03/31/2026', // month first is not read: 31 is not a month
      ]) {
        expect(DateText.normalize(bad), isNull, reason: bad);
      }
    });

    test('parse and format agree', () {
      final d = DateText.parse('2026-04-01');
      expect(d, DateTime.utc(2026, 4));
      expect(DateText.format(d), '2026-04-01');
    });
  });
}
