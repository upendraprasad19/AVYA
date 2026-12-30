import 'package:icanbefitter/core/services/unfinished_workout_store.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/readiness.dart';

import '../providers/train_provider.dart';
import 'chat_logged_exercises.dart';

// The active workout as plain JSON values and back (the `session` part of the
// unfinished workout). A field added to one of the classes below must be named
// here or in [kNotStoredSessionFields]; the round-trip test holds that.

/// Never stored: the state of a finished or reviewed workout, the superset
/// picking mode, and what only a running save needs.
const Set<String> kNotStoredSessionFields = {
  'isComplete',
  'isSaved',
  'detectedPRs',
  'finishSummary',
  'supersetGroupingSourceIndex',
  'isSupersetGroupMode',
  'lastBeforeSave',
};

/// Null when [s] was not begun by START (nothing to date it by).
UnfinishedWorkout? unfinishedWorkoutOf(ActiveWorkoutData s) {
  final startedAt = s.sessionStartedAt;
  if (startedAt == null || s.workoutDay == null) return null;
  var sets = 0;
  for (var i = 0; i < s.exercises.length; i++) {
    sets += s.saveableSetIndexes(i).length;
  }
  return UnfinishedWorkout(
    startedAt: startedAt,
    lastSetAt: s.lastSetAt ?? startedAt,
    saveableSets: sets,
    session: encodeWorkoutSession(s),
  );
}

Map<String, dynamic> encodeWorkoutSession(ActiveWorkoutData s) => {
      'workoutDay': s.workoutDay == null ? null : _dayTo(s.workoutDay!),
      'exercises': [for (final e in s.exercises) _exerciseTo(e)],
      'elapsedSeconds': s.elapsedSeconds,
      'checkedSets': s.checkedSets,
      'setInputValues': {
        for (final e in s.setInputValues.entries)
          e.key: {
            'weight': e.value.weight,
            'reps': e.value.reps,
            'durationSeconds': e.value.durationSeconds,
            'distanceKm': e.value.distanceKm,
          },
      },
      'warmUpSets': s.warmUpSets,
      'sessionDetrainingFactor': s.sessionDetrainingFactor,
      'readinessLevel': s.readinessLevel?.name,
      'suggestedInputs': [...s.suggestedInputs],
      'reopenedExercises': [...s.reopenedExercises],
      'loggedInChat': {
        for (final e in s.loggedInChat.entries)
          e.key: {
            'loggedName': e.value.loggedName,
            'loggingType': e.value.loggingType,
            'sets': [for (final x in e.value.sets) x.toMap()],
            'coachCount': e.value.coachCount,
            'plannedSets': e.value.plannedSets,
          },
      },
      'sessionId': s.sessionId,
      'sessionStartedAt': s.sessionStartedAt?.toUtc().toIso8601String(),
      'lastSetAt': s.lastSetAt?.toUtc().toIso8601String(),
      'plannedSnapshot': s.plannedSnapshot,
      'readinessDrop': s.readinessDrop,
      'everythingLoggedOnce': s.everythingLoggedOnce,
      'logSeconds': s.logSeconds,
    };

/// Null when [m] cannot be read.
ActiveWorkoutData? decodeWorkoutSession(Map<String, dynamic> m) {
  try {
    final level = m['readinessLevel'];
    return ActiveWorkoutData(
      workoutDay: _dayFrom(_map(m['workoutDay'])),
      exercises: _exercises(m['exercises']),
      elapsedSeconds: _int(m['elapsedSeconds'])!,
      checkedSets: _map(m['checkedSets']).cast<String, bool>(),
      setInputValues: {
        for (final e in _map(m['setInputValues']).entries)
          e.key: SetInputValues(
            weight: _double(_map(e.value)['weight']),
            reps: _int(_map(e.value)['reps']),
            durationSeconds: _int(_map(e.value)['durationSeconds']),
            distanceKm: _double(_map(e.value)['distanceKm']),
          ),
      },
      warmUpSets: _map(m['warmUpSets']).cast<String, bool>(),
      sessionDetrainingFactor: _double(m['sessionDetrainingFactor'])!,
      readinessLevel:
          level == null ? null : ReadinessLevel.values.byName(level as String),
      suggestedInputs: _strings(m['suggestedInputs']).toSet(),
      reopenedExercises: _strings(m['reopenedExercises']).toSet(),
      loggedInChat: {
        for (final e in _map(m['loggedInChat']).entries)
          e.key: ChatLoggedExercise(
            loggedName: _map(e.value)['loggedName'] as String,
            loggingType: _map(e.value)['loggingType'] as String,
            sets: [
              for (final x in _map(e.value)['sets'] as List)
                ExerciseSet.fromMap(x as Map),
            ],
            coachCount: _int(_map(e.value)['coachCount'])!,
            plannedSets: _int(_map(e.value)['plannedSets'])!,
          ),
      },
      sessionId: m['sessionId'] as String?,
      sessionStartedAt: _date(m['sessionStartedAt']),
      lastSetAt: _date(m['lastSetAt']),
      plannedSnapshot: [
        for (final e in m['plannedSnapshot'] as List) _map(e),
      ],
      readinessDrop:
          m['readinessDrop'] == null ? null : _map(m['readinessDrop']),
      everythingLoggedOnce: m['everythingLoggedOnce'] as bool,
      logSeconds: {
        for (final e in _map(m['logSeconds']).entries) e.key: _int(e.value)!,
      },
    );
  } catch (_) {
    return null;
  }
}

