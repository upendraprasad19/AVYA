// AS3a: the proposals open today. Plan
// docs/plans/athlete-state-as3a-proposals.md, D5; who gets which, and the
// stopped ones: docs/plans/athlete-state-as3b2-pro-key.md.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/constants/fitness_goals.dart';
import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/target_history_service.dart';
import 'package:icanbefitter/core/utils/burn_correction_rule.dart';
import 'package:icanbefitter/core/utils/clock_text.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show calendarWeekProvider;
import 'package:icanbefitter/features/nutrition/providers/diet_plan_provider.dart'
    show dietPlanProvider, dietPlanRequestProvider;
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart'
    show nutritionHistoryProvider, recentNutritionDays;
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart'
    show macroTargetsProvider;
import 'package:icanbefitter/features/nutrition/repositories/nutrition_repository.dart';
import 'package:icanbefitter/features/nutrition/services/curated_diet_plan_generator.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_flags.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart'
    show
        foodNameKey,
        kGoodLoggingDaysAskPerWeek,
        loggingConsistency,
        mondayOfDayKey;
import 'package:icanbefitter/features/nutrition/services/protein_meal.dart';
import 'package:icanbefitter/features/nutrition/services/usual_foods_for_plan.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/chosen_training_days.dart'
    show kProposalValueKey;
import 'package:icanbefitter/features/train/services/put_last_exercises.dart';
import 'package:icanbefitter/features/train/services/session_length.dart';
import 'package:icanbefitter/features/train/services/session_length_reader.dart';
import 'package:icanbefitter/features/train/services/swapped_away.dart';
import 'package:icanbefitter/features/train/services/swapped_away_reader.dart';
import 'package:icanbefitter/features/train/services/training_days_mover.dart';
import 'package:icanbefitter/features/train/services/training_days_proposal.dart';
import 'package:icanbefitter/features/train/services/training_pattern.dart';
import 'package:icanbefitter/features/train/services/usual_start.dart';
import 'package:icanbefitter/features/train/services/usual_start_reader.dart';
import 'package:icanbefitter/features/train/services/volume_step.dart';
import 'package:icanbefitter/features/train/services/volume_step_accepts.dart';
import 'package:icanbefitter/features/train/services/volume_step_reader.dart';
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/lift_progress_reader.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_generator.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/session_budget.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../services/burn_correction.dart';
import '../services/burn_correction_accepts.dart';
import '../services/burn_proposal.dart';
import '../services/notification_prefs_repository.dart';
import '../services/pace_proposal.dart';
import '../services/proposal_catalogue.dart';
import '../services/proposal_decision_store.dart';
import '../services/proposal_engine.dart';
import '../services/reminder_time_flag.dart';
import 'card_rights_provider.dart';
import 'daily_burn_provider.dart';
import 'goal_forecast_provider.dart';
import 'own_logs_back.dart';
import 'profile_provider.dart' show userProfileProvider;
import 'proposal_decisions_provider.dart';

/// What the rules raise today, before the user's tier and decisions are asked.
/// Each landing that brings a rule adds it here.
final proposalCandidatesProvider =
    Provider.autoDispose<List<Proposal>>((ref) => [
          ?ref.watch(burnCandidateProvider),
          ?ref.watch(paceCandidateProvider),
          ?ref.watch(proteinMealCandidateProvider),
          ?ref.watch(usualFoodsCandidateProvider),
          ?ref.watch(trainingDaysCandidateProvider),
          ?ref.watch(sessionLengthCandidateProvider),
          ?ref.watch(volumeStepCandidateProvider),
          ?ref.watch(swapAwayCandidateProvider),
          ?ref.watch(reminderTimeCandidateProvider),
        ]);

/// Whether a rule over the user's own logs may raise [code] now. A free user's
/// logs are not walked for a card they cannot get.
bool _mayAsk(Ref ref, ProposalCode code) =>
    availableTo(code, ref.watch(cardRightsProvider)) &&
    (_fromSessions.contains(code)
        ? ownSessionsAreBack(ref)
        : ownLogsAreBack(ref));

/// The rules that count from the stored sessions alone. T3 reads them too and
/// asks more: no card for a muscle with a logged day that has no stored session
/// (`muscleDoneShort`).
const _fromSessions = {ProposalCode.t2, ProposalCode.t4, ProposalCode.r1};

