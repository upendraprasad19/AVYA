// AS6e-1d (plan docs/plans/athlete-state-as6e1b-review-app.md, section 5): the
// server's sentences with their places filled, every one of its catalogue.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/copy/progress_review_copy.dart';
import 'package:icanbefitter/core/utils/weight_trend.dart' show WeightMovement;
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart'
    show kLoggingWindowDays;
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/services/captains_log_text.dart';
import 'package:icanbefitter/features/profile/services/progress_review_answer.dart';
import 'package:icanbefitter/features/profile/services/progress_review_findings.dart'
    show ReviewPart;
import 'package:icanbefitter/features/profile/services/progress_review_text.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/lift_progress.dart'
    show kLiftHalfDays;

const _values = <String, Map<String, Object?>>{
  'goal_on_track': {'date': '2027-03-01'},
  'goal_behind': {'date': '2027-06-09'},
  'goal_drifted': {'gap': 2.4},
  'lift_up': {
    'lift': 'Bench Press',
    'from': {'kg': 60, 'reps': 8},
    'to': {'kg': 62.5, 'reps': 8},
  },
  'lift_down': {
    'lift': 'Plank',
    'from': {'kg': 30, 'reps': 0},
    'to': {'kg': 20, 'reps': 0},
  },
  'lift_steady': {
    'lift': 'Cable Row',
    'from': {'kg': 40, 'reps': 10},
    'to': {'kg': 40, 'reps': 10},
  },
  'training_days': {
    'days': [1, 3, 5],
  },
  'logging_good': {'good_days': 25, 'window_days': 28},
  'logging_thin': {'good_days': 1, 'window_days': 28},
  'protein_short': {'slot': 'breakfast'},
  'weight_down': {'per_week': 0.33},
  'weight_up': {'per_week': 0.2},
  'usual_sleep': {'minutes': 430, 'nights': 20},
  'usual_steps': {'steps': 8200, 'days': 12},
};

