// test/ai_coach/snapshot_keys_test.dart
//
// TDD tests for APK Test #4 / Task A4+A6: snapshot keys added to
// AiCoachRepository.buildAiContext().
//
// A4 keys:
//   today_workout     — Map {type, status, exercises} or null if no schedule
//   yesterday_workout — Map {type, status} or null if no schedule
//   week_lookahead    — List of 7 {day, date, type, status}; REST for missing days
//
// A6 keys:
//   sleep_7d                  — List of {date, hours} ascending, last 7 days
//   water_7d                  — List of {date, ml} ascending, last 7 days
//   streak_freezes_available  — int: Home's badge (OI-538 Landing 3b: stored
//                               stock, 1 when none is stored, clamped to the cap)
//   streak_freezes_max        — int: the cap (free 1, PRO 3)
//   streak_freezes_refill_date — string ISO or null
//   subscription              — {tier, expires_at, plan, auto_renew, purchase_mode,
//                               list_price_inr? (razorpay only)}
//   current_rank              — {code, display, earned_at, total_workouts}
//                               (total_workouts = RankService.totalWorkoutsDone(),
//                               the rank rule's count, OI-538 Landing 4b-ii-a)
//   next_rank                 — {code, display, requirements, current_state,
//                               remaining, binding_constraint} or null (top);
//                               {inputs_not_ready: 'read_failed'} on a read failure
//   eta_next_promotion        — {other_gates_open, days_until_eligible,
//                               days_capped? (only true), inputs_not_ready}
//                               or null (top); the chip's number (nextRankEta)
//   cadence                   — {workouts_per_week_4w, plan_target (null when
//                               the profile holds no days_per_week)}

