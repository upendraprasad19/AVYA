@Timeout(Duration(minutes: 5))
library;

// a2d9f4 - BEHAVIOURAL. Crashlytics (build 50, 2026-11-22): `Bad state:
// HiveUserSession not opened - cannot wrap user-scoped box "healthBox"` thrown
// from BiometricNotifier.build while a tester signed out of one account and into
// another. A provider that watches `authUserIdTokenProvider` is REBUILT the
// moment the session closes, and a build() that reads a raw user-scoped box
// (`HiveService.instance.healthBox` is `GuardedBox.rawBox`, and a repository
// read goes through the same getters) throws in three states:
//   A  Hive torn down while the auth user is still set (the empty stub's
//      rawBox throws),
//   B  both gone (guarded_box.dart's loud StateError),
//   C  the auth user and the Hive owner disagree (an account swap: the empty
//      stub again).
// A probe over every provider that watches the token found 32 that threw (the
// first fix covered 10; the class sweep found the rest). Each now returns its empty
// value on the `'<anon>'` token (the pattern body_measurements_provider.dart
// already used) and rebuilds with the real data once the token flips back.
//
// Real Hive, the real token provider, the real notifiers. Only the auth-state
// stream and the live auth uid (the seam guarded_box shares) are stood in for.
//
// Diagnose: docs/diagnoses/2026-11-24-signed-out-provider-rebuild-a2d9f4.md

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/reminder_time_flag.dart';
import 'package:icanbefitter/features/profile/services/profile_target_recompute.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/water_target_service.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/providers/coach_opening_provider.dart';
import 'package:icanbefitter/features/ai_coach/providers/free_ai_provider.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/providers/pending_tool_intents_provider.dart';
import 'package:icanbefitter/features/ai_coach/services/coach_opening.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:icanbefitter/features/home/providers/first_week_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/home/providers/device_pr_flags_provider.dart';
import 'package:icanbefitter/features/home/providers/missed_question_provider.dart';
import 'package:icanbefitter/features/home/providers/pr_series_provider.dart';
import 'package:icanbefitter/features/home/providers/sick_days_provider.dart';
import 'package:icanbefitter/features/home/providers/free_ai_ending_provider.dart';
import 'package:icanbefitter/features/home/providers/welcome_back_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/diet_plan_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/diet_serving_view_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/diet_supplements_active_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/meals_by_day_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/core/constants/food_types.dart';
import 'package:icanbefitter/features/nutrition/repositories/nutrition_repository.dart';
import 'package:icanbefitter/features/nutrition/services/diet_serving_label.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_strategy_state.dart';
import 'package:icanbefitter/features/nutrition/services/past_meals.dart';
import 'package:icanbefitter/features/onboarding/providers/onboarding_provider.dart';
import 'package:icanbefitter/features/profile/providers/body_measurements_provider.dart';
import 'package:icanbefitter/features/profile/providers/measurement_flag_provider.dart';
import 'package:icanbefitter/features/profile/providers/measurement_prompt_provider.dart';
import 'package:icanbefitter/features/profile/providers/body_fat_prompt_provider.dart';
import 'package:icanbefitter/features/profile/providers/notifications_inbox_provider.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/providers/card_rights_provider.dart';
import 'package:icanbefitter/features/profile/providers/daily_burn_provider.dart';
import 'package:icanbefitter/features/profile/providers/low_food_days_provider.dart';
import 'package:icanbefitter/features/profile/providers/goal_forecast_provider.dart';
import 'package:icanbefitter/features/profile/providers/goal_reached_provider.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/services/daily_burn.dart';
import 'package:icanbefitter/features/profile/providers/photo_check_in_provider.dart';
import 'package:icanbefitter/features/profile/providers/photo_timeline_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_completeness_provider.dart';
import 'package:icanbefitter/features/profile/providers/progress_review_inputs_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/providers/promotion_history_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposal_decisions_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/providers/referral_eligibility_provider.dart';
import 'package:icanbefitter/features/profile/providers/referral_summary_provider.dart';
import 'package:icanbefitter/features/profile/providers/wake_up_time_provider.dart';
import 'package:icanbefitter/features/profile/providers/week_recap_provider.dart';
import 'package:icanbefitter/features/profile/providers/weekly_report_data_provider.dart';
import 'package:icanbefitter/features/train/providers/next_card_provider.dart';
import 'package:icanbefitter/features/train/providers/day_swap_provider.dart';
import 'package:icanbefitter/features/train/providers/phase_build_running_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../helpers/hive_test_setup.dart';

/// One provider under test: how to read it, what its signed-out value is, and
/// (where a one-line seed makes it cheap) a real value to prove it comes back.
class _Case {
  _Case(
    this.name,
    this.provider, {
    this.isEmpty,
    this.seed,
    this.isSeeded,
    this.listen,
    this.read,
    this.onSignedIn,
  });
  final String name;
  // Typed loosely on purpose: ProviderListenable is not exported by Riverpod 3,
  // and the container accepts the concrete provider at run time.
  final dynamic provider;

  /// The value served while the token is '<anon>'; null = "any value, only
  /// the absence of an error is pinned" (downstream providers and controls).
  final bool Function(dynamic value)? isEmpty;
  final Future<void> Function()? seed;

  /// The value signed in (with [seed] written, when there is one).
  final bool Function(dynamic value)? isSeeded;

  /// Typed listen / read for a provider whose state type is nullable: the
  /// dynamic `container.listen` call trips a Riverpod quirk on those.
  final void Function(ProviderContainer c, void Function(Object e) onError)?
      listen;
  final Object? Function(ProviderContainer c)? read;

  /// What the sign-in brings beside the token (the restore, for a provider
  /// that waits for it); run before the value is expected back.
  final void Function()? onSignedIn;
}

String get _today => istDateStr(DateTime.now());
String get _tomorrow => istDateStr(DateTime.now().add(const Duration(days: 1)));

Future<void> _profile(Map<String, dynamic> p) =>
    HiveService.instance.userBox.put('profile', p);

Map<String, dynamic> _dietPlan(String mealName) => {
      'id': 'diet_plan_1',
      'created_at': '2026-11-14T08:00:00.000',
      'food_type': 'non_veg',
      'meals': [
        {
          'name': mealName,
          'items': [
            {
              'food_id': 'F0019',
              'name': 'Chicken Breast (grilled)',
              'serving_desc': '1 piece',
              'serving_g': 120.0,
              'calories': 198,
              'protein': 37,
              'carbs': 0,
              'fat': 4,
              'category': 'protein',
            },
          ],
        },
      ],
    };

/// The sign-in clears the marker; the restore that follows it sets it.
void _restoreSettled() {
  SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
  SyncService.instance.restoreCompletedTick.value++;
}

/// Five weeks of Mon Wed Fri sessions on a plan of Mon Tue Thu that runs for
/// three more weeks.
Future<void> _otherTrainingDays() async {
  // The rule waits for the restore of this run.
  HiveUserSession.debugCurrentUidResolverForTests =
      () => HiveUserSession.currentOwnerFullId;
  _restoreSettled();
  await MigratedKey.write('isPro', true); // PRO cards
  await _profile({'days_per_week': 3});
  final box = HiveService.instance.workoutBox;
  for (var i = 1; i <= 35; i++) {
    final d = DaySwapRules.addDays(_today, -i);
    if (![1, 3, 5].contains(DaySwapRules.utcDate(d).weekday)) continue;
    await box.put('wlog_$d', {'type': 'workout_log', 'date': d});
  }
  final monday = DaySwapRules.mondayOf(_today);
  for (var i = 0; i < 28; i++) {
    final d = DaySwapRules.addDays(monday, i);
    final on = const [0, 1, 3].contains(i % 7);
    await box.put('schedule_$d', {
      'date': d,
      'type': on ? 'workout' : 'rest',
      'status': on ? 'planned' : 'rest',
      'exercises': on ? [1] : [],
    });
  }
  await MigratedKey.write(
      'plan_end_date', '${DaySwapRules.addDays(monday, 27)}T00:00:00.000');
}

/// A core lift swapped out of three workouts and never done.
Future<void> _swappedAwayLift() async {
  HiveUserSession.debugCurrentUidResolverForTests =
      () => HiveUserSession.currentOwnerFullId;
  _restoreSettled();
  await MigratedKey.write('isPro', true); // PRO cards
  await _sessionsReadBack();
  await _profile({'fitness_experience': 'beginner'});
  await HiveService.instance.exerciseBox.put('E002', {
    'id': 'E002',
    'name': 'Dumbbell Bench Press',
    'core_levels': ['beginner', 'intermediate', 'advanced'],
  });
  for (final back in const [1, 3, 5]) {
    final d = DaySwapRules.addDays(_today, -back);
    await HiveService.instance.workoutBox.put('session_changes_$d', {
      'type': 'session_changes',
      'v': 1,
      'sessions': [
        {
          'id': 's$back',
          'completed_at': '${d}T06:00:00.000Z',
          'planned': [
            {'slot': 0, 'exercise_id': 'E002', 'name': 'Dumbbell Bench Press'},
          ],
          'final': [
            {'slot': 0, 'exercise_id': 'E006', 'name': 'Dumbbell Fly'},
          ],
        },
      ],
    });
  }
}

