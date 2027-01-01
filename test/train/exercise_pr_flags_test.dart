// OI-538 Landing 4e-i-b1: unit cases of `prFlagsOf`, the PR flag rule the
// cloud receives (plan docs/plans/2026-12-01-coach-parity-l4.md "4e-i-b1"
// B1.1). The generated oracle against the app's PR list is
// test/contracts/pr_flag_one_rule_behavioral_test.dart; this file pins the
// cases the oracle cannot see (which KEY on a same-day tie) and names each
// clause.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_flags.dart';

MapEntry<String, Map<String, dynamic>> _w(String key, double kg,
        {String? date, String name = 'Bench Press', String? type}) =>
    MapEntry(key, {
      'exercise_name': name,
      'logging_type': ?type,
      'date': ?date,
      'sets': [
        {'weight_kg': kg, 'reps': 5},
      ],
    });

MapEntry<String, Map<String, dynamic>> _reps(String key, int reps,
        {String? date, String name = 'Push Up'}) =>
    MapEntry(key, {
      'exercise_name': name,
      'logging_type': 'bodyweight_reps',
      'date': ?date,
      'sets': [
        {'reps': reps},
      ],
    });

List<String> _on(Map<String, bool> f) =>
    [for (final e in f.entries) if (e.value) e.key];

