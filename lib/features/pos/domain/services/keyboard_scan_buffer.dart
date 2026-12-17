/// Tells a keyboard-style barcode scanner apart from a person typing.
///
/// A USB or Bluetooth (HID) scanner "types" the code in a fast burst and then
/// sends Enter or Tab. The clock is passed in, so this is testable.
final class KeyboardScanBuffer {
  /// Creates a buffer.
  KeyboardScanBuffer({
    this.maxGap = const Duration(milliseconds: 100),
    this.maxAverageGap = const Duration(milliseconds: 50),
    this.minLength = 4,
  });

  /// A longer pause than this starts a new burst.
  final Duration maxGap;

  /// A burst slower than this on average was typed by hand.
  final Duration maxAverageGap;

  /// Shorter bursts are never treated as a scan.
  final int minLength;

  final StringBuffer _chars = StringBuffer();
  DateTime? _first;
  DateTime? _last;

  /// Adds a typed character.
  void add(String char, DateTime now) {
    final last = _last;
    if (last != null && now.difference(last) > maxGap) {
      reset();
    }
    _first ??= now;
    _last = now;
    _chars.write(char);
  }

  /// Ends the burst (Enter or Tab). Returns the code if it was a scan.
  String? finish(DateTime now) {
    final raw = _chars.toString();
    final first = _first;
    final last = _last;
    reset();
    if (first == null || last == null || now.difference(last) > maxGap) {
      return null;
    }
    final code = raw.trim();
    if (code.length < minLength) {
      return null;
    }
    final average = last.difference(first) ~/ (raw.length - 1);
    return average <= maxAverageGap ? code : null;
  }

  /// Drops the current burst.
  void reset() {
    _chars.clear();
    _first = null;
    _last = null;
  }
}
