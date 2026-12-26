// number-field 3c-2d (diagnose 9b4f2e), coach and app use one rule (root
// CLAUDE.md §4.4 rule 25): a custom exercise's default sets, reps and
// duration bounds. The coach tool states them in its zod schema
// (supabase/functions/_shared/tools/workout/createCustomExercise.ts); the app
// holds them once, in kCustomExerciseDefaultBounds
// (lib/core/services/custom_exercise_rules.dart), read by the
// create writer and the sheet. This test reads the .ts CODE (comments and
// string bodies blanked by tsCodeOnly), anchors on each field name, fails
// loudly when a field or its min / max is not found, and compares.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/custom_exercise_rules.dart';
import 'package:icanbefitter/features/train/services/log_exercise_logic.dart'
    show kLogRepsMax;

import '../helpers/ts_string_lexer.dart';

const _tool =
    'supabase/functions/_shared/tools/workout/createCustomExercise.ts';

/// The `min(..)` and `max(..)` of `<field>: z.number()...` in [code], read up
/// to the field's own end (the next `,` at depth 0 after `.optional()` or the
/// `.describe(`). Fails when the field or either bound is missing.
(int, int) boundsOf(String code, String field) {
  final start = RegExp('\\b$field\\s*:\\s*z\\.number\\(\\)').firstMatch(code);
  expect(start, isNotNull, reason: '$field: z.number() not found in $_tool');
  final tail = code.substring(start!.end);
  final end = tail.indexOf('.describe(');
  expect(end, greaterThan(0), reason: '$field has no .describe( in $_tool');
  final chain = tail.substring(0, end);
  final min = RegExp(r'\.min\(\s*(\d+)\s*\)').firstMatch(chain);
  final max = RegExp(r'\.max\(\s*(\d+)\s*\)').firstMatch(chain);
  expect(min, isNotNull, reason: '$field has no .min(n) in $_tool');
  expect(max, isNotNull, reason: '$field has no .max(n) in $_tool');
  expect(chain.contains('.int()'), isTrue,
      reason: '$field is no longer an integer in $_tool');
  return (int.parse(min!.group(1)!), int.parse(max!.group(1)!));
}

void main() {
  final code = tsCodeOnly(File(_tool).readAsStringSync());
  const b = kCustomExerciseDefaultBounds;

  test('defaultSets bounds equal the app record', () {
    expect(boundsOf(code, 'defaultSets'), (b.setsMin, b.setsMax));
  });

  test('defaultReps bounds equal the app record', () {
    expect(boundsOf(code, 'defaultReps'), (b.repsMin, b.repsMax));
  });

  test('OI-689: a default reps top equals a logged set\'s top', () {
    expect(b.repsMax, kLogRepsMax);
  });

  test('defaultDurationSeconds bounds equal the app record', () {
    expect(boundsOf(code, 'defaultDurationSeconds'),
        (b.durationMin, b.durationMax));
  });

  test('the reader fails loudly on a field it cannot find', () {
    expect(() => boundsOf('const schema = z.object({});', 'defaultSets'),
        throwsA(isA<TestFailure>()));
    expect(
        () => boundsOf(
            'defaultSets: z.number().int().max(10).describe("")', 'defaultSets'),
        throwsA(isA<TestFailure>()),
        reason: 'a missing min must fail, not pass');
  });
}
