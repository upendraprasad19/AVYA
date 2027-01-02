// A day in the coach's plan previews: a new one, one that replaces another, and
// one that is done and stays.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/features/ai_coach/services/regenerate_plan_planner.dart';
import 'package:icanbefitter/features/ai_coach/widgets/diff_preview/diff_day_header.dart';
import 'package:icanbefitter/features/ai_coach/widgets/diff_preview/phase_note.dart';
import 'package:icanbefitter/features/ai_coach/widgets/diff_preview/plan_day_card.dart';

void main() {
  Future<void> show(WidgetTester t, {bool replacing = false, bool done = false}) =>
      t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PlanDayCard(RegeneratePlanDay(
            date: '2027-01-04',
            workoutName: 'Push Day',
            exercises: const [
              RegeneratePlanExercise(name: 'Bench Press', sets: 3, repsOrDuration: '8-10'),
            ],
            replacing: replacing,
            willSkip: done,
          )),
        ),
      ));

  const row = '• Bench Press  3 × 8-10';
  const stays = 'Already completed — keeping the original workout.';
  DiffBadge badge(WidgetTester t) => t.widget(find.byType(DiffBadge));
  BoxDecoration box(WidgetTester t) => t
      .widget<Container>(find
          .descendant(of: find.byType(PlanDayCard), matching: find.byType(Container))
          .first)
      .decoration! as BoxDecoration;

  testWidgets('a new day: its date, its name and its exercises, no badge',
      (t) async {
    await show(t);
    expect(find.text(phaseDayLabel('2027-01-04')), findsOneWidget);
    expect(find.text('Push Day'), findsOneWidget);
    expect(find.text(row), findsOneWidget);
    expect(find.byType(DiffBadge), findsNothing);
    expect(box(t).border, isNull);
  });

  testWidgets('a day that replaces another says so', (t) async {
    await show(t, replacing: true);
    expect((badge(t).label, badge(t).color), ('REPLACES', AppColors.proGold));
    expect(find.text(row), findsOneWidget);
  });

  testWidgets('a done day stays: no exercises of the new plan, also when both '
      'are true', (t) async {
    await show(t, replacing: true, done: true);
    expect(badge(t).label, 'SKIP (DONE)');
    expect(find.text(stays), findsOneWidget);
    expect(find.text(row), findsNothing);
    expect(box(t).border, isNotNull);
  });
}