Map<String, dynamic> _dayTo(WorkoutDayData d) => {
      'dayNumber': d.dayNumber,
      'name': d.name,
      'subtitle': d.subtitle,
      'dateLabel': d.dateLabel,
      // Kept as it is (local midnight), never shifted to UTC.
      'date': d.date?.toIso8601String(),
      'isRest': d.isRest,
      'isDone': d.isDone,
      'isSick': d.isSick,
      'joinedLater': d.joinedLater,
      'exercises': [for (final e in d.exercises) _exerciseTo(e)],
      'warmup': [for (final e in d.warmup) _exerciseTo(e)],
      'cooldown': [for (final e in d.cooldown) _exerciseTo(e)],
      'finisher': [for (final e in d.finisher) _exerciseTo(e)],
      'finisherSeconds': d.finisherSeconds,
      'budgetMinutes': d.budgetMinutes,
      'weekMode': d.weekMode,
      'loggedExerciseCount': d.loggedExerciseCount,
    };

WorkoutDayData _dayFrom(Map<String, dynamic> m) => WorkoutDayData(
      dayNumber: _int(m['dayNumber'])!,
      name: m['name'] as String,
      subtitle: m['subtitle'] as String,
      dateLabel: m['dateLabel'] as String?,
      date: _date(m['date']),
      isRest: m['isRest'] as bool,
      isDone: m['isDone'] as bool,
      isSick: m['isSick'] == true, // absent in a session of an older build
      joinedLater: m['joinedLater'] == true, // absent in an older build
      exercises: _exercises(m['exercises']),
      warmup: _exercises(m['warmup']),
      cooldown: _exercises(m['cooldown']),
      finisher: _exercises(m['finisher']),
      finisherSeconds: _int(m['finisherSeconds'])!,
      budgetMinutes: _int(m['budgetMinutes']),
      weekMode: m['weekMode'] as String?,
      loggedExerciseCount: _int(m['loggedExerciseCount']),
    );

Map<String, dynamic> _exerciseTo(ExerciseData e) => {
      'name': e.name,
      'sets': e.sets,
      'reps': e.reps,
      'weight': e.weight,
      'rest': e.rest,
      'loggingType': e.loggingType,
      'category': e.category,
      'equipmentNeeded': e.equipmentNeeded,
      'exerciseType': e.exerciseType,
      'supersetGroup': e.supersetGroup,
      'muscleLabel': e.muscleLabel,
      'exerciseId': e.exerciseId,
      'detailText': e.detailText,
      'plannedSlot': e.plannedSlot,
    };

ExerciseData _exerciseFrom(Map<String, dynamic> m) => ExerciseData(
      name: m['name'] as String,
      sets: m['sets'] as String,
      reps: m['reps'] as String,
      weight: m['weight'] as String,
      rest: m['rest'] as String,
      loggingType: m['loggingType'] as String,
      category: m['category'] as String?,
      equipmentNeeded: m['equipmentNeeded'] == null
          ? null
          : _strings(m['equipmentNeeded']),
      exerciseType: m['exerciseType'] as String?,
      supersetGroup: _int(m['supersetGroup']),
      muscleLabel: m['muscleLabel'] as String?,
      exerciseId: m['exerciseId'] as String?,
      detailText: m['detailText'] as String?,
      plannedSlot: _int(m['plannedSlot']),
    );

List<ExerciseData> _exercises(Object? v) =>
    [for (final e in v! as List) _exerciseFrom(_map(e))];
Map<String, dynamic> _map(Object? v) => v! as Map<String, dynamic>;
List<String> _strings(Object? v) => (v! as List).cast<String>().toList();
int? _int(Object? v) => (v as num?)?.toInt();
double? _double(Object? v) => (v as num?)?.toDouble();
DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String);
