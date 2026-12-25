// OI-715: the CLOSED exercise card with large system text on a 320-wide phone:
// the swap / move buttons sit under the name (which needs the width) instead of
// beside it.
@Timeout(Duration(minutes: 3))
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';

import '../../../helpers/large_text.dart';
import 'card_harness.dart';

const _name = 'Incline Dumbbell Bench Press';

void main() {
  tearDownAll(closeHive);

  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  testWidgets(
      'large text on a 320-wide phone: the closed exercise card keeps its name and buttons inside the screen (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await pumpCard(
        tester,
        seed: ActiveWorkoutData(exercises: [exercise(name: _name)]),
        logMode: true,
        isExpanded: false,
      );
      await tester.pump();
    });
    final mine = reportsIn(reports, ['exercise_card.dart']);
    expect(mine, isEmpty, reason: mine.join('\n'));
    final name = find.text(_name);
    expect(name, findsOneWidget, reason: 'the name is still there');
    expect(tester.getBottomRight(name).dx, lessThanOrEqualTo(320));
    final swap = find.byIcon(Icons.swap_horiz);
    expect(swap, findsOneWidget, reason: 'the swap button is still there');
    expect(tester.getBottomRight(swap).dx, lessThanOrEqualTo(320));
    // with this little room the buttons are UNDER the name, at its left edge
    expect(tester.getTopLeft(swap).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(name).dy - 0.5),
        reason: 'the buttons are under the name');
    expect(textsPastTheEdge(tester), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
