// O18: the words of the LAST line without a load, and that the line draws them.
// Where the numbers come from: last_performance_refresh_behavioral_test.dart.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/screens/active_workout/exercise_last_try_lines.dart';

import 'card_harness.dart';

String? _hold(int s) => lastLineText(LastPerformanceData(bestSeconds: s));

Future<void> _pump(WidgetTester tester, LastPerformanceData data) async {
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [
      sessionLastPerformanceProvider.overrideWith((ref, name) => data),
    ],
    child: const MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(2)),
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 126,
              child: ExerciseLastTryLines(
                  exerciseName: 'Plank', showTry: true, fallbackReps: '8'),
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.pump();
}

void main() {
  test('a load keeps its words, also beside the best reps', () {
    expect(
        lastLineText(const LastPerformanceData(
            topWeight: 5, topReps: 1, bestReps: 15)),
        'LAST: 5.0KG × 1 REP');
  });

  test('reps', () {
    expect(lastLineText(const LastPerformanceData(lastWeight: 0, bestReps: 15)),
        'LAST: 15 REPS');
    expect(lastLineText(const LastPerformanceData(bestReps: 1)), 'LAST: 1 REP');
  });

  test('a hold: seconds below two minutes, then minutes', () {
    expect(_hold(45), 'LAST: 45 SEC');
    expect(_hold(119), 'LAST: 119 SEC');
    expect(_hold(120), 'LAST: 2 MIN');
    expect(_hold(150), 'LAST: 2 MIN 30 S');
  });

  test('nothing to say: no line, never a 0 and never the first set', () {
    expect(lastLineText(const LastPerformanceData()), isNull);
    expect(lastLineText(const LastPerformanceData(bestReps: 0, bestSeconds: 0)),
        isNull);
    expect(lastLineText(const LastPerformanceData(lastWeight: 0, lastReps: 8)),
        isNull);
  });

  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  testWidgets('the line is drawn, at 126 dp and text scale 2.0 too',
      (tester) async {
    await _pump(tester, const LastPerformanceData(bestSeconds: 150));
    expect(find.text('LAST: 2 MIN 30 S'), findsOneWidget,
        reason: 'a hold alone is data');
    expect(find.byKey(const Key('exercise-try-line')), findsNothing);
    await _pump(tester, const LastPerformanceData(lastReps: 8, bestReps: 15));
    expect(find.text('LAST: 15 REPS'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
