import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/services/weight_photo_flags.dart';
import 'package:icanbefitter/core/services/day_rollover_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/rank_service.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/measurement_flags.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/measurement_flag_provider.dart';
import 'package:icanbefitter/features/profile/providers/card_rights_provider.dart';
import 'package:icanbefitter/features/profile/providers/progress_review_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/goal_change_stamp.dart';
import 'package:icanbefitter/features/profile/services/goal_change_stamp_flag.dart';
import 'package:icanbefitter/features/profile/services/captains_log_flag.dart';
import 'package:icanbefitter/features/profile/services/coach_athlete_state_flag.dart';
import 'package:icanbefitter/features/profile/services/proposals_flag.dart';
import 'package:icanbefitter/features/profile/services/one_forecast_flag.dart';
import 'package:icanbefitter/features/profile/widgets/body_measurements_sheet.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_engine_flags.dart';
import 'package:icanbefitter/features/train/services/log_exercise_flags.dart';
import 'package:icanbefitter/features/dev/simulation_service.dart';
import 'package:icanbefitter/features/ai_coach/services/pattern_detector.dart';
import 'package:icanbefitter/features/dev/learned_next_load_toggle.dart';
import 'package:icanbefitter/features/nutrition/services/learned_diet_plan_flag.dart';
import 'package:icanbefitter/features/profile/services/burn_correction_flag.dart';
import 'package:icanbefitter/features/profile/services/progress_review_flag.dart';
import 'package:icanbefitter/features/profile/services/reminder_time_flag.dart';
import 'package:icanbefitter/features/dev/plan_xls.dart';

/// Debug-only developer panel — fast-forward the IST calendar, run the
/// year-simulation harness, toggle PRO, and inspect rank state without
/// building an APK or waiting real time.
///
/// Reached at `/dev` (the route is registered ONLY when [kDebugMode]). The
/// screen itself ALSO guards against release builds defensively, and the
/// clock override it drives is a no-op in release (see [setTestClock]).
///
/// Audit 2026-05-29 Phase B3 (time travel + rank). Extended 2026-05-31 with
/// the [SimulationService] driver (Simulation + Account cards). Pairs with
/// the injectable clock seam (`ist_date.dart`).
class DevPanelScreen extends ConsumerStatefulWidget {
  const DevPanelScreen({super.key});

  @override
  ConsumerState<DevPanelScreen> createState() => _DevPanelScreenState();
}

class _DevPanelScreenState extends ConsumerState<DevPanelScreen> {
  Duration _offset = Duration.zero;
  String _simStatus = 'idle';
  String? _lastReport;
  SimReport? _lastReportObj;

