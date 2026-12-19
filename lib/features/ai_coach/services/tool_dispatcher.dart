import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/fitness_goals.dart';
import '../../../core/services/day_swap/day_swap_allowance.dart';
import '../../../core/services/day_swap/day_swap_copy.dart';
import '../../../core/services/day_swap/day_swap_result.dart';
import '../../../core/services/error_telemetry.dart';
import '../../../core/services/hive_service.dart';
import '../../../core/services/completion_prompt_store.dart';
import '../../../core/services/hive_user_session.dart';
import '../../../core/services/prediction_service.dart';
import '../../../core/utils/injury_vocab.dart';
import '../../../core/utils/ist_date.dart';
import '../../../core/services/subscription_service.dart';
import '../../../core/services/swap_service.dart';
import '../../../core/services/sync_service.dart';
import '../../../core/services/workout_schedule_read_service.dart';
import '../../../core/services/workout_schedule_service.dart';
import '../../../core/services/workout_write_service.dart';
import '../../../core/services/write_result.dart';
import '../../home/providers/home_provider.dart'
    show nutritionSummaryProvider, recentFoodLogsProvider;
import '../../nutrition/providers/nutrition_provider.dart'
    show
        aiTextLogRemainingProvider,
        dailyNutritionProvider,
        macroTargetsProvider,
        weeklyNutritionProvider;
import '../../profile/providers/profile_surface_invalidation.dart';
import '../../profile/services/goal_change_patch.dart';
import '../../profile/services/goal_change_stamp.dart';
import '../../profile/services/goal_change_stamp_flag.dart';
import '../../profile/services/profile_write_service.dart';
import '../../../shared/repositories/user_repository.dart';
import '../../profile/providers/profile_provider.dart'
    show userProfileProvider, userStatsProvider;
import '../../train/providers/train_provider.dart'
    show templatesProvider, activeWorkoutProvider;
import '../../train/providers/day_swap_provider.dart'
    show daySwapWeekProvider, daySwapAllowanceProvider, inProgressDateOf;
import '../../train/providers/workout_surface_invalidation.dart';
import '../../train/services/coach_day_completion.dart';
import '../../train/services/log_exercise_logic.dart'
    show logSetBoundsError, logSetTypeFieldError;
import '../../train/services/workout_completion_bookkeeping.dart';
import '../../train/repositories/workout_repository.dart';
import '../providers/ai_coach_provider.dart'
    show chatHistoryProvider, predictionProvider;
import '../providers/pending_tool_intents_provider.dart'
    show pendingToolIntentsProvider;
import '../models/tool_intent.dart';
import 'coach_injury_profile.dart';
import 'coach_meal_log.dart';
import 'hotel_workout_planner.dart';
import 'injury_swap_planner.dart';
import 'regenerate_plan_planner.dart';
import 'reschedule_week_planner.dart';
import 'schedule_template_planner.dart';
import 'tool_outcome.dart';

/// Result of executing a tool intent.
class ToolExecutionResult {
  final bool success;
  final String? errorMessage;

  /// Optional follow-up data the UI can use (e.g. SwapExerciseResult for snackbar text).
  final Object? data;

  const ToolExecutionResult.success({this.data})
      : success = true,
        errorMessage = null;

  const ToolExecutionResult.failure(this.errorMessage, {this.data})
      : success = false;
}

/// Exception when current Hive state has materially diverged from the state
/// the intent was built against (e.g., user manually edited the workout in
/// Train screen between AI suggestion and confirmation).
class ConcurrentEditException implements Exception {
  final String reason;
  const ConcurrentEditException(this.reason);
  @override
  String toString() => 'ConcurrentEditException: $reason';
}

/// The token a `modify_workout_for_injury` result saved to the profile (`profile_injury_added`), or null.
String? profileInjuryAdded(ToolExecutionResult result) {
  final data = result.data;
  if (data is! Map) return null;
  final token = data['profile_injury_added'];
  return token is String && token.isNotEmpty ? token : null;
}

/// Central dispatcher for AI coach tool intents.
/// Single entry point: [execute].
class ToolDispatcher {
  ToolDispatcher._();
  static final ToolDispatcher instance = ToolDispatcher._();

  /// Execute a tool intent.
  ///
  /// Steps:
  ///  1. Check expiry (1h TTL)
  ///  2. Re-read current Hive state for concurrent-edit guard
  ///  3. Route by intent.type to the right repository call
  ///  4. Fire the 6-provider invalidation batch (docs/architecture/sync.md)
  ///  5. Fire fire-and-forget sync (syncWorkoutData + pushSnapshot)
  ///  6. Return result
  ///
  /// On any error, returns ToolExecutionResult.failure — never throws.
  ///
  /// [pendingIntents] (coach workout parity S3): the caller's view of
  /// `pendingToolIntentsProvider`. `PendingToolIntentsNotifier.addIntents`
  /// passes its own state, because its `ref` cannot read its own provider
  /// (Riverpod: a provider cannot depend on itself). Only the tile reads it.
  Future<ToolExecutionResult> execute(
    Ref ref,
    ToolIntent intent, {
    List<ToolIntent>? pendingIntents,
  }) async {
    // 1. Expiry check
    if (intent.isExpired) {
      return const ToolExecutionResult.failure(
        'This suggestion is over an hour old — ask the coach again to refresh.',
      );
    }

    // 1a. Idempotency guard (B-4): refuse double-dispatch.
    // The Hive marker is written AFTER successful execution below; if it's
    // already there, this intent has been applied. Returning success keeps
    // the UI calm — no error toast, no second handler run.
    final markerKey = dispatchedMarkerKey(intent.id);
    try {
      final existing = HiveService.instance.coachBox.get(markerKey);
      if (existing != null) {
        debugPrint(
            '[tool_dispatcher] intent ${intent.id} already dispatched — skip');
        return const ToolExecutionResult.success();
      }
    } catch (_) {/* never block on telemetry */}

    try {
      // 2-3. Route by type
      final ToolExecutionResult result;
      switch (intent.type) {
        case 'swap_exercise':
          result = await _executeSwapExercise(intent);
          break;
        case 'log_set':
          result = await _executeLogSet(intent);
          break;
        case 'shorten_workout':
          result = await _executeShortenWorkout(intent);
          break;
        case 'create_custom_exercise':
          result = await _executeCreateCustomExercise(intent);
          break;
        case 'modify_workout_for_injury':
          result = await _executeModifyWorkoutForInjury(intent);
          break;
        case 'reschedule_week':
          result = await _executeRescheduleWeek(intent);
          break;
        case 'swap_workout_days':
          result = await _executeSwapWorkoutDays(intent, ref);
          break;
        case 'generate_hotel_workout':
          result = await _executeGenerateHotelWorkout(intent);
          break;
        case 'regenerate_plan_block':
          result = await _executeRegeneratePlanBlock(intent);
          break;
        case 'switch_goal':
          result = await _executeSwitchGoal(intent, ref);
          break;
        case 'create_custom_template':
          result = await _executeCreateCustomTemplate(intent);
          break;
        case 'schedule_template':
          result = await _executeScheduleTemplate(intent);
          break;
        case 'log_meal_by_text':
          result = await _executeLogMealByText(intent);
          break;
        case 'request_completion_tile':
          result = await _executeRequestCompletionTile(intent, ref,
              pendingIntents: pendingIntents);
          break;
        default:
          // A type this build does not handle: a tool removed from the app
          // (the pause tool, 2026-11-30) whose card was offered by an older
          // server, or a replayed intent. The user gets a plain sentence;
          // the type goes to telemetry so it stays visible to us.
          unawaited(ErrorTelemetry.logEvent('tool_dispatch_unknown_type',
              message: 'type=${intent.type}'));
          return ToolExecutionResult.failure(
            'That action is not available any more.',
          );
      }

      // Day-swap's own two providers refresh on EVERY outcome, before the
      // failure early-return below — the same rule DaySwapController._refresh
      // follows for the other three origins. A refusal usually means the rows
      // changed under the cached week (a day completed or moved since it was
      // built), so it is exactly the case where the cache is stale.
      // B-pass R2-F3. (daySwapWeekProvider / daySwapAllowanceProvider are not
      // in the general workout batch below.)
      if (intent.type == 'swap_workout_days') {
        try {
          ref.invalidate(daySwapWeekProvider);
          ref.invalidate(daySwapAllowanceProvider);
        } catch (e, st) {
          debugPrint('[tool_dispatcher] invalidate daySwap providers failed: $e\n$st');
          // Hermes L34 2026-09-28: a debugPrint alone is invisible in release.
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'tool_dispatcher_day_swap_invalidate'));
        }
      }

      // Unit 3C (OI-396, d77): a coach injury saved to the profile refreshes the profile and plan readers on EVERY
      // outcome (the all-swaps-failed failure still wrote the token), before the failure early return.
      if (intent.type == 'modify_workout_for_injury' && profileInjuryAdded(result) != null) {
        _invalidateProfileProviders(ref);
        if (!result.success) _invalidateWorkoutProviders(ref);
      }

      // OI-538 4e-i-b2a-i: `logExercise` can write the row and still fail
      // (a later step threw), so a failed `log_set` refreshes the workout
      // surfaces too: the PR list, and through it the device PR rule.
      if (!result.success && intent.type == 'log_set') {
        _invalidateWorkoutProviders(ref);
      }

      if (!result.success) return result;

      // Coach workout parity S3: the tile request changes only the LOCAL-only
      // completion_prompt row (never synced), so it skips the workout
      // invalidation, syncWorkoutData and pushSnapshot below. It rebuilds the
      // chat thread so the tile shows at once, and still stamps the marker
      // (a replay of the same intent id is a no-op).
      if (intent.type == 'request_completion_tile') {
        try {
          ref.read(chatHistoryProvider.notifier).refreshFromHive();
        } catch (e, st) {
          debugPrint(
              '[tool_dispatcher] refresh chatHistoryProvider failed: $e\n$st');
        }
        await _stampDispatched(intent);
        return result;
      }

      // 4. Fire family-appropriate invalidation + sync.
      //    Workout intents → workout providers + syncWorkoutData.
      //    Nutrition intents → nutrition providers + syncNutritionData.
      //    pushSnapshot fires for both so the AI coach sees the change.
      if (_isNutritionIntent(intent.type)) {
        _invalidateNutritionProviders(ref);
        unawaited(SyncService.instance.syncNutritionData());
      } else {
        _invalidateWorkoutProviders(ref);
        unawaited(SyncService.instance.syncWorkoutData());
        // Unit 1 (coach-completion-tap-card) — a coach `logSet` on a scheduled
        // day can WRITE a `completion_prompt_<date>` coachBox row (genuine
        // partial) or RESOLVE an earlier one (all-logged auto-backstop) inside
        // `_maybeCompleteScheduledDay`. That row is written at APPLY-time, AFTER
        // the coach's reply already rendered — so unless we rebuild the chat
        // thread now, the two-button prompt tile stays invisible until the next
        // message. Rebuild `chatHistoryProvider` from Hive so the card surfaces
        // (or a superseded/resolved one disappears) immediately.
        if (intent.type == 'log_set') {
          try {
            ref.read(chatHistoryProvider.notifier).refreshFromHive();
          } catch (e, st) {
            debugPrint(
                '[tool_dispatcher] refresh chatHistoryProvider failed: $e\n$st');
          }
        }
      }
      // switch_goal also mutates the profile (primary_goal) — refresh the
      // profile readers so MY TARGETS card, header, and any goal-derived
      // UI re-read the new value.
      if (intent.type == 'switch_goal') {
        _invalidateProfileProviders(ref);
      }
      // create_custom_template adds rows to the user's template library —
      // refresh the Train screen's templates list so the new entries
      // appear immediately without a tab switch.
      if (intent.type == 'create_custom_template') {
        try {
          ref.invalidate(templatesProvider);
        } catch (e, st) {
          debugPrint('[tool_dispatcher] invalidate templatesProvider failed: $e\n$st');
        }
      }
      unawaited(SyncService.instance.pushSnapshot());

      // C-4 / C-6: the Hive marker (a belt-and-braces complement to
      // ToolIntent.status that survives process death; see _stampDispatched).
      await _stampDispatched(intent);

