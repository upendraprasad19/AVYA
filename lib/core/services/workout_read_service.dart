import 'package:hive/hive.dart';

import '../utils/exercise_name_identity.dart';
import '../utils/ist_date.dart';
import 'hive_service.dart';

/// Canonical READ service for workout-domain Hive surfaces.
///
/// Mirrors the writer-side `WorkoutWriteService` (canonical writer for
/// every `exlog_*`/`wlog_*`/`schedule_*` row). The READ side previously
/// had no canonical home — the same semantic was re-implemented in
/// `WorkoutRepository.loadAllExercisePRs`, `train_screen._bestPerSetReps`,
/// and inline at other callsites. The PR-cumulative-bug surfaced on
/// APK +27 (founder install 2026-05-16) was a direct consequence:
/// two readers diverged on the per-set MAX semantic.
///
/// closes-OI: OI-02 (architecture-gap — no symmetric ReadServices)
/// closes-OI: OI-08 (PR per-set MAX semantic duplicated across 2 files)
///
/// Hive field-name contract (READ side — must agree with the writer
/// contract documented in docs/architecture/sync.md "Hive field-name contract"):
///
/// `exlog_*` rows (canonical, from `WorkoutWriteService.logExercise`):
///   - `exercise_name`     : String
///   - `date`              : String (IST `YYYY-MM-DD`)
///   - `sets[]`            : List<Map> — canonical per-set array
///     - `weight_kg`       : num
///     - `reps`            : num
///     - `duration_sec`    : num (canonical) / `duration_seconds` (legacy alias)
///   - `set_number`        : int (TOTAL completed sets — not "which set")
///   - `reps_completed`    : int (SUM across sets)
///   - `weight_kg`         : num (MAX across sets — top-level convenience)
///   - `duration_seconds`  : int (SUM across sets, only timed/cardio)
///   - `logging_type`      : String
///   - (no `is_pr`: not stored since OI-538 4e-i-b3-ii-b; old rows may
///     carry a stale one that nothing reads)
///   - `workout_log_id`    : String (Test #12 / Task A-3, may be null on
///                            legacy rows)
///
/// Per-set MAX semantic owner: this service. The top-level
/// `reps_completed` / `duration_seconds` are SUM (Test #6 writer
/// contract); reading them as "best per-set" is the bug class that
/// shipped on +27 (Push Up "100 reps" / Hanging Leg Raise "85 reps").
class WorkoutReadService {
  WorkoutReadService._();
  static final WorkoutReadService instance = WorkoutReadService._();

  static final RegExp _istDatePrefix = RegExp(r'^\d{4}-\d{2}-\d{2}');

  /// Coach workout parity 1a (OI-379): the number of DISTINCT IST days that
  /// hold a completed-workout row (`wlog_*` with `type == 'workout_log'`).
  ///
  /// The ONE count behind the lifetime-workouts heal
  /// (`WorkoutCompletionBookkeeping`) and `BadgeService.checkAll`. Distinct
  /// DAYS, not rows: a legacy `wlog_<epoch-ms>` sibling of `wlog_<date>`
  /// (the dead `saveWorkoutLog`, an old restore, both stamped by the type
  /// backfill) must never count one day twice — restore merges the lifetime
  /// count max-wins, so an over-count would be permanent.
  ///
  /// A row's day is its `date` String (prefix `yyyy-MM-dd`, precedent
  /// `WorkoutRepository` earliest-activity walk), else the key suffix when it
  /// has that shape; a row with neither is skipped. Every `workout_log` row
  /// lives under a `wlog_` key (all writers checked, plan rev 2/3), so the
  /// scan reads only those keys.
  int completedWorkoutDayCount() {
    final box = HiveService.instance.workoutBox;
    final days = <String>{};
    for (final key in box.keys) {
      final k = key.toString();
      if (!k.startsWith('wlog_')) continue;
      final row = box.get(key);
      if (row is! Map || row['type'] != 'workout_log') continue;
      final d = row['date'];
      if (d is String && _istDatePrefix.hasMatch(d)) {
        days.add(d.substring(0, 10));
        continue;
      }
      final suffix = k.substring(5);
      if (_istDatePrefix.hasMatch(suffix)) days.add(suffix.substring(0, 10));
    }
    return days.length;
  }

