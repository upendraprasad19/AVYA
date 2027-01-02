// OI-693 / OI-694 (rule 25): a cardio or timed exercise told to the coach is
// saved as Train would save it. The dispatcher's log_set branch and the tag
// draft's set builder, with real Hive, a SEEDED exercise library and the real
// writer; then the snapshot reader over the stored row.
//
// Writers: `_executeLogSet` (lib/features/ai_coach/services/tool_dispatcher.dart),
// `draftExerciseSets` / `draftLoggingTypeHint` / `draftBoundsError`
// (lib/features/ai_coach/services/conversational_log_handler.dart).
// Reader: `WorkoutWriteService.logExercise` -> the `exlog_*` row ->
// `AiSnapshotBuilder.snapshotLoggedExercise`.
//
// Mutants (docs/diagnoses/2026-12-17-coach-log-drops-time-and-distance-b5a693.md):
// the dispatcher dropping `distanceKm`; its hint removed; the type-field
// check removed (and its rep branch alone); the unknown-name weight kept; a 0
// duration stored; a negative duration not handed to the rule;
// `draftExerciseSets` dropping the distance; a distance-only draft writing
// `durationSec: 0`; `_draftSetCarries` counting a distance.
// ignore_for_file: invalid_use_of_visible_for_testing_member
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/set_log_copy.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/services/ai_snapshot_builder.dart';
import 'package:icanbefitter/features/ai_coach/services/conversational_log_handler.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_dispatcher.dart';
import 'package:icanbefitter/features/train/services/log_exercise_logic.dart';

import '../helpers/hive_test_setup.dart';

final _refProvider = Provider<Ref>((ref) => ref);

const _library = <String, String>{
  'Plank': 'timed',
  'Treadmill Run': 'cardio',
  'Farmers Carry': 'distance',
  'Bench Press': 'weight_reps',
  'Push Up': 'bodyweight_reps',
};