void main() {
  final contract = jsonDecode(File(
          'supabase/functions/_shared/testdata/progress_review_contract.json')
      .readAsStringSync()) as Map<String, dynamic>;
  final codes = contract['codes'] as Map;

  /// Every sentence and next step of the catalogue, filled; [other]: the same in
  /// the words of every second review.
  Map<String, List<String?>> all({required bool metric, bool other = false}) => {
        for (final MapEntry(key: code as String, value: spec as Map)
            in codes.entries)
          code: [
            for (final text in switch (other ? spec['other'] as Map : spec) {
              final Map w => [w['text'], w['text_without'], w['next']],
            })
              if (text is String)
                reviewSentence((
                  code: code,
                  text: text,
                  values: _values[code] ?? const {},
                ), metric: metric),
          ],
      };

  test('the catalogue in kilograms', () {
    expect(all(metric: true), {
      'goal_reached': [
        'You have reached your goal weight.',
        'Hold here for a while before you choose the next goal.',
      ],
      'goal_held': ['You are close to the weight you want to hold.'],
      'goal_on_track': [
        'At your current pace you will reach your goal around 1 Mar 2027.',
        'You are moving toward your goal, and it is a long road.',
      ],
      'lift_up': [
        'Bench Press improved, from 60 kg × 8 to 62.5 kg × 8.',
        'Keep building Bench Press in small steps.',
      ],
      'training_days': [
        'Your usual training days: Mon, Wed and Fri.',
        'Keep your training days as fixed as they are now.',
      ],
      'logging_good': [
        'On 25 of 28 days you logged more than a single meal.',
      ],
      'protein_even': ['On average, your days of food bring enough protein.'],
      'goal_behind': [
        'At your current pace you will reach your goal around 9 Jun 2027. That '
            'is later than your plan.',
        'You are moving toward your goal, slower than your plan.',
        'Stay with your plan and keep logging.',
      ],
      'goal_not_moving': [
        'Your weight has not moved toward your goal yet.',
        'Stay with your plan and keep logging.',
      ],
      'goal_drifted': [
        'Your weight is 2.4 kg away from where you want to hold it.',
        'Weigh in regularly, so you see early which way it goes.',
      ],
      'lift_down': [
        'Plank dropped back, from 30 kg to 20 kg.',
        'Start Plank a little lighter and build it up again.',
      ],
      'protein_short': [
        'On average, your days of food are short of protein. Of your main '
            'meals, breakfast brings the least.',
        'Add a protein food to your breakfast.',
      ],
      'logging_thin': [
        'You logged more than a single meal on 1 of 28 days, so this review can '
            'only say part of the story.',
        'Log your main meals on the day you have them.',
      ],
      'lift_steady': [
        'Cable Row is holding steady: 40 kg × 10 before, 40 kg × 10 now.',
      ],
      'weight_down': ['Your weight is going down by about 0.3 kg a week.'],
      'weight_up': ['Your weight is going up by about 0.2 kg a week.'],
      'weight_steady': ['Your weight is holding steady.'],
      'usual_sleep': [
        'You usually sleep about 7h 10m, counted over 20 nights.',
      ],
      'usual_steps': [
        'You usually walk about 8,200 steps a day, counted over 12 days.',
      ],
    });
  });

  test('the other words of every second review', () {
    expect(all(metric: true, other: true), {
      'goal_reached': [
        'Your goal weight is reached.',
        'Give your body time at this weight before you set a new goal.',
      ],
      'goal_held': ['Your weight is close to where you want to hold it.'],
      'goal_on_track': [
        'If your pace stays the same, you reach your goal around 1 Mar 2027.',
        'You are getting closer to your goal, and there is still a long way to '
            'go.',
      ],
      'lift_up': [
        'Bench Press went up: 60 kg × 8 before, 62.5 kg × 8 now.',
        'Go on adding a little to Bench Press, step by small step.',
      ],
      'training_days': [
        'You usually train on these days: Mon, Wed and Fri.',
        'Keep the same days free for your training.',
      ],
      'logging_good': [
        'Your food log holds more than a single meal on 25 of 28 days.',
      ],
      'protein_even': ['Your days of food hold enough protein on average.'],
      'goal_behind': [
        'If your pace stays the same, you reach your goal around 9 Jun 2027, '
            'which is later than your plan.',
        'You are getting closer to your goal, but at a slower pace than your '
            'plan.',
        'Follow your plan day by day, and log as you go.',
      ],
      'goal_not_moving': [
        'Your weight is not moving toward your goal so far.',
        'Follow your plan day by day, and log as you go.',
      ],
      'goal_drifted': [
        'You are 2.4 kg away from the weight you want to hold.',
        'Step on the scale regularly, and you will notice early where it is '
            'heading.',
      ],
      'lift_down': [
        'Plank went down: 30 kg before, 20 kg now.',
        'Take a little off Plank and work your way up again.',
      ],
      'protein_short': [
        'Your days of food fall short of protein on average, and of your main '
            'meals breakfast brings the least.',
        'Plan a protein food for your breakfast.',
      ],
      'logging_thin': [
        'With more than a single meal logged on 1 of 28 days, this review knows '
            'only part of the story.',
        'Log each main meal soon after you have had it.',
      ],
      'lift_steady': [
        'Cable Row is about the same: 40 kg × 10 before, 40 kg × 10 now.',
      ],
      'weight_down': ['You are losing about 0.3 kg a week.'],
      'weight_up': ['You are gaining about 0.2 kg a week.'],
      'weight_steady': ['Your weight is not changing much.'],
      'usual_sleep': [
        'Counted over 20 nights, you usually get about 7h 10m of sleep.',
      ],
      'usual_steps': [
        'Counted over 12 days, you usually take about 8,200 steps a day.',
      ],
    });
    expect(all(metric: false, other: true)['weight_down'],
        ['You are losing about 0.7 lbs a week.']);
  });

  test('the lines about an earlier review, and the day of it', () {
    const values = <String, Map<String, Object?>>{
      'since_lift': {
        'lift': 'Squat',
        'before': {'kg': 80, 'reps': 5},
        'now': {'kg': 102.5, 'reps': 5},
      },
      'since_logging': {'before_days': 6, 'window_days': 28, 'good_days': 22},
    };
    final since = contract['since'] as Map;
    for (final metric in [true, false]) {
      expect({
        for (final MapEntry(:key, :value) in since.entries)
          key: reviewSentence((
            code: key as String,
            text: value as String,
            values: values[key] ?? const {},
          ), metric: metric),
      }, {
        'since_lift': 'Squat: 80 kg × 5 at that review, 102.5 kg × 5 now.',
        'since_protein_enough':
            'On average, your days of food were short of protein at that review. '
                'Now they bring enough.',
        'since_protein_short':
            'On average, your days of food brought enough protein at that review. '
                'Now they are short of it.',
        'since_logging':
            'You logged more than a single meal on 6 of 28 days at that review, '
                'and on 22 now.',
      });
    }
    expect(reviewSinceTitle((day: '2026-10-05', lines: const [])),
        'SINCE YOUR REVIEW OF 5 OCT 2026');
  });

  test('the server compares only with a review whose days are all older than '
      'those a lift line of today reads', () {
    expect(contract['since_min_days'], 2 * kLiftHalfDays);
    expect(contract['since_min_days'], greaterThanOrEqualTo(kLoggingWindowDays));
  });

  test('in pounds: the user\'s own weight, not the sets', () {
    final kg = all(metric: true), lbs = all(metric: false);
    expect(lbs['goal_drifted']!.first,
        'Your weight is 5.3 lbs away from where you want to hold it.');
    expect(lbs['weight_down'], [
      'Your weight is going down by about 0.7 lbs a week.',
    ]);
    expect(lbs['weight_up'], [
      'Your weight is going up by about 0.4 lbs a week.',
    ]);
    for (final code in kg.keys) {
      if (code != 'goal_drifted' && !code.startsWith('weight_')) {
        expect(lbs[code], kg[code], reason: code);
      }
    }
  });

  test('a place nobody can fill: no sentence', () {
    String? of(String text, Map<String, Object?> values) =>
        reviewSentence((code: 'x', text: text, values: values), metric: true);
    expect(of('No place.', {}), 'No place.');
    expect(of('{{new_thing}}', {'new_thing': 3}), isNull);
    // A place in another form, or a name that looks like one.
    expect(of('{{ lift }} improved.', {'lift': 'Row'}), isNull);
    expect(of('{{per-week}} a week', {'per_week': 1}), isNull);
    expect(of('{{lift}} improved.', {'lift': '{{date}} row'}), isNull);
    expect(of('{{lift}} and {{date}}', {'lift': 'Row'}), isNull);
    expect(of('{{date}} and {{lift}}', {'lift': 'Row'}), isNull);
    for (final (name, value) in <(String, Object?)>[
      ('date', '2027-02-30'), ('date', 'soon'), ('lift', ''), ('lift', 3), //
      ('from', {'kg': 60}), ('to', {'kg': 'x', 'reps': 3}),
      ('before', {'reps': 3}), ('now', 60), ('before_days', '6'),
      ('days', <int>[]), ('days', [0]), ('days', [8]), ('days', ['Mon']),
      ('gap', 'x'), ('minutes', '430'), ('steps', 1.5), ('nights', null),
    ]) {
      expect(of('{{$name}}', {name: value}), isNull, reason: '$name $value');
    }
  });

  test('the day it was written, in IST, whatever the clock of the phone', () {
    ReviewDoc at(String? t) => ReviewDoc(
        reduced: false,
        wins: const [],
        watchouts: const [],
        notes: const [],
        next: const [],
        createdAt: t == null ? null : DateTime.parse(t));
    expect(reviewDayOf(at('2026-12-31T18:29:00+00:00'), 'x'), '31 Dec 2026');
    expect(reviewDayOf(at('2026-12-31T18:30:00+00:00'), 'x'), '1 Jan 2027');
    expect(reviewDayOf(at(null), '2027-01-04'), '4 Jan 2027');
  });

  test('what a part still needs: the log\'s own line, unless its entry speaks '
      'already', () {
    CaptainsLog log(CaptainsLogKind kind, CaptainsLogState state,
            [CaptainsLogReading? reading]) =>
        CaptainsLog([
          CaptainsLogEntry(kind: kind, state: state, reading: reading),
        ]);
    const lift = CaptainsLogKind.liftProgress;
    expect(reviewPartNeeds(ReviewPart.lifts, log(lift, CaptainsLogState.needsMore)),
        CaptainsLogCopy.liftsNeedsMore);
    expect(reviewPartNeeds(ReviewPart.lifts, log(lift, CaptainsLogState.known)),
        'Steady so far. A review speaks of your lifts once one has moved.');
    const weight = CaptainsLogKind.weightDirection;
    const none = CaptainsLogEntry(
        kind: weight,
        state: CaptainsLogState.needsMore,
        reading: WeightDirectionReading(
            movement: WeightMovement.unknown,
            perWeek: null,
            metric: true,
            windowDays: 28));
    expect(reviewPartNeeds(ReviewPart.goal, const CaptainsLog([none])),
        captainsLogTextOf(none).lines.first);
    for (final s in [CaptainsLogState.known, CaptainsLogState.noPattern]) {
      expect(reviewPartNeeds(ReviewPart.goal, log(weight, s, none.reading)),
          'Needs two weigh-ins close together, the last one from this week.');
    }
    for (final (part, kind) in [
      (ReviewPart.foodLog, CaptainsLogKind.loggingDays),
      (ReviewPart.protein, CaptainsLogKind.proteinMeal),
    ]) {
      final needs = log(kind, CaptainsLogState.needsMore);
      expect(reviewPartNeeds(part, needs),
          captainsLogTextOf(needs.entries.single).lines.first);
      expect(reviewPartNeeds(part, log(kind, CaptainsLogState.known)),
          'Needs one week with two or more meals logged on three days.');
    }
    expect(
        reviewPartNeeds(ReviewPart.foodLog,
            log(CaptainsLogKind.loggingDays, CaptainsLogState.noPattern)),
        ProgressReviewCopy.foodNeeds);
    expect(reviewPartNeeds(ReviewPart.goal, null), isNull);
    // A new user's log has no lift entry: the row still says what is missing.
    expect(reviewPartNeeds(ReviewPart.lifts, const CaptainsLog([])),
        CaptainsLogCopy.liftsNeedsMore);
    expect(reviewPartNeeds(ReviewPart.lifts, null), isNull);
  });

  test('the next one of a PRO user', () {
    expect(reviewNextFrom('pro_2026-11'), '1 Dec 2026');
    expect(reviewNextFrom('pro_2026-12'), '1 Jan 2027');
  });
}
