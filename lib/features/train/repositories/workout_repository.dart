import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:icanbefitter/core/copy/wardroom_copy.dart';
import 'package:icanbefitter/core/utils/count_label.dart';
import 'package:icanbefitter/core/utils/exercise_volume.dart';
import 'package:icanbefitter/core/services/custom_exercise_rules.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/swap_service.dart' show SwapService;
import 'package:icanbefitter/core/services/streak_progress_service.dart';
import 'package:icanbefitter/core/services/streak_settle.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/sync/sched_unpushed_swaps.dart';
import 'package:icanbefitter/core/services/sync/sched_week_rows.dart';
import 'package:icanbefitter/core/services/sync/sync_skip_index.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/template_names.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart'
    as core_read;
import 'package:icanbefitter/core/services/workout_schedule_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/services/unfinished_workout_store.dart';
import 'package:icanbefitter/core/utils/cardio_format.dart';
import 'package:icanbefitter/core/utils/date_utils.dart';
import 'package:icanbefitter/core/utils/equipment_vocab.dart';
import 'package:icanbefitter/core/utils/exercise_name_identity.dart';
import 'package:icanbefitter/core/utils/gap_policy.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/pg_text.dart';
import 'package:icanbefitter/core/utils/schedule_day_eligibility.dart';
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:uuid/uuid.dart';

import '../services/exercise_pr_series.dart';
import '../services/log_exercise_logic.dart' show plannedTypeAndReps;
import '../services/training_hour.dart';

/// A personal record for a single exercise, based on all-time best value.
class ExercisePR {
  final String exerciseName;
  final String loggingType; // weight_reps | bodyweight_reps | timed | cardio | distance
  final double bestValue;   // in [unit]
  final DateTime date;      // date of the log that achieved this best

  /// OI-389: the unit [bestValue] is in. Stated, never guessed from the
  /// magnitude (the old guess printed an 1800 s cardio PR as "1800 km" on
  /// the PR card). `kg` / `reps` / `sec` / `km`.
  final String? _unit;

  const ExercisePR({
    required this.exerciseName,
    required this.loggingType,
    required this.bestValue,
    required this.date,
    String? unit,
  }) : _unit = unit;

  String get unit => _unit ?? defaultUnitFor(loggingType);

  /// The unit a type's PR is in when none is stated.
  static String defaultUnitFor(String loggingType) {
    switch (loggingType) {
      case 'bodyweight_reps':
        return 'reps';
      case 'timed':
        return 'sec';
      case 'cardio':
      case 'distance':
        return 'km';
      default:
        return 'kg';
    }
  }

  /// Human-readable best value label (e.g. "80 kg", "15 reps", "2m 30s",
  /// "12.5 min", "40 m"). One token before the unit for cardio / distance, so
  /// the Home PR tile's split on a space stays correct.
  ///
  /// A non-finite value (a weight past double range: a 309-digit entry or a
  /// coach `1e999`) prints as `''`: every branch below would throw on it,
  /// which failed Home's PR card and every coach snapshot build (OI-538
  /// 4e-i-b2a-ii). `PrFlag.text` already printed such a value as `''`.
  String get formattedValue {
    if (!bestValue.isFinite) return '';
    switch (unit) {
      case 'reps':
        return countLabel(bestValue.toInt(), 'rep');
      case 'sec':
        final secs = bestValue.toInt();
        if (loggingType == 'cardio' || loggingType == 'distance') {
          return formatSetDuration(secs);
        }
        if (secs >= 60) {
          final m = secs ~/ 60;
          final s = secs % 60;
          return s > 0 ? '${m}m ${s}s' : '${m}m';
        }
        return '${secs}s';
      case 'km':
        return formatDistance(bestValue);
      default: // kg
        final kg = bestValue;
        return kg == kg.roundToDouble()
            ? '${kg.toInt()} kg'
            : '${kg.toStringAsFixed(1)} kg';
    }
  }

  /// Short date label: "1 Apr".
  String get formattedDate {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${date.day} ${months[date.month - 1]}';
  }
}

/// Repository for all workout-related Hive reads/writes.
///
/// Wraps [WorkoutScheduleService] and direct Hive access so that
/// providers and widgets never touch Hive or the schedule service directly.
class WorkoutRepository {
  WorkoutRepository._();
  static final WorkoutRepository _instance = WorkoutRepository._();
  static WorkoutRepository get instance => _instance;

  final WorkoutScheduleService _schedule = WorkoutScheduleService.instance;
  final HiveService _hive = HiveService.instance;

  // ── Secondary date index (D7) ────────────────────────────────
  //
  // Lazy-built map from YYYY-MM-DD → list of exlog_* Hive keys.
  // Built once on first fallback miss; nulled out on every exlog write.
  // Eliminates the O(n) full-box scan in the getExerciseLogsForDate
  // fallback path for legacy entries that predate the primary index.
  Map<String, List<String>>? _exlogDateIndex;

  Map<String, List<String>> _ensureExlogDateIndex() {
    final cached = _exlogDateIndex;
    if (cached != null) return cached;
    final byDate = <String, List<String>>{};
    for (final key in _hive.workoutBox.keys) {
      final k = key.toString();
      if (!k.startsWith('exlog_')) continue;
      final raw = _hive.workoutBox.get(key);
      if (raw is! Map) continue;
      final dateStr = raw['date'] as String?;
      if (dateStr == null) continue;
      byDate.putIfAbsent(dateStr, () => []).add(k);
    }
    _exlogDateIndex = byDate;
    return byDate;
  }

  // ── Streak Calculation ───────────────────────────────────────

  /// C1/C2 (ai-coach-ux-tool-integrity, spec 2026-09-18) — schedule-row
  /// statuses INVISIBLE to streak + completion-rate math. DELEGATES to
  /// `WorkoutScheduleReadService.invisibleScheduleStatuses` (the canonical
  /// home, next to the display read path that now enforces it — C2 review,
  /// diagnose e8f4a3). `moved`/`dropped` are terminal rows left by
  /// rescheduleWeek in place of the old raw delete — the day's workout lives
  /// elsewhere now, so the row must never fall through to the missed arm (the
  /// raw-delete HOLE class: an absent row broke the walk unconditionally,
  /// freeze-proof).
  static const Set<String> invisibleScheduleStatuses =
      core_read.WorkoutScheduleReadService.invisibleScheduleStatuses;

  static bool isInvisibleToStreak(String? status) =>
      core_read.WorkoutScheduleReadService.isInvisibleToStreak(status);

  /// TERMINAL rows (`moved`/`dropped`). Display, tool guards and the
  /// reschedule planner skip terminal rows (the day's workout lives
  /// elsewhere). Same content as [invisibleScheduleStatuses] since the pause
  /// feature was removed (2026-11-30, ADR-0023): see
  /// `WorkoutScheduleReadService.terminalScheduleStatuses`.
  static bool isTerminalScheduleRow(String? status) =>
      core_read.WorkoutScheduleReadService.isTerminalScheduleRow(status);

  /// Earliest date the user could legitimately have completed a workout.
  ///
  /// [calculateCurrentStreak] stops the walk-back at this anchor — dates
  /// BEFORE it are silently skipped (no penalty, no freeze consumption)
  /// because the user didn't have the app yet.
  ///
  /// Anchor = earliest of: onboarding_completed_at, first_workout_date.
  /// Returns null if neither is available → 365-day walk-back unchanged.
  DateTime? _earliestUserAnchor() {
    final profile = _hive.userBox.get('profile') as Map?;
    if (profile == null) return null;

    DateTime? earliest;

    void consider(String? iso) {
      if (iso == null || iso.isEmpty) return;
      final dt = DateTime.tryParse(iso);
      if (dt == null) return;
      // Anchor on the IST calendar-date midnight, not the raw instant. The
      // walk-back stop in _calculateStreak (`date.isBefore(anchor)`) is
      // date-granular and `date` carries the wall-clock time-of-day, so a
      // mid-day instant (onboarding_completed_at — now a durable Hive value,
      // diagnose c4d8a2) would exclude the onboarding-day workout whenever
      // onboarding's time-of-day exceeds the walk's. istMidnight is idempotent
      // for the wlog date-strings (already 00:00) and only ever moves the
      // anchor EARLIER, so it can include the onboarding day but never drop a
      // completed day. (B-pass Finding 1, docs/reviews/5a1ac3e1cb4d-review.md.)
      final dayStart = istMidnight(dt);
      if (earliest == null || dayStart.isBefore(earliest!)) {
        earliest = dayStart;
      }
    }

    consider(profile['onboarding_completed_at'] as String?);

    // Also check the earliest wlog_ entry so manual-import users are covered.
    String? earliestWlogDate;
    for (final key in _hive.workoutBox.keys) {
      if (!key.toString().startsWith('wlog_')) continue;
      final log = _hive.workoutBox.get(key);
      if (log is! Map) continue;
      final d = log['date'] as String?;
      if (d == null) continue;
      if (earliestWlogDate == null || d.compareTo(earliestWlogDate) < 0) {
        earliestWlogDate = d;
      }
    }
    consider(earliestWlogDate);

    return earliest;
  }

  /// OI-390 U2a — the IST date key (`YYYY-MM-DD`) before which a user could
  /// not have had a due workout: the smaller of the onboarding instant's IST
  /// date and the earliest `wlog_` `date` string (already an IST key, taken
  /// verbatim). Never `istMidnight` (local midnight shifts it east of IST).
  /// Null when neither source exists, meaning no anchor. Every writer stores
  /// the onboarding instant as UTC with `Z` (`toUtc().toIso8601String()`), and
  /// the cloud timestamptz restores with an offset, so the parse is zone-free. The streak keeps
  /// [_earliestUserAnchor] until Batch B (OI-397).
  String? _earliestUserAnchorKey() {
    String? earliest;
    void consider(String? key) {
      if (key == null) return;
      if (earliest == null || key.compareTo(earliest!) < 0) earliest = key;
    }

    final profile = _hive.userBox.get('profile') as Map?;
    final onboarded = DateTime.tryParse(
        (profile?['onboarding_completed_at'] as String?) ?? '');
    if (onboarded != null) consider(istDateStr(onboarded));

    final keyShape = RegExp(r'^\d{4}-\d{2}-\d{2}');
    for (final key in _hive.workoutBox.keys) {
      if (!key.toString().startsWith('wlog_')) continue;
      final log = _hive.workoutBox.get(key);
      if (log is! Map) continue;
      final d = log['date'];
      if (d is! String || d.length < 10 || !keyShape.hasMatch(d)) continue;
      consider(d.substring(0, 10));
    }
    return earliest;
  }

