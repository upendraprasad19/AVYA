@Timeout(Duration(minutes: 3))
library;

// AS5a-2 (docs/plans/athlete-state-as5a2-lift-progress.md, D1): the history loop
// now keeps the set, not only its estimate. The deload, titration and plateau
// scans read the estimates, so those must not move: the two old bodies are frozen
// below (main at 79532d9a1) and asked over the same rows.

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/e1rm.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/e1rm_history.dart';

import '../helpers/hive_test_setup.dart';

double? _oldSessionMax(Map log) {
  double best = 0;
  final setsRaw = log['sets'];
  if (setsRaw is List) {
    for (final s in setsRaw) {
      if (s is! Map) continue;
      final w = _toDouble(s['weight_kg']);
      if (w == null || w <= 0) continue;
      final reps = _toInt(s['reps_completed'] ?? s['reps']) ?? 0;
      final e = reps > 0 ? w * (1 + reps / 30.0) : w;
      if (e > best) best = e;
    }
  }
  if (best <= 0) {
    final w = _toDouble(log['weight_kg']);
    if (w == null || w <= 0) return null;
    final reps = _toInt(log['reps_completed']) ?? 0;
    best = reps > 0 ? w * (1 + reps / 30.0) : w;
  }
  return best > 0 ? best : null;
}

double? _toDouble(Object? v) {
  if (v is double) return v;
  if (v is int) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
}

int? _toInt(Object? v) {
  if (v is int) return v;
  if (v is double) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}

Map<String, Map<String, double>> _oldByDate(
  Box workoutBox, {
  required String cutoff,
}) {
  final byExercise = <String, Map<String, double>>{};
  for (final key in workoutBox.keys) {
    final k = key.toString();
    if (!k.startsWith('exlog_')) continue;
    final log = workoutBox.get(key);
    if (log is! Map) continue;
    final dateStr = log['date'] as String?;
    if (dateStr == null || dateStr.compareTo(cutoff) < 0) continue;
    final name = log['exercise_name'] as String?;
    if (name == null) continue;
    final e = _oldSessionMax(log);
    if (e == null) continue;
    final dated = byExercise[name] ??= <String, double>{};
    final prev = dated[dateStr];
    if (prev == null || e > prev) dated[dateStr] = e;
  }
  return byExercise;
}

const _weights = <Object?>[
  null, 0, -20, 20, 40.5, 60, 60, 80.0, '62.5', 'heavy', double.nan, //
];
const _reps = <Object?>[null, 0, -3, 1, 5, 8, 10, 11.6, '12', 'many', 30];

Map<String, dynamic> _row(Random r) => {
      if (r.nextInt(12) != 0)
        'exercise_name': ['Bench', 'bench', 'Squat', 'Row'][r.nextInt(4)],
      if (r.nextInt(12) != 0)
        'date': '2026-0${1 + r.nextInt(7)}-1${r.nextInt(10)}',
      'logging_type': ['weight_reps', 'timed', null][r.nextInt(3)],
      if (r.nextInt(3) != 0) 'weight_kg': _weights[r.nextInt(11)],
      if (r.nextInt(3) != 0) 'reps_completed': _reps[r.nextInt(11)],
      if (r.nextInt(5) != 0)
        'sets': r.nextInt(9) == 0
            ? 'none'
            : [
                for (var i = r.nextInt(5); i > 0; i--)
                  r.nextInt(12) == 0
                      ? 7
                      : {
                          'weight_kg': _weights[r.nextInt(11)],
                          r.nextBool() ? 'reps' : 'reps_completed':
                              _reps[r.nextInt(11)],
                        },
              ],
    };

void main() {
  test('one session: the estimate is the old one on 20,000 rows', () {
    final r = Random(5);
    var read = 0;
    for (var i = 0; i < 20000; i++) {
      final row = _row(r);
      final old = _oldSessionMax(row);
      expect(sessionMaxE1rm(row), old, reason: '$row');
      if (old != null) read++;
    }
    expect(read, greaterThan(5000), reason: 'the rows are not all empty');
  });

  test('the set that is kept', () {
    BestSet? best(List<(Object?, Object?)> sets, [Map extra = const {}]) =>
        sessionBestSet({
          ...extra,
          'sets': [
            for (final (w, r) in sets) {'weight_kg': w, 'reps': r}
          ],
        });
    // By estimate, not by weight: 60 x 12 is 84, 70 x 5 is 81.7.
    expect(best([(70, 5), (60, 12)]),
        (weight: 60.0, reps: 12, e1rm: 84.0, heaviest: 70.0, fromSets: true));
    // 60 x 10 and 80 x 0 are both 80: the heavier, in either order.
    for (final sets in [
      [(60, 10), (80, 0)],
      [(80, 0), (60, 10)],
    ]) {
      expect(best(sets), (
        weight: 80.0,
        reps: 0,
        e1rm: 80.0,
        heaviest: 80.0,
        fromSets: true,
      ));
    }
    // No load in the sets: the top-level pair, and it says so.
    expect(best([(0, 8)], {'weight_kg': 50, 'reps_completed': 24}), (
      weight: 50.0,
      reps: 24,
      e1rm: 90.0,
      heaviest: 50.0,
      fromSets: false,
    ));
    expect(best([(0, 8)]), isNull);
    expect(sessionBestSet({'weight_kg': double.nan}), isNull);
  });

  group('over the box', () {
    setUp(() async {
      final dir = await setUpHiveForTests();
      addTearDown(() => tearDownHiveForTests(dir));
    });
    Box box() => HiveService.instance.workoutBox;

    test('the map is the old one, for every cutoff', () async {
      final r = Random(9);
      await box().putAll({
        for (var i = 0; i < 600; i++) '${i % 9 == 0 ? 'wlog' : 'exlog'}_$i': _row(r),
        'exlog_broken': 'text',
      });
      for (final cutoff in ['2026-01-01', '2026-03-15', '2026-07-11', '2027']) {
        final old = _oldByDate(box(), cutoff: cutoff);
        final now = buildE1rmByDate(box(), cutoff: cutoff);
        expect(now, old, reason: cutoff);
        // Map equality ignores the order, and the scans walk it.
        expect(now.keys.toList(), old.keys.toList(), reason: cutoff);
        for (final name in old.keys) {
          expect(now[name]!.keys.toList(), old[name]!.keys.toList(),
              reason: '$cutoff $name');
        }
      }
      expect(_oldByDate(box(), cutoff: '2026-01-01').keys,
          {'Bench', 'bench', 'Squat', 'Row'});
    });

    test('a date that is no text throws, as it did', () async {
      await box().put('exlog_x', {'exercise_name': 'Bench', 'date': 20260101});
      expect(() => _oldByDate(box(), cutoff: ''), throwsA(isA<TypeError>()));
      expect(
          () => buildE1rmByDate(box(), cutoff: ''), throwsA(isA<TypeError>()));
    });

    test('where: asked with the row and its set, a refusal leaves it out',
        () async {
      Map<String, dynamic> row(String name, double kg) => {
            'exercise_name': name,
            'date': '2026-05-01',
            'sets': [
              {'weight_kg': kg, 'reps': 5}
            ],
          };
      await box().putAll({
        'exlog_1': row('Bench', 60),
        'exlog_2': row('Bench', 70),
        'exlog_3': row('Row', 40),
      });
      final got = buildBestSetByDate(box(),
          cutoff: '', where: (r, best) => best.weight != 70);
      expect(got.map((k, v) => MapEntry(k, v['2026-05-01']!.weight)),
          {'Bench': 60.0, 'Row': 40.0});
    });
  });
}