/// The required places of a day that the usual foods must fill at once before
/// the card comes: from four on a plan holds 1.25 to 5.3 times as many of them
/// (measured, docs/plans/athlete-state-as4b2-usual-foods.md).
const int kUsualFoodsMinPlaces = 4;

/// N2 and N5, the calorie target the user's own logs ask for (AS4a-4, plan
/// docs/plans/athlete-state-as4a4-burn-cards.md, D4). The reading behind it
/// changes once a week; the day decides when a card may come again. Where they
/// ask for none because the log is too thin: N6 (AS4a-5).
final burnCandidateProvider = Provider.autoDispose<Proposal?>((ref) {
  if (!_mayAsk(ref, ProposalCode.n5)) return null;
  // Whose free change is used and whose target stands on the formula can get
  // none of the three: their logs are not read for one.
  if (!availableTo(ProposalCode.n2, ref.watch(cardRightsProvider)) &&
      !ref.watch(userProfileProvider.select(hasBurnCorrection))) {
    return null;
  }
  ref.watch(calendarWeekProvider
      .select((w) => w.where((d) => d.isToday).firstOrNull?.date));
  final decisions = ref.watch(proposalDecisionsProvider);
  try {
    final today = istTodayStr();
    if (calorieCardRests(ProposalCode.n5, decisions, today)) return null;
    final view = ref.watch(dailyBurnProvider);
    // Nothing is suggested from the logs of somebody who eats very little.
    final burn = view != null && view.tooLow ? null : view;
    final p = burnProposalOf(
      ref.watch(userProfileProvider),
      reading: burn?.reading,
      lastWeeks: burn?.lastWeeks,
      kg: ref.watch(goalForecastProvider.select((v) => v?.weightKg)),
      floorKcal: view?.floorKcal ?? 0,
      now: nowWall(),
      bodyFatCalcDisabled:
          HiveService.instance.configBox.get('disable_bodyfat_calc') == true,
    );
    // The ask rests as long as a new target does, never the shorter way back.
    if (calorieCardRests(p?.code ?? ProposalCode.n2, decisions, today)) {
      return null;
    }
    if (p == null) return _askToLog(ref, burn);
    // Nobody is asked to eat less while their lifts fall (AS8b).
    // Nor while the log could not be read for it.
    if (p.lower) {
      final lifts = ref.watch(fallenLiftsProvider);
      if (!lifts.read || lifts.fell != null) return null;
    }
    return _calories(p, burn, today,
        pro: ref.watch(cardRightsProvider).pro,
        halfOnly: lastAnswerTo(p.code, decisions)?.kind ==
            ProposalDecisionKind.tooMuch);
  } catch (e, st) {
    debugPrint('[burnCandidateProvider] $e');
    unawaited(
        ErrorTelemetry.recordNonFatal(e, st, reason: 'burn_candidate'));
    return null;
  }
});

/// `fell`: the lifts that fell, when they are most of those the log can judge
/// (AS8b). `read` is false when the log is not back or could not be read: that
/// is no answer, and each reader takes its own safe side. It follows the
/// calendar week, as every workout write makes a new one.
final fallenLiftsProvider = Provider.autoDispose<
    ({bool read, ({int fell, int of})? fell})>((ref) {
  if (!ownLogsAreBack(ref)) return (read: false, fell: null);
  ref.watch(calendarWeekProvider);
  try {
    return (
      read: true,
      fell: liftsFell(
          liftsProgress(HiveService.instance.workoutBox, istTodayStr()).values),
    );
  } catch (e, st) {
    debugPrint('[fallenLiftsProvider] $e');
    unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'fallen_lifts'));
    return (read: false, fell: null);
  }
});

