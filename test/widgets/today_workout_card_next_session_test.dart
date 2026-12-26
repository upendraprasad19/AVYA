// OI-769: Home's rest day says when the next session is.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/home/widgets/today_workout_card.dart';

void main() {
  const label = 'NEXT · WED 14 JUL · FULL BODY A';

  Future<void> pump(WidgetTester tester,
          {required bool rest, String? next = label, double width = 360, double scale = 1}) =>
      tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: SingleChildScrollView(
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: width,
                  child: TodayWorkoutCard(
                      workoutName: rest ? 'RECOVERY' : 'LEGS', isRestDay: rest, nextSession: next, onStart: () {}),
                ),
              ),
            ),
          ),
        ),
      ));

  testWidgets('a rest day carries the line, in every room', (tester) async {
    for (final width in [300.0, 360.0, 480.0]) {
      for (final scale in [1.0, 1.6, 2.0]) {
        await pump(tester, rest: true, width: width, scale: scale);
        expect(tester.takeException(), isNull, reason: '$width at $scale');
        expect(find.text(label), findsOneWidget);
      }
    }
  });

  testWidgets('nothing without a next session, and nothing on a training day', (tester) async {
    await pump(tester, rest: true, next: null);
    expect(find.textContaining('NEXT'), findsNothing);
    await pump(tester, rest: false);
    expect(find.textContaining('NEXT'), findsNothing);
  });
}
