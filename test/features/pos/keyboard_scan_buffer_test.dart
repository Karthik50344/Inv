import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/pos/domain/services/keyboard_scan_buffer.dart';

void main() {
  String? run(String text, int gapMs) {
    final buffer = KeyboardScanBuffer();
    var now = DateTime(2026);
    for (final char in text.split('')) {
      now = now.add(Duration(milliseconds: gapMs));
      buffer.add(char, now);
    }
    return buffer.finish(now.add(Duration(milliseconds: gapMs)));
  }

  test('a fast burst is a scan', () {
    expect(run('8901234567890', 10), '8901234567890');
  });

  test('hand typing is not a scan', () {
    expect(run('8901234', 180), isNull);
    expect(run('8901234', 80), isNull);
  });

  test('a very short burst is not a scan', () {
    expect(run('12', 10), isNull);
  });
}
