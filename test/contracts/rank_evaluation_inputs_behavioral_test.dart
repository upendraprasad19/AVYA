// OI-538 Landing 4b-i (plan R5-A1 / A6-F1): `RankService.rankEvaluationInputs`
// over a real Hive user box. Weeks of service from the profile's onboarding
// stamp (else createdAt), the MCPO gap from progress.last_workout_date in
// whole IST days, and the write guard: no promotion is written while the
// stamp is absent / unreadable, or while the restore is unsettled and the last
// workout day is absent. Plus the source-order pin: in `evaluateAndPromote` the
// skip return comes before the first `.upsert(` and the user_profile update.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/day_rollover_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/rank_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/dev/simulation_service.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  late Directory tempDir;
  final now = DateTime.utc(2031, 6, 15, 12);
  const today = '2031-06-15';
  final createdAt = DateTime.utc(2031, 1, 1); // 23 weeks before now

  setUpAll(() async {
    tempDir = await setUpHiveForTests();
  });

  tearDownAll(() async {
    await tearDownHiveForTests(tempDir);
  });

  Future<RankEvaluationInputs> inputs({
    Object? stamp,
    Object? last,
    required bool settled,
  }) async {
    final box = HiveService.instance.userBox;
    await box.put('profile', {
      'name': 'T',
      if (stamp != null) 'onboarding_completed_at': stamp,
    });
    await box.put('progress', {
      'total_workouts_done': 3,
      if (last != null) 'last_workout_date': last,
    });
    return RankService.instance.rankEvaluationInputs(
        createdAt: createdAt,
        restoreSettled: settled,
        now: now,
        todayIst: today);
  }

  test('stamp present + last day present: weeks from the stamp, gap in IST days, '
      'write allowed settled or not', () async {
    for (final settled in [true, false]) {
      final r = await inputs(
          stamp: '2031-06-01T12:00:00Z', last: '2031-06-01', settled: settled);
      expect(r.skipReason, isNull, reason: 'settled=$settled');
      expect(r.weeksSinceSignup, 2);
      expect(r.daysSinceLastWorkout, 14);
    }
  });

  test('stamp present + last day absent: skipped only while the restore is unsettled',
      () async {
    final unsettled =
        await inputs(stamp: '2031-06-01T12:00:00Z', settled: false);
    expect(unsettled.skipReason, 'restore_unsettled_no_last_workout');
    expect(unsettled.daysSinceLastWorkout, isNull);
    final settled = await inputs(stamp: '2031-06-01T12:00:00Z', settled: true);
    expect(settled.skipReason, isNull);
  });

  test('stamp absent: never writes (createdAt weeks shown for display)', () async {
    for (final settled in [true, false]) {
      final r = await inputs(last: '2031-06-14', settled: settled);
      expect(r.skipReason, 'stamp_absent', reason: 'settled=$settled');
      expect(r.weeksSinceSignup, 23); // display from createdAt
    }
  });

  test('a malformed stamp reads as absent', () async {
    final r =
        await inputs(stamp: 'not-a-date', last: '2031-06-14', settled: true);
    expect(r.skipReason, 'stamp_absent');
  });

  test('a malformed or future last day is null (passes the gap) and counts as absent',
      () async {
    final bad = await inputs(
        stamp: '2031-06-01T12:00:00Z', last: '2031-6-14', settled: false);
    expect(bad.daysSinceLastWorkout, isNull);
    expect(bad.skipReason, 'restore_unsettled_no_last_workout');
    final future = await inputs(
        stamp: '2031-06-01T12:00:00Z', last: '2031-06-16', settled: true);
    expect(future.daysSinceLastWorkout, isNull);
    expect(future.skipReason, isNull);
  });

  test('evaluateAndPromote: the skip return precedes the first upsert and the '
      'user_profile update (presence only; the decision is the builder above)', () {
    final src = File('lib/core/services/rank_service.dart').readAsStringSync();
    final start = src.indexOf('Future<void> evaluateAndPromote()');
    final body = src.substring(start, src.indexOf('RankInfo getCurrentRank()'));
    final skip = body.indexOf('if (inputs.skipReason != null) {');
    expect(skip, greaterThan(0));
    // The return must sit INSIDE the skip block (a later `return;` is not it).
    final block = body.substring(skip, body.indexOf('\n      }\n', skip));
    expect(block.contains('return;'), isTrue, reason: block);
    final ret = skip + block.indexOf('return;');
    expect(body.indexOf('rankEvaluationInputs('), lessThan(skip));
    expect(ret, lessThan(body.indexOf('.upsert(')));
    expect(ret, lessThan(body.indexOf(".from('user_profile').update(")));
    // The write path passes NO restoreSettled, so the builder reads the real
    // marker (behavioral test below). The whole statement is pinned,
    // whitespace-insensitive: an added argument or `|| true` reddens it.
    final norm = body.replaceAll(RegExp(r'\s+'), '');
    expect(
        norm.contains('finalinputs=rankEvaluationInputs('
            'createdAt:DateTime.tryParse(user.createdAt));'),
        isTrue,
        reason: 'evaluateAndPromote must call the builder with createdAt only');
    expect(RegExp(r'rankEvaluationInputs\(').allMatches(body).length, 1);
  });

  test('B-pass seat B F3: with no restoreSettled argument the builder reads the '
      'real marker; unset + no last day = skipped', () async {
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    final box = HiveService.instance.userBox;
    await box.put('profile', {
      'name': 'T',
      'onboarding_completed_at': '2031-06-01T12:00:00Z',
    });
    await box.put('progress', {'total_workouts_done': 3});
    final r = RankService.instance.rankEvaluationInputs(
        createdAt: createdAt, now: now, todayIst: today);
    expect(SyncService.instance.restoreSettledForCurrentUser, isFalse);
    expect(r.skipReason, 'restore_unsettled_no_last_workout');
  });

  test('B-pass seat B F1: the post-restore heal re-runs the rank evaluation '
      'once (fresh device: the splash run was skipped before the restore)',
      () async {
    var calls = 0;
    DayRolloverObserver.debugRankCatchUp = () async => calls++;
    addTearDown(() => DayRolloverObserver.debugRankCatchUp = null);
    DayRolloverObserver.instance.reckonAndNotifyAfterRestore();
    await DayRolloverObserver.debugLastEnsure;
    await DayRolloverObserver.debugLastRankCatchUp;
    expect(calls, 1);
  });

  test('B-pass seat B F1: the rollover (run after a foreground restore) fires '
      'the catch-up unawaited, after the phase ensure (presence)', () {
    final src = File('lib/core/services/day_rollover_service.dart')
        .readAsStringSync();
    final body = src.substring(src.indexOf('Future<void> _doRolloverWithRef('));
    // `_later` never awaits: at once, or a random moment after midnight (2b).
    final ensure = body.indexOf("unawaited(_runEnsure(site: 'rollover'))");
    final rank = body.indexOf(
        '_later(spread ? rankSpread : Duration.zero, _runRankCatchUp)');
    expect(ensure, isNonNegative);
    expect(rank, greaterThan(ensure));
    expect(src.contains('await _runRankCatchUp('), isFalse);
  });

  test('R5-A6: the dev year-sim stamps the journey start, so its weeks run from it '
      'and its evaluations are not skipped', () async {
    final start = DateTime.utc(2031, 6, 1);
    final prof = SimulationService.journeyResetProfile({'name': 'T'}, start);
    final box = HiveService.instance.userBox;
    await box.put('profile', prof);
    // the sim writes last_workout_date before each weekly evaluation
    await box.put('progress', {'last_workout_date': '2031-06-08'});
    final r = RankService.instance.rankEvaluationInputs(
        createdAt: DateTime.utc(2030, 1, 1), // a long-lived dev account
        restoreSettled: false,
        now: DateTime.utc(2031, 6, 9),
        todayIst: '2031-06-09');
    expect(r.skipReason, isNull);
    expect(r.weeksSinceSignup, 1);
    expect(prof['current_rank_code'], 'SD2');
  });
}
