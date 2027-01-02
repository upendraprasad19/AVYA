// AS6d-1 (plan docs/plans/athlete-state-as6d-review-safety.md): the app's safety
// rule of the Progress Review (review_safety.dart over age_years.dart,
// weight_trend.dart, goal_forecast.dart and calorie_safety.dart) and its server
// port (_shared/review_safety.ts, age_years.ts, weight_trend.ts) give the same
// answers over ONE fixture, which _shared/review_safety_test.ts reads too.
//
// Run: TZ=Asia/Kolkata flutter test test/contracts/review_safety_parity_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/age_years.dart';
import 'package:icanbefitter/core/utils/weight_change.dart';
import 'package:icanbefitter/core/utils/weight_trend.dart';
import 'package:icanbefitter/features/profile/services/goal_change_stamp.dart';
import 'package:icanbefitter/features/profile/services/review_safety.dart';

void main() {
  final fixture = jsonDecode(File(
          'supabase/functions/_shared/testdata/review_safety_fixture.json')
      .readAsStringSync()) as Map<String, dynamic>;
  final today = fixture['today'] as String;
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();
  final trends = (fixture['trends'] as List).cast<Map<String, dynamic>>();

  // A weight that is no number never reaches the list the app builds.
  List<(String, double)> rows(Map<String, dynamic> c) => weighIns([
        for (final w in (c['weigh'] as List).cast<List>())
          if (w[1] is num && (w[1] as num) > 0)
            (w[0] as String, (w[1] as num).toDouble()),
      ]);
  List<String> flags(Map<String, dynamic> profile, Map<String, dynamic> c) =>
      reviewSafetyFlags(profile, rows(c),
          todayKey: today, sinceKey: c['since'] as String?);

  test('the fixture shows every flag alone and none', () {
    final alone = {
      for (final c in cases)
        if ((c['expected'] as List).length < 2)
          (c['expected'] as List).firstOrNull,
    };
    expect(alone, {
      null, 'age_unknown', 'minor', 'safety_unknown', //
      'underweight_now', 'underweight_target',
    });
    expect({for (final t in trends) t['movement']},
        {for (final m in WeightMovement.values) m.name});
  });

  for (final c in cases) {
    test('flags: ${c['name']}', () {
      expect(flags(c['profile'] as Map<String, dynamic>, c),
          unorderedEquals(c['expected'] as List));
    });
  }

  for (final c in trends) {
    test('trend: ${c['name']}', () {
      final t = weightTrend(rows(c),
          todayKey: today, sinceKey: c['since'] as String?);
      expect(t.kgPerWeek, c['kgPerWeek']);
      expect(weightMovementOf(t).name, c['movement']);
      expect(flags(cases.first['profile'] as Map<String, dynamic>, c),
          c['rapidLoss'] == true ? ['rapid_loss'] : isEmpty);
    });
  }

  // AS6d-2: the server reads the day of `goal_changed_at` as the app does.
  for (final d in (fixture['days'] as List).cast<List>()) {
    test('the day of ${jsonEncode(d[0])}', () {
      expect(goalChangeDayKey({kGoalChangedAtKey: d[0]}), d[1]);
    });
  }

  test('29 February, as the server', () {
    expect(ageYearsOn('2008-02-29', DateTime.utc(2026, 2, 28)), 17);
    expect(ageYearsOn('2008-02-29', DateTime.utc(2026, 3, 1)), 18);
    expect(ageYearsOn('2008-02-29', DateTime.utc(2028, 2, 28)), 19);
    expect(ageYearsOn('2008-02-29', DateTime.utc(2028, 2, 29)), 20);
  });

  test('a day key that is none: nothing is known', () {
    expect(
        reviewSafetyFlags(cases.first['profile'] as Map<String, dynamic>,
            const [], todayKey: 'today'),
        ['age_unknown', 'safety_unknown']);
  });
}
