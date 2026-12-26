// The days before today on the REAL Nutrition screen and real Hive
// (docs/plans/meal-history-by-day.md, task 6): goes red when the section or
// the wrapper that resets it is taken off the screen. One boot per file, see
// test/helpers/real_screen_boot.dart.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/nutrition/providers/meals_by_day_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/screens/nutrition_screen.dart';

import '../../helpers/one_forecast_fixture.dart';
import '../../helpers/real_screen_boot.dart';

Map<String, dynamic> _meal(String day, String food, int kcal) => {
      'id': 'nlog_${day}_lunch_aaaaaaaa',
      'log_key': 'nlog_${day}_lunch_aaaaaaaa',
      'date': day,
      'meal_type': 'lunch',
      'total_calories': kcal,
      'total_protein': 20,
      'total_carbs': 50,
      'total_fat': 10,
      'total_fiber': 4,
      'created_at': '${day}T07:00:00.000Z',
      'items': [
        {
          'name': food, 'quantity_g': 100.0, 'calories': kcal, 'protein': 20,
          'carbs': 50, 'fat': 10, 'fiber': 4,
        },
      ],
    };

void main() {
  final rig = RealScreenBoot('meals_by_day_screen_');
  rig.install();

  // Years ahead of the real clock, never the day this file was written: a
  // reader that asks the device clock then finds no meal on any day (5d1e7c).
  setUp(() => setTestClockTo(DateTime.utc(2031, 3, 5, 20)));
  tearDown(resetTestClock);

  testWidgets('one step back shows yesterday while the ring stays on today; '
      'LOG FOOD and a hidden tab both go back to today', (tester) async {
    final visible = ValueNotifier(true);
    await rig.boot(
      tester,
      home: ValueListenableBuilder<bool>(
        valueListenable: visible,
        builder: (_, on, child) => TickerMode(enabled: on, child: child!),
        child: const NutritionScreen(),
      ),
      profile: kPlanOnlyState.profile,
      // Wide enough for today's own card in the square test font.
      size: const Size(430, 9000),
    );
    unawaited(HiveService.instance.nutritionBox.putAll({
      for (final m in [
        _meal('2031-03-06', 'Poha today', 613),
        _meal('2031-03-05', 'Rajma yesterday', 847),
      ])
        m['id'] as String: m,
    }));
    await rig.settle(tester);
    final c = rig.containerOf(tester, find.byType(NutritionScreen));
    c.invalidate(dailyNutritionProvider);
    await rig.settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Poha today'), findsOneWidget);
    expect(find.text('613'), findsOneWidget, reason: 'the ring');

    Future<void> back() async {
      await tester.tap(find.byTooltip('Day before'));
      await rig.settle(tester);
      expect(find.text("YESTERDAY'S MEALS"), findsOneWidget);
      expect(find.text('Rajma yesterday'), findsOneWidget);
      expect(find.text('Poha today'), findsNothing);
      expect(find.text('613'), findsOneWidget, reason: 'the ring is today');
    }

    await back();
    visible.value = false;
    await rig.settle(tester);
    expect(c.read(mealsViewDayProvider), isNull);
    visible.value = true;
    await rig.settle(tester);
    expect(find.text('Poha today'), findsOneWidget);

    await back();
    await tester.tap(find.text('LOG FOOD'));
    await rig.settle(tester);
    expect(c.read(mealsViewDayProvider), isNull);
  });
}
