// OI-427: the Clean Eater tile ("Log meals every day for a week") had no rule, so nobody could earn it.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/badge_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/shared/models/achievement_badge.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  test('every badge has exactly one rule', () {
    final src = File('lib/core/services/badge_service.dart').readAsStringSync();
    for (final id in BadgeId.values) {
      expect(RegExp('tryUnlock\\(BadgeId\\.${id.name},').allMatches(src).length, 1, reason: id.name);
    }
  });

  group('seven days in a row', () {
    List<String> days(int from, int n) => [for (var i = 0; i < n; i++) '2026-0${3 + (from + i - 1) ~/ 31}-${((from + i - 1) % 31 + 1).toString().padLeft(2, '0')}'];
    bool week(Iterable<String> d) => BadgeService.sevenDaysInARow(d);
    test('seven, over the end of a month too, in any order', () {
      expect(week(days(1, 7)), isTrue);
      expect(week(days(28, 7).reversed), isTrue, reason: '28 March to 3 April');
    });
    test('six, or seven with a gap, are no week', () {
      expect(week(days(1, 6)), isFalse);
      expect(week([...days(1, 3), ...days(5, 4)]), isFalse);
      expect(week(const []), isFalse);
      expect(week(const ['nonsense']), isFalse);
    });
  });

  group('with logged meals', () {
    late Directory dir;
    final now = DateTime.now();
    setUp(() async => dir = await setUpHiveForTests());
    tearDown(() async => tearDownHiveForTests(dir));

    Future<void> meal(int daysAgo) {
      final day = istDateStr(now.subtract(Duration(days: daysAgo)));
      return HiveService.instance.nutritionBox.put('nlog_${day}_$daysAgo', {
        'date': day,
        'meal_type': 'lunch',
        'total_calories': 500,
        'items': [
          {'name': 'Dal', 'calories': 500}
        ],
      });
    }

    bool earned() => BadgeService.instance.checkAll().contains(BadgeId.nutritionWeek);

    test('the seventh day earns it, and it is given once', () async {
      for (var i = 6; i >= 1; i--) {
        await meal(i);
      }
      expect(earned(), isFalse, reason: 'six days');
      await meal(0);
      expect(earned(), isTrue);
      expect(earned(), isFalse, reason: 'already held');
      final tile = BadgeService.instance.getAllWithStatus().firstWhere((b) => b.id == BadgeId.nutritionWeek);
      expect(tile.isUnlocked, isTrue);
    });

    test('a week with a day missing does not', () async {
      for (final i in [7, 6, 5, 4, 2, 1, 0]) {
        await meal(i);
      }
      expect(earned(), isFalse);
    });
  });
}
