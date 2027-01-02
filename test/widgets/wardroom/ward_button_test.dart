// WardButton: what a tap does, what a closed button does, and that a button and
// its neighbour stand equally high, also beside an arrow.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

void main() {
  Future<void> show(WidgetTester t, Widget w) => t.pumpWidget(
      MaterialApp(home: Scaffold(body: Center(child: w))));

  List<Object?> haptics(WidgetTester t) {
    final felt = <Object?>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (c) async {
      if (c.method == 'HapticFeedback.vibrate') felt.add(c.arguments);
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    return felt;
  }

  testWidgets('a tap answers once, with a light touch, anywhere on it',
      (t) async {
    final felt = haptics(t);
    var taps = 0;
    await show(t, WardButton(label: 'Save', onPressed: () => taps++));
    expect(find.text('SAVE'), findsOneWidget);
    await t.tapAt(t.getTopLeft(find.byType(WardButton)) + const Offset(3, 3));
    await t.pump();
    expect(taps, 1);
    expect(felt, ['HapticFeedbackType.lightImpact']);
    await show(t,
        WardButton(label: 'Save', haptic: false, onPressed: () => taps++));
    await t.tap(find.byType(WardButton));
    await t.pump();
    expect((taps, felt.length), (2, 1), reason: 'silent when told');
  });

  testWidgets('without an action it is dim and does nothing', (t) async {
    final felt = haptics(t);
    await show(t, const WardButton(label: 'SAVE', onPressed: null));
    await t.tap(find.byType(WardButton));
    await t.pump();
    expect(felt, isEmpty);
    expect(
        t.widget<Opacity>(find.descendant(
            of: find.byType(WardButton), matching: find.byType(Opacity))).opacity,
        lessThan(0.5));
  });

  testWidgets('the sign-up pair: BACK as wide as its word, CONTINUE the rest, '
      'both equally high at the normal text size', (t) async {
    await show(
        t,
        Row(children: [
          WardButton(
              label: 'BACK',
              fullWidth: false,
              variant: WardButtonVariant.ghost,
              onPressed: () {}),
          Expanded(
              child: WardButton(
                  label: 'CONTINUE',
                  trailing: const Icon(Icons.arrow_forward, size: 12),
                  onPressed: () {})),
        ]));
    final back = t.getSize(find.widgetWithText(WardButton, 'BACK'));
    final on = t.getSize(find.widgetWithText(WardButton, 'CONTINUE'));
    expect(back.height, on.height);
    expect(back.width, lessThan(200));
    expect(back.width + on.width, 800);
  });
}
