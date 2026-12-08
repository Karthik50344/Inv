/// Stops one physical scan from being counted several times.
///
/// A camera reports the same barcode again and again while it stays in view
/// (often 10-30 times per second). The gate lets a code through once, then:
///
/// * ignores the same code while it stays in view (it was seen less than
///   [releaseGap] ago), however long that takes, and
/// * ignores the same code for [sameCodeCooldown] after it was accepted, so
///   a shaky hand cannot add it twice, and
/// * ignores any code for [anyCodeInterval] after one was accepted, so a
///   burst of different readings of one label counts once.
///
/// A second identical item is counted when the first one has left the view
/// and the cooldown has passed. The clock is passed in, so the behaviour is
/// testable without waiting.
final class ScanGate {
  /// Creates a gate.
  ScanGate({
    this.sameCodeCooldown = const Duration(milliseconds: 1500),
    this.releaseGap = const Duration(milliseconds: 500),
    this.anyCodeInterval = const Duration(milliseconds: 250),
  });

  /// Minimum time before the same code is accepted again.
  final Duration sameCodeCooldown;

  /// A code not seen for this long counts as "taken out of view".
  final Duration releaseGap;

  /// Minimum time between two accepted codes.
  final Duration anyCodeInterval;

  String? _lastCode;
  DateTime? _lastAccepted;
  DateTime? _lastSeen;
  DateTime? _lastAnyAccepted;

  /// Whether the reading of [code] at [now] is a new scan.
  bool accept(String code, DateTime now) {
    final sameAsLast = code == _lastCode;
    final lastSeen = _lastSeen;
    final lastAccepted = _lastAccepted;
    final lastAny = _lastAnyAccepted;
    // Every reading counts as "still in view", accepted or not.
    final wasInView =
        sameAsLast && lastSeen != null && now.difference(lastSeen) < releaseGap;
    if (sameAsLast) {
      _lastSeen = now;
    }

    if (sameAsLast) {
      if (wasInView) {
        return false;
      }
      if (lastAccepted != null &&
          now.difference(lastAccepted) < sameCodeCooldown) {
        return false;
      }
    } else if (lastAny != null && now.difference(lastAny) < anyCodeInterval) {
      return false;
    }
    _lastCode = code;
    _lastSeen = now;
    _lastAccepted = now;
    _lastAnyAccepted = now;
    return true;
  }

  /// Forgets everything (a new cart, or the scanner was paused).
  void reset() {
    _lastCode = null;
    _lastAccepted = null;
    _lastSeen = null;
    _lastAnyAccepted = null;
  }
}