  /// OI-348 P3 (B-pass F2): [_earliestUserAnchorKey] for the day-swap
  /// engine, so a rescue never treats a plan row from before the user had
  /// the app as a missed day.
  String? earliestUserAnchorKey() => _earliestUserAnchorKey();

  /// OI-390 U2 — the one walk behind [getDayOfWeekCompletionStats] and
  /// [getWorkoutAdherence]: IST days 1..[days] before today (today itself only
  /// when [includeTodayIfCompleted] and it is completed), oldest first, minus
  /// days before the anchor, days [classifyScheduleDay] excludes and a day whose
  /// workout can still be finished. Reads go through `getScheduleForDate` (hides
  /// moved/dropped).
  List<EligibleScheduleDay> _eligibleDaysBack(int days,
      {bool includeTodayIfCompleted = false}) {
    final now = nowWall();
    final anchorKey = _earliestUserAnchorKey();
    final held = UnfinishedWorkoutStore.heldDay();
    final out = <EligibleScheduleDay>[];
    for (var i = includeTodayIfCompleted ? 0 : 1; i <= days; i++) {
      final t = now.subtract(Duration(days: i));
      final kind = classifyScheduleDay(_schedule.getScheduleForDate(t));
      if (kind == ScheduleDayKind.excluded) continue;
      if (i == 0 && kind != ScheduleDayKind.completed) continue;
      final istDate = istDateStr(t);
      if (istDate == held) continue;
      if (anchorKey != null && istDate.compareTo(anchorKey) < 0) continue;
      out.add((
        istDate: istDate,
        isoWeekday: istDateOf(t).weekday,
        weekMondayIstDate: istWeekMondayOf(istDate)!,
        kind: kind,
      ));
    }
    return out.reversed.toList();
  }

  /// Pure read of the current workout streak. Walks the schedule
  /// backwards and simulates freeze consumption locally to produce
  /// an accurate count, but does NOT persist any state changes.
  ///
  /// C-14 (audit-2026-05-11) — every display surface (RankService
  /// rank-gate check, streakProvider for home, rank_service_record_sheet,
  /// streak_explainer_sheet) calls this and must NOT trigger freeze
  /// consumption as a side effect. Pre-fix `calculateCurrentStreak`
  /// silently consumed freezes on every render — calling it 3× in a
  /// short window could consume 3 different freezes for the same
  /// missed day if the order of state writes raced.
  int currentStreak() => _calculateStreak(consume: false);

  /// Explicit mutating variant — same walk-back logic, but actually
  /// consumes available freezes for missed days and persists the new
  /// state to Hive + cloud. Called from:
  ///   - `train_provider.completeWorkout` (the canonical mutation
  ///     surface where a missed day BEFORE today legitimately needs a
  ///     freeze consumed).
  ///   - A future daily roll-over service if/when one lands.
  ///
  /// Returns the post-consumption streak count so callers can save
  /// it back to user_progress in the same write.
  int consumeMissedDayIfFreezeAvailable() =>
      _calculateStreak(consume: true);

  /// The function refuses more than [StreakSettle.maxCandidates]: keeps the
  /// first (newest) ones, in order.
  @visibleForTesting
  static List<T> capCandidates<T>(List<T> newestFirst) =>
      newestFirst.length <= StreakSettle.maxCandidates
          ? newestFirst
          : newestFirst.sublist(0, StreakSettle.maxCandidates);

  /// OI-674 — the missed days this device would ask the server about: the
  /// fresh misses the READ-ONLY walk visits (newest first, at most
  /// [StreakSettle.maxCandidates]), each with `localNewer` = this device holds
  /// a change of that day the cloud has not confirmed (an unpushed swap, or a
  /// week whose confirmed fingerprint differs from the local rows). No index
  /// entry for the week is NOT newer: a positive marker, never an absence.
  List<SettleCandidate> settleCandidates() {
    final dates = <String>[];
    _calculateStreak(consume: false, collector: dates.add);
    if (dates.isEmpty) return const <SettleCandidate>[];
    final box = _hive.workoutBox;
    final confirmed =
        SyncSkipIndex.readIndex(box, SyncSkipDomain.schedWeek.indexKey);
    final localWeeks = confirmed.isEmpty
        ? const <String, Map<String, dynamic>>{}
        : SchedWeekRows.groupByWeek(
                SchedWeekRows.collectSchedules(box.keys, box.get))
            .byWeek;
    final weekNewer = <String, bool>{};
    bool newerWeek(String date) {
      final week = DaySwapRules.mondayOf(date);
      return weekNewer.putIfAbsent(week, () {
        final stored = confirmed[week];
        if (stored == null) return false;
        final days = localWeeks[week];
        return days == null || SchedWeekRows.fingerprintOfWeek(days) != stored;
      });
    }

    return [
      for (final d in capCandidates(dates))
        SettleCandidate(
          date: d,
          localNewer: SchedUnpushedSwaps.isPending(box, d) || newerWeek(d),
        ),
    ];
  }

  bool _reckonInFlight = false;

  /// D2 (f9d2e7) — the SINGLE streak-decay reckon site. Runs the schedule
  /// walk-back and PERSISTS any freeze consumption for missed days, but ONLY
  /// when it is safe to do so. Called from the two legitimate decay triggers:
  ///   - `DayRolloverObserver` (every app-open / midnight rollover) so an idle
  ///     user's missed days are reconciled even WITHOUT completing a workout.
  ///     Pre-D2 consume fired ONLY on completeWorkout, so the read-only
  ///     `currentStreak()` display (which SIMULATES consumption) and the
  ///     persisted freeze count silently diverged — the founder's "streak 1 /
  ///     freeze 1 after two idle days" symptom.
  ///   - `train_provider.completeWorkout` (the canonical mutation surface).
  ///
  /// GATES (both must hold to PERSIST; otherwise returns a read-only count):
  ///   1. the full restore for THIS account settled (`SyncService.
  ///      restoreSettledForCurrentUser`, b4e7a1) — never decay before the cloud
  ///      restore has confirmed the real completion history. A returning user's
  ///      cold start restores `schedule_*` rows whose `status` may lag;
  ///      reckoning first would read completed days as missed → spurious
  ///      consume / streak break. PER ACCOUNT, not per process: the old
  ///      `restoreCompletedTick > 0` gate was never reset on an account swap
  ///      (the 2026-09-17 spurious debit) and was bumped only AFTER the
  ///      cold-start rollover had already run (the idle-day debit never
  ///      persisted on a cold start). A returning user's cold-start rollover is
  ///      still gated off; `DayRolloverObserver.reckonAndNotifyAfterRestore`
  ///      reckons once the restore settles. Kill switch
  ///      `disable_streak_reckon_user_gate` restores the tick gate verbatim.
  ///   2. non-empty schedule — a cold-start-empty device has nothing to decay
  ///      (the anchor already bounds the walk; this is belt-and-braces so a
  ///      pre-restore empty box never decays).
  /// In-process reentrancy guard so overlapping triggers can't double-persist.
  ///
  /// Returns the current streak count either way (read-only when gated off) so
  /// callers always get an accurate number to store.
  int reckonStreakDecayAndPersist() {
    if (_reckonInFlight) return currentStreak(); // reentrancy guard
    _reckonInFlight = true;
    try {
      final restoreSettled = SyncFlags.streakReckonUserGateEnabled
          ? SyncService.instance.restoreSettledForCurrentUser
          : SyncService.instance.restoreCompletedTick.value > 0;
      // OI-674 (server mode): this device spends nothing. It asks the server
      // (the request waits for the settled restore itself, so the credit never
      // lands before last week's rows) and stores the read-only count under
      // the same gates as before.
      if (StreakSettle.serverMode) {
        StreakSettle.instance.request('reckon');
        final streak = currentStreak();
        if (restoreSettled && _hasAnyScheduleRow()) {
          _persistCurrentStreakDays(streak);
        }
        return streak;
      }
      if (restoreSettled &&
          _hasAnyScheduleRow() &&
          UnfinishedWorkoutStore.heldDay() == null) {
        final streak = consumeMissedDayIfFreezeAvailable(); // persist freezes + count
        _persistCurrentStreakDays(streak); // OBS-8b: keep cloud count fresh on decay
        return streak;
      }
      // Gated off — read-only count, no persist. Breadcrumb (Hermes L37, f9d2e7)
      // so a founder debugging "streak/freeze didn't update after idle days" can
      // see WHY decay was suppressed (debug-only; not release telemetry noise).
      debugPrint('[WorkoutRepository] reckon GATED-OFF: '
          'restoreSettled=$restoreSettled hasSchedule=${_hasAnyScheduleRow()}');
      return currentStreak();
    } finally {
      _reckonInFlight = false;
    }
  }

  /// OBS-8b (2026-06-25) — persist the freshly-computed streak to
  /// `user_progress.current_streak_days`. Pre-fix the reckon stamped ONLY the
  /// freeze fields, so a streak that DECAYED via the day-rollover reckon (no
  /// workout logged) left the cloud count stale: current_streak_days was stamped
  /// ONLY by train_provider on workout COMPLETION (~train_provider.dart:1450). The
  /// AI snapshot (ai_snapshot_builder) reads this
  /// cloud value, so it saw the old count (the founder's "streak 1 after idle
  /// days" cloud symptom; Home reads a LIVE count so was unaffected). Stamp Hive +
  /// push via syncProgressNow. No-op when already correct (no sync churn). NOT
  /// monotonic — current_streak_days SHOULD decay (unlike lifetime/peak fields,
  /// which need only-increment guards — feedback_monotonic_field_recompute_demotion).
  void _persistCurrentStreakDays(int streak) {
    final progress =
        UserRepository.instance.getProgress() ?? <String, dynamic>{};
    // num-safe cast: a restored / simulated value may deserialize as double.
    if ((progress['current_streak_days'] as num?)?.toInt() == streak) return;
    // updateProgress writes Hive AND fires syncProgressNow() itself
    // (user_repository.dart:144) — call it ONCE; don't double-push the upsert.
    unawaited(
        UserRepository.instance.updateProgress({'current_streak_days': streak}));
  }