void main() {
  test('(a) strictly greater than every earlier day; a first log is a PR', () {
    final f = prFlagsOf([
      _w('exlog_a', 60, date: '2026-10-01'),
      _w('exlog_b', 60, date: '2026-10-02'), // equal, later: not a PR
      _w('exlog_c', 65, date: '2026-10-03'),
      _w('exlog_d', 62.5, date: '2026-10-04'),
    ]);
    expect(_on(f), ['exlog_a', 'exlog_c']);
  });

  test('(b) an equal undated value does not stop a dated row; a higher one does',
      () {
    expect(
      _on(prFlagsOf([
        _w('exlog_u', 70),
        _w('exlog_d', 70, date: '2026-10-05'),
      ])),
      ['exlog_d'],
    );
    expect(
      _on(prFlagsOf([
        _w('exlog_u', 75),
        _w('exlog_d', 70, date: '2026-10-05'),
      ])),
      isEmpty,
    );
    // The undated row walked LAST: the same answer (the app's dated row wins
    // an equal value whatever the walk order).
    expect(
      _on(prFlagsOf([
        _w('exlog_d', 70, date: '2026-10-05'),
        _w('exlog_u', 70),
      ])),
      ['exlog_d'],
    );
  });

  test('an undated row is never a PR', () {
    expect(_on(prFlagsOf([_w('exlog_u', 100)])), isEmpty);
  });

  test('(c) same day: only the best row; on a tie, the FIRST key walked', () {
    expect(
      _on(prFlagsOf([
        _w('exlog_1', 60, date: '2026-10-05'),
        _w('exlog_2', 70, date: '2026-10-05'),
      ])),
      ['exlog_2'],
    );
    expect(
      _on(prFlagsOf([
        _w('exlog_1', 70, date: '2026-10-05'),
        _w('exlog_2', 70, date: '2026-10-05'),
      ])),
      ['exlog_1'],
    );
    // Both key orders: the first WALKED wins, not a fixed key.
    expect(
      _on(prFlagsOf([
        _w('exlog_2', 70, date: '2026-10-05'),
        _w('exlog_1', 70, date: '2026-10-05'),
      ])),
      ['exlog_2'],
    );
  });

  test('a back-dated row: compared by day, not by walk order', () {
    final f = prFlagsOf([
      _w('exlog_late', 80, date: '2026-10-09'),
      _w('exlog_early', 90, date: '2026-10-01'),
    ]);
    // The earlier day holds 90, so the later 80 is not a PR.
    expect(_on(f), ['exlog_early']);
  });

  test('values by type: reps for a bodyweight row, never a weight', () {
    final f = prFlagsOf([
      _reps('exlog_1', 20, date: '2026-10-01'),
      _reps('exlog_2', 25, date: '2026-10-02'),
      _reps('exlog_3', 22, date: '2026-10-03'),
    ]);
    expect(_on(f), ['exlog_1', 'exlog_2']);
  });

  test('cardio: km when the name has any km, else seconds', () {
    MapEntry<String, Map<String, dynamic>> run(String k, String d,
            {double? km, int? sec}) =>
        MapEntry(k, {
          'exercise_name': 'Running',
          'logging_type': 'cardio',
          'date': d,
          'sets': [
            {'duration_sec': ?sec, 'distance_km': ?km},
          ],
        });
    // With km somewhere: a 1800 s row with no km has value 0, never above 5 km.
    expect(
      _on(prFlagsOf([
        run('exlog_1', '2026-10-01', km: 5, sec: 1500),
        run('exlog_2', '2026-10-02', sec: 1800),
      ])),
      ['exlog_1'],
    );
    // No km anywhere: seconds.
    expect(
      _on(prFlagsOf([
        run('exlog_1', '2026-10-01', sec: 1500),
        run('exlog_2', '2026-10-02', sec: 1800),
      ])),
      ['exlog_1', 'exlog_2'],
    );
    // km only on an UNDATED row still makes the name a km name: a dated
    // seconds-only row then has no value.
    expect(
      _on(prFlagsOf([
        MapEntry('exlog_u', <String, dynamic>{
          'exercise_name': 'Running',
          'logging_type': 'cardio',
          'sets': [
            {'distance_km': 3.0},
          ],
        }),
        run('exlog_1', '2026-10-01', sec: 1800),
      ])),
      isEmpty,
    );
  });

  test('name keys: case and spaces join one group; an empty name is never a PR',
      () {
    final f = prFlagsOf([
      _w('exlog_1', 60, date: '2026-10-01', name: ' bench press'),
      _w('exlog_2', 55, date: '2026-10-02', name: 'BENCH PRESS '),
      _w('exlog_3', 99, date: '2026-10-02', name: '  '),
    ]);
    expect(_on(f), ['exlog_1']);
  });

  test('a non-String name is no name (never a PR, never a throw)', () {
    final f = prFlagsOf([
      MapEntry('exlog_1', <String, dynamic>{
        'exercise_name': 42,
        'date': '2026-10-01',
        'sets': [
          {'weight_kg': 60.0, 'reps': 5},
        ],
      }),
    ]);
    expect(f, {'exlog_1': false});
  });

  test("the app's day: created_at when there is no date; a bad date is undated",
      () {
    MapEntry<String, Map<String, dynamic>> row(
            String k, double kg, Map<String, dynamic> day) =>
        MapEntry(k, {
          'exercise_name': 'Bench Press',
          ...day,
          'sets': [
            {'weight_kg': kg, 'reps': 5},
          ],
        });
    // Row a: no `date`, the KEY says 10-09, created_at says 10-02. Ruled on
    // 10-02 (the app's day): a is the first day, and b (10-05, 62 > 60) beats
    // it. Ruled on the key's day, b would come first and a (60 < 62) would
    // not be a PR.
    expect(
      _on(prFlagsOf([
        row('exlog_2026-10-09_a', 60,
            {'created_at': '2026-10-02T06:00:00.000Z'}),
        row('exlog_2026-10-05_b', 62, {'date': '2026-10-05'}),
      ])),
      ['exlog_2026-10-09_a', 'exlog_2026-10-05_b'],
    );
    // A malformed `date` is undated (as in the app's PR walk): its value is
    // the floor for every day, so 98 on 10-07 is not a PR and 99 on 10-08 is.
    expect(
      _on(prFlagsOf([
        row('exlog_2026-10-07_c', 99, {'date': 'garbage'}),
        row('exlog_2026-10-07_e', 98, {'date': '2026-10-07'}),
        row('exlog_2026-10-08_d', 99, {'date': '2026-10-08'}),
      ])),
      ['exlog_2026-10-08_d'],
    );
  });

  test('a row with no value is not a PR and does not raise the bar', () {
    final f = prFlagsOf([
      MapEntry('exlog_0', <String, dynamic>{
        'exercise_name': 'Bench Press',
        'date': '2026-10-01',
      }),
      _w('exlog_1', 60, date: '2026-10-02'),
    ]);
    expect(_on(f), ['exlog_1']);
  });

  test('one answer for every key, including skipped rows', () {
    final input = [
      _w('exlog_1', 60, date: '2026-10-01'),
      _w('exlog_2', 0, date: '2026-10-02'),
      _w('exlog_3', 70, name: ''),
    ];
    expect(prFlagsOf(input).keys.toList(), ['exlog_1', 'exlog_2', 'exlog_3']);
  });

  test('the yielding form pauses once between name groups, never inside one',
      () async {
    final rows = [
      _w('exlog_2026-09-01_a', 60, date: '2026-09-01', name: 'Bench'),
      _w('exlog_2026-09-01_b', 80, date: '2026-09-01', name: 'Squat'),
      _w('exlog_2026-09-02_a', 70, date: '2026-09-02', name: 'Bench'),
      _w('exlog_2026-09-02_c', 50, date: '2026-09-02', name: 'Row'),
    ];
    var pauses = 0;
    final out = await prFlagsOfYielding(rows, yieldNow: () async => pauses++);
    expect(pauses, 2, reason: 'three groups');
    expect(out, prFlagsOf(rows));
  });

  test('the default pause lets the event loop run (a timer fires first)',
      () async {
    final rows = [
      _w('exlog_2026-09-01_a', 60, date: '2026-09-01', name: 'Bench'),
      _w('exlog_2026-09-01_b', 80, date: '2026-09-01', name: 'Squat'),
    ];
    var timerFired = false;
    Timer.run(() => timerFired = true);
    var firedBeforeEnd = false;
    await prFlagsOfYielding(rows).then((_) => firedBeforeEnd = timerFired);
    expect(firedBeforeEnd, isTrue,
        reason: 'a microtask-only pause would finish before any timer');
  });

  test('a malformed row (non-String logging_type) is not flagged and does not '
      'stop the rule', () {
    final out = prFlagsOf([
      MapEntry('exlog_2026-09-01_a', {
        'exercise_name': 'Bench',
        'logging_type': 7,
        'date': '2026-09-01',
        'sets': [
          {'weight_kg': 90.0, 'reps': 5},
        ],
      }),
      _w('exlog_2026-09-02_a', 60, date: '2026-09-02', name: 'Bench'),
    ]);
    expect(out['exlog_2026-09-01_a'], isFalse);
    expect(out['exlog_2026-09-02_a'], isTrue);
  });

  test('a long one-name group pauses every kPrFlagsRowsPerStep rows, with the '
      'same result', () async {
    expect(kPrFlagsRowsPerStep, 250);
    final rows = [
      for (var k = 0; k < 600; k++)
        _w('exlog_k${k.toString().padLeft(4, '0')}', 40.0 + (k * 37 % 50),
            date: DateTime.utc(2024, 1, 1)
                .add(Duration(days: k))
                .toIso8601String()
                .substring(0, 10),
            name: 'Bench'),
    ];
    var pauses = 0;
    final out = await prFlagsOfYielding(rows, yieldNow: () async => pauses++);
    expect(pauses, 2, reason: 'rows 250 and 500 of one group');
    expect(out, prFlagsOf(rows));
  });
}
