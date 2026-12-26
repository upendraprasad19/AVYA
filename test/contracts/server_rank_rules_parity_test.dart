// OI-538 Landing 4b-i: the app's rank inputs over the fixtures the server's
// port runs (supabase/functions/_shared/rank_rules_test.ts). One fixture per
// rule, both sides; a difference between the app and the cron is a defect.
//   - rank_gap_fixture.json: daysSinceLastWorkoutIst (ruling e)
//   - rank_weeks_fixture.json: rankServiceDaysOf / rankStampOf (decision 2),
//     the app_* columns (an unreadable stamp reads as absent in the app)
// Plus the write guard shouldSkipRankWrite (R5-A1), all four combinations.
// OI-538 Landing 4b-ii-a adds three shared fixtures:
//   - rank_ladder_fixture.json: kRankLadder / kRankGates, every field (the
//     TS test reads it against rank_engine.ts; replaces the hand mirror
//     test/rank_service/server_client_parity_test.dart)
//   - rank_eta_fixture.json: nextRankEta + nextRankBindingConstraint
//   - rank_unmet_gates_fixture.json: RankService._unmetGates (all open gates)
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/rank_ladder_data.dart';
import 'package:icanbefitter/core/services/rank_rules.dart';
import 'package:icanbefitter/core/services/rank_service.dart';

Map<String, dynamic> _fixture(String name) => jsonDecode(
        File('supabase/functions/_shared/testdata/$name').readAsStringSync())
    as Map<String, dynamic>;

