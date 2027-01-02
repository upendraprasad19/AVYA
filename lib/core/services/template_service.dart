// lib/core/services/template_service.dart
//
// Tech-debt audit 2026-05-20 / A2 (final closure batch B5 D13-D17).
//
// Owns custom-template scheduling:
//   - assignTemplateToDate
//   - unscheduleTemplateFromDate
//   - cleanSyncTemplateSchedule
//
// Also hosts the public [LoggingTypeResolver] utility used both by this
// service and by [SwapService.swapExerciseInDay].
//
// closes-diagnose: 2026-05-22-a2-workout-schedule-4way-split-<6char>

// ignore_for_file: deprecated_member_use_from_same_package

import 'dart:async';

import 'error_telemetry.dart';
import 'hive_service.dart';
import 'migrated_key.dart';
import 'singleton_lifecycle_registry.dart';
import 'sick_days/sick_days_rules.dart';
import 'sync/template_exercise_rows.dart';
import 'sync_service.dart';
import 'workout_schedule_read_service.dart';
import 'workout_write_service.dart';
import 'write_result.dart';
import '../utils/date_utils.dart';
import '../utils/exercise_name_identity.dart';
import '../utils/injury_vocab.dart';
import '../../shared/repositories/plan_engine/plan_engine_flags.dart';
import '../../shared/repositories/plan_engine/training_history_analyzer.dart';
import '../../shared/repositories/plan_engine/warmup_cooldown.dart';
import '../../shared/repositories/plan_generator.dart';
import '../constants/equipment_defaults.dart';

/// Result returned by [TemplateService.assignTemplateToDate].
sealed class AssignTemplateResult {
  const AssignTemplateResult();
}

class AssignTemplateOk extends AssignTemplateResult {
  const AssignTemplateOk();
}

class AssignTemplateRejected extends AssignTemplateResult {
  const AssignTemplateRejected(this.reason);
  final AssignTemplateRejectionReason reason;
}

enum AssignTemplateRejectionReason {
  alreadyCompleted,
  templateMissing,

  /// First month 3b: a protected sick day keeps its rest until "I'm better".
  sickDay,

  /// 7c2e91: the schedule write itself failed; nothing changed on that day.
  writeFailed,
}

/// Template-scheduling portion of the former WorkoutScheduleService.
class TemplateService {
  TemplateService._() {
    _registerLifecycle();
  }
  static final TemplateService _instance = TemplateService._();

  /// Prefer `ref.read(templateServiceProvider)`.
  @Deprecated(
      'Use ref.read(templateServiceProvider) — singleton path will be removed after full migration')
  static TemplateService get instance => _instance;

  final HiveService _hive = HiveService.instance;

  void _registerLifecycle() {
    SingletonLifecycleRegistry.register('TemplateService', _onUserChanged);
  }

  void _onUserChanged() {
    // No in-memory caches.
  }

  static const String _schedulePrefix = 'schedule_';
  static const String _displacedPrefix = 'displaced_';
  static const String _planStartKey = 'plan_start_date';

