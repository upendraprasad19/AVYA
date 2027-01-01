// lib/core/services/swap_service.dart
//
// Tech-debt audit 2026-05-20 / A2 (final closure batch B5 D13-D17).
//
// Owns swap-related schedule mutations:
//   - swapDays: the ONE day-swap engine for Train drag / ⇅, Home and the
//     coach (spec 2026-09-26-day-swapper-design §5; rules in day_swap/)
//   - weekStates / preview: what the picker and the confirm sheet show
//   - swapExerciseInDay (single-exercise swap with library lookup)
//   - shortenDay (trim accessory work to a target duration)
//
// closes-diagnose: 2026-05-22-a2-workout-schedule-4way-split-<6char>

// ignore_for_file: deprecated_member_use_from_same_package

import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'auto_appended_custom.dart' show isLibraryRow;
import 'common_exercise_names.dart'
    show
        closestExerciseNames,
        didYouMean,
        libraryNameForCommon,
        singularExerciseKey;
import 'day_swap/day_swap_allowance.dart';
import 'day_swap/day_swap_copy.dart';
import 'day_swap/day_swap_result.dart';
import 'day_swap/day_swap_rules.dart';
import 'day_swap/missed_day_rescue_flag.dart';
import 'error_telemetry.dart';
import 'hive_service.dart';
import 'singleton_lifecycle_registry.dart';
import 'sick_days/sick_days_rules.dart';
import 'streak_progress_service.dart';
import 'sync_service.dart';
import 'template_service.dart' show LoggingTypeResolver;
import 'unfinished_workout_store.dart';
import 'workout_read_service.dart';
import 'workout_write_service.dart';
import 'write_result.dart';
import '../utils/exercise_name_identity.dart';
import '../utils/ist_date.dart';
import '../../shared/repositories/plan_engine/finisher_safety.dart';
import '../../shared/repositories/plan_engine/finisher_show_context.dart';
import '../../shared/repositories/plan_engine/warmup_cooldown.dart';
import '../../shared/repositories/plan_engine/session_budget.dart' show SessionBudget;
import '../../shared/repositories/plan_engine/session_estimate.dart' show budgetedDaySeconds, fallbackExerciseListSeconds;
import '../../shared/repositories/plan_engine/training_history_analyzer.dart';
import '../../features/train/repositories/workout_repository.dart';
import '../../shared/repositories/exercise_repository.dart';

/// Result returned by [SwapService.swapExerciseInDay].
class SwapExerciseResult {
  final String date;
  final String fromExerciseId;
  final String fromExerciseName;
  final String toExerciseId;
  final String toExerciseName;
  final int positionInWorkout;

  const SwapExerciseResult({
    required this.date,
    required this.fromExerciseId,
    required this.fromExerciseName,
    required this.toExerciseId,
    required this.toExerciseName,
    required this.positionInWorkout,
  });
}

/// Typed failure modes for [SwapService.swapExerciseInDay].
class SwapExerciseException implements Exception {
  final String code;
  final String message;
  const SwapExerciseException(this.code, this.message);
  @override
  String toString() => 'SwapExerciseException($code): $message';
}

/// Result returned by [SwapService.shortenDay].
class ShortenDayResult {
  final String date;
  final int originalExerciseCount;
  final int trimmedExerciseCount;
  final int estimatedOriginalMinutes;
  final int estimatedTrimmedMinutes;
  final List<String> droppedExerciseNames;

  /// Unit 3C (OI-396, d79): the day's SHOWN cardio finisher was removed to fit the target (it goes first, before
  /// any exercise).
  final bool finisherDropped;

  const ShortenDayResult({
    required this.date,
    required this.originalExerciseCount,
    required this.trimmedExerciseCount,
    required this.estimatedOriginalMinutes,
    required this.estimatedTrimmedMinutes,
    required this.droppedExerciseNames,
    this.finisherDropped = false,
  });
}

/// Typed failure modes for [SwapService.shortenDay].
class ShortenDayException implements Exception {
  final String code;
  final String message;

  /// With `target_too_low`: the minutes the day cannot go under.
  final int? minutes;
  const ShortenDayException(this.code, this.message, {this.minutes});
  @override
  String toString() => 'ShortenDayException($code): $message';
}

/// Swap portion of the former WorkoutScheduleService.
class SwapService {
  SwapService._() {
    _registerLifecycle();
  }
  static final SwapService _instance = SwapService._();

  /// Prefer `ref.read(swapServiceProvider)`.
  @Deprecated(
      'Use ref.read(swapServiceProvider) — singleton path will be removed after full migration')
  static SwapService get instance => _instance;

  final HiveService _hive = HiveService.instance;

  /// The user's own custom exercise with this id, Hive key or name, or null.
  /// The swap write resolves its target through it, and InjurySwapPlanner judges
  /// its candidates on the same row. A row stored with no `id` value (the first
  /// create sheet, and cloud restores) is returned with its key as the id, which
  /// is the id the pickers hand over (`getCustomExercises`).
  static Map<String, dynamic>? ownCustomRow(HiveService hive, String idOrName) {
    for (final key in hive.customBox.keys) {
      if (key is! String || !key.startsWith('custom_exercise_')) continue;
      final candidate = hive.customBox.get(key);
      if (candidate is! Map) continue;
      final row = Map<String, dynamic>.from(candidate);
      final id = (row['id'] as String?) ?? '';
      final name = (row['name'] as String?) ?? '';
      if (id == idOrName || key == idOrName || name == idOrName) {
        if (id.isEmpty) row['id'] = key;
        return row;
      }
    }
    return null;
  }

  /// Whether the planned [aReps] of type [a] mean the same for [bReps] of type
  /// [b] (OI-762): both counted in reps, in minutes of a run, in seconds of a
  /// hold, in minutes of a longer effort (three-minute rounds are no plank), in
  /// metres, or in km. A null type is a weight row, as everywhere.
  static bool sameMeasure(String? a, Object? aReps, String? b, Object? bReps) =>
      _measure(a, aReps) == _measure(b, bReps);

  static String _measure(String? type, Object? reps) => switch (type) {
        'cardio' => 'minutes',
        'distance' => _inKm.hasMatch('$reps') ? 'km' : 'metres',
        'timed' => SessionBudget.timedItemSeconds({'reps': '$reps'}) >
                _longestHoldSeconds
            ? 'rounds'
            : 'seconds',
        _ => 'reps',
      };

  /// No hold of the library is longer; its efforts of minutes are three and up.
  static const int _longestHoldSeconds = 120;

