import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';

import 'package:icanbefitter/core/utils/exercise_name_identity.dart';
import 'package:icanbefitter/core/utils/exercise_volume.dart';
import 'package:icanbefitter/core/utils/pg_text.dart';
import 'package:icanbefitter/features/train/services/session_changes.dart';
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';

import 'custom_exercise_rules.dart';
import 'custom_food_rules.dart' show isUuidShape, storedUuidOf;
import 'error_telemetry.dart';
import 'hive_service.dart';
import 'hive_user_session.dart';
import 'pending_custom_exercise_deletes.dart';
import 'pending_exlog_deletes.dart';
import 'sync_flags.dart';
import 'pending_template_deletes.dart';
import 'sync_service.dart';
import 'no_gym/no_gym_service.dart';
import 'sick_days/sick_days_rules.dart';
import 'sick_days/sick_days_service.dart';
import 'template_identity.dart';
import 'workout_read_service.dart';
import 'write_result.dart';
import 'sync/exlog_restore_rules.dart' show kExlogCloudUnread;
import 'sync/sched_unpushed_swaps.dart';

/// The ONE writer for workout_logs / workout_log_exercises /
/// workout_log_sets. All Hive `exlog_*`, `wlog_*`, and `schedule_<date>`
/// mutations flow through this service.
///
/// Per-(date, exerciseName) mutex serializes concurrent writes — two
/// simultaneous logExercise calls for the same exercise will merge
/// their sets into a single Hive entry rather than racing.
///
/// Hive key scheme (post Plan A):
/// - `exlog_<istDateStr>_<hash(name)>`  — deterministic; one row per
///   (date, exerciseName).
/// - `wlog_<istDateStr>`                — workout-level summary.
/// - `schedule_<istDateStr>`            — schedule entry.
///
/// Cloud sync is 3-tier (writes 1 + 1 + N rows):
/// - `workout_logs`             (1 per date)
/// - `workout_log_exercises`    (1 per (date, exerciseName))
/// - `workout_log_sets`         (N per (date, exerciseName) — one per
///                               ExerciseSet)
///
/// Cloud sync fires fire-and-forget after the Hive write succeeds.

/// What swapScheduledDays reads under its two-date lock (deep copies).
typedef ScheduledDaySwapLive = ({
  Map<String, dynamic>? rowA,
  Map<String, dynamic>? rowB,
  Map<String, dynamic>? displacedA,
  Map<String, dynamic>? displacedB,
});

/// What the build function asks swapScheduledDays to write. A null
/// displaced map deletes that date's `displaced_<date>` backup.
typedef ScheduledDaySwapWrite = ({
  Map<String, dynamic> rowA,
  Map<String, dynamic> rowB,
  Map<String, dynamic>? displacedA,
  Map<String, dynamic>? displacedB,
});

/// The name `conversational_log_handler.dart` gives a workout the user logged
/// by chatting with the coach. Shared (not a private literal) so the writer and
/// [kPlaceholderWorkoutNames] — the set the OI-284 heal refuses to rename a
/// completed row to — cannot drift.
const String kChatWorkoutName = 'Chat Workout';

/// Normalised (trim + lower-case) workout names that are PLACEHOLDERS, not the
/// name of a performed workout: the chat handler's [kChatWorkoutName] and the
/// `?? 'Workout'` fallbacks (`tool_dispatcher`, `ai_coach_provider`,
/// `train_provider`, `simulation_service`, `_restoreWorkoutLogs`).
/// `CompletedTitleHealer` never copies one of these onto a schedule row
/// (OI-284). A NEW fallback name must join this set —
/// `test/contracts/completed_title_follows_log_test.dart` scans the
/// `markCompleted` call sites.
const Set<String> kPlaceholderWorkoutNames = {'workout', 'chat workout'};

/// OI-389 / OI-382: the most one set may hold. 6 hours (360 min) of duration,
/// 300 km of distance. The cloud per-set CHECK is still 0..3600 until OI-391.
const int kMaxSetDurationSec = 21600;
const double kMaxSetDistanceKm = 300;

/// Which fields a set of [type] clears (OI-389 U2). ONE table, read by the
/// writer's normaliser and by the boot heal (`healedExlog`), so they cannot
/// drift. [hasDuration] / [hasKm]: the set carries a duration / km above 0.
///
/// | type | keeps | clears |
/// |---|---|---|
/// | timed | duration | weight, reps, distance |
/// | cardio | duration, distance, weight | reps, only when it has a duration or a km |
/// | distance | distance, weight, duration | reps, only when it has a km |
/// | weight types (and unknown) | weight, reps | duration, distance |
///
/// The reps rule: a cardio or distance set WITHOUT its type's own field keeps
/// its weight and reps, as the old else-branch did. Coach logSet,
/// LogWorkoutSheet and the chat card send exactly that set for Farmers Carry or
/// Sled Push; clearing it would erase the only figure the user gave.
({bool weight, bool reps, bool duration, bool distance}) fieldsClearedFor(
  String type, {
  required bool hasDuration,
  required bool hasKm,
}) {
  switch (type) {
    case 'timed':
      return (weight: true, reps: true, duration: false, distance: true);
    case 'cardio':
      return (
        weight: false,
        reps: hasDuration || hasKm,
        duration: false,
        distance: false,
      );
    case 'distance':
      return (weight: false, reps: hasKm, duration: false, distance: false);
    default:
      return (weight: false, reps: false, duration: true, distance: true);
  }
}

class WorkoutWriteService {
  WorkoutWriteService._();
  static final WorkoutWriteService instance = WorkoutWriteService._();

  /// Per-key mutex. Key format: `<istDateStr>::<exerciseName>` for
  /// per-exercise methods, `<istDateStr>` for schedule-only methods.
  final Map<String, Completer<void>> _locks = {};

  /// 60-second dedup window for per-set duplicate detection.
  static const int kDedupWindowMs = 60000;

  /// Provider invalidation batch fired after every successful write.
  /// Caller injects [ref] when running under Riverpod; pure-Hive
  /// callers (tests, headless paths) pass null.
  void Function(WidgetRef ref)? onInvalidate;

  // ─────────────────────────────────────────────────────────────
  //  Public API
  // ─────────────────────────────────────────────────────────────

  Future<WriteResult> logExercise({
    required DateTime date,
    required String exerciseName,
    required List<ExerciseSet> sets,
    String? notes,
    required WriteSource source,
    WidgetRef? ref,
    /// APK Test #12 / Task A-2 — receipt scoping. Stamps the parent
    /// workout session id on this exercise log row. Receipt query for
    /// a date can then filter by `workout_log_id` to show only that
    /// session's exercises (not all exercises logged on that IST date).
    /// Defaults to `wlogKey(date)` (one workout per IST date) — for
    /// users with multiple sessions per day, the caller should pass an
    /// explicit id (e.g. `'wlog_<date>_<sequence>'`).
    String? workoutLogId,
    /// W3.3 (Batch 11-A): the library exercise id (forward-only). Written when
    /// non-null + STICKY (a null-id re-log keeps a prior id). NEVER reaches the
    /// cloud sync onConflict key (name-derived) — Hive-local id matching only.
    String? exerciseId,
    /// OI-389 U3: the logging type of the slot whose boxes the user filled
    /// (active workout). For an own exercise in a session it is the type, any
    /// of them (OI-759); for a name nobody knows only `cardio` and `distance`
    /// count. The library's type stands above it.
    String? loggingTypeHint,
    /// The sets carry times that a repeated save gives again, so the time names
    /// the set (6f2d9a): one stored at the SAME time is replaced, any other
    /// stays. The 60 s window would drop an equal set that the coach logged just
    /// before, and would keep a corrected set beside its old values.
    bool exactTimes = false,
  }) async {
    // OI-751: every door of this service stores text the database takes, and
    // cleans it before a key, a lock or a check sees it.
    exerciseName = pgSafeText(exerciseName);
    notes = notes == null ? null : pgSafeText(notes);
    // 1. Validate
    if (exerciseName.trim().isEmpty) {
      return WriteResult.fail('exerciseName must be non-empty');
    }
    if (sets.isEmpty) {
      return WriteResult.fail('sets must be non-empty');
    }
    for (final s in sets) {
      if (s.weightKg < 0) return WriteResult.fail('weightKg must be >= 0');
      if (s.reps < 0) return WriteResult.fail('reps must be >= 0');
      // OI-382: read the RAW values, before a km <= 0 is canonicalised away,
      // so a negative value is refused rather than silently dropped.
      final bound = setBoundViolation(s.durationSec, s.distanceKm);
      if (bound != null) return bound;
    }

    final dateStr = istDateStr(date);
    final lockKey = '$dateStr::${exerciseNameKey(exerciseName)}';
    final c = await _acquireLock(lockKey);

    try {
      final box = HiveService.instance.workoutBox;
      // OI-567 (diagnose b2b6c1): the ONE spelling this row stores and the
      // push keys the cloud row on: the library's (or the user's custom
      // exercise's) own spelling of the caller's name. Same key as
      // `exerciseName` (equal under exerciseNameKey), so `key`, the lock
      // and the type are unchanged.
      final storedName = storedExerciseNameFor(exerciseName);
      final key = exlogKey(date, exerciseName);
      final existing = box.get(key);
      // W3.3 (Batch 11-A): STICKY exercise_id — a null-id re-log (coach-conversational
      // / legacy repo) keeps the id a prior schedule-log wrote for the same key.
      final resolvedExerciseId = exerciseId ??
          ((existing is Map) ? existing['exercise_id'] as String? : null);

      // 2. OI-389 U3 order: resolve the type over existing ∪ incoming →
      // normalise + strip BOTH sides by it → dedup (60s) → merge → recompute.
      // Both sides are in the same shape before dedup, so a phantom field on
      // one side cannot hide a real duplicate. Existing sets already went
      // through the normaliser on every re-log (they were part of mergedSets),
      // so normalising them first changes no stored row by itself.
      final existingMap =
          (existing is Map) ? existing.cast<String, dynamic>() : null;
      final existingSets = existingMap == null
          ? <ExerciseSet>[]
          : (existingMap['sets'] as List? ?? const [])
              .cast<Map>()
              .map((e) => ExerciseSet.fromMap(e))
              .toList();
      final stampedIncoming = sets
          .map((s) => s.loggedAtMs == null
              ? s.copyWith(loggedAtMs: DateTime.now().millisecondsSinceEpoch)
              : s)
          .toList();

      // APK Test #12.5 / Class 1a-1b — library-aware logging_type +
      // phantom-durationSec stripping. Library type wins for known
      // exercises; OI-389 adds the caller's hint (cardio/distance only) and
      // the existing row's stored cardio/distance type before the data-shape
      // fallback for custom exercises.
      final resolvedType = _resolveLoggingType(
        exerciseName,
        [...existingSets, ...stampedIncoming],
        hint: loggingTypeHint,
        slotType:
            source == WriteSource.activeWorkout ? loggingTypeHint : null,
        storedType: existingMap?['logging_type'] as String?,
      );
      // a4c7d1: Normalize all sets to match the resolved logging type.
      // When swapping exercises, in-flight logged sets may carry the OLD
      // format; ensure they're cleared when persisted with a NEW type.
      List<ExerciseSet> clean(List<ExerciseSet> list) => _stripPhantomFields(
          _normalizeSetsByLoggingType(list, resolvedType), resolvedType);
      // The owner can change an own exercise's type. What stands from earlier
      // that day was right when it was logged, so another type clears nothing
      // of it; only the library's word re-shapes a stored set.
      // (A stored row without a type says nothing of a change.)
      final storedType = existingMap?['logging_type'];
      final ownTypeChanged = storedType is String &&
          storedType != resolvedType &&
          libraryLoggingTypeOf(exerciseName) == null &&
          loggingTypeOf(exerciseName) != null;
      final cleanExisting = ownTypeChanged ? existingSets : clean(existingSets);
      final cleanIncoming = clean(stampedIncoming);

      final List<ExerciseSet> cleanedSets;
      if (existingMap != null) {
        if (exactTimes) {
          final again = {for (final s in cleanIncoming) s.loggedAtMs};
          cleanedSets = [
            ...cleanExisting.where((s) => !again.contains(s.loggedAtMs)),
            ...cleanIncoming,
          ];
        } else {
          final List<ExerciseSet> additions = [];
          for (final candidate in cleanIncoming) {
            // Dedup against existing sets (60s window).
            final isDup = cleanExisting.any((existing) => candidate
                .isDuplicateWithin(existing, windowMs: kDedupWindowMs));
            if (!isDup) additions.add(candidate);
          }
          cleanedSets = [...cleanExisting, ...additions];
        }
      } else {
        cleanedSets = cleanIncoming;
      }

      // 3. Recompute aggregates — from `cleanedSets` (POST-normalization),
      // never `mergedSets`. Bug e8f95e: computing these from mergedSets let
      // a phantom pre-normalization value leak into the top-level
      // reps_completed/weight_kg/volume_kg fields even after cleanedSets had
      // already zeroed/stripped it — e.g. a wrongly timed-resolved bodyweight
      // exercise zeroes reps in cleanedSets (correct once resolvedType is
      // fixed upstream) but this aggregate, read from mergedSets, would still
      // report the pre-strip reps count. The three aggregate fields must
      // always agree with what `sets[]` actually persists.
      final totalReps = cleanedSets.fold<int>(0, (a, s) => a + s.reps);
      final maxWeight = cleanedSets.fold<double>(
          0.0, (a, s) => s.weightKg > a ? s.weightKg : a);
      // OI-538 4e-ii-a1: the one volume rule (exercise_volume.dart).
      final volume = volumeOfSetMaps(cleanedSets.map((s) => s.toMap()));
      final totalKm = roundKm(
          cleanedSets.fold<double>(0.0, (a, s) => a + (s.distanceKm ?? 0)));

      // APK Test #12 / Task A-2 — workout session id. Defaults to
      // `wlog_<date>` (one workout per IST date). Multi-session days
      // can pass an explicit id to keep receipts scoped per session.
      // Pre-existing rows without this field still load via the
      // legacy "all exercises on date" fallback in receipt code.
      final wid = workoutLogId ?? wlogKey(date);

      final entry = <String, dynamic>{
        'exercise_name': storedName,
        'exercise_id': ?resolvedExerciseId, // W3.3: omit entry when null
        'date': dateStr,
        'workout_log_id': wid,
        'sets': cleanedSets.map((s) => s.toMap()).toList(),
        'set_number': cleanedSets.length,
        'reps_completed': totalReps,
        'weight_kg': maxWeight,
        'volume_kg': volume,
        // OI-389 U3: the km total is the sum over the stored sets, so a
        // retry within the dedup window adds no km. Written only for cardio /
        // distance and only when > 0, so the cloud keeps NULL (not 0) when no
        // km was entered.
        if ((resolvedType == 'cardio' || resolvedType == 'distance') &&
            totalKm > 0)
          'distance_km': totalKm,
        'logging_type': resolvedType,
        'source': source.code,
        'notes': ?notes,
        // Coach workout parity 1c (C1b): the sticky Hive-LOCAL marker that
        // the coach logged (or appended to) this row. `source` is the LAST
        // writer's, so an app append after a chat log would otherwise lose
        // the fact. Carried forward when the existing row has it or was
        // written by the coach, set when this write is the coach's. Not
        // flag-gated; never pushed (`_buildExlogPushBundle` names its fields).
        if (existingMap?['coach_logged'] == true ||
            existingMap?['source'] == WriteSource.aiCoach.code ||
            source == WriteSource.aiCoach)
          'coach_logged': true,
        // OI-393: the cloud may hold a log of this day that this device never
        // read; the push reads it first ([addCloudSets]).
        if (existingMap == null
            ? SyncFlags.exlogAddToCloudEnabled
            : existingMap[kExlogCloudUnread] == true)
          kExlogCloudUnread: true,
        'updated_at_ms': DateTime.now().millisecondsSinceEpoch,
      };

      // 4. (OI-538 4e-i-b3-ii-b) No stored PR flag: a row's PR state is the
      // app's PR rule over the rows (`prFlagsOf`), computed by every reader.

      // 5. Write Hive
      await box.put(key, entry);

      // 6. Update exercise_log_index_<date> — AWAITED so the index reaches disk
      // before this method returns (and before the UI paints the log). A
      // fire-and-forget put here meant the row persisted (awaited above) but the
      // index did not flush before an app close → on reopen the reader, which
      // finds logs via this index, showed the just-logged exercise as "gone"
      // while the orphaned row survived on disk. closes-diagnose: e4a8b1.
      await _appendToIndex(box, dateStr, key);

      // L1a-2 U4: only a delete queued by an older app build (no delete time)
      // is cancelled by a re-log; a timed delete stays so the drain tombstones
      // the OLDER cloud versions while its time filter spares this one. After
      // the index append and non-throwing: a queue problem must not leave an
      // indexless row (e4a8b1).
      await PendingExlogDeletes.cancelFor(
        workoutLogId: SyncService.workoutLogIdForDate(dateStr),
        exerciseName: storedName,
      );

      // 7. Fire-and-forget cloud sync
      unawaited(SyncService.instance.syncWorkoutData());
      unawaited(SyncService.instance.pushSnapshot());

      // 8. Provider invalidation
      if (ref != null && onInvalidate != null) {
        try {
          onInvalidate!(ref);
        } catch (e, st) {
          // audit-2026-05-11 H-42 — telemetry pair.
          debugPrint('[WorkoutWriteService] invalidation failed: $e\n$st');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'workout_write_service_log_exercise_invalidation'));
        }
      }