/// N7, a slower pace when the lifts fall in a deficit (AS8b, plan
/// docs/plans/slower-pace-card.md).
final paceCandidateProvider = Provider.autoDispose<Proposal?>((ref) {
  if (!_mayAsk(ref, ProposalCode.n7)) return null;
  // The day ends the rest.
  ref.watch(calendarWeekProvider
      .select((w) => w.where((d) => d.isToday).firstOrNull?.date));
  final decisions = ref.watch(proposalDecisionsProvider);
  final profile = ref.watch(userProfileProvider);
  try {
    final today = istTodayStr();
    if (calorieCardRests(ProposalCode.n7, decisions, today)) return null;
    final trend = ref.watch(goalForecastProvider.select((v) => v?.trend));
    final kg = trend?.nowKg;
    if (trend == null || kg == null) return null;
    // A change by hand, in Edit Profile, needs the same time to show. Without
    // the history nobody can say that there was none.
    if (HiveService.instance.configBox.get(TargetHistoryService.killSwitch) ==
            true ||
        TargetHistoryService.movedAfter(
            DaySwapRules.addDays(today, -returnDaysOf(ProposalCode.n7)),
            TargetHistoryService.read(),
            kcal: (kPaceMovedKcalPerKg * kg).round())) {
      return null;
    }
    final p = paceProposalOf(
      profile,
      trend: trend,
      now: nowWall(),
      bodyFatCalcDisabled:
          HiveService.instance.configBox.get('disable_bodyfat_calc') == true,
    );
    // The lifts last: they cost a walk over the logged workouts.
    final lifts = p == null ? null : ref.watch(fallenLiftsProvider).fell;
    if (p == null || lifts == null) return null;
    return Proposal(
      code: ProposalCode.n7,
      key: 'n7:${p.to}',
      reason: ProposalCopy.n7Reason(fell: lifts.fell, of: lifts.of),
      fullChange: ProposalCopy.n7Change(
          pace: paceNameOf(p.to),
          was: paceNameOf(p.from),
          from: p.caloriesBefore,
          to: p.caloriesAfter),
      askLabel: ProposalCopy.n7Ask,
      note: ProposalCopy.n7Note,
      payload: {
        kProposalValueKey: p.to,
        kWasPaceKey: p.from,
        'fell': lifts.fell,
        'of': lifts.of,
        'kcal_before': p.caloriesBefore,
        'kcal_after': p.caloriesAfter,
      },
    );
  } catch (e, st) {
    debugPrint('[paceCandidateProvider] $e');
    unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'pace_candidate'));
    return null;
  }
});

/// N6 (AS4a-5, plan docs/plans/athlete-state-as4a5-ask-to-log.md). It changes
/// nothing, so its payload is empty and the rest after a calorie change does not
/// count it.
Proposal? _askToLog(Ref ref, DailyBurnView? burn) {
  if (burn == null || !_mayAsk(ref, ProposalCode.n6)) return null;
  final due = logAskDue(
    notMoving: ref.watch(goalForecastProvider
        .select((v) => v?.forecast.kind == ForecastKind.notMoving)),
    reading: burn.reading,
    // One answer, so a meal that changes nothing in it builds nothing again.
    asAsked: ref.watch(nutritionHistoryProvider.select((h) => logsAsAsked(
        loggingConsistency([for (final j in h.days) j.day], h.todayKey)
            .weeks))),
  );
  if (!due) return null;
  return Proposal(
    code: ProposalCode.n6,
    key: 'n6',
    reason: ProposalCopy.n6Reason,
    fullChange: ProposalCopy.n6Change(
        days: kGoodLoggingDaysAskPerWeek, weeks: kLogAskWeeks),
    askLabel: ProposalCopy.n6Ask(kGoodLoggingDaysAskPerWeek),
    note: ProposalCopy.n6Note,
  );
}

