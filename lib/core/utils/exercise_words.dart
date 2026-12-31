/// The words a user reads for an exercise's stored values (O19). A stored word
/// (`bodyweight_reps`, `full_body`) is never drawn.
library;

import 'equipment_vocab.dart';

const _loggingTypeWords = {
  'weight_reps': 'Weight + reps',
  'bodyweight_reps': 'Reps only',
  'reps_only': 'Reps only',
  'weighted_bodyweight': 'Reps + added weight',
  'timed': 'Timed',
  'cardio': 'Time + distance',
  'distance': 'Distance + weight',
};

/// `full_body` → `Full body`, `beginner` → `Beginner`; '' for nothing.
String plainWord(Object? stored) {
  final text = '${stored ?? ''}'.replaceAll('_', ' ').trim();
  return switch (text) {
    '' => '',
    'warmup' => 'Warm-up',
    'cooldown' => 'Cool-down',
    _ => text[0].toUpperCase() + text.substring(1),
  };
}

/// What a set of the exercise asks for: `Weight + reps`, `Timed`; '' for nothing.
String loggingTypeWord(Object? stored) =>
    _loggingTypeWords['${stored ?? ''}'.trim()] ?? plainWord(stored);

/// `Push · Reps only · Beginner`: the words that are there.
String joinWords(Iterable<String> words) =>
    words.where((w) => w.isNotEmpty).join(' · ');

/// `Pull · Full Gym`: the coach's card for a new exercise, from its payload.
String newExerciseWords(Map<dynamic, dynamic> payload) => joinWords([
      plainWord(payload['category']),
      EquipmentVocab.tierLabels[payload['equipment']] ??
          plainWord(payload['equipment']),
    ]);

/// `Push · Weight + reps`: the line under an exercise that waits for review.
String customExerciseReviewSubtitle(Map<dynamic, dynamic> item) => joinWords([
      plainWord(item['category'] ?? 'Exercise'),
      loggingTypeWord(item['logging_type']),
    ]);
