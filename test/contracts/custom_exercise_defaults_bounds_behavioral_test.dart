// number-field 3c-2d (diagnose 9b4f2e): a custom exercise's defaults keep the
// coach's bounds (rule 25, kCustomExerciseDefaultBounds; the parity with the
// coach tool's schema is custom_exercise_bounds_parity_test.dart).
//
// Writer: WorkoutRepository.createCustomExercise (the one create door, sheet
//         and coach) refuses out-of-range defaults with invalid_input.
// Sheet:  customExerciseDefaultsError checks CHANGED fields only (a legacy
//         row with 12 stored sets saves when only its sharing changes);
//         customRepsTextError reads the reps text as the user left it.
// Readers of default_reps (planTopReps / planRepsPrefill on the logging
// path, SessionBudget.longEffortWorkSeconds on the budget path) get the same
// answers for every value the bounds accept.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/custom_exercise_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/log_exercise_logic.dart';
import 'package:icanbefitter/features/train/widgets/create_custom_exercise_sheet.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/session_budget.dart';

import '../helpers/hive_test_setup.dart';

TextEditingValue _v(String t) =>
    TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));

String _type(String old, String typed) => const CustomRepsInputFormatter()
    .formatEditUpdate(_v(old), _v(typed))
    .text;

void main() {
  group('customRepsTextError', () {
    test('blank, N and N-M within 1..60 with M >= N are fine', () {
      for (final t in [null, '', '  ', '1', '10', '60', '8-12', '12-12', '1-60']) {
        expect(customRepsTextError(t), isNull, reason: '$t');
      }
    });
    test('out of range, reversed or not a number is the bound message', () {
      for (final t in ['0', '61', '12-8', '0-5', '8-61', '100', '8-', 'AMRAP', '8 to 12', '-5']) {
        expect(customRepsTextError(t), kCustomRepsBoundMessage, reason: t);
      }
    });
  });

  group('customExerciseDefaultsError', () {
    test('create (empty old map): each bound, inclusive', () {
      Map<String, dynamic> d(int sets, {String? reps, int? secs}) => {
            'default_sets': sets,
            'default_reps': ?reps,
            'default_duration_seconds': ?secs,
          };
      expect(customExerciseDefaultsError(const {}, d(1, reps: '10')), isNull);
      expect(customExerciseDefaultsError(const {}, d(10, reps: '10')), isNull);
      expect(customExerciseDefaultsError(const {}, d(0)), kCustomSetsBoundMessage);
      expect(customExerciseDefaultsError(const {}, d(11)), kCustomSetsBoundMessage);
      expect(customExerciseDefaultsError(const {}, d(3, reps: '61')),
          kCustomRepsBoundMessage);
      expect(customExerciseDefaultsError(const {}, d(3, secs: 5)), isNull);
      expect(customExerciseDefaultsError(const {}, d(3, secs: 3600)), isNull);
      expect(customExerciseDefaultsError(const {}, d(3, secs: 4)),
          kCustomDurationBoundMessage);
      expect(customExerciseDefaultsError(const {}, d(3, secs: 3601)),
          kCustomDurationBoundMessage);
    });

    test('edit: an unchanged legacy value never blocks', () {
      final old = {
        'default_sets': 12,
        'default_reps': 'AMRAP',
        'default_duration_secs': 7200,
      };
      expect(
          customExerciseDefaultsError(old, {
            'default_sets': 12,
            'default_reps': 'AMRAP',
            'default_duration_seconds': 7200,
          }),
          isNull,
          reason: 'nothing changed; the cloud twin key counts as the old value');
      expect(customExerciseDefaultsError(old, {'default_sets': 11}),
          kCustomSetsBoundMessage,
          reason: 'a changed field is checked');
      expect(customExerciseDefaultsError(old, {'default_reps': ''}), isNull,
          reason: 'blank reps are fine (the default)');
      expect(customExerciseDefaultsError(old, {'default_duration_seconds': 3601}),
          kCustomDurationBoundMessage);
      expect(customExerciseDefaultsError({'default_reps': '80'}, {'default_reps': '70'}),
          kCustomRepsBoundMessage,
          reason: 'OI-689: a changed legacy 61-100 is checked against 60');
      expect(customExerciseDefaultsError({'default_reps': '80'}, {'default_reps': '80'}),
          isNull,
          reason: 'OI-689: a legacy 80 left alone still saves');
      expect(
          customExerciseDefaultsError(
              {'default_reps': ' AMRAP '}, {'default_reps': 'AMRAP'}),
          isNull,
          reason: 'B-pass nit 3: the sheet trims; a padded legacy text left '
              'alone is not a change');
    });
  });

  group('CustomRepsInputFormatter: refused, never cut', () {
    test('N, N- and N-M while typing; 2 digits each (OI-689)', () {
      expect(_type('', '8'), '8');
      expect(_type('8', '8-'), '8-');
      expect(_type('8-', '8-12'), '8-12');
      expect(_type('10', '100'), '10');
      expect(_type('', '123'), '');
      expect(_type('8-12', '8-120'), '8-12');
      expect(_type('100', '1000'), '100',
          reason: 'a legacy 3-digit value keeps its own count, no more');
      expect(_type('8-100', '8-1000'), '8-100');
      expect(_type('8-120', '8-1200'), '8-120');
      expect(_type('8', '8a'), '8');
      expect(_type('', '-'), '');
      expect(_type('8-12', '8-12-'), '8-12');
      expect(_type('8', '8 '), '8');
    });
    test('a legacy text can be backspaced away, and is never stricter', () {
      expect(_type('AMRAP', 'AMRA'), 'AMRA');
      expect(_type('8 to 12', '8 to 1'), '8 to 1');
      expect(_type('8 to 12', '8 to 12x'), '8 to 12');
      expect(_type('80', '8'), '8', reason: 'a legacy 80 backspaces');
      expect(_type('100', '10'), '10');
      expect(_type('1000', '1001'), '1001',
          reason: 'a legacy 4-digit value keeps its own digit count');
    });
  });

  group('readers get the same answers for accepted values', () {
    test('8-12 and 100', () {
      expect(planTopReps('8-12'), 12);
      expect(planTopReps('100'), 100);
      expect(planRepsPrefill('8-12'), 10);
      expect(planRepsPrefill('100'), 100);
      for (final r in ['8-12', '100']) {
        expect(
            SessionBudget.longEffortWorkSeconds(
                loggingType: 'weight_reps', reps: r),
            isNull,
            reason: 'a rep-based default never prices as a long effort');
      }
    });
  });

  group('the writer refuses for every door', () {
    late Directory tempDir;
    setUp(() async {
      tempDir = await setUpHiveForTests();
      await HiveService.instance.exerciseBox.clear();
      await HiveService.instance.customBox.clear();
    });
    tearDown(() => tearDownHiveForTests(tempDir));

    Future<CreateCustomExerciseException?> create(
        {int sets = 3, String? reps, int? secs}) async {
      try {
        await WorkoutRepository.instance.createCustomExercise(
          name: 'Bound Probe ${DateTime.now().microsecondsSinceEpoch}',
          category: 'Push',
          loggingType: secs == null ? 'weight_reps' : 'timed',
          defaultSets: sets,
          defaultReps: reps,
          defaultDurationSeconds: secs,
        );
        return null;
      } on CreateCustomExerciseException catch (e) {
        return e;
      }
    }

    test('11 sets, 61 reps, 12-8, 3601 s: invalid_input, nothing stored',
        () async {
      for (final (sets, reps, secs, msg) in [
        (11, '10', null, kCustomSetsBoundMessage),
        (3, '61', null, kCustomRepsBoundMessage),
        (3, '12-8', null, kCustomRepsBoundMessage),
        (3, null, 3601, kCustomDurationBoundMessage),
      ]) {
        final e = await create(sets: sets, reps: reps, secs: secs);
        expect(e?.code, 'invalid_input', reason: '$sets $reps $secs');
        expect(e?.message, msg);
      }
      expect(HiveService.instance.customBox.isEmpty, isTrue);
    });

    test('the edges and a range save', () async {
      expect(await create(sets: 10, reps: '8-12'), isNull);
      expect(await create(sets: 1, reps: '60'), isNull);
      expect(await create(secs: 3600), isNull);
      expect(await create(secs: 5), isNull);
      final stored = HiveService.instance.customBox.values
          .whereType<Map>()
          .map((m) => m['default_reps'])
          .whereType<String>()
          .toSet();
      expect(stored, {'8-12', '60'});
    });
  });
}
