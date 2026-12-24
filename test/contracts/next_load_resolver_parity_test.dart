@Timeout(Duration(minutes: 5))
library;

// AS5a-1a (docs/plans/athlete-state-as5a1a-next-load-rule.md, T2): moving the
// load rule into next_load.dart changed no plan weight. The WHOLE old resolver
// (frozen from cf4a9a00a) and the new one read the same Hive rows, flags and
// profile; the whole maps are compared, keys included. One difference is meant
// (flip-learned-try.md, T6): a lower-body lift under 50 kg steps 2.5 kg, not 5.

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_engine_flags.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/progression_resolver.dart';

import '../helpers/frozen_progression_resolver.dart';
import '../helpers/hive_test_setup.dart';

final _now = DateTime(2026, 7, 13, 12);

String _day(int ago) => istDateStr(_now.subtract(Duration(days: ago)));

/// Every lift the fixtures wrote, with the range and id a plan would pass.
final _names = <String>[];
final _ranges = <String, String?>{};
final _ids = <String, String?>{};
var _rows = 0;

const _rangeCases = <String?>[
  '8-12', '5-8', '3-5', '15-20', '5-5', ' 8 - 12', '12-8', '5', 'AMRAP', '30s',
  null,
];

/// Upper, lower, and names whose keyword only looks like a lower-body lift.
const _families = ['Bench Press', 'Back Squat', 'Leg Raise', 'Good Morning'];

String _lift(String label, {String? range, String? id}) {
  final n = '${_families[_names.length % _families.length]} $label '
      '${_names.length}';
  _names.add(n);
  _ranges[n] = range;
  _ids[n] = id;
  return n;
}

Future<void> _put(String name, Object? date, Map<String, dynamic> extra) =>
    HiveService.instance.workoutBox.put(
        'exlog_${(_rows++).toString().padLeft(6, '0')}',
        {'exercise_name': name, 'date': date, ...extra});

Map<String, dynamic> _sets(Object weight, Object reps) => {
      'logging_type': 'weight_reps',
      'sets': [
        {'weight_kg': weight, 'reps_completed': reps}
      ],
    };

