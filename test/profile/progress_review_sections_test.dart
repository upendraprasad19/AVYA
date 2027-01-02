// OI-793 (plan docs/plans/progress-review-six-sections.md): the six sections of
// a Progress Review from the app's side: which line a user gets, at the edges,
// and how each sentence of the server reads. The rows a real phone holds go
// through in test/contracts/progress_review_app_behavioral_test.dart.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/progress_review_copy.dart';
import 'package:icanbefitter/core/utils/e1rm.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/schedule_day_eligibility.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/profile/providers/photo_timeline_provider.dart';
import 'package:icanbefitter/features/profile/services/progress_review_findings.dart';
import 'package:icanbefitter/features/profile/services/progress_review_sections.dart';
import 'package:icanbefitter/features/profile/services/progress_review_text.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/muscle_week_sets.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/lift_progress.dart';

const _today = '2026-12-24'; // a Thursday
String _ago(int n) =>
    dayKeyOf(parseDayKey(_today)!.subtract(Duration(days: n)));

BestSet _set(double kg) =>
    (weight: kg, reps: 8, e1rm: kg * (1 + 8 / 30), heaviest: kg, fromSets: true);

/// The walk: days ago to done.
DayOfWeekStats _walk(Map<int, bool> of) {
  final days = <EligibleScheduleDay>[
    for (final n in of.keys.toList()..sort((a, b) => b - a))
      (
        istDate: _ago(n),
        isoWeekday: parseDayKey(_ago(n))!.weekday,
        weekMondayIstDate: istWeekMondayOf(_ago(n))!,
        kind: of[n]! ? ScheduleDayKind.completed : ScheduleDayKind.pending,
      ),
  ];
  final by = <int, ({int eligible, int completed, String firstIstDate})>{};
  for (final d in days) {
    final c = by[d.isoWeekday];
    by[d.isoWeekday] = (
      eligible: (c?.eligible ?? 0) + 1,
      completed: (c?.completed ?? 0) +
          (d.kind == ScheduleDayKind.completed ? 1 : 0),
      firstIstDate: c?.firstIstDate ?? d.istDate,
    );
  }
  return DayOfWeekStats(byIsoWeekday: by, days: days);
}

Map<String, Map<String, Object>> _by(List<ReviewSectionLine> lines) =>
    {for (final l in lines) l.code: l.values};

List<JudgedDay> _food(Map<int, (double, double)> days,
        {double Function(int ago)? target}) =>
    judgeDays(
        [
          for (final n in days.keys.toList()..sort((a, b) => b - a))
            NutritionDay(
              date: _ago(n),
              logged: true,
              calories: days[n]!.$1,
              protein: days[n]!.$2,
              carbs: 0,
              fat: 0,
              waterMl: 0,
              caloriesBySlot: {'lunch': days[n]!.$1},
            ),
        ],
        (day) => (
              calories:
                  target?.call(parseDayKey(_today)!
                          .difference(parseDayKey(day)!)
                          .inDays) ??
                      2000,
              protein: 120,
              carbs: 0,
              fat: 0,
              assumed: false
            ),
        _today);