  /// Public, pure read of the same predicate (rule 4: callers outside this
  /// repository — the PRO phase ensure's local-evidence check — must not touch
  /// `workoutBox` directly).
  bool hasAnyScheduleRow() => _hasAnyScheduleRow();

  /// True when the local workout box holds at least one `schedule_*` row —
  /// the D2 reckon's non-empty-schedule gate.
  bool _hasAnyScheduleRow() {
    for (final key in _hive.workoutBox.keys) {
      if (key.toString().startsWith('schedule_')) return true;
    }
    return false;
  }

  // `calculateCurrentStreak()` was DELETED here (OI-44 Unit 6, 2026-08-02).
  //
  // It was the C-14 (audit-2026-05-11) back-compat shim: a query-named method
  // delegating straight to the mutating `consumeMissedDayIfFreezeAvailable()`,
  // which is what silently consumed a streak freeze on every render — three
  // display surfaces called it, so three renders could burn three freezes for
  // one missed day. The shim carried that name (and therefore that trap)
  // forward for three months with zero remaining `lib/` callers.
  //
  // Reintroduction is blocked by `scripts/check_cqrs_query_naming.dart`, which
  // resolves same-file delegation transitively — this exact two-hop shape
  // (`calculate* -> consume* -> _calculateStreak(consume: true)`) is the gate's
  // worked example.
  //
  // Use `currentStreak()` for a pure read, or
  // `consumeMissedDayIfFreezeAvailable()` when you actually mean to consume.

  /// Calculates the current workout streak by scanning the schedule backwards.
  ///
  /// Schedule-aware: rest days are invisible and never break the streak.
  /// Only missed *scheduled workout days* cause a break.
  /// Handles schedule changes, template swaps, and cross-week boundaries.
  ///
  /// [consume] — when true, persist freeze consumption to Hive + sync to
  /// cloud. When false, the walk produces the same count but does not
  /// mutate state. C-14 audit-2026-05-11.
  ///
  /// [collector] (OI-674) — called once, newest first, for every FRESH missed
  /// day the walk visits (a past scheduled workout day, not completed, not in
  /// the ledger), before the walk decides what the miss costs. It changes no
  /// branch and no result.
  int _calculateStreak({
    required bool consume,
    void Function(String date)? collector,
  }) {
    int streak = 0;
    final today = nowWall(); // seam-aware (dev time-travel / year-sim)
    final held = UnfinishedWorkoutStore.heldDay();

    // B2: stop walk-back before the user's earliest anchor (signup /
    // first workout). Schedule rows before that date are plan-generator
    // artefacts — the user couldn't have completed them.
    final anchor = _earliestUserAnchor();

    // Load freeze data for consumption during streak calculation
    final progress = UserRepository.instance.getProgress() ?? {};
    int freezesAvailable =
        (progress['streak_freezes_available'] as int?) ?? 0;
    final int freezesAvailableBefore = freezesAvailable;
    final usedDatesRaw =
        progress['streak_freeze_used_dates'] as List? ?? <String>[];
    final usedDates = List<String>.from(usedDatesRaw);
    bool freezeConsumedThisCalc = false;
    // Bug 2026-05-19 (B2 telemetry) — capture the dates the walk-back
    // newly flagged as missed in THIS pass so the commitConsume telemetry
    // can record which day the algorithm penalised. If founder reports
    // "I didn't miss that day" we'll know exactly which Hive row to audit.
    final List<String> newlyConsumedDates = <String>[];
    final String walkStartDateStr = formatDateKey(today);

    // freeze-order-d1 (settle-then-credit): two rules, read ONCE here so the
    // 365-iteration loop does no configBox read. Off under the kill switch
    // `disable_settle_before_refill`, the legacy tick gate
    // `disable_streak_reckon_user_gate` and the dev simulation: the walk is then
    // the pre-batch walk.
    //  - CUTOFF: while the weekly credit is DUE (a stamp older than this IST
    //    Monday), a fresh missed day on or after this Monday is neither spent
    //    nor chain-breaking; it waits for the credit ("next Monday's +1 covers
    //    a missed Monday"). A NULL stamp = never credited = no cutoff.
    //  - HORIZON: a fresh missed day strictly before the stamped Monday was
    //    settled before that credit and could not be paid then: unfundable, so
    //    a later credit can never resurrect a broken chain.
    final bool rulesOn = StreakProgressService.settleThenCreditActive;
    String? freezeStamp;
    String? creditMonday;
    bool creditDue = false;
    bool horizonOn = false;
    if (rulesOn) {
      freezeStamp = UserRepository.instance.getFreezeLastRefill();
      creditMonday = istMondayKey(today);
      if (freezeStamp != null) {
        creditDue = freezeStamp.compareTo(creditMonday) < 0;
        // A future-dated stamp (wrong clock, year-sim) must not unfund every miss.
        horizonOn = freezeStamp.compareTo(creditMonday) <= 0;
      }
    }

    // Perf: single pass over box.keys to build an in-memory schedule map.
    // Replaces up to 365 sequential box.get('schedule_<date>') calls (~250ms
    // cold on a year-old account) with a single iteration + O(1) map lookups.
    final box = _hive.workoutBox;
    final Map<String, dynamic> scheduleCache = {};
    for (final key in box.keys) {
      final k = key.toString();
      if (!k.startsWith('schedule_')) continue;
      final date = k.substring('schedule_'.length);
      final v = box.get(key);
      if (v != null) scheduleCache[date] = v;
    }

    // OI-674 (server mode only): days the server answered `not_workout` for.
    // An entry hides its day ONLY while the local row still has the
    // fingerprint it had at the answer.
    final Map<String, String> settledNotWorkout = StreakSettle.serverMode
        ? StreakSettle.instance.notWorkoutDates()
        : const <String, String>{};

    // Latest schedule row date (future rows included); null when none.
    String? lastRowKey;
    for (final d in scheduleCache.keys) {
      if (lastRowKey == null || d.compareTo(lastRowKey) > 0) lastRowKey = d;
    }

    for (int i = 0; i < 365; i++) {
      final date = today.subtract(Duration(days: i));

      // B2: stop before user's onboarding anchor — pre-account schedule rows
      // must never penalise or consume freezes.
      if (anchor != null && date.isBefore(anchor)) {
        break;
      }

      final dateStr = formatDateKey(date);
      final raw = scheduleCache[dateStr];

      if (raw == null) {
        // No schedule entry — before plan start or gap.
        // Piece B (lapse gap policy): an unscheduled day BEFORE today, with a
        // later row after it, ends the chain even while the streak is still 0 —
        // otherwise the walk crossed a blank gap and counted the old completed
        // days (Home "1 DAY"). No freeze is spent for it. Today with no row yet
        // (day-boundary generation lag) stays tolerated. Kill switch
        // `disable_lapse_gap_policy` restores the skip-while-zero behaviour.
        if (streak > 0) break;
        // Only a MID gap (some later row exists, so a new phase followed it)
        // ends the chain. A TRAILING gap (nothing scheduled after it: a free
        // user whose plan expired, a PRO user whose advance has not run yet)
        // is skipped as before - a paywall or an offline phone is not a miss.
        if (i > 0 && lapseGapPolicyEnabled && lastRowKey != null &&
            dateStr.compareTo(lastRowKey) < 0) {
          break;
        }
        continue;
      }

      final schedule = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      final type = schedule['type']?.toString() ?? '';
      final status = schedule['status']?.toString() ?? '';

      // Rest days are invisible — skip them entirely
      if (type == 'rest' || type == 'off') continue;
      // Terminal moved/dropped rows are invisible (see isInvisibleToStreak).
      if (isInvisibleToStreak(status)) continue;
      // OI-674: the cloud holds this day as not a workout day (another device
      // moved it); hidden while this device's row is unchanged since.
      if (settledNotWorkout.isNotEmpty &&
          i != 0 &&
          status != 'completed' &&
          settledNotWorkout[dateStr] == StreakSettle.rowFingerprint(raw)) {
        continue;
      }

      // Its workout can still be finished: not judged yet, like today.
      if (dateStr == held && status != 'completed') continue;

      // Workout day. The fresh-miss test is read ONCE here (OI-674) so the
      // collector and the branches below see the same answer.
      final bool isFreshMiss =
          status != 'completed' && i != 0 && !usedDates.contains(dateStr);
      if (isFreshMiss) collector?.call(dateStr);
      if (status == 'completed') {
        streak += 1;
      } else if (i == 0) {
        // Today's workout not done YET — don't penalize
        continue;
      } else if (!isFreshMiss) {
        // Diagnose 2026-05-31 (5e8a1c): this missed day was ALREADY protected
        // by a freeze consumed (and persisted) on an earlier walk. A spent
        // freeze protects its day permanently — treat it as covered, skip it,
        // and never break or double-consume here. Pre-fix the only branch that
        // referenced usedDates was the consume guard (`freezesAvailable > 0 &&
        // !usedDates.contains(dateStr)`); an already-used day failed that guard
        // and fell through to the `else → break`, so every read-only recompute
        // collapsed the streak back at the first historically-frozen day. That
        // silently capped streaks (founder saw "streak only 3" despite full
        // adherence) and starved the sailor-track rank gates (SD1 streak>=7 /
        // LS streak>=14 never qualified → rank stuck at SD2 after Phase 1).
        continue;
      } else if (rulesOn &&
          creditDue &&
          dateStr.compareTo(creditMonday!) >= 0) {
        // freeze-order-d1 CUTOFF: waits for this Monday's credit.
        continue;
      } else if (rulesOn &&
          horizonOn &&
          dateStr.compareTo(freezeStamp!) < 0) {
        // freeze-order-d1 HORIZON: unfundable, the chain is broken for good.
        break;
      } else if (freezesAvailable > 0) {
        // Fresh missed day — consume a streak freeze if one is available.
        freezesAvailable -= 1;
        usedDates.add(dateStr);
        newlyConsumedDates.add(dateStr);
        freezeConsumedThisCalc = true;
        // Don't increment streak, but don't break — continue checking
        continue;
      } else {
        // Missed scheduled workout day, no freeze left — streak breaks
        break;
      }
    }

    // Persist freeze state if any were consumed AND the caller asked
    // for the mutating variant. C-14 (audit-2026-05-11) — read-only
    // call sites must never mutate. The simulated `freezesAvailable`
    // / `usedDates` are still used above to produce an accurate
    // count, but the persist + sync only fires on `consume: true`.
    //
    // C-15 (audit-2026-05-11) — routed through StreakProgressService
    // as the sole writer. Both refill (home_provider) and consume
    // (here) use commitRefill/commitConsume. Cross-device race
    // protected by migration 056's update_streak_progress RPC.
    // OI-674: in server mode no walk persists a spend (the server decides).
    if (consume && freezeConsumedThisCalc && !StreakSettle.serverMode) {
      StreakProgressService.instance.commitConsume(
        freezesAvailableAfterConsume: freezesAvailable,
        usedDatesAfterConsume: usedDates,
        freezesAvailableBeforeConsume: freezesAvailableBefore,
        newlyConsumedDates: newlyConsumedDates,
        walkStartDate: walkStartDateStr,
      );
    }

    return streak;
  }

