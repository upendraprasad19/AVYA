// OI-715: LoggingToLine and WardShrinkToBox, the two new helpers of the large
// system text fix, drawn on a narrow phone with large text. (WardChip, an
// old widget the fix changed, is held in wardroom/ward_chip_large_text_test.dart
// so that it can be run against the old code too.)
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/nutrition/services/meal_slot_inference.dart';
import 'package:icanbefitter/features/nutrition/widgets/ai_breakdown_card.dart';
import 'package:icanbefitter/shared/widgets/wardroom/ward_shrink_to_box.dart';

import '../helpers/large_text.dart';

void main() {
  for (final slot in mealSlotKeys) {
    testWidgets(
        'large text on a 320-wide phone: LOGGING TO with the $slot chip stays inside the screen (scale 1.3)',
        (tester) async {
      useLargeTextPhone(tester, textScale: 1.3);
      final reports = await collectOverflows(() async {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: LoggingToLine(
                chip: MealSlotChip(slot: slot, onSelected: (_) {}),
              ),
            ),
          ),
        ));
      });
      expect(reports, isEmpty, reason: reports.join('\n'));
      final words = find.text('LOGGING TO');
      final chip = find.byType(MealSlotChip);
      final label = find.text(mealSlotLabel(slot));
      expect(words, findsOneWidget);
      expect(label, findsOneWidget);
      expect(tester.getBottomRight(chip).dx, lessThanOrEqualTo(320));
      expect(tester.getBottomRight(words).dx, lessThanOrEqualTo(320));
      final w = tester.getRect(words);
      final c = tester.getRect(chip);
      if (c.top >= w.bottom) {
        expect(c.left, w.left, reason: 'under the words, at their left edge');
      } else {
        expect(c.left, greaterThanOrEqualTo(w.right),
            reason: 'beside the words, never over them');
      }
    });
  }

  testWidgets('LOGGING TO: when the chip does not fit beside the words it goes '
      'under them (BREAKFAST in a 200-wide box)', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            child: LoggingToLine(
              chip: MealSlotChip(slot: 'breakfast', onSelected: (_) {}),
            ),
          ),
        ),
      ),
    ));
    final w = tester.getRect(find.text('LOGGING TO'));
    final c = tester.getRect(find.byType(MealSlotChip));
    expect(c.top, greaterThanOrEqualTo(w.bottom));
    expect(c.right, lessThanOrEqualTo(200));
  });

  testWidgets(
      'large text on a 320-wide phone: WardShrinkToBox keeps the words of a week chip inside a 44 x 52 chip (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              key: const Key('chip'),
              width: 44,
              height: 52,
              child: WardShrinkToBox(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    Text('W2', style: TextStyle(fontSize: 10)),
                    Text('01 DEC', style: TextStyle(fontSize: 7)),
                    Text('07 DEC', style: TextStyle(fontSize: 7)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ));
    });
    expect(reports, isEmpty, reason: reports.join('\n'));
    final chip = tester.getRect(find.byKey(const Key('chip')));
    for (final t in ['W2', '01 DEC', '07 DEC']) {
      final r = tester.getRect(find.text(t));
      expect(r.left, greaterThanOrEqualTo(chip.left - 0.01), reason: t);
      expect(r.right, lessThanOrEqualTo(chip.right + 0.01), reason: t);
      expect(r.top, greaterThanOrEqualTo(chip.top - 0.01), reason: t);
      expect(r.bottom, lessThanOrEqualTo(chip.bottom + 0.01), reason: t);
    }
  });
}