void main() {
  final shared = jsonDecode(File(
          'supabase/functions/_shared/testdata/progress_review_sections.json')
      .readAsStringSync()) as Map<String, dynamic>;

  group('the server and the app have one list', () {
    test('the sections, and what is left of them when reduced', () {
      expect(shared['sections'],
          [for (final s in ReviewSectionId.values) s.name, 'next']);
      expect(shared['when_reduced'],
          [for (final s in kReducedReviewSections) s.name, 'next']);
      expect(ProgressReviewCopy.sections.keys, shared['sections']);
    });

    /// Every sentence of the catalogue with the example of the shared file.
    Map<String, List<String?>> all({required bool metric}) => {
          for (final MapEntry(key: code as String, value: spec as Map)
              in (shared['codes'] as Map).entries)
            code: [
              for (final t in [spec['text'], spec['text_without'], spec['next']])
                if (t is String)
                  reviewSentence((
                    code: code,
                    text: t,
                    values: ((shared['examples'] as Map)[code] as Map)
                        .cast<String, Object?>(),
                  ), metric: metric),
            ],
        };

    test('every sentence in kilograms', () {
      expect(all(metric: true), {
        'train_done': [
          'Planned workouts you did in the last 8 weeks: 19 of 24.',
        ],
        'train_best_week': [
          'Your best week began on 30 Nov 2026: 4 of 4 done.',
        ],
        'train_missed_day': [
          'Friday is the day that slips most often: 5 of 8 workouts were not '
              'done.',
          'Move your Friday workout to a day that suits you better.',
        ],
        'strength_lift': [
          'Bench Press: 60 kg × 8 before, 65 kg × 8 now. Your record is 70 kg, '
              'from 10 Dec 2026.',
          'Bench Press: 60 kg × 8 before, 65 kg × 8 now.',
        ],
        'muscle_sets': [
          'Sets a week, done and planned: Chest 11 of 12, Calves 0 of 6.',
        ],
        'muscle_behind': [
          'Furthest behind your plan: Calves, 2 of 6 sets a week.',
          'Do the Calves sets of your plan first, while you are fresh.',
        ],
        'muscle_unknown': [
          'Sets not counted here, because the app does not know the muscles '
              'of those exercises: 9.',
        ],
        'body_weight': [
          'Weight: 80.4 kg on 1 Nov 2026, 78.9 kg on 23 Dec 2026.',
        ],
        'body_fat': ['Body fat: 22.5%, from the tape on 3 Dec 2026.'],
        'body_tape': [
          'Waist: 92.5 cm on 1 Aug 2026, 88.0 cm on 20 Dec 2026.',
        ],
        'body_photos': [
          'Your photos, then and now: 1 Jul 2026 and 20 Dec 2026.',
        ],
        'food_kcal': [
          'On the 21 days with a full food log, the average was 2,010 kcal a day. '
              'Your target on those days was 2,100 kcal.',
          'On the 21 days with a full food log, the average was 2,010 kcal a day.',
        ],
        'food_protein': [
          'Protein on those days: 104 g on average, with a target of 120 g.',
          'Protein on those days: 104 g on average.',
        ],
        'food_weekend': [
          'From Monday to Friday you logged 1,950 kcal a day, at the weekend '
              '2,300 kcal.',
        ],
      });
    });

    test('in pounds and inches', () {
      final said = all(metric: false);
      expect(said['body_weight'],
          ['Weight: 177.3 lbs on 1 Nov 2026, 173.9 lbs on 23 Dec 2026.']);
      expect(said['body_tape'],
          ['Waist: 36.4 in on 1 Aug 2026, 34.6 in on 20 Dec 2026.']);
    });

    test('one week, not 1 weeks', () {
      expect(
          reviewSentence((
            code: 'train_done',
            text: ((shared['codes'] as Map)['train_done'] as Map)['text'] as String,
            values: {'done': 1, 'planned': 3, 'weeks': 1},
          ), metric: true),
          'Planned workouts you did in the last week: 1 of 3.');
    });

    test('a value nobody can read makes no sentence', () {
      for (final (name, bad) in <(String, Object)>[
        ('weekday', 8), ('site', 'knee'), ('source', 'guess'), //
        ('groups', <Object>[]), ('groups', [1]), ('groups', [{'group': 'Chest'}]),
        ('from_day', 'soon'), ('kcal', 'many'),
      ]) {
        expect(
            reviewSentence((code: 'x', text: '{{$name}}.', values: {name: bad}),
                metric: true),
            isNull,
            reason: '$name $bad');
      }
    });
  });

  group('training', () {
    test('nothing planned: no line', () {
      expect(trainingLines(_walk({}), null, _today), isEmpty);
    });

    test('the best week is a whole one: a running week that is perfect so far '
        'is not it', () {
      // Mon, Wed of this week done; the two weeks before 2 of 3 and 1 of 3.
      final walk = _walk({
        1: true, 3: true, //
        8: true, 10: true, 6: false,
        15: true, 17: false, 13: false,
      });
      final by = _by(trainingLines(walk, null, _today));
      expect(by['train_done'], {'done': 5, 'planned': 8, 'weeks': 3});
      expect(by['train_best_week'],
          {'monday': '2026-12-14', 'done': 2, 'planned': 3});
    });

    test('on a tie the higher share, then the later week', () {
      final walk = _walk({
        // 7 Dec: 2 of 2. 14 Dec: 2 of 3. 30 Nov: 2 of 2.
        8: true, 10: true, 6: false, 15: true, 17: true, 22: true, 24: true,
      });
      expect(_by(trainingLines(walk, null, _today))['train_best_week'],
          {'monday': '2026-12-07', 'done': 2, 'planned': 2});
    });

    test('one whole week, or none with a workout done, is no best week', () {
      expect(_by(trainingLines(_walk({8: true, 1: true}), null, _today)).keys,
          ['train_done']);
      expect(_by(trainingLines(_walk({8: false, 15: false}), null, _today)).keys,
          ['train_done']);
    });

    test('a week that began before the 56 days is not judged', () {
      // 29 Oct is the first day of the walk; its week began on 26 October.
      final walk = _walk({56: true, 55: true, 54: true, 8: true, 15: true});
      expect(_by(trainingLines(walk, null, _today))['train_best_week'],
          {'monday': '2026-12-14', 'done': 1, 'planned': 1});
      expect(_by(trainingLines(walk, null, _today))['train_done']!['weeks'], 8);
    });

    test('weeks since the first due day, one at least', () {
      for (final (ago, weeks) in [(1, 1), (7, 1), (8, 2), (14, 2), (56, 8)]) {
        expect(
            _by(trainingLines(_walk({ago: true}), null, _today))['train_done']!
                ['weeks'],
            weeks,
            reason: '$ago days');
      }
    });

    test('the day that slips is the one that was handed in', () {
      final walk = _walk({6: false, 13: false, 20: true, 8: true});
      expect(_by(trainingLines(walk, 5, _today))['train_missed_day'],
          {'weekday': 5, 'missed': 2, 'planned': 3});
      expect(_by(trainingLines(walk, null, _today))['train_missed_day'], isNull);
    });
  });

  group('strength', () {
    LiftProgress lift(double from, double to, {int days = 8}) => liftProgressOf({
          for (var i = 0; i < days; i++)
            _ago(2 + i * 6): _set(i * 6 + 2 < 28 ? to : from),
        }, _today, plateaued: false);
    ExercisePR pr(String name, double kg, DateTime date,
            {String type = 'weight_reps'}) =>
        ExercisePR(
            exerciseName: name,
            loggingType: type,
            bestValue: kg,
            date: date,
            unit: null);
    List<ReviewSectionLine> of(Map<String, LiftProgress> lifts,
            [List<ExercisePR> prs = const []]) =>
        strengthLines(lifts, prs, isCompound: (n) => n.startsWith('Big'));

    test("the Log's three lifts whatever they are, then compound ones, eight "
        'at most', () {
      final names = [
        for (final l in of({
          'Curl': lift(10, 12, days: 9),
          'Raise': lift(5, 6, days: 9),
          'Fly': lift(8, 9, days: 9),
          'A press down': lift(20, 22),
          for (var i = 0; i < 7; i++) 'Big $i': lift(60, 65),
        }))
          l.values['lift'],
      ];
      expect(names, [
        'Curl', 'Fly', 'Raise', //
        'Big 0', 'Big 1', 'Big 2', 'Big 3', 'Big 4',
      ]);
    });

    test('the record is found by the name in any case and spacing', () {
      final lines = of({
        'Big Press': lift(60, 65)
      }, [
        pr(' big press ', 72.5, DateTime(2026, 10, 3)),
        pr('Other', 100, DateTime(2026, 10, 3)),
      ]);
      expect(lines.single.values, {
        'lift': 'Big Press',
        'from': {'kg': 60.0, 'reps': 8},
        'to': {'kg': 65.0, 'reps': 8},
        'record': 72.5,
        'record_day': '2026-10-03',
      });
    });

    test('a record without a day, or in another measure, is none', () {
      for (final r in [
        pr('Big Press', 72.5, DateTime(2020)),
        pr('Big Press', 60, DateTime(2026, 10, 3), type: 'timed'),
      ]) {
        expect(of({'Big Press': lift(60, 65)}, [r]).single.values.keys,
            ['lift', 'from', 'to']);
      }
    });

    test('too few days, or bodyweight only: no line', () {
      expect(of({'Big Press': lift(60, 65, days: 1)}), isEmpty);
      expect(of({}), isEmpty);
    });
  });

  group('muscles', () {
    const groups = {
      'Bench': {'Chest'},
      'Calf': {'Calves'},
      'Run': <String>{},
    };
    Map<String, dynamic> log(int ago, String name, int sets) => {
          'type': 'exercise_log',
          'date': _ago(ago),
          'exercise_name': name,
          'set_number': sets,
        };
    Map<String, Object?> row(List<(String, Object?)> of, {String? type}) => {
          'type': type ?? 'workout',
          'exercises': [
            for (final (n, s) in of) {'exercise_name': n, 'sets': s},
          ],
        };
    MuscleWeekSets? sets(Map<int, Map<String, Object?>?> rows,
            List<Map<String, dynamic>> logs) =>
        muscleWeekSetsOf(
          todayKey: _today,
          dueDays: [for (final n in rows.keys) _ago(n)],
          rowOf: (day) => rows[
              parseDayKey(_today)!.difference(parseDayKey(day)!).inDays],
          logs: logs,
          groupsOf: (_, name) => groups[name],
        );
    final bench = row([('Bench', 12)]);

    test('a week off changes neither side', () {
      // Weeks 1, 2, 4 with a plan and all of it done; week 3 without a plan.
      final out = sets(
          {2: bench, 9: bench, 23: bench},
          [log(2, 'Bench', 12), log(9, 'Bench', 12), log(23, 'Bench', 12)])!;
      expect(out.groups, [(group: 'Chest', done: 12, planned: 12)]);
    });

    test('sets of a week without a plan are not counted', () {
      final out = sets({2: bench, 9: bench, 23: bench}, [
        for (final n in [2, 9, 16, 23]) log(n, 'Bench', 12),
      ])!;
      expect(out.groups.single.done, 12);
    });

    test('28 days, without today', () {
      final rows = {2: bench, 9: bench, 28: bench};
      final out = sets(rows, [
        log(0, 'Bench', 50), log(1, 'Bench', 12), log(28, 'Bench', 12), //
        log(29, 'Bench', 50),
      ])!;
      expect(out.groups.single, (group: 'Chest', done: 8, planned: 12));
      expect(sets({2: bench, 9: bench, 29: bench}, []), isNull);
      expect(sets({0: bench, 9: bench, 16: bench}, []), isNull);
    });

    test('two weeks, or a week whose rows lost their exercises, are too few', () {
      expect(sets({2: bench, 9: bench}, []), isNull);
      expect(sets({2: bench, 9: bench, 16: row([])}, []), isNull);
      expect(sets({2: bench, 9: bench, 16: null}, []), isNull);
      expect(sets({2: bench, 9: bench, 16: row([('Bench', null)])}, []), isNull);
      expect(sets({2: bench, 9: bench, 16: bench, 17: row([])}, []), isNull);
    });

    test('a workout logged without a plan takes no week away', () {
      final out = sets(
          {2: bench, 3: {'type': 'logged'}, 9: bench, 16: bench},
          [for (final n in [2, 3, 9, 16]) log(n, 'Bench', 12)])!;
      expect(out.groups.single, (group: 'Chest', done: 16, planned: 12));
    });

    test('a hold week counts as any week with a plan; sets as text are read', () {
      final hold = {...row([('Bench', '12')]), 'is_hold': true, 'week': 5};
      expect(sets({2: hold, 9: bench, 16: bench}, [])!.groups.single.planned, 12);
    });

    test('an exercise nobody knows counts on neither side, and is told', () {
      final mine = row([('Bench', 12), ('My Move', 9)]);
      final out = sets({2: mine, 9: mine, 16: mine},
          [log(2, 'My Move', 4), log(9, 'Bench', 12), log(16, 'Run', 1)])!;
      expect(out.groups, [(group: 'Chest', done: 4, planned: 12)]);
      expect(out.unknownSets, 4);
    });

    test('furthest behind: under two thirds of four planned sets or more, and '
        'not one that is asked about', () {
      MuscleWeek g(String n, int done, int planned) =>
          (group: n, done: done, planned: planned);
      final all = [g('Chest', 8, 12), g('Back', 7, 12), g('Core', 0, 3), g('Calves', 1, 6)];
      expect(muscleFurthestBehind(all, (_) => false)?.group, 'Calves');
      expect(muscleFurthestBehind(all, (n) => n == 'Calves')?.group, 'Back');
      expect(muscleFurthestBehind([all[0], all[2]], (_) => false), isNull);
      expect(_by(muscleLines((groups: all, unknownSets: 0), (_) => true)).keys,
          ['muscle_sets']);
      expect(muscleLines(null, (_) => false), isEmpty);
    });
  });

  group('body', () {
    PhotoTimelineEntry photo(String id, int ago) => PhotoTimelineEntry(
        id: id,
        storagePath: '$id.jpg',
        day: parseDayKey(_ago(ago))!,
        takenAt: parseDayKey(_ago(ago))!,
        weightKg: null);
    Map<String, Map<String, Object>> of({
      Map<int, double> kg = const {},
      Map<String, Object?> profile = const {},
      Map<String, ({double cm, String date})> first = const {},
      Map<String, ({double cm, String date})> latest = const {},
      List<PhotoTimelineEntry> photos = const [],
    }) =>
        _by(bodyLines(
            ins: [
              for (final n in kg.keys.toList()..sort((a, b) => b - a))
                (_ago(n), kg[n]!),
            ],
            profile: profile,
            first: first,
            latest: latest,
            photos: photos,
            todayKey: _today));

    test('nothing on the phone: no line', () => expect(of(), isEmpty));

    test('a weigh-in from before the 56 days is never the start', () {
      expect(of(kg: {240: 95, 20: 80, 1: 79})['body_weight'], {
        'from_kg': 80.0, 'from_day': _ago(20), 'to_kg': 79.0, 'to_day': _ago(1), //
      });
      expect(of(kg: {240: 95, 1: 79}), isEmpty);
      expect(of(kg: {56: 80, 1: 79})['body_weight']!['from_day'], _ago(56));
      expect(of(kg: {57: 80, 1: 79}), isEmpty);
    });

    test('14 days apart at least', () {
      expect(of(kg: {15: 80, 1: 79.5}), isNotEmpty);
      expect(of(kg: {14: 80, 1: 79.5}), isEmpty);
    });

    test('a loss too fast to give a rate for is not shown as a result', () {
      // 1.5% of 76 kg is 1.14 kg a week: 4.56 in four.
      expect(of(kg: {29: 80.5, 1: 76}), isNotEmpty);
      expect(of(kg: {29: 80.7, 1: 76}), isEmpty);
      expect(of(kg: {29: 76, 1: 82}), isNotEmpty, reason: 'a gain');
      expect(of(kg: {50: 87, 21: 78, 1: 78}), isEmpty,
          reason: 'it has stopped; over these days it was still that fast');
    });

    test('body fat: known source, of these days', () {
      Map<String, Object?> fat(int ago, {double now = 22.5}) => {
            'body_fat_percent': now,
            'body_fat_source': 'typed|22.5|${_ago(ago)}',
          };
      expect(of(profile: fat(56))['body_fat'],
          {'percent': 22.5, 'day': _ago(56), 'source': 'typed'});
      expect(of(profile: fat(57)), isEmpty);
      expect(of(profile: fat(3, now: 20)), isEmpty, reason: 'another figure');
      expect(of(profile: {'body_fat_percent': 22.5}), isEmpty);
    });

    test('tape: a site with two days; one day is no change', () {
      final then = (cm: 92.5, date: _ago(100)), now = (cm: 88.0, date: _ago(2));
      expect(of(first: {'waist': then}, latest: {'waist': now})['body_tape'], {
        'site': 'waist', 'from_cm': 92.5, 'from_day': _ago(100), //
        'to_cm': 88.0, 'to_day': _ago(2),
      });
      expect(of(first: {'waist': now}, latest: {'waist': now}), isEmpty);
    });

    test('photos: the oldest and the newest; one is no pair', () {
      final line = of(photos: [photo('a', 90), photo('b', 40), photo('c', 2)])[
          'body_photos'];
      expect(line, {
        'then_id': 'a', 'then_day': _ago(90), 'now_id': 'c', 'now_day': _ago(2), //
      });
      expect(of(photos: [photo('a', 90)]), isEmpty);
    });
  });

  group('food', () {
    Map<String, Map<String, Object>> of(List<JudgedDay> days,
            {bool logsWell = true, String? gender = 'male'}) =>
        _by(foodLines(days,
            logsWell: logsWell, gender: gender, todayKey: _today));
    Map<int, (double, double)> days(int n, double kcal, {int from = 1}) =>
        {for (var i = from; i < from + n; i++) i: (kcal, 100)};

    test('seven full days, and the summary says that it is logged well', () {
      expect(of(_food(days(7, 1800)))['food_kcal'],
          {'kcal': 1800, 'full_days': 7, 'target_kcal': 2000});
      expect(of(_food(days(6, 1800))), isEmpty);
      expect(of(_food(days(20, 1800)), logsWell: false), isEmpty);
    });

    test('today and a day of a snack are in no average', () {
      final out = of(_food({...days(7, 1800), 0: (9000, 900), 9: (300, 5)}));
      expect(out['food_kcal']!['kcal'], 1800);
      expect(out['food_protein'], {'grams': 100, 'target_grams': 120});
    });

    test('a target that changed: the average of the ones on the same days', () {
      // Eight full days: four at 2,000 and four at 1,600; a snack day at 5,000.
      final out = of(_food({...days(8, 1800), 9: (300, 5)},
          target: (ago) => ago == 9 ? 5000 : ago > 4 ? 2000 : 1600));
      expect(out['food_kcal'],
          {'kcal': 1800, 'full_days': 8, 'target_kcal': 1800});
    });

    test('no known target: the average alone, and it is the History one', () {
      final some = judgeDays([for (final j in _food(days(8, 1800))) j.day],
          (_) => null, _today);
      expect(of(some)['food_kcal'], {'kcal': 1800, 'full_days': 8});
      final judged = _food({...days(8, 1800), 9: (2400, 80)});
      final with_ = averageWithTarget(judged, NutritionMetric.calories, _today);
      final plain = averageOf(judged, NutritionMetric.calories, _today);
      expect((with_.avg, with_.n), (plain.avg, plain.n));
    });

    test('so little that no average makes it a result', () {
      // Two thirds of 1,500 and of 1,200 kcal.
      expect(of(_food(days(8, 1001))), isNotEmpty);
      expect(of(_food(days(8, 999))), isEmpty);
      expect(of(_food(days(8, 801)), gender: 'female'), isNotEmpty);
      expect(of(_food(days(8, 799)), gender: 'female'), isEmpty);
    });

    test('the weekend with three days on both sides', () {
      // 24 December is a Thursday: 4, 5, 11, 12 days ago are the weekends.
      expect(of(_food(days(10, 1800))).keys, isNot(contains('food_weekend')));
      expect(of(_food(days(11, 1800)))['food_weekend'],
          {'weekday_kcal': 1800, 'weekend_kcal': 1800});
    });
  });

  test('what is sent: every line, or only the allowed ones with a flag', () {
    final lines = <ReviewSectionLine>[
      for (final s in ReviewSectionId.values)
        (section: s, code: s.name, values: const {}),
    ];
    List<String> codes(bool reduced) =>
        [for (final l in sectionsToSend(lines, reduced: reduced)) l.code];
    expect(codes(false), ['training', 'strength', 'muscles', 'body', 'food']);
    expect(codes(true), ['training', 'strength', 'muscles']);
    for (final ask in ReviewAsk.values) {
      final r = reviewRequest(ask, 'u', const [], const [],
          sections: sectionsToSend(lines, reduced: false));
      expect(r.containsKey('sections'), ask.writes, reason: ask.name);
    }
  });
}