import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/rank_ladder_data.dart';
import 'package:icanbefitter/core/services/rank_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/repositories/ai_coach_repository.dart';
import 'package:icanbefitter/features/ai_coach/services/ai_snapshot_builder.dart';
import 'package:icanbefitter/features/train/services/active_workout_persistence.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await setUpHiveForTests();
  });

  tearDown(() async {
    await tearDownHiveForTests(tempDir);
  });

  // Test #11.1 — Use IST helpers so test date keys match what production
  // code writes/reads. Without this, UTC-and-IST disagree near midnight
  // (e.g. UTC May 4 19:30 = IST May 5 01:00) and tests intermittently
  // fail depending on the wall-clock hour they're run at.
  String todayIso() => istDateStr(DateTime.now());
  String yesterdayIso() =>
      istDateStr(DateTime.now().subtract(const Duration(days: 1)));

  group('today_workout', () {
    test('returns null when no schedule for today', () {
      final ctx = AiCoachRepository.instance.buildAiContext();
      expect(ctx['today_workout'], isNull);
    });

    test(
        'reflects type+status from schedule but LOGGED exercises only (Bug a13a01)',
        () async {
      // Bug a13a01 (APK Test #15.3, 2026-05-12) — today_workout.exercises
      // now reads from exlog_* / exercise_log_index_<date>, NOT the planned
      // schedule. Founder direction Option A: logged only, no plan fallback.
      // type + status still come from the schedule_<date> entry.
      await HiveService.instance.workoutBox.put('schedule_${todayIso()}', {
        'type': 'PUSH A',
        'status': 'pending',
        'workout_name': 'PUSH A',
        'exercises': [
          {'name': 'Bench Press', 'sets': 4, 'reps': '8-10', 'weight': 60},
          {'name': 'OHP', 'sets': 3, 'reps': '6-8', 'weight': 45},
        ],
      });
      // Log only ONE of the two planned exercises via the canonical
      // exlog_* + exercise_log_index_<date> shape.
      await HiveService.instance.workoutBox
          .put('exercise_log_index_${todayIso()}', ['exlog_bench_today']);
      await HiveService.instance.workoutBox.put('exlog_bench_today', {
        'exercise_name': 'Bench Press',
        'date': todayIso(),
        'sets': [
          {'reps': 10, 'weight_kg': 60.0, 'logged_at_ms': 1},
        ],
        'set_number': 1,
        'reps_completed': 10,
        'weight_kg': 60.0,
        'volume_kg': 600.0,
        'is_pr': false,
        'logging_type': 'weight_reps',
      });

      final ctx = AiCoachRepository.instance.buildAiContext();
      expect(ctx['today_workout'], isNotNull);
      final tw = ctx['today_workout'] as Map;
      expect(tw['type'], 'PUSH A');
      expect(tw['status'], 'pending');
      expect(tw['exercises'], isList);
      // exercises[] reflects 1 LOGGED row, not 2 planned.
      expect((tw['exercises'] as List).length, 1);
      expect(((tw['exercises'] as List).first as Map)['name'], 'Bench Press');
    });

    test('falls back to workout_name if type missing', () async {
      await HiveService.instance.workoutBox.put('schedule_${todayIso()}', {
        'workout_name': 'LEGS B',
        'status': 'completed',
        'exercises': [],
      });
      final ctx = AiCoachRepository.instance.buildAiContext();
      expect((ctx['today_workout'] as Map)['type'], 'LEGS B');
    });
  });

  group('yesterday_workout', () {
    test('returns null when no schedule for yesterday', () {
      final ctx = AiCoachRepository.instance.buildAiContext();
      expect(ctx['yesterday_workout'], isNull);
    });

    test('reports type and status for yesterday', () async {
      await HiveService.instance.workoutBox.put('schedule_${yesterdayIso()}', {
        'type': 'PULL A',
        'status': 'completed',
        'workout_name': 'PULL A',
      });
      final ctx = AiCoachRepository.instance.buildAiContext();
      expect(ctx['yesterday_workout'], isNotNull);
      expect((ctx['yesterday_workout'] as Map)['type'], 'PULL A');
      expect((ctx['yesterday_workout'] as Map)['status'], 'completed');
    });
  });

  group('week_lookahead', () {
    test('returns 7 entries (today + next 6 days)', () async {
      // Seed 2 entries, leave 5 as rest
      await HiveService.instance.workoutBox.put('schedule_${todayIso()}', {
        'type': 'PUSH A',
        'status': 'pending',
        'workout_name': 'PUSH A',
      });
      final tomorrow =
          istDateStr(DateTime.now().add(const Duration(days: 1)));
      await HiveService.instance.workoutBox.put('schedule_$tomorrow', {
        'type': 'PULL A',
        'status': 'pending',
        'workout_name': 'PULL A',
      });

      final ctx = AiCoachRepository.instance.buildAiContext();
      expect(ctx['week_lookahead'], isList);
      final week = ctx['week_lookahead'] as List;
      expect(week.length, 7);

      final first = week.first as Map;
      expect(first['date'], todayIso());
      expect(first['type'], 'PUSH A');
      expect(first['status'], 'pending');

      // Days without schedule should be REST
      final third = week[2] as Map;
      expect(third['type'], 'REST');
      expect(third['status'], 'rest');
    });

    test('each entry has day, date, type, status fields', () {
      final ctx = AiCoachRepository.instance.buildAiContext();
      final week = ctx['week_lookahead'] as List;
      for (final entry in week) {
        final e = entry as Map;
        expect(e.keys, containsAll(['day', 'date', 'type', 'status']));
        expect(e['day'], isA<String>());
        expect(e['date'], isA<String>());
      }
    });
  });

  group('current_plan_summary', () {
    test(
        'reads phase from progress + days_per_week from profile; week is the '
        'PROGRAM week, not the frozen current_week (diagnose c9f4a2)', () async {
      await HiveService.instance.userBox.put('progress', {
        'current_phase': 2,
        'current_week': 3,
      });
      await HiveService.instance.userBox.put('profile', {
        'days_per_week': 5,
      });

      final ctx = AiCoachRepository.instance.buildAiContext();
      final summary = ctx['current_plan_summary'] as Map;
      expect(summary['phase'], 2);
      // current_plan_summary.week now projects the PROGRAM week
      // (getProgramWeek, 1..12) so the coach agrees with the weekly-recap push
      // and progress.current_week — NOT the frozen progress['current_week'].
      // Kill-switch disable_program_week_projection restores the legacy read.
      expect(summary['week'],
          WorkoutScheduleReadService.instance.getProgramWeek(2));
      expect(summary['week'], isNot(3),
          reason: 'must not read the frozen progress[current_week]=3; '
              'getProgramWeek(2) ∈ {5,6,7,8}');
      expect(summary['days_per_week'], 5);
    });

    test('uses defaults when progress/profile missing', () async {
      await HiveService.instance.userBox.delete('progress');
      await HiveService.instance.userBox.delete('profile');

      final ctx = AiCoachRepository.instance.buildAiContext();
      final summary = ctx['current_plan_summary'] as Map;
      expect(summary['phase'], 1);
      expect(summary['week'], 1);
      expect(summary['days_per_week'], 4);
    });

    // OI-538 Landing 3a: fixtures use the generator's row shape (type
    // `workout`, status `planned`, exercises keyed `exercise_name`); the old
    // `type: 'PUSH A'` / `name` rows were a shape no writer produces.
    Map<String, dynamic> genRow(String name, String exercise) => {
          'type': 'workout',
          'workout_name': name,
          'status': 'planned',
          'exercises': [
            {
              'exercise_id': 'E001',
              'exercise_name': exercise,
              'logging_type': 'weight_reps',
              'sets': 4,
              'reps': '8-10',
              'rest_seconds': 120,
            },
          ],
        };

    test('weekly_sessions: one entry per session name, with every date',
        () async {
      final today = nowWall();
      final d1 = today.add(const Duration(days: 1));
      final d2 = today.add(const Duration(days: 2));
      await HiveService.instance.workoutBox
          .put('schedule_${istDateStr(today)}', genRow('PUSH A', 'Bench Press'));
      await HiveService.instance.workoutBox
          .put('schedule_${istDateStr(d1)}', genRow('PULL A', 'Lat Pulldown'));
      // Day 2: PUSH A again: one entry, two dates.
      await HiveService.instance.workoutBox
          .put('schedule_${istDateStr(d2)}', genRow('PUSH A', 'Bench Press'));

      final ctx = AiCoachRepository.instance.buildAiContext();
      final summary = ctx['current_plan_summary'] as Map<String, dynamic>;
      final sessions = summary['weekly_sessions'] as List;
      final names = sessions.map((s) => (s as Map)['name']).toList();
      expect(names, ['PUSH A', 'PULL A']);
      expect((sessions.first as Map)['dates'],
          [istDateStr(today), istDateStr(d2)]);
      expect((sessions[1] as Map)['dates'], [istDateStr(d1)]);
    });

    test('skips REST days', () async {
      // No schedule entries for today + 6 days = all rest
      final ctx = AiCoachRepository.instance.buildAiContext();
      final summary = ctx['current_plan_summary'] as Map<String, dynamic>;
      final sessions = summary['weekly_sessions'] as List;
      expect(sessions, isEmpty);
    });

    test('exercise list is name (from exercise_name), sets, reps only',
        () async {
      await HiveService.instance.workoutBox.put(
          'schedule_${istDateStr(nowWall())}', genRow('PUSH A', 'Bench Press'));

      final ctx = AiCoachRepository.instance.buildAiContext();
      final summary = ctx['current_plan_summary'] as Map<String, dynamic>;
      final sessions = summary['weekly_sessions'] as List;
      final firstExercise =
          ((sessions.first as Map)['exercises'] as List)[0] as Map;
      expect(firstExercise, {'name': 'Bench Press', 'sets': 4, 'reps': '8-10'});
    });
  });

  // ── A6 tests ──────────────────────────────────────────────────────────────

  // Unit 3 (coach-memory-snapshot): sleep_7d / water_7d are proactively trimmed
  // from the BASE snapshot and re-added on-demand by enrichContextForQuery for a
  // historical query about them. These groups validate the SERIES SHAPE (the
  // underlying _getSleep7d/_getWater7d are unchanged), so they now source the
  // series via the on-demand path with a matching historical query.
  Map<String, dynamic> ctxWithSleepQuery() =>
      AiCoachRepository.instance.enrichContextForQuery(
          'how has my sleep been this week',
          AiCoachRepository.instance.buildAiContext());
  Map<String, dynamic> ctxWithWaterQuery() =>
      AiCoachRepository.instance.enrichContextForQuery(
          'how has my water intake trend been this week',
          AiCoachRepository.instance.buildAiContext());

  group('sleep_7d', () {
    test('returns list of {date, hours} for last 7 days, ascending by date',
        () async {
      for (int i = 0; i < 5; i++) {
        final d = DateTime.now().subtract(Duration(days: i));
        final dateStr = d.toIso8601String().substring(0, 10);
        await HiveService.instance.healthBox.put(
          'sleep_log_$dateStr',
          {'date': dateStr, 'sleep_hours': 7.0 + i * 0.1},
        );
      }
      final ctx = ctxWithSleepQuery();
      expect(ctx['sleep_7d'], isList);
      final s = ctx['sleep_7d'] as List;
      expect(s.length, 5);
      // Ascending by date
      final dates = s.map((e) => (e as Map)['date'] as String).toList();
      final sorted = [...dates]..sort();
      expect(dates, sorted);
    });

    test('each entry has date and hours keys', () async {
      final d = DateTime.now();
      final dateStr = d.toIso8601String().substring(0, 10);
      await HiveService.instance.healthBox.put(
        'sleep_log_$dateStr',
        {'date': dateStr, 'sleep_hours': 7.5},
      );
      final ctx = ctxWithSleepQuery();
      final s = ctx['sleep_7d'] as List;
      final entry = s.first as Map;
      expect(entry['date'], dateStr);
      expect(entry['hours'], closeTo(7.5, 0.01));
    });

    test('excludes sleep logs older than 7 days', () async {
      final old = DateTime.now().subtract(const Duration(days: 30));
      final oldStr = old.toIso8601String().substring(0, 10);
      await HiveService.instance.healthBox.put(
        'sleep_log_$oldStr',
        {'date': oldStr, 'sleep_hours': 8.0},
      );
      final ctx = ctxWithSleepQuery();
      expect(ctx['sleep_7d'], isEmpty);
    });

    test('returns empty list when no sleep logs exist', () {
      final ctx = ctxWithSleepQuery();
      expect(ctx['sleep_7d'], isEmpty);
    });
  });

  group('water_7d', () {
    test('returns list of {date, ml} for last 7 days, ascending by date',
        () async {
      for (int i = 0; i < 3; i++) {
        final d = DateTime.now().subtract(Duration(days: i));
        final dateStr = d.toIso8601String().substring(0, 10);
        await HiveService.instance.healthBox.put('water_ml_$dateStr', 2000 + i * 100);
      }
      final ctx = ctxWithWaterQuery();
      expect(ctx['water_7d'], isList);
      final w = ctx['water_7d'] as List;
      expect(w.length, 3);
      final dates = w.map((e) => (e as Map)['date'] as String).toList();
      final sorted = [...dates]..sort();
      expect(dates, sorted);
    });

    test('excludes water logs older than 7 days', () async {
      final old = DateTime.now().subtract(const Duration(days: 10));
      final oldStr = old.toIso8601String().substring(0, 10);
      await HiveService.instance.healthBox.put('water_ml_$oldStr', 1500);
      final ctx = ctxWithWaterQuery();
      expect(ctx['water_7d'], isEmpty);
    });
  });

  group('streak_freezes', () {
    test('reads from progress dict with defaults', () async {
      await HiveService.instance.userBox.put('progress', {
        'streak_freezes_available': 2,
        'streak_freezes_last_refill': '2026-04-21',
      });
      final ctx = AiCoachRepository.instance.buildAiContext();
      // OI-538 Landing 3b: Home's badge. A free user holds at most 1, so a
      // stored 2 is shown (and sent) as 1, against a cap of 1.
      expect(ctx['streak_freezes_available'], 1);
      expect(ctx['streak_freezes_max'], 1);
      expect(ctx['streak_freezes_refill_date'], '2026-04-21');
    });

    test('defaults to 1 / null when progress missing (a fresh install holds one)',
        () async {
      await HiveService.instance.userBox.delete('progress');
      final ctx = AiCoachRepository.instance.buildAiContext();
      expect(ctx['streak_freezes_available'], 1);
      expect(ctx['streak_freezes_refill_date'], isNull);
    });

    test('defaults to 1 when streak_freezes_available key absent', () async {
      await HiveService.instance.userBox.put('progress', <String, dynamic>{});
      final ctx = AiCoachRepository.instance.buildAiContext();
      expect(ctx['streak_freezes_available'], 1);
    });
  });

  group('subscription', () {
    test('reflects free tier when isPro false', () async {
      await HiveService.instance.configBox.put('isPro', false);
      final ctx = AiCoachRepository.instance.buildAiContext();
      final sub = ctx['subscription'] as Map;
      expect(sub['tier'], 'free');
    });

    test('reflects pro tier when isPro true with expiresAt', () async {
      final expiry = DateTime.now().add(const Duration(days: 90));
      await HiveService.instance.configBox.put('isPro', true);
      await HiveService.instance.configBox.put('expiresAt', expiry.toIso8601String());
      await HiveService.instance.configBox.put('plan', 'monthly');
      final ctx = AiCoachRepository.instance.buildAiContext();
      final sub = ctx['subscription'] as Map;
      expect(sub['tier'], 'pro');
      expect(sub['expires_at'], isNotNull);
      expect(sub['plan'], 'monthly');
    });

    test('expires_at and plan come from the per-user box (MigratedKey), '
        'like auto_renew (OI-519 hermes seat 1)', () async {
      final expiry = DateTime.utc(2026, 12, 23, 17);
      await HiveService.instance.configBox.delete('expiresAt');
      await HiveService.instance.configBox.delete('plan');
      await HiveService.instance.userBox
          .put('expiresAt', expiry.toIso8601String());
      await HiveService.instance.userBox.put('plan', 'yearly');
      final ctx = AiCoachRepository.instance.buildAiContext();
      final sub = ctx['subscription'] as Map;
      expect(sub['expires_at'], expiry.toIso8601String());
      expect(sub['plan'], 'yearly');
      await HiveService.instance.userBox.delete('expiresAt');
      await HiveService.instance.userBox.delete('plan');
    });

    test('has all required keys', () {
      final ctx = AiCoachRepository.instance.buildAiContext();
      final sub = ctx['subscription'] as Map;
      expect(sub.keys, containsAll(['tier', 'expires_at', 'plan', 'auto_renew']));
    });

    test('free tier when configBox empty', () {
      final ctx = AiCoachRepository.instance.buildAiContext();
      final sub = ctx['subscription'] as Map;
      expect(sub['tier'], 'free');
    });
  });

  group('current_rank', () {
    test('defaults to SD2 for fresh user with no profile', () async {
      await HiveService.instance.userBox.delete('profile');
      final ctx = AiCoachRepository.instance.buildAiContext();
      final r = ctx['current_rank'] as Map;
      expect(r['code'], 'SD2');
      expect(r['display'], 'Seaman 2nd Class');
    });

    test('reads stored rank code from profile', () async {
      await HiveService.instance.userBox.put('profile', {
        'current_rank_code': 'PO',
      });
      final ctx = AiCoachRepository.instance.buildAiContext();
      final r = ctx['current_rank'] as Map;
      expect(r['code'], 'PO');
      expect(r['display'], 'Petty Officer');
    });

    test('total_workouts is the rank rule\'s count (progress), not a wlog_ '
        'key count (OI-538 Landing 4b-ii-a)', () async {
      // Two wlog_ decoys: the old reader counted keys and would say 2.
      for (int i = 0; i < 2; i++) {
        final d = DateTime.now().subtract(Duration(days: i));
        await HiveService.instance.workoutBox.put(
          'wlog_${d.millisecondsSinceEpoch}',
          {'date': d.toIso8601String().substring(0, 10), 'workout_name': 'PUSH A'},
        );
      }
      await HiveService.instance.userBox
          .put('progress', {'total_workouts_done': 5});
      final ctx = AiCoachRepository.instance.buildAiContext();
      final r = ctx['current_rank'] as Map;
      expect(r['total_workouts'], 5);
      // next_rank's count is the same read (the rank rule's own input).
      expect(((ctx['next_rank'] as Map)['current_state'] as Map)['workouts'], 5);
    });

    test('the snapshot hands its walked streak to the rank view (presence: '
        'the view\'s default reads the same walk, so the hand-off keeps the '
        'two reads one, not a different number)', () {
      final src = File('lib/features/ai_coach/services/ai_snapshot_builder.dart')
          .readAsStringSync()
          .replaceAll(RegExp(r'\s+'), '');
      expect(
          src.contains('finalstreakDays=WorkoutRepository.instance.currentStreak();'
              'finalrankView=RankService.instance.nextRankView(streakDays:streakDays);'),
          isTrue);
    });

    test(
        'earned_at reflects current_rank_achieved_at, not the dead '
        'current_rank_earned_at key (OI-231)', () async {
      // OI-231 hygiene fix: this used to read Hive key
      // `current_rank_earned_at`, which nothing in the codebase writes —
      // RankService's real writer (rank_service.dart evaluateAndPromote)
      // uses `current_rank_achieved_at`. Seed BOTH: the dead key with an
      // obviously-wrong sentinel, the real key with the expected value.
      final achievedIso = DateTime.now()
          .subtract(const Duration(days: 10))
          .toIso8601String();
      await HiveService.instance.userBox.put('profile', {
        'current_rank_code': 'PO',
        'current_rank_earned_at': '2020-01-01T00:00:00.000Z',
        'current_rank_achieved_at': achievedIso,
      });
      final ctx = AiCoachRepository.instance.buildAiContext();
      final r = ctx['current_rank'] as Map;
      expect(r['earned_at'], achievedIso);
    });
  });

  group('next_rank', () {
    test('returns next ladder entry with binding_constraint for SD2',
        () async {
      await HiveService.instance.userBox.put('profile', {
        'current_rank_code': 'SD2',
      });
      // SD2 → SD1 gate: streakAtLeast:7, minWeeksSinceSignup:1 (no workouts gate)
      for (int i = 0; i < 2; i++) {
        final d = DateTime.now().subtract(Duration(days: i));
        await HiveService.instance.workoutBox.put(
          'wlog_${d.millisecondsSinceEpoch}',
          {'date': d.toIso8601String().substring(0, 10), 'workout_name': 'PUSH A'},
        );
      }
      final ctx = AiCoachRepository.instance.buildAiContext();
      final next = ctx['next_rank'] as Map;
      expect(next['code'], 'SD1');
      // SD1 gate has streak_days:7 requirement (canonical kRankGates)
      expect((next['requirements'] as Map)['streak_days'], 7);
      expect(next['binding_constraint'], isA<String>());
    });

    test('returns null at top rank Capt', () async {
      await HiveService.instance.userBox.put('profile', {
        'current_rank_code': 'Capt',
      });
      final ctx = AiCoachRepository.instance.buildAiContext();
      expect(ctx['next_rank'], isNull);
    });

    test('remaining map exists and has keys for SD2 → SD1 gate', () async {
      await HiveService.instance.userBox.put('profile', {
        'current_rank_code': 'SD2',
      });
      // SD1 gate: streakAtLeast:7, minWeeksSinceSignup:1 (no workouts gate).
      // 10 workouts seeded just to confirm workouts don't appear in remaining.
      for (int i = 0; i < 10; i++) {
        final d = DateTime.now().subtract(Duration(days: i));
        await HiveService.instance.workoutBox.put(
          'wlog_${d.millisecondsSinceEpoch}',
          {'date': d.toIso8601String().substring(0, 10), 'workout_name': 'X'},
        );
      }
      final ctx = AiCoachRepository.instance.buildAiContext();
      final next = ctx['next_rank'] as Map;
      final remaining = next['remaining'] as Map;
      // SD1 has streak_days and weeks gates — no workouts gate
      expect(remaining.containsKey('workouts'), isFalse);
      // streak_days must be present. No schedule-based streak seeded here
      // (only raw wlog_ rows, which WorkoutRepository.currentStreak() does
      // not read) — current streak is genuinely 0, so remaining is the
      // full 7 required.
      expect(remaining['streak_days'], isA<int>());
    });

    test(
        'remaining.streak_days reflects an ACTUAL current streak, not a '
        'hardcoded 0 (OI-230)', () async {
      // Pre-fix, _getNextRankFromLadder never computed `current` for
      // streak_days — it stayed hardcoded 0 regardless of the user's real
      // streak, so remaining['streak_days'] always equalled the FULL
      // requirement no matter how close the user actually was. Seed a
      // genuine 3-day streak (schedule-based, completed — the shape
      // WorkoutRepository.currentStreak() reads) against SD1's
      // streakAtLeast:7 and confirm remaining reflects the gap (7-3=4).
      await HiveService.instance.userBox.put('profile', {
        'current_rank_code': 'SD2',
      });
      final today = DateTime.now();
      for (int i = 0; i < 3; i++) {
        final d = today.subtract(Duration(days: i));
        final key = istDateStr(d);
        await HiveService.instance.workoutBox.put('schedule_$key', {
          'type': 'workout',
          'status': 'completed',
          'date': key,
        });
      }
      final ctx = AiCoachRepository.instance.buildAiContext();
      final next = ctx['next_rank'] as Map;
      final remaining = next['remaining'] as Map;
      expect(remaining['streak_days'], 4);
    });
  });

  group('cadence', () {
    test('plan_target reads days_per_week from profile (default 4)', () async {
      await HiveService.instance.userBox.put('profile', {'days_per_week': 5});
      final ctx = AiCoachRepository.instance.buildAiContext();
      expect((ctx['cadence'] as Map)['plan_target'], 5);
    });

    test('plan_target is null when the profile holds no days_per_week '
        '(OI-613: it was an invented 4)', () {
      final ctx = AiCoachRepository.instance.buildAiContext();
      expect((ctx['cadence'] as Map).containsKey('plan_target'), isTrue);
      expect((ctx['cadence'] as Map)['plan_target'], isNull);
    });

    test('workouts_per_week_4w computed from last 28 days workout count / 4',
        () async {
      // Seed 8 workouts across last 28 days = 2/week
      for (int i = 0; i < 8; i++) {
        final d = DateTime.now().subtract(Duration(days: i * 3));
        await HiveService.instance.workoutBox.put(
          'wlog_${d.millisecondsSinceEpoch}',
          {'date': d.toIso8601String().substring(0, 10), 'workout_name': 'X'},
        );
      }
      final ctx = AiCoachRepository.instance.buildAiContext();
      final cadence = ctx['cadence'] as Map;
      expect(cadence['workouts_per_week_4w'], closeTo(2.0, 0.5));
    });

    test('workouts_per_week_4w is 0.0 with no workouts', () {
      final ctx = AiCoachRepository.instance.buildAiContext();
      expect((ctx['cadence'] as Map)['workouts_per_week_4w'], 0.0);
    });
  });

  group('eta_next_promotion (OI-538 Landing 4b-ii-a: the chip\'s number)', () {
    tearDown(() => RankService.debugDisplayStreakOverride = null);

    test('returns null at top rank Capt', () async {
      await HiveService.instance.userBox.put('profile', {
        'current_rank_code': 'Capt',
      });
      final ctx = AiCoachRepository.instance.buildAiContext();
      expect(ctx['eta_next_promotion'], isNull);
    });

    test('equals the rank chip (getNextRank) for the same inputs', () async {
      await HiveService.instance.userBox.put('profile', {
        'current_rank_code': 'SD2',
        'onboarding_completed_at': DateTime.now()
            .toUtc()
            .subtract(const Duration(days: 3))
            .toIso8601String(),
      });
      // A last workout day: with the restore unsettled and none, the flag
      // would say restore_unsettled (asserted in next_rank_view_test).
      await HiveService.instance.userBox.put('progress', {
        'last_workout_date': istDateStr(
            DateTime.now().toUtc().subtract(const Duration(days: 1))),
      });
      final ctx = AiCoachRepository.instance.buildAiContext();
      final eta = ctx['eta_next_promotion'] as Map;
      // No streak seeded: SD1 needs 7 streak days = ceil(7 * 1.75).
      expect(eta['days_until_eligible'], 13);
      RankService.debugDisplayStreakOverride = 0;
      expect(eta['days_until_eligible'],
          RankService.instance.getNextRank()!.daysUntilEligible);
      expect(eta['other_gates_open'], isEmpty);
      expect(eta.containsKey('days_capped'), isFalse);
      expect(eta['inputs_not_ready'], isNull);
      final next = ctx['next_rank'] as Map;
      expect(next['binding_constraint'], 'streak_days');
      // SD1, the smallest gates (B-pass seat B F1): weeks 1 is a requirement.
      expect(next['code'], 'SD1');
      expect(next['display'], 'Seaman 1st Class');
      expect(next['requirements'], {'streak_days': 7, 'weeks': 1});
      expect(next['remaining'], {'streak_days': 7, 'weeks': 1});
      expect(next['current_state'], {'workouts': 0, 'weeks': 0});
    });

    test('a capped number says so; inputs_not_ready names the reason',
        () async {
      // CPO -> MCPO from no stamp: 52 weeks = 364 days (not capped), and
      // the stamp is absent.
      await HiveService.instance.userBox.put('profile', {
        'current_rank_code': 'CPO',
      });
      final ctx = AiCoachRepository.instance.buildAiContext();
      final eta = ctx['eta_next_promotion'] as Map;
      expect(eta['days_until_eligible'], 364);
      expect(eta.containsKey('days_capped'), isFalse);
      expect(eta['inputs_not_ready'], 'stamp_absent');
      expect(eta.keys.first, 'other_gates_open');
      // MCPO -> SubLt: 104 weeks out, capped at 365.
      await HiveService.instance.userBox.put('profile', {
        'current_rank_code': 'MCPO',
      });
      final capped = AiCoachRepository.instance.buildAiContext()[
          'eta_next_promotion'] as Map;
      expect(capped['days_until_eligible'], 365);
      expect(capped['days_capped'], isTrue);
    });
  });

  group('nextRankSnapshotOf / etaNextPromotionOf (every view state)', () {
    test('top: both null', () {
      expect(AiSnapshotBuilder.nextRankSnapshotOf(const NextRankTop()), isNull);
      expect(
          AiSnapshotBuilder.etaNextPromotionOf(const NextRankTop()), isNull);
    });

    test('failed: both say read_failed, never null', () {
      expect(AiSnapshotBuilder.nextRankSnapshotOf(const NextRankFailed()),
          {'inputs_not_ready': 'read_failed'});
      expect(AiSnapshotBuilder.etaNextPromotionOf(const NextRankFailed()),
          {'inputs_not_ready': 'read_failed'});
    });

    NextRankReady ready(String code,
            {int? weeks = 13,
            int walkWeeks = 13,
            int streak = 10,
            int deployments = 1,
            int? days,
            bool capped = false,
            List<String> open = const [],
            String? binding,
            String? reason}) =>
        NextRankReady(
          entry: rankByCode(code)!,
          daysUntilEligible: days,
          daysCapped: capped,
          otherGatesOpen: open,
          weeks: weeks,
          walkWeeks: walkWeeks,
          streak: streak,
          totalWorkouts: 40,
          deployments: deployments,
          bindingConstraint: binding,
          inputsNotReady: reason != null,
          inputsNotReadyReason: reason,
        );

    test('ready (PO): requirements and remaining carry the set gates only',
        () {
      final m = AiSnapshotBuilder.nextRankSnapshotOf(ready('PO',
          days: 35, binding: 'streak_days', open: ['deployments']))!;
      expect(m['code'], 'PO');
      expect(m['display'], 'Petty Officer');
      expect(m['requirements'],
          {'streak_days': 30, 'weeks': 12, 'deployments': 2});
      expect(m['remaining'], {'streak_days': 20, 'weeks': 0, 'deployments': 1});
      expect(m['current_state'], {'workouts': 40, 'weeks': 13});
      expect(m['binding_constraint'], 'streak_days');
      final e = AiSnapshotBuilder.etaNextPromotionOf(ready('PO',
          days: 35, binding: 'streak_days', open: ['deployments']))!;
      expect(e, {
        'other_gates_open': ['deployments'],
        'days_until_eligible': 35,
        'inputs_not_ready': null,
      });
    });

    test('ready (MCPO): no streak or deployments key; weeks null shown as '
        'null, remaining from the walk', () {
      final v = ready('MCPO',
          weeks: null,
          walkWeeks: 0,
          days: 364,
          binding: 'weeks',
          open: ['completion'],
          reason: 'stamp_absent');
      final m = AiSnapshotBuilder.nextRankSnapshotOf(v)!;
      expect(m['requirements'], {'weeks': 52});
      expect(m['remaining'], {'weeks': 52});
      expect(m['current_state'], {'workouts': 40, 'weeks': null});
      final e = AiSnapshotBuilder.etaNextPromotionOf(v)!;
      expect(e['other_gates_open'], ['completion']);
      expect(e['inputs_not_ready'], 'stamp_absent');
      expect(e.containsKey('days_capped'), isFalse);
    });

    test('ready, capped: days_capped true', () {
      final e = AiSnapshotBuilder.etaNextPromotionOf(
          ready('Capt', days: 365, capped: true, binding: 'weeks'))!;
      expect(e['days_capped'], isTrue);
      expect(e['days_until_eligible'], 365);
    });
  });

  // APK Test #4 / A7: active_workout snapshot key
  // Exposes mid-workout state so Captain can answer set-advice questions.
  group('active_workout', () {
    test('returns null when no active session', () {
      final ctx = AiCoachRepository.instance.buildAiContext();
      expect(ctx['active_workout'], isNull);
    });

    test('returns active state when set logged', () async {
      await ActiveWorkoutPersistence.writeState(
        exerciseName: 'Bench Press',
        currentSet: 2,
        totalSets: 4,
        weight: 60,
        repsTarget: 8,
        repsCompleted: 8,
        rpeHistory: [7.0],
        restRemainingSecs: 90,
      );
      final ctx = AiCoachRepository.instance.buildAiContext();
      expect(ctx['active_workout'], isNotNull);
      expect((ctx['active_workout'] as Map)['exercise'], 'Bench Press');
      expect((ctx['active_workout'] as Map)['current_set'], 2);
      // Cleanup
      await ActiveWorkoutPersistence.clearState();
    });
  });

  // APK Test #4 / A8: induction commitment + 5-question muster answer keys.
  // Plan B will write these on user induction (3-message intro + I COMMIT
  // button + 5-question interview). A8 exposes them so Captain Manual §2
  // (Lt Cdr Contract recall) and §10.1 idea #1 (why-now anchor recall) have
  // data the moment Plan B ships.
  group('induction + muster keys', () {
    test('all keys are null/false/empty for un-inducted user', () async {
      await HiveService.instance.coachBox.clear();
      final ctx = AiCoachRepository.instance.buildAiContext();
      expect(ctx['committed_at'], isNull);
      expect(ctx['committed_to_lt_cdr'], false);
      expect(ctx['days_since_commitment'], isNull);
      expect(ctx['why_now'], isNull);
      expect(ctx['definition_of_winning'], isNull);
      expect(ctx['known_injuries'], isEmpty);
      expect(ctx['typical_wake_time'], isNull);
      expect(ctx['preferred_workout_time'], isNull);
      expect(ctx['body_part_priorities'], isEmpty);
    });

    test('committed_at + days_since_commitment after recordCommitment-like write',
        () async {
      final fiveDaysAgo =
          DateTime.now().subtract(const Duration(days: 5)).toIso8601String();
      await HiveService.instance.coachBox.put('committed_at', fiveDaysAgo);
      await HiveService.instance.coachBox.put('committed_to_lt_cdr', true);
      final ctx = AiCoachRepository.instance.buildAiContext();
      expect(ctx['committed_at'], fiveDaysAgo);
      expect(ctx['committed_to_lt_cdr'], true);
      expect(ctx['days_since_commitment'], 5);
    });

    test(
        'muster + profile answers round-trip (diagnose e2b8a4, 2026-09-19: '
        'known_injuries/typical_wake_time/preferred_workout_time/'
        'body_part_priorities now read the PROFILE, not the muster-only '
        'coachBox mirror — see ai_snapshot_builder.dart '
        '_getInductionAndMusterKeys)', () async {
      await HiveService.instance.coachBox.put('why_now', 'wedding in October');
      await HiveService.instance.coachBox.put(
          'definition_of_winning', 'feel strong');
      await HiveService.instance.userBox.put('profile', {
        'injuries': ['lower back', 'right knee'],
        'wake_up_time': '06:30',
        'preferred_workout_time': '07:00',
        'physique_focus': 'strength',
      });

      final ctx = AiCoachRepository.instance.buildAiContext();
      expect(ctx['why_now'], 'wedding in October');
      expect(ctx['definition_of_winning'], 'feel strong');
      expect(ctx['known_injuries'], ['lower back', 'right knee']);
      expect(ctx['typical_wake_time'], '06:30');
      expect(ctx['preferred_workout_time'], '07:00');
      expect(ctx['body_part_priorities'], ['strength']);
    });

    test(
        'a coachBox-only write (the RETIRED muster path) no longer reaches '
        'the snapshot for these 4 keys — proves the fix, not just the new '
        'behavior', () async {
      await HiveService.instance.coachBox
          .put('known_injuries', ['should not appear']);
      await HiveService.instance.coachBox
          .put('typical_wake_time', 'should-not-appear');
      await HiveService.instance.coachBox
          .put('preferred_workout_time', 'should-not-appear');
      await HiveService.instance.coachBox
          .put('body_part_priorities', ['should_not_appear']);
      // Profile has none of these set.
      await HiveService.instance.userBox.delete('profile');

      final ctx = AiCoachRepository.instance.buildAiContext();
      expect(ctx['known_injuries'], isEmpty);
      expect(ctx['typical_wake_time'], isNull);
      expect(ctx['preferred_workout_time'], isNull);
      expect(ctx['body_part_priorities'], isEmpty);
    });

    test('days_since_commitment handles malformed committed_at gracefully',
        () async {
      await HiveService.instance.coachBox.put('committed_at', 'not-a-date');
      final ctx = AiCoachRepository.instance.buildAiContext();
      expect(ctx['days_since_commitment'], isNull);
    });
  });
}
