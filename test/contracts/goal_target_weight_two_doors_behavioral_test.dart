// OI-191: the goal and the target weight agree on EVERY door that changes the goal.
//
// Door 1 (this file, part 1): the coach `switch_goal`, driven end to end through
// the real planner -> cache -> `ToolDispatcher.execute` contract on real Hive
// (the harness of `oi189_plan_end_bound_behavioral_test.dart`). The expired-phase
// scenario has no schedule rows to write, so the profile write is the only
// effect under test. Door 2 (Edit Profile) is in part 2 below.
//
// The oracle for the recomputed targets is `recomputeDerivedTargets` on the
// healed inputs: the SAME function Edit Profile's `recalculateTargets` calls, so
// "both doors write the same numbers" is what the assertions say.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/ai_service.dart' show AiChatResponse;
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/prediction_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/services/regenerate_plan_planner.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_dispatcher.dart';
import 'package:icanbefitter/features/ai_coach/widgets/tool_confirm_card.dart'
    show executedMessageFor;
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/goal_change_stamp.dart';
import 'package:icanbefitter/features/profile/services/goal_change_stamp_flag.dart';
import 'package:icanbefitter/features/profile/services/profile_target_recompute.dart';

final _refProvider = Provider<Ref>((ref) => ref);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const first = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';
  const second = 'dddddddd-0000-0000-0000-000000000000';
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('test_oi191_two_doors');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => tempDir.path,
    );
    Hive.init(tempDir.path);
    GuardedBox.testBypassOwnership = true;
  });

  tearDownAll(() async {
    GuardedBox.testBypassOwnership = false;
    await Hive.close();
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  setUp(() async {
    for (final name in [
      HiveService.configBoxName,
      HiveService.migrationBoxName,
      'userBox_aaaaaaaa',
      'workoutBox_aaaaaaaa',
      'nutritionBox_aaaaaaaa',
      'healthBox_aaaaaaaa',
      'coachBox_aaaaaaaa',
      'userBox_dddddddd',
      'workoutBox_dddddddd',
      'nutritionBox_dddddddd',
      'healthBox_dddddddd',
      'coachBox_dddddddd',
    ]) {
      if (Hive.isBoxOpen(name)) await Hive.box(name).close();
      try {
        await Hive.deleteBoxFromDisk(name);
      } catch (_) {}
    }
    await Hive.openBox(HiveService.configBoxName);
    await Hive.openBox(HiveService.migrationBoxName);
    if (Hive.isBoxOpen(HiveService.exerciseBoxName)) {
      await Hive.box(HiveService.exerciseBoxName).close();
    }
    try {
      await Hive.deleteBoxFromDisk(HiveService.exerciseBoxName);
    } catch (_) {}
    final exBox = await Hive.openBox(HiveService.exerciseBoxName);
    final rows =
        jsonDecode(File('assets/data/exercise_library.json').readAsStringSync())
            as List;
    for (final r in rows.whereType<Map>()) {
      await exBox.put((r['id'] ?? r['name']).toString(), Map<String, dynamic>.from(r));
    }
    HiveService.instance.markInitializedForTests();
    await HiveUserSession.openForUser(first);
    SyncService.pausedForSimulation = true;
  });

  tearDown(() async {
    ToolDispatcher.debugBeforeSwitchGoalProfileWrite = null;
    SyncService.pausedForSimulation = false;
    await HiveUserSession.closeAll();
  });

  group('coach switch_goal writes goal, target weight and targets together', () {
    ProviderContainer makeContainer() {
      final c = ProviderContainer(overrides: [
        authStateProvider.overrideWith((ref) => const Stream.empty()),
        authUserIdTokenProvider.overrideWithValue(first),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    int idSeq = 0;
    ToolIntent intentFor(String id, String goal) => ToolIntent(
          id: id,
          type: 'switch_goal',
          payload: {'new_goal': goal},
          confirmationClass: ConfirmationClass.reviewable,
          previewSummary: '',
          createdAt: DateTime.now(),
        );

    /// An EXPIRED phase: the plan window ended 35 days ago, so the regenerated
    /// block is empty and the profile write is the only effect.
    Future<void> seedExpiredWindow() async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final start = today.subtract(const Duration(days: 62));
      await MigratedKey.write('plan_start_date', start.toIso8601String());
      await MigratedKey.write('plan_end_date',
          start.add(const Duration(days: 27)).toIso8601String());
    }

    Map<String, dynamic> profile({
      String goal = 'lose_fat',
      double target = 71.0,
    }) =>
        {
          'primary_goal': goal,
          'current_weight_kg': 75.0,
          'target_weight_kg': target,
          'height_cm': 175.0,
          'gender': 'male',
          'date_of_birth': '1995-06-15',
          'activity_level': 'moderate',
          'days_per_week': 4,
          'fitness_experience': 'intermediate',
          'pace_preference': 'balanced',
          // Stale values from the OLD goal, so a write is visible.
          'daily_calories': 2000,
          'protein_grams': 150,
        };

    Future<ToolExecutionResult> switchTo(
      String goal, {
      ProviderContainer? container,
    }) async {
      final id = 'intent_oi191_${idSeq++}';
      final result = await RegeneratePlanPlanner.instance.plan(
        weeks: 4,
        goal: goal,
        equipment: 'full_gym',
        daysPerWeek: 4,
      );
      RegeneratePlanPlanner.instance.cache(
        id,
        result.plan,
        result.rawSchedules,
        result.phase,
        result.regenStartWeek,
      );
      return ToolDispatcher.instance.execute(
        (container ?? makeContainer()).read(_refProvider),
        intentFor(id, goal),
      );
    }

    Map<dynamic, dynamic> dataOf(ToolExecutionResult r) => r.data! as Map;

    Map<dynamic, dynamic> stored() =>
        HiveService.instance.userBox.get('profile') as Map;

    test('Cut 71 kg -> Build: the target is seeded and the targets are recomputed', () async {
      await seedExpiredWindow();
      final before = profile();
      await HiveService.instance.userBox.put('profile', before);
      final res = await switchTo('build_muscle');
      expect(res.success, isTrue, reason: '${res.data}');
      final p = stored();
      expect(p['primary_goal'], 'build_muscle');
      expect(p['target_weight_kg'], 78.0, reason: 'Build needs a target above 75 kg');
      final expected = recomputeDerivedTargets(
        <String, dynamic>{...before, 'primary_goal': 'build_muscle', 'target_weight_kg': 78.0},
        now: DateTime.now(),
        bodyFatCalcDisabled: false,
      )!;
      for (final k in ['daily_calories', 'protein_grams', 'carb_grams', 'carbs_grams', 'fat_grams']) {
        expect(p[k], expected[k], reason: k);
      }
      expect(p['daily_calories'], isNot(2000), reason: 'the old goal\'s calories were replaced');
      expect(p['previous_goal'], 'lose_fat');
      expect(p['goal_changed_via'], 'ai_coach');
    });

    test('a target that already fits the new goal is kept', () async {
      await seedExpiredWindow();
      await HiveService.instance.userBox.put('profile', profile(goal: 'general_fitness', target: 80.0));
      final res = await switchTo('build_muscle');
      expect(res.success, isTrue);
      expect(stored()['target_weight_kg'], 80.0);
      expect(stored()['primary_goal'], 'build_muscle');
    });

    test('a profile with no birth date gets the goal and the seed, never a partial target set', () async {
      await seedExpiredWindow();
      final p = profile()..remove('date_of_birth');
      await HiveService.instance.userBox.put('profile', p);
      final res = await switchTo('build_muscle');
      expect(res.success, isTrue);
      expect(stored()['target_weight_kg'], 78.0);
      expect(stored()['daily_calories'], 2000, reason: 'no overlay without a complete profile');
    });

    test('a switch to the goal the profile already has moves no stored value', () async {
      await seedExpiredWindow();
      await HiveService.instance.userBox.put('profile', profile(goal: 'lose_fat', target: 70.0));
      final res = await switchTo('lose_fat');
      expect(res.success, isTrue);
      expect(stored()['daily_calories'], 2000);
      expect(stored()['target_weight_kg'], 70.0);
    });

    // ── AS1b2 (OI-306, diagnose 6d2f9b): the goal-change stamp ──────────────
    // setUp deletes and reopens the config box, so the flag is OFF unless a
    // test turns it on.

    group('goal-change stamp, flag OFF: the three keys exactly as before', () {
      test('a real switch writes all three; the stamp is local time with no zone', () async {
        await seedExpiredWindow();
        await HiveService.instance.userBox.put('profile', profile());
        expect(GoalChangeStampFlag.enabled, isFalse);
        final res = await switchTo('build_muscle');
        expect(res.success, isTrue, reason: '${res.data}');
        final p = stored();
        expect(p['goal_changed_via'], 'ai_coach');
        expect(p['previous_goal'], 'lose_fat');
        final stamp = p['goal_changed_at'] as String;
        expect(stamp.endsWith('Z'), isFalse, reason: 'the old writer: no zone');
        expect(DateTime.parse(stamp).isUtc, isFalse);
        expect(DateTime.now().difference(DateTime.parse(stamp)).inMinutes.abs(), lessThan(5));
      });

      test('a same-goal switch writes all three too (the old writer is unconditional)', () async {
        await seedExpiredWindow();
        await HiveService.instance.userBox.put('profile', profile(goal: 'lose_fat', target: 70.0));
        final res = await switchTo('lose_fat');
        expect(res.success, isTrue);
        final p = stored();
        expect(p['goal_changed_via'], 'ai_coach');
        expect(p['previous_goal'], 'lose_fat');
        expect((p['goal_changed_at'] as String).endsWith('Z'), isFalse);
      });

      test('the keys come after the patch, in the old order', () async {
        await seedExpiredWindow();
        await HiveService.instance.userBox.put('profile', <String, dynamic>{});
        final res = await switchTo('build_muscle');
        expect(res.success, isTrue);
        final keys = stored().keys.map((k) => k.toString()).toList();
        final at = keys.indexOf('goal_changed_at');
        expect(at, greaterThan(keys.indexOf('primary_goal')));
        expect(keys.sublist(at, at + 3), ['goal_changed_at', 'goal_changed_via', 'previous_goal']);
      });
    });

    group('goal-change stamp, flag ON: the writer stamps, the tool does not', () {
      final fixed = DateTime.utc(2026, 12, 19, 19);
      setUp(() async {
        await HiveService.instance.configBox.put(kGoalChangeStampFlag, true);
        addTearDown(() => HiveService.instance.configBox.delete(kGoalChangeStampFlag));
        setTestClockTo(fixed);
        addTearDown(resetTestClock);
      });

      test('a real switch: the stamp is the UTC instant, with the two coach keys', () async {
        await seedExpiredWindow();
        await HiveService.instance.userBox.put('profile', profile());
        final res = await switchTo('build_muscle');
        expect(res.success, isTrue, reason: '${res.data}');
        final p = stored();
        expect(p['goal_changed_at'], '2026-12-19T19:00:00.000Z');
        expect(goalChangeDayKey(p), '2026-12-20');
        expect(p['goal_changed_via'], 'ai_coach');
        expect(p['previous_goal'], 'lose_fat');
      });

      test('a same-goal switch on a profile with NO stamp writes none of the three', () async {
        await seedExpiredWindow();
        await HiveService.instance.userBox.put('profile', profile(goal: 'lose_fat', target: 70.0));
        final res = await switchTo('lose_fat');
        expect(res.success, isTrue);
        final p = stored();
        for (final k in ['goal_changed_at', 'goal_changed_via', 'previous_goal']) {
          expect(p.containsKey(k), isFalse, reason: k);
        }
      });

      test('a same-goal switch keeps a stored stamp byte for byte and adds no coach key', () async {
        await seedExpiredWindow();
        await HiveService.instance.userBox.put('profile', {
          ...profile(goal: 'lose_fat', target: 70.0),
          'goal_changed_at': '2026-11-01T06:00:00.000Z',
        });
        final res = await switchTo('lose_fat');
        expect(res.success, isTrue);
        final p = stored();
        expect(p['goal_changed_at'], '2026-11-01T06:00:00.000Z');
        expect(p.containsKey('goal_changed_via'), isFalse);
        expect(p.containsKey('previous_goal'), isFalse);
      });

      test('the two "changed" rules differ for a legacy rename: targets recomputed, no stamp, no coach key', () async {
        await seedExpiredWindow();
        await HiveService.instance.userBox.put('profile', profile(goal: 'strength', target: 78.0));
        final res = await switchTo('build_muscle');
        expect(res.success, isTrue, reason: '${res.data}');
        final p = stored();
        expect(p['primary_goal'], 'build_muscle');
        expect(p['daily_calories'], isNot(2000), reason: 'goalChange.goalChanged: the stored token changed');
        for (final k in ['goal_changed_at', 'goal_changed_via', 'previous_goal']) {
          expect(p.containsKey(k), isFalse, reason: '$k: isGoalChange says the goal did not change');
        }
      });
    });

    test('the profile readers are refreshed: a cached userProfileProvider sees the new goal', () async {
      await seedExpiredWindow();
      await HiveService.instance.userBox.put('profile', profile());
      final c = makeContainer();
      expect(c.read(userProfileProvider)['primary_goal'], 'lose_fat');
      final res = await switchTo('build_muscle', container: c);
      expect(res.success, isTrue);
      expect(c.read(userProfileProvider)['primary_goal'], 'build_muscle');
    });

    test('a free user\'s cached prediction is marked stale by the switch', () async {
      await seedExpiredWindow();
      await HiveService.instance.userBox.put('profile', profile());
      await switchTo('build_muscle');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(MigratedKey.read<bool>('prediction_stale'), isTrue);
    });

    test('an account switch after the sweep and before the write: nothing is written to either account', () async {
      await seedExpiredWindow();
      await HiveService.instance.userBox.put('profile', profile());
      // The switch lands where a real one would. The second account holds a Cut
      // profile too, so a write that read the owner at write time would land there.
      ToolDispatcher.debugBeforeSwitchGoalProfileWrite = () async {
        await HiveUserSession.openForUser(second);
        await HiveService.instance.userBox.put('profile', profile());
      };
      final res = await switchTo('build_muscle');
      expect(res.success, isFalse);
      expect(stored()['primary_goal'], 'lose_fat', reason: 'the second account was not written');
      expect(stored()['target_weight_kg'], 71.0);
      await HiveUserSession.openForUser(first);
      expect(stored()['primary_goal'], 'lose_fat', reason: 'nor the first');
      expect(stored()['target_weight_kg'], 71.0);
      expect(stored()['daily_calories'], 2000);
    });

    test('a failed plan regeneration still refreshes the profile readers (the write already happened)', () async {
      await seedExpiredWindow();
      await HiveService.instance.userBox.put('profile', profile());
      final c = makeContainer();
      expect(c.read(userProfileProvider)['primary_goal'], 'lose_fat');
      final id = 'intent_oi191_bad_${idSeq++}';
      final result = await RegeneratePlanPlanner.instance.plan(
        weeks: 4,
        goal: 'build_muscle',
        equipment: 'full_gym',
        daysPerWeek: 4,
      );
      // One schedule with an unparseable date: the regeneration fails as a whole.
      // Landing 2a (7c2e91): the goal is already written, so the result is a
      // SUCCESS that says the plan was not rebuilt ("failure means nothing
      // changed"); before, it was a failure and execute() skipped the Train
      // refresh and the dispatched stamp.
      RegeneratePlanPlanner.instance.cache(
        id,
        result.plan,
        [
          {'date': 'not-a-date'}
        ],
        result.phase,
        result.regenStartWeek,
      );
      final res = await ToolDispatcher.instance
          .execute(c.read(_refProvider), intentFor(id, 'build_muscle'));
      expect(res.success, isTrue);
      final data = res.data! as Map;
      expect(data['schedules'], isEmpty);
      expect((data['not_applied'] as List).single,
          {'date': 'not-a-date', 'reason': 'invalid_date'});
      expect(
        executedMessageFor(intentFor(id, 'build_muscle'), data),
        'Goal switched, plan not rebuilt',
      );
      expect(stored()['primary_goal'], 'build_muscle', reason: 'the profile write is not rolled back');
      expect(c.read(userProfileProvider)['primary_goal'], 'build_muscle',
          reason: 'only the every-outcome invalidation refreshes this on a switch whose plan was not rebuilt');
    });

    test('the result tells the coach what else was written', () async {
      await seedExpiredWindow();
      final before = profile();
      await HiveService.instance.userBox.put('profile', before);
      final res = await switchTo('build_muscle');
      expect(res.success, isTrue);
      expect(dataOf(res)['target_weight_kg'], 78.0);
      expect(dataOf(res)['daily_calories'], stored()['daily_calories']);
      expect(dataOf(res)['protein_grams'], stored()['protein_grams']);
      expect(dataOf(res)['daily_calories'], isNot(2000));
    });

    test('a goal change whose target already fits is still a prediction change (no seed)', () async {
      await seedExpiredWindow();
      await HiveService.instance.userBox.put('profile', profile(goal: 'lose_fat', target: 73.0));
      final res = await switchTo('general_fitness');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(res.success, isTrue);
      expect(stored()['target_weight_kg'], 73.0, reason: 'a fitting target is never replaced');
      expect(MigratedKey.read<bool>('prediction_stale'), isTrue);
    });

    test('a same-goal switch that repairs a contradictory target is a prediction change (seed, no goal change)', () async {
      await seedExpiredWindow();
      await HiveService.instance.userBox.put('profile', profile(goal: 'build_muscle', target: 71.0));
      final res = await switchTo('build_muscle');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(res.success, isTrue);
      expect(stored()['target_weight_kg'], 78.0);
      expect(MigratedKey.read<bool>('prediction_stale'), isTrue);
    });

    test('a same-goal switch on a consistent profile neither marks the prediction stale nor reports targets', () async {
      await seedExpiredWindow();
      await HiveService.instance.userBox.put('profile', profile(goal: 'lose_fat', target: 70.0));
      final res = await switchTo('lose_fat');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(res.success, isTrue);
      expect(MigratedKey.read<bool>('prediction_stale'), isNot(true));
      expect(dataOf(res).containsKey('daily_calories'), isFalse);
    });
  });

  group('PredictionService.refreshAfterProfileChange (the PRO branches)', () {
    const reply = 'Weight: 75 → 71. Keep going.';
    AiChatResponse ok() =>
        const AiChatResponse(reply: reply, modelUsed: 'fake', tokensUsed: 1);

    setUp(() async {
      await HiveService.instance.userBox.put('profile', {
        'primary_goal': 'build_muscle',
        'current_weight_kg': 75.0,
        'target_weight_kg': 78.0,
        'full_name': 'Test',
      });
      await MigratedKey.write('prediction_stale', true);
      await MigratedKey.delete('prediction_auto_attempt_day');
    });

    tearDown(() {
      PredictionService.debugPredict = null;
    });

    test('a PRO success regenerates once and clears the stale flag', () async {
      var calls = 0;
      PredictionService.debugPredict = (_) async {
        calls++;
        return ok();
      };
      await PredictionService.instance.refreshAfterProfileChange(isPro: true);
      expect(calls, 1);
      expect(MigratedKey.read<String>('prediction_text'), reply);
      expect(MigratedKey.read<bool>('prediction_stale'), isNot(true));
    });

    test('a PRO failure leaves the prediction marked stale', () async {
      await MigratedKey.delete('prediction_stale');
      PredictionService.debugPredict = (_) async => throw StateError('offline');
      await PredictionService.instance.refreshAfterProfileChange(isPro: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(MigratedKey.read<bool>('prediction_stale'), isTrue);
    });

    test('a second automatic attempt the same day is skipped, spends no request, and marks stale', () async {
      var calls = 0;
      PredictionService.debugPredict = (_) async {
        calls++;
        return ok();
      };
      await PredictionService.instance.refreshAfterProfileChange(isPro: true);
      await MigratedKey.write('prediction_stale', false);
      await PredictionService.instance.refreshAfterProfileChange(isPro: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(calls, 1, reason: 'the once-per-IST-day gate');
      expect(MigratedKey.read<bool>('prediction_stale'), isTrue);
    });

    test('a free user is marked stale without a request', () async {
      await MigratedKey.delete('prediction_stale');
      var calls = 0;
      PredictionService.debugPredict = (_) async {
        calls++;
        return ok();
      };
      await PredictionService.instance.refreshAfterProfileChange(isPro: false);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(calls, 0);
      expect(MigratedKey.read<bool>('prediction_stale'), isTrue);
    });

    test('an account switch while the request is in flight stamps nothing on the new account', () async {
      PredictionService.debugPredict = (_) async {
        await HiveUserSession.openForUser(second);
        return const AiChatResponse(reply: '', modelUsed: 'fake', tokensUsed: 0);
      };
      await MigratedKey.delete('prediction_stale');
      await PredictionService.instance.refreshAfterProfileChange(isPro: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(HiveUserSession.currentOwnerFullId, second);
      expect(MigratedKey.read<bool>('prediction_stale'), isNot(true),
          reason: 'markStale would write the NEW account\'s box');
      expect(MigratedKey.read<String>('prediction_text'), isNull);
    });
  });

  group('source order pins (presence only; the behaviour is above)', () {
    final src = File('lib/features/ai_coach/services/tool_dispatcher.dart').readAsStringSync();
    final a = src.indexOf('Future<ToolExecutionResult> _executeSwitchGoal(');
    final b = src.indexOf('Future<ToolExecutionResult> _executeCreateCustomTemplate(');
    final body = src.substring(a, b);

    test('the owner is captured before the sweep, and the write is patchProfileWith', () {
      final capture = body.indexOf('HiveUserSession.currentOwnerFullId');
      final sweep = body.indexOf('.sweepNonCompletedRowsPastPlanEnd()');
      expect(capture, isNonNegative);
      expect(capture, lessThan(sweep));
      expect(body.contains('patchProfileWith('), isTrue);
      expect(body.contains('stillOwner: owned'), isTrue);
      expect(RegExp(r'patchProfile\(').hasMatch(body), isFalse,
          reason: 'the unguarded write must not come back');
    });

    test('the profile readers are invalidated right after the write, before any schedule write', () {
      final inv = body.indexOf('invalidateProfileDerivedSurfaces(ref.invalidate');
      final loop = body.indexOf('for (final schedule in rawSchedules)');
      final write = body.indexOf('patchProfileWith(');
      expect(inv, greaterThan(write));
      expect(inv, lessThan(loop),
          reason: 'every outcome after the write (a failed plan regeneration too) leaves the readers fresh');
    });
  });
}