/// [halfOnly]: the last one was "too much", so only the half of the step is
/// offered, where there is one.
Proposal _calories(BurnProposal p, DailyBurnView? view, String today,
    {required bool pro, required bool halfOnly}) {
  int fifties(num kcal) => (kcal / 50).round() * 50;
  final reading = p.why == BurnProposalWhy.logs ? view!.reading : null;
  final burn = p.burnKcal;
  final half = p.gentle;
  final onlyHalf = halfOnly && half != null;
  final (pct, full) = onlyHalf ? (p.gentlePct!, half) : (p.pct, p.full);
  final gentle = onlyHalf ? null : half;
  final from = full.caloriesBefore!;
  Map<String, dynamic> payload(int pct, BurnCorrectionChange change) => {
        kProposalValueKey: pct,
        kCorrectionBasisKey: change.patch[kBurnCorrectionBasisKey],
        kWasPctKey: change.was?.pct ?? 0,
        kWasBasisKey: change.was?.basis,
        'kcal_before': from,
        'kcal_after': change.caloriesAfter,
        'why': p.why.name,
        'window_days': ?reading?.windowDays,
      };
  return Proposal(
    code: p.code,
    key: '${p.code.name}:${reading?.asOfKey ?? mondayOfDayKey(today)}:$pct',
    reason: reading == null
        ? ProposalCopy.calorieNotForThem
        : ProposalCopy.calorieReason(
            weeks: (reading.windowDays / 7).round(),
            higher: p.lower,
            burn: burn! < view!.floorKcal ? null : fifties(burn),
            assumed: p.assumedKcal < view.floorKcal
                ? null
                : fifties(p.assumedKcal)),
    fullChange: ProposalCopy.calorieChange(from, full.caloriesAfter,
        least: full.floorHeld),
    gentleChange: gentle == null
        ? null
        : ProposalCopy.calorieChange(from, gentle.caloriesAfter,
            least: gentle.floorHeld),
    askLabel:
        gentle == null ? ProposalCopy.calorieAsk(full.caloriesAfter) : null,
    note: ProposalCopy.calorieNote(
        lower: p.lower, free: !pro && needsWeeklyCheck(p.code)),
    payload: payload(pct, full),
    gentlePayload: gentle == null ? null : payload(p.gentlePct!, gentle),
  );
}

/// N4, diet plans from the foods you eat often (AS4b-2, plan as above, D4). The
/// foods come from the days before today, so it follows the day, not each meal.
final usualFoodsCandidateProvider = Provider.autoDispose<Proposal?>((ref) {
  if (!DietPlanFlags.curatedEnabled || !_mayAsk(ref, ProposalCode.n4)) {
    return null;
  }
  ref.watch(calendarWeekProvider
      .select((w) => w.where((d) => d.isToday).firstOrNull?.date));
  final (:foodType, :request) = ref.watch(dietPlanRequestProvider);
  final decisions = ref.watch(proposalDecisionsProvider);
  try {
    if (usualFoodsOn(decisions) ||
        heldBack(ProposalCode.n4, decisions, istTodayStr())) {
      return null;
    }
    final usual = usualFoodsFor(foodType, request);
    if (!usual.enough) return null;
    final places = CuratedDietPlanGenerator.instance.usualPlaces(
        foodType: foodType,
        strategy: request.strategy,
        carbTarget: request.carbTarget,
        usualFoods: usual.ids);
    if (places < kUsualFoodsMinPlaces) return null;
    return Proposal(
      code: ProposalCode.n4,
      key: kUsualFoodsKey,
      reason: ProposalCopy.n4Reason(
          [for (final n in usual.names.take(3)) foodNameKey(n)]),
      fullChange: ProposalCopy.n4Change,
      askLabel: ProposalCopy.n4Ask,
    );
  } catch (e, st) {
    debugPrint('[usualFoodsCandidateProvider] $e');
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'usual_foods_candidate'));
    return null;
  }
});

/// N3, more protein in the diet plans at the meal that is short of it (AS4b-3,
/// plan docs/plans/athlete-state-as4b3-protein-meal.md, D1). Like N4 it follows
/// the day, not each meal.
final proteinMealCandidateProvider = Provider.autoDispose<Proposal?>((ref) {
  if (!DietPlanFlags.curatedEnabled || !_mayAsk(ref, ProposalCode.n3)) {
    return null;
  }
  ref.watch(calendarWeekProvider
      .select((w) => w.where((d) => d.isToday).firstOrNull?.date));
  final decisions = ref.watch(proposalDecisionsProvider);
  final target = ref.watch(
      macroTargetsProvider.select((t) => t['protein']?.round() ?? 0));
  try {
    final saved = ref.watch(dietPlanProvider);
    final today = istTodayStr();
    if (heldBack(ProposalCode.n3, decisions, today)) return null;
    final meal = shortMealToPlan(
      recentNutritionDays(
          NutritionRepository.instance.loadHistoryInputs(), today),
      proteinTarget: target,
      savedProtein: {for (final p in saved.values) p.slot: p.protein},
    );
    final on = proteinMealOn(decisions);
    if (meal == null || meal.slot == on) return null;
    return Proposal(
      code: ProposalCode.n3,
      key: proteinMealKey(meal.slot),
      reason: ProposalCopy.n3Reason(meal.slot, meal.averageG.round()),
      fullChange: ProposalCopy.n3Change(meal.slot, insteadOf: on),
      askLabel: ProposalCopy.n3Ask,
    );
  } catch (e, st) {
    debugPrint('[proteinMealCandidateProvider] $e');
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'protein_meal_candidate'));
    return null;
  }
});

