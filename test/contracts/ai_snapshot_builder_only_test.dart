// Tech-debt audit 2026-05-20 finding A10 — behavioral contract for
// AiSnapshotBuilder.buildAiContext.
//
// Pre-A10 the buildAiContext entry lived inside AiCoachRepository
// alongside the chat persistence + identity-signal + coaching-notes
// surfaces — one 2127-line class. Test #8's "4 ai_coach_repository
// drift fixes" all landed there because every snapshot field flows
// through one builder. The A10 split moves buildAiContext into the
// dedicated AiSnapshotBuilder service so the writer/reader-drift blast
// radius is scoped to a single read-only surface.
//
// This test is BEHAVIORAL (per CLAUDE.md feedback_source_grep_
// false_confidence.md) — it spins up Hive on a temp dir, seeds a
// couple of canonical Hive shapes, and asserts the snapshot map has
// the expected top-level keys + a few key value pass-throughs. The
// snapshot contract gate (`scripts/check_snapshot_contract.dart` +
// `docs/snapshot_contract.yaml`) enforces full per-key coverage.
//
// Run: flutter test test/contracts/ai_snapshot_builder_only_test.dart

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/features/ai_coach/services/ai_snapshot_builder.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this._tmp);
  final String _tmp;
  @override
  Future<String?> getApplicationDocumentsPath() async => _tmp;
  @override
  Future<String?> getTemporaryPath() async => _tmp;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final tmp =
        Directory.systemTemp.createTempSync('ai_snapshot_builder_').path;
    PathProviderPlatform.instance = _FakePathProvider(tmp);
    Hive.init(tmp);
    HiveService.debugMarkInitializedForTests();
    GuardedBox.testBypassOwnership = true;
  });

  tearDownAll(() async {
    GuardedBox.testBypassOwnership = false;
    await HiveUserSession.closeAll();
    await Hive.close();
  });

  setUp(() async {
    await HiveUserSession.closeAll();
    const fakeUserId = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';
    await HiveUserSession.openForUser(fakeUserId);
    // Open shared/global boxes that the snapshot builder reads but
    // HiveUserSession does not manage (configBox lives outside the
    // user-scoped namespace per hive_user_session.dart:20).
    if (!Hive.isBoxOpen('configBox')) {
      await Hive.openBox('configBox');
    }
    await HiveService.instance.userBox.clear();
    await HiveService.instance.coachBox.clear();
    await HiveService.instance.workoutBox.clear();
    await HiveService.instance.nutritionBox.clear();
    await HiveService.instance.healthBox.clear();
    await HiveService.instance.customBox.clear();
    await HiveService.instance.configBox.clear();
  });

  group('AiSnapshotBuilder — behavioral contract', () {
    test('buildAiContext returns a map with all canonical top-level keys',
        () async {
      await HiveService.instance.userBox.put('profile', {
        'id': 'user-1',
        'full_name': 'Lt Cdr Test',
        'gender': 'male',
        'height_cm': 175,
        'current_weight_kg': 80,
        'target_weight_kg': 75,
        // OI-538 Landing 3b: a goal token the app has. The snapshot now
        // resolves targets through the app's resolver, which asserts on an
        // unknown goal in a debug build, exactly as Home does.
        'primary_goal': 'build_muscle',
        'fitness_experience': 'intermediate',
        'days_per_week': 4,
        'tdee': 2400,
        'bmr': 1700,
      });
      await HiveService.instance.userBox.put('progress', {
        'current_phase': 1,
        'current_week': 1,
        'total_workouts_done': 0,
        'current_streak_weeks': 0,
      });

      final ctx = AiSnapshotBuilder.instance.buildAiContext();

      // A handful of must-have top-level keys per docs/snapshot_contract.yaml
      // — the full per-key gate runs in scripts/check_snapshot_contract.dart.
      const expectedTopLevel = [
        'is_first_ever_message',
        'profile',
        'progress',
        'current_streak_weeks',
        'today_nutrition',
        'this_week_workouts',
        'today_steps',
        // NOTE: step_history_7d / sleep_7d / water_7d are Unit-3 proactively
        // trimmed from the BASE snapshot (re-added on-demand by
        // enrichContextForQuery) — see coach_snapshot_trim_test.dart.
        'latest_weight',
        'personal_records',
        'coaching_notes',
        'meals_today',
        'nutrition_trend_7d',
        'today_workout',
        'yesterday_workout',
        'week_lookahead',
        'current_plan_summary',
        'subscription',
        'current_rank',
        'next_rank',
        'cadence',
        'pr_timeline_summary',
        'recent_meal_deletes',
      ];
      for (final k in expectedTopLevel) {
        expect(ctx.containsKey(k), isTrue,
            reason: 'snapshot must include top-level key "$k" — '
                'docs/snapshot_contract.yaml claims it');
      }
    });

    test('profile sub-map pass-through reflects userBox shape', () async {
      await HiveService.instance.userBox.put('profile', {
        'id': 'user-2',
        'full_name': 'A',
        'gender': 'female',
        'height_cm': 162,
        'current_weight_kg': 60,
        'target_weight_kg': 55,
        'primary_goal': 'lose_fat',
        'fitness_experience': 'beginner',
        'tdee': 1900,
        'bmr': 1400,
      });

      final ctx = AiSnapshotBuilder.instance.buildAiContext();
      final profile = ctx['profile'] as Map<String, dynamic>;
      expect(profile['name'], 'A');
      expect(profile['gender'], 'female');
      expect(profile['height_cm'], 162);
      expect(profile['primary_goal'], 'lose_fat');
      expect(profile['bmr'], 1400);
      expect(profile['tdee'], 1900);
    });

    test('is_first_ever_message reflects coachBox emptiness', () async {
      // No coach_* rows → first-ever.
      final ctx1 = AiSnapshotBuilder.instance.buildAiContext();
      expect(ctx1['is_first_ever_message'], isTrue);

      // After one coach row exists with a user_message → no longer first-ever.
      await HiveService.instance.coachBox.put('coach_1', {
        'id': 'coach_1',
        'user_message': 'hi',
        'ai_response': 'hello',
        'created_at': DateTime.now().toIso8601String(),
      });
      final ctx2 = AiSnapshotBuilder.instance.buildAiContext();
      expect(ctx2['is_first_ever_message'], isFalse);
    });

    test('enrichContextForQuery is a non-destructive pass-through', () {
      final base = <String, dynamic>{'profile': {}, 'progress': {}};
      final enriched =
          AiSnapshotBuilder.instance.enrichContextForQuery('how am I doing', base);
      // Enrichment must return a usable map (may be the same map).
      expect(enriched, isA<Map<String, dynamic>>());
      // The base keys survive.
      expect(enriched.containsKey('profile'), isTrue);
      expect(enriched.containsKey('progress'), isTrue);
    });

    // AI-snapshot drift fix (2026-06-26) — the coach reasoned from a WRONG
    // calorie goal (tdee, not goal-adjusted daily_calories) + a ZERO protein
    // goal (phantom protein_g_target keys) + a weeks*7 streak, on EVERY turn.
    // OI-538 Landing 3b: the targets are the app resolver's (the stored pack
    // here), rounded; the streak is Home's walk, not a stored copy.
    test('targets read the CANONICAL fields, not tdee / phantom keys / weeks*7',
        () async {
      await HiveService.instance.userBox.put('profile', {
        'id': 'user-3',
        'full_name': 'B',
        'gender': 'male',
        'primary_goal': 'lose_fat',
        // tdee (maintenance) DELIBERATELY != daily_calories (goal-adjusted).
        'tdee': 2400,
        'daily_calories': 1900,
        'protein_grams': 165,
        'carb_grams': 180,
        'fat_grams': 60,
      });
      await HiveService.instance.userBox.put('progress', {
        'current_phase': 1,
        'current_week': 1,
        'current_streak_weeks': 3, // weeks*7 would be 21
        'current_streak_days': 4, // the REAL schedule-aware count
      });

      final ctx = AiSnapshotBuilder.instance.buildAiContext();

      // #1 — daily_calorie_target = goal-adjusted daily_calories, NOT tdee.
      expect(ctx['daily_calorie_target'], 1900,
          reason: 'must send goal-adjusted daily_calories (1900), not tdee (2400)');

      // #2/#4 — daily_targets read the canonical macro fields.
      final dt = ctx['daily_targets'] as Map<String, dynamic>;
      expect(dt['protein'], 165.0,
          reason: 'protein from canonical protein_grams — phantom key gave 0');
      expect(dt['calories'], 1900.0);
      expect(dt['carbs'], 180.0);
      expect(dt['fat'], 60.0);

      expect(ctx['targets_are_default'], isFalse);

      // #3 — current_streak_days = Home's streak (the walk over the schedule,
      // 0 here: no row), not the stored copy (4) and not weeks*7 (21).
      expect(ctx['current_streak_days'], 0,
          reason: "Home's streak walk (OI-538 Landing 3b), not the stored 4");
    });

    // OI-538 Landing 3b: planned_this_week = the days Home's strip draws as
    // training days. Here every past pending workout is drawn missed, so the
    // count is still the 4 workout days; an empty week is 0 (the new behavioural
    // test, coach_snapshot_numbers_behavioral_test.dart).
    test('planned_this_week counts every day the strip draws as training',
        () async {
      await HiveService.instance.userBox.put('profile', {'id': 'u4'});
      // OI-494 (diagnose 4f9b2e): this oracle used to build the week from
      // istDateStr(istNow()...), the same double shift as the code, so from
      // 18:30 IST it agreed with a window one day late. Pin the clock (Sunday
      // 2026-11-15 22:30 IST, the evening a shift shows) and spell the week.
      setTestClockTo(DateTime.utc(2026, 11, 15, 17, 0));
      addTearDown(resetTestClock);
      const week = [
        '2026-11-09', '2026-11-10', '2026-11-11', '2026-11-12',
        '2026-11-13', '2026-11-14', '2026-11-15',
      ];
      String dk(int offset) => week[offset];
      // REAL schedule-row shape (workout_schedule_read_service.dart:160): a
      // workout day is type:'workout' (split lives in workout_name) with a date
      // field; rest days are type:'rest'. 4 workout + 1 rest → 4.
      await HiveService.instance.workoutBox.put('schedule_${dk(0)}',
          {'type': 'workout', 'workout_name': 'PUSH', 'date': dk(0), 'status': 'pending'});
      await HiveService.instance.workoutBox.put('schedule_${dk(1)}',
          {'type': 'workout', 'workout_name': 'PULL', 'date': dk(1), 'status': 'pending'});
      await HiveService.instance.workoutBox
          .put('schedule_${dk(2)}', {'type': 'rest', 'date': dk(2)});
      await HiveService.instance.workoutBox.put('schedule_${dk(3)}',
          {'type': 'workout', 'workout_name': 'LEGS', 'date': dk(3), 'status': 'pending'});
      // ADR-0023 (2026-11-30): Travel Mode is removed. A leftover row with
      // the old status word is an ordinary planned workout day and counts.
      await HiveService.instance.workoutBox.put('schedule_${dk(4)}',
          {'type': 'workout', 'workout_name': 'PUSH', 'date': dk(4), 'status': 'travel'});

      final ctx = AiSnapshotBuilder.instance.buildAiContext();
      final tw = ctx['this_week_workouts'] as Map<String, dynamic>;
      expect(tw['planned_this_week'], 4,
          reason: '4 type==workout days; only the rest day is excluded.');
    });

    test('current_streak_days has NO weeks*7 fallback (OI-538 Landing 3b)',
        () async {
      await HiveService.instance.userBox.put('profile', {'id': 'u5'});
      await HiveService.instance.userBox.put('progress', {
        'current_phase': 1,
        'current_streak_weeks': 3,
        // no current_streak_days: the old fallback said 21
      });
      final ctx = AiSnapshotBuilder.instance.buildAiContext();
      expect(ctx['current_streak_days'], 0,
          reason: "Home's streak walk; weeks*7 (21) is gone");
    });

    test('a tdee-only profile sends NO target, and says so (OI-538 Landing 3b)',
        () async {
      await HiveService.instance.userBox.put('profile', {
        'id': 'u6',
        'tdee': 2400,
        // no target pack and no BMR inputs: the screens show a placeholder
      });
      final ctx = AiSnapshotBuilder.instance.buildAiContext();
      expect(ctx.containsKey('daily_calorie_target'), isTrue);
      expect(ctx['daily_calorie_target'], isNull,
          reason: 'never tdee (maintenance) and never the placeholder');
      expect(ctx.containsKey('daily_targets'), isTrue);
      expect(ctx['daily_targets'], isNull);
      expect(ctx['targets_are_default'], isTrue);
    });
  });
}
