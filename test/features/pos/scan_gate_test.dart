import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/features/pos/domain/services/scan_gate.dart';

void main() {
  final t0 = DateTime.utc(2026, 1, 1, 10);
  DateTime at(int ms) => t0.add(Duration(milliseconds: ms));

  test('the first reading is accepted', () {
    expect(ScanGate().accept('A', at(0)), isTrue);
  });

  test('repeated callbacks while the item stays in view count once', () {
    final gate = ScanGate();
    var accepted = 0;
    // 40 readings, 100 ms apart: the item is held in view for 4 seconds.
    for (var i = 0; i < 40; i++) {
      if (gate.accept('A', at(i * 100))) {
        accepted++;
      }
    }
    expect(accepted, 1);
  });

  test('the same item is counted again after it left the view', () {
    final gate = ScanGate();
    expect(gate.accept('A', at(0)), isTrue);
    expect(gate.accept('A', at(100)), isFalse);
    // Gone for 1.6 s, then another identical item.
    expect(gate.accept('A', at(1800)), isTrue);
  });

  test('the cooldown applies even if the item left and came back fast', () {
    final gate = ScanGate();
    expect(gate.accept('A', at(0)), isTrue);
    // Not seen for 700 ms (> release gap) but inside the 1.5 s cooldown.
    expect(gate.accept('A', at(800)), isFalse);
  });

  test('a different code is accepted at once, bursts are not', () {
    final gate = ScanGate();
    expect(gate.accept('A', at(0)), isTrue);
    expect(gate.accept('B', at(100)), isFalse);
    expect(gate.accept('B', at(400)), isTrue);
    expect(gate.accept('A', at(900)), isTrue);
  });

  test('reset forgets the last code', () {
    final gate = ScanGate();
    gate.accept('A', at(0));
    gate.reset();
    expect(gate.accept('A', at(10)), isTrue);
  });

  test('the cooldown is configurable', () {
    final gate = ScanGate(sameCodeCooldown: const Duration(milliseconds: 4000));
    expect(gate.accept('A', at(0)), isTrue);
    expect(gate.accept('A', at(2500)), isFalse);
    expect(gate.accept('A', at(5000)), isTrue);
  });
}