  /// Whether an exercise of [type] with [reps] is a run, which is one set:
  /// minutes, or a distance in km (a walk of 2 km; not a carry of 40 m).
  static bool isRun(String? type, Object? reps) =>
      type == 'cardio' || type == 'distance' && _inKm.hasMatch('$reps');

  static final RegExp _inKm = RegExp(r'\d\s*km\b', caseSensitive: false);

  /// The numbers of [row], an exercise of [type], in a slot of [slotSets] sets
  /// of [slotReps] of a [slotType] counted in something else (45 seconds
  /// of a plank are not 45 push-ups). Reps and rest are the exercise's own; the
  /// sets stay the plan's (a week or a day that asks for fewer still does), but
  /// a run is one ([isRun]), as is a timed exercise the library plans as one set
  /// without rest (five minutes of jogging on the spot), and the one of either is
  /// no plan for a press. A hold is a bare number of seconds, as Train's card
  /// reads it.
  static ({int sets, String reps, int restSeconds}) ownPrescription(
      Map<dynamic, dynamic> exercise, String type,
      {required String? slotType,
      required Object? slotSets,
      required Object? slotReps}) {
    int? whole(Object? v, {int min = 1}) =>
        v is num && v.isFinite && v >= min ? v.toInt() : null;
    final text = '${exercise['default_reps'] ?? ''}'.trim();
    final seconds = whole(exercise['default_duration_secs']) ??
        whole(exercise['default_duration_seconds']);
    final planned = whole(int.tryParse('$slotSets'));
    final ownSets = whole(exercise['default_sets']);
    final rest = whole(exercise['default_rest_secs'], min: 0) ?? 60;
    final toOne =
        isRun(type, text) || type == 'timed' && ownSets == 1 && rest == 0;
    final fromOne =
        isRun(slotType, slotReps) || slotType == 'timed' && planned == 1;
    return (
      sets: toOne ? 1 : (fromOne ? null : planned) ?? ownSets ?? 3,
      reps: switch (type) {
        'timed' => '${SessionBudget.timedItemSeconds(exercise)}',
        'cardio' when text.isEmpty =>
          '${seconds == null ? 20 : (seconds / 60).ceil()} min',
        'distance' when text.isEmpty => '40 m',
        _ => text.isEmpty ? '8-12' : text,
      },
      restSeconds: rest,
    );
  }

  /// The row a swap onto [idOrName] writes, or null: [resolveCoachExercise].
  /// The coach's swap cards name their target through this, so the card the
  /// user approves matches the write.
  static Map<String, dynamic>? targetRow(HiveService hive, String idOrName) =>
      resolveCoachExercise(hive, idOrName);

  /// The exercise the coach means by [idOrName], an id OR a name, or null
  /// (OI-538 Landing 3d-ii: the coach has no library ids, so it sends names).
  /// [coachExerciseById] first, unchanged from the old `targetRow`, so every
  /// id resolves as before; then [coachExerciseByName].
  static Map<String, dynamic>? resolveCoachExercise(
    HiveService hive,
    String idOrName, {
    String Function(String)? keyOf,
  }) =>
      coachExerciseById(hive, idOrName) ??
      coachExerciseByName(hive, idOrName, keyOf: keyOf);

  /// The id steps: 1. a built-in by key; 2. [ownCustomRow] (id, key or exact
  /// name); 3. a community row by key. A built-in wins; otherwise the user's
  /// own row wins over a community row. Null for an empty or blank input: an
  /// id-less custom reads its id as '' in [ownCustomRow], so '' used to hit it.
  static Map<String, dynamic>? coachExerciseById(
      HiveService hive, String idOrName) {
    if (exerciseDuplicateKey(idOrName).isEmpty) return null;
    final raw = hive.exerciseBox.get(idOrName);
    final library = raw is Map ? Map<String, dynamic>.from(raw) : null;
    if (library != null && isLibraryRow(library)) return library;
    // An approved community row is stored under its cloud id, which for its
    // author is the id of their own custom. The own custom is what the pickers
    // offered, so it wins over a community row (never over a library row).
    return ownCustomRow(hive, idOrName) ?? library;
  }

  /// The name steps, in the pickers' same-name order (`PickerRows.arrange`:
  /// own, built-in, community), every name compared through
  /// [exerciseDuplicateKey]: 4. the user's own exercise by name (the rows
  /// `getCustomExercises` returns); 5. a built-in by name, then by alias;
  /// 6. a community row by name, then by alias; 7. the same three for the
  /// singular ("dumbbell lunges"); 8. the built-in an everyday name
  /// stands for (`common_exercise_names.dart`). A row with no `id` gets its
  /// box key as the id, so the write never stores the typed name as an id.
  /// [keyOf] caches the keys for a caller with many names; it must return
  /// [exerciseDuplicateKey] of its input.
  static Map<String, dynamic>? coachExerciseByName(
    HiveService hive,
    String name, {
    String Function(String)? keyOf,
  }) {
    final key = keyOf ?? exerciseDuplicateKey;
    final typed = key(name);
    if (typed.isEmpty) return null;
    for (final boxKey in hive.customBox.keys) {
      final raw = hive.customBox.get(boxKey);
      if (raw is! Map ||
          !ExerciseRepository.isCustomExerciseRow(boxKey, raw) ||
          key(raw['name']?.toString() ?? '') != typed) {
        continue;
      }
      final row = Map<String, dynamic>.from(raw);
      final id = row['id']?.toString() ?? '';
      if (id.isEmpty) row['id'] = boxKey.toString();
      return row;
    }
    return ExerciseRepository.firstExactNameWhere(
            hive.exerciseBox, typed, isLibraryRow,
            keyOf: key) ??
        ExerciseRepository.firstExactNameWhere(
            hive.exerciseBox, typed, (row) => !isLibraryRow(row),
            keyOf: key) ??
        _singularRow(hive, typed, key) ??
        _commonNameRow(hive, name, key);
  }

  /// "Tricep dips": the user's own, a built-in or a community "Tricep Dip".
  static Map<String, dynamic>? _singularRow(
      HiveService hive, String typed, String Function(String) key) {
    final one = singularExerciseKey(typed);
    return one == null ? null : coachExerciseByName(hive, one, keyOf: key);
  }

  static Map<String, dynamic>? _commonNameRow(
      HiveService hive, String name, String Function(String) key) {
    final meant = libraryNameForCommon(name);
    return meant == null
        ? null
        : ExerciseRepository.firstExactNameWhere(
            hive.exerciseBox, key(meant), isLibraryRow,
            keyOf: key);
  }

