// AS1a (OI-702): the characterisation matrix of the two profile-based target
// derivations, recorded BEFORE they were routed through one function.
//
// What it pins: for every cell of the fixture, the full outcome (the map, a
// null, or the category of the thrown error) of
//   a        recomputeDerivedTargets(profile, now, bodyFatCalcDisabled: false)
//   a_bf_off recomputeDerivedTargets(profile, now, bodyFatCalcDisabled: true)
//   b        resolveBaseMacroTargets(profile, now)
// A refactor of either site must leave every cell identical: no number, no
// null and no thrown error may change (plan docs/plans/athlete-state-as1a.md).
//
// The fixture stores its INPUTS beside its outcomes; a normal run reads both
// from the file and never regenerates a cell. The cell list below is used only
// by the recorder: RECORD_TARGET_INPUTS_FIXTURE=1 rewrites the file from the
// code as it is, so it is run on the code BEFORE a change, never after.
//
// The fixture proves "unchanged" for the cells it holds and for nothing else.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/fitness_goals.dart';
import 'package:icanbefitter/core/utils/bmr_calculator.dart';
import 'package:icanbefitter/core/utils/nutrition_targets_resolver.dart';
import 'package:icanbefitter/features/profile/services/profile_target_recompute.dart';

const _fixturePath = 'test/fixtures/target_inputs_characterisation.json';
const _columns = <String>['a', 'a_bf_off', 'b'];

// ---------------------------------------------------------------------------
// Encoding: values JSON cannot hold are tagged.
// ---------------------------------------------------------------------------

const _absent = <String, Object?>{r'$absent': true};

Object? _encodeValue(Object? v) {
  if (v is DateTime) return {r'$dt': v.toIso8601String()};
  if (v is double) {
    if (v.isNaN) return {r'$num': 'NaN'};
    if (v == double.infinity) return {r'$num': 'Infinity'};
    if (v == double.negativeInfinity) return {r'$num': '-Infinity'};
  }
  if (v is Map) {
    return {for (final e in v.entries) e.key as String: _encodeValue(e.value)};
  }
  if (v is List) return [for (final e in v) _encodeValue(e)];
  return v;
}

Object? _decodeValue(Object? v) {
  if (v is Map) {
    if (v.length == 1 && v.containsKey(r'$dt')) {
      return DateTime.parse(v[r'$dt'] as String);
    }
    if (v.length == 1 && v.containsKey(r'$num')) {
      switch (v[r'$num']) {
        case 'NaN':
          return double.nan;
        case 'Infinity':
          return double.infinity;
        case '-Infinity':
          return double.negativeInfinity;
      }
      throw StateError('unknown tagged number: $v');
    }
    return <String, dynamic>{
      for (final e in v.entries) e.key as String: _decodeValue(e.value),
    };
  }
  if (v is List) return [for (final e in v) _decodeValue(e)];
  return v;
}