/// AS5b-3: six workouts of this phase, the last of three lifts not done.
Future<void> _lastSetsNotDone() async {
  HiveUserSession.debugCurrentUidResolverForTests =
      () => HiveUserSession.currentOwnerFullId;
  _restoreSettled();
  await MigratedKey.write('isPro', true); // PRO cards
  await _sessionsReadBack();
  await _profile({'session_duration_minutes': 60});
  final start = DaySwapRules.addDays(_today, -20);
  await MigratedKey.write('plan_start_date', '${start}T00:00:00.000');
  await MigratedKey.write('last_phase_profile', {'session_minutes': 60});
  for (var back = 1; back <= 6; back++) {
    final d = DaySwapRules.addDays(_today, -back);
    await HiveService.instance.workoutBox.put('session_changes_$d', {
      'type': 'session_changes',
      'v': 1,
      'sessions': [
        {
          'id': 's$back',
          'completed_at': '${d}T06:00:00.000Z',
          'planned': [
            for (var i = 0; i < 3; i++) {'slot': i, 'name': 'L$i', 'sets': 3},
          ],
          'final': [
            for (var i = 0; i < 3; i++)
              {
                'slot': i,
                'name': 'L$i',
                'sets': 3,
                'checked': i < 2 ? 3 : 0,
                'warmups': 0,
                'write_failed': false,
                'chat': 'none',
              },
          ],
        },
      ],
    });
  }
}

/// Two of three chest sets done in four workouts, and a plan with room.
Future<void> _chestSetsNotDone() async {
  HiveUserSession.debugCurrentUidResolverForTests =
      () => HiveUserSession.currentOwnerFullId;
  _restoreSettled();
  await MigratedKey.write('isPro', true); // PRO cards
  await _profile(
      {'fitness_experience': 'beginner', 'primary_goal': 'build_muscle'});
  await HiveService.instance.userBox.put('progress', {'current_phase': 1});
  await MigratedKey.write('plan_end_date', '${_today}T00:00:00.000');
  await HiveService.instance.exerciseBox.put('E002', {
    'id': 'E002',
    'name': 'Dumbbell Bench Press',
    'primary_muscles': ['Chest'],
    'logging_type': 'weight_reps',
  });
  for (final back in const [1, 3, 5, 7]) {
    final d = DaySwapRules.addDays(_today, -back);
    final box = HiveService.instance.workoutBox;
    await box.put('schedule_$d', {
      'date': d,
      'phase': 1,
      'week': 3,
      'exercises': [
        {
          'exercise_id': 'E002',
          'exercise_name': 'Dumbbell Bench Press',
          'sets': 3,
        },
      ],
    });
    await box.put('session_changes_$d', {
      'type': 'session_changes',
      'v': 1,
      'sessions': [
        {
          'id': 's$back',
          'completed_at': '${d}T06:00:00.000Z',
          'planned': [
            {
              'slot': 0,
              'exercise_id': 'E002',
              'name': 'Dumbbell Bench Press',
              'sets': 3,
            },
          ],
          'final': [
            {
              'slot': 0,
              'exercise_id': 'E002',
              'name': 'Dumbbell Bench Press',
              'sets': 3,
              'checked': 2,
              'warmups': 0,
              'write_failed': false,
              'chat': 'none',
            },
          ],
        },
      ],
    });
  }
}

/// The stored sessions came back once on this phone.
Future<void> _sessionsReadBack() => HiveService.instance.workoutBox
    .put('cloud_restored_session_changes', 1);

/// Five workouts begun at 6:45 PM and none in the profile.
Future<void> _fiveEvenings() async {
  HiveUserSession.debugCurrentUidResolverForTests =
      () => HiveUserSession.currentOwnerFullId;
  _restoreSettled();
  await _sessionsReadBack();
  await ReminderTimeFlag.debugSet(true);
  await _profile({});
  for (var back = 1; back <= 5; back++) {
    final d = DaySwapRules.addDays(_today, -back);
    await HiveService.instance.workoutBox.put('session_changes_$d', {
      'type': 'session_changes',
      'v': 1,
      'sessions': [
        {
          'id': 's$back',
          'started_at': '${d}T13:15:00.000Z',
          'completed_at': '${d}T14:00:00.000Z',
          'planned': const <Object?>[],
          'final': const <Object?>[],
        },
      ],
    });
  }
}

/// Rice, dal and roti on each of the last seven days.
Future<void> _usualFoods() async {
  HiveUserSession.debugCurrentUidResolverForTests =
      () => HiveUserSession.currentOwnerFullId;
  _restoreSettled();
  await MigratedKey.write('isPro', true); // PRO cards
  await _profile({'diet_preference': 'non_veg'});
  await HiveService.instance.foodBox.putAll({
    for (final r in (jsonDecode(File('assets/data/food_database.json')
        .readAsStringSync()) as List).whereType<Map>())
      r['id'] as String: r,
  });
  final today = _today; // read once: midnight must not fall between two days
  for (var back = 1; back <= 7; back++) {
    final d = DaySwapRules.addDays(today, -back);
    await HiveService.instance.nutritionBox.put('nlog_$d', {
      'type': 'food_log',
      'date': d,
      'meal_type': 'lunch',
      'items': [
        for (final n in const ['Rice', 'Dal', 'Roti'])
          {'name': n, 'calories': 100, 'protein': 5},
      ],
    });
  }
}

/// Seven full days whose breakfast has 5 g of protein.
Future<void> _shortBreakfast() async {
  await _usualFoods();
  await _profile({
    'diet_preference': 'non_veg',
    'daily_calories': 2200,
    'protein_grams': 130,
    'carb_grams': 270,
    'fat_grams': 66,
  });
  NutritionRepository.instance.reconcileTargetHistory();
  final today = _today; // read once, as above
  for (var back = 1; back <= 7; back++) {
    final d = DaySwapRules.addDays(today, -back);
    // The lunch key is `_usualFoods`' own, so its row is replaced.
    for (final (key, meal, protein) in [
      ('nlog_b_$d', 'breakfast', 5),
      ('nlog_$d', 'lunch', 30),
      ('nlog_d_$d', 'dinner', 30),
    ]) {
      await HiveService.instance.nutritionBox.put(key, {
        'type': 'food_log',
        'date': d,
        'meal_type': meal,
        'total_calories': 900,
        'total_protein': protein,
        'items': [
          {'name': 'Papad', 'calories': 900, 'protein': protein},
        ],
      });
    }
  }
}

/// Ten weeks at 2,100 kcal and a steady 80 kg, for a man the formula gives
/// 2,564: the calorie card is his.
Future<void> _burnUnderTheFormula() async {
  HiveUserSession.debugCurrentUidResolverForTests =
      () => HiveUserSession.currentOwnerFullId;
  _restoreSettled();
  const p = <String, dynamic>{
    'current_weight_kg': 80.0,
    'height_cm': 175.0,
    'date_of_birth': '2000-06-01',
    'gender': 'male',
    'primary_goal': 'lose_fat',
    'target_weight_kg': 74.0,
    'lifestyle_activity': 'desk_job',
    'days_per_week': 4,
    'pace_preference': 'balanced',
  };
  await _profile({...p, ...?recomputeDerivedTargets(p, now: nowWall())});
  final today = _today; // read once, as above
  for (var back = 0; back <= 70; back++) {
    final d = DaySwapRules.addDays(today, -back);
    for (final meal in const ['lunch', 'dinner']) {
      await HiveService.instance.nutritionBox.put('nlog_${meal}_$d', {
        'type': 'food_log',
        'date': d,
        'meal_type': meal,
        'total_calories': 1050,
        'items': [
          {'name': 'Rice', 'calories': 1050},
        ],
      });
    }
    await HiveService.instance.healthBox.put('weight_$d',
        {'type': 'weight_log', 'date': d, 'weight_kg': 80.0});
  }
}

const _otherUser = 'aaaaaaaa-1111-2222-3333-444444444444';

