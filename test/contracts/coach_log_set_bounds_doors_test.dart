// OI-604 (rule 25): the coach's doors hold the app's one logging rule
// (`logSetBoundsError`, lib/features/train/services/log_exercise_logic.dart).
// The dispatcher's log_set branch and the tag draft's helper, with real Hive
// and the real writer; and the two repository name doors.
//
// Mutants: the dispatcher's check removed; the helper fed `exercise.sets`
// (blank rows counted); the helper given the row's type; upper bounds applied
// to a 0 value.
// ignore_for_file: invalid_use_of_visible_for_testing_member
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/services/conversational_log_handler.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_dispatcher.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/log_exercise_logic.dart';

import '../helpers/hive_test_setup.dart';

final _refProvider = Provider<Ref>((ref) => ref);

void main() {
  group('draftBoundsError (pure)', () {
    DraftExercise ex(List<DraftSet> sets, {String type = 'weight_reps'}) =>
        DraftExercise(name: 'Bench Press', loggingType: type, sets: sets);

    test('a set inside the rule is fine, at the edges too', () {
      expect(draftBoundsError(ex([DraftSet(weightKg: 500, reps: 60)])), isNull);
      expect(draftBoundsError(ex([DraftSet(weightKg: 40)])), isNull,
          reason: 'a weight-only set passes the BOUNDS (reps 0 is not passed); '
              'for a name the library knows as a rep exercise the type-field '
              'check then refuses it (OI-693; the library is empty here)');
      expect(draftBoundsError(ex([DraftSet(reps: 15)], type: 'bodyweight_reps')),
          isNull);
    });

    test('above the rule: the set is named by its row, blanks counted', () {
      final w = draftBoundsError(
          ex([DraftSet(), DraftSet(weightKg: 600, reps: 8)]));
      expect(w?.setIndex, 1);
      expect(w?.message, kWeightTooHighMessage);
      final r = draftBoundsError(ex([DraftSet(weightKg: 40, reps: 61)]));
      expect(r?.setIndex, 0);
      expect(r?.message, kRepsTooHighMessage);
    });

    test('no type label skips the bounds (the writer resolves the type from '
        'the library, not from the model\'s word); cardio has no set values',
        () {
      expect(
          draftBoundsError(
                  ex([DraftSet(weightKg: 600, reps: 8)], type: 'strength'))
              ?.message,
          kWeightTooHighMessage);
      expect(
          draftBoundsError(
                  ex([DraftSet(weightKg: 40, reps: 61)], type: 'distance'))
              ?.message,
          kRepsTooHighMessage);
      // B-pass dd7ec5413 finding 2: a weight exercise the model labelled
      // `timed` is stored by the writer with its reps and weight.
      expect(
          draftBoundsError(ex([DraftSet(reps: 500, weightKg: 900)],
                  type: 'timed'))
              ?.message,
          kWeightTooHighMessage);
      expect(
          draftBoundsError(
                  ex([DraftSet(reps: 90, durationSecs: 60)], type: 'timed'))
              ?.message,
          kRepsTooHighMessage);
      expect(
          draftBoundsError(ex([DraftSet(durationSecs: 60)], type: 'timed')),
          isNull,
          reason: 'a timed set with only a duration carries nothing to bound');
      for (final t in [
        'weight_reps', 'bodyweight_reps', 'weighted_bodyweight', 'timed',
        'distance', 'strength',
      ]) {
        expect(
            draftBoundsError(ex([DraftSet(weightKg: 600, reps: 8)], type: t))
                ?.message,
            kWeightTooHighMessage,
            reason: t);
        expect(draftBoundsError(ex([DraftSet(weightKg: 60, reps: 8)], type: t)),
            isNull,
            reason: t);
      }
      expect(
          draftBoundsError(DraftExercise(
              name: 'Run', loggingType: 'cardio', sets: [], durationMins: 30)),
          isNull);
    });

    test('a negative value stays with the writer and the card\'s own text', () {
      expect(draftBoundsError(ex([DraftSet(weightKg: -5, reps: 8)])), isNull);
    });

    test('no set to write is not a bounds error (the OI-361 path owns it); '
        'draftHasConfirmableSet needs one exercise a CONFIRM would write', () {
      expect(draftBoundsError(ex([])), isNull);
      expect(draftBoundsError(ex([DraftSet(), DraftSet()])), isNull);
      WorkoutDraft d(List<DraftExercise> e) =>
          WorkoutDraft(id: 'w', exercises: e, date: DateTime.now());
      final over = ex([DraftSet(weightKg: 600, reps: 8)]);
      final good = ex([DraftSet(weightKg: 60, reps: 8)]);
      expect(draftHasConfirmableSet(d([over])), isFalse);
      expect(draftHasConfirmableSet(d([ex([])])), isFalse);
      expect(draftHasConfirmableSet(d([over, ex([])])), isFalse);
      expect(draftHasConfirmableSet(d([over, good])), isTrue);
    });

    test('more than 20 written sets: no row to name; blank rows do not count',
        () {
      final many = draftBoundsError(
          ex([for (var i = 0; i < 21; i++) DraftSet(weightKg: 40, reps: 8)]));
      expect(many?.setIndex, isNull);
      expect(many?.message, kSetsTooManyMessage);
      expect(
          draftBoundsError(ex([
            for (var i = 0; i < 20; i++) DraftSet(weightKg: 40, reps: 8),
            DraftSet(),
            DraftSet(),
          ])),
          isNull);
      expect(
          draftBoundsError(ex(
              [for (var i = 0; i < 21; i++) DraftSet(durationSecs: 30)],
              type: 'timed'))
              ?.message,
          kSetsTooManyMessage);
    });
  });

  group('with Hive', () {
    late Directory tempDir;
    setUp(() async {
      tempDir = await setUpHiveForTests();
      SyncService.pausedForSimulation = true;
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    });
    tearDown(() async {
      SyncService.pausedForSimulation = false;
      HiveUserSession.debugCurrentUidResolverForTests = null;
      await tearDownHiveForTests(tempDir);
    });

    var n = 0;
    Future<ToolExecutionResult> logSet(
        {required num weightKg, required int reps, required int sets}) {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      return ToolDispatcher.instance.execute(
          c.read(_refProvider),
          ToolIntent(
            id: 'bounds_${n++}',
            type: 'log_set',
            payload: {
              'exerciseId': 'Bench Press',
              'weightKg': weightKg,
              'reps': reps,
              'sets': sets,
              'date': istDateStr(nowWall()),
            },
            confirmationClass: ConfirmationClass.trivial,
            previewSummary: 'p',
            createdAt: DateTime.now(),
          ));
    }

    bool anyExlog() => HiveService.instance.workoutBox.keys
        .any((k) => k.toString().startsWith('exlog_'));

    test('the dispatcher refuses a log_set past the rule, with the rule\'s '
        'message, and writes nothing', () async {
      final cases = <(num, int, int, String)>[
        (80, 61, 3, kRepsTooHighMessage),
        (80, 0, 3, kRepsTooLowMessage),
        (500.5, 8, 3, kWeightTooHighMessage),
        (-1, 8, 3, kWeightNegativeMessage),
        (80, 8, 21, kSetsTooManyMessage),
        (80, 8, 0, kSetsTooFewMessage),
      ];
      for (final (w, r, s, message) in cases) {
        final res = await logSet(weightKg: w, reps: r, sets: s);
        expect(res.success, isFalse, reason: '$w $r $s');
        expect(res.errorMessage, message);
        expect(anyExlog(), isFalse, reason: '$w $r $s');
      }
    });

    test('the dispatcher writes a log_set at the edges of the rule', () async {
      final res = await logSet(weightKg: 500, reps: 60, sets: 20);
      expect(res.success, isTrue, reason: '${res.errorMessage}');
      expect(anyExlog(), isTrue);
    });

    test('createCustomExercise and createTemplate refuse a name with the '
        'rule\'s message', () async {
      final repo = WorkoutRepository.instance;
      Future<String?> exercise(String name) async {
        try {
          await repo.createCustomExercise(
              name: name, category: 'pull', loggingType: 'weight_reps');
          return null;
        } on CreateCustomExerciseException catch (e) {
          return e.message;
        }
      }

      Future<String?> template(String name) async {
        try {
          await repo.createTemplate(name: name, days: const []);
          return null;
        } on CreateTemplateException catch (e) {
          return e.message;
        }
      }

      expect(await exercise('   '), 'Exercise name cannot be empty.');
      expect(await exercise('x' * 61),
          'Exercise name must be 60 characters or less.');
      expect(await template(''), 'Template name cannot be empty.');
      expect(await template(' ${'x' * 61} '),
          'Template name must be 60 characters or less.');
      // A name inside the rule passes the name check (the next check answers).
      expect(await template('x' * 60), 'Template must contain at least one day.');
    });
  });
}