/// A cell's input: the named base with the cell's overrides applied.
Map<String, dynamic> _inputOf(
  Map<String, dynamic> bases,
  Map<String, dynamic> cell,
) {
  final base = _decodeValue(bases[cell['base']])! as Map<String, dynamic>;
  final out = <String, dynamic>{...base};
  final set = (cell['set'] as Map?) ?? const {};
  for (final e in set.entries) {
    final v = e.value;
    if (v is Map && v.length == 1 && v[r'$absent'] == true) {
      out.remove(e.key);
    } else {
      out[e.key as String] = _decodeValue(v);
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// Typed comparison: `78 == 78.0` is true on the VM, so plain equality cannot
// pin that a value stayed an int or stayed a double.
// ---------------------------------------------------------------------------

bool typedEquals(Object? x, Object? y) {
  if (x == null || y == null) return x == null && y == null;
  if (x is int) return y is int && x == y;
  if (x is double) {
    if (y is! double) return false;
    if (x.isNaN || y.isNaN) return x.isNaN && y.isNaN;
    return x == y;
  }
  if (x is String) return y is String && x == y;
  if (x is bool) return y is bool && x == y;
  if (x is List) {
    if (y is! List || x.length != y.length) return false;
    for (var i = 0; i < x.length; i++) {
      if (!typedEquals(x[i], y[i])) return false;
    }
    return true;
  }
  if (x is Map) {
    if (y is! Map || x.length != y.length) return false;
    for (final k in x.keys) {
      if (!y.containsKey(k) || !typedEquals(x[k], y[k])) return false;
    }
    return true;
  }
  return false;
}

// ---------------------------------------------------------------------------
// Outcomes
// ---------------------------------------------------------------------------

String _category(Object e) {
  if (e is TypeError) return 'TypeError';
  if (e is AssertionError) return 'AssertionError';
  if (e is UnsupportedError) return 'UnsupportedError';
  return 'other:${e.runtimeType}';
}

/// `{"map": …}`, `{"null": true}` or `{"throws": "<category>"}`, decoded form
/// (real doubles, real NaN).
Map<String, dynamic> _outcome(Map<String, dynamic>? Function() run) {
  try {
    final r = run();
    if (r == null) return {'null': true};
    return {'map': <String, dynamic>{...r}};
  } catch (e) {
    return {'throws': _category(e)};
  }
}

Map<String, Map<String, dynamic>> _run(
  Map<String, dynamic> profile,
  DateTime now,
) {
  // Each call gets its own copy: a callee that mutated its argument would
  // otherwise leak into the next column.
  return {
    'a': _outcome(() => recomputeDerivedTargets({...profile}, now: now)),
    'a_bf_off': _outcome(() => recomputeDerivedTargets({...profile},
        now: now, bodyFatCalcDisabled: true)),
    'b': _outcome(() => resolveBaseMacroTargets({...profile}, now: now)),
  };
}

String _kind(Map<String, dynamic> outcome) => outcome.keys.single;

// ---------------------------------------------------------------------------
// The recorder's cell list (used ONLY under RECORD_TARGET_INPUTS_FIXTURE=1).
// ---------------------------------------------------------------------------

const _nowY = 2026, _nowM = 6, _nowD = 15;

// Complete, NO stored four-pack (so `b` takes its recompute branch), body fat
// set (so the kill switch changes `a`), and a stored activity_level that
// differs from the one lifestyle + days resolve to.
const _noPack = <String, Object?>{
  'current_weight_kg': 78.5,
  'height_cm': 176.0,
  'date_of_birth': '1994-03-21',
  'gender': 'male',
  'primary_goal': 'lose_fat',
  'lifestyle_activity': 'lightly_active',
  'days_per_week': 4,
  'activity_level': 'light',
  'pace_preference': 'balanced',
  'target_weight_kg': 72.0,
  'body_fat_percent': 22.0,
};

const _packKeys = <String, Object?>{
  'daily_calories': 2100,
  'protein_grams': 150,
  'carb_grams': 210,
  'carbs_grams': 210,
  'fat_grams': 70,
};

const _lifestyles = ['desk_job', 'lightly_active', 'very_active_job'];
const _paces = ['slow', 'balanced', 'aggressive'];
const _numericKeys = [
  'current_weight_kg',
  'height_cm',
  'target_weight_kg',
  'body_fat_percent',
  'days_per_week',
];
const _stringKeys = [
  'date_of_birth',
  'gender',
  'primary_goal',
  'lifestyle_activity',
  'activity_level',
  'pace_preference',
];
// Cast only after the early returns of site A (the lazy casts).
const _lateCastKeys = <String, Object?>{
  'lifestyle_activity': 7,
  'days_per_week': 'x',
  'target_weight_kg': 'x',
  'body_fat_percent': 'x',
  'pace_preference': 7,
};

List<Map<String, Object?>> _buildCells() {
  final cells = <Map<String, Object?>>[];
  void add(String id, String base, [Map<String, Object?> set = const {}]) {
    cells.add({'id': id, 'base': base, if (set.isNotEmpty) 'set': set});
  }

  final activityLevels = BmrCalculator.activityMultipliers.keys.toList();
  final goals = FitnessGoals.tokens;

  // --- the two bases ---
  add('base/no_pack', 'no_pack');
  add('base/pack', 'pack');

  // --- stored pack ---
  for (final k in ['daily_calories', 'protein_grams', 'fat_grams']) {
    add('pack/absent/$k', 'pack', {k: _absent});
  }
  add('pack/carb_singular_only', 'pack', {'carbs_grams': _absent});
  add('pack/carb_plural_only', 'pack', {'carb_grams': _absent});
  add('pack/no_carb', 'pack', {'carb_grams': _absent, 'carbs_grams': _absent});
  add('pack/wins_before_casts', 'pack', {'date_of_birth': 123});
  add('pack/wrong_typed_value', 'pack', {'daily_calories': '2100'});
  add('pack/doubles', 'pack', {'daily_calories': 2100.5, 'fat_grams': 70.25});

  // --- per input key ---
  for (final k in _numericKeys) {
    add('key/$k/absent', 'no_pack', {k: _absent});
    add('key/$k/null', 'no_pack', {k: null});
    add('key/$k/zero', 'no_pack', {k: 0});
    add('key/$k/zero_double', 'no_pack', {k: 0.0});
    add('key/$k/negative', 'no_pack', {k: -5});
    add('key/$k/string', 'no_pack', {k: 'abc'});
    add('key/$k/bool', 'no_pack', {k: true});
  }
  add('key/days_per_week/4.5', 'no_pack', {'days_per_week': 4.5});
  add('key/days_per_week/4.0', 'no_pack', {'days_per_week': 4.0});
  add('key/current_weight_kg/int', 'no_pack', {'current_weight_kg': 78});
  add('key/height_cm/int', 'no_pack', {'height_cm': 176});
  add('key/target_weight_kg/int', 'no_pack', {'target_weight_kg': 72});
  add('key/body_fat_percent/int', 'no_pack', {'body_fat_percent': 22});
  for (final k in _stringKeys) {
    add('key/$k/absent', 'no_pack', {k: _absent});
    add('key/$k/null', 'no_pack', {k: null});
    add('key/$k/empty', 'no_pack', {k: ''});
    add('key/$k/int', 'no_pack', {k: 5});
    add('key/$k/bool', 'no_pack', {k: true});
  }
  add('key/date_of_birth/datetime', 'no_pack',
      {'date_of_birth': DateTime(1994, 3, 21)});

  // --- tokens ---
  for (final g in ['male', 'female', 'Male', 'MALE', 'other', 'zz_unknown']) {
    add('token/gender/$g', 'no_pack', {'gender': g});
  }
  for (final g in [...goals, 'zz_unknown']) {
    add('token/goal/$g', 'no_pack', {'primary_goal': g});
    add('token/goal_female/$g', 'no_pack',
        {'primary_goal': g, 'gender': 'female'});
  }
  for (final p in [..._paces, 'zz_unknown']) {
    for (final g in ['lose_fat', 'build_muscle']) {
      add('token/pace/$p/$g', 'no_pack',
          {'pace_preference': p, 'primary_goal': g});
    }
  }

  // --- date of birth shapes (now = 2026-06-15) ---
  const dobs = <String, String>{
    'iso_time': '1994-03-21T00:00:00.000',
    'space_time': '1994-03-21 10:30:00',
    'padded': '  1994-03-21 ',
    'garbage': 'not-a-date',
    'no_such_day': '1994-13-40',
    'future': '2030-01-01',
    'under_one_year': '2026-01-10',
    'one_year_today': '2025-06-15',
    'birthday_today': '1990-06-15',
    'birthday_tomorrow': '1990-06-16',
    'feb_29': '1992-02-29',
    'age_119': '1906-06-16',
    'age_120': '1906-06-15',
    'age_126': '1900-01-01',
    'age_17': '2009-01-01',
  };
  dobs.forEach((name, v) => add('dob/$name', 'no_pack', {'date_of_birth': v}));

  // --- lifestyle x days x stored activity level (body fat left out: the
  //     switch is not what this grid is about, and `a_bf_off` then equals `a`)
  for (final l in <Object?>[_absent, ..._lifestyles, 'zz_unknown']) {
    for (final d in <Object?>[_absent, 1, 3, 4, 5, 6, 7]) {
      for (final al in <Object?>[_absent, ...activityLevels]) {
        String n(Object? v) => identical(v, _absent) ? 'absent' : '$v';
        add('activity/${n(l)}/${n(d)}/${n(al)}', 'no_pack', {
          'lifestyle_activity': l,
          'days_per_week': d,
          'activity_level': al,
          'body_fat_percent': _absent,
        });
      }
    }
  }

  // --- target weight x goal ---
  for (final t in <Object?>[_absent, 0, -5.0, 65.0, 90.0]) {
    for (final g in goals) {
      final n = identical(t, _absent) ? 'absent' : '$t';
      add('target/$n/$g', 'no_pack', {'target_weight_kg': t, 'primary_goal': g});
    }
  }

  // --- body fat x gender ---
  for (final bf in <Object?>[_absent, 0.0, 0.5, 12.0, 35.0, 69.0, 85.0]) {
    for (final g in ['male', 'female']) {
      final n = identical(bf, _absent) ? 'absent' : '$bf';
      add('bodyfat/$n/$g', 'no_pack', {'body_fat_percent': bf, 'gender': g});
    }
  }

  // --- which input throws (the two sites cast in different orders) ---
  add('throw_order/dob_int_weight_null', 'no_pack',
      {'date_of_birth': 123, 'current_weight_kg': null});
  add('throw_order/activity_level_int_lifestyle_set', 'no_pack',
      {'activity_level': 7});
  add('throw_order/activity_level_int_lifestyle_absent', 'no_pack',
      {'activity_level': 7, 'lifestyle_activity': _absent});
  add('throw_order/lifestyle_int_dob_garbage', 'no_pack',
      {'lifestyle_activity': 7, 'date_of_birth': 'not-a-date'});
  add('throw_order/goal_int_gender_null', 'no_pack',
      {'primary_goal': 7, 'gender': null});
  _lateCastKeys.forEach((k, wrong) {
    add('late_cast/$k/plain', 'no_pack', {k: wrong});
    add('late_cast/$k/dob_garbage', 'no_pack',
        {k: wrong, 'date_of_birth': 'not-a-date'});
    add('late_cast/$k/weight_null', 'no_pack',
        {k: wrong, 'current_weight_kg': null});
  });

  // --- non-finite and huge numbers ---
  for (final k in _numericKeys) {
    add('nonfinite/$k/nan', 'no_pack', {k: double.nan});
    add('nonfinite/$k/inf', 'no_pack', {k: double.infinity});
    add('nonfinite/$k/neg_inf', 'no_pack', {k: double.negativeInfinity});
  }
  add('nonfinite/current_weight_kg/1e308', 'no_pack',
      {'current_weight_kg': 1e308});
  add('nonfinite/height_cm/1e308', 'no_pack', {'height_cm': 1e308});

  // --- keys that are no input ---
  add('unrelated/no_pack', 'no_pack', {
    'diet_strategy': 'keto',
    'full_name': 'Test User',
    'daily_calories': 9999,
    'bmr': 1,
    'tdee': 2,
    'water_target_ml': 3,
    'targets_basis_weight_kg': 4.0,
  });

  // --- seeded random combinations ---
  final rnd = Random(20261219);
  T pick<T>(List<T> xs) => xs[rnd.nextInt(xs.length)];
  final pools = <String, List<Object?>>{
    'current_weight_kg': [_absent, 0, 45.0, 62.5, 78, 110.0, 180.5],
    'height_cm': [_absent, 0, 150.0, 165, 176.0, 198.5],
    'date_of_birth': [
      _absent, 'not-a-date', '2009-01-01', '1994-03-21', '1975-11-30',
      '1960-06-15T08:00:00.000', '2026-01-10',
    ],
    'gender': [_absent, 'male', 'female', 'other'],
    'primary_goal': [_absent, ...goals],
    'lifestyle_activity': [_absent, ..._lifestyles],
    'days_per_week': [_absent, 2, 3, 4, 5, 6],
    'activity_level': [_absent, ...activityLevels],
    'pace_preference': [_absent, ..._paces],
    'target_weight_kg': [_absent, 0, 55.0, 70, 95.5],
    'body_fat_percent': [_absent, 0.0, 9.5, 18, 31.0, 48.0],
  };
  for (var i = 0; i < 100; i++) {
    final set = <String, Object?>{};
    pools.forEach((k, pool) => set[k] = pick(pool));
    add('random/${i.toString().padLeft(3, '0')}', 'no_pack', set);
  }
  return cells;
}

String _buildFixtureText() {
  final now = DateTime(_nowY, _nowM, _nowD);
  final bases = <String, dynamic>{
    'no_pack': _encodeValue(_noPack),
    'pack': _encodeValue({..._noPack, ..._packKeys}),
  };
  final buf = StringBuffer()
    ..writeln('{')
    ..writeln('"now":${jsonEncode({'y': _nowY, 'm': _nowM, 'd': _nowD})},')
    ..writeln('"bases":${jsonEncode(bases)},')
    ..writeln('"cells":[');
  final cells = _buildCells();
  final ids = <String>{};
  for (var i = 0; i < cells.length; i++) {
    final cell = <String, dynamic>{
      'id': cells[i]['id'],
      'base': cells[i]['base'],
      if (cells[i]['set'] != null) 'set': _encodeValue(cells[i]['set']),
    };
    if (!ids.add(cell['id'] as String)) {
      throw StateError('duplicate cell id ${cell['id']}');
    }
    // Run on the DECODED input, the same value a normal run will see.
    final round = jsonDecode(jsonEncode(cell)) as Map<String, dynamic>;
    final got = _run(_inputOf(bases, round), now);
    for (final c in _columns) {
      cell[c] = (c != 'a' && typedEquals(got[c], got['a']))
          ? '=a'
          : _encodeValue(got[c]);
    }
    buf.writeln('${jsonEncode(cell)}${i == cells.length - 1 ? '' : ','}');
  }
  buf
    ..writeln(']')
    ..writeln('}');
  return buf.toString();
}

Map<String, dynamic> _storedOutcome(Map<String, dynamic> cell, String column) {
  final v = cell[column];
  if (v == '=a') return _decodeValue(cell['a'])! as Map<String, dynamic>;
  return _decodeValue(v)! as Map<String, dynamic>;
}

/// Runs every cell and compares each of the three outcomes with the recorded
/// one. [diffs] is one entry per differing (cell, column), starting
/// `<id> [<column>]`; [compared] counts the pairs compared, per column.
({List<String> diffs, Map<String, int> compared}) compareWithRecording(
  Map<String, dynamic> bases,
  List<Map<String, dynamic>> cells,
  DateTime now,
) {
  final diffs = <String>[];
  final compared = <String, int>{};
  for (final cell in cells) {
    final got = _run(_inputOf(bases, cell), now);
    for (final c in _columns) {
      final want = _storedOutcome(cell, c);
      final same = typedEquals(got[c], want);
      compared[c] = (compared[c] ?? 0) + 1;
      if (!same) {
        diffs.add('${cell['id']} [$c]\n    recorded: $want\n    now:      '
            '${got[c]}');
      }
    }
  }
  return (diffs: diffs, compared: compared);
}

void main() {
  final record = Platform.environment['RECORD_TARGET_INPUTS_FIXTURE'] == '1';
  if (record) {
    final text = _buildFixtureText();
    File(_fixturePath).writeAsStringSync(text);
    // ignore: avoid_print
    print('recorded $_fixturePath: ${utf8.encode(text).length} bytes');
  }

  late final Map<String, dynamic> fixture;
  late final Map<String, dynamic> bases;
  late final List<Map<String, dynamic>> cells;
  late final DateTime now;

  setUpAll(() {
    final file = File(_fixturePath);
    expect(file.existsSync(), isTrue,
        reason: 'run once with RECORD_TARGET_INPUTS_FIXTURE=1 on the code '
            'BEFORE a change');
    fixture = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    bases = fixture['bases'] as Map<String, dynamic>;
    cells = (fixture['cells'] as List).cast<Map<String, dynamic>>();
    final n = fixture['now'] as Map<String, dynamic>;
    // Local, never UTC: ageYearsOn compares calendar fields.
    now = DateTime(n['y'] as int, n['m'] as int, n['d'] as int);
  });

  test('every cell gives the recorded outcome: same map, same null, same '
      'thrown error', () {
    final r = compareWithRecording(bases, cells, now);
    expect(r.diffs, isEmpty,
        reason: '${r.diffs.length} outcome(s) differ from the recording. A '
            'refactor of recomputeDerivedTargets / resolveBaseMacroTargets '
            'must change none. First ones:\n${r.diffs.take(8).join('\n')}');
    expect(r.compared, {
      'a': cells.length,
      'a_bf_off': cells.length,
      'b': cells.length,
    }, reason: 'every cell must be compared in all three columns');
    expect(cells.length, 511, reason: 'the recorded cell count');
  });

  // B-pass delta round, finding 8: a count of pairs cannot tell whether each
  // pair was really compared (a `continue` after the count, or the recording
  // compared with itself, both report no difference). So the SAME function is
  // run over a recording that is wrong in one known cell per column, and it
  // must name exactly those three.
  test('the comparison finds a wrong recording: one corrupted cell per column '
      'is reported, and nothing else', () {
    Map<String, dynamic> corrupt(Map<String, dynamic> cell, String column) {
      final stored = _storedOutcome(cell, column);
      final wrong = stored.containsKey('null')
          ? <String, dynamic>{'throws': 'TypeError'}
          : <String, dynamic>{'null': true};
      // `a` is written last so a column stored as "=a" keeps its own value.
      return <String, dynamic>{
        ...cell,
        for (final c in _columns)
          if (c != 'a') c: c == column ? wrong : _encodeValue(_storedOutcome(cell, c)),
        'a': column == 'a' ? wrong : cell['a'],
      };
    }

    const targets = <String, String>{
      'base/no_pack': 'a',
      'dob/garbage': 'a_bf_off',
      'key/current_weight_kg/zero': 'b',
    };
    final wrongCells = [
      for (final cell in cells)
        targets.containsKey(cell['id'])
            ? corrupt(cell, targets[cell['id']]!)
            : cell,
    ];
    final r = compareWithRecording(bases, wrongCells, now);
    // In cell order.
    expect(r.diffs.map((d) => d.split('\n').first).toList(), [
      'base/no_pack [a]',
      'key/current_weight_kg/zero [b]',
      'dob/garbage [a_bf_off]',
    ]);
  });

  test('the comparison is typed and live', () {
    expect(typedEquals(78, 78.0), isFalse,
        reason: 'an int that became a double must be a difference');
    expect(typedEquals({'x': 78.0}, {'x': 78}), isFalse);
    expect(typedEquals({'x': 1, 'y': 2}, {'x': 1}), isFalse);
    expect(typedEquals({'x': 1}, {'x': 1, 'y': null}), isFalse);
    expect(typedEquals(double.nan, double.nan), isTrue);
    expect(typedEquals({'null': true}, {'throws': 'TypeError'}), isFalse);
    expect(typedEquals({'map': {'a': 1}}, {'map': {'a': 2}}), isFalse);
    expect(typedEquals({'map': {'a': 'x', 'b': 2.5}}, {'map': {'b': 2.5, 'a': 'x'}}),
        isTrue);
    // The tagged values survive the file.
    final back = _decodeValue(jsonDecode(jsonEncode(_encodeValue({
      'n': double.nan,
      'i': double.infinity,
      'm': double.negativeInfinity,
      'd': DateTime(1994, 3, 21),
      'w': 78.0,
      'k': 78,
    }))))! as Map<String, dynamic>;
    expect((back['n'] as double).isNaN, isTrue);
    expect(back['i'], double.infinity);
    expect(back['m'], double.negativeInfinity);
    expect(back['d'], DateTime(1994, 3, 21));
    expect(back['w'], isA<double>());
    expect(back['k'], isA<int>());
  });

  test('no column is vacuous: each holds maps, nulls and thrown errors, and '
      'the cells that guard a known difference are present', () {
    final counts = <String, Map<String, int>>{
      for (final c in _columns) c: {'map': 0, 'null': 0, 'throws': 0},
    };
    var bfOffDiffers = 0;
    for (final cell in cells) {
      for (final c in _columns) {
        final k = _kind(_storedOutcome(cell, c));
        counts[c]![k] = counts[c]![k]! + 1;
      }
      if (cell['a_bf_off'] != '=a') bfOffDiffers++;
    }
    // ignore: avoid_print
    print('cells: ${cells.length}; outcomes: $counts; '
        'a_bf_off differs from a in $bfOffDiffers cells');
    expect(cells.length, greaterThanOrEqualTo(500));
    for (final c in _columns) {
      expect(counts[c]!['map'], greaterThan(100), reason: '$c maps');
      expect(counts[c]!['null'], greaterThan(10), reason: '$c nulls');
      expect(counts[c]!['throws'], greaterThan(10), reason: '$c throws');
    }
    expect(bfOffDiffers, greaterThan(100),
        reason: 'the body-fat kill switch must change many recorded cells');

    Map<String, dynamic> cell(String id) =>
        cells.firstWhere((c) => c['id'] == id);
    String kind(String id, String c) => _kind(_storedOutcome(cell(id), c));

    // The two sites differ, and the recording holds each difference.
    expect(kind('base/no_pack', 'a'), 'map');
    expect(kind('base/no_pack', 'b'), 'map');
    expect(kind('dob/garbage', 'a'), 'null'); // A: no usable age, no result
    expect(kind('dob/garbage', 'b'), 'map'); //  B: age 25
    expect(kind('dob/under_one_year', 'a'), 'null');
    expect(kind('key/date_of_birth/absent', 'b'), 'map');
    expect(kind('key/primary_goal/absent', 'a'), 'null');
    expect(kind('key/primary_goal/absent', 'b'), 'map');
    expect(kind('key/current_weight_kg/zero', 'a'), 'map');
    expect(kind('key/current_weight_kg/zero', 'b'), 'null');
    expect(kind('throw_order/dob_int_weight_null', 'a'), 'throws');
    expect(kind('throw_order/dob_int_weight_null', 'b'), 'null');
    expect(kind('throw_order/activity_level_int_lifestyle_set', 'a'), 'map');
    expect(kind('throw_order/activity_level_int_lifestyle_set', 'b'), 'throws');
    expect(kind('throw_order/lifestyle_int_dob_garbage', 'a'), 'null');
    expect(kind('late_cast/pace_preference/dob_garbage', 'a'), 'null');
    expect(kind('late_cast/pace_preference/dob_garbage', 'b'), 'throws');
    expect(kind('late_cast/pace_preference/plain', 'a'), 'throws');
    expect(kind('nonfinite/current_weight_kg/nan', 'a'), 'throws');
    expect(kind('nonfinite/current_weight_kg/nan', 'b'), 'null');
    // The stored pack wins before any input cast.
    expect(kind('pack/wins_before_casts', 'b'), 'map');
    expect(kind('pack/wins_before_casts', 'a'), 'throws');
    // The basis weight is a double even when the stored weight is an int.
    final intWeight =
        _storedOutcome(cell('key/current_weight_kg/int'), 'a')['map'] as Map;
    expect(intWeight[kTargetsBasisWeightKey], isA<double>());
  });
}