/// T1, train on the weekdays you really train (AS5b-2, plan
/// docs/plans/athlete-state-as5b2-training-days.md, D1). It follows the
/// calendar week (a new list after every workout write, a plan change and the
/// day rollover; the accept invalidates it) and the days per week.
final trainingDaysCandidateProvider = Provider.autoDispose<Proposal?>((ref) {
  if (!_mayAsk(ref, ProposalCode.t1)) return null;
  ref.watch(calendarWeekProvider);
  final perWeek =
      ref.watch(userProfileProvider.select((p) => p['days_per_week']));
  try {
    final today = istTodayStr();
    final t = trainingDaysProposal(
      pattern: trainingPattern(
          sessionDaysOf(WorkoutRepository.instance.getWorkoutLogs()), today),
      daysPerWeek: perWeek is num ? perWeek.toInt() : 4,
      today: today,
      planEnd: TrainingDaysMover.planEnd(),
      rowOf: TrainingDaysMover.rowOf,
    );
    return t == null ? null : _t1(t);
  } catch (e, st) {
    debugPrint('[trainingDaysCandidateProvider] $e');
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'training_days_candidate'));
    return null;
  }
});

/// T2, shorter workouts for a user who keeps leaving out their last sets
/// (AS5b-3, plan docs/plans/athlete-state-as5b3-session-length.md, D1, D2).
/// Only while the phase was built for the length the profile has now: not after
/// the accept, nor after a change by hand, before the next build.
final sessionLengthCandidateProvider = Provider.autoDispose<Proposal?>((ref) {
  if (!_mayAsk(ref, ProposalCode.t2)) return null;
  ref.watch(calendarWeekProvider);
  final minutes = ref.watch(
      userProfileProvider.select(SessionBudget.initialSessionDuration));
  try {
    final start = TrainingDaysMover.planStart();
    if (start == null || phaseBuiltFor() != minutes) return null;
    final short = shorterPlan(
      phaseSessions(HiveService.instance.workoutBox,
          todayKey: istTodayStr(), planStart: start),
      minutes: minutes,
    );
    if (short == null) return null;
    return Proposal(
      code: ProposalCode.t2,
      key: 't2:$minutes:${short.offer}',
      reason: ProposalCopy.t2Reason(short.sessions,
          planned: short.planned, done: short.done),
      fullChange: ProposalCopy.t2Change(from: minutes, to: short.offer),
      askLabel: ProposalCopy.t2Ask(short.offer),
      payload: {
        kProposalValueKey: short.offer,
        kFromMinutesKey: minutes,
        'sessions': short.sessions,
        'planned': short.planned,
        'done': short.done,
      },
    );
  } catch (e, st) {
    debugPrint('[sessionLengthCandidateProvider] $e');
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'session_length_candidate'));
    return null;
  }
});

