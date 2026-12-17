// OI-604, coach and app use one rule (root CLAUDE.md §4.4 rule 25): the bounds
// of one logged set. The fixture
// `supabase/functions/_shared/testdata/log_set_bounds_fixture.json` is read
// here through the app's own `logSetBoundsError` and by
// supabase/functions/_shared/log_set_bounds_test.ts through the server port
// and the coach's `logSet` tool schema.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/services/log_exercise_logic.dart';

const _fixturePath =
    'supabase/functions/_shared/testdata/log_set_bounds_fixture.json';

void main() {
  final fixture =
      jsonDecode(File(_fixturePath).readAsStringSync()) as Map<String, dynamic>;
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();

  test('the app\'s numbers are the fixture\'s', () {
    expect(fixture['constants'], {
      'repsMin': kLogRepsMin,
      'repsMax': kLogRepsMax,
      'weightMaxKg': kLogWeightMaxKg,
      'setsMax': kLogSetsMax,
      'setsMin': kLogSetsMin,
    });
  });

  test('the fixture is not empty and holds both outcomes', () {
    expect(cases.length, greaterThanOrEqualTo(20));
    expect(cases.where((c) => c['error'] == null), isNotEmpty);
    expect(cases.where((c) => c['error'] != null), isNotEmpty);
  });

  for (final c in cases) {
    test('logSetBoundsError: ${c['name']}', () {
      expect(
        logSetBoundsError(
          weightKg: (c['weightKg'] as num?)?.toDouble(),
          reps: (c['reps'] as num?)?.toInt(),
          sets: (c['sets'] as num?)?.toInt(),
          loggingType: c['loggingType'] as String?,
        ),
        c['error'],
      );
    });
  }

  test('the reps sentence is the one Train already shows', () {
    expect(logSetBoundsError(reps: 61), kRepsTooHighMessage);
  });

  group('the doors use the rule', () {
    test('Train live: 501 kg is refused as a weight to fix, 500 passes', () {
      final bad = validateSetInputs(
          loggingType: 'weight_reps', weightText: '501', repsText: '8');
      expect(bad.isOk, isFalse);
      expect(bad.field, SetField.weight);
      expect(bad.kind, SetFailureKind.outOfRange);
      expect(bad.message, kWeightTooHighMessage);
      expect(
          validateSetInputs(
                  loggingType: 'weight_reps', weightText: '500', repsText: '8')
              .isOk,
          isTrue);
    });

    test('Train live: an added load above 500 kg is refused, blank passes', () {
      expect(
          validateSetInputs(
                  loggingType: 'weighted_bodyweight',
                  weightText: '500.5',
                  repsText: '8')
              .message,
          kWeightTooHighMessage);
      expect(
          validateSetInputs(loggingType: 'weighted_bodyweight', repsText: '8')
              .isOk,
          isTrue);
    });

    test('canAddSet: up to the ceiling, not past it', () {
      expect(canAddSet(kLogSetsMax - 1), isTrue);
      expect(canAddSet(kLogSetsMax), isFalse);
      expect(canAddSet(kLogSetsMax + 1), isFalse);
    });

    test('weightAboveCeiling: only weight-carrying types and a null type', () {
      expect(weightAboveCeiling(501, 'weight_reps'), isTrue);
      expect(weightAboveCeiling(501, null), isTrue);
      expect(weightAboveCeiling(500, 'weight_reps'), isFalse);
      expect(weightAboveCeiling(501, 'bodyweight_reps'), isFalse);
      expect(weightAboveCeiling(501, 'timed'), isFalse);
    });
  });
}