void main() {
  late Directory tempDir;
  setUp(() async {
    tempDir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    var i = 0;
    for (final e in _library.entries) {
      await HiveService.instance.exerciseBox
          .put('E90${i++}', {'name': e.key, 'logging_type': e.value});
    }
  });
  tearDown(() async {
    SyncService.pausedForSimulation = false;
    HiveUserSession.debugCurrentUidResolverForTests = null;
    await tearDownHiveForTests(tempDir);
  });

  List<Map<String, dynamic>> exlogs() => [
        for (final k in HiveService.instance.workoutBox.keys)
          if (k.toString().startsWith('exlog_'))
            Map<String, dynamic>.from(
                HiveService.instance.workoutBox.get(k) as Map),
      ];
  Map<String, dynamic> onlyRow() {
    final rows = exlogs();
    expect(rows, hasLength(1));
    return rows.single;
  }

  List<Map> setsOf(Map<String, dynamic> row) =>
      (row['sets'] as List).map((s) => s as Map).toList();
  Future<void> clearLogs() => HiveService.instance.workoutBox.clear();

  var n = 0;
  Future<ToolExecutionResult> logSet(
    String name, {
    num weightKg = 0,
    int? reps,
    int sets = 1,
    num? durationSeconds,
    num? distanceKm,
    String? loggingTypeHint,
  }) {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    return ToolDispatcher.instance.execute(
        c.read(_refProvider),
        ToolIntent(
          id: 'time_${n++}',
          type: 'log_set',
          payload: {
            'exerciseId': name,
            'weightKg': weightKg,
            'reps': ?reps,
            'sets': sets,
            'durationSeconds': ?durationSeconds,
            'distanceKm': ?distanceKm,
            'loggingTypeHint': ?loggingTypeHint,
            'date': istDateStr(nowWall()),
          },
          confirmationClass: ConfirmationClass.trivial,
          previewSummary: 'p',
          createdAt: DateTime.now(),
        ));
  }

  group('libraryLoggingTypeOf', () {
    test('the library type by trimmed name, case ignored; null when unknown',
        () {
      expect(WorkoutWriteService.libraryLoggingTypeOf(' plank '), 'timed');
      expect(WorkoutWriteService.libraryLoggingTypeOf('Bench Press'),
          'weight_reps');
      expect(WorkoutWriteService.libraryLoggingTypeOf('Walking'), isNull);
    });
  });

  group('the dispatcher (log_set)', () {
    test('a library timed exercise: the seconds are stored on each set',
        () async {
      final res = await logSet('Plank', reps: 0, sets: 3, durationSeconds: 45);
      expect(res.success, isTrue, reason: '${res.errorMessage}');
      final row = onlyRow();
      expect(row['logging_type'], 'timed');
      expect(setsOf(row).map((s) => s['duration_sec']), [45, 45, 45]);
    });

    test('a library cardio exercise: the seconds and the km are both stored, '
        'and the coach reads them back in its snapshot', () async {
      final res = await logSet('Treadmill Run',
          durationSeconds: 1800, distanceKm: 5);
      expect(res.success, isTrue, reason: '${res.errorMessage}');
      final row = onlyRow();
      expect(row['logging_type'], 'cardio');
      expect(setsOf(row).single['duration_sec'], 1800);
      expect(setsOf(row).single['distance_km'], 5.0);
      expect(row['distance_km'], 5.0);
      final shown =
          AiSnapshotBuilder.snapshotLoggedExercise(row, cardioFields: true);
      expect(shown['duration_min'], 30.0);
      expect(shown['distance_km'], 5.0);
    });

    test('a name the library does not know: both -> cardio with its distance; '
        'a distance alone -> distance; a duration alone -> timed', () async {
      expect((await logSet('Walking', durationSeconds: 1800, distanceKm: 5))
          .success, isTrue);
      var row = onlyRow();
      expect(row['logging_type'], 'cardio');
      expect(setsOf(row).single['distance_km'], 5.0);
      expect(setsOf(row).single['duration_sec'], 1800);

      await clearLogs();
      expect((await logSet('Walking', distanceKm: 3)).success, isTrue);
      row = onlyRow();
      expect(row['logging_type'], 'distance');
      expect(setsOf(row).single['distance_km'], 3.0);
      expect(setsOf(row).single.containsKey('duration_sec'), isFalse,
          reason: 'never a 0-second value');

      await clearLogs();
      expect((await logSet('Walking', durationSeconds: 1800)).success, isTrue);
      row = onlyRow();
      expect(row['logging_type'], 'timed');
      expect(setsOf(row).single['duration_sec'], 1800);
    });

    test('the hint of the app\'s sheet: "cardio" beside a duration, and '
        'nothing else (OI-697)', () async {
      for (final (hint, reps, secs, want) in [
        ('cardio', 0, 600, 'cardio'),
        ('distance', 0, 600, 'timed'),
        ('weight_reps', 0, 600, 'timed'),
        (null, 0, 600, 'timed'),
        ('cardio', 10, null, 'bodyweight_reps'),
      ]) {
        final res = await logSet('Stair Sprint', reps: reps, durationSeconds: secs, loggingTypeHint: hint);
        expect(res.success, isTrue, reason: '$hint: ${res.errorMessage}');
        expect(onlyRow()['logging_type'], want, reason: '$hint');
        await clearLogs();
      }
    });

    test('a name the library does not know, a duration and 20 kg: stored as '
        'timed with its duration, not as a 20 kg set of 0 reps', () async {
      final res =
          await logSet('Wall Sit Hold', weightKg: 20, durationSeconds: 60);
      expect(res.success, isTrue, reason: '${res.errorMessage}');
      final row = onlyRow();
      expect(row['logging_type'], 'timed');
      expect(setsOf(row).single['duration_sec'], 60);
    });

    test('a 0 beside the given number is "not given": no 0-second key', () async {
      final res = await logSet('Treadmill Run',
          reps: 0, durationSeconds: 0, distanceKm: 4);
      expect(res.success, isTrue, reason: '${res.errorMessage}');
      final set = setsOf(onlyRow()).single;
      expect(set['distance_km'], 4.0);
      expect(set.containsKey('duration_sec'), isFalse);
    });

    test('a rep exercise sent a duration and no reps writes NOTHING, with or '
        'without a weight', () async {
      for (final w in [0, 50]) {
        final res =
            await logSet('Bench Press', weightKg: w, durationSeconds: 1800);
        expect(res.success, isFalse, reason: 'weight $w');
        expect(res.errorMessage, 'Bench Press is logged by reps. Give the reps.');
        expect(exlogs(), isEmpty, reason: 'weight $w');
      }
      final res = await logSet('Push Up', durationSeconds: 60);
      expect(res.errorMessage, 'Push Up is logged by reps. Give the reps.');
      expect(exlogs(), isEmpty);
    });

    test('a timed exercise sent reps only writes NOTHING (it was stored as an '
        'empty set that counted as logged)', () async {
      final res = await logSet('Plank', reps: 30, sets: 3);
      expect(res.success, isFalse);
      expect(res.errorMessage, 'Plank is logged by time. Give a duration.');
      expect(exlogs(), isEmpty);
    });

    test('the ceilings and a negative answer in the rule\'s sentences and '
        'write nothing', () async {
      final cases = <(num?, num?, String)>[
        (21601, null, kSetSecondsMaxMessage),
        (null, 300.1, kSetKmMaxMessage),
        (-5, 4, kDurationNegativeMessage),
        (1800, -1, kDistanceNegativeMessage),
      ];
      for (final (d, km, message) in cases) {
        final res = await logSet('Treadmill Run',
            durationSeconds: d, distanceKm: km);
        expect(res.success, isFalse, reason: '$d $km');
        expect(res.errorMessage, message);
        expect(exlogs(), isEmpty, reason: '$d $km');
      }
      // A negative duration beside reps is refused too, not ignored.
      final res = await logSet('Bench Press',
          weightKg: 60, reps: 8, durationSeconds: -5);
      expect(res.errorMessage, kDurationNegativeMessage);
      expect(exlogs(), isEmpty);
    });

    test('the old payloads are stored as before: reps on a weight exercise, '
        'and reps and kg on a distance exercise (a Farmers Carry)', () async {
      expect((await logSet('Bench Press', weightKg: 60, reps: 8, sets: 3))
          .success, isTrue);
      var row = onlyRow();
      expect(row['logging_type'], 'weight_reps');
      expect(setsOf(row).map((s) => [s['weight_kg'], s['reps']]),
          List.filled(3, [60.0, 8]));

      await clearLogs();
      expect((await logSet('Farmers Carry', weightKg: 40, reps: 2, sets: 2))
          .success, isTrue);
      row = onlyRow();
      expect(setsOf(row).map((s) => [s['weight_kg'], s['reps']]),
          List.filled(2, [40.0, 2]));
    });

    // ── B-pass 66519a1c2 ────────────────────────────────────────────────
    test('F1: a 0 DISTANCE is "not given" too: with reps 0 the log is refused '
        'by the reps floor, with reps it takes the old path', () async {
      final none = await logSet('Walking', reps: 0, distanceKm: 0);
      expect(none.success, isFalse);
      expect(none.errorMessage, kRepsTooLowMessage);
      expect(exlogs(), isEmpty);
      final reps = await logSet('Bench Press',
          weightKg: 60, reps: 8, durationSeconds: 0, distanceKm: 0);
      expect(reps.success, isTrue, reason: '${reps.errorMessage}');
      final set = setsOf(onlyRow()).single;
      expect([set['weight_kg'], set['reps']], [60.0, 8]);
      expect(set.containsKey('distance_km'), isFalse);
      expect(set.containsKey('duration_sec'), isFalse);
    });

    test('F2: a name nothing knows, sent reps AND a duration, is a rep log as '
        'that call always was (the reps are not cleared)', () async {
      final res = await logSet('Burpee Ladder', reps: 10, durationSeconds: 60);
      expect(res.success, isTrue, reason: '${res.errorMessage}');
      final row = onlyRow();
      expect(row['logging_type'], 'bodyweight_reps');
      expect(setsOf(row).single['reps'], 10);
      expect(setsOf(row).single.containsKey('duration_sec'), isFalse);
    });

    test('F2: a set of another shape is not added to the row the day already '
        'holds: a duration onto a stored rep row, reps onto a stored timed row',
        () async {
      expect((await logSet('Sandbag Carry Lift', weightKg: 20, reps: 5))
          .success, isTrue);
      final onRep = await logSet('Sandbag Carry Lift', durationSeconds: 60);
      expect(onRep.success, isFalse);
      expect(onRep.errorMessage,
          'Sandbag Carry Lift is logged by reps. Give the reps.');
      var row = onlyRow();
      expect(setsOf(row).map((s) => [s['weight_kg'], s['reps']]), [
        [20.0, 5]
      ], reason: 'no empty set was appended');

      await clearLogs();
      expect((await logSet('Wall Sit Hold', durationSeconds: 60)).success,
          isTrue);
      final onTimed = await logSet('Wall Sit Hold', weightKg: 10, reps: 12);
      expect(onTimed.success, isFalse);
      expect(onTimed.errorMessage,
          'Wall Sit Hold is logged by time. Give a duration.');
      row = onlyRow();
      expect(row['logging_type'], 'timed');
      expect(setsOf(row).map((s) => s['duration_sec']), [60],
          reason: 'the stored timed set kept its duration');
      // The same shape again is added as before.
      expect((await logSet('Wall Sit Hold', durationSeconds: 90)).success,
          isTrue);
      expect(setsOf(onlyRow()).map((s) => s['duration_sec']), [60, 90]);
    });

    test('F3: a weighted ruck (a name nothing knows, a weight, a duration and '
        'a distance) keeps its weight: cardio keeps one', () async {
      final res = await logSet('Ruck March',
          weightKg: 10, durationSeconds: 1800, distanceKm: 3);
      expect(res.success, isTrue, reason: '${res.errorMessage}');
      final row = onlyRow();
      expect(row['logging_type'], 'cardio');
      final set = setsOf(row).single;
      expect([set['weight_kg'], set['duration_sec'], set['distance_km']],
          [10.0, 1800, 3.0]);
    });

    test('a log with nothing in it still reads the reps sentence', () async {
      for (final reps in <int?>[0, null]) {
        final res = await logSet('Bench Press', weightKg: 80, reps: reps);
        expect(res.errorMessage, kRepsTooLowMessage, reason: '$reps');
      }
      expect(exlogs(), isEmpty);
    });
  });

  group('the tag draft', () {
    DraftExercise cardio(String name, {int? mins, double? km}) => DraftExercise(
          name: name,
          loggingType: 'cardio',
          sets: [],
          durationMins: mins,
          distanceKm: km,
        );
    DraftExercise lift(String name, List<DraftSet> sets,
            {String type = 'weight_reps'}) =>
        DraftExercise(name: name, loggingType: type, sets: sets);
    Future<WriteResult> write(DraftExercise e) =>
        WorkoutWriteService.instance.logExercise(
          date: nowWall(),
          exerciseName: e.name,
          sets: draftExerciseSets(e),
          loggingTypeHint: draftLoggingTypeHint(e),
          source: WriteSource.aiCoach,
        );

    test('a cardio draft saves the minutes AND the distance its card shows, '
        'for a library name and for a name in no library', () async {
      for (final name in ['Treadmill Run', 'Walking']) {
        await clearLogs();
        final e = cardio(name, mins: 30, km: 5);
        expect(draftBoundsError(e), isNull);
        expect((await write(e)).success, isTrue);
        final row = onlyRow();
        expect(row['logging_type'], 'cardio', reason: name);
        expect(setsOf(row).single['duration_sec'], 1800, reason: name);
        expect(setsOf(row).single['distance_km'], 5.0, reason: name);
      }
    });

    test('a distance-only cardio draft stores the km and no 0-second key; a '
        'minutes-only one for an unknown name is stored timed, as before',
        () async {
      final far = cardio('Walking', km: 4);
      final set = draftExerciseSets(far).single;
      expect(set.durationSec, isNull);
      expect(set.distanceKm, 4.0);
      expect(draftLoggingTypeHint(far), 'distance');
      expect((await write(far)).success, isTrue);
      expect(setsOf(onlyRow()).single.containsKey('duration_sec'), isFalse);
      expect(setsOf(onlyRow()).single['distance_km'], 4.0);

      await clearLogs();
      final timed = cardio('Walking', mins: 20);
      expect(draftLoggingTypeHint(timed), isNull);
      expect((await write(timed)).success, isTrue);
      expect(onlyRow()['logging_type'], 'timed');
      expect(draftLoggingTypeHint(cardio('Walking', mins: 20, km: 2)), 'cardio');
      expect(draftLoggingTypeHint(lift('Row', [DraftSet(distanceKm: 2)])),
          isNull);
    });

    test('361 minutes and 301 km are refused in the sentences the card shows '
        '(minutes, not the 6-hour line); the issue has no row', () {
      final long = draftBoundsError(cardio('Treadmill Run', mins: 361));
      expect(long?.message, kSetMinutesMaxMessage);
      expect(long?.setIndex, isNull);
      expect(draftBoundsError(cardio('Treadmill Run', mins: 360)), isNull);
      final far = draftBoundsError(cardio('Treadmill Run', mins: 30, km: 301));
      expect(far?.message, kSetKmMaxMessage);
      expect(far?.setIndex, isNull);
      expect(draftBoundsError(cardio('Treadmill Run', mins: 30, km: 300)),
          isNull);
      // Nothing to write is not a bounds error (the OI-361 path owns it).
      expect(draftBoundsError(cardio('Treadmill Run')), isNull);
    });

    test('a non-cardio set passes its distance only when it already carries; '
        'a distance alone still makes no set (OI-361)', () {
      final carried = lift('Farmers Carry',
          [DraftSet(weightKg: 40, reps: 2, distanceKm: 0.1)]);
      expect(draftExerciseSets(carried).single.distanceKm, 0.1);
      final alone = lift('Row', [DraftSet(distanceKm: 2)]);
      expect(draftExerciseSets(alone), isEmpty);
      expect(draftHasLoggableSet(WorkoutDraft(
          id: 'w', exercises: [alone], date: DateTime.now())), isFalse);
      // A set's own duration and distance go through the rule.
      expect(
          draftBoundsError(lift('Walking', [DraftSet(durationSecs: 21601)],
                  type: 'timed'))
              ?.message,
          kSetSecondsMaxMessage);
      expect(
          draftBoundsError(lift('Walking',
                  [DraftSet(durationSecs: 60, distanceKm: 301)], type: 'timed'))
              ?.message,
          kSetKmMaxMessage);
    });

    test('a set without its library type\'s own field is refused by its row: '
        'a weight-only set on a rep exercise, reps on a timed one, and a '
        'cardio-labelled draft of a rep exercise', () async {
      final weightOnly =
          draftBoundsError(lift('Bench Press', [DraftSet(), DraftSet(weightKg: 40)]));
      expect(weightOnly?.setIndex, 1);
      expect(weightOnly?.message, 'Bench Press is logged by reps. Give the reps.');
      final repsOnTimed = draftBoundsError(
          lift('Plank', [DraftSet(reps: 30)], type: 'bodyweight_reps'));
      expect(repsOnTimed?.setIndex, 0);
      expect(repsOnTimed?.message, 'Plank is logged by time. Give a duration.');
      final cardioLabel = draftBoundsError(cardio('Bench Press', mins: 30));
      expect(cardioLabel?.setIndex, isNull);
      expect(cardioLabel?.message, 'Bench Press is logged by reps. Give the reps.');
      // B-pass F2: a name nothing knew is judged by the row today already
      // holds for it.
      // The same shapes on a name the library does not know ask nothing.
      expect(draftBoundsError(lift('Curl', [DraftSet(weightKg: 12)])), isNull);
      await WorkoutWriteService.instance.logExercise(
        date: nowWall(),
        exerciseName: 'Curl',
        sets: [ExerciseSet(weightKg: 12, reps: 8)],
        source: WriteSource.aiCoach,
      );
      expect(draftBoundsError(lift('Curl', [DraftSet(weightKg: 12)]))?.message,
          'Curl is logged by reps. Give the reps.');
      expect(
          draftBoundsError(lift('Curl', [DraftSet(durationSecs: 60)],
                  type: 'timed'))
              ?.message,
          'Curl is logged by reps. Give the reps.',
          reason: 'a timed set would be appended to the stored rep row empty');
      expect(draftBoundsError(lift('Bench Press', [DraftSet(weightKg: 40, reps: 8)])),
          isNull);
      expect(draftBoundsError(lift('Plank', [DraftSet(durationSecs: 45)], type: 'timed')),
          isNull);
    });
  });
}