      return WriteResult.ok(key,
          setCount: cleanedSets.length, setsBefore: existingSets.length);
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[WorkoutWriteService.logExercise] $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'workout_write_service_log_exercise'));
      return WriteResult.fail(e.toString());
    } finally {
      _releaseLock(lockKey, c);
    }
  }

  /// Sets of another device came into logs of this one: the screens read again.
  /// Set by the app's root.
  static void Function()? onCloudSetsAdded;

  /// Logs that [moveExerciseLogs] has copied to their new day and not yet taken
  /// off the old one: no sets come into the old copy, they would go with it.
  final Set<String> _movingLogs = <String>{};

  /// OI-393: the push read what the cloud holds for the log [key], which this
  /// device made without knowing it. Puts [cloudSets] before the log's own sets
  /// and takes the mark off, in one write. Returns whether sets came in. A log
  /// without the mark (another pass was faster, a restore, a delete) and one that
  /// is being moved are left alone. Not a user's write, so `updated_at_ms` stays.
  ///
  /// No lock: nothing is awaited between the read and the put, and a put shows
  /// at once. Keep it so; the caller's check of the account relies on it too.
  Future<bool> addCloudSets(
      String key, List<Map<String, dynamic>> cloudSets) async {
    final box = HiveService.instance.workoutBox;
    final raw = box.get(key);
    if (raw is! Map ||
        raw[kExlogCloudUnread] != true ||
        _movingLogs.contains(key)) {
      return false;
    }
    final row = Map<String, dynamic>.from(raw)..remove(kExlogCloudUnread);
    if (cloudSets.isNotEmpty) {
      final sets = [
        for (final s in [...cloudSets, ..._perSetMaps(row)])
          ExerciseSet.fromMap(s),
      ];
      row
        // The push prefers `sets_detail`; `sets` now holds everything.
        ..remove('sets_detail')
        ..remove('sets_completed')
        ..['sets'] = [for (final s in sets) s.toMap()]
        ..['set_number'] = sets.length
        ..['reps_completed'] = sets.fold<int>(0, (a, s) => a + s.reps)
        ..['weight_kg'] = sets.fold<double>(
            0, (a, s) => s.weightKg > a ? s.weightKg : a)
        ..['volume_kg'] = volumeOfSetMaps(sets.map((s) => s.toMap()));
      final km =
          roundKm(sets.fold<double>(0, (a, s) => a + (s.distanceKm ?? 0)));
      if (km > 0) row['distance_km'] = km;
    }
    await box.put(key, row);
    return cloudSets.isNotEmpty;
  }

  /// The name an exercise-log row stores for [exerciseName] (OI-538 4e-i-b2b,
  /// OI-567, diagnose `b2b6c1`): [canonicalExerciseSpelling] over the names of
  /// the library (`exerciseBox`, minus `source == 'community'` rows: another
  /// account's spelling must never become this user's) and of the user's own
  /// custom exercises (`customBox` rows [ExerciseRepository.isCustomExerciseRow]
  /// accepts). One try per box: a box that cannot be read gives no names (a
  /// half-read box gives none, never a partial list), so a closed `customBox`
  /// still lets the library match. No match or an ambiguous one -> the caller's
  /// name (today's behaviour). No kill switch since OI-538 4e-i-b3-ii-b (a
  /// stored `disable_exlog_canonical_name` is ignored).
  @visibleForTesting
  static String storedExerciseNameFor(String exerciseName) {
    final names = <String?>[];
    try {
      final library = <String?>[];
      for (final v in HiveService.instance.exerciseBox.values) {
        if (v is! Map || v['source'] == 'community') continue;
        final n = v['name'];
        if (n is String) library.add(n);
      }
      names.addAll(library);
    } catch (_) {
      // Library not open / not seeded: no library names.
    }
    try {
      final customs = <String?>[];
      final custom = HiveService.instance.customBox;
      for (final k in custom.keys) {
        final v = custom.get(k);
        if (v is! Map || !ExerciseRepository.isCustomExerciseRow(k, v)) continue;
        final n = v['name'];
        if (n is String) customs.add(n);
      }
      names.addAll(customs);
    } catch (_) {
      // No user session / box closed: no custom names.
    }
    // An own exercise from before OI-751 may hold a character the database
    // refuses; the log row takes its clean spelling.
    return pgSafeText(
        canonicalExerciseSpelling(exerciseName, names) ?? exerciseName);
  }

  /// The bundled library's logging type for [exerciseName], or null when the
  /// library does not know the name (or its row carries no type, or the box
  /// is not open): the first row whose trimmed name matches, case ignored.
  /// The first step of [loggingTypeOf]. It reads `exerciseBox` only, never the
  /// custom box.
  static String? libraryLoggingTypeOf(String exerciseName) {
    // Tolerate a missing / uninitialized exerciseBox: unknown, never a throw.
    try {
      final exb = HiveService.instance.exerciseBox;
      final asked = exerciseNameKey(exerciseName);
      for (final v in exb.values) {
        if (v is! Map) continue;
        final name = v['name'] as String?;
        if (name == null) continue;
        if (exerciseNameKey(name) == asked) {
          final lt = v['logging_type'] as String?;
          if (lt != null && lt.isNotEmpty) return lt;
          break;
        }
      }
    } catch (_) {
      // Box not open / not seeded.
    }
    return null;
  }

  /// The type the user gave their own exercise named [exerciseName], or null:
  /// the first row the pickers would show (`isCustomExerciseRow`) whose name
  /// matches, compared as [libraryLoggingTypeOf] compares.
  static String? _ownLoggingTypeOf(String exerciseName) {
    try {
      final box = HiveService.instance.customBox;
      final asked = exerciseNameKey(exerciseName);
      for (final k in box.keys) {
        final v = box.get(k);
        if (v is! Map || !ExerciseRepository.isCustomExerciseRow(k, v)) continue;
        final name = v['name'];
        if (name is! String || exerciseNameKey(name) != asked) continue;
        final lt = v['logging_type'];
        if (lt is String && lt.isNotEmpty) return lt;
      }
    } catch (_) {
      // No user session / box closed: no own exercises.
    }
    return null;
  }

  /// What type [exerciseName] IS (OI-759, OI-266), or null when nobody knows
  /// the name: the library's, else the user's own exercise's. The one answer
  /// for a log, a template's row and the coach's doors. Whatever a row or a
  /// caller says beside it is only asked after it.
  static String? loggingTypeOf(String exerciseName) =>
      libraryLoggingTypeOf(exerciseName) ?? _ownLoggingTypeOf(exerciseName);

  /// The logging type a log of [exerciseName] on [date]'s IST day will be
  /// judged by before a coach write: the exercise's own ([loggingTypeOf]),
  /// else the `logging_type` of the row that day already holds for the name,
  /// else null (nothing knows the name yet). For a name nobody knows,
  /// [logExercise] resolves the type over the stored and the incoming sets and
  /// re-shapes ALL of them by it, so a coach door must not add a set of another
  /// shape to a stored row.
  static String? knownLoggingTypeOf(String exerciseName, DateTime date) {
    final known = loggingTypeOf(exerciseName);
    if (known != null) return known;
    try {
      final row =
          HiveService.instance.workoutBox.get(exlogKey(date, exerciseName));
      if (row is Map) {
        final t = row['logging_type'];
        if (t is String && t.isNotEmpty) return t;
      }
    } catch (_) {
      // Box not open: nothing known.
    }
    return null;
  }

  /// APK Test #12.5 / Class 1a — library-aware logging_type resolver.
  ///
  /// Consults the bundled exercise library first. For known exercises
  /// (Push Up, Hanging Leg Raise, Jump Rope, …) the library type wins
  /// regardless of what the data shape suggests — the data may be
  /// corrupt (swap-state retention, controller bleed) and the library
  /// is the canonical truth.
  ///
  /// An own exercise has the type its owner gave it (OI-266: a weighted
  /// bodyweight set looks like any weight set), except in a session: there it
  /// is [slotType], the type whose boxes the person filled. The two differ
  /// when the owner changed the type after the day was planned, and the own
  /// type would then clear what was just typed. Data-shape inference is left
  /// for a name neither knows, e.g. an own exercise deleted since.
  String _resolveLoggingType(
    String exerciseName,
    List<ExerciseSet> sets, {
    String? hint,
    String? slotType,
    String? storedType,
  }) {
    final library = libraryLoggingTypeOf(exerciseName);
    if (library != null) return library;
    final own = _ownLoggingTypeOf(exerciseName);
    if (own != null) {
      return slotType != null && slotType.isNotEmpty ? slotType : own;
    }

    // OI-389 U3: the slot the user filled, then the row already stored —
    // cardio / distance only. A data-shape guess cannot tell a custom cardio
    // set (minutes, no weight) from a timed one, and `timed` clears its km.
    if (hint == 'cardio' || hint == 'distance') return hint!;
    if (storedType == 'cardio' || storedType == 'distance') return storedType!;

    // Data-shape inference (a name nobody knows).
    final hasDur = sets.any((s) => s.durationSec != null && s.durationSec! > 0);
    final hasWeight = sets.any((s) => s.weightKg > 0);
    if (hasDur && !hasWeight) return 'timed';
    if (hasWeight) return 'weight_reps';
    return 'bodyweight_reps';
  }

  /// a4c7d1: Normalize set values to match the exercise's logging type.
  ///
  /// When an exercise is swapped mid-workout (e.g., timed → weight/reps),
  /// the in-session values may carry the OLD type's format. This method
  /// clears the fields [fieldsClearedFor] lists for the type (OI-389 U2: the
  /// old else-branch zeroed every non-timed duration, cardio's minutes
  /// included) and stores a km <= 0 as absent.
  List<ExerciseSet> _normalizeSetsByLoggingType(
    List<ExerciseSet> sets,
    String loggingType,
  ) {
    return sets.map((s) {
      final cleared = fieldsClearedFor(
        loggingType,
        hasDuration: (s.durationSec ?? 0) > 0,
        hasKm: (s.distanceKm ?? 0) > 0,
      );
      final km = ExerciseSet.canonicalKm(s.distanceKm);
      return s.copyWith(
        weightKg: cleared.weight ? 0.0 : null,
        reps: cleared.reps ? 0 : null,
        clearDuration: cleared.duration,
        clearDistance: cleared.distance || km == null,
      );
    }).toList();
  }

  /// APK Test #12.5 / Class 1b — strip phantom fields when the
  /// resolved logging_type doesn't accommodate them.
  ///
  /// Examples of phantoms we've observed in production:
  /// - Push Up (`bodyweight_reps`) with `durationSec=18` from a stale
  ///   `_durationControllers` text after a swap.
  /// - Handstand Hold (`timed`) with `weightKg=1.0` (bogus 1kg).
  ///
  /// Per-set entries that would surface as "18 secs" for a bodyweight
  /// chip get cleaned here before persistence so every reader (receipt,
  /// train calendar, cloud projection) sees consistent data. OI-389: reads the
  /// same [fieldsClearedFor] table as the normaliser.
  List<ExerciseSet> _stripPhantomFields(
    List<ExerciseSet> sets,
    String resolvedType,
  ) =>
      _normalizeSetsByLoggingType(sets, resolvedType);

  /// OI-382: the per-set bounds, read from RAW values. Null when within
  /// bounds; otherwise the refusal to return.
  static WriteResult? setBoundViolation(int? durationSec, double? distanceKm) {
    if (durationSec != null &&
        (durationSec < 0 || durationSec > kMaxSetDurationSec)) {
      return WriteResult.invalid('duration_out_of_range',
          'durationSec must be 0..$kMaxSetDurationSec');
    }
    if (distanceKm != null &&
        (distanceKm < 0 || distanceKm > kMaxSetDistanceKm)) {
      return WriteResult.invalid('distance_out_of_range',
          'distanceKm must be 0..$kMaxSetDistanceKm');
    }
    return null;
  }

  /// A km total rounded to 0.001, the cloud column's scale (`numeric(8,3)`).
  static double roundKm(double km) => (km * 1000).round() / 1000;

  /// OI-389: a row's per-set entries as the readers resolve them
  /// ([WorkoutReadService.perSetList]: the longer of `sets` / `sets_detail`),
  /// copied, with a legacy `duration_seconds` translated to `duration_sec` as
  /// [editLog] does.
  static List<Map<String, dynamic>> _perSetMaps(Map<String, dynamic> log) =>
      WorkoutReadService.perSetList(log).map((e) {
        final m = Map<String, dynamic>.from(e);
        if (m.containsKey('duration_seconds') &&
            !m.containsKey('duration_sec')) {
          m['duration_sec'] = m['duration_seconds'];
        }
        return m;
      }).toList();

  /// THE single union read-modify-write for `exercise_log_index_<date>`.
  ///
  /// Public so the cloud restore (`sync_workout._restoreExerciseLogs`) and
  /// [logExercise]'s own append share ONE index-append implementation (DRY — no
  /// writer/restore drift). Union semantics: only ever ADDS a key, never removes
  /// one, so a restore and a concurrent log can't lose each other's entries. The
  /// read→put has no `await` between them, so the update is atomic on the single
  /// isolate (verified: concurrent unlocked appends lose nothing — Hive commits
  /// in-memory before it yields for the disk flush). The put is AWAITED so the
  /// index reaches disk before the caller returns. closes-diagnose: e4a8b1.
  Future<void> addToExlogIndex(Box box, String dateStr, String key) async {
    final indexKey = 'exercise_log_index_$dateStr';
    final raw = box.get(indexKey);
    final List<String> list =
        (raw is List) ? raw.cast<String>().toList() : <String>[];
    if (!list.contains(key)) {
      list.add(key);
      await box.put(indexKey, list);
    }
  }

  /// Durably appends [key] to `exercise_log_index_<date>` via [addToExlogIndex].
  /// The `box.put` is AWAITED (and the chain is async) so the index entry reaches
  /// disk before the caller returns. Previously this was a `void` helper that
  /// dropped the put Future — the row write was awaited but the index write was
  /// not, so an app close before Hive flushed lost the index entry and the
  /// just-logged exercise vanished from the reader (orphaned row left on disk).
  /// closes-diagnose: e4a8b1.
  Future<void> _appendToIndex(Box box, String dateStr, String key) =>
      addToExlogIndex(box, dateStr, key);

  /// Inverse of [addToExlogIndex] — removes [key] from
  /// `exercise_log_index_<dateStr>` if present. PRIVATE and called ONLY from
  /// [moveExerciseLogs] (a mutating writer): addToExlogIndex/reconcile are
  /// deliberately UNION-only (add, never remove) so a restore and a
  /// concurrent log can't lose each other's entries, but a MOVED row's old
  /// key is genuinely stale on the source date's index — leaving it there
  /// makes the reader resolve a dangling key (harmless on read) and breaks
  /// the "index == truth" invariant the canonical read leans on. Idempotent
  /// no-op when the key or the index is absent.
  Future<void> _removeFromExlogIndex(
      Box box, String dateStr, String key) async {
    final indexKey = 'exercise_log_index_$dateStr';
    final raw = box.get(indexKey);
    if (raw is! List) return;
    final list = raw.cast<String>().toList();
    if (!list.remove(key)) return;
    await box.put(indexKey, list);
  }

  /// Defense-in-depth: rebuilds every `exercise_log_index_<date>` as the UNION
  /// of the actual `exlog_<date>_<hash>` keys present in the workout box (never
  /// removes a present key). Run after a background restore so any index drift
  /// (a lost index write — the e4a8b1 class — or a rogue writer) self-heals on
  /// next sign-in, even for a row the additive restore left untouched.
  /// [box] is injectable for tests; defaults to the live workout box.
  /// closes-diagnose: e4a8b1.
  Future<void> reconcileExlogIndexes([Box? box]) async {
    final b = box ?? HiveService.instance.workoutBox;
    final byDate = <String, List<String>>{};
    for (final k in b.keys) {
      if (k is! String || !k.startsWith('exlog_')) continue;
      final rest = k.substring('exlog_'.length);
      if (rest.length < 10) continue; // exlog_<YYYY-MM-DD>_<hash>
      final dateStr = rest.substring(0, 10);
      byDate.putIfAbsent(dateStr, () => <String>[]).add(k);
    }
    for (final entry in byDate.entries) {
      final indexKey = 'exercise_log_index_${entry.key}';
      final raw = b.get(indexKey);
      final List<String> list =
          (raw is List) ? raw.cast<String>().toList() : <String>[];
      final seen = list.toSet();
      var changed = false;
      for (final k in entry.value) {
        if (seen.add(k)) {
          list.add(k);
          changed = true;
        }
      }
      if (changed) await b.put(indexKey, list);
    }
  }

  /// [completedVia] records HOW this day was completed for completion
  /// telemetry / coach-memory. Values: 'app' (UI finish button, default),
  /// 'auto' (derived all-logged backstop after a coach logSet), 'tap' (the
  /// coach tile's Complete workout), 'train_tap' (Train's COMPLETE WORKOUT,
  /// coach parity 1b), 'chat_card' (the chat's workout card). Stamped on both the schedule row and the wlog row so
  /// downstream analytics can attribute completions. Unit 1 (tap card).
  Future<WriteResult> markCompleted({
    required DateTime date,
    required String workoutName,
    required int durationSec,
    int? rpe,
    String completedVia = 'app',
    WidgetRef? ref,
  }) async {
    workoutName = pgSafeText(workoutName);
    if (workoutName.trim().isEmpty) {
      return WriteResult.fail('workoutName must be non-empty');
    }
    if (durationSec < 0) {
      return WriteResult.fail('durationSec must be >= 0');
    }

    final dateStr = istDateStr(date);
    final c = await _acquireLock(dateStr);
    try {
      // OI-717 test seam: a forced result, returned before anything is read
      // or written. Null in production.
      final forced = debugMarkCompletedResultForTests?.call(date);
      if (forced != null) return forced;
      final box = HiveService.instance.workoutBox;
      final sKey = scheduleKey(date);
      final wKey = wlogKey(date);

      // NOTE (Unit 1 follow-up, 280c4d): markCompleted stays a pure idempotent
      // WRITER — it UPSERTS the single wlog_<date> row (no duplicate) and UPDATES
      // fields on a re-call (e.g. a re-finish with a longer duration — pinned by
      // mark_completed_test 'second call updates'). Re-completion of an already-
      // 'completed' day is filtered at the CALLERS (completeWorkoutFromPrompt +
      // _maybeCompleteScheduledDay both skip a 'completed'/'rest' day), so no
      // internal early-return is needed. An earlier draft added one to avoid a
      // tap-vs-backstop double-stamp, but it over-reached and broke the update
      // contract; the per-date lock + caller gates already make double-completion
      // a benign rare race that simply re-stamps the same 'completed' state.

      // Coach workout parity 1a (OI-379): decide, under this lock and BEFORE
      // any write, whether this call is the day's FIRST completion. Two doors
      // completing one day serialise here, so exactly one sees true. A day
      // whose wlog_ survived a reset to planned/skipped is not first again:
      // the completed-day heal already counts its wlog (plan rev 4, R3-F4).
      final sched = box.get(sKey);
      final prevWlog = box.get(wKey);
      final newlyCompleted =
          (sched is! Map || sched['status'] != 'completed') &&
              prevWlog == null;
      // A tap or the typed backstop passes 0 s; racing a door that stored a
      // real duration (the chat card, Active Workout), it must not wipe it.
      // A real duration still replaces the stored one (the update contract).
      final keptDurationSec = durationSec == 0
          ? (WorkoutReadService.workoutLogDurationSeconds(prevWlog) ?? 0)
          : durationSec;

      // 1. Update schedule entry status='completed' (preserve other fields)
      if (sched is Map) {
        final m = Map<String, dynamic>.from(sched);
        m['status'] = 'completed';
        m['completed_at_ms'] = DateTime.now().millisecondsSinceEpoch;
        m['completed_via'] = completedVia;
        await box.put(sKey, m);
      } else {
        // No prior schedule (e.g. AI-coach-only logging) — synthesize one.
        await box.put(sKey, {
          'workout_name': workoutName,
          'status': 'completed',
          'type': 'logged',
          'completed_at_ms': DateTime.now().millisecondsSinceEpoch,
          'completed_via': completedVia,
        });
      }

      // 2. Upsert wlog_<date>
      // f1c8e4: stamp `type: 'workout_log'` + `completed_at` (ISO). EVERY
      // count/history reader filters `type == 'workout_log'`
      // (getWeeklyWorkoutCounts → reports "This Week" tile + frequency chart,
      // getWorkoutLogs → history, BadgeService.totalWorkouts, AiSnapshotBuilder)
      // and getRecentWorkoutCompletionHours reads the ISO `completed_at`. The
      // replaced saveWorkoutLog + the restore path (_restoreWorkoutLogs) BOTH
      // stamp these; the A-13 derive-only refactor dropped them when it routed
      // live completion through markCompleted, so a live completion was invisible
      // to those readers until a reinstall+restore re-tagged the row. Keep
      // completed_at_ms too (the schedule-completion duration-join + epoch
      // readers use it). One timestamp instant for both fields.
      final completedAt = DateTime.now();
      final wlog = <String, dynamic>{
        'type': 'workout_log',
        'workout_name': workoutName,
        'date': dateStr,
        'duration_seconds': keptDurationSec,
        if (rpe != null) 'rpe': rpe,
        // audit-fixwave 2026-07-02 / F19 — stamp completed_at in UTC. Pre-fix
        // this serialized device-local (IST) wall-clock into the timestamptz
        // column (a +5:30 skew vs the exercises' UTC created_at). The `date`
        // date-key stays IST (istDateStr, §4.5); only the audit timestamp is
        // normalized. completed_at_ms is epoch (already UTC-based) — unchanged.
        'completed_at': completedAt.toUtc().toIso8601String(),
        'completed_at_ms': completedAt.millisecondsSinceEpoch,
        'completed_via': completedVia,
      };
      await box.put(wKey, wlog);

      // 3. Fire-and-forget cloud sync
      unawaited(SyncService.instance.syncWorkoutData());
      unawaited(SyncService.instance.pushSnapshot());

      // 4. Provider invalidation
      if (ref != null && onInvalidate != null) {
        try {
          onInvalidate!(ref);
        } catch (e, st) {
          // audit-2026-05-11 H-42 — telemetry pair.
          debugPrint('[WorkoutWriteService.markCompleted] inv: $e\n$st');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'workout_write_service_mark_completed_invalidation'));
        }
      }

      return WriteResult.ok(wKey, newlyCompleted: newlyCompleted);
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[WorkoutWriteService.markCompleted] $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'workout_write_service_mark_completed'));
      return WriteResult.fail(e.toString());
    } finally {
      _releaseLock(dateStr, c);
    }
  }

  /// AS1c session changes (OI-717, plan `docs/plans/athlete-state-as1c-session-changes.md`
  /// D5): adds [session] (built by `session_changes.dart` `buildSession`) to
  /// `session_changes_<date>` in the user's `workoutBox`, or replaces the one
  /// with the same `id`. Called by the Active Workout save after a successful
  /// [markCompleted], under the same date lock.
  ///
  /// - Refuses (`session_changes_owner_changed`) when the Hive owner is not
  ///   [expectedOwner].
  /// - Never rewrites a value of a newer shape version (event
  ///   `session_changes_newer_version`).
  /// - Carries a stored session entry it cannot read; keeps the newest
  ///   [kSessionChangesPerDayCap] readable sessions; keeps unknown keys.
  /// - Fires the workout push after its put (OI-718): the pass that
  ///   [markCompleted] started may already have read the box. Never throws.
  Future<WriteResult> recordSessionChanges({
    required DateTime date,
    required Map<String, dynamic> session,
    required String? expectedOwner,
  }) async {
    if (!isReadableSession(session)) {
      return WriteResult.fail('session_changes_unreadable_session');
    }
    final dateStr = istDateStr(date);
    final c = await _acquireLock(dateStr);
    try {
      if (expectedOwner == null ||
          HiveUserSession.currentOwnerFullId != expectedOwner) {
        return WriteResult.fail('session_changes_owner_changed');
      }
      final box = HiveService.instance.workoutBox;
      final key = sessionChangesKey(dateStr);
      final stored = box.get(key);
      if (isNewerVersion(stored)) {
        unawaited(ErrorTelemetry.logEvent('session_changes_newer_version',
            message: 'v=${storedVersionOf(stored)}'));
        return WriteResult.fail('session_changes_newer_version');
      }
      await box.put(key, withSession(stored, session));
      unawaited(SyncService.instance.syncWorkoutData());
      return WriteResult.ok(key);
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair (the caller adds its LOW event).
      debugPrint('[WorkoutWriteService.recordSessionChanges] ${e.runtimeType}');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'workout_write_service_record_session_changes'));
      return WriteResult.fail('session_changes_write_failed:${e.runtimeType}');
    } finally {
      _releaseLock(dateStr, c);
    }
  }

  /// Test seam: the IST dates whose [mergeRestoredSessionChanges] fails.
  @visibleForTesting
  static Set<String> debugFailSessionMergeForTests = const <String>{};

  /// AS1c session changes sync (OI-718, plan
  /// `docs/plans/athlete-state-as1c-session-changes-sync.md` D3): merges the
  /// restored [sessions] into the day [istDate], under the same date lock as
  /// [recordSessionChanges]. A session the device holds is never replaced and
  /// never removed ([withRestoredSessions]).
  ///
  /// `merged` is false when nothing may be concluded (another Hive owner, a
  /// failed write); a day of a newer shape version is left alone and counts as
  /// merged. [istDate] is the date STRING of the cloud row, never a `DateTime`.
  /// Fires no sync. Never throws.
  Future<({bool merged, List<String> addedIds})> mergeRestoredSessionChanges({
    required String istDate,
    required List<Map<String, dynamic>> sessions,
    required String expectedOwner,
  }) async {
    final c = await _acquireLock(istDate);
    try {
      if (HiveUserSession.currentOwnerFullId != expectedOwner) {
        return (merged: false, addedIds: const <String>[]);
      }
      if (debugFailSessionMergeForTests.contains(istDate)) {
        throw StateError('debugFailSessionMergeForTests');
      }
      final box = HiveService.instance.workoutBox;
      final key = sessionChangesKey(istDate);
      final stored = box.get(key);
      if (isNewerVersion(stored)) {
        return (merged: true, addedIds: const <String>[]);
      }
      final next = withRestoredSessions(stored, sessions);
      if (next.addedIds.isNotEmpty) await box.put(key, next.value);
      return (merged: true, addedIds: next.addedIds);
    } catch (e, st) {
      debugPrint(
          '[WorkoutWriteService.mergeRestoredSessionChanges] ${e.runtimeType}');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'workout_write_service_merge_restored_session_changes'));
      return (merged: false, addedIds: const <String>[]);
    } finally {
      _releaseLock(istDate, c);
    }
  }

  Future<WriteResult> upsertScheduled({
    required DateTime date,
    required Map<String, dynamic> entry,
    required WriteSource source,
    WidgetRef? ref,
    Object? ifUnchangedFrom,
  }) async {
    final dateStr = istDateStr(date);
    final c = await _acquireLock(dateStr);
    try {
      // 7c2e91 test seam: a forced result, returned before anything is read
      // or written. Null in production.
      final forced = debugUpsertScheduledResultForTests?.call(date, source);
      if (forced != null) return forced;

      final box = HiveService.instance.workoutBox;
      final key = scheduleKey(date);

      // Theme H fix (diagnose <id>) — refuse to overwrite a completed day
      // from planGenerator. Pre-fix: phase regeneration that normalize-to-
      // Monday'd onto a date with an already-completed workout silently
      // clobbered the completed entry (no `status`, no `completed_at`).
      // Founder hit this 2026-05-21 — Phase 2 W1 generation overwrote
      // Phase 1 W4 entries the founder had completed.
      //
      // Scope to planGenerator only — every other source has a legitimate
      // reason to write to a completed day:
      //   - activeWorkout / editSheet — user is editing or re-logging.
      //   - aiCoach / manual — user explicitly invoked.
      //   - schedSwap — reschedule keeps the completed status intact via
      //     a separate path (swapScheduledDays, which refuses completed days).
      //   - restore — cloud restore must be able to replay history.
      final existingRaw = box.get(key);
      final existingMap = existingRaw is Map
          ? Map<String, dynamic>.from(existingRaw)
          : null;
      if (existingMap != null &&
          existingMap['status'] == 'completed' &&
          source == WriteSource.planGenerator) {
        unawaited(ErrorTelemetry.logEvent(
            'upsert_scheduled_skipped_completed_day',
            message: 'date=$dateStr source=${source.code} key=$key'));
        return WriteResult.fail(completedDayRefusedMessage);
      }
      // c3e9a4: a caller that built [entry] from a row read BEFORE this lock
      // passes that row; another writer's put since then replaces the object.
      if (ifUnchangedFrom != null && !identical(existingRaw, ifUnchangedFrom)) {
        return WriteResult.fail(rowChangedMessage);
      }

      // First month 3b: a sick day stays one through every rebuild.
      final sick = source == WriteSource.restore
          ? null
          : SickDaysService.instance.onWrite(dateStr, entry,
              rebuild: source == WriteSource.planGenerator ||
                  source == WriteSource.schedSwap);
      if (sick != null && sick.refused) {
        return WriteResult.fail(sickDayRefusedMessage);
      }

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      entry = pgSafeRow(sick?.row ??
          // 3c: a day without a gym gets the bodyweight workout.
          (source == WriteSource.restore
              ? null
              : NoGymService.instance.onWrite(dateStr, entry)) ??
          entry);
      final stamped = <String, dynamic>{
        ...entry,
        'date': dateStr,
        'source': source.code,
        'updated_at_ms': nowMs,
      };
      // Spec §5.7 carry-forward: rewriting an arranged (day-swapped) date is
      // itself a newer arrangement, so an older swap arriving from another
      // device (restore merge L3) cannot overwrite this write.
      if (carriesArrangement(existing: existingMap, entry: entry, source: source)) {
        stamped['arranged_at_ms'] = nowMs;
      }
      await box.put(key, stamped);

      unawaited(SyncService.instance.syncWorkoutData());
      unawaited(SyncService.instance.pushSnapshot());

      if (ref != null && onInvalidate != null) {
        try {
          onInvalidate!(ref);
        } catch (e, st) {
          // audit-2026-05-11 H-42 — telemetry pair.
          debugPrint('[WorkoutWriteService.upsertScheduled] inv: $e\n$st');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'workout_write_service_upsert_scheduled_invalidation'));
        }
      }

      return WriteResult.ok(key);
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[WorkoutWriteService.upsertScheduled] $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'workout_write_service_upsert_scheduled'));
      return WriteResult.fail(e.toString());
    } finally {
      _releaseLock(dateStr, c);
    }
  }

  /// Replaces the row of [date] by what [build] makes of the live one, under
  /// the date's lock; null writes nothing. For sick days, whose row follows
  /// `SickDaysStore`.
  Future<WriteResult> rewriteScheduled({
    required DateTime date,
    required Map<String, dynamic>? Function(Map<String, dynamic>? live) build,
  }) async {
    final dateStr = istDateStr(date);
    final c = await _acquireLock(dateStr);
    try {
      final box = HiveService.instance.workoutBox;
      final key = scheduleKey(date);
      final raw = box.get(key);
      final row = build(raw is Map ? _swapDeepCopyMap(raw) : null);
      if (row == null) return WriteResult.ok(key);
      await box.put(key, {
        ...pgSafeRow(row),
        'date': dateStr,
        'updated_at_ms': DateTime.now().millisecondsSinceEpoch,
      });
      unawaited(SyncService.instance.syncWorkoutData());
      unawaited(SyncService.instance.pushSnapshot());
      return WriteResult.ok(key);
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'workout_write_service_rewrite_scheduled'));
      return WriteResult.fail(e.toString());
    } finally {
      _releaseLock(dateStr, c);
    }
  }

  /// Spec §5.7 carry-forward. `daySwap` sets the stamp itself; `restore`
  /// copies the source row's. Pure; extracted for behavioural coverage.
  @visibleForTesting
  static bool carriesArrangement({
    required Map<String, dynamic>? existing,
    required Map<String, dynamic> entry,
    required WriteSource source,
  }) {
    if (source == WriteSource.daySwap || source == WriteSource.restore) {
      return false;
    }
    if (entry.containsKey('arranged_at_ms')) return false;
    return existing != null && existing['arranged_at_ms'] != null;
  }

  /// Written as [WriteResult.errorMessage] when [swapScheduledDays]'s build
  /// function refuses (the caller's rules said no), so a refusal is never
  /// mistaken for a write failure.
  static const String daySwapRefusedMessage = 'day_swap_refused';

  /// Written as [WriteResult.errorMessage] when [upsertScheduled] refuses to
  /// overwrite a completed day from [WriteSource.planGenerator].
  static const String completedDayRefusedMessage =
      'refusing to overwrite completed day from planGenerator';

  /// [WriteResult.errorMessage] when [upsertScheduled] refuses a protected sick
  /// day to anything but a rebuild of the plan.
  static const String sickDayRefusedMessage = 'a sick day';

  /// [WriteResult.errorMessage] when [upsertScheduled]'s `ifUnchangedFrom`
  /// row is no longer the stored one (another writer got there first).
  static const String rowChangedMessage = 'schedule row changed since read';

  static const String _displacedPrefix = 'displaced_';

  /// 7c2e91 test seam: when set, [upsertScheduled] calls it inside the
  /// per-date lock with the caller's raw `date` and `source`; a non-null
  /// return is returned as the write's result and nothing is written. It lets
  /// a test make ONE write of a multi-write action fail, and read the instant
  /// a caller handed in. Null in production.
  @visibleForTesting
  static WriteResult? Function(DateTime date, WriteSource source)?
      debugUpsertScheduledResultForTests;

  /// OI-717 test seam: when set, [markCompleted] calls it inside the date
  /// lock; a non-null return is returned and nothing is written. Null in
  /// production.
  @visibleForTesting
  static WriteResult? Function(DateTime date)? debugMarkCompletedResultForTests;

  /// OI-532 test seam: awaited inside [swapScheduledDays] after the dates are
  /// marked unpushed and before the first row is written. Null in production.
  @visibleForTesting
  static Future<void> Function()? debugAfterPreMarkForTests;

  /// Exchanges the schedule rows of two dates — the day-swap engine's one
  /// write (spec §5.4). Takes the two-date lock in sorted order, reads both
  /// rows and both `displaced_<date>` backups as deep copies, and hands them
  /// to [build], which returns the new rows and backups, or null to refuse.
  /// Writes all four keys or none: if a write throws, every key already
  /// written is restored to its previous value and the failure is returned.
  /// A completed day is never moved, whatever [build] returns. Fans out ONE
  /// sync pass and ONE snapshot push.
  Future<WriteResult> swapScheduledDays({
    required DateTime dateA,
    required DateTime dateB,
    required ScheduledDaySwapWrite? Function(ScheduledDaySwapLive live) build,
    WidgetRef? ref,
  }) async {
    final aStr = istDateStr(dateA);
    final bStr = istDateStr(dateB);
    if (aStr == bStr) {
      return WriteResult.fail('dateA and dateB are the same');
    }
    final keys = [aStr, bStr]..sort();
    final c1 = await _acquireLock(keys[0]);
    final c2 = await _acquireLock(keys[1]);
    try {
      final box = HiveService.instance.workoutBox;
      final keyA = scheduleKey(dateA);
      final keyB = scheduleKey(dateB);
      final dispA = '$_displacedPrefix$aStr';
      final dispB = '$_displacedPrefix$bStr';
      Map<String, dynamic>? read(String k) {
        final raw = box.get(k);
        return raw is Map ? _swapDeepCopyMap(raw) : null;
      }

      final live = (
        rowA: read(keyA),
        rowB: read(keyB),
        displacedA: read(dispA),
        displacedB: read(dispB),
      );
      final plan = build(live);
      if (plan == null) {
        return WriteResult.fail(daySwapRefusedMessage);
      }
      if (live.rowA?['status'] == 'completed' ||
          live.rowB?['status'] == 'completed') {
        unawaited(ErrorTelemetry.logEvent('day_swap_completed_guard',
            message: 'a=$aStr b=$bStr'));
        return WriteResult.fail(daySwapRefusedMessage);
      }
      // Not every caller asks `DaySwapRules.lockOf` (the training days mover).
      if (isSickRow(live.rowA) || isSickRow(live.rowB)) {
        return WriteResult.fail(daySwapRefusedMessage);
      }

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      Map<String, dynamic> stamp(Map<String, dynamic> row, String date) => {
            ...row,
            'date': date,
            'source': WriteSource.daySwap.code,
            'updated_at_ms': nowMs,
          };
      final writes = <String, Map<String, dynamic>?>{
        keyA: stamp(plan.rowA, aStr),
        keyB: stamp(plan.rowB, bStr),
        dispA: plan.displacedA,
        dispB: plan.displacedB,
      };
      // OI-532 (plan docs/plans/oi532-sched-restore-unpushed-swap.md 5.2): the
      // two dates are in flight and marked unpushed BEFORE the first row is
      // written (a restore takes no date lock, and every put yields), and
      // marked again after the last, so a push that read the first token can
      // never clear the mark. Never fails the swap.
      final swapDates = <String>{aStr, bStr};
      try {
        try {
          await SchedUnpushedSwaps.beginSwap(box, swapDates);
        } catch (e, st) {
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'workout_write_service_swap_mark'));
        }
        final hook = debugAfterPreMarkForTests;
        if (hook != null) await hook();
        // B-pass F2: the mark above awaited, and the restore takes no date
        // lock, so a row may have changed since [build] read it (a cloud
        // completion landing). Write nothing built from a stale read.
        if (!_swapRowsUnchanged(box, keyA, live.rowA) ||
            !_swapRowsUnchanged(box, keyB, live.rowB)) {
          unawaited(ErrorTelemetry.logEvent('day_swap_row_changed_mid_swap',
              message: 'a=$aStr b=$bStr'));
          return WriteResult.fail(daySwapRefusedMessage);
        }
        final previous = <String, Object?>{
          for (final k in writes.keys) k: box.get(k),
        };
        final written = <String>[];
        try {
          for (final e in writes.entries) {
            if (e.value == null) {
              if (box.containsKey(e.key)) {
                await box.delete(e.key);
                written.add(e.key);
              }
            } else {
              await box.put(e.key, e.value);
              written.add(e.key);
            }
          }
        } catch (_) {
          for (final k in written.reversed) {
            try {
              final prev = previous[k];
              if (prev == null) {
                await box.delete(k);
              } else {
                await box.put(k, prev);
              }
            } catch (e, st) {
              unawaited(ErrorTelemetry.recordNonFatal(e, st,
                  reason: 'workout_write_service_swap_rollback'));
            }
          }
          rethrow;
        }
        try {
          await SchedUnpushedSwaps.markAll(box, swapDates);
        } catch (e, st) {
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'workout_write_service_swap_mark'));
        }
      } finally {
        SchedUnpushedSwaps.endSwap(swapDates);
      }

      unawaited(SyncService.instance.syncWorkoutData());
      unawaited(SyncService.instance.pushSnapshot());

      if (ref != null && onInvalidate != null) {
        try {
          onInvalidate!(ref);
        } catch (e, st) {
          debugPrint('[WorkoutWriteService.swapScheduledDays] inv: $e\n$st');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'workout_write_service_swap_scheduled_days_invalidation'));
        }
      }
      return WriteResult.ok(keyA);
    } catch (e, st) {
      debugPrint('[WorkoutWriteService.swapScheduledDays] $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'workout_write_service_swap_scheduled_days'));
      return WriteResult.fail(e.toString());
    } finally {
      _releaseLock(keys[1], c2);
      _releaseLock(keys[0], c1);
    }
  }

  /// True when [key] still holds what [read] (a deep copy taken earlier under
  /// the lock) held. Canonical JSON, so key order does not matter.
  static bool _swapRowsUnchanged(
      Box<dynamic> box, String key, Map<String, dynamic>? read) {
    final raw = box.get(key);
    final now = raw is Map ? _swapDeepCopyMap(raw) : null;
    if (now == null || read == null) return now == null && read == null;
    return jsonEncode(_canonical(now)) == jsonEncode(_canonical(read));
  }

  static Object? _canonical(Object? v) {
    if (v is Map) {
      final keys = v.keys.map((k) => k.toString()).toList()..sort();
      return {for (final k in keys) k: _canonical(v[k])};
    }
    if (v is List) return v.map(_canonical).toList();
    return v;
  }

  static Map<String, dynamic> _swapDeepCopyMap(Map raw) => <String, dynamic>{
        for (final e in raw.entries) e.key.toString(): _swapDeepCopy(e.value),
      };

  static Object? _swapDeepCopy(Object? v) {
    if (v is Map) return _swapDeepCopyMap(v);
    if (v is List) return v.map(_swapDeepCopy).toList();
    return v;
  }

  /// L1a-2 U2 heal: re-keys a RESTORED exercise-log row onto its workout day.
  /// A row restored before the day came from `workout_log_id` sits under the
  /// key of the day it was last WRITTEN; the next restore would otherwise
  /// write a second row under the workout-day key. Moves the row (id, `date`)
  /// and fixes both day indexes; a no-op unless [oldKey] holds a row and
  /// [newKey] is free. Not a user write, so `updated_at_ms` is not stamped.
  Future<void> rekeyRestoredExerciseLog({
    required String oldKey,
    required String newKey,
    required String newDate,
  }) async {
    final box = HiveService.instance.workoutBox;
    final raw = box.get(oldKey);
    if (raw is! Map || box.get(newKey) != null) return;
    final row = Map<String, dynamic>.from(raw);
    final oldDate = row['date']?.toString();
    row['id'] = newKey;
    row['date'] = newDate;
    await box.put(newKey, row);
    await box.delete(oldKey);
    await addToExlogIndex(box, newDate, newKey);
    if (oldDate != null) await _removeFromExlogIndex(box, oldDate, oldKey);
  }


  /// C2 (e8f4a3) — re-keys partial `exlog_<fromDate>_*` rows onto `<toDate>`
  /// so a moved day keeps its logged exercises (the all-logged completion
  /// backstop and the AI snapshot's today_workout / yesterday_workout both read
  /// these keys by date; there is no `recent_logs` snapshot key).
  ///
  /// Keys are NEVER hand-built: destination keys go through the canonical
  /// [exlogKey] (UUID-v5 name hash, H-16); source rows are matched on their
  /// own `date` field, which every canonical writer emits.
  ///
  /// Review round 1 (e8f4a3) additions, all inside THIS writer (CQRS — the
  /// read helpers must never mutate):
  ///   • INDEX MAINTENANCE — the re-key previously wrote raw `box.put` and
  ///     never touched `exercise_log_index_<date>`. The canonical read
  ///     `WorkoutReadService.exerciseLogsForIstDate` is INDEX-FIRST and
  ///     early-returns on a resolvable non-empty destination index, so moved
  ///     rows were invisible on any date that already had logs, and the
  ///     source date's index kept dangling keys. Now: new key appended to
  ///     `exercise_log_index_<toDate>` (via [addToExlogIndex]) and the old
  ///     key removed from `exercise_log_index_<fromDate>` (via
  ///     [_removeFromExlogIndex]).
  ///   • DESTINATION COLLISION — an existing destination row for the same
  ///     exercise name is MERGED (moved row's `sets[]` appended; the existing
  ///     row's `workout_log_id` and identity kept) instead of overwritten.
  ///     The set-derived aggregates (`set_number`/`reps_completed`/
  ///     `weight_kg`/`volume_kg`) are recomputed from the merged list to the
  ///     same derived-fields contract [logExercise] stamps — stale aggregates
  ///     beside a longer `sets[]` would be the writer/reader drift class.
  ///     Review round 2 (e8f4a3 B1): preserve-don't-shrink — a side with NO
  ///     `sets[]` but top-level aggregates (the restore-shaped row
  ///     sync_workout.dart writes when the workout_log_sets join is empty)
  ///     contributes its own aggregates instead of being recomputed from an
  ///     empty sets list, so a collision can only GROW the totals.
  ///   • WLOG RE-STAMP — `workout_log_id` is re-keyed to `wlog_<toDate>` so
  ///     the destination receipt (scoped by workoutLogId) includes the moved
  ///     rows. Only when the row CARRIES an id (restore-shaped legacy rows
  ///     may not).
  ///
  /// CLOUD: the moved-out day's `workout_log_exercises` row is tombstoned
  /// through `PendingExlogDeletes` (L1a-2 U4, closes the exlog half of
  /// OI-218): both branches queue the SOURCE day's key, and the target day's
  /// queued delete (if any) is cancelled. The remaining half of OI-218 -- a
  /// restore-recreated terminal schedule row losing `moved_to`/`moved_via` --
  /// is a different table and stays open.
  Future<void> moveExerciseLogs({
    required String fromDate,
    required String toDate,
  }) async {
    if (fromDate == toDate) return; // nothing to move (dispatcher also guards)
    final c = await _acquireLock('exlog_move_$fromDate');
    final moving = <String>{};
    try {
      final box = HiveService.instance.workoutBox;
      final keys = box.keys
          .whereType<String>()
          .where((k) => k.startsWith('exlog_'))
          .toList();
      final p = toDate.split('-');
      final toDateTime = p.length == 3
          ? DateTime.utc(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]))
          : DateTime.now().toUtc();
      for (final oldKey in keys) {
        final raw = box.get(oldKey);
        if (raw is! Map) continue;
        if (raw['date']?.toString() != fromDate) continue;
        final row = Map<String, dynamic>.from(raw);
        final name = row['exercise_name']?.toString();
        if (name == null || name.isEmpty) continue;
        final newKey = exlogKey(toDateTime, name);
        _movingLogs.add(oldKey);
        moving.add(oldKey);
        final existing = box.get(newKey);
        if (existing is Map) {
          // Collision merge — see the doc comment above.
          // OI-389: each side's list is the readers' own resolution (the
          // longer of `sets` / `sets_detail`, duration_seconds translated as
          // editLog does), so a `sets_detail`-only legacy side is merged
          // rather than dropped when `sets_detail` is removed below.
          final existingMap = Map<String, dynamic>.from(existing);
          final existingSets = _perSetMaps(existingMap);
          final movedSets = _perSetMaps(row);
          final mergedSets = [...existingSets, ...movedSets];

          // Review round 2 (e8f4a3 B1) — preserve-don't-shrink. The restore
          // writer (sync_workout.dart _restoreExerciseLogs) emits exlog rows
          // with TOP-LEVEL aggregates and NO `sets[]` when the
          // workout_log_sets join is empty. Recomputing from `mergedSets`
          // alone shrank such a row on a collision (set_number 3→1, reps
          // 30→8 …): silent data loss on real user rows. Each side
          // therefore contributes its sets-derived totals when it CARRIES
          // `sets[]`, and its OWN top-level aggregates otherwise. When both
          // sides carry `sets[]` this is numerically identical to the
          // round-1 recompute from the merged list (logExercise's
          // derived-fields contract — pinned by the round-1 collision test).
          int sideSetCount(Map r, List<Map<String, dynamic>> s) =>
              s.isNotEmpty
                  ? s.length
                  : ((r['set_number'] as num?)?.toInt() ?? 0);
          int sideReps(Map r, List<Map<String, dynamic>> s) {
            if (s.isNotEmpty) {
              var total = 0;
              for (final s2 in s) {
                total += (s2['reps'] as num?)?.toInt() ?? 0;
              }
              return total;
            }
            return (r['reps_completed'] as num?)?.toInt() ?? 0;
          }

          double sideMaxWeight(Map r, List<Map<String, dynamic>> s) {
            if (s.isNotEmpty) {
              var maxW = 0.0;
              for (final s2 in s) {
                final w = (s2['weight_kg'] as num?)?.toDouble() ?? 0.0;
                if (w > maxW) maxW = w;
              }
              return maxW;
            }
            return (r['weight_kg'] as num?)?.toDouble() ?? 0.0;
          }

          double sideVolume(Map r, List<Map<String, dynamic>> s) {
            if (s.isNotEmpty) return volumeOfSetMaps(s);
            // OI-538 4e-ii-a1 (B-pass B-F2): a side with no per-set entries is
            // valued by the one row rule (a restored row stores no volume_kg).
            return exlogRowVolume(r);
          }

          final existingMaxWeight = sideMaxWeight(existing, existingSets);
          final movedMaxWeight = sideMaxWeight(row, movedSets);
          final merged = Map<String, dynamic>.from(existing);
          // Only stamp `sets[]` when the merge actually carries per-set
          // detail — a both-sides-restore-shaped merge must not grow an
          // empty `sets[]` onto the surviving row.
          if (mergedSets.isNotEmpty) {
            merged['sets'] = mergedSets;
            // OI-389: the sheet leaves `sets_detail` on a row and the push
            // prefers it (sync_service _resolvePerSetList), so a stale copy
            // would push only the destination side's per-set rows. `sets`
            // already holds every set of both sides.
            merged.remove('sets_detail');
          }
          // OI-389: the km the readers show and the summary pushes must agree.
          // The reader takes the per-set sum when > 0, else the top level.
          double perSetKm(List<Map<String, dynamic>> l) => l.fold<double>(
              0.0,
              (a, e) =>
                  a + (((e['distance_km'] as num?)?.toDouble() ?? 0) > 0
                      ? (e['distance_km'] as num).toDouble()
                      : 0));
          final mergedKm = perSetKm(mergedSets);
          final km = mergedKm > 0
              ? roundKm(mergedKm)
              // No per-set km on either side: each side's own top level
              // (restore-shaped or F5), which the reader falls through to.
              : roundKm(WorkoutReadService.aggregateDistanceKm(existingMap) +
                  WorkoutReadService.aggregateDistanceKm(row));
          if (km > 0) {
            merged['distance_km'] = km;
          } else {
            merged.remove('distance_km');
          }
          merged['set_number'] =
              sideSetCount(existing, existingSets) +
                  sideSetCount(row, movedSets);
          merged['reps_completed'] =
              sideReps(existing, existingSets) + sideReps(row, movedSets);
          merged['weight_kg'] =
              movedMaxWeight > existingMaxWeight ? movedMaxWeight : existingMaxWeight;
          merged['volume_kg'] =
              sideVolume(existing, existingSets) + sideVolume(row, movedSets);
          merged['updated_at_ms'] = DateTime.now().millisecondsSinceEpoch;
          // Coach workout parity 1c (C1b): the merged row is a chat row when
          // EITHER side was. The OR is ASSIGNED (true, or the key removed),
          // so a marked moved row is not lost under an unmarked existing one.
          if (existing['coach_logged'] == true ||
              row['coach_logged'] == true ||
              existing['source'] == WriteSource.aiCoach.code ||
              row['source'] == WriteSource.aiCoach.code) {
            merged['coach_logged'] = true;
          } else {
            merged.remove('coach_logged');
          }
          // Keep the existing row's workout_log_id — its session owns the
          // destination day (the moved row's source id is stale here).
          await box.put(newKey, merged);
        } else {
          row['date'] = toDate;
          // Re-stamp the session id to the destination's canonical wlog key
          // so receipt scoping (workout_log_id == wlog_<date>) includes the
          // moved rows. Restore-shaped rows may not carry one — leave those.
          if (row['workout_log_id'] != null) {
            row['workout_log_id'] = wlogKey(toDateTime);
          }
          // OI-393: what the cloud holds for the new day is not known here.
          if (SyncFlags.exlogAddToCloudEnabled) row[kExlogCloudUnread] = true;
          // U3: a move is a write. The row's own timestamps (a restored
          // row's `created_at`) are older than the move, so stamp it; the
          // exlog push sends max(resolved, updated_at_ms) as `completed_at`.
          row['updated_at_ms'] = DateTime.now().millisecondsSinceEpoch;
          await box.put(newKey, row);
        }
        await box.delete(oldKey);
        // L1a-2 U4 (closes the exlog half of OI-218): the moved-out day's cloud
        // row is tombstoned -- queue the SOURCE day's key (count = the moved
        // row's local count, mirroring deleteLog) AFTER the Hive work so a
        // throwing put can never leave a queued cloud delete for a source row
        // that is still live locally. A timed delete queued for the TARGET day
        // stays (the time filter spares the moved row, whose updated_at_ms is
        // newer); a time-less one is cancelled. A queue failure must not stop
        // the move of the remaining rows.
        try {
          // OI-393: never pushed from the old day, so nothing to delete there.
          if (raw[kExlogCloudUnread] != true) {
            await PendingExlogDeletes.add(
              workoutLogId: SyncService.workoutLogIdForDate(fromDate),
              exerciseId: name,
              setNumber: resolveSummarySetCount(row),
            );
          }
          await PendingExlogDeletes.cancelFor(
            workoutLogId: SyncService.workoutLogIdForDate(toDate),
            exerciseName: name,
          );
        } catch (e, st) {
          debugPrint('[WorkoutWriteService.moveExerciseLogs] queue: $e');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'workout_write_service_move_exlog_queue'));
        }
        // Index maintenance (Finding 1) — the canonical read is INDEX-FIRST.
        await addToExlogIndex(box, toDate, newKey);
        await _removeFromExlogIndex(box, fromDate, oldKey);
      }
    } finally {
      _movingLogs.removeAll(moving); // another move may be under way
      _releaseLock('exlog_move_$fromDate', c);
    }
  }

  Future<WriteResult> regenerateWeek({
    required DateTime fromDate,
    required Map<String, dynamic> params,
    required WriteSource source,
    WidgetRef? ref,
  }) async {
    final workouts = (params['workouts'] as List?)?.cast<Map>() ?? const [];
    if (workouts.isEmpty) {
      return WriteResult.fail('params.workouts must be non-empty');
    }

    final dateStr = istDateStr(fromDate);
    final c = await _acquireLock('week_$dateStr');
    try {
      final box = HiveService.instance.workoutBox;

      for (var i = 0; i < workouts.length; i++) {
        final d = fromDate.add(Duration(days: i));
        final m = pgSafeRow(Map<String, dynamic>.from(workouts[i]));
        await box.put(scheduleKey(d), {
          ...m,
          'date': istDateStr(d),
          'source': source.code,
          'updated_at_ms': DateTime.now().millisecondsSinceEpoch,
        });
      }

      unawaited(SyncService.instance.syncWorkoutData());
      unawaited(SyncService.instance.pushSnapshot());

      if (ref != null && onInvalidate != null) {
        try {
          onInvalidate!(ref);
        } catch (e, st) {
          // audit-2026-05-11 H-42 — telemetry pair.
          debugPrint('[WorkoutWriteService.regenerateWeek] inv: $e\n$st');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'workout_write_service_regenerate_week_invalidation'));
        }
      }

      return WriteResult.ok('week_$dateStr');
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[WorkoutWriteService.regenerateWeek] $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'workout_write_service_regenerate_week'));
      return WriteResult.fail(e.toString());
    } finally {
      _releaseLock('week_$dateStr', c);
    }
  }

  Future<WriteResult> editLog({
    required String logKey,
    required Map<String, dynamic> updates,
    required WriteSource source,
    WidgetRef? ref,

    /// How many sets the log had when the caller read it. Another number now
    /// (sets of another device came in, OI-393; a log from the chat) refuses the
    /// edit: its list would delete them.
    int? setsWhenRead,
  }) async {
    final box = HiveService.instance.workoutBox;
    final existing = box.get(logKey);
    if (existing is! Map) {
      return WriteResult.fail('logKey not found: $logKey');
    }

    final m = existing.cast<String, dynamic>();
    final exerciseName = m['exercise_name'] as String?;
    final dateStr = m['date'] as String?;
    if (exerciseName == null || dateStr == null) {
      return WriteResult.fail('log missing exercise_name or date');
    }

    final lockKey = '$dateStr::${exerciseNameKey(exerciseName)}';
    final c = await _acquireLock(lockKey);
    try {
      // Read again under the lock: sets may have come in while it was awaited.
      final now = box.get(logKey);
      if (now is! Map) return WriteResult.fail('logKey not found: $logKey');
      final m = now.cast<String, dynamic>();
      if (setsWhenRead != null &&
          WorkoutReadService.aggregateSetCount(m) != setsWhenRead) {
        return WriteResult.invalid('sets_changed', 'sets changed since read');
      }
      // APK Test #12.1 — legacy field-name normalization for callers
      // that still write the pre-Test-#6 names. EditWorkoutLogSheet
      // writes `sets_completed` + `sets_detail` (legacy names); the
      // canonical readers (receipt, Train expanded view, AI snapshot)
      // prefer `set_number` + `sets`. Without this normalization, a
      // user who completed a workout with set_number=0 (no checked
      // sets) and then edited via the sheet to add weight+reps would
      // see `set_number=0, sets_completed=N` — readers report 0 sets.
      // Promote legacy fields to canonical names BEFORE merging so
      // the receipt and Train view see consistent data. Founder
      // observation 2026-05-06: "0 sets · 26 reps · 85 kg".
      final normalizedUpdates = pgSafeRow(Map<String, dynamic>.from(updates));
      if (normalizedUpdates.containsKey('sets_completed') &&
          !normalizedUpdates.containsKey('set_number')) {
        normalizedUpdates['set_number'] = normalizedUpdates['sets_completed'];
      }
      if (normalizedUpdates.containsKey('sets_detail') &&
          !normalizedUpdates.containsKey('sets')) {
        // sets_detail uses `duration_seconds`; sets[] uses `duration_sec`.
        // Translate field-by-field so ExerciseSet.fromMap works.
        final raw = normalizedUpdates['sets_detail'];
        if (raw is List) {
          normalizedUpdates['sets'] = raw.map((entry) {
            if (entry is! Map) return <String, dynamic>{};
            final m = Map<String, dynamic>.from(entry);
            if (m.containsKey('duration_seconds') &&
                !m.containsKey('duration_sec')) {
              m['duration_sec'] = m['duration_seconds'];
            }
            return m;
          }).toList();
        }
      }

      // OI-389 / OI-382: bounds, AFTER the sets_detail → sets translation so
      // a value arriving through sets_detail is checked too, and on RAW map
      // values so a negative km is refused rather than canonicalised away.
      // Per set only: the sheet always sends top-level TOTALS alongside its
      // per-set list, and 2 × 210 min must save. A legacy top-level-only
      // update is bounded at the per-set limit × the row's set count.
      final updatedSetsRaw = normalizedUpdates['sets'];
      if (updatedSetsRaw is List) {
        for (final e in updatedSetsRaw.whereType<Map>()) {
          final bound = setBoundViolation(
            ((e['duration_sec'] ?? e['duration_seconds']) as num?)?.toInt(),
            (e['distance_km'] as num?)?.toDouble(),
          );
          if (bound != null) return bound;
        }
      } else {
        final setCount = WorkoutReadService.aggregateSetCount(
            <String, dynamic>{...m, ...normalizedUpdates});
        final n = setCount < 1 ? 1 : setCount;
        final dur = (normalizedUpdates['duration_seconds'] as num?)?.toInt();
        final km = (normalizedUpdates['distance_km'] as num?)?.toDouble();
        if (dur != null && (dur < 0 || dur > kMaxSetDurationSec * n)) {
          return WriteResult.invalid('duration_out_of_range',
              'duration_seconds must be 0..${kMaxSetDurationSec * n}');
        }
        if (km != null && (km < 0 || km > kMaxSetDistanceKm * n)) {
          return WriteResult.invalid('distance_out_of_range',
              'distance_km must be 0..${kMaxSetDistanceKm * n}');
        }
      }

      // Apply updates
      final updated = <String, dynamic>{...m, ...normalizedUpdates};

      // If sets[] was updated, recompute aggregates
      if (normalizedUpdates.containsKey('sets')) {
        final newSets = (normalizedUpdates['sets'] as List).cast<Map>().map((e) {
          return ExerciseSet.fromMap(e);
        }).toList();
        // OI-389: `distance_km` = the per-set sum when the edited sets, or
        // the sets before the edit, carry any km (removed at 0, so clearing
        // every km clears the total). Otherwise the top-level value is left
        // as it is: a row whose sets lack km beside a top-level total (the
        // OI-50 F5 shape) keeps it through an unrelated edit.
        final priorCarriedKm = WorkoutReadService.perSetList(m).any(
            (e) => ((e['distance_km'] as num?)?.toDouble() ?? 0) > 0);
        final editedCarriesKm = newSets.any((s) => s.distanceKm != null);
        if (priorCarriedKm || editedCarriesKm) {
          final sumKm = roundKm(newSets.fold<double>(
              0.0, (a, s) => a + (s.distanceKm ?? 0)));
          if (sumKm > 0) {
            updated['distance_km'] = sumKm;
          } else {
            updated.remove('distance_km');
          }
        }
        updated['sets'] = newSets.map((s) => s.toMap()).toList();
        updated['set_number'] = newSets.length;
        updated['reps_completed'] =
            newSets.fold<int>(0, (a, s) => a + s.reps);
        updated['weight_kg'] = newSets.fold<double>(
            0, (a, s) => s.weightKg > a ? s.weightKg : a);
        updated['volume_kg'] =
            volumeOfSetMaps(newSets.map((s) => s.toMap()));
      }

      updated['source'] = source.code;
      updated['updated_at_ms'] = DateTime.now().millisecondsSinceEpoch;

      // Write the updated entry. No PR rescan (OI-538 4e-i-b3-ii-b): every
      // reader computes PRs with the app's PR rule over the rows.
      await box.put(logKey, updated);

      unawaited(SyncService.instance.syncWorkoutData());
      unawaited(SyncService.instance.pushSnapshot());

      if (ref != null && onInvalidate != null) {
        try {
          onInvalidate!(ref);
        } catch (e, st) {
          // audit-2026-05-11 H-42 — telemetry pair.
          debugPrint('[WorkoutWriteService.editLog] inv: $e\n$st');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'workout_write_service_edit_log_invalidation'));
        }
      }

      return WriteResult.ok(logKey,
          setCount: WorkoutReadService.aggregateSetCount(updated));
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[WorkoutWriteService.editLog] $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'workout_write_service_edit_log'));
      return WriteResult.fail(e.toString());
    } finally {
      _releaseLock(lockKey, c);
    }
  }

  Future<WriteResult> deleteLog({
    required String logKey,
    bool allowUndo = true,
    required WriteSource source,
    WidgetRef? ref,
  }) async {
    final box = HiveService.instance.workoutBox;
    final existing = box.get(logKey);
    if (existing is! Map) {
      return WriteResult.fail('logKey not found: $logKey');
    }
    final m = existing.cast<String, dynamic>();
    final exerciseName = m['exercise_name'] as String?;
    final dateStr = m['date'] as String?;
    if (exerciseName == null || dateStr == null) {
      return WriteResult.fail('log missing exercise_name or date');
    }

    final lockKey = '$dateStr::${exerciseNameKey(exerciseName)}';
    final c = await _acquireLock(lockKey);
    try {
      // Stash for undo (1-hour TTL)
      if (allowUndo) {
        await box.put('undo_$logKey', {
          'data': jsonEncode(m),
          'expires_at_ms': DateTime.now()
              .add(const Duration(hours: 1))
              .millisecondsSinceEpoch,
        });
      }

      // OI-246 — queue the cloud tombstone BEFORE deleting locally, using
      // the exact natural key (workout_log_id, exercise_id, set_number) the
      // last push computed for this row, so `_drainPendingExlogDeletes`
      // targets the SAME `workout_log_exercises` row via
      // `uniq_wle_user_wlog_ex_set`. Local Hive delete alone never reached
      // the cloud row — restore then resurrected it (writer:
      // deleteLog/reader: SyncService._restoreExerciseLogs).
      // OI-393: a log still marked was never pushed. What the cloud holds for the
      // day is another device's, which this delete is not about.
      final stands = box.get(logKey);
      if (stands is! Map || stands[kExlogCloudUnread] != true) {
        await PendingExlogDeletes.add(
          workoutLogId: SyncService.workoutLogIdForDate(dateStr),
          exerciseId: exerciseName, // stable identity, mirrors sync_workout.dart:224
          setNumber: resolveSummarySetCount(m),
        );
      }

      await box.delete(logKey);

      // Drop from exercise_log_index_<date>
      final indexKey = 'exercise_log_index_$dateStr';
      final idx = (box.get(indexKey) as List?)?.cast<String>().toList() ?? [];
      idx.remove(logKey);
      if (idx.isEmpty) {
        await box.delete(indexKey);
      } else {
        await box.put(indexKey, idx);
      }

      unawaited(SyncService.instance.syncWorkoutData());
      unawaited(SyncService.instance.pushSnapshot());

      if (ref != null && onInvalidate != null) {
        try {
          onInvalidate!(ref);
        } catch (e, st) {
          // audit-2026-05-11 H-42 — telemetry pair.
          debugPrint('[WorkoutWriteService.deleteLog] inv: $e\n$st');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'workout_write_service_delete_log_invalidation'));
        }
      }

      return WriteResult.ok(logKey);
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[WorkoutWriteService.deleteLog] $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'workout_write_service_delete_log'));
      return WriteResult.fail(e.toString());
    } finally {
      _releaseLock(lockKey, c);
    }
  }

  // ─────────────────────────────────────────────────────────────
  //  Template + custom-exercise writers (audit 2026-05-20 / A3)
  // ─────────────────────────────────────────────────────────────
  //
  // Previously written directly via `hive.workoutBox.put(id, ...)` or
  // `customBox.put(key, ...)` from train_provider.dart + workout_repository
  // .dart. Each direct put bypassed canonical sync-fanout + telemetry-pair
  // discipline. Recurring writer/reader drift class — see
  // `feedback_writer_reader_field_drift_recurring.md`.

  /// OI-252 (stable ID rework) — the ONE way to mint a new template's
  /// identity. Every create path (manual builder, the notifier's own
  /// fallback, the AI coach's `createCustomTemplate`) calls this instead of
  /// stamping a `tmpl_<ms>` key directly — the legacy timestamp-key shape
  /// is what made a template's identity ambiguous between devices in the
  /// first place. See `lib/core/services/template_identity.dart` and
  /// `docs/superpowers/plans/2026-09-26-template-stable-identity.md`.
  String newTemplateKey() => templateKeyFor(const Uuid().v4());

  /// Upsert a workout template at workoutBox key `<templateId>`.
  /// Stamps `updated_at` IST timestamp; triggers sync fan-out.
  Future<WriteResult> upsertTemplate({
    required String templateId,
    required Map<String, dynamic> template,
    required WriteSource source,
    WidgetRef? ref,
  }) async {
    final c = await _acquireLock('template::$templateId');
    try {
      // Test seam (the `debugUpsertScheduledResultForTests` pattern): a forced
      // result, returned before anything is written. Null in production.
      final forced = debugUpsertTemplateResultForTests?.call(templateId, source);
      if (forced != null) return forced;

      final box = HiveService.instance.workoutBox;
      final stamped = <String, dynamic>{
        ...pgSafeRow(template),
        'id': templateId,
        'type': 'template',
        'source': source.code,
        'updated_at': DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30)).toIso8601String(),
      };
      // Preserve created_at on update; only stamp on insert.
      if (!stamped.containsKey('created_at')) {
        stamped['created_at'] = stamped['updated_at'];
      }
      await box.put(templateId, stamped);

      // C-11 (audit-2026-05-11) — template is part of workout-domain fan-out.
      unawaited(SyncService.instance.syncWorkoutData());
      unawaited(SyncService.instance.pushSnapshot());

      if (ref != null && onInvalidate != null) {
        try {
          onInvalidate!(ref);
        } catch (e, st) {
          debugPrint('[WorkoutWriteService.upsertTemplate] inv: $e\n$st');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'workout_write_service_upsert_template_invalidation'));
        }
      }
      return WriteResult.ok(templateId);
    } catch (e, st) {
      debugPrint('[WorkoutWriteService.upsertTemplate] $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'workout_write_service_upsert_template'));
      return WriteResult.fail(e.toString());
    } finally {
      _releaseLock('template::$templateId', c);
    }
  }

  /// Test seam: when set, [upsertTemplate] calls it inside the per-template
  /// lock; a non-null return is returned as the write's result and nothing is
  /// written. It lets a test make ONE write of a multi-template create fail.
  /// Null in production.
  @visibleForTesting
  static WriteResult? Function(String templateId, WriteSource source)?
      debugUpsertTemplateResultForTests;

  /// OI-252 (stable ID rework) — the ONE writer for a template delete.
  /// Local Hive delete + queue a cloud tombstone (drained on the next
  /// template push, which UPSERTs it so the delete wins regardless of a
  /// racing creating push — see `SyncService._drainPendingTemplateDeletes`).
  ///
  /// Does NOT clean up the template's scheduled days — callers must call
  /// `WorkoutScheduleService.cleanSyncTemplateSchedule(templateId)`
  /// themselves BEFORE this, same as before this rework (this service
  /// intentionally does not depend on `TemplateService`/
  /// `WorkoutScheduleService`, which both depend on IT — importing either
  /// here would be circular).
  Future<WriteResult> deleteTemplate(String templateId) async {
    final c = await _acquireLock('template::$templateId');
    try {
      final box = HiveService.instance.workoutBox;
      final raw = box.get(templateId);
      final name = (raw is Map ? raw['name'] as String? : null) ?? '';
      await box.delete(templateId);

      // `cloudIdFromKey` is null for a template still on a legacy
      // (pre-migration) key -- `PendingTemplateDeletes` accepts a null
      // id for exactly that case; the drain resolves it by name (see
      // that class's doc for why the resolution can't happen here).
      await PendingTemplateDeletes.add(
        id: cloudIdFromKey(templateId),
        name: name,
      );

      unawaited(SyncService.instance.syncWorkoutData());
      unawaited(SyncService.instance.pushSnapshot());
      return WriteResult.ok(templateId);
    } catch (e, st) {
      debugPrint('[WorkoutWriteService.deleteTemplate] $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'workout_write_service_delete_template'));
      return WriteResult.fail(e.toString());
    } finally {
      _releaseLock('template::$templateId', c);
    }
  }

  /// Upsert a user-created custom exercise at customBox key.
  /// Triggers `syncCustomItemsNow` + snapshot push.
  ///
  /// [mustExist] (the sheet's EDIT passes true): no row at [key] (read inside
  /// the lock) is `fail('not_found')` with no put and no cancel, so an edit
  /// that waited behind a delete cannot write the exercise back.
  Future<WriteResult> upsertCustomExercise({
    required String key,
    required Map<String, dynamic> exercise,
    required WriteSource source,
    WidgetRef? ref,
    bool mustExist = false,
  }) {
    return _withCustomExerciseLock<WriteResult>(() async {
    try {
      final customBox = HiveService.instance.customBox;
      if (mustExist && customBox.get(key) is! Map) {
        return WriteResult.fail('not_found');
      }
      // 2.3 (b) stored-flag rule: `approved_for_library` is server-owned. When
      // a row already exists at [key], the put carries the STORED row's value
      // (or no key when the stored row has none), whatever the caller's map
      // says: the sheet's payload is a snapshot from when it opened and would
      // write a stale `false` over a flag the restore adopted meanwhile. A
      // create (no row) is unchanged. Switch engaged: the caller's value.
      final storedRow = customBox.get(key);
      if (SyncFlags.customExerciseApprovedSyncEnabled && storedRow is Map) {
        exercise = Map<String, dynamic>.from(exercise);
        if (storedRow.containsKey('approved_for_library')) {
          exercise['approved_for_library'] = storedRow['approved_for_library'];
        } else {
          exercise.remove('approved_for_library');
        }
      }
      final writtenId = exercise['id'];
      if (SyncFlags.customExerciseDeleteEnabled && isUuidShape(writtenId)) {
        // The exercise is written again: a queued DELETE of its id and a
        // "drained in this run" mark must not survive it. A throw fails the
        // write (the catch below) BEFORE the put.
        await PendingCustomExerciseDeletes.cancelFor(writtenId as String);
        PendingCustomExerciseDeletes.drained.remove(writtenId);
      }
      final stamped = <String, dynamic>{
        ...pgSafeRow(exercise),
        'source': source.code,
        'updated_at': DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30)).toIso8601String(),
      };
      if (!stamped.containsKey('created_at')) {
        stamped['created_at'] = stamped['updated_at'];
      }
      await customBox.put(key, stamped);

      unawaited(SyncService.instance.syncCustomItemsNow());
      unawaited(SyncService.instance.pushSnapshot());

      if (ref != null && onInvalidate != null) {
        try {
          onInvalidate!(ref);
        } catch (e, st) {
          debugPrint('[WorkoutWriteService.upsertCustomExercise] inv: $e\n$st');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'workout_write_service_upsert_custom_exercise_invalidation'));
        }
      }
      return WriteResult.ok(key);
    } catch (e, st) {
      debugPrint('[WorkoutWriteService.upsertCustomExercise] $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'workout_write_service_upsert_custom_exercise'));
      return WriteResult.fail(e.toString());
    }
    });
  }

  // ── Custom exercise delete (plan docs/plans/custom-exercise-delete.md) ──

  /// ONE lock for every custom-exercise write (a per-key lock cannot order a
  /// delete, which acts on every key of an id, against an upsert of another
  /// key holding the same id). The food promise-tail shape.
  Future<void> _customExerciseTail = Future<void>.value();

  Future<T> _withCustomExerciseLock<T>(Future<T> Function() body) {
    final prev = _customExerciseTail;
    final done = Completer<void>();
    _customExerciseTail = done.future;
    return prev.then((_) => body()).whenComplete(done.complete);
  }

  /// The refusal sentence of an approved exercise (the sheet shows its own copy).
  static const String kCustomExerciseLockedMessage =
      'Approved for the community. It cannot be deleted.';

  /// Test seam: awaited between the queue step and the key removal of
  /// [deleteCustomExercise], while the writer still holds the lock.
  @visibleForTesting
  static Future<void> Function()? debugAfterCustomExerciseDeleteQueuedForTests;

  /// Test seam: called with a key INSIDE the removal's try, before its delete;
  /// a throw takes the failed-removal branch.
  @visibleForTesting
  static void Function(String key)? debugRemoveCustomExerciseKeyForTests;

  /// Deletes a custom exercise (plan `docs/plans/custom-exercise-delete.md`
  /// 2.4): every `custom_exercise_*` key showing the same id goes and, when a
  /// row has a STORED cloud uuid, the delete is QUEUED FIRST
  /// (`PendingCustomExerciseDeletes`). No cascade: templates, planned days and
  /// logs are not touched. An approved exercise is refused (`exercise_locked`).
  Future<WriteResult> deleteCustomExercise(String hiveKey) async {
    if (!SyncFlags.customExerciseDeleteEnabled) {
      return WriteResult.fail('custom_exercise_delete_disabled');
    }
    final result = await _withCustomExerciseLock<WriteResult>(() async {
      try {
        return await _deleteCustomExerciseLocked(hiveKey);
      } catch (e, st) {
        debugPrint('[WorkoutWriteService.deleteCustomExercise] $e\n$st');
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'workout_write_service_delete_custom_exercise'));
        return WriteResult.fail(e.toString());
      }
    });
    if (result.success) {
      unawaited(SyncService.instance.syncCustomItemsNow());
      unawaited(SyncService.instance.pushSnapshot());
    }
    return result;
  }

  Future<WriteResult> _deleteCustomExerciseLocked(String hiveKey) async {
    final box = HiveService.instance.customBox;
    final row = box.get(hiveKey);
    if (row is! Map) return WriteResult.fail('not_found');
    final id = shownCustomExerciseId(hiveKey, row);
    final keys = <String>[];
    String? cloudId;
    var name = '';
    var locked = false;
    for (final k in box.keys) {
      if (k is! String || !k.startsWith(kCustomExerciseKeyPrefix)) continue;
      final raw = box.get(k);
      if (raw is! Map) continue;
      if (shownCustomExerciseId(k, raw) != id) continue;
      keys.add(k);
      if (customExerciseLocked(raw)) locked = true;
      cloudId ??= storedUuidOf(raw);
      final n = raw['name'];
      if (name.isEmpty && n is String) name = n.trim();
    }
    // A row at a key WITHOUT the prefix (found only by `type == 'exercise'`)
    // is not collected: nothing to remove, and "ok" would be a lie.
    if (keys.isEmpty) return WriteResult.fail('not_found');
    if (locked) {
      return WriteResult.invalid('exercise_locked', kCustomExerciseLockedMessage);
    }

    // Queue FIRST, the time read inside the lock after the keys were collected.
    if (cloudId != null) {
      await PendingCustomExerciseDeletes.add(
        id: cloudId,
        name: name,
        deletedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
    }
    await debugAfterCustomExerciseDeleteQueuedForTests?.call();

    try {
      for (final k in keys) {
        debugRemoveCustomExerciseKeyForTests?.call(k);
        await box.delete(k);
      }
    } catch (e, st) {
      // The sheet will say it failed and the exercise must still be there at
      // the next pass: cancel the entry BY ID, or settle would call the
      // surviving keys a remainder.
      if (cloudId != null) {
        try {
          await PendingCustomExerciseDeletes.cancelFor(cloudId);
        } catch (e2, st2) {
          unawaited(ErrorTelemetry.recordNonFatal(e2, st2,
              reason: 'workout_write_service_custom_exercise_delete_cancel'));
        }
      }
      debugPrint('[WorkoutWriteService.deleteCustomExercise] removal: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'workout_write_service_delete_custom_exercise_remove'));
      return WriteResult.fail(e.toString());
    }
    return WriteResult.ok(hiveKey);
  }

  /// What the drain does with a queued delete after
  /// [settleQueuedCustomExerciseDelete]: `skip` (nothing to send now),
  /// `recreated` (the user made the exercise again; entry cancelled), `ready`
  /// (no local key holds the id).
  static const String kCustomExerciseSettleSkip = 'skip';
  static const String kCustomExerciseSettleRecreated = 'recreated';
  static const String kCustomExerciseSettleReady = 'ready';

  /// The drain's view of one queued delete, decided UNDER the writer's lock.
  /// Each local key showing the id is classified BY THE KEY, no clock: a
  /// writer-minted `custom_exercise_<digits>` (whole suffix an int) with digits
  /// `>=` the entry's `deleted_at_ms` is a RE-CREATE (entry cancelled); every
  /// other key (a restored `custom_exercise_<uuid>`, a smaller ms) is the
  /// remainder of THIS delete and is removed. Total: never throws.
  Future<String> settleQueuedCustomExerciseDelete(String id) =>
      _withCustomExerciseLock<String>(() async {
        try {
          final entry = PendingCustomExerciseDeletes.read()
              .where((e) => e['id'] == id)
              .toList();
          if (entry.isEmpty) return kCustomExerciseSettleSkip;
          final deletedAtMs = entry.first['deleted_at_ms'] as int;
          final box = HiveService.instance.customBox;
          final remainder = <String>[];
          for (final k in box.keys) {
            if (k is! String || !k.startsWith(kCustomExerciseKeyPrefix)) {
              continue;
            }
            final raw = box.get(k);
            if (raw is! Map) continue;
            if (shownCustomExerciseId(k, raw) != id) continue;
            final ms =
                int.tryParse(k.substring(kCustomExerciseKeyPrefix.length));
            if (ms != null && ms >= deletedAtMs) {
              await PendingCustomExerciseDeletes.cancelFor(id);
              return kCustomExerciseSettleRecreated;
            }
            remainder.add(k);
          }
          for (final k in remainder) {
            await box.delete(k);
          }
          return kCustomExerciseSettleReady;
        } catch (e, st) {
          debugPrint(
              '[WorkoutWriteService.settleQueuedCustomExerciseDelete] $e');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'workout_write_service_settle_custom_exercise_delete'));
          return kCustomExerciseSettleSkip;
        }
      });

  /// Plan `docs/plans/custom-exercise-delete.md` 2.6 (the exercise twin of
  /// `NutritionWriteService.adoptCloudApprovedFoods`): the restore tells the
  /// device what the cloud holds for `approved_for_library`, so an exercise the
  /// community approved is locked on every device. [cloudApproved] maps an
  /// exercise id to the cloud row's flag (a row whose cloud map lacks the key
  /// is never passed). Under the writer's lock, keys re-read INSIDE it; ONLY
  /// `approved_for_library` changes, on every key showing a flagged id, in both
  /// directions: no `updated_at`, no content, no sync fire. Skips a queued or
  /// drained delete id (delete switch live), a foreign owner (checked inside
  /// the lock: the call can run late) and, with the approved-sync switch
  /// engaged, everything. Total: never throws. Never call it from the drain or
  /// settle.
  Future<void> adoptCloudApprovedExercises(
      String userId, Map<String, bool> cloudApproved) {
    if (cloudApproved.isEmpty) return Future<void>.value();
    return _withCustomExerciseLock<void>(() async {
      try {
        if (!SyncFlags.customExerciseApprovedSyncEnabled) return;
        if (SyncService.instance.ownerChangedSince(userId)) return;
        if (HiveUserSession.currentOwnerFullId != userId) return;
        final queued = SyncFlags.customExerciseDeleteEnabled
            ? PendingCustomExerciseDeletes.read()
                .map((e) => e['id'] as String)
                .toSet()
            : const <String>{};
        final box = HiveService.instance.customBox;
        final changes = <String, Map<String, dynamic>>{};
        for (final k in box.keys) {
          if (k is! String || !k.startsWith(kCustomExerciseKeyPrefix)) continue;
          final raw = box.get(k);
          if (raw is! Map) continue;
          final id = shownCustomExerciseId(k, raw);
          final cloud = cloudApproved[id];
          if (cloud == null) continue;
          if (SyncFlags.customExerciseDeleteEnabled &&
              (queued.contains(id) ||
                  PendingCustomExerciseDeletes.drained.contains(id))) {
            continue;
          }
          if ((raw['approved_for_library'] == true) == cloud) continue;
          changes[k] = {
            ...Map<String, dynamic>.from(raw),
            'approved_for_library': cloud,
          };
        }
        for (final e in changes.entries) {
          await box.put(e.key, e.value);
        }
      } catch (e, st) {
        debugPrint('[WorkoutWriteService.adoptCloudApprovedExercises] $e');
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'workout_write_service_adopt_cloud_approved_exercise'));
      }
    });
  }

  // ─────────────────────────────────────────────────────────────
  //  Helpers (used by methods implemented in later tasks)
  // ─────────────────────────────────────────────────────────────

  /// IST-derived YYYY-MM-DD string. Public for callers that already
  /// have an IST-aware DateTime and need the same hashing rule.
  static String istDateStr(DateTime dt) {
    // Convert to IST regardless of input zone.
    final ist = dt.toUtc().add(const Duration(hours: 5, minutes: 30));
    final y = ist.year.toString().padLeft(4, '0');
    final m = ist.month.toString().padLeft(2, '0');
    final d = ist.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Namespace + UUID generator for the deterministic exlog key tag.
  /// Shared cross-device — must NEVER change without a migration.
  static const _exlogUuidGen = Uuid();
  static const _exlogNamespace = '6ba7b810-9dad-11d1-80b4-00c04fd430c8';

  /// Deterministic Hive key for an exercise log.
  ///
  /// H-16 (audit-2026-05-11) — was `exerciseName.hashCode` which is
  /// not stable across Dart VM versions / isolates / platforms.
  /// Restore on a different device could produce a different `_<h>`
  /// suffix → duplicate logical entries in Hive. Switched to UUID
  /// v5 (stable cross-platform); take the first 8 hex chars to
  /// match the previous shape.
  ///
  /// The key of the stored text ([pgSafeText], OI-751): for a name with nothing
  /// to take out, the key it always had.
  /// The sets of the exercise-log row [key] as stored, those whose time is in
  /// [times], and the row's logging type. Empty when the row is unreadable.
  static ({List<ExerciseSet> sets, String? loggingType}) storedSetsOf(
    String key, {
    required Set<int?> times,
  }) {
    try {
      final row = HiveService.instance.workoutBox.get(key);
      if (row is! Map) return (sets: const [], loggingType: null);
      return (
        sets: [
          for (final m in (row['sets'] as List? ?? const []).whereType<Map>())
            if (times.contains((m['logged_at_ms'] as num?)?.toInt()))
              ExerciseSet.fromMap(m),
        ],
        loggingType: row['logging_type'] as String?,
      );
    } catch (_) {
      return (sets: const [], loggingType: null);
    }
  }

  static String exlogKey(DateTime date, String exerciseName) {
    final d = istDateStr(date);
    final h = _exlogUuidGen
        .v5(_exlogNamespace, pgSafeText(exerciseName).toLowerCase().trim())
        .replaceAll('-', '')
        .substring(0, 8);
    return 'exlog_${d}_$h';
  }

  /// Deterministic Hive key for a workout-level summary.
  static String wlogKey(DateTime date) => 'wlog_${istDateStr(date)}';

  /// Pure natural-key set-count resolver, mirroring
  /// `SyncService._resolvePerSetList` + the `summarySetCount` fallback chain
  /// `_syncExerciseLogs` uses to compute the cloud
  /// `workout_log_exercises.set_number` column -- part of the
  /// `(user_id, workout_log_id, exercise_id, set_number)` natural key
  /// (`uniq_wle_user_wlog_ex_set`, migration 082). `deleteLog`'s OI-246
  /// tombstone queue calls this so the natural key it targets is
  /// BYTE-IDENTICAL to what the push last computed for this row — never
  /// re-derive the count independently, the recurring writer/reader-drift
  /// bug class this repo tracks.
  static int resolveSummarySetCount(Map<String, dynamic> log) {
    final detail = log['sets_detail'];
    if (detail is List) {
      final n = detail.whereType<Map>().length;
      if (n > 0) return n;
    }
    final sets = log['sets'];
    if (sets is List) {
      final n = sets.whereType<Map>().length;
      if (n > 0) return n;
    }
    return (log['sets_completed'] as num?)?.toInt() ??
        (log['set_number'] as num?)?.toInt() ??
        1;
  }

  /// Deterministic Hive key for a schedule entry.
  static String scheduleKey(DateTime date) =>
      'schedule_${istDateStr(date)}';

  /// Acquire mutex for the given key. Returns the completer the
  /// caller MUST `complete()` in a finally block.
  Future<Completer<void>> _acquireLock(String key) async {
    while (_locks.containsKey(key)) {
      await _locks[key]!.future;
    }
    final c = Completer<void>();
    _locks[key] = c;
    return c;
  }

  void _releaseLock(String key, Completer<void> c) {
    _locks.remove(key);
    if (!c.isCompleted) c.complete();
  }
}