  /// Earliest and latest `schedule_<yyyy-MM-dd>` row dates (local midnight), or
  /// null when there is none. Bounds for counting blank days as missed: the
  /// days before the first row are pre-account and the days after the last row
  /// (a trailing gap: expired free plan, advance not run yet) are not a miss.
  /// Non-date keys are ignored.
  ({DateTime first, DateTime last})? _scheduleRowBounds() {
    final shape = RegExp(r'^\d{4}-\d{2}-\d{2}$');
    String? first;
    String? last;
    for (final key in _hive.workoutBox.keys) {
      final k = key.toString();
      if (!k.startsWith('schedule_')) continue;
      final d = k.substring('schedule_'.length);
      if (!shape.hasMatch(d)) continue;
      if (first == null || d.compareTo(first) < 0) first = d;
      if (last == null || d.compareTo(last) > 0) last = d;
    }
    if (first == null || last == null) return null;
    final f = DateTime.tryParse(first);
    final l = DateTime.tryParse(last);
    if (f == null || l == null) return null;
    return (
      first: DateTime(f.year, f.month, f.day),
      last: DateTime(l.year, l.month, l.day),
    );
  }

  /// Returns the completion rate (0.0..1.0) of scheduled workout days
  /// over the rolling window of the last `windowWeeks` weeks ending today
  /// (IST). Rest days and pre-onboarding placeholders are excluded from
  /// both numerator and denominator.
  ///
  /// Empty window (no scheduled workouts in range) → 0.0.
  ///
  /// Used by `RankService._qualifies` for ranks with
  /// `completionRateMinimum` (MCPO + officer track per spec §10.4).
  double completionRateOverWindow(int windowWeeks) {
    if (windowWeeks <= 0) return 0.0;
    final box = _hive.workoutBox;
    // IST is UTC+5:30; today derived from IST midnight upper-bound.
    final nowUtc = nowWall().toUtc(); // seam-aware (dev time-travel / year-sim)
    final istWall = nowUtc.add(const Duration(hours: 5, minutes: 30));
    final istToday = DateTime(istWall.year, istWall.month, istWall.day);
    final windowStart = istToday.subtract(Duration(days: windowWeeks * 7));

    int scheduled = 0;
    int completed = 0;
    final gapPolicy = lapseGapPolicyEnabled;
    final rowBounds = gapPolicy ? _scheduleRowBounds() : null;
    final firstRow = rowBounds?.first;
    final lastRow = rowBounds?.last;
    for (var d = windowStart;
        !d.isAfter(istToday);
        d = d.add(const Duration(days: 1))) {
      final dateStr =
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final entry = box.get('schedule_$dateStr') as Map?;
      if (entry == null) {
        // Piece B (lapse gap policy): a blank day after the user's first
        // schedule row and before today counts as scheduled AND missed, so a
        // long break costs the rate instead of being ignored. Today (no row yet)
        // is excluded. Kill switch `disable_lapse_gap_policy` restores the skip.
        if (gapPolicy &&
            firstRow != null &&
            lastRow != null &&
            !d.isBefore(firstRow) &&
            d.isBefore(lastRow) &&
            d.isBefore(istToday)) {
          scheduled++;
        }
        continue;
      }
      final status = entry['status']?.toString();
      final reason = entry['reason']?.toString();
      // Exclude rest days + pre-onboarding placeholders from both sides.
      if (status == 'rest') continue;
      // C1 — same invisible set as the streak walk.
      if (isInvisibleToStreak(status)) continue;
      if (reason == 'pre_onboarding') continue;
      scheduled++;
      if (status == 'completed') completed++;
    }
    if (scheduled == 0) return 0.0;
    return completed / scheduled;
  }

  // ── Plan Queries ──────────────────────────────────────────────

  /// Whether a workout plan has been generated and saved to Hive.
  bool hasPlan() => _schedule.hasPlan();

  /// Raw plan metadata map from Hive workoutBox.
  Map<String, dynamic>? getCurrentPlanMap() => _schedule.getCurrentPlanMap();

  /// Plan start date, or null if no plan exists.
  DateTime? getPlanStartDate() => _schedule.getPlanStartDate();

  // ── Schedule Queries ──────────────────────────────────────────

  /// Get the schedule entry for a specific date.
  ///
  /// Returns a map with keys: date, week, day_of_week, type, workout_name,
  /// workout_focus, exercises, status, completed_at, is_swapped, original_date.
  /// Returns null if date is outside the plan range.
  Map<String, dynamic>? getScheduleForDate(DateTime date) {
    return _schedule.getScheduleForDate(date);
  }

  /// Get today's schedule entry.
  Map<String, dynamic>? getTodaySchedule() {
    return _schedule.getScheduleForDate(nowWall()); // seam-aware
  }

  /// Get today's workout if it's a workout day (not rest).
  ///
  /// Returns null on rest days or if no plan exists.
  Map<String, dynamic>? getWorkoutForDate(DateTime date) {
    final schedule = _schedule.getScheduleForDate(date);
    if (schedule == null) return null;
    if (schedule['type'] != 'workout') return null;
    return schedule;
  }

  /// Get all 7 days for a given week number (1-4).
  List<Map<String, dynamic>> getWeek(int weekNumber) {
    return _schedule.getWeek(weekNumber);
  }

  /// Current week number based on today's date relative to plan start.
  int getCurrentWeekNumber() => _schedule.getCurrentWeekNumber();

  /// Get the current calendar week (Mon-Sun) with schedule data.
  List<Map<String, dynamic>> getCurrentCalendarWeek() {
    return _schedule.getCurrentCalendarWeek();
  }

  // ── Completion ────────────────────────────────────────────────

  /// Mark a scheduled workout as completed for the given date.
  Future<void> markWorkoutCompleted(DateTime date, {int durationSeconds = 0}) async {
    await _schedule.markCompleted(date, durationSeconds: durationSeconds);
  }

  /// Mark a scheduled workout as skipped for the given date.
  Future<void> markWorkoutSkipped(DateTime date) async {
    await _schedule.markSkipped(date);
  }

  // ── Workout Logs ──────────────────────────────────────────────

  /// Save a workout log entry after completing an active workout.
  Future<String> saveWorkoutLog({
    required String workoutName,
    required int setsCompleted,
    required int durationSeconds,
    required DateTime completedAt,
    List<Map<String, dynamic>>? exerciseLogs,
  }) async {
    final dateStr = _formatDate(completedAt);
    final logId = 'wlog_${completedAt.millisecondsSinceEpoch}';

    await _hive.workoutBox.put(logId, {
      'id': logId,
      'type': 'workout_log',
      'workout_name': workoutName,
      'date': dateStr,
      'completed_at': completedAt.toIso8601String(),
      'sets_completed': setsCompleted,
      'duration_seconds': durationSeconds,
      'exercise_logs': exerciseLogs,
    });

    return logId;
  }

  /// The IST hour of day (0-23) of the most recent [limit] completed
  /// workouts, newest first (Bug #12; in IST since AS1c1, OI-704). The streak
  /// warning takes the usual training hour from it (`usualTrainingHour`).
  ///
  /// The rule is `recentCompletionHours` (`../services/training_hour.dart`);
  /// this method only hands it the logs. Keep it to this one call: the rule is
  /// run in other time zones by `training_hour_zone_probe_test.dart`, this
  /// method is not.
  List<int> getRecentWorkoutCompletionHours({int limit = 10}) {
    return recentCompletionHours(getWorkoutLogs(), limit: limit);
  }

  /// Get all workout logs, optionally filtered by date range.
  List<Map<String, dynamic>> getWorkoutLogs({
    DateTime? from,
    DateTime? to,
  }) {
    final logs = <Map<String, dynamic>>[];

    for (final raw in _hive.workoutBox.values) {
      if (raw is! Map) continue;
      final map = Map<String, dynamic>.from(raw);
      if (map['type'] != 'workout_log') continue;

      if (from != null || to != null) {
        final dateStr = map['date'] as String?;
        if (dateStr == null) continue;
        final date = DateTime.tryParse(dateStr);
        if (date == null) continue;
        if (from != null && date.isBefore(from)) continue;
        if (to != null && date.isAfter(to)) continue;
      }

      logs.add(map);
    }

    // Sort newest first.
    logs.sort((a, b) {
      final aDate = a['completed_at'] as String? ?? '';
      final bDate = b['completed_at'] as String? ?? '';
      return bDate.compareTo(aDate);
    });

    return logs;
  }

