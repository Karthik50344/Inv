import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inventrix/shared/presentation/widgets/refresh_on_activate.dart';

void main() {
  Widget host({required bool active, required VoidCallback onActivated}) =>
      Directionality(
        textDirection: TextDirection.ltr,
        child: TickerMode(
          enabled: active,
          child: RefreshOnActivate(
            onActivated: onActivated,
            child: const Text('screen'),
          ),
        ),
      );

  testWidgets('does not fire on the first build', (tester) async {
    var calls = 0;
    await tester.pumpWidget(host(active: true, onActivated: () => calls++));
    expect(calls, 0);
  });

  testWidgets('fires when a hidden tab becomes visible again', (tester) async {
    var calls = 0;
    await tester.pumpWidget(host(active: false, onActivated: () => calls++));
    expect(calls, 0);
    await tester.pumpWidget(host(active: true, onActivated: () => calls++));
    expect(calls, 1);
  });

  testWidgets('fires once per return, not while it stays visible', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(host(active: true, onActivated: () => calls++));
    await tester.pumpWidget(host(active: false, onActivated: () => calls++));
    expect(calls, 0);
    await tester.pumpWidget(host(active: true, onActivated: () => calls++));
    await tester.pumpWidget(host(active: true, onActivated: () => calls++));
    expect(calls, 1);
  });
}