/// T4, plan a lift last that the user keeps swapping out (AS5c-1, plan
/// docs/plans/athlete-state-as5c1-swap-card.md, D3). It follows the calendar
/// week and the decisions: the lift asked about longest ago comes last, so a
/// "not now" brings the next one.
final swapAwayCandidateProvider = Provider.autoDispose<Proposal?>((ref) {
  if (!_mayAsk(ref, ProposalCode.t4)) return null;
  ref.watch(calendarWeekProvider);
  final decisions = ref.watch(proposalDecisionsProvider);
  try {
    final repo = ExerciseRepository.instance;
    final user = UserRepository.instance;
    final phase = (user.getProgress()?['current_phase'] as num?)?.toInt() ?? 1;
    final lift = nextToAsk(
      liftsSwappedAway(
        HiveService.instance.workoutBox,
        todayKey: istTodayStr(),
        // The accept works from the next phase on. No stored level: the easiest
        // one, so at most a lift is not asked about.
        level: PlanGenerator.effectiveLevel(
            user.getProfile()?['fitness_experience'] as String? ?? 'beginner',
            phase + 1),
        putLast: putLastById().keys.toSet(),
      ),
      swapAwayAnswers(decisions),
    );
    final name = lift == null ? null : repo.getById(lift.id)?['name'];
    if (lift == null || name is! String) return null;
    return Proposal(
      code: ProposalCode.t4,
      key: swapAwayKeyOf(lift.id),
      reason: ProposalCopy.t4Reason(name, kSwapWindowDays ~/ 7,
          swaps: lift.swaps, done: lift.done),
      fullChange:
          ProposalCopy.t4Change(name, versions: repo.hasLoadedVersion(lift.id)),
      askLabel: ProposalCopy.t4Ask,
      payload: {
        kProposalValueKey: [name],
        kPutLastIdsKey: [lift.id],
        'swaps': lift.swaps,
        'done': lift.done,
      },
    );
  } catch (e, st) {
    debugPrint('[swapAwayCandidateProvider] $e');
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'swap_away_candidate'));
    return null;
  }
});

/// T3, one set a week less for a muscle whose planned sets the user keeps not
/// doing (AS5c-2, plan docs/plans/athlete-state-as5c2-volume-step.md, D3).
final volumeStepCandidateProvider = Provider.autoDispose<Proposal?>((ref) {
  if (!_mayAsk(ref, ProposalCode.t3)) return null;
  ref.watch(calendarWeekProvider);
  // The weekly minimum of the next phase follows both.
  ref.watch(userProfileProvider
      .select((p) => (p['primary_goal'], p['fitness_experience'])));
  final decisions = ref.watch(proposalDecisionsProvider);
  try {
    final user = UserRepository.instance;
    final profile = user.getProfile();
    final phase = (user.getProgress()?['current_phase'] as num?)?.toInt();
    final end = TrainingDaysMover.planEnd();
    if (phase == null || end == null) return null;
    final todayKey = istTodayStr();
    final acceptedOn = lastAcceptedOn(decisions, ProposalCode.t2, todayKey);
    final shorter = afterShorterPlan(acceptedOn,
        planStart: acceptedOn == null ? null : TrainingDaysMover.planStart(),
        todayKey: todayKey);
    if (shorter.wait) return null;
    final short = muscleDoneShort(
      HiveService.instance.workoutBox,
      todayKey: todayKey,
      firstDay: shorter.from,
      nextPhase: phase + 1,
      leastWeeklySets: SessionBudget.weeklyBand(
        FitnessGoals.of(profile?['primary_goal'] as String? ?? 'general_fitness')
            .planGoal,
        PlanGenerator.effectiveLevel(
            profile?['fitness_experience'] as String? ?? 'beginner', phase + 1),
      ).bottom,
      inForce: acceptedVolumeSteps(),
      answeredOn: volumeStepAnswers(decisions),
      // The plan's own rows; an earlier phase has another number.
      planDays: () => [
        for (var i = 0; i < 42; i++)
          ?TrainingDaysMover.rowOf(DaySwapRules.addDays(end, -i)),
      ].where((row) => row['phase'] == phase),
    );
    if (short == null) return null;
    return Proposal(
      code: ProposalCode.t3,
      key: volumeStepKeyOf(short.group),
      reason: ProposalCopy.t3Reason(short.group, kStepWindowDays ~/ 7,
          planned: short.planned, done: short.done),
      fullChange: ProposalCopy.t3Change(short.group, kStepHoldDays ~/ 7),
      askLabel: ProposalCopy.t3Ask,
      payload: {
        kProposalValueKey: [short.group],
        kStepKey: -1,
        'planned': short.planned,
        'done': short.done,
      },
    );
  } catch (e, st) {
    debugPrint('[volumeStepCandidateProvider] $e');
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'volume_step_candidate'));
    return null;
  }
});

