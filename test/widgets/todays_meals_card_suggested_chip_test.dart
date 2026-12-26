import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/nutrition/widgets/todays_meals_card.dart';
import 'package:icanbefitter/features/nutrition/providers/diet_plan_provider.dart';
import '../helpers/large_text.dart';

void main() {
  testWidgets('planned-only slot shows a SUGGESTED chip, not a bare eyebrow',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TodaysMealsCard(
            meals: const [],
            plannedSlots: {
              'breakfast': const PlannedSlot(
                slot: 'breakfast',
                summary: 'Oats + banana',
                calories: 320,
                protein: 12,
                firstFoodName: 'Oats',
              ),
            },
          ),
        ),
      ),
    );
    expect(find.text('SUGGESTED'), findsOneWidget,
        reason:
            'obs 7 — a diet-plan hint must read as a suggestion, not a logged entry');
  });

  testWidgets(
      'large text on a 320-wide phone: the planned-meal heading and + LOG stay inside the screen (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TodaysMealsCard(
              meals: const [],
              plannedSlots: {
                'breakfast': const PlannedSlot(
                  slot: 'breakfast',
                  summary: 'Oats + banana',
                  calories: 320,
                  protein: 12,
                  firstFoodName: 'Oats',
                ),
              },
            ),
          ),
        ),
      );
    });
    expect(reports, isEmpty, reason: reports.join('\n'));
    final log = find.text('+ LOG');
    expect(log, findsWidgets);
    expect(textsPastTheEdge(tester), isEmpty);
    // the heading and the + LOG never draw over each other
    final head = find.textContaining('BREAKFAST');
    expect(head, findsWidgets);
    expect(
        tester.getRect(head.first).overlaps(tester.getRect(log.first)), isFalse);
    expect(tester.getBottomRight(log.first).dx, lessThanOrEqualTo(320));
  });
}
