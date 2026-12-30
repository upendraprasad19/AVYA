// The everyday names of exercises (web check O8), against the real library.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/common_exercise_names.dart';
import 'package:icanbefitter/core/utils/exercise_name_identity.dart';

void main() {
  final json =
      jsonDecode(File('assets/data/exercise_library.json').readAsStringSync());
  final rows = ((json is List ? json : (json as Map)['exercises']) as List)
      .cast<Map<String, dynamic>>();
  final names = {for (final r in rows) r['name'] as String};

  test('every exercise an everyday name stands for is in the library', () {
    expect(names.length, greaterThan(200));
    expect(kCommonExerciseNames.keys.where((n) => !names.contains(n)), isEmpty);
  });

  test('no everyday name is a name or alias the library has already, and none '
      'stands for two exercises', () {
    final taken = {
      for (final r in rows)
        for (final n in [r['name'], ...?(r['name_aliases'] as List?)])
          exerciseDuplicateKey(n as String): r['name'],
    };
    final seen = <String, String>{};
    for (final MapEntry(key: target, value: said) in kCommonExerciseNames.entries) {
      for (final s in said) {
        expect(taken[exerciseDuplicateKey(s)], isNull, reason: s);
        expect(seen[commonNameKey(s)], isNull, reason: s);
        seen[commonNameKey(s)] = target;
      }
    }
    expect(seen.length, greaterThan(200));
  });

  test('what the founder typed, and ways to write it', () {
    for (final (said, meant) in [
      ('Running', 'Running (Treadmill)'),
      ('  running ', 'Running (Treadmill)'),
      ('skipping', 'Jump Rope'),
    ]) {
      expect(libraryNameForCommon(said), meant, reason: said);
    }
    final row = libraryNameForCommon('barbell row');
    expect(names, contains(row));
    expect(libraryNameForCommon('BB row'), row);
    expect(libraryNameForCommon('Barbell-Row'), row);
  });

  test('a typo or another sentence is never picked', () {
    for (final said in ['leg pres', 'row your boat', 'swimming', '', '   ']) {
      expect(libraryNameForCommon(said), isNull, reason: said);
    }
  });

  test('suggestions: a telling word is needed, three at most, no twin', () {
    expect(closestExerciseNames('leg pres', rows), isEmpty);
    expect(closestExerciseNames('barbell', rows), isEmpty);
    final chest = closestExerciseNames('chest thing', rows);
    expect(chest, hasLength(3));
    expect(chest.every((n) => n.toLowerCase().contains('chest')), isTrue);
    expect(
        closestExerciseNames('curl x', [
          {'name': 'Curl'},
          {'name': 'Curl'},
          {'name': null},
        ]),
        ['Curl']);
    expect(didYouMean([]), isNull);
    expect(didYouMean(['A']), 'Did you mean A?');
    expect(didYouMean(['A', 'B', 'C']), 'Did you mean A, B or C?');
  });
}