Future<void> _writeFixtures() async {
  // 1. One session: every range x reps 0..15.
  for (final range in _rangeCases) {
    for (var reps = 0; reps <= 15; reps++) {
      await _put(_lift('one', range: range), _day(3), _sets(42.5, reps));
    }
  }
  // 2. Several sessions around the bottom of the range, days and order mixed.
  for (final range in ['8-12', '5-8', null]) {
    for (final a in [4, 8, 12]) {
      for (final b in [4, 8, 12]) {
        final n = _lift('two', range: range);
        await _put(n, _day(2), _sets(40, a));
        await _put(n, _day(5), _sets(45, b));
        final m = _lift('two reversed', range: range);
        await _put(m, _day(5), _sets(45, b));
        await _put(m, _day(2), _sets(40, a));
        final f = _lift('four', range: range);
        await _put(f, _day(1), _sets(50, a));
        await _put(f, _day(1), _sets(52.5, b)); // same day twice
        await _put(f, _day(4), _sets(47.5, b));
        await _put(f, _day(9), _sets(45, 12));
      }
    }
  }
  // 3. Gaps on both sides of every band edge.
  for (final ago in [0, 1, 6, 7, 8, 20, 21, 22, 34, 35, 36, 90, -2]) {
    for (final reps in [3, 9, 13]) {
      await _put(
          _lift('gap', range: '8-12'), _day(ago), _sets(60, reps));
    }
  }
  // 4. Row shapes.
  final shapes = <Map<String, dynamic>>[
    {'weight_kg': 50, 'reps_completed': 30},
    {'weight_kg': '47.5', 'reps_completed': '24', 'sets': <dynamic>[]},
    {'logging_type': null, 'weight_kg': 40.0, 'reps_completed': 8.6},
    for (final t in [
      'weight_reps', 'weighted_bodyweight', 'bodyweight_reps', 'timed',
      'cardio', 'distance', 'reps_only', 'something_new', //
    ])
      {
        'logging_type': t,
        'sets': [
          {'weight_kg': 20, 'reps': 12},
          {'weight_kg': 40, 'reps': 9},
        ],
      },
    {
      'sets': [
        {'weight_kg': '35', 'reps_completed': '11'},
        {'weight_kg': 35.0, 'reps_completed': 4}, // equal weight: first wins
        'not a map',
        {'reps': 5},
      ],
    },
    {
      'sets': [
        {'weight_kg': 30, 'reps_completed': 7, 'reps': 13},
      ],
    },
    {
      'sets': [
        {'weight_kg': 30},
      ],
    },
    {'weight_kg': 0, 'reps_completed': 10},
    {'weight_kg': -20, 'reps_completed': 10},
    {
      'weight_kg': 25,
      'sets': [
        {'weight_kg': 0, 'reps': 10},
      ],
    },
    _sets(1.0, 2), _sets(2.5, 2), // the back-off floor
    _sets(5, 8), _sets(100, 1), _sets(3, 12), // the cap binds
  ];
  for (final range in ['8-12', null]) {
    for (final s in shapes) {
      final n = _lift('shape', range: range);
      await _put(n, _day(2), s);
      await _put(n, _day(6), _sets(1.5, 2));
      await _put(_lift('shape alone', range: range), _day(2), s);
    }
  }
  // 5. Dates: timestamps beside date-only strings, unusable ones, ties.
  final d = _lift('timestamp', range: '8-12');
  await _put(d, '${_day(3)}T22:30:00.000Z', _sets(60, 5));
  await _put(d, _day(3), _sets(62.5, 5));
  await _put(d, '${_day(10)}T01:00:00.000', _sets(60, 5));
  final far = _lift('old timestamp', range: '8-12');
  await _put(far, '${_day(8)}T23:59:59.000', _sets(60, 12));
  final bad = _lift('bad dates', range: '8-12');
  await _put(bad, null, _sets(60, 12));
  await _put(bad, 'yesterday', _sets(60, 12));
  final mixed = _lift('bad and good dates', range: '8-12');
  await _put(mixed, 'yesterday', _sets(90, 12));
  await _put(mixed, _day(4), _sets(60, 12));
  final tie = _lift('tie', range: '8-12');
  await _put(tie, _day(4), _sets(60, 6));
  await _put(tie, _day(4), _sets(50, 12));
  // 6. Ids: newer than the name row, older, same day, duplicated, id only.
  for (final (label, nameAgo, idAgo) in [
    ('id newer', 6, 2), ('id older', 2, 6), ('id same day', 3, 3), //
    // The two rows sit in different decay bands: the chosen row's date counts.
    ('id newer, other band', 9, 3), ('id older, other band', 3, 30),
  ]) {
    for (final reps in [4, 9, 12]) {
      final id = 'E$label$reps';
      final n = _lift(label, range: '8-12', id: id);
      await _put(n, _day(nameAgo), _sets(60, 5));
      await _put('Old name of $n', _day(idAgo),
          {..._sets(55, reps), 'exercise_id': id});
      await _put(n, _day(12), {..._sets(65, 5), 'exercise_id': id});
    }
  }
  final only = _lift('id only', range: '8-12', id: 'E-only');
  await _put('Other name of $only', _day(2),
      {..._sets(55, 12), 'exercise_id': 'E-only'});
  final empty = _lift('empty id', range: '8-12', id: '');
  await _put(empty, _day(2), {..._sets(55, 12), 'exercise_id': ''});
  _lift('never logged', range: '8-12');
  // Rows the scan must skip.
  await HiveService.instance.workoutBox.put('exlog_not_a_map', 'x');
  await HiveService.instance.workoutBox
      .put('schedule_x', {'exercise_name': _names.first, 'date': _day(0)});
}

String? _onboarded(int daysAgo) =>
    _now.subtract(Duration(days: daysAgo)).toUtc().toIso8601String();

final _profiles = <String, Map<String, dynamic>?>{
  'none': null,
  'beginner 30d': {
    'fitness_experience': 'beginner',
    'onboarding_completed_at': _onboarded(30),
  },
  'beginner 119d': {
    'fitness_experience': 'beginner',
    'onboarding_completed_at': _onboarded(119),
  },
  'beginner 120d': {
    'fitness_experience': 'beginner',
    'onboarding_completed_at': _onboarded(120),
  },
  'beginner in the future': {
    'fitness_experience': 'beginner',
    'onboarding_completed_at': _onboarded(-5),
  },
  'beginner, malformed date': {
    'fitness_experience': 'beginner',
    'onboarding_completed_at': 'soon',
  },
  'beginner, no date': {'fitness_experience': 'beginner'},
  'Beginner, capital': {
    'fitness_experience': 'Beginner',
    'onboarding_completed_at': _onboarded(30),
  },
  'intermediate': {
    'fitness_experience': 'intermediate',
    'onboarding_completed_at': _onboarded(30),
  },
  'experience is not text': {
    'fitness_experience': 7,
    'onboarding_completed_at': _onboarded(30),
  },
};

Map<String, double> _new(int phase) => ProgressionResolver.resolve(
    phase: phase, exerciseNames: _names, repRanges: _ranges, exerciseIds: _ids);
Map<String, double> _old(int phase) => FrozenProgressionResolver.resolve(
    phase: phase, exerciseNames: _names, repRanges: _ranges, exerciseIds: _ids);

/// The graded rule's map beside the old one: only a lower-body lift under the bar
/// may be lighter, by the 2.5 kg of its step (less where the cap cut the old
/// number). Returns how many were.
int _onlyLegsLighter(
    Map<String, double> got, Map<String, double> want, String reason) {
  var lighter = 0;
  expect(got.keys, want.keys, reason: reason);
  for (final n in got.keys) {
    final less = want[n]! - got[n]!;
    if (less == 0) continue;
    final legs = n.startsWith('Back Squat') || n.startsWith('Leg Raise');
    expect(legs && want[n]! < 55 && less > 0 && less <= 2.5, isTrue,
        reason: '$reason, $n: -$less');
    lighter++;
  }
  return lighter;
}

