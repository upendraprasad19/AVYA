// number-field 3c-0 (diagnose 7b3d9e): `planRepsPrefill` is the Train card's
// old `_parseRepsMidpoint`, moved so the coach's Log workout sheet uses the
// same rule. The Train card's `?? 8` keeps every old result.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/services/log_exercise_logic.dart';

void main() {
  test('a range is its midpoint; an unreadable end takes 8 / 12', () {
    expect(planRepsPrefill('8-12'), 10);
    expect(planRepsPrefill('5-8'), 7);
    expect(planRepsPrefill(' 8 - 12 '), 10);
    expect(planRepsPrefill('6-AMRAP'), 9);
    expect(planRepsPrefill('AMRAP-12'), 10);
  });
  test('a plain number is itself; other text is null (Train: ?? 8)', () {
    expect(planRepsPrefill('10'), 10);
    expect(planRepsPrefill('AMRAP'), isNull);
    expect(planRepsPrefill('30s'), isNull);
    expect(planRepsPrefill(''), isNull);
    expect(planRepsPrefill('AMRAP') ?? 8, 8);
  });
  test('trainPlanReps: the Train card\'s value, 8 for text with no number', () {
    expect(trainPlanReps('AMRAP'), 8);
    expect(trainPlanReps('30s'), 8);
    expect(trainPlanReps(''), 8);
    expect(trainPlanReps('8-12'), 10);
    expect(trainPlanReps('10'), 10);
  });
  test('the Train card reads reps only through trainPlanReps', () {
    final src = File('lib/features/train/screens/active_workout/exercise_card.dart')
        .readAsStringSync();
    expect(RegExp(r'trainPlanReps\(').allMatches(src).length, 3);
    expect(src.contains('planRepsPrefill('), isFalse,
        reason: 'a bare planRepsPrefill would need its own ?? 8');
  });
}
