// OI-626 (docs/plans/food-library-calories-macros-repair.md, diagnose in
// docs/diagnoses/): four library food rows carried one wrong column each
// (F1211 calories 3.4 for 454, F1346 carbs 0.1 for 57.4, F1388 fat 0.1 for
// 21.9, F1219 protein 75 for 7.5). Nothing compared a row with itself.
//
// This file is the gate: a PURE scanner over the rows, run on the asset, on
// the four literal pre-fix rows and on boundary fixtures that do not use the
// scanner's own constants (the four real rows and the asset cannot catch a
// loosened constant), plus a parsed check of the cloud UPDATE (the draft, or
// the numbered migration once applied).
//
// Mutations (run and confirmed, see the diagnose doc): restore one wrong asset
// value; change a band or sum constant; drop the fibre exclusion; change one
// SET value in the SQL only; drop one UPDATE statement.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

const double kBandLow = 0.5;
const double kBandHigh = 1.6;
const double kEstimateFloor = 30;
const double kMacroSumLimit = 105;
// A `*_std` value must sit within kStdAbs + kStdRel * expected of per-100 g * serving g / 100
// (the asset's own worst rounding gap is 0.4, on F1354).
const double kStdAbs = 1.0;
const double kStdRel = 0.02;

double _n(Object? v) => (v as num?)?.toDouble() ?? 0;

/// Rows whose own numbers contradict each other: `(id, rule)` with rule one of
/// `band_low` (calories under [kBandLow] times the Atwater estimate),
/// `band_high` (over [kBandHigh] times it) and `macro_sum` (protein + carbs +
/// fat above [kMacroSumLimit] g per 100 g; fibre is NOT part of the sum).
/// `std_mismatch`: a `*_std` column further from per-100 g times serving g / 100
/// than [kStdAbs] + [kStdRel] times it (the coach ranks by `protein_std * 100 /
/// calories_std`, so a bad `_std` alone is the F1211 symptom).
/// A row whose estimate is under [kEstimateFloor] is not band-scanned.
List<(String, String)> foodRowsContradictingMacros(
    List<Map<String, dynamic>> rows) {
  final out = <(String, String)>[];
  for (final r in rows) {
    final id = r['id'] as String;
    final p = _n(r['protein_per_100g']);
    final c = _n(r['carbs_per_100g']);
    final f = _n(r['fat_per_100g']);
    final est = 4 * p + 4 * c + 9 * f;
    final kcal = _n(r['calories_per_100g']);
    if (est >= kEstimateFloor) {
      if (kcal < kBandLow * est) {
        out.add((id, 'band_low'));
      } else if (kcal > kBandHigh * est) {
        out.add((id, 'band_high'));
      }
    }
    if (p + c + f > kMacroSumLimit) out.add((id, 'macro_sum'));
    final g = r['standard_serving_g'];
    if (g is num) {
      for (final pair in const [
        ['calories_per_100g', 'calories_std'],
        ['protein_per_100g', 'protein_std'],
        ['carbs_per_100g', 'carbs_std'],
        ['fat_per_100g', 'fat_std'],
      ]) {
        final per = r[pair[0]];
        final std = r[pair[1]];
        if (per is! num || std is! num) continue;
        final expected = per.toDouble() * g.toDouble() / 100;
        if ((std.toDouble() - expected).abs() > kStdAbs + kStdRel * expected.abs()) {
          out.add((id, 'std_mismatch'));
          break;
        }
      }
    }
  }
  return out;
}

Map<String, dynamic> _row(String id,
        {double p = 0, double c = 0, double f = 0, double kcal = 0}) =>
    {
      'id': id,
      'protein_per_100g': p,
      'carbs_per_100g': c,
      'fat_per_100g': f,
      'fiber_per_100g': 0,
      'calories_per_100g': kcal,
    };

List<Map<String, dynamic>> _asset() =>
    (jsonDecode(File('assets/data/food_database.json').readAsStringSync())
            as List)
        .cast<Map<String, dynamic>>();

List<Map<String, dynamic>> _oldRows() => (jsonDecode(File(
                'test/fixtures/food_library_calories_macros_old_rows.json')
            .readAsStringSync()) as List)
    .cast<Map<String, dynamic>>();

/// The one allowlist of rows that may contradict themselves: pinned EMPTY.
const Set<String> _allowlist = {};

