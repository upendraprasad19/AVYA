// OI-538 4e-i-b2b (OI-567), diagnose b2b6c1: the pure rule that picks the one
// spelling an exercise-log row stores. Plan: docs/plans/2026-12-01-coach-parity-l4.md
// sections "4e-i-b2b v2 normative spec", v2.1, v2.2.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/exercise_name_identity.dart';

void main() {
  group('canonicalExerciseSpelling', () {
    test('one match -> its spelling, for case and outer-space variants', () {
      const known = ['Barbell Row', 'Bench Press', 'Squat'];
      expect(canonicalExerciseSpelling('bench press', known), 'Bench Press');
      expect(canonicalExerciseSpelling(' bench press ', known), 'Bench Press');
      expect(canonicalExerciseSpelling('BENCH PRESS', known), 'Bench Press');
      expect(canonicalExerciseSpelling('Bench Press', known), 'Bench Press');
    });

    test('no match -> null (the caller keeps its own name)', () {
      expect(canonicalExerciseSpelling('incline bench', const ['Bench Press']),
          isNull);
      expect(canonicalExerciseSpelling('anything', const []), isNull);
    });

    test('two distinct spellings of one name -> null (ambiguous), even with '
        'the first one listed', () {
      // The caller's spelling differs from both candidates, so a "first match
      // wins" mutant returns 'Bench Press' and turns this red.
      expect(
          canonicalExerciseSpelling(
              'bench PRESS', const ['Bench Press', 'Bench press']),
          isNull);
    });

    test('the same spelling listed twice is one spelling, not ambiguous', () {
      expect(
          canonicalExerciseSpelling(
              'bench press', const ['Bench Press', 'Bench Press']),
          'Bench Press');
    });

    test('returns the row name RAW (untrimmed)', () {
      // A synthetic row whose own name has outer spaces (the bundled library
      // has none): a trim mutant returns 'Odd Name' and turns this red.
      expect(canonicalExerciseSpelling('odd name', const [' Odd Name ']),
          ' Odd Name ');
    });

    test('null entries and an empty caller are ignored', () {
      expect(canonicalExerciseSpelling('squat', const [null, 'Squat', null]),
          'Squat');
      expect(canonicalExerciseSpelling('', const ['Squat']), isNull);
      expect(canonicalExerciseSpelling('   ', const ['Squat']), isNull);
      // A blank caller never adopts a blank known name (without the guard the
      // two share the empty key and '' would be returned).
      expect(canonicalExerciseSpelling('  ', const ['', 'Squat']), isNull);
    });

    test('a different name is never matched (no substring, no alias)', () {
      // 'Push Up' must not resolve to 'Pike Push Up'; an alias-style near name
      // is a different key and stays unmatched.
      expect(canonicalExerciseSpelling('push up', const ['Pike Push Up']),
          isNull);
      expect(canonicalExerciseSpelling('db bench', const ['Dumbbell Bench']),
          isNull);
    });
  });
}