  /// "Did you mean A, B or C?" for a name [resolveCoachExercise] does not know,
  /// from the exercises the user can pick; null when nothing is close.
  static String? didYouMeanExercise(HiveService hive, String said) =>
      didYouMean(closestExerciseNames(said, [
        ...hive.exerciseBox.values.whereType<Map>(),
        for (final key in hive.customBox.keys)
          if (hive.customBox.get(key) case final Map row
              when ExerciseRepository.isCustomExerciseRow(key, row))
            row,
      ]));

  /// The place in [exercises] (a day's rows) the coach means by [idOrName], or
  /// -1: the stored id or name word for word, else the exercise that name stands
  /// for ([resolveCoachExercise]).
  static int slotOfCoachExercise(
      HiveService hive, List<dynamic> exercises, String idOrName) {
    int where(bool Function(String id, String name) test) =>
        exercises.indexWhere((e) =>
            e is Map &&
            test('${e['exercise_id'] ?? ''}', '${e['exercise_name'] ?? ''}'));
    final literal = where((id, name) => id == idOrName || name == idOrName);
    if (literal != -1) return literal;
    final row = resolveCoachExercise(hive, idOrName);
    if (row == null) return -1;
    final meant = exerciseDuplicateKey(row['name']?.toString() ?? '');
    final same = where((id, name) =>
        (id.isNotEmpty && id == row['id']?.toString()) ||
        (meant.isNotEmpty && exerciseDuplicateKey(name) == meant));
    if (same != -1) return same;
    // A plan row without an id that has an older spelling of the name.
    return where((id, name) =>
        id.isEmpty &&
        coachExerciseByName(hive, name)?['id']?.toString() ==
            row['id']?.toString());
  }

  void _registerLifecycle() {
    SingletonLifecycleRegistry.register('SwapService', _onUserChanged);
  }

  void _onUserChanged() {
    // No cached user data. `_weekLocks` is in-memory but holds no data, only
    // in-flight mutual exclusion keyed by IST week; it is deliberately NOT
    // cleared here: dropping a held lock would let a second swap overlap one
    // still running. Across an account switch the worst case is that B's
    // first swap waits for A's in-flight one (a few Hive writes; the
    // allowance server call is background, outside the lock). Hermes L15
    // 2026-09-28.
  }

  static const String _schedulePrefix = 'schedule_';

  // ── Day swap (spec §5) ──────────────────────────────────────────

  /// Test seam: replaces [pushPlan], which follows a successful swap.
  @visibleForTesting
  static void Function()? debugOnPlanPushForTests;

  /// Test seam: replaces the atomic write (the rules still run inside
  /// `build`). Lets a test force a write failure or throw.
  @visibleForTesting
  static Future<WriteResult> Function({
    required DateTime dateA,
    required DateTime dateB,
    required ScheduledDaySwapWrite? Function(ScheduledDaySwapLive live) build,
  })? debugSwapWriteForTests;

  /// Test seam: replaces [DaySwapAllowance.recordSwap]. Lets a test force
  /// the post-write allowance count to throw without a real Hive failure.
  @visibleForTesting
  static Future<DayAllowance> Function(String weekStart,
      {required bool isPro})? debugRecordSwapForTests;

  Map<String, dynamic>? _row(String date) {
    final raw = _hive.workoutBox.get('$_schedulePrefix$date');
    return raw is Map ? Map<String, dynamic>.from(raw) : null;
  }

  /// Sets are stamped with the IST date they are logged on, and a past date
  /// is locked as PAST before `started` is asked, so only TODAY can be
  /// "started" by a logged set. Skipping the other six dates avoids six
  /// exercise-log scans per call.
  bool _hasLoggedSets(String date, String today) {
    if (date != today) return false;
    final wlog = _hive.workoutBox
        .get(WorkoutWriteService.wlogKey(DaySwapRules.utcDate(date)));
    if (wlog != null) return true;
    return WorkoutReadService.instance.exerciseLogsForIstDate(date).isNotEmpty;
  }

  /// Test seam: replaces [StreakProgressService.settleRescueRefunds] after a
  /// rescue. Lets a test force the refund to throw.
  @visibleForTesting
  static int Function({required bool isPro})? debugSettleRefundsForTests;

  /// OI-348 P3: does a missed past day have ANY log? One key pass for the
  /// exercise logs ([logDates], computed lazily once per call) plus the
  /// `wlog_<date>` row. Unlike [_hasLoggedSets] this answers for any date.
  bool _hasAnyLogs(String date, Set<String> Function() logDates) {
    if (logDates().contains(date)) return true;
    return _hive.workoutBox
            .get(WorkoutWriteService.wlogKey(DaySwapRules.utcDate(date))) !=
        null;
  }

  /// OI-348 P3: today can host a rescue — it passes every lock of its own
  /// and is a TRUE rest row ([DaySwapRules.isRescueHost]).
  /// [workoutHost]: a planned workout hosts one too (`welcomeBack` alone).
  bool _todayHostsRescue(String today, Map<String, dynamic>? todayRow,
          String? inProgressDate, {bool workoutHost = false}) =>
      (DaySwapRules.isRescueHost(todayRow) ||
          (workoutHost && DaySwapRules.isWorkoutHost(todayRow))) &&
      DaySwapRules.lockOf(
            date: today,
            row: todayRow,
            today: today,
            hasLoggedSets: _hasLoggedSets(today, today),
            inProgressDate: inProgressDate,
          ) ==
          null;

  /// OI-348 P3: is the rescue on for a request from [origin]? Off under the
  /// kill switch and for the coach (whose lookahead never shows a past day,
  /// so a model-supplied past date keeps the old `past` refusal).
  static bool _rescueOn(DaySwapOrigin? origin) =>
      origin != DaySwapOrigin.coach && missedDayRescueEnabled();

  /// The lock of one date. A date today or later, or any date while
  /// [rescue] is off, is [DaySwapRules.lockOf] verbatim. A past date in a
  /// week whose today hosts a rescue is [DaySwapRules.rescueLockOf], except
  /// a date before the user's anchor (onboarding / first log, the same
  /// anchor the streak and adherence walks stop at): a plan row from before
  /// the user had the app is never "missed" (B-pass F2), so it stays `past`.
  DaySwapRefusal? _lockFor(
    String date,
    Map<String, dynamic>? row, {
    required String today,
    required String? inProgressDate,
    required bool rescue,
    required Set<String> Function() logDates,
    required String? Function() anchorKey,
  }) {
    if (!rescue || date.compareTo(today) >= 0) {
      return DaySwapRules.lockOf(
        date: date,
        row: row,
        today: today,
        hasLoggedSets: _hasLoggedSets(date, today),
        inProgressDate: inProgressDate,
      );
    }
    final anchor = anchorKey();
    if (anchor != null && date.compareTo(anchor) < 0) {
      return DaySwapRefusal.past;
    }
    // Its workout can still be finished: not missed, and not free to move.
    if (date == UnfinishedWorkoutStore.heldDay()) return DaySwapRefusal.started;
    return DaySwapRules.rescueLockOf(
      date: date,
      row: row,
      today: today,
      hasLogs: _hasAnyLogs(date, logDates),
      inProgressDate: inProgressDate,
    );
  }