  /// Get exercise logs actually logged on a specific date.
  /// Returns entries with their Hive key injected as `id` so consumers
  /// can drive edits, deletions, etc.
  ///
  /// APK Test #15.1 / Bug F — pre-fix, returned maps did NOT carry the
  /// Hive key, so EditWorkoutLogSheet's `where(log['id'] is String)`
  /// filter stripped every row + showed "No exercise logs for this day"
  /// even when the data was present. Bug class: writer↔reader contract
  /// drift introduced when Test #6 WriteService rewrite never set an
  /// `'id'` value field on the entry map (the id IS the Hive key).
  /// Pre-Test-#6 readers iterated `box.toMap()` directly and saw the
  /// key; the indexed-path readers introduced afterward lost that
  /// visibility.
  ///
  /// Fix: inject the Hive key as `id` on the returned map (both indexed
  /// path AND legacy fallback). Also drops the legacy `type ==
  /// 'exercise_log'` filter — current WriteService doesn't write that
  /// field; use exercise_name presence as the type-discriminator.
  ///
  /// closes-diagnose: 2026-05-12-edit-log-id-injection-f4c9e1
  List<Map<String, dynamic>> getExerciseLogsForDate(DateTime date) {
    final dateStr = formatDateKey(date);

    // Try indexed lookup first — O(k) where k = exercises logged that day.
    // Index written by completeWorkout() for new data.
    final indexKey = 'exercise_log_index_$dateStr';
    final index = _hive.workoutBox.get(indexKey);
    if (index is List && index.isNotEmpty) {
      final logs = <Map<String, dynamic>>[];
      for (final id in index) {
        final raw = _hive.workoutBox.get(id);
        if (raw is Map) {
          final m = Map<String, dynamic>.from(raw);
          // Bug F — Hive key is the id; inject so consumers can edit/delete.
          m['id'] = id;
          logs.add(m);
        }
      }
      if (logs.isNotEmpty) return logs;
    }

    // Fallback: pre-index data (legacy entries without exercise_log_index_$date).
    // Use the lazily-built secondary date index instead of scanning the entire box.
    final cachedKeys = _ensureExlogDateIndex()[dateStr] ?? const [];
    final logs = <Map<String, dynamic>>[];
    for (final key in cachedKeys) {
      final raw = _hive.workoutBox.get(key);
      if (raw is! Map) continue;
      final map = Map<String, dynamic>.from(raw);
      // Bug F — discriminator is exercise_name presence, NOT a 'type'
      // field. The Test #6 WriteService stopped writing 'type'.
      if (map['exercise_name'] == null) continue;
      // Bug F — inject Hive key as `id` so the legacy-fallback returned
      // shape matches the indexed-path shape.
      map['id'] = key;
      logs.add(map);
    }

    return logs;
  }

  /// Sum of `volume_kg` across every `exlog_*` row in Hive — the user's
  /// lifetime kg lifted across every recorded weight_reps / weighted
  /// bodyweight set. Used by Test #10 obs 2 lifetime ladder summary tile.
  ///
  /// Falls back to `weight_kg × reps_completed` for legacy rows missing
  /// `volume_kg` (pre-Test #6 logs). Bodyweight / timed / cardio logs
  /// have no weight component and are skipped by the volume_kg=0 check.
  double totalLifetimeVolumeKg() {
    var total = 0.0;
    final all = _hive.workoutBox.toMap();
    for (final entry in all.entries) {
      final key = entry.key;
      if (key is! String || !key.startsWith('exlog_')) continue;
      final raw = entry.value;
      if (raw is! Map) continue;
      // OI-538 4e-ii-a1: the one per-row rule (exercise_volume.dart), shared
      // with the Service Record total.
      total += exlogRowVolume(raw);
    }
    return total;
  }

  // ── PRs ──────────────────────────────────────────────────────

  /// Loads personal records for ALL exercises the user has ever logged.
  ///
  /// Single pass over workoutBox `exlog_*` keys. Groups by exercise name,
  /// tracks best per-set value. Returns sorted by most recent date first.
  ///
  /// audit-2026-05-16 reader-side / R2 — fixed compounded drift:
  /// 1. Filter changed from `raw['type'] != 'exercise_log'` (modern
  ///    `WorkoutWriteService.logExercise` never stamps `type`) to key-
  ///    prefix `exlog_*` (consistent with `_getPersonalRecords` post-
  ///    Test #8 / Theme D fix).
  /// 2. Per-set MAX is now read from canonical `sets[]` array — not from
  ///    the fictional `best_single_set_reps` / `best_single_set_duration`
  ///    fields that the writer never produces.
  /// 3. The legacy fallback `reps_completed / sets_completed.clamp(1,999)`
  ///    is gone — `reps_completed` is SUM (Test #6 writer contract),
  ///    `sets_completed` is null on modern rows → was returning SUM as
  ///    "best per-set" (live bug surfaced as Push Up 100 reps,
  ///    Hanging Leg Raise 85 reps, Jump Rope 5m).
  /// closes-diagnose: 2026-05-16-pr-cumulative-bug
  List<ExercisePR> loadAllExercisePRs() {
    final bestMap = <String, ExercisePR>{};
    // The day each current best was achieved (null = no resolvable day), for
    // the tie rule below.
    final bestDay = <String, String?>{};

    // The one exlog key predicate; same key order as the box.
    final rows = WorkoutReadService.exlogRows(_hive.workoutBox).toList();

    // The ONE per-row value rule and the ONE unit per exercise, shared with
    // the PR series (`exercise_pr_series.dart`): per-set MAX through
    // WorkoutReadService; km or seconds for cardio (OI-389); a row in another
    // unit than the exercise's latest one does not count (OI-761).
    for (final (:log, :nameKey, value: v, :day) in exercisePrRowsOf(rows)) {
      final name = (log['exercise_name'] as String).trim();

      // U2 (plan coach-history-correctness-client): the PR's date is the
      // workout DAY (`date`, then `created_at`) through the canonical reader.
      // `created_at` first dated a restored edited or moved log to the day it
      // was last written; only restored rows carry it (the cloud write time).
      final dayKey = WorkoutReadService.istDateForExlogRow(log) ?? '';
      final date = DateTime.tryParse(dayKey) ?? DateTime(2020);

      // Strictly greater wins; on an equal value the EARLIER resolved day
      // wins, so the PR's date is the first day the best was achieved
      // whatever order the keys sort in.
      final existing = bestMap[nameKey];
      if (existing == null ||
          exercisePrRowReplaces(
            value: v.value,
            day: day,
            bestValue: existing.bestValue,
            bestDay: bestDay[nameKey],
          )) {
        bestMap[nameKey] = ExercisePR(
          exerciseName: name,
          loggingType: v.loggingType,
          bestValue: v.value,
          date: date,
          unit: v.statedUnit,
        );
        bestDay[nameKey] = day;
      }
    }

    // Newest day first; PRs on the same day (the date is now a day, not a
    // timestamp) in a stable order by exercise name.
    final result = bestMap.values.toList()
      ..sort((a, b) {
        final c = b.date.compareTo(a.date);
        return c != 0
            ? c
            : a.exerciseName.toLowerCase().compareTo(b.exerciseName.toLowerCase());
      });
    return result;
  }

  /// The best value per workout day for every exercise in [prs] (the list
  /// [loadAllExercisePRs] returned), keyed by `exercisePrNameKey`. One read of
  /// the exlog rows; the Home PR sparklines and the trend sheet draw from it.
  Map<String, ExercisePrSeries> loadAllExercisePrSeries(List<ExercisePR> prs) {
    if (prs.isEmpty) return const {};
    return buildExercisePrSeries(
      WorkoutReadService.exlogRows(_hive.workoutBox).toList(),
      prs,
    );
  }

  /// Days trained in each of the last four IST Monday-to-Sunday weeks.
  ///
  /// Index 0 = the week that holds today (IST, seam-aware via [istTodayStr]),
  /// 1 = the week before, 2 and 3 the two before that. The rule is the pure
  /// [weeklyTrainedDayCounts]; this method only collects the `date` of every
  /// `workout_log` row. Readers: the Reports "This Week" tile and the four
  /// Workout Frequency bars.
  ///
  /// OI-644 (founder decision W4, 2026-12-07): it was rolling 7-day windows
  /// counting rows, so a Monday morning showed last week's workouts as "This
  /// Week". Earlier fixes on this reader: c2e8b4, e7a2c4.
  List<int> getWeeklyWorkoutCounts() {
    final dates = <String?>[];
    for (final raw in _hive.workoutBox.values) {
      if (raw is! Map) continue;
      if (raw['type'] != 'workout_log') continue;
      final date = raw['date'];
      dates.add(date is String ? date : null);
    }
    return weeklyTrainedDayCounts(istTodayStr(), dates);
  }

  // ── Workout Adherence ────────────────────────────────────────────

  /// Workout adherence stats for a date range (OI-390 U4).
  ///
  /// One walk with the day-of-week stats ([_eligibleDaysBack]): eligible days
  /// are `planned`, completed ones `completed`, the rest `missed`. Today counts
  /// only once it is completed. `rate_percent` is OMITTED when nothing was
  /// eligible: an absent denominator is not 0% (OI-390 class (a)).
  Map<String, int> getWorkoutAdherence({int days = 30}) {
    final walked = _eligibleDaysBack(days, includeTodayIfCompleted: true);
    final planned = walked.length;
    final completed =
        walked.where((d) => d.kind == ScheduleDayKind.completed).length;
    return {
      'planned': planned,
      'completed': completed,
      'missed': planned - completed,
      if (planned > 0) 'rate_percent': completed * 100 ~/ planned,
    };
  }

  // ── Day-of-Week Completion Stats ─────────────────────────────────

  /// Day-of-week completion over the last [weeks] weeks (OI-390 U2). Replaces
  /// `getDayOfWeekCompletionRates`, which reported a weekday with nothing
  /// scheduled as 0% done ("You skip Sunday workouts 100% of the time").
  /// Only weekdays with at least one eligible day appear.
  DayOfWeekStats getDayOfWeekCompletionStats({int weeks = 8}) {
    final days = _eligibleDaysBack(weeks * 7);
    final eligible = <int, int>{};
    final completed = <int, int>{};
    final first = <int, String>{};
    for (final d in days) {
      eligible[d.isoWeekday] = (eligible[d.isoWeekday] ?? 0) + 1;
      if (d.kind == ScheduleDayKind.completed) {
        completed[d.isoWeekday] = (completed[d.isoWeekday] ?? 0) + 1;
      }
      first.putIfAbsent(d.isoWeekday, () => d.istDate);
    }
    return DayOfWeekStats(
      byIsoWeekday: {
        for (final w in eligible.keys)
          w: (
            eligible: eligible[w]!,
            completed: completed[w] ?? 0,
            firstIstDate: first[w]!,
          ),
      },
      days: days,
    );
  }

  // ── Days Since Last Workout ──────────────────────────────────────

  /// Returns the number of days since the last logged workout.
  ///
  /// Returns -1 if no workouts have been logged.
  int getDaysSinceLastWorkout() {
    // Seam-aware (dev time-travel / year-sim), matching this file's other date
    // reads (:287/:418/:468) — missed in the earlier seam sweep. ⑦(b)'s session
    // resume cut triggers off this gap, so its behavioral test drives it via
    // setTestClockTo; release-identical to DateTime.now().
    final now = nowWall();
    DateTime? lastDate;

    for (final raw in _hive.workoutBox.values) {
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      if (log['type'] != 'workout_log') continue;
      final dateStr = log['date'] as String?;
      if (dateStr == null) continue;
      final date = DateTime.tryParse(dateStr);
      if (date == null) continue;

      if (lastDate == null || date.isAfter(lastDate)) {
        lastDate = date;
      }
    }

    if (lastDate == null) return -1;
    return now.difference(lastDate).inDays;
  }