const _draftPath = 'test/sql/food_database_calories_macros_repair_draft.sql';
const _migrationGlob = 'food_database_calories_macros_repair';

String _stripSqlComments(String sql) => sql
    .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
    .split('\n')
    .map((l) {
      final i = l.indexOf('--');
      return i < 0 ? l : l.substring(0, i);
    })
    .join('\n');

/// The corrected values, literal: the asset (test (c)) and the SQL SET values
/// (test (d)) are both compared to THIS, never the asset to the SQL, so a later
/// legitimate edit of an asset row cannot redden the historical migration.
const Map<String, Map<String, num>> _corrected = {
  'F1211': {'calories_per_100g': 454, 'calories_std': 454},
  'F1346': {'carbs_per_100g': 57.4, 'carbs_std': 11.5},
  'F1388': {'fat_per_100g': 21.9, 'fat_std': 21.9},
  'F1219': {'protein_per_100g': 7.5, 'protein_std': 7.5},
};

/// The uuid v5 of `food_database|<id>` in the namespace the seed migration
/// used (same derivation as food_database_weight_unit_migration_pin_test).
String _uuidV5(String name) => const Uuid().v5(_namespace, name);

const _namespace = '5a1f0b0c-9dad-11d1-80b4-00c04fd430c8';

/// One parsed `UPDATE public.food_database SET ... WHERE id = '<uuid>' AND ...`.
class _Update {
  _Update(this.set, this.where, this.uuid);
  final Map<String, double> set;
  final Map<String, double> where;
  final String uuid;
}

List<_Update> _parseUpdates(String sql) {
  final out = <_Update>[];
  final re = RegExp(
      r"UPDATE\s+public\.food_database\s+SET\s+(.+?)\s+WHERE\s+id\s*=\s*'([0-9a-f-]{36})'((?:\s+AND\s+\w+\s*=\s*-?[0-9.]+)*)\s*$",
      caseSensitive: false,
      dotAll: true);
  for (final stmt in _stripSqlComments(sql).split(';')) {
    final t = stmt.trim();
    final i = t.toUpperCase().lastIndexOf('UPDATE PUBLIC.FOOD_DATABASE');
    if (i < 0) continue;
    final m = re.firstMatch(t.substring(i));
    if (m == null) fail('unparsed UPDATE statement: $t');
    final set = <String, double>{};
    for (final part in m.group(1)!.split(',')) {
      final kv = RegExp(r'^\s*(\w+)\s*=\s*(-?[0-9.]+)\s*$').firstMatch(part);
      if (kv == null) fail('unparsed SET item: $part');
      set[kv.group(1)!] = double.parse(kv.group(2)!);
    }
    final where = <String, double>{};
    for (final a in RegExp(r'AND\s+(\w+)\s*=\s*(-?[0-9.]+)')
        .allMatches(m.group(3)!)) {
      where[a.group(1)!] = double.parse(a.group(2)!);
    }
    out.add(_Update(set, where, m.group(2)!));
  }
  return out;
}

