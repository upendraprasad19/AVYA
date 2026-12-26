// OI-715: a WardChip with a long label in a narrow box shrinks its one line to
// the room it has instead of running past the box.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../../helpers/large_text.dart';

void main() {
  testWidgets(
      'large text on a 320-wide phone: a WardChip with a long label stays inside a 90-wide box (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              key: Key('box'),
              width: 90,
              child: WardChip(
                  label: 'URINE STATUS \u00B7 NOT LOGGED',
                  tone: WardChipTone.neutral),
            ),
          ),
        ),
      ));
    });
    expect(reports, isEmpty, reason: reports.join('\n'));
    final box = tester.getRect(find.byKey(const Key('box')));
    final label = find.text('URINE STATUS \u00B7 NOT LOGGED');
    expect(label, findsOneWidget, reason: 'the whole label is still there');
    expect(tester.getRect(find.byType(WardChip)).right,
        lessThanOrEqualTo(box.right + 0.01));
    expect(tester.getBottomRight(label).dx, lessThanOrEqualTo(box.right));
  });
}
