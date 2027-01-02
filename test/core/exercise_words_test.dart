// O19: a stored word of an exercise is never drawn. The words, every value the
// library holds, the coach's card and the review list, and a scan of the forms
// in which a stored word reached the screen before.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/equipment_vocab.dart';
import 'package:icanbefitter/core/utils/exercise_words.dart';

void main() {
  test('categories, levels and anything else', () {
    expect(plainWord('push'), 'Push');
    expect(plainWord('full_body'), 'Full body');
    expect(plainWord('indian_traditional'), 'Indian traditional');
    expect(plainWord('warmup'), 'Warm-up');
    expect(plainWord('cooldown'), 'Cool-down');
    expect(plainWord('Pull'), 'Pull');
    expect(plainWord(null), '');
    expect(plainWord(' '), '');
  });

  test('how a set is logged', () {
    expect({
      for (final t in [
        'weight_reps', 'bodyweight_reps', 'reps_only', 'weighted_bodyweight',
        'timed', 'cardio', 'distance', 'some_new_type', null,
      ])
        t: loggingTypeWord(t),
    }, {
      'weight_reps': 'Weight + reps',
      'bodyweight_reps': 'Reps only',
      'reps_only': 'Reps only',
      'weighted_bodyweight': 'Reps + added weight',
      'timed': 'Timed',
      'cardio': 'Time + distance',
      'distance': 'Distance + weight',
      'some_new_type': 'Some new type',
      null: '',
    });
  });

  test('every value of the real library reads as a word', () {
    final rows = jsonDecode(
        File('assets/data/exercise_library.json').readAsStringSync()) as List;
    expect(rows.length, greaterThan(500));
    final word = RegExp(r'^[A-Z][a-z]+([ +-]+[a-z]+)*$');
    for (final r in rows.cast<Map>()) {
      for (final w in [
        plainWord(r['category']),
        loggingTypeWord(r['logging_type']),
        plainWord(r['difficulty_level']),
      ]) {
        expect(w, matches(word), reason: '${r['name']}');
      }
    }
  });

  test('a missing word leaves no empty place', () {
    expect(joinWords(['Custom', '', 'Timed']), 'Custom · Timed');
    expect(joinWords(['', '']), '');
  });

  test('the coach card names the tier as Edit Profile does', () {
    expect(newExerciseWords({'category': 'pull', 'equipment': 'full_gym'}),
        'Pull · Full Gym');
    expect(newExerciseWords({'category': 'core', 'equipment': 'bodyweight'}),
        'Core · Bodyweight Only');
    expect(newExerciseWords({'category': 'core', 'equipment': 'new_tier'}),
        'Core · New tier');
    expect(newExerciseWords({}), '');
    expect(EquipmentVocab.tierLabels.keys, EquipmentVocab.tierItems.keys);
  });

  test('the review list', () {
    expect(
        customExerciseReviewSubtitle(
            {'category': 'Push', 'logging_type': 'bodyweight_reps'}),
        'Push · Reps only');
    expect(customExerciseReviewSubtitle({}), 'Exercise');
  });

  test('no feature draws a stored word by hand', () {
    // Not an exercise's word: the name of a coach tool, the goal at sign-out.
    const others = {
      'lib/features/ai_coach/widgets/tool_confirm_card.dart',
      'lib/features/profile/screens/profile/perform_sign_out.dart',
    };
    final raw = RegExp(r"\$\{[^}]*\['(category|logging_type|difficulty_level)'\]");
    final underscore = RegExp(r"replaceAll\('_', ' '\)");
    final hits = <String>[];
    var files = 0;
    for (final f in Directory('lib/features')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      files++;
      final src = f.readAsStringSync();
      if (raw.hasMatch(src)) hits.add(f.path);
      if (underscore.hasMatch(src) && !others.contains(f.path)) hits.add(f.path);
    }
    expect(files, greaterThan(200));
    expect(hits, isEmpty);
  });
}