  /// Assign a saved template to [date].
  Future<AssignTemplateResult> assignTemplateToDate(
      String templateId, DateTime date) async {
    final tmpl = _hive.workoutBox.get(templateId);
    if (tmpl == null) {
      return const AssignTemplateRejected(
          AssignTemplateRejectionReason.templateMissing);
    }

    final tmplMap = Map<String, dynamic>.from(tmpl as Map);
    final dateKey = formatDateKey(date);
    final scheduleKey = '$_schedulePrefix$dateKey';
    final displacedKey = '$_displacedPrefix$dateKey';

    // 7c2e91: true only when THIS call wrote `displaced_<date>`; a failed
    // schedule write below removes exactly that backup, never an older one.
    var wroteBackup = false;
    final existing = _hive.workoutBox.get(scheduleKey);
    if (existing is Map) {
      final existingMap = Map<String, dynamic>.from(existing);
      if (existingMap['status'] == 'completed') {
        unawaited(ErrorTelemetry.logEvent(
          'template_assign_rejected_completed',
          message: 'date=$dateKey templateId=$templateId',
        ));
        return const AssignTemplateRejected(
            AssignTemplateRejectionReason.alreadyCompleted);
      }

      if (isSickRow(existingMap)) {
        return const AssignTemplateRejected(
            AssignTemplateRejectionReason.sickDay);
      }

      final isAlreadyTemplate = existingMap['type'] == 'custom_template';
      final alreadyBackedUp = _hive.workoutBox.containsKey(displacedKey);
      if (!isAlreadyTemplate && !alreadyBackedUp) {
        await _hive.workoutBox.put(displacedKey, existingMap);
        wroteBackup = true;
      }
    }

    final planStartStr = MigratedKey.read<String>(_planStartKey);
    int weekNum = 1;
    if (planStartStr != null) {
      final planStart = DateTime.tryParse(planStartStr);
      if (planStart != null) {
        // OI-166 Unit 1: was an inline copy of the same `(diff ~/ 7 + 1)`
        // arithmetic. Byte-identical, now sharing the one definition — this
        // file is invisible to any census of `getCurrentWeekNumber()` callers
        // (it is not one), which is exactly how the copy survived unnoticed.
        weekNum = WorkoutScheduleReadService.rawWeekNumberFor(date, planStart)
            .clamp(1, 4);
      }
    }

    final workoutName = tmplMap['name'] as String? ?? 'Custom Workout';
    // OI-358: a template saved with a name twice still schedules, with the first
    // of each. On the raw rows: `_normalizeExercises` writes every nameless row as
    // 'Unknown', and those must not collapse here. All three routes pass through
    // this method (coach, Train SCHEDULE, builder save).
    final normalizedExercises = _normalizeExercises(firstPerExerciseName<dynamic>(
      tmplMap['exercises'] as List? ?? const [],
      (row) => row is Map ? exerciseRowName(row) : null,
    ));

    final templateEntry = <String, dynamic>{
      'date': dateKey,
      'week': weekNum,
      'type': 'custom_template',
      'template_id': templateId,
      'workout_name': workoutName,
      'workout_focus': 'Custom',
      'exercises': normalizedExercises,
      // OI-771: which template the day was made from, so that a change of
      // another phone reaches it at the next start.
      'template_mark': templateMarkOfHeld(tmplMap['exercises']),
      'status': 'planned',
      'is_swapped': false,
      'completed_at': null,
    };

    if (normalizedExercises.isNotEmpty) {
      final dayType = _detectDayTypeFromExercises(normalizedExercises);

      final profile = _hive.userBox.get('profile');
      final profileMap = profile is Map
          ? Map<String, dynamic>.from(profile)
          : <String, dynamic>{};
      final experience =
          (profileMap['fitness_experience'] as String?) ?? 'intermediate';
      final equipmentStr =
          equipmentAccessOf(profileMap);

      final equipmentList = [equipmentStr];
      // U3: the custom-template auto-warmup was UNFILTERED — thread the user's
      // injuries so it drops contraindicated warmup/cooldown moves too.
      final injuries = InjuryVocab.normalize(
          InjuryVocab.fromProfile(profileMap['injuries']));

      final tempDay = WorkoutDay(
        dayNumber: 1,
        name: workoutName,
        focus: dayType,
        exercises: const [],
      );
      final tempWeek = WeekPlan(
        weekNumber: 1,
        weekInPhase: 1,
        overloadNotes: '',
        weekCharacter: 'baseline',
        workoutDays: [tempDay],
      );

      final withWarmup = WarmupCooldownSelector.attach(
        [tempWeek],
        experience,
        equipmentList,
        injuries: injuries,
        // ⑦ OI-89 seam 11: the template path attaches the SAME warm-up/cool-down
        // as the generated path, so it needs the same capability set — otherwise
        // a bodyweight user's template day still carries Dead Hang.
        capability: TrainingHistoryAnalyzer.resolveCapability(
          tier: equipmentStr,
          exclusions: const {},
          flagEnabled: PlanEngineFlags.equipmentCapabilityFloorEnabled,
        ),
      );

      final enrichedDay = withWarmup.first.workoutDays.first;
      if (enrichedDay.warmup.isNotEmpty) {
        templateEntry['warmup'] = enrichedDay.warmup
            .map((e) => e.toMap()..['auto_generated'] = true)
            .toList();
      }
      if (enrichedDay.cooldown.isNotEmpty) {
        templateEntry['cooldown'] = enrichedDay.cooldown
            .map((e) => e.toMap()..['auto_generated'] = true)
            .toList();
      }
    }

    // 7c2e91: the write's result decides the answer. Before, a failed write
    // returned AssignTemplateOk and all three routes announced the day.
    final written = await WorkoutWriteService.instance.upsertScheduled(
      date: date,
      entry: templateEntry,
      source: WriteSource.schedSwap,
    );
    if (!written.success) {
      if (wroteBackup) {
        try {
          await _hive.workoutBox.delete(displacedKey);
        } catch (_) {/* the row it backs up is unchanged; nothing to restore */}
      }
      unawaited(ErrorTelemetry.logEvent(
        'template_assign_write_failed',
        message: 'date=$dateKey templateId=$templateId',
      ));
      return const AssignTemplateRejected(
          AssignTemplateRejectionReason.writeFailed);
    }

    try {
      final updatedTmpl = Map<String, dynamic>.from(tmplMap);
      updatedTmpl['last_used_at'] = DateTime.now().toUtc().toIso8601String();
      await _hive.workoutBox.put(templateId, updatedTmpl);
      unawaited(SyncService.instance.syncWorkoutData());
    } catch (_) {/* non-fatal */}

    return const AssignTemplateOk();
  }

