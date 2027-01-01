// OI-427: the Clean Eater tile ("Log meals every day for a week") had no rule, so nobody could earn it.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/badge_service.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/services/induction_service.dart';
import 'package:icanbefitter/shared/models/achievement_badge.dart';

import '../helpers/hive_test_setup.dart';

List<BadgeId> _check({required int weeks}) => BadgeService.instance.checkAndUnlock(
      totalWorkouts: 0,
      totalPrs: 0,
      currentStreakWeeks: weeks,
      weightLogCount: 0,
      phase1Complete: false,
      hasChattedWithAI: false,
      hasCustomExercise: false,
      hasFoodWeek: false,
    );

void main() {
  test('every badge has exactly one rule', () {
    final src = File('lib/core/services/badge_service.dart').readAsStringSync();
    for (final id in BadgeId.values) {
      expect(RegExp('tryUnlock\\(BadgeId\\.${id.name},').allMatches(src).length, 1, reason: id.name);
    }
  });

  test('a tile that names a number is earned at that number', () async {
    final dir = await setUpHiveForTests();
    addTearDown(() => tearDownHiveForTests(dir));
    // Below the number: nothing. At it: the tile, whose words hold the same number.
    for (final (id, number, words, at) in <(BadgeId, int, String, List<BadgeId> Function(int))>[
      (BadgeId.streak4Weeks, 4, 'for 4 weeks', (n) => _check(weeks: n)),
      (BadgeId.streak8Weeks, 8, 'for 8 weeks', (n) => _check(weeks: n)),
      (BadgeId.streak12Weeks, 12, 'for 12 weeks', (n) => _check(weeks: n)),
    ]) {
      expect(at(number - 1), isNot(contains(id)), reason: '${id.name} at ${number - 1}');
      expect(at(number), contains(id), reason: '${id.name} at $number');
      final tile = BadgeService.instance.getAllWithStatus().firstWhere((b) => b.id == id);
      expect(tile.description, contains(words));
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

    // OI-696: the push and Profile said 50 workouts while the badge waited for days this phone does not hold.
    test('the workout badges read the lifetime total, and the days on this phone when they are more', () async {
      Future<void> total(Object? n) => HiveService.instance.userBox.put('progress', {'total_workouts_done': n});
      bool has(BadgeId id) => BadgeService.instance.getAllWithStatus().firstWhere((b) => b.id == id).isUnlocked;
      Future<void> days(int n) async {
        for (var i = 1; i <= n; i++) {
          final d = '2026-11-${i.toString().padLeft(2, '0')}';
          await HiveService.instance.workoutBox.put('wlog_$d', {'type': 'workout_log', 'date': d});
        }
      }

      await days(3);
      await total(9);
      BadgeService.instance.checkAll();
      expect([has(BadgeId.firstWorkout), has(BadgeId.workouts10)], [true, false]);
      await total(10);
      BadgeService.instance.checkAll();
      expect([has(BadgeId.workouts10), has(BadgeId.workouts50)], [true, false], reason: '10 in all, 3 on this phone');
      await total(50.0);
      BadgeService.instance.checkAll();
      expect(has(BadgeId.workouts50), isTrue);
    });

    test('more days on this phone than the total: the days count', () async {
      for (var i = 1; i <= 10; i++) {
        final d = '2026-11-${i.toString().padLeft(2, '0')}';
        await HiveService.instance.workoutBox.put('wlog_$d', {'type': 'workout_log', 'date': d});
      }
      // A stored value that is no number stops no other badge.
      for (final bad in <Object?>[double.nan, 'many', null, 9]) {
        await HiveService.instance.configBox.delete('unlockedBadges');
        await HiveService.instance.userBox.put('progress', {'total_workouts_done': bad});
        expect(BadgeService.instance.checkAll(), contains(BadgeId.workouts10), reason: '$bad');
      }
    });

    test("Coach's Pet is for a message to the coach, not for signing up", () async {
      bool pet() => BadgeService.instance.checkAll().contains(BadgeId.aiCoachChat);
      final coach = HiveService.instance.coachBox;
      await InductionService.instance.recordCommitment();
      await InductionService.instance.completeInduction();
      await coach.put('coaching_notes', {'notes': 'x'});
      await coach.put('greeting', {'user_message': '', 'ai_response': 'Bridge here.'});
      expect(pet(), isFalse);
      // What a restore brings back beside the chat.
      for (final channel in ['app_event', 'food_text_analysis', 'scan_meal', 'cart_auditor', 'weekly_report']) {
        await coach.put('r_$channel', {'user_message': '2 rotis and dal', 'ai_response': '', 'channel': channel, 'source': 'cloud_restore'});
      }
      expect(pet(), isFalse, reason: 'a scan and an app event are no chat');
      await coach.put('m0', {'user_message': '  ', 'ai_response': ''});
      expect(pet(), isFalse, reason: 'an empty message');
      await coach.put('m1', {'user_message': 'Hello', 'ai_response': ''});
      expect(pet(), isTrue);
    });

    test('a week long ago earns it too', () async {
      for (var i = 66; i >= 60; i--) {
        await meal(i);
      }
      expect(earned(), isTrue);
    });

    test('a check that cannot read its data says nothing and throws nothing', () async {
      await HiveService.instance.userBox.put('progress', 'nonsense');
      final reported = <String?>[];
      ErrorTelemetry.debugOnRecordNonFatalForTests = (e, st, {required reason, extra}) => reported.add(reason);
      addTearDown(() => ErrorTelemetry.debugOnRecordNonFatalForTests = null);
      for (var i = 0; i < 3; i++) {
        expect(BadgeService.instance.checkAll(), isEmpty);
      }
      expect(reported, ['badge_check'], reason: 'the card on Profile asks again on every rebuild');
    });

    test('a week with a day missing does not', () async {
      for (final i in [7, 6, 5, 4, 2, 1, 0]) {
        await meal(i);
      }
      expect(earned(), isFalse);
    });
  });
}
