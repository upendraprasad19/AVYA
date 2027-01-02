// d7a3f0: the coach's "calories above maintenance" notice counted days on which
// a fat-loss user ate exactly their target, where the least the app plans holds
// that target above the TDEE. Real rows, the real detector.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/services/pattern_detector.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  late Directory tmp;
  setUp(() async => tmp = await setUpHiveForTests());
  tearDown(() => tearDownHiveForTests(tmp));

  /// The notice after a week of [kcal] a day.
  Future<String?> notice(double kcal,
      {num? tdee = 1096, num? target = 1200, String goal = 'lose_fat'}) async {
    await HiveService.instance.userBox.put('profile', {
      'primary_goal': goal,
      'tdee': ?tdee,
      'daily_calories': ?target,
    });
    for (var n = 0; n < 7; n++) {
      final day = istDateStr(DateTime.now().subtract(Duration(days: n)));
      await HiveService.instance.nutritionBox
          .put('nlog_$day', {'date': day, 'total_calories': kcal});
    }
    final hits = PatternDetector.instance
        .analyze()
        .where((i) => i.patternId == 'goal_drift');
    return hits.isEmpty ? null : hits.single.coachNotice;
  }

  // A woman of 45, 40 kg, 145 cm, a desk job, on a Cut: the formula says 1,096,
  // the least the app plans is 1,200.
  test('the target is above the TDEE: keeping to it is no drift', () async {
    expect(await notice(1200), isNull);
    expect(await notice(1150), isNull);
    expect(await notice(1201), contains('7 of last 7 days'));
  });

  test('the usual case and a profile without a target: above the TDEE, as '
      'before', () async {
    expect(await notice(2101, tdee: 2100, target: 1700),
        contains('7 of last 7 days'));
    expect(await notice(2100, tdee: 2100, target: 1700), isNull);
    for (final none in <num?>[null, 0]) {
      expect(await notice(2101, tdee: 2100, target: none), isNotNull);
      expect(await notice(2100, tdee: 2100, target: none), isNull);
    }
    expect(await notice(3000, tdee: null), isNull);
    expect(await notice(3000, goal: 'build_muscle'), isNull);
  });
}
