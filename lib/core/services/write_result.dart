/// Shared write-result types for WorkoutWriteService and (Plan B)
/// NutritionWriteService.
///
/// `WriteResult` is the canonical return shape for every atomic write
/// method. Callers should treat `success == true` as authoritative —
/// the Hive write succeeded and providers were invalidated. Cloud
/// sync is fire-and-forget per docs/architecture/sync.md; failure to sync does
/// NOT flip `success` to false.
library;

class WriteResult {
  final bool success;
  final String? logKey;
  final String? errorMessage;

  /// OI-389: a stable machine code for a refusal the user can fix (see
  /// [WriteResult.invalid]). Null for success and for unexpected failures.
  final String? code;

  /// Coach workout parity 1a (OI-379): set ONLY by
  /// `WorkoutWriteService.markCompleted`. True when this call moved the day to
  /// completed for the FIRST time: before the write, the `schedule_<date>`
  /// row was absent or not `completed`, AND no `wlog_<date>` row existed.
  /// Decided inside the per-date lock, so two doors completing one day can
  /// never both see true. False for every other write and every failure.
  final bool newlyCompleted;

  /// Set by `WorkoutWriteService.editLog`: the sets the log had as this
  /// edit stored it. Sets that come in later (OI-393) are not in it. By
  /// `logExercise` too, with [setsBefore]: the sets it had before this write.
  final int? setCount;
  final int? setsBefore;

  const WriteResult({
    required this.success,
    this.logKey,
    this.errorMessage,
    this.code,
    this.newlyCompleted = false,
    this.setCount,
    this.setsBefore,
  });

  factory WriteResult.ok(String logKey,
          {bool newlyCompleted = false, int? setCount, int? setsBefore}) =>
      WriteResult(
          success: true,
          logKey: logKey,
          newlyCompleted: newlyCompleted,
          setCount: setCount,
          setsBefore: setsBefore);

  factory WriteResult.fail(String message) =>
      WriteResult(success: false, errorMessage: message);

  /// OI-389 / OI-382: the input broke a bound, e.g. a set over 6 hours or
  /// 300 km. [code] is one of `duration_out_of_range` /
  /// `distance_out_of_range`; UI maps it to copy, never shows it raw.
  factory WriteResult.invalid(String code, String message) =>
      WriteResult(success: false, errorMessage: message, code: code);

  /// Sentinel result used when [saveMeal] is called after state was already
  /// cleared (e.g. double-tap on the SAVE MEAL button). The UI should show
  /// "Already saved." rather than a generic error.
  factory WriteResult.noState() => WriteResult.fail('no_state');

  /// True when this result represents a no-state / already-saved condition.
  /// Use instead of comparing `errorMessage == 'no_state'` directly.
  bool get isNoState => !success && errorMessage == 'no_state';

  /// OI-493 Landing B: the same save is already running (a `SingleFlight`
  /// null run, e.g. a remounted AI breakdown card tapped while its first save
  /// is in flight). The UI shows a neutral "Saving meal…", not "Already saved."
  /// (the first save may still fail) and not an error.
  factory WriteResult.inFlight() => WriteResult.fail('in_flight');

  /// True when this result is [WriteResult.inFlight].
  bool get isInFlight => !success && errorMessage == 'in_flight';

  @override
  String toString() =>
      'WriteResult(success=$success, logKey=$logKey, error=$errorMessage, code=$code, newlyCompleted=$newlyCompleted)';
}

/// Source identifier for telemetry + future per-source policy.
/// Logged into Hive entry's `source` field on every write.
enum WriteSource {
  activeWorkout,
  aiCoach,
  editSheet,
  planGenerator,
  schedSwap,
  restore,
  /// Calls routed through the legacy WorkoutRepository.logSetWithPrRescan
  /// delegation shim. Deprecated — will be removed after Test #12 once all
  /// callers migrate directly to WorkoutWriteService.logExercise.
  legacyRepository,
  /// Manual UI tap (e.g. profile biometrics, water quick sheet, hydration
  /// save, urine color selector, home weight tile). Added for
  /// `HealthWriteService` (audit 2026-05-16 task E.7).
  manual,
  /// Initial seed during onboarding (e.g. starting weight from stats step).
  onboarding,

  /// Written automatically by `HealthSyncService` from a Health Connect /
  /// Google Fit read (steps, weight, sleep) — NOT a user tap. Distinguishing
  /// this from [manual] is what lets the readiness sheet render "◆ SYNCED"
  /// over a measured value instead of one the user typed.
  healthConnect,

  /// The day-swap engine (SwapService.swapDays → WorkoutWriteService
  /// .swapScheduledDays): two dated schedule rows exchanged their content.
  /// Distinct from [schedSwap] (exercise swap / shorten), so the
  /// carry-forward rule and telemetry can tell them apart.
  daySwap,
}