  /// Whether [date] (today or before) holds a planned workout nobody did: no
  /// log, no session in progress, no draft that can still be finished, and not
  /// before the user's first day.
  bool missedOn(String date, {String? inProgressDate}) => _missed(
      date, _row(date),
      inProgressDate: inProgressDate,
      logDates: _lazyLogDates(),
      anchorKey: _lazyAnchorKey());

  /// The missed workouts since the last trained day, the newest first: back
  /// from yesterday, [days] days at most. A day that was trained ends it, a day
  /// without a workout to miss is passed over. Empty once today is trained or
  /// begun.
  List<String> missedRun({String? inProgressDate, int days = 34}) {
    final logDates = _lazyLogDates();
    final anchorKey = _lazyAnchorKey();
    final today = istTodayStr();
    final run = <String>[];
    if (_row(today)?['status'] == 'completed' || _hasLoggedSets(today, today)) {
      return run;
    }
    for (var i = 1; i <= days; i++) {
      final date = DaySwapRules.addDays(today, -i);
      final row = _row(date);
      if (row?['status'] == 'completed' || _hasAnyLogs(date, logDates)) break;
      if (_missed(date, row,
          inProgressDate: inProgressDate,
          logDates: logDates,
          anchorKey: anchorKey)) {
        run.add(date);
      }
    }
    return run;
  }

  bool _missed(
    String date,
    Map<String, dynamic>? row, {
    required String? inProgressDate,
    required Set<String> Function() logDates,
    required String? Function() anchorKey,
  }) {
    if (row == null ||
        row['status'] != 'planned' ||
        DaySwapRules.isRest(row) ||
        isSickRow(row)) {
      return false;
    }
    if (inProgressDate == date ||
        date == UnfinishedWorkoutStore.read()?.startDay) {
      return false;
    }
    final anchor = anchorKey();
    if (anchor != null && date.compareTo(anchor) < 0) return false;
    return !_hasAnyLogs(date, logDates);
  }

  /// Lazy, memoized `datesWithExerciseLogs()` for one call.
  static Set<String> Function() _lazyLogDates() {
    Set<String>? cache;
    return () => cache ??= WorkoutReadService.instance.datesWithExerciseLogs();
  }

  /// Lazy, memoized user anchor date key for one call (null = no anchor).
  static String? Function() _lazyAnchorKey() {
    var done = false;
    String? cache;
    return () {
      if (!done) {
        cache = WorkoutRepository.instance.earliestUserAnchorKey();
        done = true;
      }
      return cache;
    };
  }

  DaySwapRefused? _firstLock(
    String dateA,
    Map<String, dynamic>? rowA,
    String dateB,
    Map<String, dynamic>? rowB, {
    required String today,
    String? inProgressDate,
    bool rescueOn = false,
    bool workoutHost = false,
  }) {
    if (!rescueOn) {
      for (final (date, row) in [(dateA, rowA), (dateB, rowB)]) {
        final lock = DaySwapRules.lockOf(
          date: date,
          row: row,
          today: today,
          hasLoggedSets: _hasLoggedSets(date, today),
          inProgressDate: inProgressDate,
        );
        if (lock != null) return DaySwapRefused(reason: lock, date: date);
      }
      return null;
    }
    // OI-348 P3. Today's row: the LIVE one when today is in the pair.
    final rescue = _weekHostsRescue(
      anyDateInWeek: dateA,
      today: today,
      todayRow: dateA == today
          ? rowA
          : (dateB == today ? rowB : _row(today)),
      inProgressDate: inProgressDate,
      workoutHost: workoutHost,
    );
    final logDates = _lazyLogDates();
    final anchorKey = _lazyAnchorKey();
    for (final (date, row) in [(dateA, rowA), (dateB, rowB)]) {
      final lock = _lockFor(date, row,
          today: today,
          inProgressDate: inProgressDate,
          rescue: rescue,
          logDates: logDates,
          anchorKey: anchorKey);
      if (lock != null) return DaySwapRefused(reason: lock, date: date);
    }
    // Every date may move on its own; a past one may move ONLY with today.
    return DaySwapRules.pairLock(dateA, dateB, today);
  }

  /// True when today lies in [anyDateInWeek]'s Mon–Sun week and hosts a
  /// rescue.
  bool _weekHostsRescue({
    required String anyDateInWeek,
    required String today,
    required Map<String, dynamic>? todayRow,
    required String? inProgressDate,
    bool workoutHost = false,
  }) =>
      DaySwapRules.mondayOf(anyDateInWeek) == DaySwapRules.mondayOf(today) &&
      _todayHostsRescue(today, todayRow, inProgressDate,
          workoutHost: workoutHost);

  /// Mon–Sun states of the week containing [anyDateInWeek] (spec §6.1,
  /// §6.3). Reads only; logs nothing.
  List<DaySwapDayState> weekStates(String anyDateInWeek,
      {String? inProgressDate}) {
    final today = istTodayStr();
    final dates = DaySwapRules.weekDates(anyDateInWeek);
    final rows = <String, Map<String, dynamic>?>{
      for (final date in dates) date: _row(date),
    };
    // OI-348 P3: no origin here (the picker and Train); the coach's
    // lookahead lists today onward only, so a past state never reaches it.
    final rescue = _rescueOn(null) &&
        _weekHostsRescue(
          anyDateInWeek: anyDateInWeek,
          today: today,
          todayRow: rows[today],
          inProgressDate: inProgressDate,
        );
    final logDates = _lazyLogDates();
    final anchorKey = _lazyAnchorKey();
    return [
      for (final date in dates)
        _stateOf(date, rows[date],
            today: today,
            inProgressDate: inProgressDate,
            rescue: rescue,
            logDates: logDates,
            anchorKey: anchorKey),
    ];
  }

  DaySwapDayState _stateOf(
    String date,
    Map<String, dynamic>? row, {
    required String today,
    String? inProgressDate,
    required bool rescue,
    required Set<String> Function() logDates,
    required String? Function() anchorKey,
  }) =>
      DaySwapDayState(
        date: date,
        row: row,
        lock: _lockFor(date, row,
            today: today,
            inProgressDate: inProgressDate,
            rescue: rescue,
            logDates: logDates,
            anchorKey: anchorKey),
        isMoved: DaySwapRules.isMoved(row),
        title: DaySwapCopy.titleOf(row),
      );

