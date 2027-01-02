// OI-715: the SUGGESTED ACTIONS heading and its "N NEW" count with large system
// text on a 320-wide phone.
@Timeout(Duration(minutes: 2))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/ai_coach/widgets/coach_suggested_actions.dart';

import '../helpers/large_text.dart';

void main() {
  testWidgets(
      'large text on a 320-wide phone: the SUGGESTED ACTIONS heading and count stay inside the screen (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: CoachSuggestedActions())),
        ),
      ));
      await tester.pump();
    });
    final mine = reportsIn(reports, ['coach_suggested_actions.dart']);
    expect(mine, isEmpty, reason: mine.join('\n'));
    final head = find.text('SUGGESTED ACTIONS');
    final count = find.textContaining(RegExp(r'^\d+ NEW$'));
    expect(head, findsOneWidget, reason: 'the heading is still there');
    expect(count, findsOneWidget, reason: 'the count is still there');
    expect(tester.getBottomRight(head).dx, lessThanOrEqualTo(320));
    expect(tester.getBottomRight(count).dx, lessThanOrEqualTo(320));
    // beside each other, or the count below the heading: never over it
    final h = tester.getRect(head);
    final c = tester.getRect(count);
    expect(c.top >= h.bottom - 0.5 || c.left >= h.right - 0.5, isTrue,
        reason: 'heading $h, count $c');
    expect(textsPastTheEdge(tester), isEmpty);
  });
}