extension WriteSourceCode on WriteSource {
  /// Stable string code persisted to Hive + cloud. Never rename
  /// these without a migration.
  String get code {
    switch (this) {
      case WriteSource.activeWorkout:
        return 'active_workout';
      case WriteSource.aiCoach:
        return 'ai_coach';
      case WriteSource.editSheet:
        return 'edit_sheet';
      case WriteSource.planGenerator:
        return 'plan_generator';
      case WriteSource.schedSwap:
        return 'sched_swap';
      case WriteSource.restore:
        return 'restore';
      case WriteSource.legacyRepository:
        return 'legacy_repository';
      case WriteSource.manual:
        return 'manual';
      case WriteSource.onboarding:
        return 'onboarding';
      case WriteSource.healthConnect:
        return 'health_connect';
      case WriteSource.daySwap:
        return 'day_swap';
    }
  }
}

/// Single set in an exercise log. Always belongs to a parent
/// `exlog_*` Hive entry's `sets[]` array.
class ExerciseSet {
  final double weightKg;       // 0 for bodyweight
  final int reps;              // 0 for timed exercises
  final int? durationSec;      // null for non-timed; populated for plank/cardio
  final int? loggedAtMs;       // millisecondsSinceEpoch — used for 60s dedup window
  /// OI-389: per-set distance for `cardio` / `distance` sets. Kept raw here so
  /// the writer can refuse a negative value (OI-382); [fromMap], the
  /// normaliser and `exerciseSetFromInput` store a value <= 0 as null, so 0.0
  /// and "not entered" never differ in dedup or on the push.
  final double? distanceKm;

  const ExerciseSet({
    required this.weightKg,
    required this.reps,
    this.durationSec,
    this.loggedAtMs,
    this.distanceKm,
  });

  /// A km that means something: null for absent, zero or negative.
  static double? canonicalKm(double? km) =>
      (km != null && km > 0) ? km : null;

  /// The one way a writer rebuilds a set (OI-389 U1): a hand copy that lists
  /// the fields by name silently drops any field added later (6e1b45).
  ExerciseSet copyWith({
    double? weightKg,
    int? reps,
    int? durationSec,
    int? loggedAtMs,
    double? distanceKm,
    bool clearDuration = false,
    bool clearDistance = false,
  }) =>
      ExerciseSet(
        weightKg: weightKg ?? this.weightKg,
        reps: reps ?? this.reps,
        durationSec: clearDuration ? null : (durationSec ?? this.durationSec),
        loggedAtMs: loggedAtMs ?? this.loggedAtMs,
        distanceKm: clearDistance ? null : (distanceKm ?? this.distanceKm),
      );

  Map<String, dynamic> toMap() => {
        'weight_kg': weightKg,
        'reps': reps,
        if (durationSec != null) 'duration_sec': durationSec,
        if (distanceKm != null) 'distance_km': distanceKm,
        'logged_at_ms': loggedAtMs ?? DateTime.now().millisecondsSinceEpoch,
      };

  /// APK Test #15.3 / Bug 4c (6e1b45) — accept BOTH 'duration_sec'
  /// (canonical, written by [toMap]) AND 'duration_seconds' (legacy
  /// field name written by sync_service._restoreExerciseLogs and the
  /// EditWorkoutLogSheet pre-Test-#12 path).
  ///
  /// Pre-fix this factory read only 'duration_sec'. When restored
  /// per-set entries (which carry 'duration_seconds') flowed back into
  /// the writer via [WorkoutWriteService.logExercise]'s existing-sets
  /// merge or [editLog]'s recompute, the duration silently dropped to
  /// null → next persist wrote sets without duration → Train day card
  /// rendered "N sets · 0s" via the WardSetChips fallback (perSetBreakdown
  /// effectively empty of usable duration data).
  ///
  /// OI-389: also reads per-set `distance_km` (written by [toMap] and by the
  /// restore writer, `sync_workout.dart`).
  factory ExerciseSet.fromMap(Map<dynamic, dynamic> m) => ExerciseSet(
        weightKg: (m['weight_kg'] as num?)?.toDouble() ?? 0.0,
        reps: (m['reps'] as num?)?.toInt() ?? 0,
        durationSec: (m['duration_sec'] as num?)?.toInt() ??
            (m['duration_seconds'] as num?)?.toInt(),
        loggedAtMs: (m['logged_at_ms'] as num?)?.toInt(),
        distanceKm: canonicalKm((m['distance_km'] as num?)?.toDouble()),
      );

  /// True if this set is a (weightKg, reps, duration, distance) duplicate of
  /// [other] logged within the dedup window (default 60s).
  bool isDuplicateWithin(ExerciseSet other, {int windowMs = 60000}) {
    if (weightKg != other.weightKg) return false;
    if (reps != other.reps) return false;
    if (durationSec != other.durationSec) return false;
    if (distanceKm != other.distanceKm) return false;
    final a = loggedAtMs ?? 0;
    final b = other.loggedAtMs ?? 0;
    return (a - b).abs() <= windowMs;
  }
}
