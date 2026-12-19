// test/contracts/food_database_13_missing_foods_draft_pin_test.dart
//
// OI-700: the cloud food_database lacked the app asset's 13 newest library foods, so the coach's meal
// suggestions could never offer them. The insert waited for the founder's go as a draft under test/sql/;
// it was given on 2026-12-18 and the draft was copied byte for byte to
// supabase/migrations/213_food_database_13_missing_foods.sql and applied (the file is immutable now, so its
// header still carries the draft's DRAFT line, and this test keeps its `_draft_pin_test` name because that
// header cites it). A wrong ledger HASH is Gate 39's job. Its behaviour (the guard on ids and names, all-or-nothing, the rollback) is
// rehearsed in a local database by test/sql/food_database_13_missing_foods_local.sh; this file is the
// PRESENCE pin: every VALUES row equals the asset's row (id by the seed's uuid v5 rule, every number as
// a number), the 13 are exactly the asset rows from F1432 on, and the guard and rollback name the same
// ids.
//
// Mutants (each reddens a test below): one number changed in a row; a row dropped; a 14th row; an id
// changed in the guard list or the rollback; a name changed; a tag flipped; the guard's `<> 0` or the
// row-count check removed; a column added to or dropped from the column list.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

const _namespace = '5a1f0b0c-9dad-11d1-80b4-00c04fd430c8';
const _draft = 'supabase/migrations/213_food_database_13_missing_foods.sql';
const _firstNewId = 'F1432';
final _uuidRe = RegExp(r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}');

String _cloudId(String assetId) => const Uuid().v5(_namespace, 'food_database|$assetId');

/// One VALUES row, split on top-level `, ` (no value of these rows holds a comma inside quotes except
/// names with parentheses, so quoted strings are read first).
List<String> _fields(String row) {
  final out = <String>[];
  final buf = StringBuffer();
  var inQuote = false;
  for (var i = 0; i < row.length; i++) {
    final c = row[i];
    if (c == "'") {
      inQuote = !inQuote;
      buf.write(c);
    } else if (c == ',' && !inQuote) {
      out.add(buf.toString().trim());
      buf.clear();
    } else {
      buf.write(c);
    }
  }
  out.add(buf.toString().trim());
  return out;
}

String _q(Object? s) => "'${s.toString().replaceAll("'", "''")}'";