  /// Restore on remove — pulls displaced backup if present. Returns false
  /// when the displaced workout could not be written back: the backup is then
  /// KEPT (7c2e91: it used to be deleted regardless, losing that workout).
  Future<bool> unscheduleTemplateFromDate(DateTime date) async {
    final dateKey = formatDateKey(date);
    final scheduleKey = '$_schedulePrefix$dateKey';
    final displacedKey = '$_displacedPrefix$dateKey';

    final current = _hive.workoutBox.get(scheduleKey);
    if (current is Map) {
      final currentMap = Map<String, dynamic>.from(current);
      if (currentMap['status'] == 'completed') {
        if (_hive.workoutBox.containsKey(displacedKey)) {
          await _hive.workoutBox.delete(displacedKey);
        }
        return true;
      }
    }

    final backup = _hive.workoutBox.get(displacedKey);
    if (backup is Map) {
      final restored = await WorkoutWriteService.instance.upsertScheduled(
        date: date,
        entry: Map<String, dynamic>.from(backup),
        source: WriteSource.schedSwap,
      );
      if (!restored.success) {
        unawaited(ErrorTelemetry.logEvent(
          'template_unschedule_restore_failed',
          message: 'date=$dateKey',
        ));
        return false;
      }
      await _hive.workoutBox.delete(displacedKey);
    } else if (current is Map) {
      // A rest day in its place, never a deleted row: the cloud keeps a day it
      // hears nothing of, and the next start would bring the template back
      // (OI-771).
      final cleared = await WorkoutWriteService.instance.upsertScheduled(
        date: date,
        entry: {
          'date': dateKey,
          'week': current['week'],
          // A held week's copy of the day has these, and its rest days too.
          for (final k in const ['phase', 'week_character', 'is_hold', 'hold_ordinal'])
            if (current[k] != null) k: current[k],
          'day_of_week': date.weekday - 1,
          'type': 'rest',
          'workout_name': 'Rest Day',
          'workout_focus': 'Recovery & mobility',
          'exercises': <Map<String, dynamic>>[],
          'status': 'rest',
          'completed_at': null,
          'is_swapped': false,
        },
        source: WriteSource.schedSwap,
      );
      return cleared.success;
    }
    return true;
  }

