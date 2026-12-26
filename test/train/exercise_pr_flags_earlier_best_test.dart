// OI-538 Landing 4e-i-b3-i: `PrFlag.earlierBest` / `beaten` / `nameKey` /
// `day` from the one PR walk (`prFlagDetailsOf`, plan "4e-i-b3-i" v1.1 [17
// P2-2] and v1.2 [19 F3]). Pure: no Hive.
//
// Run: flutter test test/train/exercise_pr_flags_earlier_best_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_flags.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_series.dart';

Map<String, dynamic> kg(String name, String? date, double w) => {
      'exercise_name': name,
      'date': ?date,
      'logging_type': 'weight_reps',
      'sets': [
        {'weight_kg': w, 'reps': 8},
      ],
    };

Map<String, PrFlag> details(List<Map<String, dynamic>> rows) =>
    prFlagDetailsOf([
      for (var i = 0; i < rows.length; i++) MapEntry('k$i', rows[i]),
    ]);

void main() {
  test('a first-ever log is a PR with no earlier best, not beaten', () {
    final f = details([kg('Bench', '2026-03-01', 100)])['k0']!;
    expect(f.isPr, isTrue);
    expect(f.earlierBest, isNull);
    expect(f.beaten, isFalse);
    expect(f.nameKey, 'bench');
    expect(f.day, '2026-03-01');
  });

  test('a heavier later day is beaten, "was" the earlier day', () {
    final d = details(
        [kg('Bench', '2026-03-01', 100), kg('Bench', '2026-03-02', 110)]);
    expect(d['k1']!.beaten, isTrue);
    expect(d['k1']!.earlierBest!.value, 100);
    expect(d['k1']!.earlierBestText, '100 kg');
    expect(d['k1']!.text, '110 kg');
  });

  test('a tie across days: the later day is not a PR; the earlier best is the '
      'FIRST day', () {
    final d = details([
      kg('Bench', '2026-03-01', 100),
      kg('Bench', '2026-03-02', 100),
      kg('Bench', '2026-03-03', 110),
    ]);
    expect(d['k1']!.isPr, isFalse);
    expect(d['k1']!.earlierBest, isNull, reason: 'only flagged rows carry it');
    expect(d['k2']!.beaten, isTrue);
    expect(d['k2']!.earlierBest!.value, 100);
  });

  // OI-538 4e-i-b3-ii-b (spec 29-F1, mutant P3): the walk's running-best
  // update is strict too, so a later tie never replaces the FIRST day's row
  // as the "was". Only its text can show it: a hold and a cardio row are both
  // seconds, printed differently.
  test('a tie across days keeps the FIRST day\'s row as the earlier best '
      '(its text, not the later tie\'s)', () {
    Map<String, dynamic> secs(String date, String type, int s) => {
          'exercise_name': 'Wall Sit',
          'date': date,
          'logging_type': type,
          'sets': [
            {'duration_sec': s},
          ],
        };
    final d = details([
      secs('2026-03-01', 'timed', 90),
      secs('2026-03-02', 'cardio', 90),
      secs('2026-03-03', 'timed', 120),
    ]);
    expect(d['k1']!.text, isNot(d['k0']!.text));
    expect(d['k1']!.isPr, isFalse);
    expect(d['k2']!.beaten, isTrue);
    expect(d['k2']!.earlierBestText, d['k0']!.text);
  });

  // OI-761: an own exercise whose type was changed from reps to kilos.
  Map<String, dynamic> reps(String? date, int n) => {
        'exercise_name': 'My Row',
        'date': ?date,
        'logging_type': 'bodyweight_reps',
        'sets': [
          {'reps': n},
        ],
      };

  test('kilos are never compared with reps, and the old marks stay', () {
    final before = details([reps('2026-03-01', 15), reps('2026-03-02', 30)]);
    expect(before['k1']!.beaten, isTrue);

    final d = details([
      reps('2026-03-01', 15),
      reps('2026-03-02', 30),
      kg('My Row', null, 10),
      kg('My Row', '2026-03-05', 20),
      kg('My Row', '2026-03-08', 22.5),
    ]);
    for (final k in ['k0', 'k1']) {
      expect(d[k]!.isPr, isTrue, reason: k);
      expect(d[k]!.beaten, before[k]!.beaten, reason: k);
      expect(d[k]!.text, before[k]!.text, reason: k);
      expect(d[k]!.earlierBestText, before[k]!.earlierBestText, reason: k);
    }
    expect(d['k3']!.isPr, isTrue, reason: 'the first in kilos');
    expect(d['k3']!.earlierBestText, '10 kg',
        reason: 'the undated row in kilos, not the 30 reps');
    expect(d['k4']!.beaten, isTrue);
    expect(d['k4']!.earlierBestText, '20 kg');
  });

  test('dips with and without a belt, by turns: each kind has its records', () {
    final d = details([
      kg('My Row', '2026-03-01', 10),
      reps('2026-03-02', 12),
      kg('My Row', '2026-03-03', 12.5),
      reps('2026-03-04', 11),
      reps('2026-03-05', 14),
      kg('My Row', '2026-03-05', 12.5),
    ]);
    expect([for (final f in d.values) f.isPr],
        [true, true, true, false, true, false]);
    expect(d['k2']!.earlierBestText, '10 kg');
    expect(d['k4']!.earlierBestText, '12 reps');
    expect(d['k1']!.beaten, isFalse, reason: 'the first in reps');
  });

  test('the unit: the latest day, never the order of the rows; undated rows '
      'only without a dated one', () {
    ({ExercisePrRowValue value, String? day}) row(String unit, String? day) =>
        (
          value: (value: 1, loggingType: 'x', unit: unit, statedUnit: null),
          day: day,
        );
    expect(exercisePrUnitOf([]), isNull);
    final rows = [
      row('reps', '2026-01-02'),
      row('kg', '2026-01-09'),
      row('sec', null),
    ];
    expect(exercisePrUnitOf(rows), 'kg');
    expect(exercisePrUnitOf(rows.reversed), 'kg');
    for (final day in ['2026-01-09', null]) {
      expect(exercisePrUnitOf([row('reps', day), row('kg', day)]), 'kg');
      expect(exercisePrUnitOf([row('kg', day), row('reps', day)]), 'kg');
    }
  });

  test('the earlier best is the strictly earlier days, never the row\'s own '
      'day', () {
    final d = details([
      kg('Bench', '2026-03-01', 90),
      kg('Bench', '2026-03-02', 100),
      kg('Bench', '2026-03-03', 120),
    ]);
    expect(d['k2']!.earlierBest!.value, 100);
    expect(d['k1']!.earlierBest!.value, 90);
  });

  test('B-pass F1: a middle day below the running best never becomes the '
      'earlier best (100, 80, 120 -> was 100)', () {
    final d = details([
      kg('Bench', '2026-03-01', 100),
      kg('Bench', '2026-03-02', 80),
      kg('Bench', '2026-03-03', 120),
    ]);
    expect(d['k2']!.beaten, isTrue);
    expect(d['k2']!.earlierBest!.value, 100);
    expect(d['k2']!.earlierBestText, '100 kg');
  });

  test('B-pass F4: the yielding walk pauses between groups and every '
      'kPrFlagsRowsPerStep rows inside a group', () async {
    final keyed = [
      for (var i = 0; i < 3 * kPrFlagsRowsPerStep; i++)
        MapEntry('b$i', kg('Bench', '2026-03-${(i % 28 + 1).toString().padLeft(2, '0')}', 50.0 + i % 70)),
      MapEntry('s0', kg('Squat', '2026-03-01', 100)),
    ];
    var pauses = 0;
    await prFlagDetailsOfYielding(keyed, yieldNow: () async => pauses++);
    // Bench: 750 rows -> pauses after rows 250 and 500 inside the group; one
    // pause between the two groups.
    expect(pauses, 3);
  });

  test('an undated row above every earlier day is the "was" value', () {
    final d = details([
      kg('Bench', '2026-03-01', 100),
      kg('Bench', null, 120),
      kg('Bench', '2026-03-03', 125),
    ]);
    expect(d['k2']!.beaten, isTrue);
    expect(d['k2']!.earlierBest!.value, 120);
  });

  test('an undated row only: a dated row above it is beaten (was the floor)',
      () {
    final d = details([kg('Bench', null, 100), kg('Bench', '2026-03-02', 110)]);
    expect(d['k1']!.beaten, isTrue);
    expect(d['k1']!.earlierBest!.value, 100);
  });

  test('a dated row tying the undated floor is a PR, not beaten; the dated '
      'earlier row wins a tie with the floor', () {
    final tie = details([kg('Bench', null, 110), kg('Bench', '2026-03-02', 110)]);
    expect(tie['k1']!.isPr, isTrue);
    expect(tie['k1']!.beaten, isFalse);

    final d = details([
      kg('Bench', '2026-03-01', 100),
      kg('Bench', null, 100),
      kg('Bench', '2026-03-03', 105),
    ]);
    expect(d['k2']!.earlierBest!.value, 100);
    // Which row: the dated one (its value object carries the same number,
    // so the day is what tells them apart through the row's own flag).
    expect(identical(d['k2']!.earlierBest, d['k0']!.value), isTrue);
  });

  test('a floor above the day\'s best: no PR', () {
    final d = details([kg('Bench', null, 130), kg('Bench', '2026-03-02', 120)]);
    expect(d['k1']!.isPr, isFalse);
    expect(d['k1']!.beaten, isFalse);
  });

  test('two names never share an earlier best', () {
    final d = details(
        [kg('Bench', '2026-03-01', 100), kg('Squat', '2026-03-02', 140)]);
    expect(d['k1']!.beaten, isFalse);
  });

  test('a malformed row has no value and no name key', () {
    final d = details([
      {'exercise_name': 'Bench', 'date': '2026-03-01', 'logging_type': 7},
      kg('Bench', '2026-03-02', 100),
    ]);
    expect(identical(d['k0'], PrFlag.none), isTrue);
    expect(d['k1']!.beaten, isFalse);
  });

  test('isPr is the push rule for every key (the details walk changes no '
      'flag)', () {
    final rows = [
      kg('Bench', '2026-03-01', 100),
      kg('Bench', null, 120),
      kg('Bench', '2026-03-03', 125),
      kg('Bench', '2026-03-03', 125),
      kg('Squat', '2026-03-01', 140),
      kg('Squat', '2026-03-02', 140),
    ];
    final keyed = [
      for (var i = 0; i < rows.length; i++) MapEntry('k$i', rows[i]),
    ];
    final push = prFlagsOf(keyed);
    final det = prFlagDetailsOf(keyed);
    for (final k in push.keys) {
      expect(det[k]!.isPr, push[k], reason: k);
    }
  });

  test('the yielding details walk gives the same answers', () async {
    final keyed = [
      for (var i = 0; i < 600; i++)
        MapEntry('k$i', kg('Bench', '2026-0${1 + i % 9}-1${i % 9}', 50.0 + i % 70)),
    ];
    final sync = prFlagDetailsOf(keyed);
    final yielded = await prFlagDetailsOfYielding(keyed);
    expect(yielded.keys, sync.keys);
    for (final k in sync.keys) {
      expect(yielded[k]!.isPr, sync[k]!.isPr, reason: k);
      expect(yielded[k]!.beaten, sync[k]!.beaten, reason: k);
      expect(yielded[k]!.earlierBest?.value, sync[k]!.earlierBest?.value,
          reason: k);
    }
  });
}
