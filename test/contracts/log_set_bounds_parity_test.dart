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
import 'package:icanbefitter/core/copy/set_log_copy.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart'
    show kMaxSetDistanceKm, kMaxSetDurationSec;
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
      'durationMaxSec': kMaxSetDurationSec,
      'distanceMaxKm': kMaxSetDistanceKm,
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
          durationSec: (c['durationSec'] as num?)?.toInt(),
          distanceKm: (c['distanceKm'] as num?)?.toDouble(),
          sets: (c['sets'] as num?)?.toInt(),
          loggingType: c['loggingType'] as String?,
        ),
        c['error'],
      );
    });
  }

  test('OI-693: the fixture holds duration and distance cases on both sides', () {
    final timed = cases
        .where((c) => c['durationSec'] != null || c['distanceKm'] != null)
        .toList();
    expect(timed.length, greaterThanOrEqualTo(20));
    for (final m in [
      null,
      kSetSecondsMaxMessage,
      kSetKmMaxMessage,
      kDurationNegativeMessage,
      kDistanceNegativeMessage,
    ]) {
      expect(timed.where((c) => c['error'] == m), isNotEmpty, reason: '$m');
    }
  });

  test('OI-760: the sentences about a distance name the one bound, each in its unit', () {
    final km = kMaxSetDistanceKm.round(), m = (kMaxSetDistanceKm * 1000).round();
    expect(kSetKmMaxMessage, 'Up to $km km per set.');
    expect(kSetMetresMaxMessage, 'Up to $m m per set.');
    expect(distanceMaxMessage('distance'), kSetMetresMaxMessage);
    expect(distanceMaxMessage('cardio'), kSetKmMaxMessage);
    const code = 'distance_out_of_range';
    expect(toFailureCopy(code, loggingType: 'distance'), 'Not saved: a set can be up to $m m.');
    expect(toFailureCopy(code), 'Not saved: a set can be up to $km km.');
    expect(partialSaveCopy(['Carry'], firstCode: code, loggingType: 'distance'), endsWith('A set can be up to $m m.'));
    expect(partialSaveCopy(['Run'], firstCode: code), endsWith('A set can be up to $km km.'));
  });

  test('OI-693: the three text helpers still mean "above the ceiling"', () {
    // Each compares the rule's answer to ITS max message, so a negative (which
    // the rule refuses in another sentence) is still "not too long".
    expect(timedSecondsTooLong('21600'), isFalse);
    expect(timedSecondsTooLong('21601'), isTrue);
    expect(timedSecondsTooLong('-5'), isFalse);
    expect(cardioMinutesTooLong('360'), isFalse);
    expect(cardioMinutesTooLong('360.1'), isTrue);
    expect(cardioMinutesTooLong('-5'), isFalse);
    expect(distanceTooFar('cardio', '300'), isFalse);
    expect(distanceTooFar('cardio', '300.1'), isTrue);
    expect(distanceTooFar('cardio', '-1'), isFalse);
    // Train's own validator answers a negative km as it did: not "too far".
    final v = validateSetInputs(
        loggingType: 'cardio', durationText: '30', distanceText: '-1');
    expect(v.message, isNot(kSetKmMaxMessage));
  });

  test('OI-693: a time or rep type must carry its own field', () {
    String? f(String? type, {int? reps, int? durationSec}) =>
        logSetTypeFieldError(
            name: 'X', type: type, reps: reps, durationSec: durationSec);
    expect(f('timed', reps: 30), 'X is logged by time. Give a duration.');
    expect(f('timed', durationSec: 0), 'X is logged by time. Give a duration.');
    expect(f('timed', durationSec: 45), isNull);
    for (final t in ['weight_reps', 'bodyweight_reps', 'weighted_bodyweight']) {
      expect(f(t, durationSec: 1800), 'X is logged by reps. Give the reps.');
      expect(f(t, reps: 0), 'X is logged by reps. Give the reps.');
      expect(f(t, reps: 8), isNull);
    }
    for (final t in <String?>['cardio', 'distance', null]) {
      expect(f(t), isNull, reason: '$t');
      expect(f(t, reps: 8), isNull, reason: '$t');
    }
  });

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