  /// Takes a template off every date it is still to be done on, but for
  /// [except]: the dates a save plans again right after. Those are written over
  /// in place (OI-771); taking them off first made each a rest day for a moment,
  /// and that rest day was then kept as "what stood there before".
  Future<void> cleanSyncTemplateSchedule(String templateId,
      {Iterable<DateTime> except = const []}) async {
    final keep = {for (final d in except) formatDateKey(d)};
    for (final d in plannedDatesOf(templateId)) {
      if (keep.contains(formatDateKey(d))) continue;
      await unscheduleTemplateFromDate(d);
    }
  }

  /// The dates from today to the plan's end that hold [templateId] and are
  /// still to be done.
  List<DateTime> plannedDatesOf(String templateId) {
    final dates = <DateTime>[];
    final today = DateTime.now();
    final todayMidnight = DateTime(today.year, today.month, today.day);

    final planEnd = WorkoutScheduleReadService.instance.getPlanEndDate() ??
        todayMidnight.add(const Duration(days: 28));

    for (var d = todayMidnight;
        !d.isAfter(planEnd);
        d = d.add(const Duration(days: 1))) {
      final key = '$_schedulePrefix${formatDateKey(d)}';
      final entry = _hive.workoutBox.get(key);
      if (entry is! Map) continue;

      final map = Map<String, dynamic>.from(entry);
      if (map['type'] != 'custom_template') continue;
      if (map['template_id'] != templateId) continue;
      // OI-252 (round-1 plan review): a terminal row must never be
      // touched here, not only a `completed` one. The coach moves or drops
      // a day by writing `moved` / `dropped` into its row, which keeps the
      // template (tool_dispatcher.dart): unscheduling it would lose the
      // streak-safe record, planning it again (OI-771) would undo the coach.
      final status = map['status'] as String?;
      if (status == 'completed' ||
          WorkoutScheduleReadService.isTerminalScheduleRow(status)) {
        continue;
      }

      dates.add(d);
    }
    return dates;
  }

  /// Where a template saved in the Builder goes: its [days] of the week (1 =
  /// Monday) from today for four weeks, and every date it was planned on that
  /// lies on no day of the week taken away: those it got one by one (SCHEDULE),
  /// and those of its days beyond the four weeks (OI-771). Not a day that had it
  /// and that the coach moved or dropped: its session stands elsewhere, or is
  /// off by the user's own word.
  List<DateTime> datesForSave(
    String templateId, {
    required Set<int> daysBefore,
    required Set<int> days,
  }) {
    final dates = {
      for (final d in plannedDatesOf(templateId))
        if (!daysBefore.contains(d.weekday) || days.contains(d.weekday)) d,
    };
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final weekStart = today.subtract(Duration(days: today.weekday - 1));
    const maxWeeks = 4;

    // Clamp against the real plan end. For any user past the halfway point of
    // Phase 1 (or any future phase), some or all target dates will fall beyond
    // plan_end_date and must be skipped.
    final planEnd = WorkoutScheduleReadService.instance.getPlanEndDate() ??
        weekStart.add(const Duration(days: maxWeeks * 7 - 1));

    for (int weekOffset = 0; weekOffset < maxWeeks; weekOffset++) {
      for (final dayNum in days) {
        final date = weekStart.add(Duration(days: weekOffset * 7 + dayNum - 1));
        if (date.isBefore(today) || date.isAfter(planEnd)) continue;
        if (daysBefore.contains(dayNum) && _movedOrDropped(templateId, date)) {
          continue;
        }
        dates.add(date);
      }
    }
    return dates.toList()..sort();
  }

  bool _movedOrDropped(String templateId, DateTime date) {
    final row = _hive.workoutBox.get('$_schedulePrefix${formatDateKey(date)}');
    return row is Map &&
        row['template_id'] == templateId &&
        WorkoutScheduleReadService.isTerminalScheduleRow(
            row['status'] as String?);
  }