  // ─────────────────────────────────────────────────────────────
  //  Per-set semantic primitives
  //
  //  These three methods are the canonical "best per-set" extractors.
  //  Every reader that needs the BEST single-set value for a logged
  //  exercise must delegate here — never read top-level `reps_completed`
  //  or `duration_seconds` (those are SUM) as "best per-set".
  // ─────────────────────────────────────────────────────────────

  /// Returns the MAX reps across the per-set `sets[]` array in [log].
  ///
  /// Falls back to top-level `reps_completed` ONLY when:
  ///   (a) `sets[]` is missing or empty AND
  ///   (b) `set_number` (or legacy `sets_completed`) <= 1 — a
  ///       legitimate single-set legacy row.
  /// Multi-set legacy rows without `sets[]` are unrecoverable — returns
  /// 0 rather than surface SUM as "best per-set".
  ///
  /// Used by: `WorkoutRepository.loadAllExercisePRs`,
  /// `train_screen.dart` expanded view, `pr_snapshot.dart`.
  static int bestPerSetReps(Map<String, dynamic> log) {
    final setsRaw = log['sets'];
    if (setsRaw is List && setsRaw.isNotEmpty) {
      var best = 0;
      for (final s in setsRaw) {
        if (s is Map) {
          final r = (s['reps'] as num?)?.toInt() ?? 0;
          if (r > best) best = r;
        }
      }
      if (best > 0) return best;
    }
    final setCount = (log['set_number'] as num?)?.toInt() ??
        (log['sets_completed'] as num?)?.toInt() ??
        1;
    if (setCount <= 1) {
      return (log['reps_completed'] as num?)?.toInt() ?? 0;
    }
    return 0;
  }

  /// Returns the MAX duration (seconds) across the per-set `sets[]`
  /// array in [log]. Reads both `duration_sec` (canonical) and
  /// `duration_seconds` (legacy restore-path alias) per-set.
  ///
  /// Falls back to top-level `duration_seconds` ONLY for single-set
  /// legacy rows. Same single-set gate as [bestPerSetReps].
  static int bestPerSetDuration(Map<String, dynamic> log) {
    final setsRaw = log['sets'];
    if (setsRaw is List && setsRaw.isNotEmpty) {
      var best = 0;
      for (final s in setsRaw) {
        if (s is Map) {
          final d = (s['duration_sec'] as num?)?.toInt() ??
              (s['duration_seconds'] as num?)?.toInt() ??
              0;
          if (d > best) best = d;
        }
      }
      if (best > 0) return best;
    }
    final setCount = (log['set_number'] as num?)?.toInt() ??
        (log['sets_completed'] as num?)?.toInt() ??
        1;
    if (setCount <= 1) {
      return (log['duration_seconds'] as num?)?.toInt() ?? 0;
    }
    return 0;
  }

  /// Returns the MAX weight (kg) across the per-set `sets[]` array in
  /// [log]. Pass-through: top-level `weight_kg` is already MAX per the
  /// writer contract, but `sets[]` is preferred when present so readers
  /// don't depend on the writer's denormalisation.
  static double bestPerSetWeight(Map<String, dynamic> log) {
    final setsRaw = log['sets'];
    if (setsRaw is List && setsRaw.isNotEmpty) {
      var best = 0.0;
      for (final s in setsRaw) {
        if (s is Map) {
          final w = (s['weight_kg'] as num?)?.toDouble() ?? 0.0;
          if (w > best) best = w;
        }
      }
      if (best > 0) return best;
    }
    return (log['weight_kg'] as num?)?.toDouble() ?? 0.0;
  }

  // ─────────────────────────────────────────────────────────────
  //  Aggregate semantic primitives  (Unit 7 / OI-50)
  //
  //  Distinct from the per-set MAX block above: these answer "how many
  //  sets in TOTAL" and "how long in TOTAL".
  //
  //  They exist because the two writers of an `exlog_*` row emit
  //  DIFFERENT subsets of the aggregate fields:
  //
  //    modern  (`workout_write_service.dart:177-181`)
  //        → `sets[]` + `set_number`; NO top-level `duration_seconds`
  //    restore (`sync/sync_workout.dart:733-767`)
  //        → `set_number` + top-level `duration_seconds` (:765-766),
  //          and `sets[]` ONLY when the `workout_log_sets` join came
  //          back non-empty (:777)
  //
  //  Two readers each hand-rolled their own reconciliation of that and
  //  one of them got it wrong, which is what OI-50 actually was. Every
  //  reader that needs a TOTAL delegates here so a third cannot drift
  //  again — the workout-domain equivalent of
  //  `NutritionReadService.deriveMealDisplayName`.
  // ─────────────────────────────────────────────────────────────

