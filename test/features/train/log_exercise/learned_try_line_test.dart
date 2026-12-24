// AS5a-1b (docs/plans/athlete-state-as5a1b-learned-try.md, T4): what the TRY
// line draws from a learned value: words, arrow, and when it is not there. The
// numbers behind it: test/contracts/learned_try_behavioral_test.dart.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/screens/active_workout/exercise_last_try_lines.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/next_load.dart';

import 'card_harness.dart';

const _line = Key('exercise-try-line');

LastPerformanceData _learned(NextTry? t) => LastPerformanceData(
    lastWeight: 20,
    lastReps: 12,
    suggestedWeight: 22.5,
    learned: true,
    learnedTry: t);

NextTry _next(double w, NextLoadStep step, int top) =>
    NextTry(weight: w, step: step, topReps: top);

Future<void> _pump(WidgetTester tester, LastPerformanceData data,
    {bool showTry = true,
    double width = 400,
    double scale = 1,
    String name = 'Bench Press'}) async {
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [
      sessionLastPerformanceProvider.overrideWith((ref, name) => data),
    ],
    child: MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: ExerciseLastTryLines(
                  exerciseName: name,
                  showTry: showTry,
                  fallbackReps: '8-12'),
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.pump();
}

String _text(WidgetTester tester) => tester
    .widget<Text>(find.descendant(of: find.byKey(_line), matching: find.byType(Text)))
    .data!;
IconData? _icon(WidgetTester tester) => tester
    .widget<Icon>(find.descendant(of: find.byKey(_line), matching: find.byType(Icon)))
    .icon;

void main() {
  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  testWidgets('OI-731: on an assisted lift the arrow shows less help',
      (tester) async {
    const name = 'Assisted Pull Up';
    await _pump(tester, _learned(_next(37.5, NextLoadStep.progress, 12)),
        name: name);
    expect(_text(tester), 'TRY: 37.5KG × 10');
    expect(_icon(tester), Icons.arrow_downward);
    await _pump(tester, _learned(_next(42.5, NextLoadStep.backOff, 4)),
        name: name);
    expect(_icon(tester), Icons.arrow_upward);
    await _pump(tester, _learned(_next(40, NextLoadStep.hold, 8)), name: name);
    expect(_icon(tester), Icons.arrow_forward);
    await _pump(
        tester,
        const LastPerformanceData(
            lastWeight: 40, lastReps: 12, suggestedWeight: 37.5),
        name: name);
    expect(_icon(tester), Icons.arrow_downward);
    await _pump(
        tester,
        const LastPerformanceData(
            lastWeight: 40, lastReps: 12, suggestedWeight: 42.5));
    expect(_icon(tester), Icons.arrow_upward);
  });

  testWidgets('each step: its words and its arrow', (tester) async {
    await _pump(tester, _learned(_next(62.5, NextLoadStep.progress, 12)));
    expect(_text(tester), 'TRY: 62.5KG × 10');
    expect(_icon(tester), Icons.arrow_upward);
    await _pump(tester, _learned(_next(60, NextLoadStep.hold, 8)));
    expect(_text(tester), 'TRY: 60.0KG × 9');
    expect(_icon(tester), Icons.arrow_forward);
    await _pump(tester, _learned(_next(58.8, NextLoadStep.backOff, 6)));
    expect(_text(tester), 'TRY: 58.8KG × 10');
    expect(_icon(tester), Icons.arrow_downward);
    await _pump(tester, _learned(_next(22.3, NextLoadStep.hold, 9)));
    expect(_icon(tester), Icons.arrow_forward,
        reason: '22.25 shown as 22.3 is still a hold');
  });

  testWidgets('no learned answer: no TRY, never the old number; LAST stays',
      (tester) async {
    await _pump(tester, _learned(null));
    expect(find.byKey(_line), findsNothing);
    expect(find.byKey(const Key('exercise-last-line')), findsOneWidget);
  });

  testWidgets('a session cut hides the learned TRY too', (tester) async {
    await _pump(tester, _learned(_next(62.5, NextLoadStep.progress, 12)),
        showTry: false);
    expect(find.byKey(_line), findsNothing);
  });

  testWidgets('a value of the old rule is drawn as before', (tester) async {
    await _pump(
        tester,
        const LastPerformanceData(
            lastWeight: 20, lastReps: 12, suggestedWeight: 22.5));
    expect(_text(tester), 'TRY: 22.5KG × 12');
    expect(_icon(tester), Icons.arrow_upward);
  });

  testWidgets('126 dp wide at text scale 2.0 does not overflow',
      (tester) async {
    await _pump(tester, _learned(_next(142.5, NextLoadStep.hold, 11)),
        width: 126, scale: 2);
    expect(tester.takeException(), isNull);
    expect(find.byKey(_line), findsOneWidget);
  });
}