  // ── Helpers ─────────────────────────────────────────────────────

  String _detectDayTypeFromExercises(List exercises) {
    final categories = <String>[];
    for (final ex in exercises) {
      if (ex is Map) {
        final cat = ex['category'] as String? ?? '';
        if (cat.isNotEmpty) categories.add(cat.toLowerCase());
      }
    }
    if (categories.isEmpty) return 'full_body';

    final pushCount = categories.where((c) => c == 'push').length;
    final pullCount = categories.where((c) => c == 'pull').length;
    final legsCount = categories.where((c) => c == 'legs').length;

    if (legsCount > pushCount && legsCount > pullCount) return 'legs';
    if (pushCount > pullCount) return 'push';
    if (pullCount > pushCount) return 'pull';
    if (pushCount > 0 && pullCount > 0) return 'upper';
    return 'full_body';
  }

  List<Map<String, dynamic>> _normalizeExercises(List raw) {
    return raw.map((e) {
      final m = e is Map ? Map<String, dynamic>.from(e) : <String, dynamic>{};
      final exerciseName =
          (m['exercise_name'] ?? m['name'] ?? 'Unknown').toString();
      final rawSets =
          m['sets'] ?? m['prescribed_sets'] ?? m['default_sets'] ?? 3;
      final int setsInt;
      if (rawSets is int) {
        setsInt = rawSets;
      } else if (rawSets is num) {
        setsInt = rawSets.toInt();
      } else if (rawSets is String) {
        setsInt = int.tryParse(rawSets) ?? 3;
      } else {
        setsInt = 3;
      }
      return {
        'exercise_name': exerciseName,
        'sets': setsInt,
        'reps': (m['reps'] ?? m['prescribed_reps'] ?? m['default_reps'] ?? '10')
            .toString(),
        'rest_seconds': m['rest_seconds'] ?? m['default_rest_secs'] ?? 60,
        'logging_type': _resolveLoggingType(m, exerciseName),
        'category': m['category'],
        'exercise_type': m['exercise_type'],
        'equipment_needed': m['equipment_needed'],
        'superset_group': m['superset_group'],
      };
    }).toList();
  }

  /// The exercise's own type (`WorkoutWriteService.loggingTypeOf`, as its log
  /// asks), else what the row says, else a weight. Never a guess from the name:
  /// "Barbell Row" and "Cable Crunch" hold "row" and "run" (OI-759). The row
  /// comes second because the cloud's copy of a template says `weight_reps`
  /// where the type was missing.
  String _resolveLoggingType(Map<String, dynamic> m, String exerciseName) {
    final known = WorkoutWriteService.loggingTypeOf(exerciseName);
    if (known != null) return known;
    final stored = m['logging_type'];
    return stored is String && stored.isNotEmpty ? stored : 'weight_reps';
  }
}

/// Resolves the logging_type for an exercise payload. Used by
/// [SwapService.swapExerciseInDay] and the session's swap.
class LoggingTypeResolver {
  static String? resolve({
    required Map<String, dynamic> exercise,
    required Map<dynamic, dynamic> exerciseLibrary,
    required Map<dynamic, dynamic> customLibrary,
  }) {
    final direct = exercise['logging_type'] as String?;
    if (direct != null && direct.isNotEmpty) return direct;

    final name = exercise['name'] as String?;
    if (name == null || name.isEmpty) return null;

    for (final value in customLibrary.values) {
      if (value is Map && value['name'] == name) {
        final t = value['logging_type'] as String?;
        if (t != null && t.isNotEmpty) return t;
      }
    }

    for (final value in exerciseLibrary.values) {
      if (value is Map && value['name'] == name) {
        final t = value['logging_type'] as String?;
        if (t != null && t.isNotEmpty) return t;
      }
    }

    return null;
  }
}