void main() {
  final text = File(_draft).readAsStringSync();
  final asset = (jsonDecode(File('assets/data/food_database.json').readAsStringSync()) as List)
      .cast<Map<String, dynamic>>();
  final expected = asset.where((r) => (r['id'] as String).compareTo(_firstNewId) >= 0).toList()
    ..sort((a, b) => (a['id'] as String).compareTo(b['id'] as String));

  final rowRe = RegExp(r'^    \((.*)\),?  -- (F\d{4})$', multiLine: true);
  final rows = rowRe.allMatches(text).toList();

  test('the change is ONE applied migration: the draft is gone and no other file carries it', () {
    expect(File('test/sql/food_database_13_missing_foods_draft.sql').existsSync(), isFalse);
    final holders = [
      for (final f in Directory('supabase/migrations').listSync().whereType<File>())
        if (f.path.endsWith('.sql') &&
            !f.path.endsWith('all_migrations_combined.sql') &&
            f.readAsStringSync().contains('food_database_13_missing_foods'))
          f.path.split('/').last,
    ];
    expect(holders, ['213_food_database_13_missing_foods.sql']);
    final ledger = (jsonDecode(File('backups/applied_migrations.json').readAsStringSync()) as List)
        .cast<Map<String, dynamic>>()
        .where((e) => e['migration'] == '213')
        .toList();
    expect(ledger, hasLength(1));
    expect(ledger.single['slug'], 'food_database_13_missing_foods');
    // the applied file is the draft byte for byte, so it keeps the draft's header line
    expect(text.contains('-- DRAFT:'), isTrue);
  });

  test('the rows are exactly the asset rows from F1432 on, in order, 13 of them', () {
    expect(expected, hasLength(13));
    expect([for (final m in rows) m.group(2)], [for (final r in expected) r['id']]);
    // no VALUES tuple outside the pinned shape
    final tuples = RegExp(r'^    \(', multiLine: true).allMatches(text).length;
    expect(tuples, 13);
  });

  test('every row equals the asset row, column by column', () {
    const numeric = [
      'calories_per_100g', 'protein_per_100g', 'carbs_per_100g', 'fat_per_100g', 'fiber_per_100g',
    ];
    const std = ['calories_std', 'protein_std', 'carbs_std', 'fat_std'];
    for (var i = 0; i < rows.length; i++) {
      final r = expected[i];
      final f = _fields(rows[i].group(1)!);
      final id = r['id'] as String;
      expect(f, hasLength(21), reason: id);
      expect(f[0], _q(_cloudId(id)), reason: id);
      expect(f[1], _q(r['name']), reason: id);
      expect(f[2], _q(r['category']), reason: id);
      for (var k = 0; k < 5; k++) {
        expect(double.parse(f[3 + k]), (r[numeric[k]] as num).toDouble(), reason: '$id ${numeric[k]}');
      }
      expect(f[8], _q(r['standard_serving_desc']), reason: id);
      expect(double.parse(f[9]), (r['standard_serving_g'] as num).toDouble(), reason: id);
      for (var k = 0; k < 4; k++) {
        expect(double.parse(f[10 + k]), (r[std[k]] as num).toDouble(), reason: '$id ${std[k]}');
      }
      expect(f[14], "'{}'::text[]", reason: id);
      expect(f[15], '${r['is_indian']}', reason: id);
      expect(f[16], _q(r['source']), reason: id);
      expect(f[17], 'now()', reason: id);
      expect(f[18], '${r['is_veg']}', reason: id);
      expect(f[19], '${r['is_vegan']}', reason: id);
      expect(r.containsKey('weight_unit') && r['weight_unit'] != null, isFalse, reason: '$id is a gram food');
      expect(f[20], 'NULL', reason: id);
    }
  });

  test('the column list is the live table\'s 21 columns, in the order the rows are written', () {
    final m = RegExp(r'INSERT INTO public\.food_database \(([^)]*)\) VALUES').firstMatch(text);
    expect(m, isNotNull);
    final cols = m!.group(1)!.split(',').map((c) => c.trim()).toList();
    expect(cols, [
      'id', 'name', 'category',
      'calories_per_100g', 'protein_per_100g', 'carbs_per_100g', 'fat_per_100g', 'fiber_per_100g',
      'standard_serving_desc', 'standard_serving_g',
      'calories_std', 'protein_std', 'carbs_std', 'fat_std',
      'common_additions', 'is_indian', 'source', 'created_at', 'is_veg', 'is_vegan', 'weight_unit',
    ]);
    final live = (jsonDecode(File('backups/live_schema_columns.json').readAsStringSync()) as Map);
    final table = (live['food_database'] ?? (live['tables'] as Map?)?['food_database']) as List;
    expect(cols.toSet(), table.map((c) => c.toString()).toSet());
  });

  test('the guard lists the same 13 ids and names, and both checks are there', () {
    final ids = [for (final r in expected) _cloudId(r['id'] as String)];
    final a = text.indexOf('v_ids uuid[] := ARRAY[');
    final b = text.indexOf(']::uuid[];', a);
    expect(_uuidRe.allMatches(text.substring(a, b)).map((m) => m.group(0)).toList(), ids);
    final c = text.indexOf('v_names text[] := ARRAY[');
    final d = text.indexOf(']::text[];', c);
    final names = RegExp(r"'((?:[^']|'')*)'").allMatches(text.substring(c, d)).map((m) => m.group(1)).toList();
    expect(names, [for (final r in expected) r['name']]);
    expect(
        text,
        contains('SELECT count(*) INTO n FROM public.food_database WHERE id = ANY (v_ids) OR name = ANY (v_names);\n'
            '  IF n <> 0 THEN\n    RAISE EXCEPTION'));
    expect(text, contains('GET DIAGNOSTICS n = ROW_COUNT;\n  IF n <> 13 THEN\n    RAISE EXCEPTION'));
    expect(text, contains("SET LOCAL lock_timeout = '5s';"));
  });

  test('the inline rollback deletes the same 13 ids and nothing else', () {
    final lines = text.split('\n').where((l) => l.startsWith('-- DELETE FROM public.food_database ')).toList();
    expect(lines, hasLength(1));
    expect(lines.single.startsWith('-- DELETE FROM public.food_database WHERE id IN ('), isTrue);
    expect(_uuidRe.allMatches(lines.single).map((m) => m.group(0)).toList(),
        [for (final r in expected) _cloudId(r['id'] as String)]);
  });

  test('the four header tags are present, and the statements are the pinned ones only', () {
    for (final tag in ['-- Intent:', '-- Destructive?:', '-- Rollback strategy:', '-- Linked diagnose-doc:']) {
      expect(text.contains(tag), isTrue, reason: tag);
    }
    final code = text.split('\n').where((l) => !l.trimLeft().startsWith('--')).join('\n');
    for (final word in ['UPDATE ', 'DELETE ', 'DROP ', 'ALTER ', 'TRUNCATE ', 'ON CONFLICT']) {
      expect(code.contains(word), isFalse, reason: word);
    }
    expect('INSERT INTO'.allMatches(code).length, 1);
  });
}