  // ── Workouts in Last N Days ──────────────────────────────────────

  /// Counts workouts logged within the last [days] days.
  int getWorkoutsInLastDays({int days = 7}) {
    final now = DateTime.now();
    final cutoff = now.subtract(Duration(days: days));
    int count = 0;

    for (final raw in _hive.workoutBox.values) {
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      if (log['type'] != 'workout_log') continue;
      final dateStr = log['date'] as String?;
      if (dateStr == null) continue;
      final date = DateTime.tryParse(dateStr);
      if (date == null) continue;

      if (!date.isBefore(cutoff)) count++;
    }

    return count;
  }

  // ── Deprecated delegation shims (Theme D1 — Test #11) ───────────
  //
  // These methods previously wrote exlog_* entries directly to Hive using
  // the LEGACY field schema (sets_completed / sets_detail). They now delegate
  // to WorkoutWriteService.logExercise (the single source of truth per
  // docs/architecture/sync.md) which writes the CANONICAL schema (set_number / sets).
  //
  // Marked @Deprecated so callers are flagged for migration to
  // WorkoutWriteService directly. Will be removed in Test #12.

  /// Logs a single exercise's completed sets.
  ///
  /// **Deprecated:** Use [WorkoutWriteService.logExercise] directly.
  /// This shim translates the legacy (exerciseId, weightKg, reps, sets)
  /// parameter shape into a single [ExerciseSet] and delegates to the
  /// canonical writer.
  @Deprecated(
    'Use WorkoutWriteService.logExercise directly. '
    'This method delegates for now; will be removed after Test #12 '
    'once all callers migrated.',
  )
  Future<WriteResult> logExercise({
    required String exerciseId,
    required String exerciseName,
    required double weightKg,
    required int reps,
    required int sets,
    String? loggingType,
    DateTime? date,
    bool fireSyncImmediately = true,
  }) async {
    final effectiveDate = date ?? DateTime.now();
    final setsList = List.generate(
      sets,
      (_) => ExerciseSet(
        weightKg: weightKg,
        reps: reps,
        durationSec: (loggingType == 'timed') ? reps : null,
      ),
    );
    return WorkoutWriteService.instance.logExercise(
      date: effectiveDate,
      exerciseName: exerciseName,
      sets: setsList,
      source: WriteSource.legacyRepository,
    );
  }

  /// Updates an existing exercise log entry identified by [logKey].
  ///
  /// **Deprecated:** Use [WorkoutWriteService.editLog] directly.
  /// This shim delegates to the canonical edit path.
  @Deprecated(
    'Use WorkoutWriteService.editLog directly. '
    'This method delegates for now; will be removed after Test #12 '
    'once all callers migrated.',
  )
  Future<WriteResult> updateExerciseLog({
    required String logKey,
    required Map<String, dynamic> updates,
  }) async {
    return WorkoutWriteService.instance.editLog(
      logKey: logKey,
      updates: updates,
      source: WriteSource.legacyRepository,
    );
  }

  // ── Custom Exercise Creation ─────────────────────────────────

  /// Creates a new custom exercise in the user's library.
  ///
  /// Mirrors the write performed by `CreateCustomExerciseSheet._save()` so
  /// AI-coach-created customs are byte-identical to UI-created customs:
  ///   - Deterministic v5 UUID per docs/architecture/database.md
  ///     (namespace `5a1f0b0c-9dad-11d1-80b4-00c04fd430c8`,
  ///     name = `<user_id>|exercise|<lower(name)>`).
  ///   - Same map shape (id / name / category / logging_type / default_sets
  ///     / default_reps? / default_duration_seconds? / primary_muscles /
  ///     equipment_needed / is_custom / type / submitted_to_library /
  ///     approved_for_library / created_at).
  ///   - Stored under `custom_exercise_<millisSinceEpoch>` in customBox.
  ///   - Fires `syncCustomItemsNow()` (writes the
  ///     `user_custom_exercises` row) and `pushSnapshot()` (refreshes the
  ///     AI coach context — without this, the new exercise is invisible
  ///     to the coach until next app launch — see CLAUDE.md "Custom
  ///     exercise invisible to AI coach" bug).
  ///
  /// Returns the deterministic exercise ID. Throws
  /// [CreateCustomExerciseException] for invalid input, duplicate name, or a
  /// failed Hive write (`write_failed`).
  ///
  /// This is the ONE create path for custom exercises — the AI coach tool AND
  /// `CreateCustomExerciseSheet` both call it (diagnose `d5c2e8`; the sheet
  /// used to put the row straight into customBox, skipping the duplicate
  /// guard, the 60-char cap and the writer's stamps). [defaultReps] is a
  /// String because the sheet accepts ranges like "8-12". A null [equipment]
  /// stores `equipment_needed: []` (no requirement) — the sheet has no
  /// equipment field.
  Future<String> createCustomExercise({
    required String name,
    required String category,
    String? equipment,
    required String loggingType,
    List<String>? primaryMuscles,
    int defaultSets = 3,
    String? defaultReps,
    int? defaultDurationSeconds,
    bool submittedToLibrary = false,
  }) async {
    final trimmed = pgSafeText(name).trim();
    // OI-604: the one name rule (the sheet and the coach tool run it too).
    final nameError = customNameError(name, what: 'Exercise');
    if (nameError != null) {
      throw CreateCustomExerciseException('invalid_input', nameError);
    }
    // number-field 3c-2d (9b4f2e): the coach tool's bounds, for both doors
    // (the sheet checks the same rule first and shows it inline).
    final boundsError = customExerciseDefaultsError(const {}, {
      'default_sets': defaultSets,
      'default_reps': ?defaultReps,
      'default_duration_seconds': ?defaultDurationSeconds,
    });
    if (boundsError != null) {
      throw CreateCustomExerciseException('invalid_input', boundsError);
    }

    // Deterministic v5 UUID per docs/architecture/database.md. The sheet and
    // the AI tool both create through here, so the id is computed in one
    // place — keeps cross-device upserts idempotent.
    const customNs = '5a1f0b0c-9dad-11d1-80b4-00c04fd430c8';
    final userId = SupabaseService.instance.currentUser?.id ?? 'anon';
    final id = const Uuid()
        .v5(customNs, '$userId|exercise|${trimmed.toLowerCase()}');

    // Serialize the check-then-write below across ALL creates (B-pass F2,
    // d5c2e8). The duplicate guard is a read before an awaited write, and the
    // writer's lock keys on the ms-based Hive key, not the id — so without
    // this a double-tapped SAVE (or a UI + AI-coach create of the same name)
    // both pass the guard and write two rows sharing one id.
    final previous = _customCreateTail;
    final done = Completer<void>();
    _customCreateTail = done.future;
    await previous;
    try {
      return await _createCustomExerciseLocked(
        id: id,
        trimmed: trimmed,
        category: category,
        equipment: equipment,
        loggingType: loggingType,
        primaryMuscles: primaryMuscles,
        defaultSets: defaultSets,
        defaultReps: defaultReps,
        defaultDurationSeconds: defaultDurationSeconds,
        submittedToLibrary: submittedToLibrary,
      );
    } finally {
      done.complete();
    }
  }

  static Future<void> _customCreateTail = Future<void>.value();

  Future<String> _createCustomExerciseLocked({
    required String id,
    required String trimmed,
    required String category,
    required String? equipment,
    required String loggingType,
    required List<String>? primaryMuscles,
    required int defaultSets,
    required String? defaultReps,
    required int? defaultDurationSeconds,
    required bool submittedToLibrary,
  }) async {
    // Duplicate-name guard: ONE NAME ONCE (founder 2026-11-25, OI-348 walk A16). Logs are
    // keyed by the exercise name (`exlogKey`), so a second exercise with a taken name would
    // share the first one's history and the pickers would show two rows that look the same.
    // Taken = `isNameTaken`: the exercise list holds it as a name or an older name, OR one
    // of the user's own exercises carries it (any id scheme: an older row's id is not this
    // v5 id). Case, repeated spaces and curly apostrophes are ignored.
    final customBox = _hive.customBox;
    var taken = ExerciseRepository.instance.isNameTaken(trimmed);
    if (!taken) {
      // The raw id scan over every row, as before: one id must never name two rows.
      for (final k in customBox.keys) {
        final v = customBox.get(k);
        if (v is Map && v['id'] == id) {
          taken = true;
          break;
        }
      }
    }
    if (taken) {
      throw CreateCustomExerciseException(
        'duplicate_name',
        WardroomCopy.customExerciseNameTakenTemplate
            .replaceAll('{exercise}', trimmed),
      );
    }

    // Two creates can land in the same millisecond; never reuse a key, or the
    // second put would overwrite a different exercise.
    var ms = DateTime.now().millisecondsSinceEpoch;
    while (customBox.get('custom_exercise_$ms') != null) {
      ms++;
    }
    final key = 'custom_exercise_$ms';
    final exercise = <String, dynamic>{
      'id': id,
      'name': trimmed,
      'category': category,
      'logging_type': loggingType,
      'default_sets': defaultSets,
      // Match the sheet's conditional shape: only store reps when
      // logging_type is rep-based; only store duration when timed.
      'default_reps': ?defaultReps,
      'default_duration_seconds': ?defaultDurationSeconds,
      'primary_muscles': primaryMuscles ?? <String>[],
      // ⑥ slice A: normalize the caller-supplied (AI/free-text) equipment to the
      // canonical vocab so a custom exercise's equipment_needed matches the
      // library's (and slice B's item-filter can read it). May be [] if the
      // token is unmappable — [] = no equipment requirement (never over-excludes).
      'equipment_needed': equipment == null
          ? <String>[]
          : EquipmentVocab.normalize(<String>[equipment]),
      'is_custom': true,
      'type': 'exercise',
      'submitted_to_library': submittedToLibrary,
      'approved_for_library': false,
      'created_at': DateTime.now().toIso8601String(),
    };

    // Audit 2026-05-20 / A3: route through WorkoutWriteService
    // .upsertCustomExercise (was direct customBox.put + duplicated sync
    // fanout). Service handles lock, telemetry pair, sync fan-out.
    await WorkoutWriteService.instance.upsertCustomExercise(
      key: key,
      exercise: exercise,
      source: WriteSource.manual,
    );

    // Judge the write by the ROW, not by the WriteResult: the service can
    // return `fail` after a successful put (its sync kick sits inside the same
    // try), and a row that IS in Hive must not be reported as lost — the user
    // would retry and hit the duplicate guard. Only an absent row is a failure.
    if (!customExerciseRowLanded(customBox.get(key), id)) {
      throw CreateCustomExerciseException(
        'write_failed',
        'Could not save "$trimmed". Try again.',
      );
    }

    return id;
  }

