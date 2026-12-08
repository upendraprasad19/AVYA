// History: 2026-09-14 (diagnose e2a917) the completed-state "VIEW CARD →"
// OutlinedButton wrapped inside its pill on a squeezed width; it was capped to
// one line with an ellipsis. 2026-12-08 (diagnose 60e11c, founder observation
// on the web app) that ellipsis read "VIE…" in a narrow card. Founder decision:
// DONE itself is the button that opens the workout card, with a short VIEW
// CARD line under it; the side-by-side button is gone. The same diagnose makes
// the minutes optional: a DONE day with no recorded time prints no "0 MIN".
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/home/widgets/today_workout_card.dart';

Future<void> _pump(
  WidgetTester tester, {
  required double width,
  VoidCallback? onViewCard,
  int? durationMin = 45,
  int exerciseCount = 3,
  bool isDone = true,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: TodayWorkoutCard(
              workoutName: 'LEGS',
              onStart: () {},
              isDone: isDone,
              durationMin: durationMin,
              exerciseCount: exerciseCount,
              onViewCard: onViewCard,
              bestLift: 'Leg Extension 45kg',
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

final _done = find.byKey(const ValueKey('today_done_view_card'));

void main() {
  testWidgets('DONE is the button: a tap on the chip opens the workout card',
      (tester) async {
    var opened = 0;
    await _pump(tester, width: 400, onViewCard: () => opened++);
    expect(tester.takeException(), isNull);
    expect(find.byType(OutlinedButton), findsNothing,
        reason: 'the side-by-side VIEW CARD button is gone');

    await tester.tap(find.text('✓ DONE'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    // The line under the chip is part of the same target.
    await tester.tap(find.text('VIEW CARD →'));
    await tester.pumpAndSettle();
    expect(opened, 2);
  });

  testWidgets('the VIEW CARD line sits under the chip and is never cut, down to a narrow card',
      (tester) async {
    // 300 px is narrower than the founder's web window (the hero is half of it).
    for (final width in [400.0, 340.0, 300.0]) {
      await _pump(tester, width: width, onViewCard: () {});
      expect(tester.takeException(), isNull, reason: 'overflow at $width');
      final line = find.text('VIEW CARD →');
      expect(line, findsOneWidget);
      expect(tester.getTopLeft(line).dy,
          greaterThan(tester.getBottomLeft(find.text('✓ DONE')).dy),
          reason: 'under the chip, not beside it');
      final para = tester.renderObject<RenderParagraph>(line);
      expect(para.didExceedMaxLines, isFalse, reason: 'cut at $width');
      expect(para.size.width, lessThanOrEqualTo(tester.getSize(_done).width + 0.01));
      final hero = tester.getRect(find
          .ancestor(of: line, matching: find.byType(Container))
          .last);
      expect(tester.getRect(line).right, lessThanOrEqualTo(hero.right),
          reason: 'inside the card at $width');
    }
  });

  testWidgets('one screen-reader button: "Done. View workout card"', (tester) async {
    final handle = tester.ensureSemantics();
    var opened = 0;
    await _pump(tester, width: 400, onViewCard: () => opened++);
    final node = tester.getSemantics(find.bySemanticsLabel('Done. View workout card'));
    expect(node.flagsCollection.isButton, isTrue);
    tester.semantics.tap(find.semantics.byLabel('Done. View workout card'));
    await tester.pumpAndSettle();
    expect(opened, 1, reason: 'the declared action is the only way a reader reaches it');
    handle.dispose();
  });

  testWidgets('with no workout card to open: a plain chip, no line, no button', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, width: 400, onViewCard: null);
    expect(find.text('✓ DONE'), findsOneWidget);
    expect(find.text('VIEW CARD →'), findsNothing);
    final node = tester.getSemantics(find.bySemanticsLabel('Done'));
    expect(node.flagsCollection.isButton, isFalse);
    await tester.tap(find.text('✓ DONE'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  group('the DONE numbers (60e11c)', () {
    testWidgets('minutes and count', (tester) async {
      await _pump(tester, width: 400, onViewCard: () {});
      expect(find.text('⏱ 45 MIN'), findsOneWidget);
      expect(find.text('3 EX'), findsOneWidget);
      expect(find.text('·'), findsOneWidget);
    });

    testWidgets('no recorded time: the count alone, never "0 MIN"', (tester) async {
      await _pump(tester, width: 400, onViewCard: () {}, durationMin: null);
      expect(find.textContaining('MIN'), findsNothing);
      expect(find.text('·'), findsNothing);
      expect(find.text('3 EX'), findsOneWidget);
    });

    testWidgets('a recorded time and no count: the minutes alone', (tester) async {
      await _pump(tester, width: 400, onViewCard: () {}, exerciseCount: 0);
      expect(find.text('⏱ 45 MIN'), findsOneWidget);
      expect(find.textContaining(' EX'), findsNothing);
      expect(find.text('·'), findsNothing);
    });

    testWidgets('neither: no meta row', (tester) async {
      await _pump(tester, width: 400, onViewCard: () {}, durationMin: null, exerciseCount: 0);
      expect(find.textContaining('MIN'), findsNothing);
      expect(find.textContaining(' EX'), findsNothing);
    });

    testWidgets('a planned day is unchanged: minutes and count, START', (tester) async {
      await _pump(tester, width: 400, isDone: false, durationMin: 55, exerciseCount: 6);
      expect(find.text('⏱ 55 MIN'), findsOneWidget);
      expect(find.text('6 EX'), findsOneWidget);
      expect(find.text('✓ DONE'), findsNothing);
    });
  });
}