  /// The per-set array for [log] — the LONGER of canonical `sets[]` and
  /// legacy `sets_detail[]`. Empty list when neither is a populated List.
  ///
  /// Deliberately NOT `log['sets'] ?? log['sets_detail']`: `??` is
  /// null-coalescing, so a row carrying `sets: []` alongside a populated
  /// `sets_detail` would resolve to the EMPTY list and silently lose the
  /// legacy array. The receipt's pre-Unit-7 code measured both lengths
  /// independently and MAXed them, and the two remaining train-screen
  /// readers still do; taking the longer preserves that exactly.
  ///
  /// Public since OI-389: the move merge builds each side's list with it, so
  /// a `sets_detail`-only legacy side is merged rather than dropped.
  static List<Map> perSetList(Map<String, dynamic> log) {
    final canonical = log['sets'];
    final legacy = log['sets_detail'];
    final a = canonical is List ? canonical.whereType<Map>().toList() : const <Map>[];
    final b = legacy is List ? legacy.whereType<Map>().toList() : const <Map>[];
    return a.length >= b.length ? a : b;
  }

  /// TOTAL completed sets for an `exlog_*` row.
  ///
  /// MAX across every field that can carry the count, because no single
  /// one is reliably present:
  ///   - `set_number`           canonical (modern AND restore writer)
  ///   - `sets_completed`       legacy pre-Test-#6 alias
  ///   - `sets[]`/`sets_detail[]` length
  ///
  /// MAX rather than first-non-null is deliberate (APK Test #12.1/#12.2,
  /// founder observation 2026-05-06): rows exist where BOTH `set_number`
  /// and `sets_completed` are 0 while the per-set array is populated —
  /// the receipt rendered "0 sets" while the cloud projection, which
  /// prefers array length, had shipped 4.
  static int aggregateSetCount(Map<String, dynamic> log) {
    final candidates = <int>[
      (log['set_number'] as num?)?.toInt() ?? 0,
      (log['sets_completed'] as num?)?.toInt() ?? 0,
      perSetList(log).length,
    ];
    return candidates.reduce((a, b) => a > b ? a : b);
  }

  /// [aggregateSetCount] of the stored log [logKey]; null when it is gone.
  static int? storedSetCount(String logKey) {
    final log = HiveService.instance.workoutBox.get(logKey);
    return log is Map
        ? aggregateSetCount(Map<String, dynamic>.from(log))
        : null;
  }

  /// Whether [log] carries ANY set-count signal at all.
  ///
  /// Distinguishes "genuinely zero sets" from "every count key is
  /// absent". The edit sheet needs the distinction so it doesn't present
  /// an absent value as a user-entered 0 and then write that 0 back on
  /// save. [aggregateSetCount] alone cannot express it — it returns 0
  /// for both cases.
  static bool hasAggregateSetCount(Map<String, dynamic> log) =>
      log['set_number'] is num ||
      log['sets_completed'] is num ||
      perSetList(log).isNotEmpty;

  /// TOTAL duration in seconds for an `exlog_*` row, or `null` when the
  /// row carries no duration signal at all.
  ///
  /// Precedence:
  ///   1. SUM across the per-set array (`duration_sec` canonical,
  ///      `duration_seconds` the restore-path per-set alias at
  ///      `sync_workout.dart:792`) — canonical, and the only source a
  ///      modern-writer row can supply.
  ///   2. Top-level `duration_seconds` — the documented exlog aggregate
  ///      (see the field contract in this class's doc comment). The
  ///      MODERN writer does not emit it, but the RESTORE writer does
  ///      (`sync_workout.dart:765-766`), so for a restored row whose
  ///      `workout_log_sets` join came back empty this is the ONLY
  ///      surviving duration. Reading 0 instead is the OI-50 defect.
  ///   3. `null` — genuinely no signal. Caller renders nothing and
  ///      should emit telemetry rather than display a fabricated 0.
  ///
  /// A per-set sum of 0 falls through to the top-level value on purpose:
  /// a restored row can carry per-set rows with no `duration_secs` while
  /// the summary row still holds the true total.
  static int? aggregateDurationSeconds(Map<String, dynamic> log) {
    var sum = 0;
    for (final s in perSetList(log)) {
      sum += (s['duration_sec'] as num?)?.toInt() ??
          (s['duration_seconds'] as num?)?.toInt() ??
          0;
    }
    if (sum > 0) return sum;
    final topLevel = (log['duration_seconds'] as num?)?.toInt();
    if (topLevel != null && topLevel > 0) return topLevel;
    return null;
  }