  /// Deletes the custom exercise at [hiveKey] (plan
  /// `docs/plans/custom-exercise-delete.md` 2.7): the writer's result, so the
  /// sheet can word `exercise_locked` and `not_found`.
  Future<WriteResult> deleteCustomExercise(String hiveKey) =>
      WorkoutWriteService.instance.deleteCustomExercise(hiveKey);

  // ── Custom Template Creation (Phase D.6) ─────────────────────

  /// The rows one [createTemplate] call will write, in day order. Pure, and
  /// the ONE place the call's skip and naming rules live: the name check and
  /// the write loop both walk this list, so they cannot disagree.
  ///   - a day with no valid exercise (an id and a name) is left out: the
  ///     model sometimes emits a placeholder day, and what can be created is;
  ///   - a missing or blank `dayName` is `Day N` (N = the day's place in the
  ///     INPUT list);
  ///   - the row is named `<name> - <dayName>`, and just `<name>` only when the
  ///     INPUT has exactly one day (a three-day call with two empty days still
  ///     saves `<name> - <dayName>`).
  /// The day name a [createTemplate] call uses for `days[i]`: the trimmed
  /// `dayName`, or `Day N` (N = the day's place in the INPUT list) when it is
  /// missing or blank. One rule for the row name and every message that
  /// names the day (B-pass seat B finding 4a).
  @visibleForTesting
  static String templateDayName(List<Map<String, dynamic>> days, int i) {
    final raw = (days[i]['dayName'] as String?)?.trim();
    return raw == null || raw.isEmpty ? 'Day ${i + 1}' : raw;
  }

  @visibleForTesting
  static List<
          ({String name, List<Map<String, dynamic>> exercises, int? weekday})>
      plannedTemplateRows({
    required String name,
    required List<Map<String, dynamic>> days,
    List<int>? assignedDays,
  }) {
    final assignedDaysSorted =
        assignedDays != null ? (List<int>.from(assignedDays)..sort()) : null;
    final rows =
        <({String name, List<Map<String, dynamic>> exercises, int? weekday})>[];
    for (int i = 0; i < days.length; i++) {
      final day = days[i];
      final dayName = templateDayName(days, i);

      // Translate the tool's per-exercise shape to the Hive shape that
      // `_syncWorkoutTemplates` and the active-workout flow already
      // understand (`exercise_id` / `exercise_name` / `sets` / `reps` /
      // `rest_seconds`).
      final exercises = <Map<String, dynamic>>[];
      for (final raw in (day['exercises'] as List?) ?? const []) {
        if (raw is! Map) continue;
        final ex = Map<String, dynamic>.from(raw);
        final exerciseId = ex['exerciseId']?.toString();
        final exerciseName = ex['exerciseName']?.toString();
        if (exerciseId == null ||
            exerciseId.isEmpty ||
            exerciseName == null ||
            exerciseName.isEmpty) {
          continue;
        }
        final mapped = <String, dynamic>{
          'exercise_id': exerciseId,
          'exercise_name': exerciseName,
          'sets': (ex['sets'] as num?)?.toInt() ?? 3,
          'reps': ex['reps']?.toString() ?? '10',
          'rest_seconds': (ex['restSeconds'] as num?)?.toInt() ?? 60,
        };
        // The type of the row the exercise was resolved to (OI-759): the
        // cloud's copy of a template would say `weight_reps` for none.
        final planned = plannedTypeAndReps(
          type: ex['loggingType'] as String?,
          reps: '${mapped['reps']}',
          seconds: (ex['durationSeconds'] as num?)?.toInt(),
        );
        if (planned.type != null) mapped['logging_type'] = planned.type;
        mapped['reps'] = planned.reps;
        exercises.add(mapped);
      }
      if (exercises.isEmpty) continue;

      rows.add((
        name: days.length == 1 ? name : '$name - $dayName',
        exercises: exercises,
        // Mirror the Template Builder behaviour — a single weekday is
        // attached when the AI provided a 1:1 days/assignedDays mapping.
        weekday: assignedDaysSorted != null && i < assignedDaysSorted.length
            ? assignedDaysSorted[i]
            : null,
      ));
    }
    return rows;
  }

  /// [days] with every exercise resolved to the row it names (OI-538 Landing
  /// 3d-ii), as NEW maps (the input is not changed): `exerciseId` and
  /// `exerciseName` become the resolved row's id and name. The coach sends
  /// names, so `exerciseId` is tried as an id first
  /// (`SwapService.coachExerciseById`: a real id always wins), then
  /// `exerciseName` as a name, then `exerciseId` as a name
  /// (`SwapService.coachExerciseByName`): the typed name wins over a library
  /// name put in the id field. `loggingType` becomes that exercise's
  /// type (`WorkoutWriteService.loggingTypeOf`), else the row's. An exercise
  /// [plannedTemplateRows] would skip (an empty id or name) is left as it is. Throws
  /// [CreateTemplateException] `unknown_exercise` for the first that resolves
  /// to nothing. The name keys are computed once per call.
  @visibleForTesting
  static List<Map<String, dynamic>> resolveTemplateExercises(
      HiveService hive, List<Map<String, dynamic>> days) {
    final keyOf = cachedExerciseDuplicateKey();
    return [
      for (final day in days)
        {
          ...day,
          if (day['exercises'] is List)
            'exercises': [
              for (final raw in day['exercises'] as List)
                if (raw is! Map)
                  raw
                else
                  _resolveTemplateExercise(
                      hive, Map<String, dynamic>.from(raw), keyOf),
            ],
        },
    ];
  }

  /// The type the row of [ex] (an exercise of the coach's template, as it was
  /// sent) will have when it is saved: of the exercise its id or name resolves
  /// to, as [resolveTemplateExercises]. Null when nobody knows it.
  static String? templateExerciseTypeOf(Map<String, dynamic> ex) {
    try {
      return _resolveTemplateExercise(HiveService.instance, ex,
          cachedExerciseDuplicateKey())['loggingType'] as String?;
    } catch (_) {
      // Unknown (the save will refuse it), or the boxes are closed.
      return null;
    }
  }

  /// The model's typed name as the refusal quotes it: one line, at most 60
  /// characters (the schema sets no maximum; B-pass seat B). A name that is
  /// only whitespace quotes the typed id instead (B-pass delta seat F3).
  static String _refusalName(String typed, String fallback) {
    var flat = typed.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (flat.isEmpty) flat = fallback.replaceAll(RegExp(r'\s+'), ' ').trim();
    final runes = flat.runes.toList();
    return runes.length <= 60
        ? flat
        : '${String.fromCharCodes(runes.take(60))}\u2026';
  }