  /// What swapping [dateA] and [dateB] would do right now. DISPLAY ONLY:
  /// [swapDays] re-checks everything against live rows at confirm time.
  DaySwapPreview preview({
    required String dateA,
    required String dateB,
    required bool isPro,
    String? inProgressDate,
    // OI-348 P3: the same origin the swap will carry, so the preview applies
    // the same rescue rule (the coach card passes `coach`).
    DaySwapOrigin? origin,
  }) {
    final allowance = DaySwapAllowance.instance
        .current(DaySwapRules.mondayOf(dateA), isPro: isPro);
    final pair = DaySwapRules.pairRefusal(dateA, dateB);
    if (pair != null) return DaySwapPreview(allowance: allowance, refusal: pair);
    // OI-594: the same order as swapDays (pair, then horizon).
    final far = DaySwapRules.horizonRefusal(dateA, today: istTodayStr());
    if (far != null) return DaySwapPreview(allowance: allowance, refusal: far);
    final rows = <String, Map<String, dynamic>?>{
      for (final d in DaySwapRules.weekDates(dateA)) d: _row(d),
    };
    final lock = _firstLock(dateA, rows[dateA], dateB, rows[dateB],
        today: istTodayStr(),
        inProgressDate: inProgressDate,
        rescueOn: _rescueOn(origin),
        workoutHost: origin?.ontoWorkoutDay ?? false);
    return DaySwapPreview(
      allowance: allowance,
      // Same precedence as swapDays' `build` (allowance, then locks), so the
      // preview never names a different reason than the confirm will
      // (B-pass R2-F4).
      refusal: (allowance.spent && (origin?.spendsAllowance ?? true)
              ? DaySwapRefusal.allowanceSpent
              : null) ??
          lock?.reason,
      warning: DaySwapRules.restRunWarning(
          weekDates: rows.keys.toList(),
          rows: rows,
          dateA: dateA,
          dateB: dateB),
    );
  }

  /// The ONE day-swap entry point (spec §5.1): Train drag, Train ⇅, Home
  /// long-press and the coach all land here. Every check runs NOW, against
  /// rows re-read inside the two-date write lock; a swap is counted only
  /// after its write succeeded; the plan backup is pushed right after
  /// (spec decision 8).
  Future<DaySwapResult> swapDays({
    required String dateA,
    required String dateB,
    required DaySwapOrigin origin,
    required bool isPro,
    String? inProgressDate,
  }) async {
    final pair = DaySwapRules.pairRefusal(dateA, dateB);
    if (pair != null) {
      return _refused(DaySwapRefused(reason: pair, date: dateA), origin);
    }
    // OI-594 (founder 2026-12-16): a week more than 8 weeks ahead is refused
    // here too, before the lock, the write and the count: the server would
    // not count it, so the phone's +1 would never be corrected. Reachable
    // through a coach-scheduled template day.
    final far = DaySwapRules.horizonRefusal(dateA, today: istTodayStr());
    if (far != null) {
      return _refused(DaySwapRefused(reason: far, date: dateA), origin);
    }
    final weekStart = DaySwapRules.mondayOf(dateA);
    // One swap per WEEK at a time. The allowance check (inside `build`, under
    // the two-DATE write lock) and `recordSwap` (after the write) are
    // separated by awaits, so two swaps on different date pairs of the same
    // week — a coach swap and a manual one in flight together — could both
    // pass "not spent" and a free user would get two. B-pass R2-F2.
    return _withWeekLock(
        weekStart,
        () => _swapDaysInWeek(
              dateA: dateA,
              dateB: dateB,
              origin: origin,
              isPro: isPro,
              inProgressDate: inProgressDate,
              weekStart: weekStart,
            ));
  }

  final Map<String, Completer<void>> _weekLocks = {};

  /// Same shape as `UsageCounterService._withLock` (the repo's convention for
  /// serializing a check-then-write on shared Hive-backed state).
  Future<T> _withWeekLock<T>(String weekStart, Future<T> Function() op) async {
    while (_weekLocks[weekStart] != null) {
      try {
        await _weekLocks[weekStart]!.future;
      } catch (_) {/* swallowed; holder will release */}
    }
    final c = Completer<void>();
    _weekLocks[weekStart] = c;
    try {
      return await op();
    } finally {
      _weekLocks.remove(weekStart);
      if (!c.isCompleted) c.complete();
    }
  }