      return result;
    } on ConcurrentEditException catch (e) {
      unawaited(ErrorTelemetry.logEvent(
          'tool_dispatch_${intent.type}_concurrent_edit_failed',
          message: e.reason));
      return ToolExecutionResult.failure(
        'Things changed since I suggested this — re-ask the coach to refresh: ${e.reason}',
      );
    } catch (e, stack) {
      // Defensive — shouldn't happen since each handler should catch.
      debugPrint(
          '[ToolDispatcher] unexpected error executing ${intent.type}: $e\n$stack');
      final errStr = e.toString();
      final clipped = errStr.length > 500 ? errStr.substring(0, 500) : errStr;
      unawaited(ErrorTelemetry.logEvent(
          'tool_dispatch_${intent.type}_unexpected_failure',
          message: clipped));
      return const ToolExecutionResult.failure('Could not execute that action.');
    }
  }

  // ---------------- handlers ----------------

  Future<ToolExecutionResult> _executeSwapExercise(ToolIntent intent) async {
    final exerciseId = intent.payload['exerciseId'] as String?;
    final newExerciseId = intent.payload['newExerciseId'] as String?;
    if (exerciseId == null || newExerciseId == null) {
      return const ToolExecutionResult.failure('Invalid swap intent payload.');
    }

    // Determine target date. Default = today (the intent didn't specify a date
    // because the tool spec said "today's workout"). YYYY-MM-DD format.
    final today = _todayDateString();

    // Concurrent-edit guard: re-read schedule, confirm fromExercise still in it.
    final raw = HiveService.instance.workoutBox.get('schedule_$today');
    if (raw is! Map) {
      throw const ConcurrentEditException(
          "today's workout is no longer scheduled");
    }
    // C2 review-fix (e8f4a3): never edit a terminal row — a rescheduled-away
    // day's schedule_<date> is an audit placeholder, not a live plan.
    if (WorkoutRepository.isTerminalScheduleRow(raw['status'] as String?)) {
      throw const ConcurrentEditException(
          "today's workout has been rescheduled — re-ask the coach");
    }
    final schedule = Map<String, dynamic>.from(raw);
    final exercises = (schedule['exercises'] as List?) ?? const [];
    final stillThere = exercises.any((e) {
      if (e is! Map) return false;
      return e['exercise_id'] == exerciseId ||
          e['exercise_name'] == exerciseId;
    });
    if (!stillThere) {
      throw const ConcurrentEditException(
          "the exercise to swap is no longer in today's workout");
    }
    if (schedule['status'] == 'completed') {
      throw const ConcurrentEditException(
          "today's workout is already marked complete");
    }

    try {
      final result = await WorkoutScheduleService.instance.swapExerciseInDay(
        date: today,
        fromExerciseId: exerciseId,
        toExerciseId: newExerciseId,
      );
      return ToolExecutionResult.success(data: result);
    } on SwapExerciseException catch (e) {
      unawaited(ErrorTelemetry.logEvent('tool_dispatch_swap_exercise_failed',
          message: '${e.code}: ${e.message}'));
      return ToolExecutionResult.failure(swapExerciseErrorMessage(e));
    }
  }

  Future<ToolExecutionResult> _executeLogSet(ToolIntent intent) async {
    // Coach workout parity 1a: the Hive owner, captured before the first await
    // (logExercise below); the shared completion step refuses to write if it
    // changed.
    final owner = HiveUserSession.currentOwnerFullId;
    final exerciseId = intent.payload['exerciseId'] as String?;
    final weightKg = (intent.payload['weightKg'] as num?)?.toDouble();
    // OI-693: a log that carries a duration or a distance sends no reps, and a
    // model fills an unused number with 0, so an absent reps reads as 0.
    final reps = (intent.payload['reps'] as num?)?.toInt() ?? 0;
    final sets = (intent.payload['sets'] as num?)?.toInt();
    final durationRaw = (intent.payload['durationSeconds'] as num?)?.toInt();
    final distanceRaw = (intent.payload['distanceKm'] as num?)?.toDouble();
    if (exerciseId == null || weightKg == null || sets == null) {
      return const ToolExecutionResult.failure('Invalid log_set intent payload.');
    }
    // "Above 0" decides the path and what is stored (never a 0 duration or
    // distance); the RULE is handed every non-zero value, so a negative one is
    // refused in the rule's own sentence.
    final durationSec = (durationRaw ?? 0) > 0 ? durationRaw : null;
    final distanceKm = (distanceRaw ?? 0) > 0 ? distanceRaw : null;
    final timeOrDistance = durationSec != null || distanceKm != null;
    // OI-604: the app's one logging rule, with a NULL type (the dispatcher has
    // only a name; the coach sheet runs the same call, so it never confirms
    // what this refuses). Nothing is written on a refusal. A log with no
    // duration and no distance hands the rule its reps as given (0 included:
    // the rule's floor is what refuses a log with nothing in it); one that
    // carries either hands over reps only when not 0.
    final boundsError = logSetBoundsError(
      weightKg: weightKg,
      reps: (timeOrDistance && reps == 0) ? null : reps,
      durationSec: (durationRaw ?? 0) != 0 ? durationRaw : null,
      distanceKm: (distanceRaw ?? 0) != 0 ? distanceRaw : null,
      sets: sets,
      loggingType: null,
    );
    if (boundsError != null) return ToolExecutionResult.failure(boundsError);

    // Resolve exercise name from local library (Hive exerciseBox or customBox).
    // W3.3 (Batch 11-A): only a RESOLVABLE id is a real library id; a name-as-id
    // fallback must NOT be stored as exercise_id (else the reader spuriously matches).
    final resolvedName = _resolveExerciseName(exerciseId);
    final name = resolvedName ?? exerciseId;

    // Plan A A-11: route through WorkoutWriteService.logExercise — ONE call
    // with sets[length=N] yields ONE deterministic exlog row, replacing the
    // old per-set logSetWithPrRescan loop that produced N duplicate rows
    // (observation #16 root cause).
    // Unit 1 — the IST date-key this log belongs to. When the model omits a
    // date, it's today (IST). Every downstream writer/reader
    // (WorkoutWriteService.logExercise / markCompleted, exlogKey,
    // _maybeCompleteScheduledDay's `schedule_<dateStr>` read) re-applies
    // `istDateStr` (toUtc + 5:30), so we MUST hand them a DateTime that
    // round-trips to THIS SAME `schedDateStr` on any host timezone. A local
    // `DateTime.tryParse(dateRaw)` (device-local midnight) does NOT — east of
    // UTC+5:30 it maps to the previous UTC day and +5:30 lands on the wrong
    // key, so the write and the schedule-read disagree (the Test #11.1
    // double-shift trap). `DateTime.utc(y, m, d)` does. Derive `date` FROM
    // `schedDateStr` so all seams agree on one key.
    final dateRaw = intent.payload['date'] as String?;
    final schedDateStr =
        (dateRaw == null || dateRaw.isEmpty) ? _todayDateString() : dateRaw;
    // B-pass delta F4: a date that is not a real day is refused. Falling back
    // to "now" would write the log under TODAY while `schedDateStr` (the key
    // the completion read uses) says something else.
    final date = _utcDateFromIstDateStr(schedDateStr);
    if (date == null) {
      return const ToolExecutionResult.failure(
          "That date isn't a real day, so nothing was logged.");
    }
    // OI-693: a time or rep type must carry its own field. Reps on a Plank
    // were stored as an EMPTY set (the writer clears them) that still counted
    // the exercise as logged; a duration alone on Bench Press likewise. The
    // type is the library's, else the type of the row this day already holds
    // for the name (B-pass 66519a1c2 finding 2: the writer resolves the type
    // over the stored AND the new sets and re-shapes all of them by it, so a
    // duration sent onto a stored rep row was appended as an empty set, and
    // reps sent onto a stored timed row retyped it).
    final knownType = WorkoutWriteService.knownLoggingTypeOf(name, date);
    final typeFieldError = logSetTypeFieldError(
        name: name, type: knownType, reps: reps, durationSec: durationSec);
    if (typeFieldError != null) {
      return ToolExecutionResult.failure(typeFieldError);
    }
    // A name nothing knows yet, with no distance: the writer has only the
    // data shape to go by (a duration with no weight is `timed`, which clears
    // reps; a weight is `weight_reps`, which clears the duration). So the log
    // is made ONE thing: with reps it is a rep log, as that call always was,
    // and the duration is not stored; with a duration and no reps it is a
    // timed log and the weight is 0 (`timed` keeps no weight anyway).
    final shapeDecides = knownType == null && distanceKm == null;
    final storedDurationSec = (shapeDecides && reps > 0) ? null : durationSec;
    final storedWeightKg =
        (shapeDecides && durationSec != null && reps <= 0) ? 0.0 : weightKg;
    // The slot the log filled, for a name the library does not know (the
    // writer honours a hint only then): both -> cardio, a distance -> distance.
    final String? loggingTypeHint = distanceKm == null
        ? null
        : (durationSec != null ? 'cardio' : 'distance');
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final exerciseSets = List<ExerciseSet>.generate(
      sets,
      (i) => ExerciseSet(
        weightKg: storedWeightKg,
        reps: reps < 0 ? 0 : reps,
        durationSec: storedDurationSec,
        distanceKm: distanceKm,
        loggedAtMs: nowMs + i, // tiny offset prevents 60s-window self-dedup
      ),
    );

    final result = await WorkoutWriteService.instance.logExercise(
      date: date,
      exerciseName: name,
      exerciseId: resolvedName != null ? exerciseId : null, // W3.3: only a real library id
      sets: exerciseSets,
      loggingTypeHint: loggingTypeHint,
      source: WriteSource.aiCoach,
      // ref: null — dispatcher's outer flow handles invalidation + sync.
    );
    if (!result.success) {
      return ToolExecutionResult.failure(
          result.errorMessage ?? 'Could not log set.');
    }

    // Derived completion (replaces the removed `markWorkoutComplete` tool —
    // completion is no longer AI-assertable; it is DERIVED from raw logging).
    // If this date has a scheduled workout that isn't already complete, mark it
    // done via the canonical writer (same one the UI finish button uses).
    // `date` (UTC midnight) + `schedDateStr` (the IST key) are aligned above.
    await _maybeCompleteScheduledDay(date, schedDateStr, expectedOwner: owner);

    return ToolExecutionResult.success(
        data: {'log_id': result.logKey, 'exercise_name': name});
  }

  /// Derived workout completion (Unit 1 — coach-completion-tap-card).
  ///
  /// After a coach `logSet`, a single logged exercise NO LONGER flips the
  /// whole scheduled day to `completed` (the founder-reported bug that
  /// inflated streak / rank / deployment). Instead:
  ///
  ///  • **All-logged backstop:** if EVERY planned exercise in
  ///    `schedule_<date>['exercises']` now has a log today, auto-complete via
  ///    the canonical `WorkoutWriteService.markCompleted` (`completed_via:
  ///    'auto'`) — a fully coach-logged workout still auto-completes, so there
  ///    is no lost-streak footgun. Counts `exercises[]` ONLY (warmup /
  ///    cooldown / finisher are optional, mirroring the app's Finish).
  ///    Swap-tolerant: an exercise with `swapped_from` counts if EITHER its
  ///    current name OR the swapped-from name has a log. An empty `exercises`
  ///    list (a plan-less / legacy / restored ad-hoc day, plannedCount == 0)
  ///    is NOT auto-completed (finding-4) — with nothing planned there is no
  ///    "done" to derive; it falls through to the tap-card so only an explicit
  ///    [Complete workout] tap can finish it.
  ///  • **Partial → tap-card:** if NOT all-logged (a genuine partial), write /
  ///    update the completion-prompt row so the chat surfaces a
  ///    [Log more] · [Complete workout] card. The user's explicit tap is the
  ///    reliable fallback whenever a name mismatch / post-hoc edit makes the
  ///    auto-check miss.
  ///
  /// Idempotent: no-op when the date has no schedule, is already `completed`,
  /// is moved/dropped, is a REST day, or is after IST today. Never throws into
  /// the dispatch flow. The decision is the shared `decideCoachDay`
  /// (`train/services/coach_day_completion.dart`, where the rest guard now
  /// lives); this KEPT method + its `markCompleted` call keep
  /// `derive_only_tool_surface_test` green.
  Future<void> _maybeCompleteScheduledDay(DateTime date, String payloadDateStr,
      {required String? expectedOwner}) async {
    // The day key comes from the parsed [date] (UTC midnight of the IST day),
    // the same key the log was written under, never the raw payload string:
    // an unpadded or malformed string would compare wrongly against IST
    // today and name a different prompt row (B-pass 2026-11-10).
    final dateStr = istDateStr(date);
    if (dateStr != payloadDateStr) {
      unawaited(ErrorTelemetry.logEvent('derived_completion_date_normalised',
          message: 'payload=$payloadDateStr key=$dateStr'));
    }
    try {
      // Coach workout parity 1b (OI-490): the ONE coach-day rule
      // (`decideCoachDay`), shared with the chat card, the tile and Train's
      // Complete button. It reads the STORED row (`rawScheduleRow`, the row
      // this method always read) and keeps this method's order: completed →
      // return; terminal (C2 e8f4a3: a rescheduled-away day is an audit
      // placeholder, stamping it would resurrect the moved workout) → return;
      // rest (raw['type'] == 'rest': an ad-hoc coach set never turns a rest
      // day into a counted workout) → return; Unit 1 finding-4: an EMPTY
      // exercises[] never vacuously auto-completes. New in 1b: a date after
      // IST today never completes (a coach log_set can carry any date and 1a
      // would count it permanently), and a partial PAST day gets no prompt
      // (decision F: a forgotten day stays not done).
      // The decision READS the row after the log's awaits and may write the
      // prompt or the mark: after an account change it would act on the new
      // account's boxes, so it stops before any read.
      if (HiveUserSession.currentOwnerFullId != expectedOwner) {
        unawaited(ErrorTelemetry.logEvent('derived_completion_owner_changed'));
        return;
      }
      final raw = WorkoutScheduleReadService.instance.rawScheduleRow(date);
      final today = istTodayStr();
      final decision = decideCoachDay(
        rawRow: raw,
        loggedCount: raw == null ? 0 : loggedPlannedExerciseCount(date, raw),
        hasWlog: HiveService.instance.workoutBox
            .get(WorkoutWriteService.wlogKey(date)) is Map,
        dateStr: dateStr,
        istToday: today,
      );
      switch (decision) {
        case CoachDayDecision.future:
        case CoachDayDecision.noPlan:
        case CoachDayDecision.alreadyDone:
        case CoachDayDecision.repairDone:
        case CoachDayDecision.terminal:
        case CoachDayDecision.rest:
          return;
        case CoachDayDecision.completeNow:
          // Backstop: a full coach-logged workout still auto-completes.
          final mark = await WorkoutWriteService.instance.markCompleted(
            date: date,
            workoutName: (raw?['workout_name'] as String?) ?? 'Workout',
            durationSec: 0,
            completedVia: 'auto',
          );
          // Coach workout parity 1a (OI-379): the same after-completion step
          // every door runs (count once per day + heal, streaks, badges, rank).
          if (mark.success) {
            await WorkoutCompletionBookkeeping.instance.afterCompletion(
              workoutDate: date,
              newlyCompleted: mark.newlyCompleted,
              expectedOwner: expectedOwner,
              mintProgressIfMissing: false,
              door: CompletionDoor.coachAuto,
            );
          }
          // The day's prompt is resolved inside afterCompletion: only after a
          // successful mark, and only for the captured account (B-pass
          // 2026-11-10).
        case CoachDayDecision.askToComplete:
          // Genuine partial (or a plan-less non-rest day) — surface the
          // tap-to-complete tile instead of silently flipping the day. One
          // prompt per day, superseded by the next log; TODAY only.
          if (dateStr != today) return;
          await CompletionPromptStore.instance.write(
            dateStr: dateStr,
            plannedCount: plannedExercisesOf(raw!).length,
            loggedCount: loggedPlannedExerciseCount(date, raw),
          );
      }
    } catch (e) {
      // Swallow — derived completion is best-effort; the log itself succeeded.
      debugPrint('[ToolDispatcher] derived completion failed: $e');
      unawaited(ErrorTelemetry.logEvent(
          'tool_dispatch_derived_completion_failed',
          message: e.toString()));
    }
  }

  /// C-4 / C-6: stamp a Hive marker so the chat thread can filter out
  /// already-dispatched intents even if the in-memory provider state is lost
  /// (hot restart, low-memory background kill), and so a replay of the same
  /// intent id is a no-op (step 1a of [execute]).
  Future<void> _stampDispatched(ToolIntent intent) async {
    try {
      await HiveService.instance.coachBox.put(
        dispatchedMarkerKey(intent.id),
        DateTime.now().toIso8601String(),
      );
    } catch (_) {/* never block on telemetry */}
  }

  /// Unit 1 — test seam for the derived-completion decision. Runs the exact
  /// same logic `_executeLogSet` invokes after a coach `logSet` (all-logged
  /// backstop OR partial → completion-prompt row), without needing a live Ref
  /// / Supabase sync. [date] MUST be the same DateTime passed to `logExercise`
  /// so the `exlogKey`s align. Behavioral proof of the founder's bug fix.
  @visibleForTesting
  Future<void> maybeCompleteScheduledDayForTest(DateTime date, String dateStr,
          {String? expectedOwner, bool ownerGiven = false}) =>
      _maybeCompleteScheduledDay(date, dateStr,
          expectedOwner:
              ownerGiven ? expectedOwner : HiveUserSession.currentOwnerFullId);

  /// Coach workout parity S3 (OI-492): the "I'm done" tile. An auto-run
  /// intent (no APPLY card; `PendingToolIntentsNotifier.addIntents` runs it
  /// at once). Re-runs the app's own decision through
  /// `CoachDayCompletion.offerTileIfPartial` and never completes anything.
  /// Every outcome is a success (a "nothing to show" outcome must not become
  /// a failed intent).
  Future<ToolExecutionResult> _executeRequestCompletionTile(
      ToolIntent intent, Ref ref,
      {List<ToolIntent>? pendingIntents}) async {
    // The owner first, as every coach door does; offerTileIfPartial captures
    // it again and re-checks it before its write.
    final owner = HiveUserSession.currentOwnerFullId;
    if (owner == null) {
      return const ToolExecutionResult.success(
          data: CompletionTileOutcome.ownerChanged);
    }
    // Only a log_set APPLY that is RUNNING right now races the tile's counts
    // (its own write surfaces the tile). A card still waiting for APPLY does
    // NOT block: it may never be applied, or be for another day, and the
    // coach has just promised a tile (B-pass seat 2 F2). The tile shows the
    // counts as they are; a later APPLY re-runs the app's own decision. A
    // failed, applied, rejected or expired card is not racing anything.
    final List<ToolIntent> pending =
        pendingIntents ?? ref.read(pendingToolIntentsProvider);
    final hasPendingLogSet = pending.any((i) =>
        i.type == 'log_set' &&
        i.status == ToolIntentStatus.executing &&
        !i.isExpired);
    final outcome = await CoachDayCompletion.instance
        .offerTileIfPartial(hasPendingLogSet: hasPendingLogSet);
    return ToolExecutionResult.success(data: outcome);
  }

  Future<ToolExecutionResult> _executeCreateCustomExercise(
      ToolIntent intent) async {
    final p = intent.payload;
    final name = p['name'] as String?;
    if (name == null || name.trim().isEmpty) {
      return const ToolExecutionResult.failure('Custom exercise needs a name.');
    }
    final category = p['category'] as String?;
    final equipment = p['equipment'] as String?;
    final loggingType = p['loggingType'] as String?;
    if (category == null || equipment == null || loggingType == null) {
      return const ToolExecutionResult.failure(
          'Invalid create_custom_exercise intent payload.');
    }

    try {
      final id = await WorkoutRepository.instance.createCustomExercise(
        name: name,
        category: category,
        equipment: equipment,
        loggingType: loggingType,
        primaryMuscles: (p['primaryMuscles'] as List?)?.cast<String>(),
        defaultSets: (p['defaultSets'] as num?)?.toInt() ?? 3,
        defaultReps: (p['defaultReps'] as num?)?.toInt().toString(),
        defaultDurationSeconds: (p['defaultDurationSeconds'] as num?)?.toInt(),
      );
      return ToolExecutionResult.success(data: {
        'exerciseId': id,
        'name': name,
      });
    } on CreateCustomExerciseException catch (e) {
      unawaited(ErrorTelemetry.logEvent(
          'tool_dispatch_create_custom_exercise_failed',
          message: '${e.code}: ${e.message}'));
      // The repository's words: they are true for a list name and for one of the
      // user's own, which "You already have an exercise called …" was not.
      return ToolExecutionResult.failure(e.message);
    }
  }

  Future<ToolExecutionResult> _executeShortenWorkout(ToolIntent intent) async {
    final minutes = (intent.payload['minutes'] as num?)?.toInt();
    final dateRaw = intent.payload['date'] as String?;
    if (minutes == null) {
      return const ToolExecutionResult.failure(
          'Invalid shorten_workout intent payload.');
    }
    final date = dateRaw ?? _todayDateString();

    try {
      final result = await WorkoutScheduleService.instance.shortenDay(
        date: date,
        targetMinutes: minutes,
      );
      return ToolExecutionResult.success(data: result);
    } on ShortenDayException catch (e) {
      unawaited(ErrorTelemetry.logEvent('tool_dispatch_shorten_workout_failed',
          message: '${e.code}: ${e.message}'));
      return ToolExecutionResult.failure(_shortenWorkoutErrorMessage(e));
    }
  }

  /// Unit 3C (OI-396, d77): the extraction-lock call, a seam so a test can observe it and its order. Default: the
  /// real RPC wrapper (2 attempts, non-fatal).
  @visibleForTesting
  static Future<void> Function(List<String> fields) lockFields = UserRepository.lockCoachExtractionFields;

  /// Unit 3C (OI-396, d77): how long the tool waits for [lockFields] before carrying on.
  @visibleForTesting
  static Duration lockFieldsTimeout = const Duration(seconds: 4);

  /// Unit 3C (OI-396, founder d77 / d78): saves the coach-reported injury to `profile['injuries']` as its canonical
  /// token ([InjuryVocab.coachPartToken]) under the profile lock, then locks `injuries` against chat extraction (the
  /// user confirmed it, like an Edit Profile chip). Best effort: returns the token written, or null (no profile, no
  /// token, already present, a changed owner, or any failure; never throws, so applied swaps stay applied).
  /// Test seam (B-pass seat B F2): awaited after `modifyWorkoutForInjury`'s swap loop, before the profile write.
  @visibleForTesting
  static Future<void> Function()? debugAfterInjurySwapLoop;

  /// OI-191 test seam: awaited in `switch_goal` after the plan-window sweep and
  /// before the profile write, so a test can change the Hive owner where a real
  /// account switch would land and see that `patchProfileWith(stillOwner:)` refuses.
  @visibleForTesting
  static Future<void> Function()? debugBeforeSwitchGoalProfileWrite;

  /// B-pass A1 test seam: awaited in `_executeRescheduleWeek` after a move's
  /// (or a drop's) rows are written and before its logs / completion prompt
  /// follow. Null in production.
  @visibleForTesting
  static Future<void> Function(String fromDate)?
      debugAfterRescheduleRowsWrittenForTests;

  /// B-pass A3 test seam: called at the top of each day of a list-applying
  /// handler's loop (inside its `try`) with the intent type and the day, so a
  /// test can make ONE day throw. Null in production.
  @visibleForTesting
  static void Function(String type, String date)? debugBeforeApplyDayForTests;

  /// OI-191: the prediction half of a goal or target change, shared with Edit
  /// Profile through `PredictionService.refreshAfterProfileChange`. Never throws;
  /// invalidates `predictionProvider` when it settles (the `ref` can be disposed
  /// by then, so that call is guarded).
  Future<void> _refreshPredictionAfterGoalChange(Ref ref) async {
    try {
      await PredictionService.instance.refreshAfterProfileChange(
          isPro: SubscriptionService.instance.isPro());
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'switch_goal_prediction_refresh'));
    }
    try {
      ref.invalidate(predictionProvider);
    } catch (e, st) {
      debugPrint('[tool_dispatcher] invalidate predictionProvider failed: $e');
      // A debugPrint alone is invisible in release (Hermes L34). A disposed Ref
      // is benign, so this is a non-fatal, not an error.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'switch_goal_prediction_invalidate'));
    }
  }

  @visibleForTesting
  Future<String?> saveCoachInjuryToProfileForTest(String? bodyPart, {required String? owner}) =>
      _saveCoachInjuryToProfile(bodyPart, owner: owner);

  Future<String?> _saveCoachInjuryToProfile(String? bodyPart, {required String? owner}) async {
    final token = InjuryVocab.coachPartToken(bodyPart);
    if (token == null || owner == null) return null;
    try {
      final wrote = await ProfileWriteService.instance.patchProfileWith(
        (current) => coachInjuryProfilePatch(current, token),
        stillOwner: () => HiveUserSession.currentOwnerFullId == owner,
      );
      if (!wrote) return null;
      try {
        await lockFields(const ['injuries']).timeout(lockFieldsTimeout);
      } catch (e) {
        // Accepted residue: after a timeout an extraction may run before the lock lands. Recorded, so a lock that
        // keeps failing is visible (B-pass seat B F4).
        debugPrint('[ToolDispatcher] injuries lock did not finish: $e');
        unawaited(ErrorTelemetry.logEvent('tool_dispatch_coach_injury_lock_unfinished',
            message: e is TimeoutException ? 'timeout' : e.runtimeType.toString()));
      }
      return token;
    } catch (e, st) {
      debugPrint('[ToolDispatcher] coach injury profile write failed: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'tool_dispatch_coach_injury_profile_write'));
      return null;
    }
  }

  Future<ToolExecutionResult> _executeModifyWorkoutForInjury(
      ToolIntent intent) async {
    // Unit 3C (d77): the Hive owner, captured before the first await (the swap loop); the profile write refuses if
    // it changed.
    final owner = HiveUserSession.currentOwnerFullId;
    final swaps = InjurySwapPlanner.instance.getCachedSwaps(intent.id);
    if (swaps == null) {
      return const ToolExecutionResult.failure(
        'Open the diff preview first to compute the changes.',
      );
    }

    final results = <Map<String, dynamic>>[];
    final errors = <String>[];
    final notApplied = <Map<String, dynamic>>[];

    for (final swap in swaps) {
      try {
        debugBeforeApplyDayForTests?.call('modify_workout_for_injury', swap.date);
        await WorkoutScheduleService.instance.swapExerciseInDay(
          date: swap.date,
          fromExerciseId: swap.fromId,
          toExerciseId: swap.toId,
        );
        results.add({
          'date': swap.date,
          'from': swap.fromName,
          'to': swap.toName,
        });
      } on SwapExerciseException catch (e) {
        _gap(errors, notApplied,
            date: swap.date,
            reason: _injurySwapReason(e.code),
            detail: '${swap.date}: ${e.message}');
      } catch (e) {
        _gap(errors, notApplied,
            date: swap.date,
            reason: NotAppliedReason.error,
            detail: '${swap.date}: $e');
      }
    }

    // Test seam (B-pass seat B F2): runs after the swap loop, so a test can change the Hive owner where a real
    // account switch would land, and see that the owner captured above refuses the profile write.
    final afterSwaps = debugAfterInjurySwapLoop;
    if (afterSwaps != null) await afterSwaps();

    // Update coach_memory.injuries (best-effort; never fails the op).
    try {
      await _appendInjuryToCoachMemory(
        intent.payload['bodyPart'] as String,
        intent.payload['severity'] as String,
      );
    } catch (e) {
      debugPrint('[ToolDispatcher] coach_memory injury update failed: $e');
    }

    // Unit 3C (d77 / d78): the injury goes to the profile too (also when every swap failed: the injury is real).
    final added = await _saveCoachInjuryToProfile(intent.payload['bodyPart'] as String?, owner: owner);

    InjurySwapPlanner.instance.clearCache(intent.id);

    // The one exception to "failure means nothing changed" (founder wording
    // 2026-11-28): every swap failed but the injury itself was saved. execute()
    // refreshes the profile and workout readers for this failure itself.
    if (results.isEmpty && notApplied.isNotEmpty && added != null) {
      final aggregated = errors.join('; ');
      final clipped = aggregated.length > 500
          ? aggregated.substring(0, 500)
          : aggregated;
      unawaited(ErrorTelemetry.logEvent(
          'tool_dispatch_modify_workout_for_injury_failed',
          message: clipped));
      return ToolExecutionResult.failure(
        "Couldn't change your workouts. ${InjuryVocab.chipLabel(added)} was added to your injuries.",
        data: {'profile_injury_added': added},
      );
    }
    return _settle(
      type: 'modify_workout_for_injury',
      done: results,
      errors: errors,
      notApplied: notApplied,
      failedEvent: 'tool_dispatch_modify_workout_for_injury_failed',
      extra: {'profile_injury_added': ?added},
      // OI-538 Landing 3c: a saved injury is a change even when no workout
      // was swapped (the all-failed case with a token returns above).
      changedOtherState: added != null,
    );
  }

  Future<ToolExecutionResult> _executeRescheduleWeek(ToolIntent intent) async {
    final moves = RescheduleWeekPlanner.instance.getCached(intent.id);
    if (moves == null) {
      return const ToolExecutionResult.failure(
        'Open the diff preview first to compute the reshuffle plan.',
      );
    }

    final box = HiveService.instance.workoutBox;
    final results = <Map<String, dynamic>>[];
    final errors = <String>[];
    final notApplied = <Map<String, dynamic>>[];

    // Two-phase apply:
    //   Phase 1 — snapshot all source entries up front so a same-week
    //     A→B + B→A pair doesn't clobber each other when applied in order.
    //   Phase 2 — write each destination + delete each source from the
    //     snapshot.
    final sourceSnapshots = <String, Map<String, dynamic>>{};
    for (final move in moves) {
      if (move.action != RescheduleAction.move &&
          move.action != RescheduleAction.drop) {
        continue;
      }
      final raw = box.get('schedule_${move.fromDate}');
      if (raw is Map) {
        sourceSnapshots[move.fromDate] = Map<String, dynamic>.from(raw);
      }
    }

    // 7c2e91: true once a move wrote its new day and then could not stamp the
    // old one. Rows changed, so the action is not a failure (see _settle).
    // 7c2e91 / B-pass A1: true once ANY row of this action was written. A
    // failure result means nothing changed, so `_settle` must hear about
    // every write, also one whose move is then listed as a gap.
    var wroteRows = false;

    for (final move in moves) {
      try {
        debugBeforeApplyDayForTests?.call('reschedule_week', move.fromDate);
        switch (move.action) {
          case RescheduleAction.keep:
            // No-op — entry already lives on the right date.
            break;
          case RescheduleAction.move:
            final from = sourceSnapshots[move.fromDate];
            if (from == null) {
              _gap(errors, notApplied,
                  date: move.fromDate,
                  to: move.toDate,
                  reason: NotAppliedReason.sourceMissing,
                  detail: '${move.fromDate}: source schedule missing');
              continue;
            }
            // Defensive: refuse to clobber a completed destination.
            // The planner already protects these, but a concurrent edit
            // between sheet-open and confirm could land here.
            final destExisting = box.get('schedule_${move.toDate}');
            if (destExisting is Map) {
              final destStatus = destExisting['status']?.toString();
              if (destStatus == 'completed') {
                _gap(errors, notApplied,
                    date: move.fromDate,
                    to: move.toDate,
                    reason: NotAppliedReason.completed,
                    detail:
                        '${move.toDate}: destination not empty ($destStatus)');
                continue;
              }
              // Review round 1 (e8f4a3) finding 6 — a TERMINAL destination
              // (moved/dropped elsewhere) is as un-writable as completed:
              // overwriting it would clobber the audit row pointing at
              // where the workout actually lives.
              if (WorkoutRepository.isTerminalScheduleRow(destStatus)) {
                _gap(errors, notApplied,
                    date: move.fromDate,
                    to: move.toDate,
                    reason: NotAppliedReason.rescheduledElsewhere,
                    detail:
                        '${move.toDate}: destination was rescheduled elsewhere');
                continue;
              }
            }
            // Review round 1 (e8f4a3) finding 10 — build the destination
            // DateTime via the IST-safe helper (UTC-midnight round-trip),
            // NOT `DateTime.parse` (device-local midnight — the Test #11.1
            // double-shift trap). Same convention the moved-out stamp 30
            // lines below already follows.
            // B-pass delta F4: both days must be real days BEFORE anything
            // is written. The old `?? DateTime.now()` wrote the moved workout
            // under TODAY's key for a date like 2026-02-30 (the server's
            // pattern admits it), over whatever today held.
            final destDate = _utcDateFromIstDateStr(move.toDate!);
            final fromInstant = _utcDateFromIstDateStr(move.fromDate);
            if (destDate == null || fromInstant == null) {
              _gap(errors, notApplied,
                  date: move.fromDate,
                  to: move.toDate,
                  reason: NotAppliedReason.invalidDate,
                  detail: '${move.fromDate} -> ${move.toDate}: not a real day');
              continue;
            }
            // Re-stamp date + day_of_week on the moved entry.
            final updated = Map<String, dynamic>.from(from);
            updated['date'] = move.toDate;
            updated['day_of_week'] = destDate.weekday - 1; // 0=Mon..6=Sun
            updated['rescheduled_via'] = 'ai_coach';
            updated['rescheduled_at'] = DateTime.now().toIso8601String();
            // Plan A A-12: route through WorkoutWriteService for source +
            // updated_at_ms stamping. The service uses scheduleKey(date)
            // which matches the legacy 'schedule_<YYYY-MM-DD>' format.
            final destRes = await WorkoutWriteService.instance.upsertScheduled(
              date: destDate,
              entry: updated,
              source: WriteSource.aiCoach,
            );
            // 7c2e91: a failed destination write ends this move HERE. Before,
            // the result was dropped and the source was stamped `moved` anyway,
            // so the workout was on neither day.
            if (!destRes.success) {
              _gap(errors, notApplied,
                  date: move.fromDate,
                  to: move.toDate,
                  reason: NotAppliedReason.writeFailed,
                  detail: '${move.toDate}: failed to write destination row: '
                      '${destRes.errorMessage}');
              continue;
            }
            wroteRows = true;
            // Only stamp the source terminal row if it isn't the same date
            // (defensive — shouldn't happen but a no-op move would dupe).
            if (move.fromDate != move.toDate) {
              // C2 (e8f4a3): write a TERMINAL source row instead of the old
              // raw delete. A raw delete punched a hole in the streak
              // walk-back (breaks unconditionally on a null row —
              // freeze-proof) and never reached cloud, so a restore
              // resurrected the workout on BOTH dates. The terminal row goes
              // through upsertScheduled, so the cloud fan-out covers it and
              // WorkoutRepository.isInvisibleToStreak skips it in the walk.
              final movedOut = Map<String, dynamic>.from(from)
                ..['status'] = 'moved'
                ..['moved_to'] = move.toDate
                ..['moved_via'] = 'ai_coach'
                ..['moved_at'] = DateTime.now().toIso8601String();
              final movedRes = await WorkoutWriteService.instance
                  .upsertScheduled(
                date: fromInstant,
                entry: movedOut,
                source: WriteSource.aiCoach,
              );
              // 7c2e91: the old day is still a live planned day, so its logs
              // and its completion prompt stay with it, and the move is not
              // counted (it is listed, with both days, instead).
              if (!movedRes.success) {
                _gap(errors, notApplied,
                    date: move.fromDate,
                    to: move.toDate,
                    reason: NotAppliedReason.sourceNotCleared,
                    detail: '${move.fromDate}: failed to stamp moved-out row: '
                        '${movedRes.errorMessage}');
                continue;
              }
              // B-pass A1: both rows are written, so the move HAPPENED. What
              // follows travels with it; a throw here is recorded and does
              // not turn a move that happened into "not applied".
              try {
                await debugAfterRescheduleRowsWrittenForTests?.call(move.fromDate);
                // Partial logs travel with the day (re-key lives in the
                // canonical WriteService — the dispatcher is a router).
                await WorkoutWriteService.instance.moveExerciseLogs(
                    fromDate: move.fromDate, toDate: move.toDate!);
                // Review round 1 (e8f4a3) finding 7 — the moved day no longer
                // has partial logs here; resolve its stale
                // `completion_prompt_<fromDate>` card (same resolve semantics
                // as the auto-complete backstop — stamp resolved_at,
                // LOCAL-ONLY kind-tagged row) so the two-button tile stops
                // rendering.
                await CompletionPromptStore.instance.resolve(move.fromDate);
              } catch (e, st) {
                unawaited(ErrorTelemetry.recordNonFatal(e, st,
                    reason: 'reschedule_week_after_move'));
              }
            }
            results.add({
              'from': move.fromDate,
              'to': move.toDate,
              'workout': move.workoutName,
            });
            break;
          case RescheduleAction.drop:
            // C2 (e8f4a3): terminal 'dropped' row instead of the raw delete —
            // same hole-in-the-streak-walk + no-cloud-tombstone class as the
            // move path above.
            final dropped = sourceSnapshots[move.fromDate];
            // 7c2e91: a drop whose row is gone, or whose stamp failed, is not
            // a drop that happened.
            if (dropped == null) {
              _gap(errors, notApplied,
                  date: move.fromDate,
                  reason: NotAppliedReason.sourceMissing,
                  detail: '${move.fromDate}: source schedule missing');
              continue;
            }
            final dropInstant = _utcDateFromIstDateStr(move.fromDate);
            if (dropInstant == null) {
              _gap(errors, notApplied,
                  date: move.fromDate,
                  reason: NotAppliedReason.invalidDate,
                  detail: '${move.fromDate}: not a real day');
              continue;
            }
            final droppedOut = Map<String, dynamic>.from(dropped)
              ..['status'] = 'dropped'
              ..['dropped_via'] = 'ai_coach'
              ..['dropped_at'] = DateTime.now().toIso8601String();
            final dropRes = await WorkoutWriteService.instance
                .upsertScheduled(
              date: dropInstant,
              entry: droppedOut,
              source: WriteSource.aiCoach,
            );
            if (!dropRes.success) {
              _gap(errors, notApplied,
                  date: move.fromDate,
                  reason: NotAppliedReason.writeFailed,
                  detail: '${move.fromDate}: failed to stamp dropped row: '
                      '${dropRes.errorMessage}');
              continue;
            }
            // Review round 1 (e8f4a3) finding 7 — same stale-prompt
            // resolve as the move path (see there). B-pass A1: the drop
            // happened; a throw here is recorded, not listed as a gap.
            try {
              await debugAfterRescheduleRowsWrittenForTests?.call(move.fromDate);
              await CompletionPromptStore.instance.resolve(move.fromDate);
            } catch (e, st) {
              unawaited(ErrorTelemetry.recordNonFatal(e, st,
                  reason: 'reschedule_week_after_drop'));
            }
            results.add({
              'from': move.fromDate,
              'dropped': move.workoutName,
            });
            break;
        }
      } catch (e) {
        _gap(errors, notApplied,
            date: move.fromDate,
            to: move.toDate,
            reason: NotAppliedReason.error,
            detail: '${move.fromDate}: $e');
      }
    }

    RescheduleWeekPlanner.instance.clearCache(intent.id);

    return _settle(
      type: 'reschedule_week',
      done: results,
      errors: errors,
      notApplied: notApplied,
      failedEvent: 'tool_dispatch_reschedule_week_failed',
      changedOtherState: wroteRows,
    );
  }

  /// spec 2026-09-26-day-swapper-design.md §5.8 — the coach's day-swap tool.
  /// Calls the ONE swap engine directly (not the Riverpod controller — see
  /// this task's design decision 1) with origin `coach`. The engine re-checks
  /// everything against live rows inside the write lock (spec §5.1); this
  /// handler does no concurrent-edit pre-check of its own.
  Future<ToolExecutionResult> _executeSwapWorkoutDays(
      ToolIntent intent, Ref ref) async {
    final dateA = intent.payload['dateA'] as String?;
    final dateB = intent.payload['dateB'] as String?;
    if (dateA == null || dateB == null) {
      return const ToolExecutionResult.failure('Invalid swap intent payload.');
    }
    final isPro = SubscriptionService.instance.isPro();
    final inProgressDate = inProgressDateOf(ref.read(activeWorkoutProvider));
    final result = await SwapService.instance.swapDays(
      dateA: dateA,
      dateB: dateB,
      origin: DaySwapOrigin.coach,
      isPro: isPro,
      inProgressDate: inProgressDate,
    );
    final error = DaySwapCopy.errorFor(
      result,
      isPro: isPro,
      limit: isPro ? DaySwapAllowance.proLimit : DaySwapAllowance.freeLimit,
    );
    if (error != null) {
      return ToolExecutionResult.failure(error);
    }
    return ToolExecutionResult.success(data: result);
  }

  Future<ToolExecutionResult> _executeGenerateHotelWorkout(
      ToolIntent intent) async {
    final rawSchedules =
        HotelWorkoutPlanner.instance.getCachedRawSchedules(intent.id);
    if (rawSchedules == null) {
      return const ToolExecutionResult.failure(
        'Open the diff preview first to compute the plan.',
      );
    }

    final box = HiveService.instance.workoutBox;
    final results = <Map<String, dynamic>>[];
    final errors = <String>[];
    final notApplied = <Map<String, dynamic>>[];

    for (final schedule in rawSchedules) {
      final date = schedule['date'] as String;
      try {
        debugBeforeApplyDayForTests?.call('generate_hotel_workout', date);
        // Defensive: re-check terminal status (concurrent-edit guard).
        // The planner already filters completed days out of the raw
        // schedule list, but a workout completed between sheet-open and
        // confirm could land here. The day is left alone AND listed: the
        // preview offered a change for it (b3d5f8).
        final existing = box.get('schedule_$date');
        if (existing is Map && existing['status'] == 'completed') {
          _gap(errors, notApplied,
              date: date,
              reason: NotAppliedReason.completed,
              detail: '$date: completed since the preview');
          continue;
        }
        // Plan A A-12: route through WorkoutWriteService (7c2e91: and count
        // the day only when that write succeeded).
        final failed = await _putCoachRow(
          istDate: date,
          entry: Map<String, dynamic>.from(schedule),
        );
        if (failed != null) {
          _gap(errors, notApplied,
              date: date, reason: failed.reason, detail: failed.detail);
          continue;
        }
        results.add({
          'date': date,
          'workout': schedule['workout_name'],
        });
      } catch (e) {
        _gap(errors, notApplied,
            date: date, reason: NotAppliedReason.error, detail: '$date: $e');
      }
    }

    HotelWorkoutPlanner.instance.clearCache(intent.id);

    return _settle(
      type: 'generate_hotel_workout',
      done: results,
      errors: errors,
      notApplied: notApplied,
      failedEvent: 'tool_dispatch_generate_hotel_workout_failed',
    );
  }

  /// D.3 regeneratePlanBlock — writes a fresh N-week schedule block.
  ///
  /// The planner has already computed the raw schedule list (one entry per
  /// non-completed day in the window, including rest days). Dispatcher
  /// writes them in order, preserving completed days defensively as a
  /// concurrent-edit guard (planner already filters them out, but a
  /// completion that lands between sheet-open and confirm would get caught
  /// here).
  Future<ToolExecutionResult> _executeRegeneratePlanBlock(
      ToolIntent intent) async {
    // Defense-in-depth (B-pass b7c8040 / Finding 2 — symmetric with
    // _executeSwitchGoal's Hermes L28 guard): reject a goal FitnessGoals doesn't
    // know BEFORE applying the regenerated block, so a replayed/crafted intent or
    // a future ungated entry point can't silently regenerate a general_fitness
    // plan and report success (the F19 fallthrough class). The server enum can't
    // emit an unknown goal — check_goal_token_exhaustiveness Check 4 pins it — but
    // switchGoal guards here too and this sibling must stay symmetric.
    // Unit 3B (d69): only a goal the user can choose; a legacy token (strength /
    // recompose, still proposed by a coach without the three-goal enum, or replayed)
    // is refused with the same sentence the diff preview shows, BEFORE the cache check.
    final requestedGoal = intent.payload['goal'] as String?;
    if (requestedGoal != null && !FitnessGoals.isSelectable(requestedGoal)) {
      return const ToolExecutionResult.failure(FitnessGoals.notOfferedMessage);
    }
    final rawSchedules =
        RegeneratePlanPlanner.instance.getCachedRawSchedules(intent.id);
    if (rawSchedules == null) {
      return const ToolExecutionResult.failure(
        'Open the diff preview first to compute the plan.',
      );
    }

    // OI-189: sweep non-completed rows past plan_end BEFORE anything else —
    // including the empty-set branch below — so an expired-phase user whose
    // orphan rows keep isPhaseExpired() false gets them cleared even when
    // there is nothing to write (OI-175 P1-A shape). Idempotent. No-op
    // without a stored window. `removed` = every key deleted; `workouts` =
    // the number the preview showed as clearsPastPhaseEnd.
    final swept = await WorkoutScheduleReadService.instance
        .sweepNonCompletedRowsPastPlanEnd();

    // OI-189: an EMPTY cached set means plan() had nothing to lay out — the
    // requested start is past plan_end, or every remaining day is completed.
    // Before this the loop ran zero times and the tool reported success with
    // count 0. The sweep above may have changed Hive, so the window push runs
    // HERE too (the plan restore, _restoreScheduleWeeks since OI-530 Landing C,
    // would otherwise mirror the swept rows back from cloud on the next
    // launch). Then:
    //   swept.removed > 0  → SUCCESS with count 0 + cleared N. The sweep WAS
    //                the work the preview promised, and execute() runs its
    //                invalidate/sync/marker tail only on success — Home's
    //                expired-card gate reads the non-autoDispose
    //                todayWorkoutProvider, so a failure here would leave the
    //                pre-sweep row on screen (round 3 F2). Keyed on `removed`,
    //                not `workouts`: a rest-only sweep still changed Hive and
    //                the calendar strip must re-read (round 4 F4).
    //   swept.removed == 0 → failure, nothing changed. The cache is
    //                deliberately NOT cleared on this branch (reject() never
    //                clears either): the intent stays actionable and Retry
    //                reproduces this message instead of "Open the diff
    //                preview first".
    if (rawSchedules.isEmpty) {
      try {
        await SyncService.instance.pushWorkoutPlanForSyncDomain();
      } catch (e, st) {
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'regenerate_plan_block_refusal_plan_window_push'));
      }
      if (swept.removed > 0) {
        RegeneratePlanPlanner.instance.clearCache(intent.id);
        return ToolExecutionResult.success(data: {
          'schedules': const <Map<String, dynamic>>[],
          'count': 0,
          'cleared': swept.workouts,
        });
      }
      return const ToolExecutionResult.failure(
        'Nothing left to regenerate in this phase.',
      );
    }

    final box = HiveService.instance.workoutBox;
    final results = <Map<String, dynamic>>[];
    final errors = <String>[];
    final notApplied = <Map<String, dynamic>>[];

    for (final schedule in rawSchedules) {
      final date = schedule['date'] as String;
      try {
        debugBeforeApplyDayForTests?.call('regenerate_plan_block', date);
        final existing = box.get('schedule_$date');
        if (existing is Map && existing['status'] == 'completed') {
          // Concurrent-edit safety net: left alone, and listed (b3d5f8).
          _gap(errors, notApplied,
              date: date,
              reason: NotAppliedReason.completed,
              detail: '$date: completed since the preview');
          continue;
        }
        // Plan A A-12: route through WorkoutWriteService (7c2e91: and count
        // the day only when that write succeeded).
        final failed = await _putCoachRow(
          istDate: date,
          entry: Map<String, dynamic>.from(schedule),
        );
        if (failed != null) {
          _gap(errors, notApplied,
              date: date, reason: failed.reason, detail: failed.detail);
          continue;
        }
        results.add({
          'date': date,
          'workout': schedule['workout_name'],
          'type': schedule['type'],
        });
      } catch (e) {
        _gap(errors, notApplied,
            date: date, reason: NotAppliedReason.error, detail: '$date: $e');
      }
    }

    // OI-166 Unit 2: keep the current_plan display blob in step with the
    // schedule rows just written above — mirrors generateAndScheduleFromDate's
    // splice exactly (same preserveBefore cutover), using this call's own
    // cached Phase + regenStartWeek. `box` above is already
    // HiveService.instance.workoutBox — reused, not redeclared. null
    // regenStartWeek means an explicit-startDate/plan-less call, where this
    // write is correctly skipped (pre-existing behaviour, unchanged).
    // `results.isNotEmpty` mirrors generateAndScheduleFromDate's own
    // writeRangeIsNotEmpty gate: the write loop above can skip EVERY row (the
    // "Concurrent-edit safety net" continue, if every row in this window was
    // independently completed between diff-preview and confirm), and without
    // this check the blob would be rewritten with fresh cycled content backed
    // by zero actual schedule writes — B-pass finding 3, the exact defect
    // class round 5 already closed for the sibling writer.
    final splicePhase = RegeneratePlanPlanner.instance.getCachedPhase(intent.id);
    final spliceRegenStartWeek =
        RegeneratePlanPlanner.instance.getCachedRegenStartWeek(intent.id);
    if (splicePhase != null &&
        spliceRegenStartWeek != null &&
        results.isNotEmpty) {
      final existingBlob = box.get('current_plan');
      // Crash-safe casts (B-pass finding 4) — mirror currentWaveCharacters'
      // own defensive posture for this exact blob rather than letting a
      // malformed week_plans shape throw through the splice.
      final rawWeekPlans =
          existingBlob is Map ? existingBlob['week_plans'] : null;
      final existingWeekPlans = rawWeekPlans is List ? rawWeekPlans : null;
      final preserveBefore = spliceRegenStartWeek > 4
          ? 0
          : (spliceRegenStartWeek - 1).clamp(0, 3);
      final splicedWeekPlans = [
        for (var i = 0; i < 4; i++)
          i < preserveBefore &&
                  existingWeekPlans != null &&
                  i < existingWeekPlans.length &&
                  existingWeekPlans[i] is Map
              ? Map<String, dynamic>.from(existingWeekPlans[i] as Map)
              : splicePhase
                  .weekPlans[
                      WorkoutScheduleReadService.contentFlavorIndex(i + 1)]
                  .toMap(),
      ];
      final splicedBlob = Map<String, dynamic>.from(splicePhase.toMap())
        ..['week_plans'] = splicedWeekPlans;
      await box.put('current_plan', splicedBlob);
    }

    // OI-189 durability: execute()'s tail runs syncWorkoutData (rows only) and
    // pushSnapshot (daily-snapshot EF) — neither carries the plan (week rows +
    // plan row since OI-530 Landing C), and the plan restore mirrors the cloud
    // copy back on every launch. Push
    // the swept + spliced state now, after the blob write, before every
    // return. Same block holdWeek carries; self-catching inside.
    try {
      await SyncService.instance.pushWorkoutPlanForSyncDomain();
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'regenerate_plan_block_plan_window_push'));
    }

    RegeneratePlanPlanner.instance.clearCache(intent.id);

    // 7c2e91: rows swept above are a change even when no day was written, so
    // that outcome is a success (execute() then refreshes Train), same as the
    // empty-set branch near the top of this method.
    return _settle(
      type: 'regenerate_plan_block',
      done: results,
      errors: errors,
      notApplied: notApplied,
      failedEvent: 'tool_dispatch_regenerate_plan_block_failed',
      extra: {
        'count': results.length,
        'cleared': swept.workouts,
      },
      changedOtherState: swept.removed > 0,
    );
  }

  /// D.5 switchGoal — destructive two-part operation:
  ///   1. Update `userBox['profile']['primary_goal']` to the new goal,
  ///      stamping `goal_changed_at` / `goal_changed_via` / `previous_goal`
  ///      audit fields.
  ///   2. Apply the regenerated schedules cached by [SwitchGoalDiff] (which
  ///      called [RegeneratePlanPlanner.plan] with `goal: newGoal`). Same
  ///      shape as [_executeRegeneratePlanBlock] — we cannot reuse that
  ///      method directly because the dispatcher needs the success result
  ///      to carry the goal-change metadata too.
  Future<ToolExecutionResult> _executeSwitchGoal(
      ToolIntent intent, Ref ref) async {
    // OI-191: the owner is captured before anything else, and `patchProfileWith`
    // re-checks it under the profile lock, so a flip anywhere between here and
    // the write (the sweep's awaits included) writes nothing. Nothing returns
    // before the guards below, so their message order is unchanged.
    final owner = HiveUserSession.currentOwnerFullId;
    bool owned() =>
        owner != null && HiveUserSession.currentOwnerFullId == owner;
    final p = intent.payload;
    final newGoal = p['new_goal'] as String?;
    if (newGoal == null || newGoal.isEmpty) {
      return const ToolExecutionResult.failure(
          'Invalid switch_goal payload.');
    }
    // Hermes E-pass L28 defense-in-depth: primary_goal feeds the BmrCalculator /
    // PlanGenerator goal SoT. Reject any token FitnessGoals doesn't know BEFORE
    // the write, so a non-onboarding entry point (a future tool, a replayed
    // intent, a server-enum regression) can't persist an unknown goal that
    // silently falls back to maintenance calories (the F19 class).
    // Unit 3B (d69): only a goal the user can choose (a legacy token is refused
    // with the diff preview's sentence, before the cache check).
    if (!FitnessGoals.isSelectable(newGoal)) {
      return const ToolExecutionResult.failure(FitnessGoals.notOfferedMessage);
    }

    // The diff widget caches the regenerated raw schedules under intent.id
    // — the dispatcher refuses to write the profile change without the
    // matching plan, so the user can never end up with mismatched
    // profile/schedule state.
    final rawSchedules =
        RegeneratePlanPlanner.instance.getCachedRawSchedules(intent.id);
    if (rawSchedules == null) {
      return const ToolExecutionResult.failure(
        'Open the diff preview first to compute the plan.',
      );
    }

    // 1. Profile write — routed through canonical service
    //    (audit 2026-05-20 A4). patchProfile merges under the
    //    service's mutex so a concurrent home-screen weight write
    //    can't race-clobber the goal change.
    final userBox = HiveService.instance.userBox;
    final rawProfile = userBox.get('profile');
    if (rawProfile is! Map) {
      return const ToolExecutionResult.failure('Profile not found.');
    }
    // OI-189: same sweep as _executeRegeneratePlanBlock, placed after the
    // last early return and before the profile write, so a goal change on an
    // expired phase never leaves old-goal orphan rows behind. No refusal here:
    // the goal change is the primary effect and zero rows is a legitimate
    // outcome the preview already explained. A patchProfile throw after this
    // point escapes to execute()'s catch without a push (round 3 F4) — same
    // Hive-failure class as above.
    final swept = await WorkoutScheduleReadService.instance
        .sweepNonCompletedRowsPastPlanEnd();
    // Test seam: runs after the sweep and before the profile write, where a real
    // account switch would land.
    final beforeWrite = debugBeforeSwitchGoalProfileWrite;
    if (beforeWrite != null) await beforeWrite();
    // OI-191: goal, seeded target weight and the recomputed targets are ONE write
    // (`goalChange`, shared with Edit Profile); `oldGoal` and the change flags are
    // read from the lock-time profile, not from `rawProfile` above.
    String? oldGoal;
    var goalChanged = false;
    var targetSeeded = false;
    double? seededKg;
    num? newCalories;
    num? newProtein;
    final wrote = await ProfileWriteService.instance.patchProfileWith(
      (current) {
        oldGoal = current['primary_goal']?.toString();
        final change = goalChange(
          current,
          newGoal: newGoal,
          now: DateTime.now(),
          bodyFatCalcDisabled:
              HiveService.instance.configBox.get('disable_bodyfat_calc') ==
                  true,
        );
        goalChanged = change.goalChanged;
        targetSeeded = change.targetSeeded;
        seededKg = change.seededTarget;
        newCalories = change.caloriesTo;
        newProtein = change.proteinTo;
        // AS1b2 (OI-306): with `enable_goal_change_stamp` on, the profile
        // writer stamps `goal_changed_at` itself and the two coach-only keys
        // are written only on a real change of the user's goal
        // (`isGoalChange`, the trend's rule: NOT `change.goalChanged`, which
        // is also true for a first goal and a legacy rename and drives the
        // recompute). With it off: the three lines as they always were.
        return <String, dynamic>{
          ...change.patch,
          if (!GoalChangeStampFlag.enabled) ...{
            'goal_changed_at': DateTime.now().toIso8601String(),
            'goal_changed_via': 'ai_coach',
            'previous_goal': oldGoal,
          } else if (isGoalChange(current, change.patch)) ...{
            'goal_changed_via': 'ai_coach',
            'previous_goal': oldGoal,
          },
        };
      },
      stillOwner: owned,
    );
    if (!wrote) {
      // The signed-in account changed: nothing was written, so the cached plan
      // for this intent can no longer be applied.
      RegeneratePlanPlanner.instance.clearCache(intent.id);
      return const ToolExecutionResult.failure(
        'The signed-in account changed, so the goal was not changed.',
      );
    }
    // The profile is written from here on, so every later outcome (including a
    // failed plan regeneration) leaves the profile readers stale unless they are
    // refreshed now; execute()'s success-only tail is not enough.
    invalidateProfileDerivedSurfaces(ref.invalidate, source: 'switch_goal');
    if (goalChanged || targetSeeded) {
      unawaited(_refreshPredictionAfterGoalChange(ref));
    }
    // What the apply wrote beyond the goal, so the coach's next reply can say it
    // (the preview showed the user; this is the model's own copy of the result).
    final alsoWrote = <String, dynamic>{
      'target_weight_kg': ?seededKg,
      'daily_calories': ?newCalories,
      'protein_grams': ?newProtein,
    };

    // 2. Schedule writes (same shape as regenerate_plan_block).
    final wbox = HiveService.instance.workoutBox;
    final results = <Map<String, dynamic>>[];
    final errors = <String>[];
    final notApplied = <Map<String, dynamic>>[];

    for (final schedule in rawSchedules) {
      final date = schedule['date'] as String;
      try {
        debugBeforeApplyDayForTests?.call('switch_goal', date);
        final existing = wbox.get('schedule_$date');
        if (existing is Map && existing['status'] == 'completed') {
          // Concurrent-edit safety net — completed days stay sacred. Left
          // alone, and listed (b3d5f8).
          _gap(errors, notApplied,
              date: date,
              reason: NotAppliedReason.completed,
              detail: '$date: completed since the preview');
          continue;
        }
        // Plan A A-12: route through WorkoutWriteService (7c2e91: and count
        // the day only when that write succeeded).
        final failed = await _putCoachRow(
          istDate: date,
          entry: Map<String, dynamic>.from(schedule),
        );
        if (failed != null) {
          _gap(errors, notApplied,
              date: date, reason: failed.reason, detail: failed.detail);
          continue;
        }
        results.add({
          'date': date,
          'workout': schedule['workout_name'],
          'type': schedule['type'],
        });
      } catch (e) {
        _gap(errors, notApplied,
            date: date, reason: NotAppliedReason.error, detail: '$date: $e');
      }
    }

    // OI-166 Unit 2: same current_plan splice as _executeRegeneratePlanBlock
    // above — `wbox` here is already HiveService.instance.workoutBox.
    // `results.isNotEmpty` mirrors generateAndScheduleFromDate's own
    // writeRangeIsNotEmpty gate — see the sibling comment in
    // _executeRegeneratePlanBlock (B-pass finding 3).
    final splicePhase = RegeneratePlanPlanner.instance.getCachedPhase(intent.id);
    final spliceRegenStartWeek =
        RegeneratePlanPlanner.instance.getCachedRegenStartWeek(intent.id);
    if (splicePhase != null &&
        spliceRegenStartWeek != null &&
        results.isNotEmpty) {
      final existingBlob = wbox.get('current_plan');
      // Crash-safe casts (B-pass finding 4) — see the sibling comment in
      // _executeRegeneratePlanBlock.
      final rawWeekPlans =
          existingBlob is Map ? existingBlob['week_plans'] : null;
      final existingWeekPlans = rawWeekPlans is List ? rawWeekPlans : null;
      final preserveBefore = spliceRegenStartWeek > 4
          ? 0
          : (spliceRegenStartWeek - 1).clamp(0, 3);
      final splicedWeekPlans = [
        for (var i = 0; i < 4; i++)
          i < preserveBefore &&
                  existingWeekPlans != null &&
                  i < existingWeekPlans.length &&
                  existingWeekPlans[i] is Map
              ? Map<String, dynamic>.from(existingWeekPlans[i] as Map)
              : splicePhase
                  .weekPlans[
                      WorkoutScheduleReadService.contentFlavorIndex(i + 1)]
                  .toMap(),
      ];
      final splicedBlob = Map<String, dynamic>.from(splicePhase.toMap())
        ..['week_plans'] = splicedWeekPlans;
      await wbox.put('current_plan', splicedBlob);
    }

    // OI-189 durability: see _executeRegeneratePlanBlock — plan_json is not
    // carried by execute()'s tail, and the sweep above must not be mirrored
    // back from cloud on the next launch.
    try {
      await SyncService.instance.pushWorkoutPlanForSyncDomain();
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'switch_goal_plan_window_push'));
    }

    RegeneratePlanPlanner.instance.clearCache(intent.id);

    // 7c2e91: the goal is already written, so from here every outcome is a
    // success (failure means nothing changed). When no day was written the
    // result says so (`Goal switched, plan not rebuilt`) and the old event
    // name is still logged by _settle. Before, that case was a failure and
    // execute() skipped the Train refresh, the sync and the dispatched stamp.
    return _settle(
      type: 'switch_goal',
      done: results,
      errors: errors,
      notApplied: notApplied,
      failedEvent: 'tool_dispatch_switch_goal_failed',
      extra: <String, dynamic>{
        'old_goal': oldGoal,
        'new_goal': newGoal,
        'count': results.length,
        'cleared': swept.workouts,
        ...alsoWrote,
      },
      changedOtherState: true,
    );
  }

  /// D.6 createCustomTemplate — saves each day of the request as its own
  /// template in the user's library (a template is one workout, as in the
  /// Template Builder; nothing links the days of one call, Landing 2b).
  ///
  /// Days with no valid exercises are silently skipped at the repository
  /// level. If every day is empty the repo throws `invalid_input` and we
  /// surface a friendly message.
  Future<ToolExecutionResult> _executeCreateCustomTemplate(
      ToolIntent intent) async {
    final p = intent.payload;
    final name = p['name'] as String?;
    final days = ((p['days'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    final assignedDaysRaw = ((p['assigned_days'] as List?) ?? const [])
        .whereType<num>()
        .map((n) => n.toInt())
        .toList();

    if (name == null || name.trim().isEmpty || days.isEmpty) {
      return const ToolExecutionResult.failure(
          'Invalid create_custom_template payload.');
    }

    try {
      final created = await WorkoutRepository.instance.createTemplate(
        name: name.trim(),
        description: p['description'] as String?,
        days: days,
        assignedDays:
            assignedDaysRaw.isNotEmpty ? assignedDaysRaw : null,
      );
      // What was created, not what was asked: a day with no valid exercise
      // is left out, so the count is the list's.
      return ToolExecutionResult.success(data: {
        // The name the templates were saved under (finding 4b).
        'name': name.trim(),
        'days_count': created.length,
        'templates': [
          for (final t in created) {'id': t.id, 'name': t.name},
        ],
      });
    } on CreateTemplateException catch (e) {
      unawaited(ErrorTelemetry.logEvent(
          'tool_dispatch_create_custom_template_validation_failed',
          message: '${e.code}: ${e.message}'));
      // The repository words every refusal for the user; a taken name is
      // `TemplateNames.alreadyExistsMessage(<the taken name>)`, the sentence
      // the Template Builder shows too.
      return ToolExecutionResult.failure(e.message);
    } catch (e, stack) {
      debugPrint(
          '[ToolDispatcher] create_custom_template failed: $e\n$stack');
      final errStr = e.toString();
      final clipped = errStr.length > 500 ? errStr.substring(0, 500) : errStr;
      unawaited(ErrorTelemetry.logEvent(
          'tool_dispatch_create_custom_template_failed',
          message: clipped));
      return const ToolExecutionResult.failure(
          'Could not create that template.');
    }
  }

  /// D.7 scheduleTemplate — puts a template on each of 1-14 calendar dates;
  /// the request names the template for each date (Landing 2b).
  ///
  /// Flow:
  ///  1. Read the cached `(date, templateId)` assignments the planner
  ///     kept during diff render (atomic with the display rows via the
  ///     planner's record-return contract).
  ///  2. For each assignment, re-check the schedule entry for `completed`
  ///     status and silently skip — concurrent-edit guard (the user could
  ///     have completed a workout between diff render and Confirm).
  ///  3. Delegate the per-date write to
  ///     [WorkoutScheduleService.assignTemplateToDate] — the canonical
  ///     single-template-to-single-date path that handles displaced
  ///     backups, warm-up/cool-down injection, completed guard, and
  ///     proper week numbering. We avoid duplicating that logic.
  ///  4. Aggregate results — partial success is allowed (some dates land,
  ///     some skipped/failed).
  Future<ToolExecutionResult> _executeScheduleTemplate(
      ToolIntent intent) async {
    final assignments =
        ScheduleTemplatePlanner.instance.getCachedAssignments(intent.id);
    if (assignments == null) {
      return const ToolExecutionResult.failure(
        'Open the diff preview first to compute the schedule.',
      );
    }
    if (assignments.isEmpty) {
      // Read the plan's own reason BEFORE the cache is cleared: completed
      // days, a template that is gone, a day that has passed, or a request
      // that could not be read each get their own sentence.
      final why = ScheduleTemplatePlanner.instance
          .getCachedPlan(intent.id)
          ?.nothingToScheduleText;
      ScheduleTemplatePlanner.instance.clearCache(intent.id);
      return ToolExecutionResult.failure(
        why ??
            'All target dates were already completed — nothing to schedule.',
      );
    }

    final box = HiveService.instance.workoutBox;
    final scheduled = <Map<String, dynamic>>[];
    final errors = <String>[];
    final notApplied = <Map<String, dynamic>>[];

    final today = _todayDateString();
    for (final a in assignments) {
      // The preview left past days out, but an intent lives an hour: a 23:50
      // preview for today applied after midnight would write a planned row
      // on a day that is over (which the streak reckon then debits).
      if (a.date.compareTo(today) < 0) {
        _gap(errors, notApplied,
            date: a.date,
            reason: NotAppliedReason.past,
            detail: '${a.date}: passed since the preview');
        continue;
      }
      // Concurrent-edit guard — re-read the schedule entry. The planner
      // already filtered completed days, but the user may have completed
      // a workout since then. Left alone, and listed (b3d5f8).
      final existing = box.get('schedule_${a.date}');
      if (existing is Map && existing['status'] == 'completed') {
        _gap(errors, notApplied,
            date: a.date,
            reason: NotAppliedReason.completed,
            detail: '${a.date}: completed since the preview');
        continue;
      }

      final date = DateTime.tryParse(a.date);
      if (date == null) {
        _gap(errors, notApplied,
            date: a.date,
            reason: NotAppliedReason.invalidDate,
            detail: '${a.date}: invalid date');
        continue;
      }

      try {
        debugBeforeApplyDayForTests?.call('schedule_template', a.date);
        // 7c2e91: the result decides whether the day counts. Before, a
        // rejected day (template deleted, day completed) was reported as
        // scheduled.
        final assigned = await WorkoutScheduleService.instance
            .assignTemplateToDate(a.templateId, date);
        if (assigned is AssignTemplateRejected) {
          _gap(errors, notApplied,
              date: a.date,
              reason: _templateRejectionReason(assigned.reason),
              detail: '${a.date}: template not scheduled '
                  '(${assigned.reason.name})');
          continue;
        }
        scheduled.add({'date': a.date, 'template_id': a.templateId});
      } catch (e, stack) {
        debugPrint(
            '[ToolDispatcher] schedule_template ${a.date} failed: $e\n$stack');
        _gap(errors, notApplied,
            date: a.date,
            reason: NotAppliedReason.error,
            detail: '${a.date}: $e');
      }
    }

    ScheduleTemplatePlanner.instance.clearCache(intent.id);

    return _settle(
      type: 'schedule_template',
      done: scheduled,
      errors: errors,
      notApplied: notApplied,
      failedEvent: 'tool_dispatch_schedule_template_failed',
      extra: {'count': scheduled.length},
    );
  }

  /// OI-493 Landing A: a coach meal from the `logMealByText` tool. It writes
  /// through [CoachMealLog.write], the one coach meal writer, so it stores the
  /// parsed items (with fibre) the way the Nutrition screen's AI-text tab does.
  ///
  /// Day and slot both come from `intent.createdAt`, the server's stamp for when
  /// the meal was reported (the intent expires after 1 h, so a 23:50 dinner
  /// applied at 00:10 still lands on the evening it was eaten). The payload
  /// `date` is ignored: the server refuses any date but today before an intent
  /// exists (`logMealByText.ts`).
  ///
  /// No usage counter: the server's food-text cap (migration 129) counts only
  /// `food_text_analysis` rows, and this parse runs inside a chat call, which
  /// the chat limit already counts. A client increment here drifted below the
  /// server's number (OI-493 D8).
  Future<ToolExecutionResult> _executeLogMealByText(ToolIntent intent) async {
    final p = intent.payload;
    final description = p['original_description'] as String?;
    final foodName = p['food_name'] as String?;
    if (description == null || foodName == null || foodName.trim().isEmpty) {
      return const ToolExecutionResult.failure(
          'Invalid log_meal_by_text intent payload.');
    }
    // OI-348 Landing 3b: the one override parse, shared with the tool card so
    // the total it shows is the total stored (never casts).
    final overrides = coachToolOverrides(p);
    final totalCal = overrides.cals;
    final protein = overrides.protein;

    try {
      final result = await CoachMealLog.write(
        at: intent.createdAt,
        mealType: coachMealTypeOf(p),
        items: coachItemsFromParsedMeal(p),
        overrideTotalCals: totalCal,
        overrideTotalProtein: protein,
      );
      if (!result.success) {
        throw StateError(result.errorMessage ?? 'logMeal failed');
      }
      return ToolExecutionResult.success(data: {
        'log_id': result.logKey,
        'food_name': foodName,
        'total_calories': totalCal,
      });
    } catch (e, stack) {
      debugPrint('[ToolDispatcher] log_meal_by_text failed: $e\n$stack');
      final errStr = e.toString();
      final clipped = errStr.length > 500 ? errStr.substring(0, 500) : errStr;
      unawaited(ErrorTelemetry.logEvent(
          'tool_dispatch_log_meal_by_text_failed',
          message: clipped));
      return const ToolExecutionResult.failure('Could not log that meal.');
    }
  }

  bool _isNutritionIntent(String type) {
    // Keep this list in sync with the nutrition family handlers above.
    // Only log_meal_by_text remains a write tool (adjust_caloric_target +
    // prelog removed 2026-05-31 — derive-only tool surface; suggestMeal is
    // read-only with no dispatcher entry).
    return type == 'log_meal_by_text';
  }

  /// C5 — serializes coach_memory read-modify-writes. Two intent cards from
  /// one multi-intent turn can execute concurrently (each card guards only
  /// itself); without this lock one injury append was lost.
  static Future<void> _coachMemoryLock = Future<void>.value();

  @visibleForTesting
  Future<void> appendInjuryToCoachMemoryForTest(
          String bodyPart, String severity) =>
      _appendInjuryToCoachMemory(bodyPart, severity);

  Future<void> _appendInjuryToCoachMemory(
      String bodyPart, String severity) async {
    final prev = _coachMemoryLock;
    final completer = Completer<void>();
    _coachMemoryLock = completer.future;
    await prev;
    try {
      final box = HiveService.instance.coachBox;
      final raw = box.get('coach_memory');
      final mem = raw is Map
          ? Map<String, dynamic>.from(raw)
          : <String, dynamic>{};

      final existing = mem['injuries'];
      final injuries = existing is List
          ? existing
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[];

      injuries.add({
        'part': bodyPart,
        'severity': severity,
        'since': DateTime.now().toIso8601String().split('T').first,
      });

      mem['injuries'] = injuries;
      await box.put('coach_memory', mem);
      // pushSnapshot fires after this in the dispatcher's outer flow; the
      // snapshot path can opt to forward the injury delta to server-side
      // coach_memory in a future change.
    } finally {
      completer.complete();
    }
  }

  // ---------------- helpers ----------------

  void _invalidateNutritionProviders(Ref ref) {
    // Mirrors FoodLogNotifier.logFood's invalidation set so nutrition writes
    // from the AI coach refresh the same screens (Home nutrition snapshot +
    // Nutrition tab daily/weekly grids) as a manual food log.
    try {
      ref.invalidate(dailyNutritionProvider);
    } catch (e, st) {
      debugPrint('[tool_dispatcher] invalidate dailyNutritionProvider failed: $e\n$st');
    }
    try {
      ref.invalidate(weeklyNutritionProvider);
    } catch (e, st) {
      debugPrint('[tool_dispatcher] invalidate weeklyNutritionProvider failed: $e\n$st');
    }
    try {
      ref.invalidate(nutritionSummaryProvider);
    } catch (e, st) {
      debugPrint('[tool_dispatcher] invalidate nutritionSummaryProvider failed: $e\n$st');
    }
    try {
      ref.invalidate(recentFoodLogsProvider);
    } catch (e, st) {
      debugPrint('[tool_dispatcher] invalidate recentFoodLogsProvider failed: $e\n$st');
    }
    // audit-fixwave 2026-07-02 / F13 — the adjust_caloric_target tool (which
    // wrote a target_override_<date> key) was REMOVED 2026-05-31 (derive-only
    // surface, ADR-0012). This macro-target invalidation is retained defensively
    // so the override-aware readers (profile MY TARGETS card, diet plan screen)
    // re-read after a nutrition change; harmless when no override exists.
    try {
      ref.invalidate(macroTargetsProvider);
    } catch (e, st) {
      debugPrint('[tool_dispatcher] invalidate macroTargetsProvider failed: $e\n$st');
    }
    // C4 — refresh the "X remaining" read the manual path refreshes
    // (food_logger_section.dart). Since OI-493 the coach meal path no longer
    // increments featureAiTextLogPro (the server never charged it), so this
    // is a plain refresh, kept harmless.
    try {
      ref.invalidate(aiTextLogRemainingProvider);
    } catch (e, st) {
      debugPrint(
          '[tool_dispatcher] invalidate aiTextLogRemainingProvider failed: $e\n$st');
    }
  }

  void _invalidateProfileProviders(Ref ref) {
    // switch_goal mutates userBox['profile']['primary_goal']. Refresh the
    // profile readers so MY TARGETS card, header chip, and any goal-derived
    // UI re-read the new value immediately. Each call is independently
    // try/caught so one missing provider doesn't block the rest.
    try {
      ref.invalidate(userProfileProvider);
    } catch (e, st) {
      debugPrint('[tool_dispatcher] invalidate userProfileProvider failed: $e\n$st');
    }
    try {
      ref.invalidate(userStatsProvider);
    } catch (e, st) {
      debugPrint('[tool_dispatcher] invalidate userStatsProvider failed: $e\n$st');
    }
  }

  void _invalidateWorkoutProviders(Ref ref) {
    // docs/architecture/sync.md: the shared workout batch, each entry guarded.
    invalidateWorkoutSurfaces(ref.invalidate, source: 'tool_dispatcher');
  }


  String _todayDateString() => istTodayStr();

  /// Unit 1 — parses an IST `yyyy-MM-dd` date-key into a UTC-midnight DateTime
  /// that every WorkoutWriteService seam's internal `istDateStr` (toUtc + 5:30)
  /// round-trips back to the SAME calendar day on ANY host timezone. Returns
  /// null on a malformed string. Mirrors `ai_snapshot_builder`'s split so the
  /// log write, exlog read, completion write, and schedule read all key off one
  /// identical `schedule_<dateStr>` — no east-of-IST double-shift drift.
  DateTime? _utcDateFromIstDateStr(String dateStr) =>
      utcDateOfIstDateStr(dateStr);

  /// 7c2e91: one offered change that was not made, recorded twice: [detail]
  /// (developer text) under `partial_errors` for telemetry, and a reason code
  /// under `not_applied` for the user (`tool_outcome.dart` is its one reader).
  /// [date] is the IST day the preview showed the change on; for a reschedule
  /// it is the workout's ORIGINAL day and [to] the day it was going to. The
  /// two lists always grow together.
  void _gap(
    List<String> errors,
    List<Map<String, dynamic>> notApplied, {
    required String date,
    required String reason,
    required String detail,
    String? to,
  }) {
    errors.add(detail);
    notApplied.add(ToolNotApplied(date: date, reason: reason, to: to).toMap());
  }

  /// 7c2e91: writes one coach schedule row for the IST day [istDate] and
  /// answers with the write's own result: null when the row was written, else
  /// the reason code and the developer text. The instant handed to the write
  /// service is UTC midnight of that day ([utcDateOfIstDateStr]), never
  /// `DateTime.parse` (device-local midnight: the previous IST day on a device
  /// east of IST).
  Future<({String reason, String detail})?> _putCoachRow({
    required String istDate,
    required Map<String, dynamic> entry,
  }) async {
    final day = utcDateOfIstDateStr(istDate);
    if (day == null) {
      return (
        reason: NotAppliedReason.invalidDate,
        detail: '$istDate: invalid date',
      );
    }
    final written = await WorkoutWriteService.instance.upsertScheduled(
      date: day,
      entry: entry,
      source: WriteSource.aiCoach,
    );
    if (written.success) return null;
    return (
      reason: NotAppliedReason.writeFailed,
      detail: '$istDate: write failed: ${written.errorMessage}',
    );
  }

  /// How a list-applying handler's FAILURE sentence starts (the days and
  /// reasons follow, from `tool_outcome.dart`). Kept beside [_settle], which
  /// logs the handler's `_failed` event on the line before it returns one.
  static const Map<String, String> _failureLead = <String, String>{
    'reschedule_week': 'Could not move any workouts',
    'generate_hotel_workout': 'Could not generate any workouts',
    'regenerate_plan_block': 'Could not regenerate plan',
    'switch_goal': 'Could not switch goal',
    'schedule_template': 'Could not schedule any dates',
    'modify_workout_for_injury': 'Could not modify any workouts',
  };

  /// 7c2e91 / b3d5f8: the ONE place a list-applying handler decides its
  /// result. **Failure means nothing changed.**
  ///   - nothing left out                      -> success, today's exact data;
  ///   - nothing done AND nothing else changed -> failure, in the user's words;
  ///   - anything changed                      -> success carrying
  ///     `not_applied` (and `partial_errors`), so execute() runs its refresh,
  ///     sync and dispatched-stamp tail and the screens show what was left out.
  /// [changedOtherState] is the handler's own knowledge that rows changed
  /// outside [done] (a sweep, the goal write, a move that copied a day but
  /// could not clear the old one).
  ToolExecutionResult _settle({
    required String type,
    required List<Map<String, dynamic>> done,
    required List<String> errors,
    required List<Map<String, dynamic>> notApplied,
    required String failedEvent,
    Map<String, dynamic> extra = const <String, dynamic>{},
    bool changedOtherState = false,
  }) {
    final doneKey = kToolDoneListKey[type]!;
    if (notApplied.isEmpty) {
      // OI-538 Landing 3c: an empty, gap-free success changed nothing at all
      // (an empty or all-`keep` reshuffle, an empty hotel plan). The flag is
      // the ONE rule the card's executed line and the coach's record read
      // (`executedMessageFor`, `CoachActionLog`); every other result keeps
      // today's exact data.
      return ToolExecutionResult.success(data: {
        doneKey: done,
        ...extra,
        if (done.isEmpty && !changedOtherState) kNothingChangedKey: true,
      });
    }
    final aggregated = errors.join('; ');
    final clipped =
        aggregated.length > 500 ? aggregated.substring(0, 500) : aggregated;
    if (done.isEmpty) {
      // The whole list went wrong: the existing per-tool event, also when
      // something else changed and the result is a success.
      unawaited(ErrorTelemetry.logEvent(failedEvent, message: clipped));
    }
    if (done.isEmpty && !changedOtherState) {
      final gaps = <ToolNotApplied>[
        for (final entry in notApplied) ?ToolNotApplied.tryParse(entry),
      ];
      return ToolExecutionResult.failure(
          failureText(_failureLead[type] ?? 'Nothing was changed', gaps));
    }
    unawaited(ErrorTelemetry.logEvent('tool_dispatch_${type}_partial',
        message: clipped));
    return ToolExecutionResult.success(data: {
      doneKey: done,
      ...extra,
      'partial_errors': errors,
      'not_applied': notApplied,
    });
  }

  /// The `not_applied` reason for a template day the service refused.
  String _templateRejectionReason(AssignTemplateRejectionReason reason) {
    switch (reason) {
      case AssignTemplateRejectionReason.alreadyCompleted:
        return NotAppliedReason.completed;
      case AssignTemplateRejectionReason.templateMissing:
        return NotAppliedReason.templateMissing;
      case AssignTemplateRejectionReason.writeFailed:
        return NotAppliedReason.writeFailed;
    }
  }

  /// The `not_applied` reason for an injury swap [SwapExerciseException.code].
  String _injurySwapReason(String code) {
    switch (code) {
      case 'write_failed':
        return NotAppliedReason.writeFailed;
      case 'workout_moved':
        return NotAppliedReason.rescheduledElsewhere;
      default:
        return NotAppliedReason.swapFailed;
    }
  }

  String? _resolveExerciseName(String exerciseId) =>
      coachExerciseNameForId(exerciseId);

  /// One sentence for a moved AND a dropped day, for both mappers below.
  static const String _noLongerOnThatDay =
      'That workout is no longer on that day.';

  /// The user's words for a refused swap. Public for its test: the handler's
  /// own terminal-row guard (a `ConcurrentEditException`) runs before the
  /// service, so `workout_moved` reaches this only when the row changes
  /// between that guard and the service's read (B-pass delta F2).
  @visibleForTesting
  static String swapExerciseErrorMessage(SwapExerciseException e) {
    switch (e.code) {
      case 'no_schedule':
        return 'No workout scheduled for today.';
      case 'exercise_not_in_workout':
        return "That exercise isn't in today's workout.";
      case 'exercise_not_found':
        return "I couldn't find the replacement exercise in your library.";
      case 'workout_completed':
        return "Today's workout is already done — edit it from the Train screen instead.";
      case 'exercise_already_in_workout':
        return "That exercise is already in today's workout. Pick a different one.";
      case 'workout_moved':
        return _noLongerOnThatDay;
      case 'write_failed':
        return "Couldn't save that change. Try again.";
      default:
        return e.message;
    }
  }

  String _shortenWorkoutErrorMessage(ShortenDayException e) {
    switch (e.code) {
      case 'no_schedule':
        return 'No workout scheduled for that day.';
      case 'workout_completed':
        return "Workout already done — can't shorten.";
      case 'target_too_low':
        return 'Target time is too short — even basic compound work needs more time.';
      case 'workout_moved':
        return _noLongerOnThatDay;
      case 'write_failed':
        return "Couldn't save that change. Try again.";
      default:
        return e.message;
    }
  }
}


/// The name a coach `log_set` id stands for: a library row's, then a custom
/// row's (by key, then by its nested `id`), else null (the id is then used as
/// the name). Top-level so the Log workout sheet resolves a row to exactly
/// the name the dispatcher will log under (OI-693). Reads `exerciseBox` and
/// `customBox` unguarded: a caller outside a signed-in session guards it.
String? coachExerciseNameForId(String exerciseId) {
  final libBox = HiveService.instance.exerciseBox;
  final customBox = HiveService.instance.customBox;

  final lib = libBox.get(exerciseId);
  if (lib is Map) {
    final n = lib['name'];
    if (n is String && n.isNotEmpty) return n;
  }

  final custom = customBox.get(exerciseId);
  if (custom is Map) {
    final n = custom['name'];
    if (n is String && n.isNotEmpty) return n;
  }

  // Fallback: scan customBox for exercises whose nested 'id' matches
  // (custom items are stored under different keys like
  // 'custom_exercise_<ts>').
  for (final key in customBox.keys) {
    final v = customBox.get(key);
    if (v is Map && v['id'] == exerciseId) {
      final n = v['name'];
      if (n is String && n.isNotEmpty) return n;
    }
  }
  return null;
}