  /// The stored duration of a `wlog_<date>` WORKOUT-LOG row (not an
  /// `exlog_*` row): a top-level `duration_seconds` is that row's only
  /// shape (`WorkoutWriteService.markCompleted` writes it). Null when the
  /// row is absent, not a map, or holds no positive duration. Used by
  /// `markCompleted` to keep a stored duration when a 0 s mark follows
  /// (coach workout parity B-pass, 2026-11-10).
  static int? workoutLogDurationSeconds(Object? wlog) {
    if (wlog is! Map) return null;
    final v = (wlog['duration_seconds'] as num?)?.toInt();
    return (v != null && v > 0) ? v : null;
  }

  /// The `workout_name` stored on a `wlog_<date>` WORKOUT-LOG row (not an
  /// `exlog_*` row), or null when the row is absent, not a map, or holds no
  /// non-blank name. The past-week Train list (docs/plans/train-past-week-in-place.md
  /// D3) takes a completed day's title from it, the `completed_title_follows_log`
  /// contract the old Completed-history sheet also followed.
  static String? workoutLogName(Object? wlog) {
    if (wlog is! Map) return null;
    final v = wlog['workout_name'];
    return (v is String && v.trim().isNotEmpty) ? v : null;
  }

  /// [workoutLogName] of the `wlog_<[istDate]>` row, by key (one `get`, never a
  /// box scan).
  String? workoutLogNameForIstDate(String istDate) =>
      workoutLogName(HiveService.instance.workoutBox.get('wlog_$istDate'));

  /// [workoutLogDurationSeconds] of the `wlog_<istDate>` row: the time a
  /// finished workout recorded, or null (no row, or no positive duration: a
  /// one-tap completion). The Home Today card's DONE minutes (60e11c): the
  /// duration lives on this row only, never on the schedule row.
  int? workoutLogDurationSecondsForIstDate(String istDate) =>
      workoutLogDurationSeconds(
          HiveService.instance.workoutBox.get('wlog_$istDate'));

  /// TOTAL distance in km for an `exlog_*` row (OI-389), mirroring
  /// [aggregateDurationSeconds]:
  ///   1. SUM of per-set `distance_km` over [perSetList] (the longer of
  ///      `sets[]` / `sets_detail[]`) when it is above 0 — canonical;
  ///   2. else the top-level `distance_km` — a restored or legacy row no writer
  ///      has touched, or the OI-50 F5 shape whose per-set entries lack the
  ///      field beside a summary total;
  ///   3. else 0.
  /// Rounded to 0.001, the cloud column's scale (`numeric(8,3)`), so
  /// 0.1 + 0.2 reads 0.3. Never read top-level `log['distance_km']` directly
  /// (gate `no_top_level_distance_km_reads_test.dart`).
  static double aggregateDistanceKm(Map<String, dynamic> log) {
    var sum = 0.0;
    for (final s in perSetList(log)) {
      final km = (s['distance_km'] as num?)?.toDouble() ?? 0;
      if (km > 0 && km.isFinite) sum += km;
    }
    // The server port's rule (`_shared/pr_value.ts` `aggregateDistanceKm`,
    // OI-538 4e-i-b2a-ii): a non-finite stored value is no value, and the
    // rounding is `Math.round`'s. `roundToDouble` is that rounding for a
    // positive value and passes an overflowing sum through as Infinity;
    // `round()` threw on Infinity (every reader of the row failed) and
    // clamped a finite sum past 9.2e18 to the int64 maximum.
    if (sum > 0) return (sum * 1000).roundToDouble() / 1000;
    final topLevel = (log['distance_km'] as num?)?.toDouble() ?? 0;
    if (topLevel > 0 && topLevel.isFinite) {
      return (topLevel * 1000).roundToDouble() / 1000;
    }
    return 0;
  }

