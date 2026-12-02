// OI-538 Landing 4b-i: the app's rank inputs over the fixtures the server's
// port runs (supabase/functions/_shared/rank_rules_test.ts). One fixture per
// rule, both sides; a difference between the app and the cron is a defect.
//   - rank_gap_fixture.json: daysSinceLastWorkoutIst (ruling e)
//   - rank_weeks_fixture.json: rankServiceDaysOf / rankStampOf (decision 2),
//     the app_* columns (an unreadable stamp reads as absent in the app)
// Plus the write guard shouldSkipRankWrite (R5-A1), all four combinations.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/rank_rules.dart';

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
}