/// Mentions of `authUserIdTokenProvider` per file under lib/ (import and
/// comment lines excluded; any spelling counts: `ref.watch(...)`, a multi-line
/// watch, `.select`, `ref.read`, `ref.listen`). The completeness tripwire in main().
const _kTokenWatchSites = <String, int>{
  'lib/core/services/service_providers.dart': 1,
  'lib/features/admin/providers/admin_dashboard_provider.dart': 1,
  'lib/features/ai_coach/providers/coach_opening_provider.dart': 1,
  'lib/features/ai_coach/providers/free_ai_provider.dart': 1,
  'lib/features/ai_coach/providers/ai_coach_provider.dart': 7,
  // AS6b-1b: reads no box; it only forgets with the account.
  'lib/features/ai_coach/providers/coach_shown_suggestion_provider.dart': 1,
  'lib/features/ai_coach/providers/pending_tool_intents_provider.dart': 1,
  // AS6a: a read in a send, no provider: whose boxes are open is asked there.
  'lib/features/ai_coach/services/coach_log_for_turn.dart': 1,
  'lib/features/auth/providers/auth_invalidation_provider.dart': 1,
  'lib/features/home/providers/device_pr_flags_provider.dart': 1,
  'lib/features/home/providers/first_week_provider.dart': 1,
  'lib/features/home/providers/free_ai_ending_provider.dart': 1,
  'lib/features/home/providers/home_provider.dart': 19,
  'lib/features/home/providers/missed_question_provider.dart': 1,
  'lib/features/home/providers/pr_series_provider.dart': 1,
  'lib/features/home/providers/sick_days_provider.dart': 1,
  'lib/features/home/providers/welcome_back_provider.dart': 1,
  'lib/features/home/widgets/health_reconnect_slot.dart': 3,
  'lib/features/home/widgets/home_weight_trend_card.dart': 1,
  'lib/features/nutrition/providers/diet_plan_provider.dart': 2,
  'lib/features/nutrition/providers/diet_serving_view_provider.dart': 1,
  'lib/features/nutrition/providers/diet_supplements_active_provider.dart': 1,
  'lib/features/nutrition/providers/meals_by_day_provider.dart': 3,
  'lib/features/nutrition/providers/nutrition_history_provider.dart': 2,
  'lib/features/nutrition/providers/nutrition_provider.dart': 12,
  'lib/features/nutrition/screens/diet_plan_screen.dart': 4,
  // Step 5b: the Move sheet only CLOSES itself when the account changes (it
  // reads no box in build; the writer calls are injected closures).
  'lib/features/nutrition/widgets/move_meal_sheet.dart': 2,
  'lib/features/onboarding/providers/onboarding_provider.dart': 1,
  'lib/features/profile/providers/body_measurements_provider.dart': 3,
  // The card and the server answer behind it: one watch each.
  'lib/features/profile/providers/body_fat_prompt_provider.dart': 2,
  'lib/features/profile/providers/measurement_flag_provider.dart': 1,
  'lib/features/profile/providers/measurement_prompt_provider.dart': 1,
  'lib/features/profile/providers/notifications_inbox_provider.dart': 1,
  // 2 = the watch in build() + the read in the guard; build() reads no box, so
  // no `_cases()` entry (captains_log_announced_behavioral_test.dart).
  'lib/features/profile/providers/captains_log_news_provider.dart': 2,
  'lib/features/profile/providers/low_food_days_provider.dart': 1,
  'lib/features/profile/providers/captains_log_provider.dart': 1,
  'lib/features/profile/providers/daily_burn_provider.dart': 1,
  'lib/features/profile/providers/goal_forecast_provider.dart': 1,
  // 2 = the watch in build() + the read in dismiss().
  'lib/features/profile/providers/goal_reached_provider.dart': 2,
  'lib/features/profile/providers/photo_check_in_provider.dart': 1,
  'lib/features/profile/providers/photo_timeline_provider.dart': 1,
  // AS3a: 2 = the watch in build() + the read in decide(); 1 = the watch.
  // The first reads userBox since AS3b-1 (a case below).
  'lib/features/profile/providers/proposal_decisions_provider.dart': 2,
  // The guard of what counts the user's own logs; no provider of its own.
  'lib/features/profile/providers/own_logs_back.dart': 1,
  // AS6e-1c: build() reads no box, so no `_cases()` entry
  // (progress_review_app_behavioral_test.dart).
  'lib/features/profile/providers/progress_review_provider.dart': 1,
  // OI-793: reads the workout box (a case below).
  'lib/features/profile/providers/progress_review_inputs_provider.dart': 1,
  // AS6e-3a: reads userBox (a case below).
  'lib/features/profile/providers/card_rights_provider.dart': 1,
  // AS6e-3b: 2 = the watch in build() + the read in the guard; build() reads no
  // box (progress_review_news_behavioral_test.dart).
  'lib/features/profile/providers/progress_review_news_provider.dart': 2,
  'lib/features/profile/providers/proposals_provider.dart': 1,
  'lib/features/profile/screens/photo_then_vs_now_screen.dart': 1,
  'lib/features/profile/screens/photo_timeline_viewer.dart': 1,
  // Two providers, no box read (nothing to serve stale): no `_cases()` entry.
  'lib/features/profile/services/progress_photo_bytes.dart': 2,
  'lib/features/profile/providers/profile_completeness_provider.dart': 1,
  // The seventh is the owner of an "off" of the health sync (OI-776).
  'lib/features/profile/providers/profile_provider.dart': 7,
  'lib/features/profile/providers/promotion_history_provider.dart': 1,
  'lib/features/profile/providers/referral_eligibility_provider.dart': 1,
  'lib/features/profile/providers/referral_summary_provider.dart': 6,
  'lib/features/profile/providers/wake_up_time_provider.dart': 1,
  'lib/features/profile/providers/week_recap_provider.dart': 1,
  'lib/features/profile/providers/weekly_report_data_provider.dart': 1,
  'lib/features/profile/widgets/measurements_card.dart': 1,
  'lib/features/profile/widgets/measurements_card_frame.dart': 1,
  'lib/features/train/providers/day_swap_provider.dart': 2,
  // First month 1d: reads schedule rows (a case below).
  'lib/features/train/providers/next_card_provider.dart': 1,
  'lib/features/train/providers/phase_build_running_provider.dart': 1,
  'lib/features/train/providers/preview_plan_provider.dart': 1,
  'lib/features/train/providers/train_provider.dart': 7,
  'lib/features/train/providers/video_render_provider.dart': 1,
  // First month 1e: the booked flag, forgotten with the account; reads no box
  // (the offer itself asks ownLogsAreBack).
  'lib/features/train/providers/week_offer_provider.dart': 1,
  'lib/features/train/widgets/swap_confirm_sheet.dart': 1,
  'lib/shared/mixins/hive_tab_scaffold.dart': 1,
  // 2 = the multi-line import's `show` line + the watch in playBuyerUidProvider
  // (OI-519: static reads of the auth uid and the Hive owner, never a box, so no
  // case; it needs a live Supabase client, which a pure-VM test does not have).
  'lib/shared/widgets/paywall_play_body.dart': 2,
};