  /// Extracts the IST date (`YYYY-MM-DD`) for an `exlog_*` Hive row.
  ///
  /// Preferred source: top-level `date` field stamped by the writer.
  /// Fallback: parse `created_at` and shift to IST.
  /// Last-resort fallback: null (caller decides — typically skip the row).
  static String? istDateForExlogRow(Map<String, dynamic> log) {
    final dateField = log['date'];
    if (dateField is String && dateField.isNotEmpty) return dateField;
    final createdAt = log['created_at'];
    if (createdAt is String && createdAt.isNotEmpty) {
      final parsed = DateTime.tryParse(createdAt);
      if (parsed != null) return istDateStr(parsed);
    }
    return null;
  }

  /// The ONE `exlog_*` key predicate for readers that walk the whole box.
  /// Yields a defensive copy of every value stored under a key that starts
  /// with `exlog_` and is a `Map`. Readers must NOT filter exercise-log rows
  /// on the `type` field: only the cloud-restore writer stamps
  /// `type: 'exercise_log'`; `WorkoutWriteService.logExercise` never does
  /// (same drift class as `graduationStatsProvider`, diagnose 89d56c).
  static Iterable<Map<String, dynamic>> exlogRows(Box<dynamic> box) sync* {
    for (final key in box.keys) {
      if (!key.toString().startsWith('exlog_')) continue;
      final raw = box.get(key);
      if (raw is! Map) continue;
      yield Map<String, dynamic>.from(raw);
    }
  }

  /// [exlogRows] with each row's Hive key: the same key predicate, the same
  /// order (box key order), the same defensive copies. The PR flag rule
  /// (`prFlagsOf`, OI-538 4e-i-b1) answers per key.
  static Iterable<MapEntry<String, Map<String, dynamic>>> keyedExlogRows(
      Box<dynamic> box) sync* {
    for (final key in box.keys) {
      if (!key.toString().startsWith('exlog_')) continue;
      final raw = box.get(key);
      if (raw is! Map) continue;
      yield MapEntry(key.toString(), Map<String, dynamic>.from(raw));
    }
  }

  /// One exercise-log row by its Hive key (the caller builds the key with
  /// `WorkoutWriteService.exlogKey`), as a defensive copy; null when absent or
  /// not a map. Coach workout parity 1c: Active Workout's chat snapshot and
  /// the introduced-name read go through it, never through a raw box get.
  static Map<String, dynamic>? exerciseLogRow(String key) {
    final raw = HiveService.instance.workoutBox.get(key);
    if (raw is! Map) return null;
    return Map<String, dynamic>.from(raw);
  }

  static final RegExp _exlogDateKey = RegExp(r'^exlog_(\d{4}-\d{2}-\d{2})_');

  /// Coach workout parity 1b (OI-490): the IST dates that hold at least one
  /// exercise log, from ONE pass over the box KEYS (no row reads, no
  /// `toMap()` scan). Every exercise-log writer keys through
  /// `WorkoutWriteService.exlogKey` = `exlog_<istDate>_<8 hex>` (restore and
  /// `ExlogKeyMigrator` included; `reconcileExlogIndexes` relies on the same
  /// shape). Train computes it once per build; [hasExerciseLogsFor] is the
  /// Complete-workout guard.
  Set<String> datesWithExerciseLogs() {
    final out = <String>{};
    for (final key in HiveService.instance.workoutBox.keys) {
      final m = _exlogDateKey.firstMatch(key.toString());
      if (m != null) out.add(m.group(1)!);
    }
    return out;
  }

  /// True when [istDate] (`yyyy-MM-dd`) holds at least one exercise log.
  bool hasExerciseLogsFor(String istDate) =>
      datesWithExerciseLogs().contains(istDate);

