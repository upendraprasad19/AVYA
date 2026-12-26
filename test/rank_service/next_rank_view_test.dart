// OI-538 Landing 4b-ii-a: `RankService.nextRankView` (the coach's next rank)
// and the rule walk it shares with the promotion (`_unmetGates`), over a real
// Hive user box. The view is the chip's number (`nextRankEta`, the same
// inputs as `getNextRank`) plus the rule's other open gates; a read failure is
// `NextRankFailed`, never "top rank".
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/rank_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await setUpHiveForTests();
  });

  tearDownAll(() async {
    await tearDownHiveForTests(tempDir);
  });

  tearDown(() {
    RankService.debugBeforeNextRankViewRead = null;
    RankService.debugDisplayStreakOverride = null;
    RankService.debugCompletionRateProvider = null;
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
  });

  /// Seeds the profile (rank code, onboarding stamp [daysAgo] days back) and
  /// progress. [lastWorkout] true writes yesterday's IST date.
  Future<void> seed({
    Object? code = 'SD2',
    int? daysAgo,
    bool lastWorkout = true,
    Object? totalWorkouts = 3,
  }) async {
    final box = HiveService.instance.userBox;
    final now = DateTime.now().toUtc();
    await box.put('profile', {
      'name': 'T',
      if (code != null) 'current_rank_code': code,
      if (daysAgo != null)
        'onboarding_completed_at':
            now.subtract(Duration(days: daysAgo, hours: 1)).toIso8601String(),
    });
    await box.put('progress', {
      'total_workouts_done': totalWorkouts,
      if (lastWorkout)
        'last_workout_date':
            istDateStr(now.subtract(const Duration(days: 1))),
    });
  }

  group('_unmetGates (through testUnmetGates)', () {
    test('firstOnly stops before the completion read; the full walk reads it '
        'once', () {
      var calls = 0;
      double provider(int w) {
        calls++;
        return 0.5;
      }

      final first = RankService.instance.testUnmetGates(
          code: 'MCPO',
          weeksSinceSignup: 52,
          daysSinceLastWorkout: 20,
          completionRateProvider: provider,
          firstOnly: true);
      expect(first, ['gap']);
      expect(calls, 0);
      final all = RankService.instance.testUnmetGates(
          code: 'MCPO',
          weeksSinceSignup: 52,
          daysSinceLastWorkout: 20,
          completionRateProvider: provider);
      expect(all, ['gap', 'completion']);
      expect(calls, 1);
    });

    test('the promotion walk (_qualifies, firstOnly) never reads completion '
        'once an earlier gate failed (B-pass seat A F1)', () {
      var calls = 0;
      double provider(int w) {
        calls++;
        throw StateError('scan failed');
      }

      // Every sailor gate met up to MCPO; MCPO's gap gate fails (20 > 14), so
      // the walk stops at CPO before MCPO's completion read. A throwing read
      // that ran would escape here.
      expect(
          RankService.instance.testQualifiedRankCode(
              streak: 60,
              weeksSinceSignup: 52,
              deploymentsComplete: 3,
              daysSinceLastWorkout: 20,
              completionRateProvider: provider),
          'CPO');
      expect(calls, 0);
    });

    test('the provider wins over the override', () {
      expect(
          RankService.instance.testUnmetGates(
              code: 'SubLt',
              weeksSinceSignup: 104,
              completionRateOverride: 0.1,
              completionRateProvider: (_) => 0.9),
          isEmpty);
      expect(
          RankService.instance.testUnmetGates(
              code: 'SubLt',
              weeksSinceSignup: 104,
              completionRateOverride: 0.9,
              completionRateProvider: (_) => 0.1),
          ['completion']);
    });

    test('a completion read that throws: the view lists completion; the '
        'promotion walk lets it propagate', () {
      double boom(int w) => throw StateError('scan failed');
      expect(
          RankService.instance.testUnmetGates(
              code: 'MCPO',
              weeksSinceSignup: 52,
              completionRateProvider: boom,
              catchCompletion: true),
          ['completion']);
      expect(
          () => RankService.instance.testUnmetGates(
              code: 'MCPO',
              weeksSinceSignup: 52,
              completionRateProvider: boom),
          throwsStateError);
      expect(
          () => RankService.instance.testQualifiedRankCode(
              streak: 60,
              weeksSinceSignup: 52,
              deploymentsComplete: 3,
              completionRateProvider: boom),
          throwsStateError);
    });
  });

  group('nextRankView', () {
    test('top rank: NextRankTop', () async {
      await seed(code: 'Capt', daysAgo: 30);
      expect(RankService.instance.nextRankView(), isA<NextRankTop>());
    });

    test('a read that throws: NextRankFailed, never top', () async {
      await seed(daysAgo: 30);
      RankService.debugBeforeNextRankViewRead =
          () => throw StateError('read failed');
      expect(RankService.instance.nextRankView(), isA<NextRankFailed>());
    });

    test('an unknown or non-String stored code reads as SD2 (next SD1)',
        () async {
      for (final code in [42, 'XX', null]) {
        await seed(code: code, daysAgo: 30);
        final v = RankService.instance.nextRankView();
        expect(v, isA<NextRankReady>(), reason: '$code');
        expect((v as NextRankReady).entry.code, 'SD1', reason: '$code');
      }
    });

    test('the streak hand-off: the snapshot\'s walked streak, not the repo\'s',
        () async {
      await seed(daysAgo: 15);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      final handed =
          RankService.instance.nextRankView(streakDays: 9) as NextRankReady;
      expect(handed.streak, 9);
      expect(handed.daysUntilEligible, isNull);
      expect(handed.bindingConstraint, isNull);
      expect(handed.otherGatesOpen, isEmpty);
      // The Hive box holds no workouts: the repo's streak is 0.
      final repo = RankService.instance.nextRankView() as NextRankReady;
      expect(repo.streak, 0);
      expect(repo.daysUntilEligible, 13); // ceil(7 * 1.75)
      expect(repo.bindingConstraint, 'streak_days');
      expect(repo.weeks, 2);
      expect(repo.walkWeeks, 2);
      expect(repo.inputsNotReady, isFalse);
      expect(repo.inputsNotReadyReason, isNull);
    });

    test('stamp absent: weeks null, the walk\'s 0, reason stamp_absent',
        () async {
      await seed();
      final v = RankService.instance.nextRankView(streakDays: 0)
          as NextRankReady;
      expect(v.weeks, isNull);
      expect(v.walkWeeks, 0);
      expect(v.daysUntilEligible, 13); // the chip's number, flagged
      expect(v.inputsNotReady, isTrue);
      expect(v.inputsNotReadyReason, 'stamp_absent');
    });

    test('restore unsettled with no last workout day: restore_unsettled',
        () async {
      await seed(daysAgo: 30, lastWorkout: false);
      final v = RankService.instance.nextRankView(streakDays: 3)
          as NextRankReady;
      expect(v.inputsNotReadyReason, 'restore_unsettled');
      await seed(daysAgo: 30);
      final withLastDay = RankService.instance.nextRankView(streakDays: 3)
          as NextRankReady;
      expect(withLastDay.inputsNotReadyReason, isNull);
    });

    test('MCPO: a completion read that throws is listed open; the view '
        'still gives the chip\'s number', () async {
      await seed(code: 'CPO', daysAgo: 40 * 7);
      // The seam reaches the rule: a passing rate leaves nothing open (the
      // repo's own read over an empty box would list completion).
      RankService.debugCompletionRateProvider = (_) => 0.9;
      expect((RankService.instance.nextRankView(streakDays: 0)
              as NextRankReady)
          .otherGatesOpen, isEmpty);
      RankService.debugCompletionRateProvider =
          (_) => throw StateError('scan failed');
      final v = RankService.instance.nextRankView(streakDays: 0);
      expect(v, isA<NextRankReady>());
      final r = v as NextRankReady;
      expect(r.entry.code, 'MCPO');
      expect(r.daysUntilEligible, 12 * 7); // 52 - 40 weeks
      expect(r.otherGatesOpen, ['completion']);
    });

    test('MCPO: gap and completion both listed (the full walk)', () async {
      await seed(code: 'CPO', daysAgo: 53 * 7, lastWorkout: false);
      await HiveService.instance.userBox.put('progress', {
        'total_workouts_done': 3,
        'last_workout_date': istDateStr(
            DateTime.now().toUtc().subtract(const Duration(days: 20))),
      });
      RankService.debugCompletionRateProvider = (_) => 0.5;
      final r = RankService.instance.nextRankView(streakDays: 0)
          as NextRankReady;
      expect(r.otherGatesOpen, ['gap', 'completion']);
      expect(r.bindingConstraint, 'gap');
      expect(r.daysUntilEligible, isNull);
    });

    test('PO: deployments open beside the chip\'s number', () async {
      await seed(code: 'LS', daysAgo: 12 * 7 + 1);
      final v = RankService.instance.nextRankView(streakDays: 30)
          as NextRankReady;
      expect(v.entry.code, 'PO');
      expect(v.daysUntilEligible, isNull);
      expect(v.otherGatesOpen, ['deployments']);
      expect(v.bindingConstraint, 'deployments');
      expect(v.deployments, 0);
    });

    test('property grid: the view\'s days equal the chip\'s for the same '
        'streak and stamp', () async {
      for (final code in ['SD2', 'SD1', 'LS', 'PO', 'CPO']) {
        for (final daysAgo in [0, 6, 7, 30, 100, 400]) {
          await seed(code: code, daysAgo: daysAgo);
          for (final streak in [0, 1, 6, 7, 13, 29, 30, 49, 50, 80]) {
            RankService.debugDisplayStreakOverride = streak;
            final chip = RankService.instance.getNextRank();
            final view = RankService.instance.nextRankView(streakDays: streak)
                as NextRankReady;
            final why = '$code / $daysAgo days / streak $streak';
            expect(view.entry.code, chip!.entry.code, reason: why);
            expect(view.daysUntilEligible, chip.daysUntilEligible,
                reason: why);
          }
        }
      }
    });
  });

  group('totalWorkoutsDone', () {
    test('any stored number is truncated; anything else is 0', () async {
      for (final (stored, want) in [
        (12, 12),
        (12.0, 12),
        (12.7, 12),
        ('x', 0),
        (null, 0),
      ]) {
        await seed(totalWorkouts: stored);
        expect(RankService.instance.totalWorkoutsDone(), want,
            reason: '$stored');
      }
    });
  });
}