  Future<DaySwapResult> _swapDaysInWeek({
    required String dateA,
    required String dateB,
    required DaySwapOrigin origin,
    required bool isPro,
    required String? inProgressDate,
    required String weekStart,
  }) async {
    final today = istTodayStr();
    final nowMs = nowWall().millisecondsSinceEpoch;
    final rescueOn = _rescueOn(origin);
    // OI-348 P3: a pair that passed every lock with a date before today is a
    // missed-day rescue (the pair rule only lets a past date move to today).
    final String? pastDate = !rescueOn
        ? null
        : (dateA.compareTo(today) < 0
            ? dateA
            : (dateB.compareTo(today) < 0 ? dateB : null));
    // Set by `build` from the live rows: a missed workout that trades places
    // with today's workout leaves a missed workout behind, so nothing is
    // rescued there (no mark, no freeze back).
    String? rescuedDate;
    DaySwapRefused? refusal;
    RestRunWarning? warning;

    ScheduledDaySwapWrite? build(ScheduledDaySwapLive live) {
      if (origin.spendsAllowance &&
          DaySwapAllowance.instance.current(weekStart, isPro: isPro).spent) {
        refusal = DaySwapRefused(
            reason: DaySwapRefusal.allowanceSpent, date: dateA);
        return null;
      }
      final lock = _firstLock(dateA, live.rowA, dateB, live.rowB,
          today: today,
          inProgressDate: inProgressDate,
          rescueOn: rescueOn,
          workoutHost: origin.ontoWorkoutDay);
      if (lock != null) {
        refusal = lock;
        return null;
      }
      // The day was a rest day when the card offered it; nothing the user has
      // not missed may move (`welcomeBack`: today's workout trades places).
      if (!origin.spendsAllowance &&
          (!(DaySwapRules.isRescueHost(live.rowB) ||
                  (origin.ontoWorkoutDay &&
                      DaySwapRules.isWorkoutHost(live.rowB))) ||
              DaySwapRules.isRest(live.rowA) ||
              (origin.ontoWorkoutDay &&
                  !(pastDate == dateA && dateB == today)))) {
        refusal = DaySwapRefused(reason: DaySwapRefusal.noRow, date: dateB);
        return null;
      }
      rescuedDate = DaySwapRules.isWorkoutHost(
              pastDate == dateA ? live.rowB : live.rowA)
          ? null
          : pastDate;
      final rows = <String, Map<String, dynamic>?>{
        for (final d in DaySwapRules.weekDates(dateA))
          d: d == dateA ? live.rowA : (d == dateB ? live.rowB : _row(d)),
      };
      warning = DaySwapRules.restRunWarning(
          weekDates: rows.keys.toList(),
          rows: rows,
          dateA: dateA,
          dateB: dateB);
      final w = DaySwapRules.buildSwap(
        dateA: dateA,
        dateB: dateB,
        rowA: live.rowA!,
        rowB: live.rowB!,
        displacedA: live.displacedA,
        displacedB: live.displacedB,
        nowMs: nowMs,
      );
      if (rescuedDate == null) return w;
      // The past date's row records where its workout went; the freeze
      // refund keys on this mark (never on the row shape).
      Map<String, dynamic> mark(Map<String, dynamic> row) =>
          {...row, DaySwapRules.rescuedIntoKey: today};
      return (
        rowA: rescuedDate == dateA ? mark(w.rowA) : w.rowA,
        rowB: rescuedDate == dateB ? mark(w.rowB) : w.rowB,
        displacedA: w.displacedA,
        displacedB: w.displacedB,
      );
    }

    final write =
        debugSwapWriteForTests ?? WorkoutWriteService.instance.swapScheduledDays;
    final WriteResult result;
    try {
      result = await write(
        dateA: DaySwapRules.utcDate(dateA),
        dateB: DaySwapRules.utcDate(dateB),
        build: build,
      );
    } catch (e, st) {
      // Nothing was written (the write function owns its own atomicity),
      // so nothing was counted and nothing to push. Never let a swap
      // request surface an uncaught exception to the UI.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'day_swap_write_threw'));
      return const DaySwapFailed();
    }

    final refused = refusal;
    if (refused != null) return _refused(refused, origin);
    if (!result.success) {
      unawaited(ErrorTelemetry.logEvent('day_swap_failed',
          message: 'origin=${origin.name} error=${result.errorMessage}'));
      return const DaySwapFailed();
    }

    // The write already succeeded — the swap DID happen. If recording the
    // allowance throws, the swap is still reported as done (never claim a
    // done swap failed); the allowance simply reads back whatever is
    // currently stored, which may under-count this swap by one. That is
    // the safe direction: never double-charge, never lose the write.
    DayAllowance after;
    try {
      final recordSwap =
          debugRecordSwapForTests ?? DaySwapAllowance.instance.recordSwap;
      after = origin.spendsAllowance
          ? await recordSwap(weekStart, isPro: isPro)
          : DaySwapAllowance.instance.current(weekStart, isPro: isPro);
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'day_swap_record_threw'));
      after = DaySwapAllowance.instance.current(weekStart, isPro: isPro);
    }
    pushPlan();
    var refunded = 0;
    if (rescuedDate != null) {
      // OI-348 P3: give back a freeze spent on the rescued day, then re-walk
      // the streak (a chain the missed day broke counts again). Neither may
      // fail the swap that already happened; a refund that throws here is
      // derived again by the next rollover (settleRescueRefunds).
      try {
        final settle = debugSettleRefundsForTests ??
            StreakProgressService.instance.settleRescueRefunds;
        refunded = settle(isPro: isPro);
      } catch (e, st) {
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'day_swap_freeze_refund_threw'));
      }
      try {
        WorkoutRepository.instance.reckonStreakDecayAndPersist();
      } catch (e, st) {
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'day_swap_rescue_reckon_threw'));
      }
    }
    unawaited(ErrorTelemetry.logEvent('day_swap_done',
        message:
            'origin=${origin.name} week=$weekStart used=${after.used}/${after.limit}'
            '${rescuedDate != null ? ' rescue=1 refund=$refunded' : ''}'));
    return DaySwapDone(
        dateA: dateA,
        dateB: dateB,
        allowanceAfter: after,
        warning: warning,
        freezeRefunded: refunded > 0);
  }

  DaySwapRefused _refused(DaySwapRefused r, DaySwapOrigin origin) {
    unawaited(ErrorTelemetry.logEvent('day_swap_refused',
        message: 'origin=${origin.name} reason=${r.reason.code}'));
    return r;
  }

  /// Sends the week rows the server reads (reminders); a week that did not
  /// change is not sent.
  static void pushPlan() {
    final hook = debugOnPlanPushForTests;
    if (hook != null) {
      hook();
      return;
    }
    unawaited(SyncService.instance.pushWorkoutPlanForSyncDomain());
  }

  /// Swap a single exercise within a day's scheduled workout.
  Future<SwapExerciseResult> swapExerciseInDay({
    required String date,
    required String fromExerciseId,
    required String toExerciseId,
  }) async {
    final scheduleKey = '$_schedulePrefix$date';
    final raw = _hive.workoutBox.get(scheduleKey);
    if (raw is! Map) {
      throw SwapExerciseException(
        'no_schedule',
        'No scheduled workout found for $date',
      );
    }
    final scheduleMap = Map<String, dynamic>.from(raw);

    // 7c2e91: a moved / dropped row is an audit record of a workout that now
    // lives on another day (or nowhere); there is nothing here to edit.
    if (WorkoutRepository.isTerminalScheduleRow(
        scheduleMap['status'] as String?)) {
      throw SwapExerciseException(
        'workout_moved',
        'The workout on $date was moved or dropped',
      );
    }

    if (scheduleMap['status'] == 'completed') {
      throw SwapExerciseException(
        'workout_completed',
        'Cannot swap exercise in a completed workout — use the Edit log path instead',
      );
    }

    final exercisesRaw = scheduleMap['exercises'];
    final exercises = exercisesRaw is List
        ? exercisesRaw
            .map((e) => e is Map
                ? Map<String, dynamic>.from(e)
                : <String, dynamic>{})
            .toList()
        : <Map<String, dynamic>>[];

    final matchIndex = slotOfCoachExercise(_hive, exercises, fromExerciseId);
    if (matchIndex == -1) {
      throw SwapExerciseException(
        'exercise_not_in_workout',
        'Exercise "$fromExerciseId" is not scheduled on $date',
      );
    }

    final newLib = targetRow(_hive, toExerciseId);
    if (newLib == null) {
      throw SwapExerciseException(
        'exercise_not_found',
        'Exercise "$toExerciseId" not found in library or custom exercises',
      );
    }

    // OI-358: one name per day. Two rows with one name reach the Active Workout
    // screen as two cards sharing a GlobalKey. Compared on the name that would
    // be written below, so a target given by id is caught too. The same slot
    // stays allowed.
    final incomingName = (newLib['name'] as String?) ?? toExerciseId;
    final incomingKey = exerciseNameKey(incomingName);
    for (var i = 0; i < exercises.length; i++) {
      if (i == matchIndex) continue;
      final other = exerciseRowName(exercises[i]);
      if (other != null && exerciseNameKey(other) == incomingKey) {
        throw SwapExerciseException(
          'exercise_already_in_workout',
          '"$incomingName" is already in that workout.',
        );
      }
    }

    // No equipment check: a swap the user asked for can be any exercise
    // (founder 2026-11-28); the coach's is written only after they tap APPLY.
    // The one caller where the APP picks the exercise, InjurySwapPlanner,
    // filters its own candidates.

    final original = exercises[matchIndex];
    // The logging type that is STORED on the replacement (and read later by the
    // time estimate); the rest below branches on it, not on the raw library field.
    final resolvedLoggingType = LoggingTypeResolver.resolve(
          exercise: Map<String, dynamic>.from(newLib),
          exerciseLibrary: HiveService.instance.exerciseBox.toMap(),
          customLibrary: HiveService.instance.customBox.toMap(),
        ) ??
        (original['logging_type'] as String?) ??
        'weight_reps';
    // OI-762: the slot's numbers stay only while they count the same thing.
    // The row's own type first: its numbers were written for it.
    final slotType = (original['logging_type'] as String?) ??
        WorkoutWriteService.loggingTypeOf(
            exerciseRowName(original) ?? fromExerciseId);
    final own = ownPrescription(newLib, resolvedLoggingType,
        slotType: slotType,
        slotSets: original['sets'],
        slotReps: original['reps']);
    final keepsNumbers = sameMeasure(slotType,
        original['reps'] ?? own.reps, resolvedLoggingType, own.reps);
    // OI-456: a rep-based exercise's rest follows ITS archetype, not the outgoing
    // slot's (every slot of a day used to share one rest; they no longer do). A
    // hold for a hold, a carry for a carry and a run for a run keep the slot's
    // rest; any other brings its own (OI-762: four carries after a run had none).
    final restSeconds = SessionBudget.isRepBased(resolvedLoggingType)
        // Unit 3A (d60): the Strength focus's +30 s on a main lift, as the generator stamped it.
        ? SessionBudget.restForGoal(
            SessionBudget.archetypeOfRow({
              ...newLib,
              'logging_type': resolvedLoggingType,
            }),
            TrainingHistoryAnalyzer.goalTrainingFromProfile(),
            minutes: SessionBudget.resolveMinutes(profileValue: TrainingHistoryAnalyzer.sessionMinutesFromProfile()))
        : (keepsNumbers ? original['rest_seconds'] : null) ?? own.restSeconds;
    // "3 min rounds" stays a text on a stored day: the time estimate counts its
    // minutes, and Train reads the seconds from it.
    final inMinutes = resolvedLoggingType == 'timed' &&
        SessionBudget.longEffortWorkSeconds(
                loggingType: 'timed', reps: '${newLib['default_reps'] ?? ''}') !=
            null;
    final ownReps = inMinutes ? '${newLib['default_reps']}' : own.reps;
    final replacement = <String, dynamic>{
      'exercise_id': (newLib['id'] as String?) ?? toExerciseId,
      'exercise_name': (newLib['name'] as String?) ?? toExerciseId,
      'logging_type': resolvedLoggingType,
      'sets': keepsNumbers ? original['sets'] ?? own.sets : own.sets,
      'reps': keepsNumbers ? '${original['reps'] ?? ownReps}' : ownReps,
      'rest_seconds': restSeconds,
      if (original['superset_group'] != null)
        'superset_group': original['superset_group'],
      if (newLib['category'] != null) 'category': newLib['category'],
      if (newLib['exercise_type'] != null)
        'exercise_type': newLib['exercise_type'],
      // OI-456: carried so the estimate derives the same archetype (a custom row has
      // no library match, so `archetypeOfPlanDayExercise` reads these stored fields).
      if (newLib['rep_range'] != null) 'rep_range': newLib['rep_range'],
      if (newLib['equipment_needed'] != null)
        'equipment_needed': newLib['equipment_needed'],
      if (newLib['target_focus'] != null)
        'target_focus': newLib['target_focus'],
      if (newLib['priority_tier'] != null)
        'priority_tier': newLib['priority_tier'],
      if (newLib['coaching_cues'] != null)
        'coaching_cues': newLib['coaching_cues'],
      'swapped_via': 'ai_coach',
      // Persist the name we swapped AWAY from so LEVER 6
      // (TrainingHistoryAnalyzer.demotedExercises) can deprioritize it in
      // future generated plans. Without this the original name was discarded
      // on swap and the analyzer's `swapped_from` read was dead (drift).
      'swapped_from': (original['exercise_name'] as String?) ??
          (original['exercise_id'] as String?),
    };

    exercises[matchIndex] = replacement;
    scheduleMap['exercises'] = exercises;
    // 7c2e91: the result decides the answer (a failed write was reported as a
    // swap), and the instant is IST-safe (see utcDateOfIstDateStr).
    final written = await WorkoutWriteService.instance.upsertScheduled(
      date: utcDateOfIstDateStr(date) ?? DateTime.parse(date),
      entry: scheduleMap,
      source: WriteSource.schedSwap,
    );
    if (!written.success) {
      throw SwapExerciseException(
        'write_failed',
        'Could not save the swap on $date: ${written.errorMessage}',
      );
    }

    return SwapExerciseResult(
      date: date,
      fromExerciseId: (original['exercise_id'] as String?) ??
          (original['exercise_name'] as String?) ??
          fromExerciseId,
      fromExerciseName: (original['exercise_name'] as String?) ??
          (original['exercise_id'] as String?) ??
          fromExerciseId,
      toExerciseId: (newLib['id'] as String?) ?? toExerciseId,
      toExerciseName: (newLib['name'] as String?) ?? toExerciseId,
      positionInWorkout: matchIndex,
    );
  }

  /// Trim a scheduled workout to fit a target session duration.
  Future<ShortenDayResult> shortenDay({
    required String date,
    required int targetMinutes,
    bool write = true,
  }) async {
    final scheduleKey = '$_schedulePrefix$date';
    final raw = _hive.workoutBox.get(scheduleKey);
    if (raw is! Map) {
      throw ShortenDayException(
        'no_schedule',
        'No scheduled workout found for $date',
      );
    }
    final scheduleMap = Map<String, dynamic>.from(raw);

    // 7c2e91: same rule as swapExerciseInDay, a terminal row is not a workout.
    if (WorkoutRepository.isTerminalScheduleRow(
        scheduleMap['status'] as String?)) {
      throw ShortenDayException(
        'workout_moved',
        'The workout on $date was moved or dropped',
      );
    }

    if (scheduleMap['status'] == 'completed') {
      throw ShortenDayException(
        'workout_completed',
        'Cannot shorten a completed workout',
      );
    }

    final exercisesRaw = scheduleMap['exercises'];
    final exercises = exercisesRaw is List
        ? exercisesRaw
            .map((e) => e is Map
                ? Map<String, dynamic>.from(e)
                : <String, dynamic>{})
            .toList()
        : <Map<String, dynamic>>[];

    final originalCount = exercises.length;
    // Unit 3C (OI-396, d79): the finisher the user sees counts in the day's time, and it is the first thing to go.
    // OI-770: and so do only the warm-up and cool-down moves they see; the stored row keeps them all.
    final showContext = FinisherShowContextReader.read();
    final shownFinisher = FinisherSafety.shownOfRow(scheduleMap, showContext);
    final shownDay = WarmupCooldownSelector.shownDay(scheduleMap, showContext.injuries);
    final originalEstimateSec = _estimateSeconds(shownDay, exercises, finisher: shownFinisher);
    final originalMinutes = (originalEstimateSec / 60).ceil();

    if (originalMinutes <= targetMinutes) {
      return ShortenDayResult(
        date: date,
        originalExerciseCount: originalCount,
        trimmedExerciseCount: originalCount,
        estimatedOriginalMinutes: originalMinutes,
        estimatedTrimmedMinutes: originalMinutes,
        droppedExerciseNames: const [],
      );
    }

    final indexed = <_PrioritisedExercise>[
      for (int i = 0; i < exercises.length; i++)
        _PrioritisedExercise(
          originalIndex: i,
          priorityRank: _exercisePriorityRank(exercises[i]),
          entry: exercises[i],
        ),
    ];

    indexed.sort((a, b) {
      final cmp = a.priorityRank.compareTo(b.priorityRank);
      if (cmp != 0) return cmp;
      return a.originalIndex.compareTo(b.originalIndex);
    });

    // d79: from here on the finisher is gone (shown or hidden, its key is removed when the row is written: a hidden one
    // brought back later by clearing the injury would put the day over the target the user set).
    final finisherDropped = shownFinisher.isNotEmpty;
    final droppedNames = <String>[];
    while (indexed.length > 2) {
      final estimateSec = _estimateSeconds(
          shownDay, indexed.map((e) => e.entry).toList(growable: false),
          finisher: const []);
      if ((estimateSec / 60).ceil() <= targetMinutes) break;
      final dropped = indexed.removeLast();
      final name = (dropped.entry['exercise_name'] as String?) ??
          (dropped.entry['exercise_id'] as String?) ??
          'Unknown';
      droppedNames.add(name);
    }

    final keptEntries = indexed.map((e) => e.entry).toList(growable: false);
    final keptEstimateSec = _estimateSeconds(shownDay, keptEntries, finisher: const []);
    final keptMinutes = (keptEstimateSec / 60).ceil();
    if (keptMinutes > targetMinutes) {
      throw ShortenDayException(
        'target_too_low',
        'Even the highest-priority compounds need ~${keptMinutes}min — '
            'requested $targetMinutes is too short',
        minutes: keptMinutes,
      );
    }

    final result = ShortenDayResult(
      date: date,
      originalExerciseCount: originalCount,
      trimmedExerciseCount: keptEntries.length,
      estimatedOriginalMinutes: originalMinutes,
      estimatedTrimmedMinutes: keptMinutes,
      droppedExerciseNames: droppedNames,
      finisherDropped: finisherDropped,
    );
    if (!write) return result;

    indexed.sort((a, b) => a.originalIndex.compareTo(b.originalIndex));
    final trimmedExercises =
        indexed.map((e) => e.entry).toList(growable: false);

    scheduleMap['exercises'] = trimmedExercises;
    scheduleMap.remove('finisher');
    scheduleMap['shortened_via'] = 'ai_coach';
    scheduleMap['shortened_at'] = DateTime.now().toIso8601String();
    // 7c2e91: as in swapExerciseInDay, a failed write is not a shortened day.
    final written = await WorkoutWriteService.instance.upsertScheduled(
      date: utcDateOfIstDateStr(date) ?? DateTime.parse(date),
      entry: scheduleMap,
      source: WriteSource.schedSwap,
    );
    if (!written.success) {
      throw ShortenDayException(
        'write_failed',
        'Could not save the shortened workout on $date: ${written.errorMessage}',
      );
    }

    return result;
  }

  // ── Helpers ─────────────────────────────────────────────────────

  /// Seconds [exercises] take on the day stored in [scheduleMap]: the SAME model
  /// Train and Home show (every exercise at its archetype plus the day's warm-up and
  /// cool-down items), so "shorten to 45 minutes" lands on about 45 minutes where
  /// the user reads it (B-pass R3 P2-2). An unreadable or empty list uses the shared
  /// `fallbackExerciseListSeconds` (the old sets x (60 + rest) sum).
  ///
  /// Unit 3C (OI-396): [finisher] is the SHOWN finisher still on the day (none once d79 removed it); the
  /// unreadable-day fallback ignores it (accepted, like `homeCardMinutes`).
  int _estimateSeconds(Map<String, dynamic> scheduleMap, List<Map<String, dynamic>> exercises,
      {required List<Map<dynamic, dynamic>> finisher}) {
    final budgeted = budgetedDaySeconds({...scheduleMap, 'exercises': exercises}, finisher: finisher);
    return budgeted?.round() ?? fallbackExerciseListSeconds(exercises);
  }

  int _exercisePriorityRank(Map<String, dynamic> ex) {
    final tier = ex['priority_tier'];
    if (tier is num) {
      final t = tier.toInt();
      if (t >= 1 && t <= 3) return t;
    }
    final name = (ex['exercise_name'] as String? ?? '').toLowerCase();
    const compoundKeywords = [
      'squat',
      'bench',
      'deadlift',
      'row',
      'press',
      'pull-up',
      'pullup',
      'pull up',
    ];
    for (final kw in compoundKeywords) {
      if (name.contains(kw)) return 1;
    }
    return 3;
  }
}

class _PrioritisedExercise {
  final int originalIndex;
  final int priorityRank;
  final Map<String, dynamic> entry;

  const _PrioritisedExercise({
    required this.originalIndex,
    required this.priorityRank,
    required this.entry,
  });
}
