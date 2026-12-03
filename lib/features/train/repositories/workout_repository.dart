import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:icanbefitter/core/copy/wardroom_copy.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/swap_service.dart' show SwapService;
import 'package:icanbefitter/core/services/streak_progress_service.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/template_names.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart'
    as core_read;
import 'package:icanbefitter/core/services/workout_schedule_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/cardio_format.dart';
import 'package:icanbefitter/core/utils/date_utils.dart';
import 'package:icanbefitter/core/utils/equipment_vocab.dart';
import 'package:icanbefitter/core/utils/exercise_name_identity.dart';
import 'package:icanbefitter/core/utils/gap_policy.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/schedule_day_eligibility.dart';
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:uuid/uuid.dart';

import '../services/exercise_pr_series.dart';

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
        return '${bestValue.toInt()} reps';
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
  /// days before the anchor and days [classifyScheduleDay] excludes. Reads go
  /// through `getScheduleForDate` (hides moved/dropped).
  List<EligibleScheduleDay> _eligibleDaysBack(int days,
      {bool includeTodayIfCompleted = false}) {
    final now = nowWall();
    final anchorKey = _earliestUserAnchorKey();
    final out = <EligibleScheduleDay>[];
    for (var i = includeTodayIfCompleted ? 0 : 1; i <= days; i++) {
      final t = now.subtract(Duration(days: i));
      final kind = classifyScheduleDay(_schedule.getScheduleForDate(t));
      if (kind == ScheduleDayKind.excluded) continue;
      if (i == 0 && kind != ScheduleDayKind.completed) continue;
      final istDate = istDateStr(t);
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
      if (restoreSettled && _hasAnyScheduleRow()) {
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
  /// AI snapshot (ai_snapshot_builder) + predictions (prediction_service) read this
  /// cloud value, so they saw the old count (the founder's "streak 1 after idle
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
    // (user_repository.dart:146) — call it ONCE; don't double-push the upsert.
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
  int _calculateStreak({required bool consume}) {
    int streak = 0;
    final today = nowWall(); // seam-aware (dev time-travel / year-sim)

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

      // Workout day
      if (status == 'completed') {
        streak += 1;
      } else if (i == 0) {
        // Today's workout not done YET — don't penalize
        continue;
      } else if (usedDates.contains(dateStr)) {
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
    if (consume && freezeConsumedThisCalc) {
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

  /// Bug #12 — Returns the hour-of-day (0-23) for the most recent [limit]
  /// completed workouts, newest first. Used by the smart streak warning to
  /// compute a personalised "general workout time" via median (more robust
  /// than mean against outliers like one late-night session).
  ///
  /// Empty list = user hasn't logged enough workouts yet → caller should
  /// fall back to a sensible default (19:00 IST per Bug #12 spec).
  List<int> getRecentWorkoutCompletionHours({int limit = 10}) {
    final hours = <int>[];
    final logs = getWorkoutLogs();
    for (final log in logs) {
      final completedAtRaw = log['completed_at'] as String?;
      if (completedAtRaw == null || completedAtRaw.isEmpty) continue;
      final completedAt = DateTime.tryParse(completedAtRaw);
      if (completedAt == null) continue;
      hours.add(completedAt.toLocal().hour);
      if (hours.length >= limit) break;
    }
    return hours;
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
      final stored = (raw['volume_kg'] as num?)?.toDouble() ?? 0.0;
      if (stored > 0) {
        total += stored;
        continue;
      }
      // Legacy fallback — derive from weight × reps.
      final weight = (raw['weight_kg'] as num?)?.toDouble() ?? 0.0;
      final reps = (raw['reps_completed'] as num?)?.toDouble() ?? 0.0;
      if (weight > 0 && reps > 0) total += weight * reps;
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

    // OI-389 pass 1: which cardio exercises have ANY km logged. Their PR is
    // in km; the rest in seconds. One unit per exercise, so a 5 km log and a
    // later 1800 s log are never compared (1800 > 5).
    final cardioWithKm = cardioExercisesWithKm(rows);

    for (final log in rows) {
      final name = (log['exercise_name'] as String? ?? '').trim();
      if (name.isEmpty) continue;
      final nameKey = name.toLowerCase();

      // U2 (plan coach-history-correctness-client): the PR's date is the
      // workout DAY (`date`, then `created_at`) through the canonical reader.
      // `created_at` first dated a restored edited or moved log to the day it
      // was last written; only restored rows carry it (the cloud write time).
      final dayKey = WorkoutReadService.istDateForExlogRow(log) ?? '';
      final date = DateTime.tryParse(dayKey) ?? DateTime(2020);

      // The ONE per-row value rule, shared with the PR series
      // (`exercise_pr_series.dart`): per-set MAX through WorkoutReadService,
      // km or seconds for cardio by pass 1.
      final v = exercisePrValueOfRow(log,
          cardioHasKm: cardioWithKm.contains(nameKey));
      if (v == null) continue;

      // Strictly greater wins; on an equal value the EARLIER resolved day
      // wins, so the PR's date is the first day the best was achieved
      // whatever order the keys sort in.
      final day = exercisePrDayOfRow(log);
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

  /// Returns the number of workouts logged per week for the last 4 weeks.
  ///
  /// Index 0 = this week, 1 = last week, 2 = 2 weeks ago, 3 = 3 weeks ago.
  ///
  /// e7a2c4: anchored on the IST calendar date (seam-aware via [istTodayStr])
  /// and bucketed by WHOLE IST calendar days — both `today` and each row's
  /// `date` are reduced to UTC-midnight so the diff is pure day arithmetic with
  /// no timezone or time-of-day drift. Pre-fix it anchored on raw
  /// `DateTime.now()` (device-local wall clock, with its time-of-day) vs a
  /// local-parsed midnight, so the "This Week" count (reports tile + 4-week
  /// frequency chart) could be off by a day near midnight or for a device in a
  /// non-IST timezone, and ignored the dev time-travel / year-sim clock seam.
  List<int> getWeeklyWorkoutCounts() {
    final weekCounts = <int>[0, 0, 0, 0];
    final today = _dayUtc(istTodayStr()); // seam-aware IST "today"
    if (today == null) return weekCounts;

    for (final raw in _hive.workoutBox.values) {
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      if (log['type'] != 'workout_log') continue;
      final dateStr = log['date'] as String?;
      if (dateStr == null) continue;
      final date = _dayUtc(dateStr);
      if (date == null) continue;

      final daysAgo = today.difference(date).inDays;
      if (daysAgo < 0) continue; // future-dated row — not in any past week
      // Sliding 7-day windows: daysAgo 0..6 = this week, 7..13 = last week, etc.
      // (a workout exactly 7 days ago is "last week" — intentional). B-pass P2.
      if (daysAgo < 7) {
        weekCounts[0]++;
      } else if (daysAgo < 14) {
        weekCounts[1]++;
      } else if (daysAgo < 21) {
        weekCounts[2]++;
      } else if (daysAgo < 28) {
        weekCounts[3]++;
      }
    }

    return weekCounts;
  }

  /// UTC-midnight DateTime for a `YYYY-MM-DD` string — used for timezone-neutral
  /// whole-day arithmetic (e7a2c4). Returns null on unparseable input.
  static DateTime? _dayUtc(String ymd) {
    final p = DateTime.tryParse(ymd);
    if (p == null) return null;
    return DateTime.utc(p.year, p.month, p.day);
  }

  // ── Exercise PR History ────────────────────────────────────────

  /// PR history for a specific exercise over time.
  ///
  /// Scans workoutBox for exercise_log entries matching [exerciseName]
  /// within [days] and returns each unique max weight+reps by date.
  /// Returns `[{date, weight_kg, reps, sets}]` ordered by date ascending.
  List<Map<String, dynamic>> getExercisePRHistory(
    String exerciseName, {
    int days = 90,
  }) {
    final now = DateTime.now();
    final cutoff = now.subtract(Duration(days: days));
    final nameLC = exerciseName.toLowerCase();

    // Group by date, track max weight per date.
    final dateMap = <String, Map<String, dynamic>>{};

    for (final raw in _hive.workoutBox.values) {
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);

      // Match exercise_log entries or workout_log exercise sub-entries
      final logName =
          (log['exercise_name'] as String? ?? '').toLowerCase();
      if (!logName.contains(nameLC)) continue;

      final dateStr = log['date'] as String?;
      if (dateStr == null) continue;
      final date = DateTime.tryParse(dateStr);
      if (date == null || date.isBefore(cutoff)) continue;

      final weight = (log['weight_kg'] as num?)?.toDouble() ?? 0;
      if (weight <= 0) continue;

      final existing = dateMap[dateStr];
      if (existing == null ||
          weight > (existing['weight_kg'] as double)) {
        dateMap[dateStr] = {
          'date': dateStr,
          'weight_kg': weight,
          'reps': (log['reps_completed'] as num?)?.toInt() ?? 0,
          // Unit 7 / OI-50 round-2 — this read ONLY the legacy key, so every
          // cloud-restored `exlog_*` row (which carries `set_number`, never
          // `sets_completed` — sync_workout.dart:762-763) reported 0 sets.
          // Consumers are the AI snapshot builder and the pattern detector,
          // so a restored user's coach reasoned over zeroed set history.
          'sets': WorkoutReadService.aggregateSetCount(log),
        };
      }
    }

    // Also scan exercise_logs embedded in workout_log entries.
    for (final raw in _hive.workoutBox.values) {
      if (raw is! Map) continue;
      final wlog = Map<String, dynamic>.from(raw);
      if (wlog['type'] != 'workout_log') continue;
      final exerciseLogs = wlog['exercise_logs'];
      if (exerciseLogs is! List) continue;

      final dateStr = wlog['date'] as String?;
      if (dateStr == null) continue;
      final date = DateTime.tryParse(dateStr);
      if (date == null || date.isBefore(cutoff)) continue;

      for (final eRaw in exerciseLogs) {
        if (eRaw is! Map) continue;
        final elog = Map<String, dynamic>.from(eRaw);
        final eName =
            (elog['exercise_name'] as String? ?? '').toLowerCase();
        if (!eName.contains(nameLC)) continue;

        final weight = (elog['weight_kg'] as num?)?.toDouble() ?? 0;
        if (weight <= 0) continue;

        final existing = dateMap[dateStr];
        if (existing == null ||
            weight > (existing['weight_kg'] as double)) {
          dateMap[dateStr] = {
            'date': dateStr,
            'weight_kg': weight,
            'reps': (elog['reps_completed'] as num?)?.toInt() ??
                (elog['reps'] as num?)?.toInt() ??
                0,
            'sets': (elog['sets_completed'] as num?)?.toInt() ??
                (elog['sets'] as num?)?.toInt() ??
                0,
          };
        }
      }
    }

    final results = dateMap.values.toList()
      ..sort((a, b) =>
          (a['date'] as String).compareTo(b['date'] as String));
    return results;
  }

  // ── Weekly Volume ────────────────────────────────────────────────

  /// Weekly volume totals (sum of weight x reps across all exercises).
  ///
  /// Returns `{weekStartDate: totalVolumeKg}` for the last [weeks] weeks.
  /// Only counts `weight_reps` type entries.
  Map<String, double> getWeeklyVolume({int weeks = 8}) {
    final now = DateTime.now();
    final cutoff = now.subtract(Duration(days: weeks * 7));
    final volumeMap = <String, double>{};

    // Initialize week buckets.
    for (int w = 0; w < weeks; w++) {
      final weekStart = _getWeekStart(
        now.subtract(Duration(days: w * 7)),
      );
      volumeMap[_formatDate(weekStart)] = 0;
    }

    // Scan all exercise-level data.
    for (final raw in _hive.workoutBox.values) {
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);

      final dateStr = log['date'] as String?;
      if (dateStr == null) continue;
      final date = DateTime.tryParse(dateStr);
      if (date == null || date.isBefore(cutoff)) continue;

      // Direct exercise entries.
      final weight = (log['weight_kg'] as num?)?.toDouble() ?? 0;
      final reps = (log['reps_completed'] as num?)?.toInt() ?? 0;
      if (weight > 0 && reps > 0) {
        final weekKey = _formatDate(_getWeekStart(date));
        volumeMap[weekKey] =
            (volumeMap[weekKey] ?? 0) + (weight * reps);
      }

      // Embedded exercise_logs in workout_log entries.
      if (log['type'] == 'workout_log') {
        final exerciseLogs = log['exercise_logs'];
        if (exerciseLogs is List) {
          for (final eRaw in exerciseLogs) {
            if (eRaw is! Map) continue;
            final elog = Map<String, dynamic>.from(eRaw);
            final eWeight =
                (elog['weight_kg'] as num?)?.toDouble() ?? 0;
            final eReps = (elog['reps_completed'] as num?)?.toInt() ??
                (elog['reps'] as num?)?.toInt() ??
                0;
            if (eWeight > 0 && eReps > 0) {
              final weekKey = _formatDate(_getWeekStart(date));
              volumeMap[weekKey] =
                  (volumeMap[weekKey] ?? 0) + (eWeight * eReps);
            }
          }
        }
      }
    }

    return volumeMap;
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
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const CreateCustomExerciseException(
        'invalid_input',
        'Exercise name cannot be empty.',
      );
    }
    if (trimmed.length > 60) {
      throw const CreateCustomExerciseException(
        'invalid_input',
        'Exercise name must be 60 characters or less.',
      );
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
        final dur = (ex['durationSeconds'] as num?)?.toInt();
        if (dur != null && dur > 0) {
          mapped['time_secs'] = dur;
          mapped['logging_type'] = 'timed';
        }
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
  /// name put in the id field. An exercise [plannedTemplateRows] would skip
  /// (an empty id or name) is left as it is. Throws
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
            'Create it first, then ask again.',
      );
    }
    final id = row['id']?.toString() ?? '';
    final name = row['name']?.toString() ?? '';
    return {
      ...ex,
      'exerciseId': id.isEmpty ? exerciseId : id,
      'exerciseName': name.trim().isEmpty ? exerciseName : name,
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
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const CreateTemplateException(
        'invalid_input',
        'Template name cannot be empty.',
      );
    }
    if (trimmed.length > 60) {
      throw const CreateTemplateException(
        'invalid_input',
        'Template name must be 60 characters or less.',
      );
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

  /// Returns the Monday of the week containing [date].
  DateTime _getWeekStart(DateTime date) {
    final daysFromMonday = date.weekday - 1; // Monday=1 -> 0
    return DateTime(date.year, date.month, date.day - daysFromMonday);
  }

  /// Sum of `volume_kg` across every exercise log in Hive. Returned
  /// as a list of doubles so callers can sum / aggregate. Reads
  /// raw box once — O(n) over the workoutBox key set, called only
  /// from Profile Service Record on screen build (rare).
  List<double> getAllExerciseLogKeysForLifetimeSum() {
    final out = <double>[];
    for (final v in WorkoutReadService.exlogRows(_hive.workoutBox)) {
      final raw = v['volume_kg'];
      if (raw is num) out.add(raw.toDouble());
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
