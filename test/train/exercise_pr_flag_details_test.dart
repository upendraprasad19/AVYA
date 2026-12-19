// OI-538 Landing 4e-i-b2a-i: `prFlagDetailsOf`, the rule's per-row details the
// device readers show (plan docs/plans/2026-12-01-coach-parity-l4.md
// "4e-i-b2a-i", v4 A narrowed by v5 A). The same walk as `prFlagsOf`: the
// generated oracle (bool map == details' isPr) is in
// test/contracts/pr_flag_one_rule_behavioral_test.dart.

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_flags.dart';

MapEntry<String, Map<String, dynamic>> _w(String key, double kg,
        {String? date, String name = 'Bench Press'}) =>
    MapEntry(key, {
      'exercise_name': name,
      'date': ?date,
      'sets': [
        {'weight_kg': kg, 'reps': 5},
      ],
    });

void main() {
  test('every input key is present; a nameless row is PrFlag.none', () {
    final d = prFlagDetailsOf([
      _w('exlog_a', 60, date: '2026-10-01'),
      _w('exlog_b', 50, date: '2026-10-02'),
      const MapEntry('exlog_noname', {
        'date': '2026-10-03',
        'sets': [
          {'weight_kg': 99, 'reps': 1},
        ],
      }),
      const MapEntry('exlog_badname', {
        'exercise_name': 42,
        'date': '2026-10-03',
        'sets': [
          {'weight_kg': 99, 'reps': 1},
        ],
      }),
    ]);
    expect(d.keys.toSet(),
        {'exlog_a', 'exlog_b', 'exlog_noname', 'exlog_badname'});
    expect(d['exlog_noname'], same(PrFlag.none));
    expect(d['exlog_badname'], same(PrFlag.none));
    expect(d['exlog_a']!.isPr, isTrue);
    expect(d['exlog_a']!.text, '60 kg');
    // A valued row that is not a PR keeps its value and text.
    expect(d['exlog_b']!.isPr, isFalse);
    expect(d['exlog_b']!.value!.value, 50);
    expect(d['exlog_b']!.text, '50 kg');
  });

  test('text is the PR list formatter: 82.5 kg, integer kg, reps, timed, cardio',
      () {
    final d = prFlagDetailsOf([
      _w('exlog_kg', 82.5, date: '2026-10-01'),
      _w('exlog_int', 100, date: '2026-10-01', name: 'Squat'),
      const MapEntry('exlog_reps', {
        'exercise_name': 'Push Up',
        'logging_type': 'bodyweight_reps',
        'date': '2026-10-01',
        'sets': [
          {'reps': 12},
          {'reps': 15},
        ],
      }),
      const MapEntry('exlog_timed', {
        'exercise_name': 'Plank',
        'logging_type': 'timed',
        'date': '2026-10-01',
        'sets': [
          {'duration_sec': 150},
        ],
      }),
      const MapEntry('exlog_run', {
        'exercise_name': 'Run',
        'logging_type': 'cardio',
        'date': '2026-10-01',
        'sets': [
          {'duration_sec': 1500, 'distance_km': 5.0},
        ],
      }),
      const MapEntry('exlog_bike', {
        'exercise_name': 'Bike',
        'logging_type': 'cardio',
        'date': '2026-10-01',
        'sets': [
          {'duration_sec': 1200},
        ],
      }),
    ]);
    for (final k in d.keys) {
      expect(d[k]!.isPr, isTrue, reason: k);
    }
    expect(d['exlog_kg']!.text, '82.5 kg');
    expect(d['exlog_int']!.text, '100 kg');
    expect(d['exlog_reps']!.text, '15 reps');
    expect(d['exlog_timed']!.text, '2m 30s');
    expect(d['exlog_run']!.value!.unit, 'km');
    expect(d['exlog_run']!.text, '5.0 km');
    expect(d['exlog_bike']!.value!.unit, 'sec');
    expect(d['exlog_bike']!.text, '20 min');
  });

  test('the isPr of every key equals prFlagsOf (one walk, one rule)', () {
    final rows = [
      _w('exlog_u', 70),
      _w('exlog_a', 60, date: '2026-10-01'),
      _w('exlog_b', 70, date: '2026-10-02'),
      _w('exlog_c', 70, date: '2026-10-02'),
      _w('exlog_d', 75, date: '2026-10-03'),
      _w('exlog_e', 74, date: '2026-10-04'),
    ];
    final bools = prFlagsOf(rows);
    final d = prFlagDetailsOf(rows);
    expect({for (final e in d.entries) e.key: e.value.isPr}, bools);
    expect([for (final e in d.entries) if (e.value.isPr) e.key],
        ['exlog_b', 'exlog_d']);
  });

  test('an undated row keeps its value (it only sets the floor); no value '
      'prints nothing (B-pass N49, N50)', () {
    final d = prFlagDetailsOf([
      _w('exlog_u', 70),
      _w('exlog_a', 60, date: '2026-10-01'),
    ]);
    expect(d['exlog_u']!.isPr, isFalse);
    expect(d['exlog_u']!.value!.value, 70);
    expect(d['exlog_u']!.text, '70 kg');
    expect(PrFlag.none.text, '');
    expect(const PrFlag(isPr: true).text, '');
  });

  test('NaN: never flagged (it masks a day it is walked first on); '
      '+Infinity: flagged with empty text', () {
    // A per-set NaN never reaches the walk (the per-set max skips it); a NaN
    // VALUE comes only from the top-level weight of a type with no per-set
    // read (the `default` arm of `exercisePrValueOfRow`).
    MapEntry<String, Map<String, dynamic>> top(String key, double kg) =>
        MapEntry(key, {
          'exercise_name': 'Sled',
          'logging_type': 'other',
          'date': '2026-10-01',
          'weight_kg': kg,
        });
    final d = prFlagDetailsOf([
      top('exlog_nan', double.nan),
      top('exlog_after_nan', 50),
      _w('exlog_inf', double.infinity, date: '2026-10-02', name: 'Row'),
    ]);
    expect(d['exlog_nan']!.isPr, isFalse);
    expect(d['exlog_after_nan']!.isPr, isFalse);
    expect(d['exlog_inf']!.isPr, isTrue);
    expect(d['exlog_inf']!.text, '');
  });

  test('a malformed row has no value and is none', () {
    final d = prFlagDetailsOf([
      const MapEntry('exlog_bad', {
        'exercise_name': 'Bench Press',
        'logging_type': 7,
        'date': '2026-10-01',
        'sets': [
          {'weight_kg': 50, 'reps': 5},
        ],
      }),
    ]);
    expect(d['exlog_bad'], same(PrFlag.none));
  });
}
