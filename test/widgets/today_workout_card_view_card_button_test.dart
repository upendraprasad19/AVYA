// History: 2026-09-14 (diagnose e2a917) the completed-state "VIEW CARD →"
// OutlinedButton wrapped inside its pill on a squeezed width; it was capped to
// one line with an ellipsis. 2026-12-08 (diagnose 60e11c, founder observation
// on the web app) that ellipsis read "VIE…" in a narrow card. Founder decision:
// DONE itself is the button that opens the workout card, with a short VIEW
// CARD line under it; the side-by-side button is gone. The same diagnose makes
// the minutes optional: a DONE day with no recorded time prints no "0 MIN".
// 2026-12-09 (diagnose 9b4d3e, founder on the same screen): the line under the
// chip still read as a second row. DONE and VIEW CARD are now ONE gold pill,
// one row (a larger DONE, a smaller VIEW CARD), the same pill START uses.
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

  testWidgets('DONE and VIEW CARD are one button on ONE row, never cut, down to a narrow card',
      (tester) async {
    // 300 px is narrower than the founder's web window (the hero is half of it).
    for (final width in [400.0, 340.0, 300.0, 200.0]) {
      await _pump(tester, width: width, onViewCard: () {});
      expect(tester.takeException(), isNull, reason: 'overflow at $width');
      final line = find.text('VIEW CARD →');
      final word = find.text('✓ DONE');
      expect(line, findsOneWidget);
      final pill = tester.getRect(_done);
      expect(pill.contains(tester.getRect(word).center), isTrue);
      expect(pill.contains(tester.getRect(line).center), isTrue,
          reason: 'VIEW CARD is INSIDE the button at $width');
      expect((tester.getCenter(line).dy - tester.getCenter(word).dy).abs(),
          lessThan(6),
          reason: 'one row, not two, at $width');
      expect(tester.getRect(line).left, greaterThan(tester.getRect(word).right - 0.01),
          reason: 'beside DONE, not over it');
      final para = tester.renderObject<RenderParagraph>(line);
      expect(para.didExceedMaxLines, isFalse, reason: 'cut at $width');
      expect(tester.getRect(line).right, lessThanOrEqualTo(pill.right + 0.01),
          reason: 'inside the pill at $width');
    }
  });

  testWidgets('DONE is the larger word, VIEW CARD the smaller', (tester) async {
    await _pump(tester, width: 400, onViewCard: () {});
    final done = tester.widget<Text>(find.text('✓ DONE')).style!.fontSize!;
    final view = tester.widget<Text>(find.text('VIEW CARD →')).style!.fontSize!;
    expect(done, greaterThan(view));
  });

  testWidgets('the DONE pill and the START pill match: width, height, corner, fill',
      (tester) async {
    for (final width in [400.0, 300.0]) {
      await _pump(tester, width: width, isDone: false);
      final start = tester.getRect(find.byKey(const ValueKey('today_start_pill')));
      final startBox = tester
          .widget<Container>(find.descendant(
              of: find.byKey(const ValueKey('today_start_pill')),
              matching: find.byType(Container)))
          .decoration! as BoxDecoration;
      await _pump(tester, width: width, onViewCard: () {});
      final done = tester.getRect(_done);
      final doneBox = tester
          .widget<Container>(
              find.descendant(of: _done, matching: find.byType(Container)))
          .decoration! as BoxDecoration;
      expect(done.width, start.width, reason: 'same width at $width');
      expect(done.height, start.height, reason: 'same height at $width');
      expect(doneBox.color, startBox.color);
      expect(doneBox.borderRadius, startBox.borderRadius);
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