List<_Case> _cases() => <_Case>[
  // ── the first ten (the Crashlytics crash is biometricProvider) ──────────
  _Case(
    'biometricProvider (the Crashlytics crash)',
    biometricProvider,
    isEmpty: (v) =>
        v is BiometricData && v.stepsToday == null && !v.isSyncEnabled,
    seed: () async {
      await HiveService.instance.configBox.put('health_sync_enabled', true);
      await HiveService.instance.healthBox.put('steps_log_x', {
        'date': _today,
        'type': 'step_log',
        'steps': 4321,
      });
    },
    isSeeded: (v) =>
        v is BiometricData && v.isSyncEnabled && v.stepsToday == 4321,
  ),
  _Case(
    'wakeUpTimeProvider (OI-737)',
    wakeUpTimeProvider,
    isEmpty: (v) => v == null,
    seed: () => _profile({'wake_up_time': '06:30:00'}),
    isSeeded: (v) => v == '06:30',
    listen: (c, onError) => c.listen<String?>(
        wakeUpTimeProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(wakeUpTimeProvider),
  ),
  _Case(
    'freeReviewOnProvider (AS6e-3a)',
    freeReviewOnProvider,
    isEmpty: (v) => v == null,
    seed: () => HiveService.instance.userBox.put('free_review_on', '2026-12-20'),
    isSeeded: (v) => v == '2026-12-20',
    listen: (c, onError) => c.listen<String?>(
        freeReviewOnProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(freeReviewOnProvider),
  ),
  // OI-793: it reads the workout box itself for the six sections. Between two
  // accounts it says that the logs are not back, never "failed".
  _Case(
    'progressReviewInputsProvider (OI-793)',
    progressReviewInputsProvider,
    isEmpty: (v) => v is ReviewInputsWaiting,
  ),
  _Case(
    'proposalDecisionsProvider (AS3b-1)',
    proposalDecisionsProvider,
    isEmpty: (v) => v is List && v.isEmpty,
    seed: () => HiveService.instance.userBox.put('proposal_decisions', {
      'v': 1,
      'pulled': true,
      'events': [
        {
          'id': '3f2b8c1e-0a4d-4e6f-9b7a-000000000001',
          'code': 'n1',
          'proposal_key': 'k',
          'kind': 'stop',
          'ist_day': '2026-12-22',
          'seq': 1,
          'payload': <String, dynamic>{},
        },
      ],
    }),
    isSeeded: (v) => v is List && v.length == 1,
  ),
  _Case(
    'trainingDaysCandidateProvider (AS5b-2)',
    trainingDaysCandidateProvider,
    isEmpty: (v) => v == null,
    seed: _otherTrainingDays,
    isSeeded: (v) => v is Proposal && v.key == 't1:135',
    listen: (c, onError) => c.listen<Proposal?>(
        trainingDaysCandidateProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(trainingDaysCandidateProvider),
    onSignedIn: _restoreSettled,
  ),
  _Case(
    'swapAwayCandidateProvider (AS5c-1)',
    swapAwayCandidateProvider,
    isEmpty: (v) => v == null,
    seed: _swappedAwayLift,
    isSeeded: (v) => v is Proposal && v.key == 't4:E002',
    listen: (c, onError) => c.listen<Proposal?>(
        swapAwayCandidateProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(swapAwayCandidateProvider),
    onSignedIn: _restoreSettled,
  ),
  _Case(
    'volumeStepCandidateProvider (AS5c-2)',
    volumeStepCandidateProvider,
    isEmpty: (v) => v == null,
    seed: _chestSetsNotDone,
    isSeeded: (v) => v is Proposal && v.key == 't3:Chest:fewer',
    listen: (c, onError) => c.listen<Proposal?>(
        volumeStepCandidateProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(volumeStepCandidateProvider),
    onSignedIn: _restoreSettled,
  ),
  _Case(
    'sessionLengthCandidateProvider (AS5b-3)',
    sessionLengthCandidateProvider,
    isEmpty: (v) => v == null,
    seed: _lastSetsNotDone,
    isSeeded: (v) => v is Proposal && v.key == 't2:60:45',
    listen: (c, onError) => c.listen<Proposal?>(
        sessionLengthCandidateProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(sessionLengthCandidateProvider),
    onSignedIn: _restoreSettled,
  ),
  _Case(
    'usualFoodsCandidateProvider (AS4b-2)',
    usualFoodsCandidateProvider,
    isEmpty: (v) => v == null,
    seed: _usualFoods,
    isSeeded: (v) =>
        v is Proposal && v.reason == 'You often eat dal, rice and roti.',
    listen: (c, onError) => c.listen<Proposal?>(
        usualFoodsCandidateProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(usualFoodsCandidateProvider),
    onSignedIn: _restoreSettled,
  ),
  _Case(
    'proteinMealCandidateProvider (AS4b-3)',
    proteinMealCandidateProvider,
    isEmpty: (v) => v == null,
    seed: _shortBreakfast,
    isSeeded: (v) => v is Proposal && v.key == 'n3:breakfast',
    listen: (c, onError) => c.listen<Proposal?>(
        proteinMealCandidateProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(proteinMealCandidateProvider),
    onSignedIn: _restoreSettled,
  ),
  _Case(
    'burnCandidateProvider (AS4a-4, the calorie card)',
    burnCandidateProvider,
    isEmpty: (v) => v == null,
    seed: _burnUnderTheFormula,
    isSeeded: (v) => v is Proposal && v.code == ProposalCode.n2,
    listen: (c, onError) => c.listen<Proposal?>(
        burnCandidateProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(burnCandidateProvider),
    onSignedIn: _restoreSettled,
  ),
  _Case(
    'reminderTimeCandidateProvider (R1, the usual training time)',
    reminderTimeCandidateProvider,
    isEmpty: (v) => v == null,
    seed: _fiveEvenings,
    isSeeded: (v) => v is Proposal && v.key == 'r1:18:45',
    listen: (c, onError) => c.listen<Proposal?>(
        reminderTimeCandidateProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(reminderTimeCandidateProvider),
    onSignedIn: _restoreSettled,
  ),
  _Case(
    'dietPlanRequestProvider (AS4b-2)',
    dietPlanRequestProvider,
    isEmpty: (v) => v is ({FoodType foodType, DietPlanRequest request}) &&
        v.foodType == kDefaultFoodType,
    seed: () => _profile({'diet_preference': 'vegan'}),
    isSeeded: (v) => v is ({FoodType foodType, DietPlanRequest request}) &&
        v.foodType == FoodType.vegan,
  ),
  _Case(
    'todayWeightLoggedProvider',
    todayWeightLoggedProvider,
    isEmpty: (v) => v == false,
    seed: () => HiveService.instance.healthBox
        .put('weight_$_today', {'date': _today, 'weight_kg': 70.0}),
    isSeeded: (v) => v == true,
  ),
  _Case(
    'photoCheckInProvider (weight photo timeline, slice 1)',
    photoCheckInProvider,
    isEmpty: (v) =>
        v is PhotoCheckInState && !v.doneThisWeek && !v.canAddMore,
    seed: () => HiveService.instance.userBox.put('progress_photo_index', [
      {
        'id': 'p1',
        'storage_path': 'u/p1.jpg',
        'body_area': 'checkin',
        'taken_at': nowWall().toUtc().toIso8601String(),
        'weight_kg_at_time': null,
        'created_at': nowWall().toUtc().toIso8601String(),
      }
    ]),
    isSeeded: (v) => v is PhotoCheckInState && v.doneThisWeek,
  ),
  _Case(
    'photoTimelineProvider (weight photo timeline, slice 2b-i)',
    photoTimelineProvider,
    isEmpty: (v) => v is List && v.isEmpty,
    seed: () => HiveService.instance.userBox.put('progress_photo_index', [
      {
        'id': 'p1',
        'storage_path': 'u/p1.jpg',
        'body_area': 'checkin',
        'taken_at': nowWall().toUtc().toIso8601String(),
        'weight_kg_at_time': null,
        'created_at': nowWall().toUtc().toIso8601String(),
      }
    ]),
    isSeeded: (v) => v is List && v.length == 1,
  ),
  _Case(
    'waterIntakeProvider',
    waterIntakeProvider,
    isEmpty: (v) => v == 0,
    seed: () => HiveService.instance.healthBox.put('water_ml_$_today', 500),
    isSeeded: (v) => v == 500,
  ),
  _Case(
    'urineColorProvider',
    urineColorProvider,
    isEmpty: (v) => v == -1,
    seed: () => HiveService.instance.healthBox
        .put('urine_color_$_today', {'index': 3}),
    isSeeded: (v) => v == 3,
  ),
  _Case(
    'dailyNutritionProvider',
    dailyNutritionProvider,
    isEmpty: (v) =>
        v is DailyNutritionData &&
        v.calories == 0 &&
        v.meals.values.every((m) => m.isEmpty),
    seed: () => HiveService.instance.nutritionBox.put('nlog_seed', {
      'date': _today,
      'meal_type': 'lunch',
      'total_calories': 500.0,
      'total_protein': 30.0,
    }),
    isSeeded: (v) => v is DailyNutritionData && v.meals['lunch']!.isNotEmpty,
  ),
  _Case(
    'weeklyNutritionProvider',
    weeklyNutritionProvider,
    isEmpty: (v) => v is WeeklyNutritionData && v.avgCalories == 0,
    seed: () => HiveService.instance.nutritionBox.put('nlog_seed', {
      'date': _today,
      'meal_type': 'lunch',
      'total_calories': 600.0,
      'total_protein': 40.0,
    }),
    isSeeded: (v) => v is WeeklyNutritionData && v.avgCalories > 0,
  ),
  _Case(
    'savedMealsProvider',
    savedMealsProvider,
    isEmpty: (v) => v is List && v.isEmpty,
    seed: () => HiveService.instance.nutritionBox
        .put('meal_seed', {'is_template': true, 'name': 'Seed meal'}),
    isSeeded: (v) => v is List && v.length == 1,
  ),
  _Case(
    'chatHistoryProvider',
    chatHistoryProvider,
    isEmpty: (v) => v is List && v.isEmpty,
    seed: () => HiveService.instance.coachBox.put('coach_seed', {
      'user_message': 'hello coach',
      'ai_response': 'hello',
      'created_at': DateTime.now().toIso8601String(),
    }),
    isSeeded: (v) => v is List && v.isNotEmpty,
  ),
  _Case(
    'messageLimitProvider',
    messageLimitProvider,
    isEmpty: (v) => v == 0,
    seed: () => HiveService.instance.userBox.put('msg_count_$_today', 3),
    isSeeded: (v) => v == 3,
  ),
  _Case(
    'templatesProvider',
    templatesProvider,
    isEmpty: (v) => v is List && v.isEmpty,
    seed: () => HiveService.instance.workoutBox
        .put('tmpl_seed', {'type': 'template', 'name': 'Seed template'}),
    isSeeded: (v) => v is List && v.length == 1,
  ),

  // ── the twenty the B-pass found (read through a repository or a
  //    `hive.<box>` alias, so the first grep missed them) ───────────────────
  _Case(
    'userProfileProvider',
    userProfileProvider,
    isEmpty: (v) => v is Map && v.isEmpty,
    seed: () => _profile({'name': 'Tester', 'primary_goal': 'build_muscle'}),
    isSeeded: (v) => v is Map && v['name'] == 'Tester',
  ),
  _Case(
    'userStatsProvider',
    userStatsProvider,
    isEmpty: (v) =>
        v is UserStatsData &&
        v.totalWorkouts == 0 &&
        v.currentWeight == 0 &&
        v.bmi == 0 &&
        v.currentStreak == 0 &&
        v.currentPhase == 1 &&
        v.currentWeek == 1 &&
        v.holdOrdinal == null &&
        v.primaryGoal == '' &&
        v.isPro == false,
    seed: () => _profile({'name': 'Tester', 'primary_goal': 'build_muscle'}),
    isSeeded: (v) => v is UserStatsData && v.primaryGoal != '',
  ),
  _Case(
    'calendarWeekProvider',
    calendarWeekProvider,
    isEmpty: (v) => v is List && v.isEmpty,
    isSeeded: (v) => v is List && v.length == 7,
  ),
  _Case(
    'streakProvider',
    streakProvider,
    isEmpty: (v) => v == 0,
    seed: () => HiveService.instance.workoutBox.put('schedule_$_today', {
      'date': _today,
      'status': 'completed',
      'completed': true,
    }),
    isSeeded: (v) => v is int && v >= 1,
  ),
  _Case(
    'streakFreezeProvider',
    streakFreezeProvider,
    isEmpty: (v) => v == 0,
    isSeeded: (v) => v is int && v >= 1,
  ),
  _Case(
    'nutritionSummaryProvider',
    nutritionSummaryProvider,
    isEmpty: (v) =>
        v is NutritionSummaryData &&
        v.calories == 0 &&
        v.protein == 0 &&
        v.carbs == 0 &&
        v.fat == 0 &&
        v.calorieTarget == 2000 &&
        v.proteinTarget == 120 &&
        v.carbTarget == 250 &&
        v.fatTarget == 65,
    seed: () => _profile({
      'daily_calories': 2100,
      'protein_grams': 150,
      'carb_grams': 200,
      'fat_grams': 60,
    }),
    isSeeded: (v) => v is NutritionSummaryData && v.calorieTarget == 2100,
  ),
  _Case(
    'goalReachedProvider (weight photo timeline, slice 3b)',
    goalReachedProvider,
    isEmpty: (v) => v == null,
    seed: () async {
      final yesterday =
          istDateStr(DateTime.now().subtract(const Duration(days: 1)));
      await HiveService.instance.userBox.put('profile', {
        'primary_goal': 'lose_fat',
        'target_weight_kg': 78.0,
      });
      await HiveService.instance.healthBox.put('weight_$yesterday', {
        'date': yesterday,
        'type': 'weight_log',
        'weight_kg': 80.0,
      });
      await HiveService.instance.healthBox.put('weight_$_today', {
        'date': _today,
        'type': 'weight_log',
        'weight_kg': 77.5,
      });
    },
    isSeeded: (v) => v != null,
    listen: (c, onError) => c.listen(goalReachedProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(goalReachedProvider),
  ),
  _Case(
    "captainsLogProvider (AS2b1, the Captain's Log)",
    captainsLogProvider,
    isEmpty: (v) => v == null,
    seed: () async {
      for (var n = 1; n <= 3; n++) {
        await HiveService.instance.nutritionBox.put('nlog_cl_$n', {
          'date': istDateStr(DateTime.now().subtract(Duration(days: 14 + n))),
          'meal_type': 'lunch',
          'total_calories': 700.0,
        });
      }
    },
    // Two weeks of history: the food-logging entry leaves "needs more".
    isSeeded: (v) =>
        v is CaptainsLog &&
        v.entries.length == 5 &&
        v.entries
                .singleWhere((e) => e.kind == CaptainsLogKind.loggingDays)
                .state ==
            CaptainsLogState.noPattern,
    listen: (c, onError) => c.listen(captainsLogProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(captainsLogProvider),
  ),
  _Case(
    'dailyBurnProvider (AS4a-1, what the user burns)',
    dailyBurnProvider,
    isEmpty: (v) => v == null,
    seed: () => HiveService.instance.userBox.put('profile', {
      'date_of_birth': '1996-05-01',
      'height_cm': 175.0,
      'current_weight_kg': 80.0,
    }),
    isSeeded: (v) =>
        v is DailyBurnView && v.reading.state == DailyBurnState.needsMore,
    listen: (c, onError) => c.listen(dailyBurnProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(dailyBurnProvider),
  ),
  _Case(
    'lowFoodDaysProvider (the answers about low food days)',
    lowFoodDaysProvider,
    isEmpty: (v) => v is Map && v.isEmpty,
    seed: () => HiveService.instance.userBox.put(kLowFoodDayAnswersKey, {
      '2026-12-28': {'kcal': 340, 'all': true},
    }),
    isSeeded: (v) => v is Map && v.length == 1,
  ),
  _Case(
    'goalForecastProvider (AS1b3, the one forecast sentence)',
    goalForecastProvider,
    isEmpty: (v) => v == null,
    seed: () => HiveService.instance.userBox.put('profile', {
      'primary_goal': 'lose_fat',
      'current_weight_kg': 80.0,
      'target_weight_kg': 70.0,
    }),
    isSeeded: (v) =>
        v is GoalForecastView &&
        v.forecast.kind == ForecastKind.planOnly &&
        v.weightKg == 80.0 &&
        (v.sentence ?? '').startsWith("At your chosen pace you'll reach 70 kg"),
    listen: (c, onError) => c.listen(goalForecastProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(goalForecastProvider),
  ),
  _Case(
    'weightHistoryProvider',
    weightHistoryProvider,
    isEmpty: (v) => v is List && v.isEmpty,
    seed: () => HiveService.instance.healthBox.put('weight_$_today', {
      'date': _today,
      'type': 'weight_log',
      'weight_kg': 70.0,
    }),
    isSeeded: (v) => v is List && v.length == 1,
  ),
  _Case(
    'recentFoodLogsProvider',
    recentFoodLogsProvider,
    isEmpty: (v) => v is List && v.isEmpty,
    seed: () => HiveService.instance.nutritionBox.put('nlog_recent', {
      'date': _today,
      'meal_type': 'lunch',
      'items': [
        {'name': 'Dal', 'calories': 200.0},
      ],
      'total_calories': 200.0,
    }),
    isSeeded: (v) => v is List && v.isNotEmpty,
  ),
  _Case(
    'todayStepsProvider',
    todayStepsProvider,
    isEmpty: (v) => v == 0,
    seed: () => HiveService.instance.healthBox.put('steps_today_x', {
      'date': _today,
      'type': 'step_log',
      'steps': 1234,
    }),
    isSeeded: (v) => v == 1234,
  ),
  _Case(
    'allExercisePRsProvider',
    allExercisePRsProvider,
    isEmpty: (v) => v is List && v.isEmpty,
    seed: () => HiveService.instance.workoutBox.put('exlog_${_today}_aaaa0001', {
      'exercise_name': 'Bench Press',
      'weight_kg': 80.0,
      'reps_completed': 5,
      'set_number': 1,
      'date': _today,
      'logging_type': 'weight_reps',
    }),
    isSeeded: (v) => v is List && v.isNotEmpty,
  ),
  _Case(
    // AS5a-0: the LAST line's data; '<anon>' returns the empty data before
    // the exlog read.
    "lastPerformanceProvider('Deadlift')",
    lastPerformanceProvider('Deadlift'),
    isEmpty: (v) => v is LastPerformanceData && !v.hasData,
    seed: () => HiveService.instance.workoutBox.put('exlog_${_today}_aaaa0005', {
      'exercise_name': 'Deadlift',
      'weight_kg': 120.0,
      'reps_completed': 5,
      'set_number': 1,
      'date': _today,
      'logging_type': 'weight_reps',
      'sets': [
        {'weight_kg': 120.0, 'reps': 5},
      ],
    }),
    isSeeded: (v) => v is LastPerformanceData && v.lastWeight == 120.0,
  ),
  _Case(
    // Reads nutritionBox / healthBox / workoutBox / userBox in one pass; its
    // own guard keeps all of them out of every sign-out window.
    'nutritionHistoryProvider',
    nutritionHistoryProvider,
    isEmpty: (v) => v is NutritionHistoryData && v.isEmpty && v.days.isEmpty,
    seed: () => HiveService.instance.nutritionBox.put('nlog_${_today}_lunch_aaaa0003', {
      'date': _today,
      'meal_type': 'lunch',
      'total_calories': 500.0,
    }),
    isSeeded: (v) => v is NutritionHistoryData && v.daysLogged == 1,
  ),
  // Meals by day: the days with a meal, and one past day; own guards.
  _Case(
    'mealDaysProvider',
    mealDaysProvider,
    isEmpty: (v) => (v as MealDays).firstDay == null && v.logged.isEmpty,
    seed: () => HiveService.instance.nutritionBox.put('nlog_${_today}_lunch_aaaa0005', {
      'date': _today,
      'meal_type': 'lunch',
      'total_calories': 500.0,
    }),
    isSeeded: (v) => (v as MealDays).firstDay == _today,
  ),
  _Case(
    'pastDayProvider',
    pastDayProvider('2026-10-12'),
    isEmpty: (v) => v is PastDay && v.isEmpty,
    seed: () => HiveService.instance.nutritionBox.put('nlog_2026-10-12_lunch_aaaa0006', {
      'date': '2026-10-12',
      'meal_type': 'lunch',
      'total_calories': 500.0,
    }),
    isSeeded: (v) => v is PastDay && v.kcal == 500,
  ),
  // OI-538 Landing 4c: the Reports card's figures; same reads and same guard
  // as nutritionHistoryProvider. State type is nullable: typed closures.
  _Case(
    'weekOnTargetProvider',
    null,
    isEmpty: (v) => v == null,
    seed: () => HiveService.instance.nutritionBox.put('nlog_${_today}_lunch_aaaa0004', {
      'date': _today,
      'meal_type': 'lunch',
      'total_calories': 500.0,
    }),
    isSeeded: (v) => v != null && (v as WeekOnTarget).daysLogged == 1,
    listen: (c, onError) => c.listen(weekOnTargetProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(weekOnTargetProvider),
  ),
  _Case(
    // Derived from the PR list; its own guard keeps the exlog read out of
    // every sign-out window.
    'exercisePrSeriesProvider',
    exercisePrSeriesProvider,
    isEmpty: (v) => v is Map && v.isEmpty,
    seed: () => HiveService.instance.workoutBox.put('exlog_${_today}_aaaa0002', {
      'exercise_name': 'Squat',
      'weight_kg': 100.0,
      'reps_completed': 5,
      'set_number': 1,
      'date': _today,
      'logging_type': 'weight_reps',
    }),
    isSeeded: (v) => v is Map && v.isNotEmpty,
  ),
  _Case(
    // OI-538 4e-i-b2a-i: '<anon>' (and every sign-out window) gives
    // `unavailable`, the readers' stored-flag fallback; the box read sits in
    // a try, so a closed or guarded box never throws out of build.
    'devicePrFlagsProvider',
    devicePrFlagsProvider,
    isEmpty: (v) => v is DevicePrFlags && !v.ruleOn && v.byKey.isEmpty,
    seed: () => HiveService.instance.workoutBox.put('exlog_${_today}_aaaa0003', {
      'exercise_name': 'Squat',
      'weight_kg': 100.0,
      'reps_completed': 5,
      'set_number': 1,
      'date': _today,
      'logging_type': 'weight_reps',
    }),
    isSeeded: (v) =>
        v is DevicePrFlags && v.ruleOn && v.byKey.containsKey('exlog_${_today}_aaaa0003'),
  ),
  _Case(
    // The card after two missed workouts; its value is pinned in
    // test/home/welcome_back_card_test.dart.
    'welcomeBackProvider',
    welcomeBackProvider,
    isEmpty: (v) => v == null,
    listen: (c, onError) =>
        c.listen(welcomeBackProvider, (_, _) {}, onError: (e, _) => onError(e)),
    read: (c) => c.read(welcomeBackProvider),
    seed: () async {
      await _profile({'full_name': 'Asha', 'preferred_workout_time': '07:00'});
      for (var i = -3; i < 1; i++) {
        final day = istDateStr(DateTime.now().add(Duration(days: i)));
        await HiveService.instance.workoutBox.put('schedule_$day', {
          'date': day,
          'type': 'workout',
          'status': 'planned',
          'workout_name': 'Push',
          'exercises': <Map<String, dynamic>>[],
        });
      }
    },
    isSeeded: (v) => v != null,
  ),
  _Case(
    // First month 3a. No seeded value: what it asks depends on the weekday.
    'missedQuestionProvider',
    missedQuestionProvider,
    isEmpty: (v) => v == null,
    listen: (c, onError) =>
        c.listen(missedQuestionProvider, (_, _) {}, onError: (e, _) => onError(e)),
    read: (c) => c.read(missedQuestionProvider),
    seed: () async {
      await _profile({'full_name': 'Asha', 'preferred_workout_time': '07:00'});
      for (var i = -2; i < 2; i++) {
        final day = istDateStr(DateTime.now().add(Duration(days: i)));
        await HiveService.instance.workoutBox.put('schedule_$day', {
          'date': day,
          'type': 'workout',
          'status': 'planned',
          'workout_name': 'Push',
          'exercises': <Map<String, dynamic>>[],
        });
      }
    },
  ),
  _Case(
    'coachOpeningProvider',
    coachOpeningProvider,
    isEmpty: (v) => v == null,
    listen: (c, onError) =>
        c.listen(coachOpeningProvider, (_, _) {}, onError: (e, _) => onError(e)),
    read: (c) => c.read(coachOpeningProvider),
    seed: () async {
      await _profile({'full_name': 'Asha'});
      HiveUserSession.debugCurrentUidResolverForTests =
          () => HiveUserSession.currentOwnerFullId;
      _restoreSettled();
      final day = istTodayStr();
      await HiveService.instance.workoutBox.put('schedule_$day', {
        'date': day,
        'type': 'workout',
        'status': 'planned',
        'workout_name': 'Push',
        'exercises': <Map<String, dynamic>>[],
      });
    },
    isSeeded: (v) => (v as CoachOpening?)?.text.contains('Push') ?? false,
    onSignedIn: _restoreSettled,
  ),
  // First month 5: both hang on hasWeekRecapProvider.
  _Case(
    'weekRecapProvider',
    weekRecapProvider,
    isEmpty: (v) => v == null,
    listen: (c, onError) =>
        c.listen(weekRecapProvider, (_, _) {}, onError: (e, _) => onError(e)),
    read: (c) => c.read(weekRecapProvider),
    isSeeded: (v) => v != null,
  ),
  _Case(
    'homeAimProvider',
    homeAimProvider,
    isEmpty: (v) => v == null,
    listen: (c, onError) =>
        c.listen(homeAimProvider, (_, _) {}, onError: (e, _) => onError(e)),
    read: (c) => c.read(homeAimProvider),
    seed: () => HiveService.instance.workoutBox.put('weekly_aims',
        '{"aims":{"${dayKeyOf(mondayOfIst(nowWall()))}":{"k":"protein","g":4}}}'),
    isSeeded: (v) => v != null,
  ),
  _Case(
    // First month 4.
    'hadFirstWeekProvider',
    hadFirstWeekProvider,
    isEmpty: (v) => v == false,
    listen: (c, onError) =>
        c.listen(hadFirstWeekProvider, (_, _) {}, onError: (e, _) => onError(e)),
    read: (c) => c.read(hadFirstWeekProvider),
    seed: () => HiveService.instance.workoutBox
        .put('first_week', '{"marks":{"started":"$_today"}}'),
    isSeeded: (v) => v == true,
  ),
  _Case(
    // First month 3b.
    'sickSpanProvider',
    sickSpanProvider,
    isEmpty: (v) => v == null,
    listen: (c, onError) =>
        c.listen(sickSpanProvider, (_, _) {}, onError: (e, _) => onError(e)),
    read: (c) => c.read(sickSpanProvider),
    seed: () => HiveService.instance.workoutBox.put(
        'sick_days', '{"at":1,"days":{"$_today":{"p":true}}}'),
    isSeeded: (v) => v != null,
  ),
  _Case(
    // First month 3c.
    'noGymProvider',
    noGymProvider,
    isEmpty: (v) => v == null,
    listen: (c, onError) =>
        c.listen(noGymProvider, (_, _) {}, onError: (e, _) => onError(e)),
    read: (c) => c.read(noGymProvider),
    seed: () => HiveService.instance.workoutBox.put('sick_days',
        '{"at":1,"days":{"gym":{"c":1,"v":{"from":"$_today","until":"$_today"}}}}'),
    isSeeded: (v) => v != null,
  ),
  _Case(
    // First month 3d.
    'sorePartProvider',
    sorePartProvider,
    isEmpty: (v) => v == null,
    listen: (c, onError) =>
        c.listen(sorePartProvider, (_, _) {}, onError: (e, _) => onError(e)),
    read: (c) => c.read(sorePartProvider),
    seed: () async {
      await _profile({'injuries': ['knee']});
      await HiveService.instance.workoutBox
          .put('sick_days', '{"at":1,"days":{"sore":{"c":1,"v":{"knee":"2026-01-01"}}}}');
    },
    isSeeded: (v) => v == 'knee',
  ),
  _Case(
    'macroTargetsProvider',
    macroTargetsProvider,
    isEmpty: (v) =>
        v is Map &&
        v.length == 6 &&
        v['bmr'] == 0 &&
        v['tdee'] == 0 &&
        v['calories'] == 2400 &&
        v['protein'] == 184 &&
        v['carbs'] == 280 &&
        v['fat'] == 80 &&
        !v.containsKey('strategy_index'),
    seed: () => _profile({
      'daily_calories': 2100,
      'protein_grams': 150,
      'carb_grams': 200,
      'fat_grams': 60,
    }),
    isSeeded: (v) => v is Map && v['calories'] == 2100,
  ),
  _Case(
    'waterTargetProvider',
    waterTargetProvider,
    isEmpty: (v) => v == WaterTargetService.floorMl,
    seed: () => HiveService.instance.userBox
        .put('water_target_override_ml', WaterTargetService.floorMl + 500),
    isSeeded: (v) => v == WaterTargetService.floorMl + 500,
  ),
  _Case(
    'waterNumbersProvider (AS4b-1)',
    waterNumbersProvider,
    isEmpty: (v) =>
        v ==
        (restMl: WaterTargetService.floorMl, ownMl: null, stepsFrom: 10000),
    seed: () =>
        HiveService.instance.userBox.put('water_target_override_ml', 3300),
    isSeeded: (v) => v is WaterNumbers && v.ownMl == 3300,
  ),
  _Case(
    'waterStepsProvider (AS8a)',
    waterStepsProvider,
    isEmpty: (v) => v == 0,
    seed: () => HiveService.instance.healthBox.put('step_$_today',
        {'type': 'step_log', 'date': _today, 'steps': 11000}),
    isSeeded: (v) => v == 300,
  ),
  _Case(
    'waterTodayProvider (AS4b-1)',
    waterTodayProvider,
    isEmpty: (v) => v == (ml: WaterTargetService.floorMl, training: null, stepsMl: 0),
    seed: () => HiveService.instance.workoutBox.put('schedule_$_today',
        {'date': _today, 'type': 'workout', 'status': 'planned'}),
    isSeeded: (v) => v == (ml: 3000, training: true, stepsMl: 0),
  ),
  _Case(
    'weeklyReportDataProvider',
    weeklyReportDataProvider,
    isEmpty: (v) =>
        v is WeeklyReportSeries &&
        v.weight.length == 7 &&
        v.weight.every((x) => x == 0) &&
        v.calories.every((x) => x == 0) &&
        v.protein.every((x) => x == 0) &&
        v.workouts.every((x) => x == 0),
    seed: () => HiveService.instance.healthBox.put('weight_$_today', {
      'date': _today,
      'type': 'weight_log',
      'weight_kg': 70.0,
    }),
    isSeeded: (v) => v is WeeklyReportSeries && v.weight.any((x) => x == 70),
  ),
  _Case(
    'coachInsightProvider',
    coachInsightProvider,
    isEmpty: (v) => v == '',
    isSeeded: (v) => v is String && v.isNotEmpty,
  ),
  _Case(
    'currentPlanProvider',
    currentPlanProvider,
    isEmpty: (v) => v is CurrentPlanData && !v.hasPlan && v.phase == 1,
    seed: () => HiveService.instance.userBox
        .put('progress', {'current_phase': 2, 'current_week': 1}),
    isSeeded: (v) => v is CurrentPlanData && v.phase == 2,
  ),
  _Case(
    'graduationStatsProvider',
    graduationStatsProvider,
    isEmpty: (v) =>
        v is GraduationStatsData &&
        v.totalWorkouts == 0 &&
        v.streakWeeks == 0 &&
        v.totalSets == 0 &&
        v.personalRecords == 0 &&
        v.topPrs.isEmpty,
    seed: () => HiveService.instance.userBox
        .put('progress', {'total_workouts_done': 7, 'current_streak_weeks': 3}),
    isSeeded: (v) =>
        v is GraduationStatsData && v.totalWorkouts == 7 && v.streakWeeks == 3,
  ),

  _Case(
    'dietServingViewProvider',
    dietServingViewProvider,
    isEmpty: (v) => v == DietServingView.portions,
    seed: () => _profile({'diet_serving_view': 'grams'}),
    isSeeded: (v) => v == DietServingView.grams,
  ),
  _Case(
    'dietSupplementsInputsProvider',
    dietSupplementsInputsProvider,
    isEmpty: (v) =>
        (v as SupplementInputs).switchValue == null &&
        v.dob == null,
    seed: () =>
        _profile({'diet_supplements': true, 'date_of_birth': '1990-01-01'}),
    isSeeded: (v) => (v as SupplementInputs).switchValue == true,
  ),
  _Case(
    'dietPlanProvider',
    dietPlanProvider,
    isEmpty: (v) => v is Map && v.isEmpty,
    // The user's own plan is in userBox; a DIFFERENT legacy plan sits in the
    // shared configBox (MigratedKey.read falls back to it whenever the user
    // box cannot answer, which is exactly the signed-out window: without the
    // guard the provider would serve that other plan's hints).
    seed: () async {
      await UserRepository.instance.saveDietPlan(_dietPlan('Lunch'));
      await HiveService.instance.configBox
          .put('saved_diet_plan', _dietPlan('Dinner'));
    },
    isSeeded: (v) => v is Map && v.containsKey('lunch'),
  ),

  // `Provider.family` is NOT an AsyncValue: a throw in these builds is an
  // uncaught provider error like any other. A fixed Monday stands in for the
  // screen's week.
  _Case(
    'daySwapWeekProvider',
    daySwapWeekProvider('2026-11-23'),
    isEmpty: (v) => v is List && v.isEmpty,
    isSeeded: (v) => v is List && v.length == 7,
  ),
  // The end date is one account's: signed out, nothing has ended.
  _Case(
    'freeAiStateProvider',
    freeAiStateProvider,
    isEmpty: (v) => v == FreeAiState.open,
    seed: () => HiveService.instance.userBox
        .put(FreeAiWindow.endsAtKey, '2020-01-05T18:30:00.000Z'),
    isSeeded: (v) => v == FreeAiState.ended,
  ),
  // Home's card of that account's last free days.
  _Case(
    'freeAiEndingProvider',
    freeAiEndingProvider,
    listen: (c, onError) => c.listen(freeAiEndingProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(freeAiEndingProvider),
    isEmpty: (v) => v == null,
    seed: () => HiveService.instance.userBox.put(
        FreeAiWindow.endsAtKey,
        DateTime.now().toUtc().add(const Duration(days: 2)).toIso8601String()),
    isSeeded: (v) => v != null,
  ),
  _Case(
    'daySwapAllowanceProvider',
    daySwapAllowanceProvider('2026-11-23'),
    isEmpty: (v) => v is DayAllowance && v.used == 0 && v.limit == 1,
    seed: () => HiveService.instance.userBox.put('day_swap_allowance', {
      '2026-11-23': {'used': 1, 'limit': 3, 'pro': false},
    }),
    isSeeded: (v) => v is DayAllowance && v.used == 1,
  ),

  // ── downstream: they only watch one of the above, so they stop throwing
  //    once it serves its empty value (any value is fine, no error is not) ───
  _Case('userGreetingProvider', userGreetingProvider),
  _Case('userFirstNameProvider', userFirstNameProvider),
  _Case('userInitialProvider', userInitialProvider),
  _Case('profileCompletenessProvider', profileCompletenessProvider),

  // ── measured NOT throwing before this change (controls) ──────────────────
  _Case('onboardingProvider', onboardingProvider),
  _Case('streakFreezeMaxProvider', streakFreezeMaxProvider),
  _Case('subscriptionExpiryBannerProvider', subscriptionExpiryBannerProvider),
  _Case('dailyQuoteProvider', dailyQuoteProvider),
  _Case('waterUnitProvider', waterUnitProvider),
  _Case('aiTextLogRemainingProvider', aiTextLogRemainingProvider),
  _Case('scanMealRemainingProvider', scanMealRemainingProvider),
  _Case('cartAuditorRemainingProvider', cartAuditorRemainingProvider),
  _Case('subscriptionInfoProvider', subscriptionInfoProvider),
  _Case('usageWeeksProvider', usageWeeksProvider),
  _Case('firstReportViewedProvider', firstReportViewedProvider),
  _Case('measurementPromptProvider', measurementPromptProvider),
  _Case('bodyFatPromptProvider', bodyFatPromptProvider),
  _Case('freeBodyFatStateProvider', freeBodyFatStateProvider),
  _Case('promotionHistoryProvider', promotionHistoryProvider),
  _Case('bodyMeasurementsProvider', bodyMeasurementsProvider),
  _Case('measurementsEnabledProvider', measurementsEnabledProvider),
  // OI-646: reads no user box; '<anon>' answers false before anything else.
  _Case('phaseBuildRunningProvider', phaseBuildRunningProvider,
      isEmpty: (v) => v == false),
  _Case('referrerSummaryProvider', referrerSummaryProvider),
  _Case('referralEligibilityProvider', referralEligibilityProvider),
  _Case('notificationsInboxProvider', notificationsInboxProvider),
  _Case('pendingLogActionsProvider', pendingLogActionsProvider),
  // OI-664: two in-memory key sets (one notifier class); they read no box.
  _Case('coachTagExpectedProvider', coachTagExpectedProvider),
  _Case('coachTagCoveredProvider', coachTagCoveredProvider),
  _Case('pendingToolIntentsProvider', pendingToolIntentsProvider),
  _Case('selectedWeekProvider', selectedWeekProvider),
  // train-history-sheet-style: the picked past week's rows. Its build reads schedule_<date> rows through
  // the schedule read service; the '<anon>' guard comes BEFORE any read. The selection itself resets when
  // the token flips (it watches selectedWeekProvider), so only the signed-out value is pinned, not a
  // re-seeded value after the flip back.
  _Case(
    'pastWeekDaysProvider',
    pastWeekDaysProvider,
    isEmpty: (v) => v == null,
    seed: () => HiveService.instance.workoutBox.put('schedule_2026-10-12', {
      'date': '2026-10-12',
      'type': 'workout',
      'status': 'planned',
      'workout_name': 'Push',
      'exercises': <Map<String, dynamic>>[],
    }),
    listen: (c, onError) {
      c.read(pastWeekSelectionProvider.notifier).select(const PastWeekSelection(
          phaseNumber: 1,
          weekInPhase: 1,
          dates: ['2026-10-12'],
          phaseStart: '2026-10-12'));
      c.listen(pastWeekDaysProvider, (_, _) {}, onError: (e, _) => onError(e));
    },
  ),
  _Case('activeWorkoutProvider', activeWorkoutProvider),
  // Providers that do NOT watch the token themselves (they watch a guarded
  // provider, or read a box straight): the token-site count cannot see them.
  _Case('contextualPromptsProvider', contextualPromptsProvider),
  _Case('holdStatusProvider', holdStatusProvider),
  _Case('weekIdentityProvider', weekIdentityProvider),
  _Case(
    'streakWarningEligibilityProvider',
    streakWarningEligibilityProvider,
    isEmpty: (v) =>
        v is StreakWarningEligibility &&
        !v.shouldShow &&
        v.medianWorkoutHour == 19 &&
        !v.isWorkoutDayToday &&
        !v.isTodayCompleted,
    seed: () => HiveService.instance.workoutBox.put('schedule_$_today', {
      'date': _today,
      'type': 'workout',
      'status': 'planned',
    }),
    isSeeded: (v) => v is StreakWarningEligibility && v.isWorkoutDayToday,
  ),
  // State types are nullable: typed closures (see _Case.listen).
  _Case(
    'todayWorkoutProvider',
    null,
    isEmpty: (v) => v == null,
    seed: () => HiveService.instance.workoutBox.put('schedule_$_today', {
      'date': _today,
      'type': 'workout',
      'status': 'planned',
      'workout_name': 'Push',
    }),
    isSeeded: (v) => v is Map && v['workout_name'] == 'Push',
    listen: (c, onError) => c.listen(todayWorkoutProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(todayWorkoutProvider),
  ),
  // OI-769.
  _Case(
    'nextSessionProvider',
    null,
    isEmpty: (v) => v == null,
    seed: () => HiveService.instance.workoutBox.put('schedule_$_tomorrow', {
      'date': _tomorrow,
      'type': 'workout',
      'status': 'planned',
      'workout_name': 'Push',
    }),
    isSeeded: (v) => '$v'.contains('Push'),
    listen: (c, onError) => c.listen(nextSessionProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(nextSessionProvider),
  ),
  _Case(
    'nextCardProvider (first month 1d)',
    null,
    isEmpty: (v) => v == null,
    seed: () => HiveService.instance.workoutBox.put('schedule_$_tomorrow', {
      'date': _tomorrow,
      'type': 'workout',
      'status': 'planned',
      'workout_name': 'Push',
    }),
    isSeeded: (v) => '$v'.contains('Push'),
    listen: (c, onError) => c.listen(nextCardProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(nextCardProvider),
  ),
  _Case(
    'aiInsightProvider',
    null,
    listen: (c, onError) =>
        c.listen(aiInsightProvider, (_, _) {}, onError: (e, _) => onError(e)),
    read: (c) => c.read(aiInsightProvider),
  ),
  _Case(
    'referralCreditNoticeProvider',
    null,
    listen: (c, onError) => c.listen(referralCreditNoticeProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(referralCreditNoticeProvider),
  ),
  _Case(
    'workoutDraftProvider',
    null,
    listen: (c, onError) => c.listen(workoutDraftProvider, (_, _) {},
        onError: (e, _) => onError(e)),
    read: (c) => c.read(workoutDraftProvider),
  ),
];

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await setUpHiveForTests();
  });

  tearDown(() async {
    HiveUserSession.debugCurrentUidResolverForTests = null;
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    await tearDownHiveForTests(tempDir);
  });

  ProviderContainer makeContainer() {
    final c = ProviderContainer(overrides: [
      authStateProvider.overrideWith((ref) => const Stream.empty()),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  test('the test seam gives a signed-in session a real token (not <anon>)', () {
    final c = makeContainer();
    expect(c.read(authUserIdTokenProvider), kTestUserId);
  });

  /// COMPLETENESS TRIPWIRE. The case list above is hand-written, so a provider
  /// added later that watches the token would silently join no case. The count
  /// of mentions of `authUserIdTokenProvider` per file (any spelling, comment
  /// and import lines excluded) is pinned: adding or removing one fails here
  /// until this file's case list (and the number) is updated on purpose. The
  /// number alone is not enough: when it moves, ASK whether the new mention
  /// is a provider whose build() reads a box, and give it a case. Residue,
  /// stated: a provider that reads a raw box and never mentions the token
  /// (it then never rebuilds at sign-out on its own) is not seen here.
  test('every token-watching site in lib/ is accounted for', () {
    final re = RegExp(r'\bauthUserIdTokenProvider\b');
    final counts = <String, int>{};
    for (final e in Directory('lib').listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      var n = 0;
      for (final line in e.readAsLinesSync()) {
        final t = line.trimLeft();
        if (t.startsWith('import ') || t.startsWith('//')) continue;
        n += re.allMatches(line).length;
      }
      // Windows listSync returns lib\...; the map is keyed with '/'.
      if (n > 0) counts[e.path.replaceAll(r'\', '/')] = n;
    }
    expect(counts, _kTokenWatchSites,
        reason: 'a mention of authUserIdTokenProvider was added or removed: '
            'if it is a provider whose build() reads a box, add it to '
            '_cases() (guarded + seeded, or a control); then update '
            '_kTokenWatchSites');
  });

  for (final k in _cases()) {
    for (final window in const [
      'A: Hive closed, auth user still set',
      'B: Hive closed and auth user gone',
      'C: auth user and Hive owner disagree (account swap)',
    ]) {
      test('${k.name} - sign-out window $window', () async {
        if (k.seed != null) await k.seed!();
        final c = makeContainer();
        final errors = <Object>[];
        // A listener is what makes Riverpod rebuild the provider (the screens
        // that watch it); onError is where the unguarded build() threw.
        if (k.listen != null) {
          k.listen!(c, errors.add);
        } else {
          c.listen(k.provider, (_, _) {}, onError: (e, _) => errors.add(e));
        }
        Object? readIt() => k.read != null ? k.read!(c) : c.read(k.provider);

        // Signed in: the real value (or, with no seed, no error).
        final signedIn = readIt();
        if (k.isSeeded != null) {
          expect(k.isSeeded!(signedIn), isTrue,
              reason: 'signed in, the provider must read the real data');
        }

        // Sign-out, in the app's own order (auth_provider.dart signOut): Hive
        // teardown FIRST, the auth user LAST.
        switch (window[0]) {
          case 'A':
            debugAuthUidResolverForTests = () => kTestUserId;
            await HiveUserSession.closeAll();
          case 'B':
            debugAuthUidResolverForTests = () => null;
            await HiveUserSession.closeAll();
          default: // C: another account's Hive session is open
            debugAuthUidResolverForTests = () => kTestUserId;
            await HiveUserSession.closeAll();
            await HiveUserSession.openForUser(_otherUser);
        }
        // `closeAll` awaits each box close BEFORE it clears the owner, so a
        // rebuild inside that gap reads a closed box (HiveError 'Box not found')
        // with the owner still set. `closeAll` has no production caller, so this
        // window A is by design a test-only shape. The REAL sign-out path
        // (`deleteAllFilesForCurrentUser`) clears the owner first since OI-526
        // gap 1 and is pinned, with errors kept ON, by
        // session_wipe_owner_first_behavioral_test.dart (T6). Errors here are
        // collected from the moment the session is gone.
        errors.clear();
        await Future<void>.delayed(Duration.zero);

        expect(errors, isEmpty,
            reason: 'build() must not throw while the session is closed or '
                'belongs to another account (this is the Crashlytics crash)');
        final signedOut = readIt();
        if (k.isEmpty != null) {
          expect(k.isEmpty!(signedOut), isTrue,
              reason: 'signed out, the provider serves its empty value');
        }

        // Sign back in as the same user: Layer B must re-run build() with data.
        await HiveUserSession.closeAll();
        if (k.onSignedIn != null) {
          // The sign-out took the phone's copy, and the marks that say it is
          // here (OI-744).
          SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
        }
        debugAuthUidResolverForTests = () => HiveUserSession.currentOwnerFullId;
        await HiveUserSession.openForUser(kTestUserId);
        await Future<void>.delayed(Duration.zero);
        if (k.onSignedIn case final done?) {
          expect(k.isEmpty!(readIt()), isTrue, reason: 'not before the restore');
          done();
          await Future<void>.delayed(Duration.zero);
        }

        expect(errors, isEmpty);
        final again = readIt();
        if (k.isSeeded != null) {
          expect(k.isSeeded!(again), isTrue,
              reason: 'once the token flips back the real data returns');
        }
      });
    }
  }
}
