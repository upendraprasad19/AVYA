// number-field 3c-2c (diagnose 5c9e1a): the edit-workout-log sheet's number
// boxes. A CHANGED box that is not a number refuses the row (it saved as 0,
// the set map dropped it, and the sheet said "Workout log updated"); a
// changed per-set reps above 60 refuses it with the live path's sentence; an
// UNCHANGED box writes its stored value, so a 22.679 kg shown as "22.68"
// survives a save of another field and a legacy reps of 75 never blocks one.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/set_log_copy.dart';
import 'package:icanbefitter/features/train/services/log_exercise_logic.dart';
import 'package:icanbefitter/features/train/widgets/edit_workout_log_sheet.dart';

EditLogExerciseRow perSet(String type, List<Map<String, dynamic>> sets) =>
    EditLogExerciseRow.fromLog('exlog_x', {
      'exercise_name': 'X',
      'logging_type': type,
      'sets': sets,
    });

Map<String, dynamic> set0(Map<String, dynamic> updates) =>
    (updates['sets_detail'] as List).first as Map<String, dynamic>;

void main() {
  group('unchanged boxes write the stored value (P2-11)', () {
    test('22.679 kg kept on a reps-only edit; the box shows 22.68', () {
      final row = perSet('weight_reps', [
        {'set_number': 1, 'weight_kg': 22.679, 'reps': 8},
      ]);
      expect(row.setRows[0].weightCtrl.text, '22.68');
      row.setRows[0].repsCtrl.text = '9';
      final r = editSheetUpdatesFor(row);
      expect(r.errorCode, isNull);
      expect(set0(r.updates)['weight_kg'], 22.679);
      expect(set0(r.updates)['reps'], 9);
      expect(r.updates['weight_kg'], 22.679);
    });

    test('5.123 km kept on a minutes-only edit; the box shows 5.12', () {
      final row = perSet('cardio', [
        {'set_number': 1, 'duration_sec': 750, 'distance_km': 5.123},
      ]);
      expect(row.setRows[0].distanceCtrl.text, '5.12');
      row.setRows[0].durationCtrl.text = '13';
      final r = editSheetUpdatesFor(row);
      expect(r.errorCode, isNull);
      expect(set0(r.updates)['distance_km'], 5.123);
      expect(set0(r.updates)['duration_seconds'], 780);
    });

    test('a changed weight box is read as typed (62.5)', () {
      final row = perSet('weight_reps', [
        {'set_number': 1, 'weight_kg': 22.679, 'reps': 8},
      ]);
      row.setRows[0].weightCtrl.text = '62.5';
      expect(set0(editSheetUpdatesFor(row).updates)['weight_kg'], 62.5);
    });

    // Discriminates only because the prefill moved to
    // formatWeightDisplayValue in the same PR (62.125 shows "62.13").
    test('an aggregate row keeps 62.125 kg on a sets-only edit', () {
      final row = EditLogExerciseRow.fromLog('exlog_x', {
        'exercise_name': 'X',
        'logging_type': 'weight_reps',
        'sets_completed': 3,
        'reps_completed': 24,
        'weight_kg': 62.125,
      });
      expect(row.hasPerSetData, isFalse);
      expect(row.weightCtrl.text, '62.13');
      row.setsCtrl.text = '4';
      final r = editSheetUpdatesFor(row);
      expect(r.errorCode, isNull);
      expect(r.updates['weight_kg'], 62.125);
      expect(r.updates['sets_completed'], 4);
      expect(r.updates['reps_completed'], 24);
    });
  });

  group('a changed box that is not a number refuses the row', () {
    test("a lone '.' in a weight box: number_unreadable", () {
      final row = perSet('weight_reps', [
        {'set_number': 1, 'weight_kg': 60, 'reps': 8},
      ]);
      row.setRows[0].weightCtrl.text = '.';
      expect(editSheetUpdatesFor(row).errorCode, kNumberUnreadableCode);
    });

    test("'-5' left by a deletion in an aggregate box: number_unreadable",
        () {
      final row = EditLogExerciseRow.fromLog('exlog_x', {
        'exercise_name': 'X',
        'logging_type': 'weight_reps',
        'sets_completed': 3,
        'reps_completed': 24,
        'weight_kg': 60,
      });
      row.weightCtrl.text = '-5';
      expect(editSheetUpdatesFor(row).errorCode, kNumberUnreadableCode);
    });

    test('a cardio minutes box keeps minutes_format, checked first (P2-9)',
        () {
      final row = perSet('cardio', [
        {'set_number': 1, 'duration_sec': 750, 'distance_km': 5},
      ]);
      row.setRows[0].durationCtrl.text = '.';
      row.setRows[0].distanceCtrl.text = '.';
      expect(editSheetUpdatesFor(row).errorCode, kMinutesFormatCode);
      row.setRows[0].durationCtrl.text = '12.5';
      expect(editSheetUpdatesFor(row).errorCode, kNumberUnreadableCode);
    });

    test('a blank changed box is not an error (it clears, as before)', () {
      final row = perSet('weight_reps', [
        {'set_number': 1, 'weight_kg': 60, 'reps': 8},
      ]);
      row.setRows[0].repsCtrl.text = '';
      final r = editSheetUpdatesFor(row);
      expect(r.errorCode, isNull);
      expect(set0(r.updates).containsKey('reps'), isFalse);
    });
  });

  group('per-set reps above 60 (repsAboveCeiling)', () {
    test('a changed 61 refuses; 60 saves', () {
      final row = perSet('bodyweight_reps', [
        {'set_number': 1, 'reps': 12},
      ]);
      row.setRows[0].repsCtrl.text = '61';
      expect(editSheetUpdatesFor(row).errorCode, kRepsAboveMaxCode);
      row.setRows[0].repsCtrl.text = '60';
      expect(editSheetUpdatesFor(row).errorCode, isNull);
    });

    test('a legacy 75 that is not touched never blocks a weight edit', () {
      final row = perSet('weight_reps', [
        {'set_number': 1, 'weight_kg': 20, 'reps': 75},
      ]);
      row.setRows[0].weightCtrl.text = '22.5';
      final r = editSheetUpdatesFor(row);
      expect(r.errorCode, isNull);
      expect(set0(r.updates)['reps'], 75);
    });

    test('an aggregate Total Reps of 120 is a day total, never refused', () {
      final row = EditLogExerciseRow.fromLog('exlog_x', {
        'exercise_name': 'X',
        'logging_type': 'bodyweight_reps',
        'sets_completed': 4,
        'reps_completed': 80,
      });
      row.repsCtrl.text = '120';
      final r = editSheetUpdatesFor(row);
      expect(r.errorCode, isNull);
      expect(r.updates['reps_completed'], 120);
    });

    test('repsAboveCeiling: rep-counting types only, above 60 only', () {
      for (final t in ['weight_reps', 'bodyweight_reps', 'weighted_bodyweight']) {
        expect(repsAboveCeiling('61', t), isTrue, reason: t);
        expect(repsAboveCeiling('60', t), isFalse, reason: t);
        expect(repsAboveCeiling('', t), isFalse, reason: t);
        expect(repsAboveCeiling('0', t), isFalse, reason: t);
      }
      for (final t in ['timed', 'cardio', 'distance']) {
        expect(repsAboveCeiling('61', t), isFalse, reason: t);
      }
    });

    test('the live validator refuses the same 61 with the same sentence', () {
      final v = validateSetInputs(
          loggingType: 'bodyweight_reps', repsText: '61');
      expect(v.isOk, isFalse);
      expect(v.message, kRepsTooHighMessage);
      expect(
          validateSetInputs(loggingType: 'bodyweight_reps', repsText: '60')
              .isOk,
          isTrue);
    });
  });

  group('OI-604: a changed weight box above 500 kg', () {
    test('refused with its own code; 500 saves', () {
      final row = perSet('weight_reps', [
        {'set_number': 1, 'weight_kg': 60, 'reps': 8},
      ]);
      row.setRows[0].weightCtrl.text = '501';
      expect(editSheetUpdatesFor(row).errorCode, kWeightAboveMaxCode);
      row.setRows[0].weightCtrl.text = '500';
      final ok = editSheetUpdatesFor(row);
      expect(ok.errorCode, isNull);
      expect(set0(ok.updates)['weight_kg'], 500);
    });

    test('an UNCHANGED stored 600 kg never blocks a reps edit', () {
      final row = perSet('weight_reps', [
        {'set_number': 1, 'weight_kg': 600, 'reps': 8},
      ]);
      row.setRows[0].repsCtrl.text = '9';
      final r = editSheetUpdatesFor(row);
      expect(r.errorCode, isNull);
      expect(set0(r.updates)['weight_kg'], 600);
    });

    test('reps above 60 wins over weight above 500 (first refusal)', () {
      final row = perSet('weight_reps', [
        {'set_number': 1, 'weight_kg': 60, 'reps': 8},
      ]);
      row.setRows[0].weightCtrl.text = '501';
      row.setRows[0].repsCtrl.text = '61';
      expect(editSheetUpdatesFor(row).errorCode, kRepsAboveMaxCode);
    });

    test('a changed weight on a type that carries no weight is never refused',
        () {
      // B-pass 337815f99 finding 5: the row's own type decides, not "any".
      final row = perSet('timed', [
        {'set_number': 1, 'duration_sec': 60, 'weight_kg': 5},
      ]);
      row.setRows[0].weightCtrl.text = '600';
      expect(editSheetUpdatesFor(row).errorCode, isNull);
    });

    EditLogExerciseRow aggregate() => EditLogExerciseRow.fromLog('exlog_x', {
          'exercise_name': 'X',
          'logging_type': 'weight_reps',
          'sets_completed': 3,
          'reps_completed': 24,
          'weight_kg': 60,
        });

    test('aggregate row: a changed weight above 500 kg is refused', () {
      final row = aggregate();
      expect(row.hasPerSetData, isFalse);
      row.weightCtrl.text = '9000';
      expect(editSheetUpdatesFor(row).errorCode, kWeightAboveMaxCode);
      row.weightCtrl.text = '500';
      expect(editSheetUpdatesFor(row).errorCode, isNull);
    });

    test('aggregate row: a changed Sets box above 20 is refused; 20 saves', () {
      final row = aggregate();
      row.setsCtrl.text = '21';
      expect(editSheetUpdatesFor(row).errorCode, kSetsAboveMaxCode);
      row.setsCtrl.text = '20';
      final ok = editSheetUpdatesFor(row);
      expect(ok.errorCode, isNull);
      expect(ok.updates['sets_completed'], 20);
    });

    test('aggregate row: a changed Sets box of 0 is never answered with the '
        '"at most 20" code (B-pass dd7ec5413: the rule gained a lower bound; '
        'this legacy row keeps what it did)', () {
      final row = aggregate();
      row.setsCtrl.text = '0';
      expect(editSheetUpdatesFor(row).errorCode, isNot(kSetsAboveMaxCode));
    });

    test('aggregate row: an UNCHANGED stored 30 sets and 600 kg never block',
        () {
      final row = EditLogExerciseRow.fromLog('exlog_x', {
        'exercise_name': 'X',
        'logging_type': 'weight_reps',
        'sets_completed': 30,
        'reps_completed': 240,
        'weight_kg': 600,
      });
      row.repsCtrl.text = '250';
      final r = editSheetUpdatesFor(row);
      expect(r.errorCode, isNull);
      expect(r.updates['sets_completed'], 30);
      expect(r.updates['weight_kg'], 600);
    });

    test('the copy carries the sets sentence', () {
      expect(
          toFailureCopy(kSetsAboveMaxCode,
              debug: false, setsTooManyMessage: kSetsTooManyMessage),
          'Not saved. $kSetsTooManyMessage');
      expect(toFailureCopy(kSetsAboveMaxCode, debug: false), kNotSavedGeneric);
      expect(
          partialSaveCopy(['Row'],
              firstCode: kSetsAboveMaxCode,
              setsTooManyMessage: kSetsTooManyMessage),
          'Partly saved. Not saved: Row. $kSetsTooManyMessage');
    });

    test('the copy carries the weight sentence', () {
      expect(
          toFailureCopy(kWeightAboveMaxCode,
              debug: false, weightTooHighMessage: kWeightTooHighMessage),
          'Not saved. $kWeightTooHighMessage');
      expect(toFailureCopy(kWeightAboveMaxCode, debug: false), kNotSavedGeneric);
      expect(
          partialSaveCopy(['Row'],
              firstCode: kWeightAboveMaxCode,
              weightTooHighMessage: kWeightTooHighMessage),
          'Partly saved. Not saved: Row. $kWeightTooHighMessage');
    });
  });

  group('copy for the two new codes', () {
    test('toFailureCopy', () {
      expect(toFailureCopy(kNumberUnreadableCode, debug: false),
          'Not saved. $kNumberUnreadableMessage');
      expect(
          toFailureCopy(kRepsAboveMaxCode,
              debug: false, repsTooHighMessage: kRepsTooHighMessage),
          'Not saved. $kRepsTooHighMessage');
      expect(toFailureCopy(kRepsAboveMaxCode, debug: false), kNotSavedGeneric,
          reason: 'no sentence passed: the generic line');
    });

    test('partialSaveCopy', () {
      expect(
          partialSaveCopy(['Row'], firstCode: kNumberUnreadableCode),
          'Partly saved. Not saved: Row. $kNumberUnreadableMessage');
      expect(
          partialSaveCopy(['Row'],
              firstCode: kRepsAboveMaxCode,
              repsTooHighMessage: kRepsTooHighMessage),
          'Partly saved. Not saved: Row. $kRepsTooHighMessage');
      expect(partialSaveCopy(['Row'], firstCode: kRepsAboveMaxCode),
          'Partly saved. Not saved: Row. Try again.');
    });
  });

  group('OI-760: a carry is edited in metres', () {
    test('per set: 40 m shown for 0.04 km; 50 typed is 0.05 km', () {
      final row = perSet('distance', [
        {'set_number': 1, 'distance_km': 0.04, 'weight_kg': 24},
        {'set_number': 2, 'distance_km': 0.0405, 'weight_kg': 24},
      ]);
      expect(row.setRows.map((r) => r.distanceCtrl.text), ['40', '41']);
      row.setRows[0].distanceCtrl.text = '50';
      final r = editSheetUpdatesFor(row);
      expect(r.errorCode, isNull);
      final sets = (r.updates['sets_detail'] as List).cast<Map>();
      expect(sets.map((s) => s['distance_km']), [0.05, 0.0405],
          reason: 'an untouched box keeps what is stored');
      expect(r.updates['distance_km'], closeTo(0.0905, 1e-9));
    });

    test('an old row without its sets', () {
      final row = EditLogExerciseRow.fromLog('exlog_x', {
        'exercise_name': 'X',
        'logging_type': 'distance',
        'distance_km': 0.12,
      });
      expect(row.hasPerSetData, isFalse);
      expect(row.distanceCtrl.text, '120');
      expect(editSheetUpdatesFor(row).updates['distance_km'], 0.12);
      row.distanceCtrl.text = '200';
      expect(editSheetUpdatesFor(row).updates['distance_km'], 0.2);
      row.distanceCtrl.text = '';
      expect(editSheetUpdatesFor(row).updates['distance_km'], isNull);
    });
  });

  group('B-pass folds', () {
    test('a positive km below 5 m never shows as "0" (Nit-1)', () {
      expect(editLogDecimalPrefill(0.004), '0.004');
      expect(editLogDecimalPrefill(22.679), '22.68');
      expect(editLogDecimalPrefill(60), '60');
      expect(editLogDecimalPrefill(0), '');
      final row = perSet('cardio', [
        {'set_number': 1, 'duration_sec': 600, 'distance_km': 0.004},
      ]);
      expect(row.setRows[0].distanceCtrl.text, '0.004');
      row.setRows[0].durationCtrl.text = '11';
      expect(set0(editSheetUpdatesFor(row).updates)['distance_km'], 0.004);
    });

    test('the first failed row is recorded as one unit (Nit-3)', () {
      final f = EditSheetFirstFailure()
        ..record(code: null, type: 'timed', raw: 'PGRST002')
        ..record(code: kMinutesFormatCode, type: 'cardio');
      expect(f.code, isNull);
      expect(f.type, 'timed');
      expect(f.raw, 'PGRST002');
      final g = EditSheetFirstFailure()
        ..record(code: kRepsAboveMaxCode, type: 'weight_reps')
        ..record(code: 'db_down', type: 'cardio', raw: 'x');
      expect((g.code, g.type, g.raw), (kRepsAboveMaxCode, 'weight_reps', null));
    });
  });
}