void main() {
  test('rank_gap_fixture: daysSinceLastWorkoutIst', () {
    final cases = _fixture('rank_gap_fixture.json')['cases'] as List;
    expect(cases.length, greaterThanOrEqualTo(10));
    for (final c in cases.cast<Map<String, dynamic>>()) {
      expect(daysSinceLastWorkoutIst(c['last'], c['today'] as String),
          c['days'],
          reason: c['name'] as String);
    }
  });

  test('rank_weeks_fixture: rankServiceDaysOf + rankStampOf (app columns)',
      () {
    final cases = _fixture('rank_weeks_fixture.json')['cases'] as List;
    expect(cases.length, greaterThanOrEqualTo(10));
    for (final c in cases.cast<Map<String, dynamic>>()) {
      final now = DateTime.parse(c['now'] as String);
      final created = DateTime.tryParse(c['created_at'] as String);
      final stamp = c['onboarding_completed_at'];
      expect(rankServiceDaysOf(stamp, created, now), c['app_days'],
          reason: c['name'] as String);
      expect(rankStampOf(stamp) == null, c['app_stamp_absent'],
          reason: c['name'] as String);
      // Where the server can read the stamp, both sides agree to the day.
      if (c['server_days'] != null && c['app_stamp_absent'] == false) {
        expect(c['app_days'], c['server_days'], reason: c['name'] as String);
      }
    }
  });

  test('shouldSkipRankWrite: stamp absent always skips; otherwise only an '
      'unsettled restore with no last workout day', () {
    bool skip(bool absent, bool settled, bool noLast) => shouldSkipRankWrite(
        stampAbsent: absent,
        restoreSettled: settled,
        lastWorkoutAbsent: noLast);
    expect(skip(true, true, false), isTrue);
    expect(skip(true, false, false), isTrue);
    expect(skip(false, false, true), isTrue);
    expect(skip(false, false, false), isFalse);
    expect(skip(false, true, true), isFalse);
    expect(skip(false, true, false), isFalse);
  });

  RankGate gateOf(Map<String, dynamic> g) => RankGate(
        streakAtLeast: g['streakAtLeast'] as int?,
        totalWorkoutsAtLeast: g['totalWorkoutsAtLeast'] as int?,
        deploymentsCompleteAtLeast: g['deploymentsCompleteAtLeast'] as int?,
        minWeeksSinceSignup: g['minWeeksSinceSignup'] as int?,
        maxGapDays: g['maxGapDays'] as int?,
        completionRateMinimum: (g['completionRateMinimum'] as num?)?.toDouble(),
        completionRateWindowWeeks: g['completionRateWindowWeeks'] as int?,
      );

  test('rank_ladder_fixture: kRankLadder and kRankGates, every field', () {
    final rungs = (_fixture('rank_ladder_fixture.json')['rungs'] as List)
        .cast<Map<String, dynamic>>();
    expect(rungs.map((r) => r['code']), kRankLadder.map((e) => e.code));
    expect(kRankGates.keys.toSet(), rungs.map((r) => r['code']).toSet());
    for (final r in rungs) {
      final code = r['code'] as String;
      final e = rankByCode(code)!;
      expect(e.ordinal, r['ordinal'], reason: code);
      // OI-615: the name every server text prints (rank_engine.ts
      // rankDisplayName) is the app's displayName.
      expect(e.displayName, r['display_name'], reason: code);
      expect(e.minWeeks, r['min_weeks'], reason: code);
      expect(e.isTerminal, r['is_terminal'], reason: code);
      final g = kRankGates[code]!;
      final want = gateOf(r['gate'] as Map<String, dynamic>);
      expect(g.streakAtLeast, want.streakAtLeast, reason: code);
      expect(g.totalWorkoutsAtLeast, want.totalWorkoutsAtLeast, reason: code);
      expect(g.deploymentsCompleteAtLeast, want.deploymentsCompleteAtLeast,
          reason: code);
      expect(g.minWeeksSinceSignup, want.minWeeksSinceSignup, reason: code);
      expect(g.maxGapDays, want.maxGapDays, reason: code);
      expect(g.completionRateMinimum, want.completionRateMinimum,
          reason: code);
      expect(g.completionRateWindowWeeks, want.completionRateWindowWeeks,
          reason: code);
      // The rung's weeks and the gate's weeks agree on every rung that sets
      // one (the coach's `weeks` key reads either).
      if (g.minWeeksSinceSignup != null) {
        expect(e.minWeeks, g.minWeeksSinceSignup, reason: code);
      }
    }
  });

  test('rank_eta_fixture: nextRankEta + nextRankBindingConstraint', () {
    final cases = (_fixture('rank_eta_fixture.json')['cases'] as List)
        .cast<Map<String, dynamic>>();
    expect(cases.length, greaterThanOrEqualTo(12));
    for (final c in cases) {
      final name = c['name'] as String;
      final code = c['next_code'] as String;
      final weeks = c['weeks'] as int;
      final streak = c['streak'] as int;
      final eta = nextRankEta(
          nextCode: code, weeksSinceSignup: weeks, streakDays: streak);
      expect(eta?.days, c['days'], reason: name);
      expect(eta?.capped ?? false, c['capped'], reason: name);
      final g = kRankGates[code]!;
      final weeksOut = ((g.minWeeksSinceSignup ?? 0) - weeks).clamp(0, 1 << 30);
      final streakOut = ((g.streakAtLeast ?? 0) - streak).clamp(0, 1 << 30);
      expect(
          nextRankBindingConstraint(
              weeksOut: weeksOut,
              streakOut: streakOut,
              otherGatesOpen:
                  (c['other_gates_open'] as List).cast<String>().toList(),
              hasEta: eta != null),
          c['binding'],
          reason: name);
    }
  });

  test('rank_unmet_gates_fixture: the rule lists every open gate in order',
      () {
    final f = _fixture('rank_unmet_gates_fixture.json');
    final synthetic = {
      for (final e in (f['synthetic_gates'] as Map<String, dynamic>).entries)
        e.key: gateOf(e.value as Map<String, dynamic>),
    };
    final cases = (f['cases'] as List).cast<Map<String, dynamic>>();
    expect(cases.length, greaterThanOrEqualTo(15));
    for (final c in cases) {
      final name = c['name'] as String;
      final isSynthetic = c['synthetic'] == true;
      final gates = isSynthetic
          ? {...kRankGates, ...synthetic}
          : null;
      final args = (bool firstOnly) => RankService.instance.testUnmetGates(
            code: c['code'] as String,
            streak: c['streak'] as int,
            totalWorkouts: c['total_workouts'] as int,
            weeksSinceSignup: c['weeks'] as int,
            deploymentsComplete: c['deployments'] as int,
            daysSinceLastWorkout: c['gap'] as int?,
            completionRateOverride: (c['completion'] as num?)?.toDouble(),
            firstOnly: firstOnly,
            gates: gates,
          );
      final want = (c['expect_unmet'] as List).cast<String>();
      expect(args(false), want, reason: name);
      // The promotion walk stops at the first open gate.
      expect(args(true), want.isEmpty ? <String>[] : [want.first],
          reason: '$name (firstOnly)');
    }
  });
}