  static Map<String, dynamic> _resolveTemplateExercise(HiveService hive,
      Map<String, dynamic> ex, String Function(String) keyOf) {
    final exerciseId = ex['exerciseId']?.toString();
    final exerciseName = ex['exerciseName']?.toString();
    if (exerciseId == null ||
        exerciseId.isEmpty ||
        exerciseName == null ||
        exerciseName.isEmpty) {
      return ex;
    }
    final row = SwapService.coachExerciseById(hive, exerciseId) ??
        SwapService.coachExerciseByName(hive, exerciseName, keyOf: keyOf) ??
        SwapService.coachExerciseByName(hive, exerciseId, keyOf: keyOf);
    if (row == null) {
      throw CreateTemplateException(
        'unknown_exercise',
        '"${_refusalName(exerciseName, exerciseId)}" is not in your exercise library. '
        '${switch (SwapService.didYouMeanExercise(hive, exerciseName)) {
              null => 'Create it first, then ask again.',
              final maybe => '$maybe If not, create it first, then ask again.',
            }}',
      );
    }
    final id = row['id']?.toString() ?? '';
    final name = row['name']?.toString() ?? '';
    final storedName = name.trim().isEmpty ? exerciseName : name;
    final type = row['logging_type'];
    return {
      ...ex,
      'loggingType': WorkoutWriteService.loggingTypeOf(storedName) ??
          (type is String && type.isNotEmpty ? type : null),
      'exerciseId': id.isEmpty ? exerciseId : id,
      'exerciseName': storedName,
    };
  }

  /// Creates one or more custom workout templates in the user's library
  /// (Phase D.6 — `createCustomTemplate` AI coach tool).
  ///
  /// A template is ONE workout (the Template Builder is single-day, and so is
  /// every reader: [TemplatesNotifier], `_syncWorkoutTemplates`,
  /// `WorkoutScheduleService.assignTemplateToDate`), so each `days[]` entry
  /// becomes its own template named `"<name> - <dayName>"`, written the way
  /// [TemplatesNotifier.saveTemplate] writes one: through
  /// `WorkoutWriteService.upsertTemplate`, under a `newTemplateKey()` id.
  /// Nothing links the days of one call: the coach schedules each by its own
  /// id (Landing 2b; the `group_*` fields this method once wrote lived only
  /// until the next template restore).
  ///
  /// One name once (`TemplateNames`): every name this call would write is
  /// checked against the library and against the call's other days BEFORE the
  /// first write. `created_at` is one base stamp plus one millisecond per day,
  /// so the days sort in the coach's order (`templatesInLibraryOrder`).
  ///
  /// Each `days[i]` map MUST contain:
  ///   - `dayName` (String)
  ///   - `exercises` (List<Map>) where each exercise has:
  ///       `exerciseId`, `exerciseName`, `sets`, `reps`,
  ///       optional `restSeconds`, optional `durationSeconds`
  ///
  /// The write service fires the workout sync and the snapshot push for each
  /// row, so the cloud rows AND the AI coach snapshot pick up the new
  /// templates at once.
  ///
  /// Returns the created templates (`id`, `name`) in day order. Throws
  /// [CreateTemplateException]: `invalid_input`, `unknown_exercise` (an
  /// exercise that names no row, before any write), `duplicate_name`,
  /// `duplicate_exercise`, or `write_failed` (the rows this call had already
  /// written are deleted again, so a failure leaves nothing behind).
  Future<List<({String id, String name})>> createTemplate({
    required String name,
    String? description,
    required List<Map<String, dynamic>> days,
    List<int>? assignedDays,
  }) async {
    final trimmed = pgSafeText(name).trim();
    days = [for (final day in days) pgSafeRow(day)];
    // OI-604: the one name rule, on the stem (the builder and the coach tool
    // run it too).
    final nameError = customNameError(name, what: 'Template');
    if (nameError != null) {
      throw CreateTemplateException('invalid_input', nameError);
    }
    if (days.isEmpty) {
      throw const CreateTemplateException(
        'invalid_input',
        'Template must contain at least one day.',
      );
    }

    // OI-538 Landing 3d-ii: the coach sends exercise NAMES (no snapshot key
    // carries a library id). Every exercise is resolved to a real row BEFORE
    // anything is written; the rows store the resolved id and name, and every
    // check below walks this one resolved list.
    final resolvedDays = resolveTemplateExercises(_hive, days);

    final planned = plannedTemplateRows(
        name: trimmed, days: resolvedDays, assignedDays: assignedDays);
    if (planned.isEmpty) {
      throw const CreateTemplateException(
        'invalid_input',
        'Template had no valid exercises in any day.',
      );
    }

    // One name once, checked BEFORE the first write so a refusal leaves no
    // partial multi-day template: each name against the library, and against
    // the other days of this call.
    final namesInCall = <String>{};
    for (final row in planned) {
      if (TemplateNames.takenBy(row.name) != null) {
        throw CreateTemplateException(
          'duplicate_name',
          TemplateNames.alreadyExistsMessage(row.name),
        );
      }
      if (!namesInCall.add(exerciseDuplicateKey(row.name))) {
        throw CreateTemplateException(
          'duplicate_name',
          'Two days of this template would both be saved as "${row.name}". '
              'Give each day its own name.',
        );
      }
    }

    // OI-358: one name per day, checked BEFORE the first put so a refusal leaves
    // no partial multi-day template. Same skip rule as the write loop below: a
    // row it would drop cannot refuse. On the RESOLVED names (3d-ii), so two
    // names of one exercise are one name; the day name is indexed on the
    // input days, as the write's.
    for (int i = 0; i < resolvedDays.length; i++) {
      final seen = <String>{};
      for (final raw in (resolvedDays[i]['exercises'] as List?) ?? const []) {
        if (raw is! Map) continue;
        final exerciseId = raw['exerciseId']?.toString();
        final exerciseName = raw['exerciseName']?.toString();
        if (exerciseId == null ||
            exerciseId.isEmpty ||
            exerciseName == null ||
            exerciseName.isEmpty) {
          continue;
        }
        if (!seen.add(exerciseNameKey(exerciseName))) {
          final dayName = templateDayName(resolvedDays, i);
          throw CreateTemplateException(
            'duplicate_exercise',
            '"$exerciseName" is listed twice in $dayName.',
          );
        }
      }
    }

    // The write service's own stamp convention (IST wall time), one
    // millisecond apart per day so the library lists them in this order.
    final base =
        DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    final written = <({String id, String name})>[];
    for (int i = 0; i < planned.length; i++) {
      final row = planned[i];
      // OI-252: a real UUID identity per day, not a legacy tmpl_<ms+i> key.
      final id = WorkoutWriteService.instance.newTemplateKey();
      final result = await WorkoutWriteService.instance.upsertTemplate(
        templateId: id,
        template: <String, dynamic>{
          'name': row.name,
          'exercises': row.exercises,
          'exercise_count': row.exercises.length,
          'workout_type': 'custom',
          'created_at':
              base.add(Duration(milliseconds: i)).toIso8601String(),
          if (description != null && description.isNotEmpty)
            'description': description,
          if (row.weekday != null) 'assigned_days': <int>[row.weekday!],
        },
        source: WriteSource.aiCoach,
      );
      if (!result.success) {
        // Nothing of a failed call stays: a split with a day missing is not
        // what was asked for, and its names would block the retry. That
        // includes THIS row when its put landed before the write reported a
        // failure (the write service's catch-all runs after the put; B-pass
        // seat B finding 1).
        // The probe reads the box, which throws when it is unavailable (an
        // ownership mismatch, the empty stub). Unknown is treated as landed:
        // the delete is tried and reports its own failure, so the caller
        // still gets `write_failed` (delta seat finding 3).
        bool thisRowLanded;
        try {
          thisRowLanded = HiveService.instance.workoutBox.get(id) != null;
        } catch (_) {
          thisRowLanded = true;
        }
        final toRemove = [
          for (final done in written) done.id,
          if (thisRowLanded) id,
        ];
        final notRemoved = <String>[];
        for (final rowId in toRemove) {
          final deleted =
              await WorkoutWriteService.instance.deleteTemplate(rowId);
          if (!deleted.success) notRemoved.add(rowId);
        }
        if (notRemoved.isNotEmpty) {
          // A row left behind holds its name: the retry will say the name is
          // taken, which is then true. Reported, not hidden (finding 4d).
          unawaited(ErrorTelemetry.logEvent(
              'create_template_rollback_delete_failed',
              message: '${notRemoved.length} of ${toRemove.length} rows'));
        }
        throw const CreateTemplateException(
          'write_failed',
          "Couldn't save that template. Try again.",
        );
      }
      written.add((id: id, name: row.name));
    }

    return written;
  }

  // ── Helpers ───────────────────────────────────────────────────

  String _formatDate(DateTime date) => formatDateKey(date);

  /// Every exercise log's volume by the one row rule (`exlogRowVolume`),
  /// the rule [totalLifetimeVolumeKg] uses. Returned
  /// as a list of doubles so callers can sum / aggregate. Reads
  /// raw box once — O(n) over the workoutBox key set, called only
  /// from Profile Service Record on screen build (rare).
  List<double> getAllExerciseLogKeysForLifetimeSum() {
    final out = <double>[];
    // OI-538 4e-ii-a1: the one per-row rule (exercise_volume.dart). It summed
    // stored `volume_kg` only, so a restored row with no sets counted 0 here
    // and weight x reps on the Rank Ladder.
    for (final v in WorkoutReadService.exlogRows(_hive.workoutBox)) {
      out.add(exlogRowVolume(v));
    }
    return out;
  }
}

/// PURE — did a custom-exercise create actually land? True only when the row
/// read back from the write key is a map carrying the expected [id].
/// [WorkoutRepository.createCustomExercise] judges success by this rather
/// than by the `WriteResult` (which can report `fail` after a successful put).
bool customExerciseRowLanded(Object? row, String id) =>
    row is Map && row['id'] == id;

/// Thrown by [WorkoutRepository.createCustomExercise] for input validation
/// failures or duplicate names. [code] is one of:
///   - `invalid_input` — name empty / too long / other validation
///   - `duplicate_name` — an exercise with the same deterministic ID
///     already exists in the user's library
///   - `write_failed` — the row is not in customBox after the write
///   - `other` — unexpected
class CreateCustomExerciseException implements Exception {
  final String code;
  final String message;
  const CreateCustomExerciseException(this.code, this.message);
  @override
  String toString() => 'CreateCustomExerciseException($code): $message';
}

/// Thrown by [WorkoutRepository.createTemplate] (Phase D.6 createCustomTemplate)
/// for input validation failures or duplicate names. [code] is one of:
///   - `invalid_input` — name empty / too long / no days / no valid exercises
///   - `duplicate_name` — a template with the same deterministic group ID
///     already exists in the user's library
///   - `other` — unexpected
class CreateTemplateException implements Exception {
  final String code;
  final String message;
  const CreateTemplateException(this.code, this.message);
  @override
  String toString() => 'CreateTemplateException($code): $message';
}

/// Days trained in each of the last four IST Monday-to-Sunday weeks (OI-644).
/// Index 0 = the week that holds [todayIst] (`YYYY-MM-DD`), 1 = the week
/// before, ... 3. A day counts once however many rows carry it; a day after
/// [todayIst] and a date that does not start with `YYYY-MM-DD` count nowhere.
/// UTC calendar arithmetic on the date parts (as [istWeekMondayOf]), so the
/// result is the same in every device zone.
@visibleForTesting
List<int> weeklyTrainedDayCounts(String todayIst, Iterable<String?> logDates) {
  final counts = <int>[0, 0, 0, 0];
  DateTime? dayOf(String s) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
    if (m == null) return null;
    return DateTime.utc(
        int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }

  DateTime mondayOf(DateTime day) =>
      day.subtract(Duration(days: day.weekday - 1));

  final today = dayOf(todayIst);
  if (today == null) return counts;
  final thisMonday = mondayOf(today);
  // Sets of NORMALISED days: two rows of one day, or two spellings of it,
  // are one day trained.
  final weeks = [for (var i = 0; i < 4; i++) <DateTime>{}];
  for (final date in logDates) {
    if (date == null) continue;
    final day = dayOf(date);
    if (day == null || day.isAfter(today)) continue;
    // Both are Mondays at UTC midnight: the division is exact.
    final weeksAgo = thisMonday.difference(mondayOf(day)).inDays ~/ 7;
    if (weeksAgo < 0 || weeksAgo > 3) continue;
    weeks[weeksAgo].add(day);
  }
  return [for (final w in weeks) w.length];
}

/// One walked schedule day (OI-390). [weekMondayIstDate] groups IST Mon–Sun
/// weeks ([istWeekMondayOf]).
typedef EligibleScheduleDay = ({
  String istDate,
  int isoWeekday,
  String weekMondayIstDate,
  ScheduleDayKind kind,
});

/// [WorkoutRepository.getDayOfWeekCompletionStats] result (OI-390).
class DayOfWeekStats {
  const DayOfWeekStats({required this.byIsoWeekday, required this.days});

  /// ISO weekday (1 = Monday) → counts; only weekdays with `eligible > 0`.
  /// [firstIstDate] is that weekday's first counted day.
  final Map<int, ({int eligible, int completed, String firstIstDate})>
      byIsoWeekday;

  /// The walk, oldest first.
  final List<EligibleScheduleDay> days;
}