Proposal _t1(TrainingDaysProposal t) {
  final usual = CaptainsLogCopy.trainingDays(t.days);
  return Proposal(
    code: ProposalCode.t1,
    key: 't1:${t.days.join()}',
    reason: ProposalCopy.t1Reason(
        t.weeks, usual, CaptainsLogCopy.trainingDays(t.before)),
    fullChange: ProposalCopy.t1Change(usual, t.fromMonday,
        leavesWeeks: t.leavesWeeks),
    askLabel: ProposalCopy.t1Ask,
    payload: {
      kProposalValueKey: t.days,
      'before': t.before,
      'from': t.fromMonday,
    },
  );
}

/// Empty when signed out. Follows `calendarWeekProvider` for the IST day (the
/// rollover invalidates it at midnight, as it does for `captainsLogProvider`)
/// and PRO, so a purchase or a lapse shows or hides the cards at once.
/// It does NOT watch the Captain's Log: each rule watches only what it needs.
final proposalsProvider = Provider.autoDispose<List<Proposal>>((ref) {
  final token = ref.watch(authUserIdTokenProvider);
  if (token == '<anon>') return const [];
  ref.watch(calendarWeekProvider);
  final decisions = ref.watch(proposalDecisionsProvider);
  return openProposals(
    // A card this user cannot get is dropped here, before it could take one
    // of the open places.
    candidates: raisable(ref.watch(proposalCandidatesProvider),
        // Read after the watch: every change of the log in the box, the first
        // read of an empty cloud too, rebuilds this provider.
        pulled: ProposalDecisionStore.pulled,
        rights: ref.watch(cardRightsProvider)),
    decisions: decisions,
    todayKey: istTodayStr(),
  );
});

/// The one suggestion Home shows: the first open one, and none once a card was
/// answered today, on this phone or another. The Captain's Log lists the others
/// all the same. The coach says "the card is on your Home screen" of this one.
final homeProposalProvider = Provider.autoDispose<Proposal?>((ref) {
  final first = ref.watch(proposalsProvider).firstOrNull;
  if (first == null ||
      answeredAnyOn(ref.watch(proposalDecisionsProvider), istTodayStr())) {
    return null;
  }
  return first;
});

/// The suggestions the user turned off, of those they can get: to turn one
/// back on must not promise a card that cannot come. The others return to the
/// list with PRO. Signed out, the decisions are empty, and so is this.
final stoppedProposalsProvider =
    Provider.autoDispose<List<ProposalDecision>>((ref) {
  final rights = ref.watch(cardRightsProvider);
  return [
    for (final d in stoppedProposals(ref.watch(proposalDecisionsProvider)))
      if (availableTo(d.code, rights)) d,
  ];
});

/// R1, the usual training time from when the workouts really start (plan
/// docs/plans/athlete-state-r1-usual-start.md, D2). The switch of the reminder
/// has no provider: it is read when the card is built.
final reminderTimeCandidateProvider = Provider.autoDispose<Proposal?>((ref) {
  if (!ReminderTimeFlag.enabled || !_mayAsk(ref, ProposalCode.r1)) return null;
  ref.watch(calendarWeekProvider);
  final stored = ref.watch(
      userProfileProvider.select((p) => clockOf(p['preferred_workout_time'])));
  try {
    if (NotificationPrefsRepository.emissionMap()['workout_reminders']
            ?['enabled'] ==
        false) {
      return null;
    }
    final start = usualStartMinute(recentStarts(
        HiveService.instance.workoutBox,
        todayKey: istTodayStr()));
    if (start == null) return null;
    if (stored != null &&
        clockMinutesBetween(minuteOfClock(stored), start).abs() <
            kUsualTimeApartMinutes) {
      return null;
    }
    final clock = clockOfMinute(start), words = clockWords(clock);
    return Proposal(
      code: ProposalCode.r1,
      key: 'r1:$clock',
      reason: ProposalCopy.r1Reason(words),
      fullChange:
          ProposalCopy.r1Change(stored == null ? null : clockWords(stored)),
      askLabel: ProposalCopy.r1Ask(words),
      payload: {kProposalValueKey: clock, kWasTimeKey: stored},
    );
  } catch (e, st) {
    debugPrint('[reminderTimeCandidateProvider] $e');
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'reminder_time_candidate'));
    return null;
  }
});