  @override
  void initState() {
    super.initState();
    // Debug-only deterministic autorun: open `/dev?autorun=lt` (full URL
    // http://host/?autorun=lt#/dev) to drive amar reset → PRO → 910-day sim
    // → Lieutenant → Excel export with ZERO in-app clicking. Added because
    // CanvasKit scroll/drag is unreliable for reaching the below-the-fold
    // sim buttons during automated browser driving. No-op in release and
    // when the flag is absent.
    final auto = Uri.base.queryParameters['autorun'];
    if (kDebugMode && (auto == 'lt' || auto == 'diag')) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _autorunToLt());
    }
  }

  /// Full deterministic journey to Lieutenant + plan export, logged to the
  /// console (debugPrint) so the run is observable without the UI.
  Future<void> _autorunToLt() async {
    if (!kDebugMode) return;
    if (SimulationService.instance.isBusy) {
      debugPrint('[autorun] aborted — a sim is already in flight');
      return;
    }
    debugPrint('[autorun] === Lieutenant journey START ===');
    // The deep-link to /dev can mount this screen before Supabase finishes
    // init (the normal session bootstrap runs in the restore flow we skip).
    // Wait for the auth session + open the user-scoped Hive boxes so
    // resetJourney's box access succeeds (otherwise it throws on userBox).
    debugPrint('[autorun] waiting for Supabase session…');
    for (var i = 0; i < 120; i++) {
      if (SupabaseService.instance.currentUser != null) break;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    await HiveUserSession.ensureOpenedForCurrentSession();
    if (SupabaseService.instance.currentUser == null) {
      debugPrint('[autorun] ABORT — no Supabase session after 60s wait');
      return;
    }
    debugPrint('[autorun] session ready (${HiveUserSession.currentOwnerFullId})');
    // Pause subscription server-refresh NOW (before grant): the sim user has no
    // real subscriptions row, so an un-paused refresh would downgrade the
    // dev-granted PRO before the sim loop even starts. Cleared by
    // SimulationService.run's finally. (Debug-only.)
    SubscriptionService.pausedForSimulation = true;
    debugPrint('[autorun] reset journey (day-0)…');
    await SimulationService.instance.resetJourney(ref);
    debugPrint('[autorun] grant PRO (10-yr sim window)…');
    await _grantPro();
    // diag mode = short 49-day run (covers the Phase 1→2 transition at ~day 28)
    // for fast root-causing; lt mode = full 910-day journey to Lieutenant.
    final isDiag = Uri.base.queryParameters['autorun'] == 'diag';
    final days = isDiag ? 49 : 910;
    debugPrint('[autorun] sim $days days (adherence 0.99)…');
    if (!mounted) return;
    setState(() => _simStatus = 'autorun: simulating $days days…');
    var lastLogged = 0;
    final report = await SimulationService.instance.run(
      ref: ref,
      days: days,
      adherence: 0.99,
      onProgress: (line) {
        // Throttle: log roughly every 28 simulated days.
        final m = RegExp(r'Day (\d+)/').firstMatch(line);
        final d = m == null ? 0 : int.tryParse(m.group(1) ?? '0') ?? 0;
        if (d - lastLogged >= 28 || d == days) {
          lastLogged = d;
          debugPrint('[autorun] $line');
        }
      },
    );
    if (!mounted) return;
    _lastReportObj = report;
    setState(() {
      _simStatus = 'autorun done — ${istTodayStr()}';
      _lastReport = report.summarize();
    });
    debugPrint('[autorun] === sim done ===');
    debugPrint('[autorun] ${report.summarize().replaceAll("\n", " | ")}');
    debugPrint('[autorun] captured ${report.capturedPhases.length} phase plans');
    if (report.capturedPhases.isEmpty) {
      debugPrint('[autorun] WARNING: no captured phases — export skipped');
      return;
    }
    final fname = 'amar_plans_to_lt_${istTodayStr()}.xls';
    downloadPlansXls(fname, report.capturedPhases);
    debugPrint('[autorun] export triggered → $fname (browser download)');
    debugPrint('[autorun] === Lieutenant journey COMPLETE ===');
  }

  void _applyOffset() {
    if (_offset == Duration.zero) {
      resetTestClock();
    } else {
      setTestClock(() => DateTime.now().add(_offset));
    }
    setState(() {});
  }

  void _addDays(int days) {
    _offset += Duration(days: days);
    _applyOffset();
  }

  void _resetClock() {
    _offset = Duration.zero;
    _applyOffset();
  }

  Future<void> _reevaluateRank() async {
    await RankService.instance.evaluateAndPromote();
    if (!mounted) return;
    setState(() {});
    _toast('Rank re-evaluated');
  }

  // ── Simulation ──────────────────────────────────────────────────

  void _resetSim() {
    SimulationService.instance.resetCursor(ref);
    setState(() {
      _simStatus = 'cursor reset to day 0';
      _lastReport = null;
    });
  }

  Future<void> _resetJourney() async {
    setState(() => _simStatus = 'resetting journey…');
    await SimulationService.instance.resetJourney(ref);
    if (!mounted) return;
    setState(() {
      _simStatus = 'journey reset — SD2 / free / Phase 1 wk1';
      _lastReport = null;
    });
    _toast('Journey reset to day-0 baseline');
  }

  Future<void> _runSim(int days, {Set<int> skipIsoWeekdays = const {}}) async {
    if (SimulationService.instance.isBusy) return;
    setState(() => _simStatus = 'running $days days…');
    final report = await SimulationService.instance
        .run(ref: ref, days: days, skipIsoWeekdays: skipIsoWeekdays);
    if (skipIsoWeekdays.isNotEmpty) {
      // OI-390 U6 recipe: the full insight list, in case the top-5 notice cap
      // crowds the day-of-week notice out of coach_notices.
      for (final i in PatternDetector.instance.analyze()) {
        debugPrint('[sim-dow] ${i.patternId} ${i.severity.name}: ${i.coachNotice}');
      }
    }
    if (!mounted) return;
    setState(() {
      _simStatus = 'done — clock now at ${istTodayStr()}';
      _lastReport = report.summarize();
      _lastReportObj = report;
    });
    _toast('Simulated $days days');
  }

  void _exportPlans() {
    final r = _lastReportObj;
    if (r == null || r.capturedPhases.isEmpty) {
      _toast('No captured plans — run a sim first');
      return;
    }
    downloadPlansXls('amar_plans_to_lt_${istTodayStr()}.xls', r.capturedPhases);
    _toast('Exported ${r.capturedPhases.length} phase plans (.xls)');
  }

  // ── Account / PRO ───────────────────────────────────────────────

  Future<void> _grantPro() async {
    // 10-year window (was 1 yr): the year-sim fast-forwards the clock up to
    // 2.5 simulated years (910-day → Lieutenant run). A 1-yr expiry would
    // lapse against the simulated clock partway through, silently halting
    // PRO-gated phase generation. 10 yr keeps PRO valid for the whole span so
    // a SINGLE run() captures every generated phase in one SimReport.
    final expires = nowWall().add(const Duration(days: 3650)).toIso8601String();
    await SubscriptionService.instance.writeSubscriptionState(
      isPro: true,
      expiresAt: expires,
      plan: 'yearly',
    );
    if (!mounted) return;
    setState(() {});
    _toast('PRO granted (10 yr — sim window)');
  }

  Future<void> _revokePro() async {
    await SubscriptionService.instance.writeSubscriptionState(
      isPro: false,
      expiresAt: '',
      plan: 'free',
    );
    if (!mounted) return;
    setState(() {});
    _toast('PRO revoked');
  }

  // ── Ship-dark flags ─────────────────────────────────────────────

  /// Re-reads every daily-scoped provider so a clock jump or a flag flip is
  /// actually REFLECTED on screen.
  ///
  /// Why this exists: Riverpod caches `currentPlanProvider`, and nothing else in
  /// this panel invalidates anything — so time-travelling and walking to Train
  /// can render month-old data, and a flag flip can appear to do nothing. The
  /// obvious workaround is a trap: reloading the page DOES rebuild providers but
  /// also wipes `_clockOverride`, which is an in-memory static (`ist_date.dart`),
  /// silently returning you to real time.
  ///
  /// Delegates to the canonical invalidation entry point rather than hand-rolling
  /// a second provider list that could drift from it.
  Future<void> _refreshProviders() async {
    await DayRolloverObserver.instance.runRolloverNow(ref);
    if (!mounted) return;
    setState(() {});
    _toast('Providers refreshed');
  }

  /// One LOG per exercise (default ON since the flip batch; this toggle stores
  /// `false` as the debug-build kill switch). The Active Workout screen reads
  /// the flag on every build, so the next timer tick picks it up.
  Future<void> _toggleLogExerciseButton() async {
    final next = !LogExerciseFlags.logExerciseButtonEnabled;
    await HiveService.instance.configBox.put(LogExerciseFlags.key, next);
    if (!mounted) return;
    setState(() {});
    _toast('${LogExerciseFlags.key} = ${next ? 'ON' : 'KILLED'}');
  }

  /// AS1b2 (OI-306): the only writer of `enable_goal_change_stamp` (default
  /// OFF; this panel is debug-only, so a release build cannot turn it on).
  /// The stored value is `GoalChangeStampFlag.debugSet`'s, beside the flag's
  /// read. Sign-out clears `configBox`, so the flag falls back to OFF there.
  Future<void> _toggleGoalChangeStamp() async {
    final next = !GoalChangeStampFlag.enabled;
    await GoalChangeStampFlag.debugSet(next);
    if (!mounted) return;
    setState(() {});
    _toast('$kGoalChangeStampFlag = ${next ? 'ON' : 'OFF'}');
  }

  /// AS1b3 (OI-711): the only writer of `enable_one_forecast` (default OFF;
  /// this panel is debug-only, so a release build cannot turn it on). The
  /// flag is one static read with no provider of its own, so the two
  /// invalidates are what makes the open screens re-read it: every forecast
  /// site watches the profile provider, or is drawn by the Home weight card,
  /// which watches the weigh-ins. Both re-read Hive and write nothing.
  Future<void> _toggleOneForecast() async {
    final next = !OneForecastFlag.enabled;
    await OneForecastFlag.debugSet(next);
    if (!mounted) return;
    ref.invalidate(userProfileProvider);
    ref.invalidate(weightHistoryProvider);
    setState(() {});
    _toast('$kOneForecastFlag = ${next ? 'ON' : 'OFF'}');
  }

  /// AS2b1 (OI-299): the only writer of `enable_captains_log` (default OFF).
  /// The invalidate redraws an open Profile tab, which reads the flag in build.
  Future<void> _toggleCaptainsLog() async {
    final next = !CaptainsLogFlag.enabled;
    await CaptainsLogFlag.debugSet(next);
    if (!mounted) return;
    ref.invalidate(userProfileProvider);
    setState(() {});
    _toast('$kCaptainsLogFlag = ${next ? 'ON' : 'OFF'}');
  }

  /// AS3a: the only writer of `enable_proposals` (default OFF; it reads ON only
  /// with the Captain's Log ON too). The invalidate redraws an open Profile.
  Future<void> _toggleProposals() async {
    // The stored switch, not the effective one: with the Captain's Log OFF
    // the effective flag is always OFF and could never be cleared.
    final next = !ProposalsFlag.stored;
    await ProposalsFlag.debugSet(next);
    if (!mounted) return;
    ref.invalidate(userProfileProvider);
    setState(() {});
    _toast('$kProposalsFlag stored ${next ? 'ON' : 'OFF'}, in effect '
        '${ProposalsFlag.enabled ? 'ON' : 'OFF'}');
  }

  /// AS5a-1b: the only door to `enable_learned_next_load` (default OFF).
  Future<void> _toggleLearnedNextLoad() async {
    final next = !PlanEngineFlags.learnedNextLoadEnabled;
    await setLearnedNextLoad(next, ref.invalidate);
    if (!mounted) return;
    setState(() {});
    _toast('enable_learned_next_load = ${next ? 'ON' : 'OFF'}');
  }

  /// AS5c-2: the only door to `enable_learned_volume_step` (default OFF).
  Future<void> _toggleLearnedVolumeStep() async {
    final next = !PlanEngineFlags.learnedVolumeStepEnabled;
    await PlanEngineFlags.debugSetLearnedVolumeStep(next);
    if (!mounted) return;
    ref.invalidate(volumeStepCandidateProvider);
    setState(() {});
    _toast('enable_learned_volume_step = ${next ? 'ON' : 'OFF'}');
  }

  /// AS4b-2: the only door to `enable_learned_diet_plan` (default OFF).
  Future<void> _toggleLearnedDietPlan() async {
    final next = !LearnedDietPlanFlag.stored;
    await LearnedDietPlanFlag.debugSet(next);
    if (!mounted) return;
    ref.invalidate(usualFoodsCandidateProvider);
    ref.invalidate(proteinMealCandidateProvider);
    setState(() {});
    _toast('enable_learned_diet_plan = ${next ? 'ON' : 'OFF'}');
  }

  /// AS4a-4: the only door to `enable_burn_correction` (default OFF).
  Future<void> _toggleBurnCorrection() async {
    final next = !BurnCorrectionFlag.stored;
    await BurnCorrectionFlag.debugSet(next);
    if (!mounted) return;
    ref.invalidate(burnCandidateProvider);
    setState(() {});
    _toast('enable_burn_correction = ${next ? 'ON' : 'OFF'}');
  }

  /// R1: the only door to `enable_reminder_time` (default OFF).
  Future<void> _toggleReminderTime() async {
    final next = !ReminderTimeFlag.stored;
    await ReminderTimeFlag.debugSet(next);
    if (!mounted) return;
    ref.invalidate(reminderTimeCandidateProvider);
    setState(() {});
    _toast('enable_reminder_time = ${next ? 'ON' : 'OFF'}');
  }

  /// AS6a: the only door to `enable_coach_athlete_state` (default OFF).
  Future<void> _toggleCoachAthleteState() async {
    final next = !CoachAthleteStateFlag.stored;
    await CoachAthleteStateFlag.debugSet(next);
    if (!mounted) return;
    setState(() {});
    _toast('enable_coach_athlete_state = ${next ? 'ON' : 'OFF'}');
  }

  /// AS6e-1d: the only door to `enable_progress_review` (default OFF).
  Future<void> _toggleProgressReview() async {
    final next = !ProgressReviewFlag.stored;
    await ProgressReviewFlag.debugSet(next);
    if (!mounted) return;
    ref.invalidate(progressReviewProvider);
    ref.invalidate(freeReviewOnProvider);
    setState(() {});
    _toast('enable_progress_review = ${next ? 'ON' : 'OFF'}');
  }

  /// L2b Landing B: the flag of the body-measurements surfaces (default ON since
  /// 2026-10-16; this toggle stores `false` as the debug-build kill switch).
  ///
  /// Three statements, in this order, and each is load-bearing: write the key;
  /// invalidate `measurementsEnabledProvider` (the ONLY refresh of that cached
  /// bool provider: without it the toggle silently does nothing and the
  /// device check reads as "UI broken"); then run the rollover so the history
  /// and the prompt rebuild. Pinned by a function-sliced source test.
  Future<void> _toggleBodyMeasurements() async {
    final next = !MeasurementFlags.bodyMeasurementsEnabled;
    await HiveService.instance.configBox.put('enable_body_measurements', next);
    ref.invalidate(measurementsEnabledProvider);
    await DayRolloverObserver.instance.runRolloverNow(ref);
    if (!mounted) return;
    setState(() {});
    _toast('enable_body_measurements = ${next ? 'ON' : 'KILLED'}');
  }

  /// The equipment-exclusions KILL-SWITCH (diagnose e2d6b8, flipped ON
  /// 2026-08-05). This flag is DEFAULT ON, so the
  /// switch writes `disable_equipment_exclusions = true` to turn the feature
  /// OFF and DELETES the key to return to the default.
  ///
  /// Added because round-1 review found the kill-switch had NO writer anywhere
  /// in the app: §4.6 requires the old path stay "reachable when the gate is
  /// closed", and a gate nothing can close is not reachable — reverting a
  /// platform-tier plan change for every gym-tier user would have needed a code
  /// change plus an APK respin.
  ///
  /// Turning it OFF reverts BOTH behaviours this one flag gates: the exclusion
  /// filter AND ⑥ C2's WU-2 gym-cardio pools.
  Future<void> _toggleEquipmentExclusions() async {
    final nextEnabled = !PlanEngineFlags.equipmentExclusionsEnabled;
    final cfg = HiveService.instance.configBox;
    if (nextEnabled) {
      await cfg.delete('disable_equipment_exclusions');
    } else {
      await cfg.put('disable_equipment_exclusions', true);
    }
    await DayRolloverObserver.instance.runRolloverNow(ref);
    if (!mounted) return;
    setState(() {});
    _toast('equipment exclusions = ${nextEnabled ? 'ON' : 'OFF (killed)'} '
        '— regenerate a plan to see the effect');
  }

  /// Readiness kill-switch. Deleting the key returns to the default (ON).
  ///
  /// Added because a gate nothing can close is not reachable (CLAUDE.md 4.6) --
  /// the equipment-exclusions flip hit this identical gap and its fix records
  /// why at the sibling method below.
  Future<void> _toggleReadiness() async {
    final nextEnabled = !PlanEngineFlags.readinessEnabled;
    final cfg = HiveService.instance.configBox;
    if (nextEnabled) {
      await cfg.delete('disable_readiness');
    } else {
      await cfg.put('disable_readiness', true);
    }
    await DayRolloverObserver.instance.runRolloverNow(ref);
    if (!mounted) return;
    setState(() {});
    _toast('readiness = ${nextEnabled ? 'ON' : 'OFF (killed)'} '
        '-- applies on your next Start Workout');
  }

  /// Triggered-deload kill-switch.
  ///
  /// WARNING: turning this OFF also stops NEW plans stashing their working
  /// base, so a plan generated while it is off can never be lifted later.
  /// runRolloverNow is load-bearing here: it is what invokes
  /// DeloadEvaluator.maybeEvaluate(), so without it the toggle has no
  /// observable effect until the next real rollover.
  Future<void> _toggleTriggeredDeload() async {
    final nextEnabled = !PlanEngineFlags.triggeredDeloadEnabled;
    final cfg = HiveService.instance.configBox;
    if (nextEnabled) {
      await cfg.delete('disable_triggered_deload');
    } else {
      await cfg.put('disable_triggered_deload', true);
    }
    await DayRolloverObserver.instance.runRolloverNow(ref);
    if (!mounted) return;
    setState(() {});
    _toast('triggered deload = ${nextEnabled ? 'ON' : 'OFF (killed)'} '
        '-- generate a new plan for the stash to apply');
  }

  /// Generator step 4 (OI-53) kill switches: volume titration and plateau escalation
  /// went live with no other off switch on a debug build (CLAUDE.md 4.6 step 3; a release build has none,
  /// OI-95). Deleting
  /// the key returns to the default (ON); the change applies at the next fresh PRO
  /// phase advance, the only generation that opts in.
  Future<void> _toggleKillSwitch(String key, {required bool enabledNow, required String label}) async {
    final cfg = HiveService.instance.configBox;
    if (enabledNow) {
      await cfg.put(key, true);
    } else {
      await cfg.delete(key);
    }
    if (!mounted) return;
    setState(() {});
    _toast('$label = ${enabledNow ? 'OFF (killed)' : 'ON'} -- applies at the next phase advance');
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    if (kReleaseMode) {
      return const Scaffold(
        backgroundColor: AppColors.bg,
        body: Center(
          child: Text('Dev panel is disabled in release builds.',
              style: TextStyle(color: AppColors.textSecondary)),
        ),
      );
    }

    RankInfo? current;
    RankInfo? next;
    try {
      current = RankService.instance.getCurrentRank();
      next = RankService.instance.getNextRank();
    } catch (_) {
      current = null;
      next = null;
    }

    bool isPro = false;
    try {
      isPro = SubscriptionService.instance.proStateSnapshot(); // OI-44 U6: build
    } catch (_) {}

    final simCursor = SimulationService.instance.cursor;

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.header,
        title: const Text('Dev Panel — debug only',
            style: TextStyle(color: AppColors.accent)),
        iconTheme: const IconThemeData(color: AppColors.accent),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _card(
            title: 'Clock',
            children: [
              _kv('Today (IST)', istTodayStr()),
              _kv('Override active', isTestClockActive ? 'YES' : 'no'),
              _kv('Offset', '${_offset.inDays} days'),
            ],
          ),
          const SizedBox(height: 12),
          _card(
            title: 'Time travel',
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _btn('+1 day', () => _addDays(1)),
                  _btn('+1 week', () => _addDays(7)),
                  _btn('+4 weeks', () => _addDays(28)),
                  _btn('+12 weeks', () => _addDays(84)),
                  _btn('+1 year', () => _addDays(365)),
                  _btn('Reset', _resetClock, outlined: true),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          _card(
            title: 'Ship-dark flags',
            children: [
              // DEFAULT ON since the flip batch: a stored `false` means killed.
              _kv(LogExerciseFlags.key,
                  LogExerciseFlags.logExerciseButtonEnabled ? 'ON' : 'KILLED'),
              // DEFAULT ON since 2026-10-16: a stored `false` means killed.
              _kv('enable_body_measurements',
                  MeasurementFlags.bodyMeasurementsEnabled ? 'ON' : 'KILLED'),
              // DEFAULT OFF (AS1b2, OI-306): dark until its flip commit.
              _kv(kGoalChangeStampFlag,
                  GoalChangeStampFlag.enabled ? 'ON' : 'OFF'),
              // DEFAULT OFF (AS1b3, OI-711): dark until its flip commit.
              _kv(kOneForecastFlag, OneForecastFlag.enabled ? 'ON' : 'OFF'),
              // DEFAULT OFF (AS2b1, OI-299): dark until its flip commit.
              _kv(kCaptainsLogFlag, CaptainsLogFlag.enabled ? 'ON' : 'OFF'),
              _kv(kProposalsFlag,
                  '${ProposalsFlag.stored ? 'stored ON' : 'OFF'}, in effect ${ProposalsFlag.enabled ? 'ON' : 'OFF'}'),
              // DEFAULT ON since 2026-08-05 (e2d6b8) — the kill-switch key is
              // `disable_equipment_exclusions`, so "off" here means killed.
              _kv('equipment exclusions (+ WU-2 gym cardio)',
                  PlanEngineFlags.equipmentExclusionsEnabled ? 'ON' : 'KILLED'),
              _kv('readiness',
                  PlanEngineFlags.readinessEnabled ? 'ON' : 'KILLED'),
              _kv('triggered deload',
                  PlanEngineFlags.triggeredDeloadEnabled ? 'ON' : 'KILLED'),
              _kv('volume titration',
                  PlanEngineFlags.volumeTitrationEnabled ? 'ON' : 'KILLED'),
              _kv('plateau escalation',
                  PlanEngineFlags.plateauEscalationEnabled ? 'ON' : 'KILLED'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _btn(
                    LogExerciseFlags.logExerciseButtonEnabled
                        ? 'Turn one-LOG-per-exercise OFF'
                        : 'Turn one-LOG-per-exercise ON',
                    () => _toggleLogExerciseButton(),
                  ),
                  _btn(
                    MeasurementFlags.bodyMeasurementsEnabled
                        ? 'Turn body measurements OFF'
                        : 'Turn body measurements ON',
                    () => _toggleBodyMeasurements(),
                  ),
                  _btn(
                    GoalChangeStampFlag.enabled
                        ? 'Turn goal-change stamp OFF'
                        : 'Turn goal-change stamp ON',
                    () => _toggleGoalChangeStamp(),
                  ),
                  _btn(
                    OneForecastFlag.enabled
                        ? 'Turn one forecast sentence OFF'
                        : 'Turn one forecast sentence ON',
                    () => _toggleOneForecast(),
                  ),
                  _btn(
                    CaptainsLogFlag.enabled
                        ? "Turn Captain's Log OFF"
                        : "Turn Captain's Log ON",
                    () => _toggleCaptainsLog(),
                  ),
                  _btn(
                    ProposalsFlag.stored
                        ? 'Turn suggestions OFF'
                        : 'Turn suggestions ON (needs the Captain\'s Log)',
                    () => _toggleProposals(),
                  ),
                  _btn(
                    PlanEngineFlags.learnedNextLoadEnabled
                        ? 'Turn learned TRY OFF'
                        : 'Turn learned TRY ON',
                    () => _toggleLearnedNextLoad(),
                  ),
                  _btn(
                    PlanEngineFlags.learnedVolumeStepEnabled
                        ? 'Turn the volume step OFF'
                        : 'Turn the volume step ON (needs suggestions)',
                    () => _toggleLearnedVolumeStep(),
                  ),
                  _btn(
                    LearnedDietPlanFlag.stored
                        ? 'Turn usual foods OFF'
                        : 'Turn usual foods ON (needs suggestions)',
                    () => _toggleLearnedDietPlan(),
                  ),
                  _btn(
                    BurnCorrectionFlag.stored
                        ? 'Turn calorie cards OFF'
                        : 'Turn calorie cards ON (needs suggestions)',
                    () => _toggleBurnCorrection(),
                  ),
                  _btn(
                    ReminderTimeFlag.stored
                        ? 'Turn training time card OFF'
                        : 'Turn training time card ON (needs suggestions)',
                    () => _toggleReminderTime(),
                  ),
                  _btn(
                    CoachAthleteStateFlag.stored
                        ? "Turn the coach's log OFF"
                        : "Turn the coach's log ON (needs the Captain's Log)",
                    () => _toggleCoachAthleteState(),
                  ),
                  _btn(
                    ProgressReviewFlag.stored
                        ? 'Turn progress review OFF'
                        : "Turn progress review ON (needs the Captain's Log)",
                    () => _toggleProgressReview(),
                  ),
                  // The sheet has no door on demand while the flag is OFF or the
                  // prompt is `none`; this debug-only button reaches it for the
                  // keyboard check without moving the dev clock.
                  _btn(
                    'Open measurements sheet',
                    () => BodyMeasurementsSheet.show(context),
                  ),
                  _btn(
                    PlanEngineFlags.equipmentExclusionsEnabled
                        ? 'KILL equipment exclusions'
                        : 'Restore equipment exclusions',
                    () => _toggleEquipmentExclusions(),
                  ),
                  _btn(
                    PlanEngineFlags.readinessEnabled
                        ? 'KILL readiness'
                        : 'Restore readiness',
                    () => _toggleReadiness(),
                  ),
                  _btn(
                    PlanEngineFlags.triggeredDeloadEnabled
                        ? 'KILL triggered deload'
                        : 'Restore triggered deload',
                    () => _toggleTriggeredDeload(),
                  ),
                  _btn(
                    PlanEngineFlags.volumeTitrationEnabled
                        ? 'KILL volume titration'
                        : 'Restore volume titration',
                    () => _toggleKillSwitch('disable_volume_titration',
                        enabledNow: PlanEngineFlags.volumeTitrationEnabled,
                        label: 'volume titration'),
                  ),
                  _btn(
                    PlanEngineFlags.plateauEscalationEnabled
                        ? 'KILL plateau escalation'
                        : 'Restore plateau escalation',
                    () => _toggleKillSwitch('disable_plateau_escalation',
                        enabledNow: PlanEngineFlags.plateauEscalationEnabled,
                        label: 'plateau escalation'),
                  ),
                  // Weight photo timeline, slice 1: the weight sheet's weekly
                  // photo check-in row (read once, when the sheet opens).
                  _btn(
                    weightPhotoCheckInDisabled()
                        ? 'Restore photo check-in row'
                        : 'KILL photo check-in row',
                    () => _toggleKillSwitch('disable_weight_photo_checkin',
                        enabledNow: !weightPhotoCheckInDisabled(),
                        label: 'photo check-in row'),
                  ),
                  // Use after every time-travel jump — the clock buttons above
                  // do NOT invalidate providers on their own.
                  _btn('Refresh providers', () => _refreshProviders(),
                      outlined: true),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          _card(
            title: 'Simulation (year-sim harness)',
            children: [
              _kv('Cursor',
                  simCursor == null ? 'not set' : istDateStr(simCursor)),
              _kv('Status', _simStatus),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _btn('Reset journey (day-0)', _resetJourney, outlined: true),
                  _btn('Reset cursor', _resetSim, outlined: true),
                  _btn('Sim +1 week', () => _runSim(7)),
                  _btn('Sim +4 weeks', () => _runSim(28)),
                  _btn('Sim +4 wk, skip Mondays',
                      () => _runSim(28, skipIsoWeekdays: {1})),
                  _btn('Sim +12 weeks', () => _runSim(84)),
                  _btn('Sim +1 year', () => _runSim(365)),
                  _btn('Sim → Lieutenant (130wk)', () => _runSim(910)),
                  _btn('Export plans (.xls)', _exportPlans, outlined: true),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          _card(
            title: 'Account',
            children: [
              _kv('PRO', isPro ? 'YES' : 'no'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _btn('Grant PRO (1 yr)', _grantPro),
                  _btn('Revoke PRO', _revokePro, outlined: true),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          _card(
            title: 'Rank',
            children: [
              _kv(
                  'Current',
                  current == null
                      ? 'n/a (sign in)'
                      : '${current.entry.displayName} (${current.entry.code})'),
              _kv(
                  'Next',
                  next == null
                      ? 'n/a'
                      : '${next.entry.displayName} (${next.entry.code})'),
              _kv('Days to next', '${next?.daysUntilEligible ?? 0}'),
              const SizedBox(height: 8),
              _btn('Re-evaluate rank now', _reevaluateRank),
            ],
          ),
          if (_lastReport != null) ...[
            const SizedBox(height: 12),
            _card(
              title: 'Last sim report',
              children: [
                SelectableText(
                  _lastReport!,
                  style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 12,
                      fontFamily: 'monospace'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          const Text(
            'Simulation drives the REAL write path dated to each simulated '
            'day via the clock seam. Run free weeks 1-4 first, then Grant PRO '
            'and continue — phases auto-generate at each 4-week boundary. The '
            'clock is left at the final simulated day so the live screens show '
            'the end-state; tap Reset (Time travel) to return to real now.',
            style: TextStyle(color: AppColors.textMute, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _card({required String title, required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(
                  color: AppColors.accent,
                  fontWeight: FontWeight.w600,
                  fontSize: 13)),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(k, style: const TextStyle(color: AppColors.textMute)),
            Flexible(
              child: Text(v,
                  textAlign: TextAlign.right,
                  style: const TextStyle(color: AppColors.textPrimary)),
            ),
          ],
        ),
      );

  Widget _btn(String label, VoidCallback onTap, {bool outlined = false}) {
    if (outlined) {
      return OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.accent,
          side: const BorderSide(color: AppColors.line),
        ),
        child: Text(label),
      );
    }
    return ElevatedButton(
      onPressed: onTap,
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.accentBg,
        foregroundColor: AppColors.accent,
        elevation: 0,
      ),
      child: Text(label),
    );
  }
}