  /// Returns the list of `exlog_*` Hive entries (as
  /// `Map<String, dynamic>`) for [istDate]. Reader-side index lookup;
  /// falls back to a workoutBox scan filtered by the writer-stamped
  /// `date` field when the index is missing or empty (APK Test #16.1
  /// Agent A defence for rogue restore-writer rows).
  ///
  /// Each returned map is a defensive copy — callers may mutate freely.
  List<Map<String, dynamic>> exerciseLogsForIstDate(String istDate) => [
        for (final e in exerciseLogEntriesForIstDate(istDate)) e.value,
      ];

  /// [exerciseLogsForIstDate] with each row's Hive key (OI-538 4e-i-b2a-i:
  /// the device PR readers look a row's flag up by its key). Same rows, same
  /// order (the index first, else the scan), each value a defensive copy.
  List<MapEntry<String, Map<String, dynamic>>> exerciseLogEntriesForIstDate(
      String istDate) {
    final box = HiveService.instance.workoutBox;
    final out = <MapEntry<String, Map<String, dynamic>>>[];

    final indexKey = 'exercise_log_index_$istDate';
    final indexRaw = box.get(indexKey);
    if (indexRaw is List && indexRaw.isNotEmpty) {
      for (final k in indexRaw) {
        final v = box.get(k);
        if (v is Map) {
          out.add(MapEntry(k.toString(), Map<String, dynamic>.from(v)));
        }
      }
      if (out.isNotEmpty) return out;
    }

    // Fallback: scan workoutBox for `exlog_*` rows whose stamped `date`
    // matches istDate. Recovers from missing-index restore failures.
    for (final entry in box.toMap().entries) {
      final keyStr = entry.key.toString();
      if (!keyStr.startsWith('exlog_')) continue;
      final raw = entry.value;
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      if (istDateForExlogRow(log) == istDate) out.add(MapEntry(keyStr, log));
    }
    return out;
  }

  /// OI-39 (audit-2026-05-17 Hermes C5) — cross-date `exlog_*` lookup by
  /// exercise name. Replaces the inline `workoutBox.values` scans that
  /// previously lived in `train_provider._getLastPerformance` +
  /// `exerciseHistoryProvider` (and that would have re-diverged on next
  /// edit if not consolidated).
  ///
  /// Returns logs chronologically sorted (oldest first). Name match is
  /// exact case-insensitive first, then fuzzy contains ONLY when BOTH
  /// names are ≥6 chars (prevents "Press" matching "Leg Press").
  ///
  /// With [exactNameOnly] the fuzzy step is skipped: ONLY a row whose name is
  /// the same exercise (`exerciseNameKey`) counts. The Active Workout prefill
  /// and the weight sparkline use it, because a different exercise whose name
  /// merely CONTAINS this one ("Push Up to Side Plank" vs "Push Up") must not
  /// lend its reps and weights (diagnose 7c3e91).
  ///
  /// Each returned map is a defensive copy.
  List<Map<String, dynamic>> logsForExercise(String exerciseName,
      {bool exactNameOnly = false}) {
    final box = HiveService.instance.workoutBox;
    final nameLower = exerciseName.toLowerCase();
    final entries = <MapEntry<DateTime, Map<String, dynamic>>>[];

    for (final entry in box.toMap().entries) {
      final keyStr = entry.key.toString();
      // OI-39 — restrict to canonical `exlog_*` rows so we don't pick up
      // schedule entries / templates / streaks. Pre-OI-39 the provider
      // filtered on `type == 'exercise_log'` which depended on the writer
      // stamping that string; safer to gate by key prefix here.
      if (!keyStr.startsWith('exlog_')) continue;
      final raw = entry.value;
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);

      final logName = (log['exercise_name'] as String? ?? '').toLowerCase();
      if (logName.isEmpty) continue;
      // Exact match first; fuzzy contains only when both names are long
      // enough to avoid false positives.
      if (exactNameOnly) {
        if (exerciseNameKey(logName) != exerciseNameKey(nameLower)) continue;
      } else if (logName != nameLower) {
        if (nameLower.length < 6 || logName.length < 6) continue;
        if (!logName.contains(nameLower) && !nameLower.contains(logName)) {
          continue;
        }
      }

      final dateStr = log['date'] as String?;
      if (dateStr == null) continue;
      final date = DateTime.tryParse(dateStr);
      if (date == null) continue;

      entries.add(MapEntry(date, log));
    }

    entries.sort((a, b) => a.key.compareTo(b.key));
    return entries.map((e) => e.value).toList();
  }
}