void main() {
  group('the scanner (pure) holds its own constants', () {
    test('constants are pinned', () {
      expect(kBandLow, 0.5);
      expect(kBandHigh, 1.6);
      expect(kEstimateFloor, 30);
      expect(kMacroSumLimit, 105);
      expect(kStdAbs, 1.0);
      expect(kStdRel, 0.02);
    });

    // Every edge is exercised with numbers that do NOT come from the constants.
    // Row: protein 25 -> estimate 100 (carbs and fat zero).
    test('band edges: 0.49 and 1.61 flagged, 0.51 and 1.59 clean', () {
      expect(
          foodRowsContradictingMacros([_row('lo', p: 25, kcal: 49)]),
          [('lo', 'band_low')]);
      expect(foodRowsContradictingMacros([_row('ok1', p: 25, kcal: 51)]),
          isEmpty);
      expect(foodRowsContradictingMacros([_row('ok2', p: 25, kcal: 159)]),
          isEmpty);
      expect(
          foodRowsContradictingMacros([_row('hi', p: 25, kcal: 161)]),
          [('hi', 'band_high')]);
    });

    test('estimate floor: 29 is not scanned, 31 is', () {
      // protein 7.25 -> estimate 29; kcal 1 would be band_low if scanned.
      expect(foodRowsContradictingMacros([_row('under', p: 7.25, kcal: 1)]),
          isEmpty);
      // protein 7.75 -> estimate 31.
      expect(foodRowsContradictingMacros([_row('over', p: 7.75, kcal: 1)]),
          [('over', 'band_low')]);
    });

    test('exact edges: estimate exactly 30 IS scanned, macro sum exactly 105 is clean',
        () {
      // protein 7.5 -> estimate exactly 30; kcal 1 is band_low if scanned.
      expect(foodRowsContradictingMacros([_row('e30', p: 7.5, kcal: 1)]),
          [('e30', 'band_low')]);
      // carbs 105 -> sum exactly 105 (kcal inside the band): not flagged.
      expect(foodRowsContradictingMacros([_row('s105', c: 105, kcal: 420)]),
          isEmpty);
    });

    test('a null macro reads as 0 (never as a large value)', () {
      final r = _row('n', p: 25, kcal: 100)..['carbs_per_100g'] = null;
      expect(foodRowsContradictingMacros([r]), isEmpty);
      final r2 = _row('n2', kcal: 5)..['fat_per_100g'] = null;
      expect(foodRowsContradictingMacros([r2]), isEmpty,
          reason: 'estimate 0 is under the floor, so a null fat adds nothing');
    });

    test('std edges: a _std 2.9 off per-100 g x serving is clean, 3.1 off is '
        'flagged (expected 100: tolerance 1 + 2%)', () {
      Map<String, dynamic> withStd(String id, double std) =>
          _row(id, p: 25, kcal: 100)
            ..['standard_serving_g'] = 100
            ..['calories_std'] = std;
      expect(foodRowsContradictingMacros([withStd('ok', 102.9)]), isEmpty);
      expect(foodRowsContradictingMacros([withStd('bad', 103.1)]),
          [('bad', 'std_mismatch')]);
      expect(foodRowsContradictingMacros([withStd('bad2', 96.9)]),
          [('bad2', 'std_mismatch')]);
    });

    test('macro sum: 104.9 clean, 105.1 flagged, fibre excluded', () {
      // kcal chosen inside the band for the estimate so only the sum can fire.
      expect(
          foodRowsContradictingMacros(
              [_row('a', c: 104.9, kcal: 4 * 104.9)]),
          isEmpty);
      expect(
          foodRowsContradictingMacros(
              [_row('b', c: 105.1, kcal: 4 * 105.1)]),
          [('b', 'macro_sum')]);
      final fibre = _row('fib', c: 60, kcal: 240)..['fiber_per_100g'] = 60;
      expect(foodRowsContradictingMacros([fibre]), isEmpty,
          reason: 'macros plus fibre may pass 105 (seed row F0082 reaches 124)');
    });
  });

  group('the four pre-fix rows and the asset', () {
    test('(b) the scanner flags exactly the four literal pre-fix rows, by rule',
        () {
      expect(foodRowsContradictingMacros(_oldRows()), [
        ('F1211', 'band_low'),
        ('F1346', 'band_high'),
        ('F1388', 'band_high'),
        ('F1219', 'macro_sum'),
      ]);
    });

    test('(a) no asset row contradicts itself; the allowlist is pinned empty',
        () {
      expect(_allowlist, isEmpty);
      final bad = foodRowsContradictingMacros(_asset())
          .where((e) => !_allowlist.contains(e.$1))
          .toList();
      expect(bad, isEmpty);
    });

    test('(c) the four rows hold the corrected values, by id and name', () {
      final byId = {for (final r in _asset()) r['id'] as String: r};
      const names = {
        'F1211': 'Parle G biscuit',
        'F1346': 'Haldiram khatta mitha',
        'F1388': 'Cadbury CHOCOBAKES CHOC- LAYERED CAKES',
        'F1219': 'Balaji wheels',
      };
      _corrected.forEach((id, cols) {
        expect(byId[id]!['name'], names[id]);
        cols.forEach((k, v) => expect(byId[id]![k], v, reason: '$id $k'));
      });
    });

    test('the fixture rows are the asset rows with only the named columns old',
        () {
      final byId = {for (final r in _asset()) r['id'] as String: r};
      const cols = {
        'F1211': {'calories_per_100g', 'calories_std'},
        'F1346': {'carbs_per_100g', 'carbs_std'},
        'F1388': {'fat_per_100g', 'fat_std'},
        'F1219': {'protein_per_100g', 'protein_std'},
      };
      for (final old in _oldRows()) {
        final id = old['id'] as String;
        final now = byId[id]!;
        expect(old.keys.toSet(), now.keys.toSet(), reason: id);
        for (final k in old.keys) {
          if (cols[id]!.contains(k)) {
            expect(old[k], isNot(now[k]), reason: '$id $k');
          } else {
            expect(old[k], now[k], reason: '$id $k');
          }
        }
      }
    });
  });

  group('(d) the cloud UPDATE', () {
    String? sqlPath() {
      final draft = File(_draftPath);
      final applied = Directory('supabase/migrations')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.contains(_migrationGlob))
          .toList();
      // Either-or: the draft before the apply, the numbered file after it.
      expect((draft.existsSync() ? 1 : 0) + applied.length, 1,
          reason: 'exactly one of the draft and the numbered migration exists');
      return draft.existsSync() ? _draftPath : applied.single.path;
    }

    test('four statements, SET equals the corrected values, WHERE equals the old rows',
        () {
      final sql = File(sqlPath()!).readAsStringSync();
      final ups = _parseUpdates(sql);
      expect(ups.length, 4, reason: 'a parser that finds nothing must not pass');
      final old = {for (final r in _oldRows()) r['id'] as String: r};
      const setCols = {
        'F1211': {'calories_per_100g', 'calories_std'},
        'F1346': {'carbs_per_100g', 'carbs_std'},
        'F1388': {'fat_per_100g', 'fat_std'},
        'F1219': {'protein_per_100g', 'protein_std'},
      };
      final seen = <String>{};
      for (final u in ups) {
        final id = setCols.keys.singleWhere(
            (i) => _uuidV5('food_database|$i') == u.uuid,
            orElse: () => fail('uuid ${u.uuid} is not a v5 of a known id'));
        seen.add(id);
        expect(u.set.keys.toSet(), setCols[id], reason: '$id SET columns');
        for (final e in u.set.entries) {
          expect(e.value, _corrected[id]![e.key]!.toDouble(),
              reason: '$id SET ${e.key} equals the corrected constant');
        }
        expect(u.where.keys.toSet(), setCols[id], reason: '$id WHERE columns');
        for (final e in u.where.entries) {
          expect(e.value, (old[id]![e.key] as num).toDouble(),
              reason: '$id WHERE ${e.key} equals the old row');
        }
      }
      expect(seen, setCols.keys.toSet());
    });

    test('lock_timeout 5s first; no other DML or DDL; each UPDATE is followed by '
        'its own exact-one-row guard', () {
      final sql = _stripSqlComments(File(sqlPath()!).readAsStringSync());
      final stmts = sql
          .split(';')
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .toList();
      expect(stmts.first.toLowerCase(), "set local lock_timeout = '5s'");
      expect(
          RegExp(r'\b(delete|insert|truncate|drop|alter|create|grant|revoke|copy)\b',
                  caseSensitive: false)
              .hasMatch(sql),
          isFalse,
          reason: 'the file may hold only the four UPDATEs and their guards');
      expect(RegExp(r'\bupdate\b', caseSensitive: false).allMatches(sql).length,
          4);
      expect(
          RegExp(r'\bupdate\s+public\.food_database\b', caseSensitive: false)
              .allMatches(sql)
              .length,
          4,
          reason: 'every UPDATE targets public.food_database');
      for (final id in _corrected.keys) {
        final uuid = _uuidV5('food_database|$id');
        final block = RegExp(
            "WHERE\\s+id\\s*=\\s*'$uuid'[^;]*;\\s*GET\\s+DIAGNOSTICS\\s+n\\s*=\\s*ROW_COUNT;"
            "\\s*IF\\s+n\\s*<>\\s*1\\s+THEN\\s*RAISE\\s+EXCEPTION\\s+'[^']*$id expected 1 row, updated %',\\s*n;"
            "\\s*END\\s+IF;",
            caseSensitive: false);
        expect(block.hasMatch(sql), isTrue,
            reason: '$id: UPDATE, GET DIAGNOSTICS, IF n <> 1 THEN RAISE, END IF');
      }
    });
  });

  test('(e) _foodLibraryVersion is at least 10 (presence only)', () {
    final src = File('lib/core/services/seed_service.dart').readAsStringSync();
    final m =
        RegExp(r'static const int _foodLibraryVersion = (\d+);').firstMatch(src);
    expect(m, isNotNull);
    expect(int.parse(m!.group(1)!), greaterThanOrEqualTo(10));
  });
}