void main() {
  setUp(() async {
    final dir = await setUpHiveForTests();
    addTearDown(() => tearDownHiveForTests(dir));
    setTestClockTo(_now);
    addTearDown(resetTestClock);
    // The frozen copy is from before OI-730.
    await HiveService.instance.configBox
        .put('disable_prescribed_reps_progress', true);
    _names.clear();
    _ranges.clear();
    _ids.clear();
    _rows = 0;
    await _writeFixtures();
  });

  test('every flag x every profile: the same map as the frozen resolver, but '
      'for the light leg step', () async {
    final config = HiveService.instance.configBox;
    final seen = <String>{};
    var lighter = 0;
    for (final entry in _profiles.entries) {
      entry.value == null
          ? await HiveService.instance.userBox.delete('profile')
          : await HiveService.instance.userBox.put('profile', entry.value);
      for (var bits = 0; bits < 8; bits++) {
        await config.put('disable_graded_progression', bits & 1 != 0);
        await config.put('disable_detraining_decay', bits & 2 != 0);
        await config.put('disable_exercise_id_history', bits & 4 != 0);
        final want = _old(2);
        final reason = '${entry.key}, switches $bits';
        if (bits & 1 == 0) {
          lighter += _onlyLegsLighter(_new(2), want, reason);
        } else {
          expect(_new(2), want, reason: reason);
        }
        expect(want.length, greaterThan(200));
        seen.add(want.entries.map((e) => '${e.key}${e.value}').join());
      }
    }
    // The switches and profiles moved the numbers, so the loop is not vacuous.
    expect(seen.length, greaterThanOrEqualTo(12));
    expect(lighter, greaterThan(0));
  });

  test('the fixtures reach progress, hold, back-off, the cap and the decay',
      () async {
    final m = _new(2);
    double at(String label) =>
        m[_names.firstWhere((n) => n.contains(label))]!;
    final ones = [
      for (final n in _names)
        if (n.contains(' one ')) m[n]!
    ];
    expect(ones.where((w) => w > 42.5), isNotEmpty, reason: 'progress');
    expect(ones.where((w) => w == 42.5), isNotEmpty, reason: 'hold');
    expect(ones.where((w) => w < 42.5), isNotEmpty, reason: 'back-off');
    expect(m.values, contains(4.2), reason: '3 kg x 12 is capped at 4.2');
    expect(
        {for (final n in _names) if (n.contains(' gap ')) m[n]!}.length,
        greaterThan(6),
        reason: 'each decay band gives its own numbers');
    expect(at('bad and good dates'), greaterThan(60));
    expect(m.keys.where((k) => k.contains('bad dates')), isEmpty);
    expect(m.keys.where((k) => k.contains('never logged')), isEmpty);
    expect(m.keys.where((k) => k.contains('id only')), hasLength(1));
  });

  test('AS5a-1b switch ON: the same map for everyone but a beginner, and '
      'for a beginner with the graded rule off', () async {
    await PlanEngineFlags.debugSetLearnedNextLoad(true);
    for (final entry in _profiles.entries) {
      entry.value == null
          ? await HiveService.instance.userBox.delete('profile')
          : await HiveService.instance.userBox.put('profile', entry.value);
      final linear = const {
        'beginner 30d', 'beginner 119d', 'beginner in the future', //
      }.contains(entry.key);
      final want = _old(2);
      final got = _new(2);
      if (!linear) {
        _onlyLegsLighter(got, want, entry.key);
        continue;
      }
      // Below the range the beginner holds: never above the old number, equal
      // from the bottom of the range up.
      expect(got.keys, want.keys);
      expect(got, isNot(want));
      for (final n in got.keys) {
        expect(got[n]!, lessThanOrEqualTo(want[n]!), reason: n);
      }
      await HiveService.instance.configBox
          .put('disable_graded_progression', true);
      expect(_new(2), _old(2), reason: '${entry.key}, graded off');
      await HiveService.instance.configBox.delete('disable_graded_progression');
    }
  });

  test('one row whose date is not text: both give up on every lift', () async {
    await HiveService.instance.workoutBox.put('exlog_zzz_bad',
        {'exercise_name': _names.first, 'date': 20260701, ..._sets(60, 12)});
    expect(_new(2), _old(2));
    expect(_new(2), isEmpty, reason: 'the cast throws; the outer catch owns it');
  });

  test('phase 1 answers nothing, and a closed box answers nothing', () async {
    expect(_new(1), isEmpty);
    expect(_old(1), isEmpty);
    await HiveService.instance.workoutBox.close();
    expect(_new(2), _old(2));
    expect(_new(2), isEmpty);
  });
}
