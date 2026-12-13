// test/contracts/food_database_weight_unit_migration_pin_test.dart
//
// Programme step 6e part 2a (OI-590, docs/plans/food-database-weight-unit.md): migration 202 adds
// food_database.weight_unit and marks the library's 145 ml drinks. The behaviour (the count guard, the
// CHECK, the lock timeout in effect, no other column touched) is rehearsed in a local database by
// test/sql/food_database_weight_unit_local.sh (ten mutants of the file each redden a case); this file is
// the PRESENCE pin: the whole text of the applied migration (comment- and whitespace-insensitive, the id
// list replaced by a placeholder so that a later migration marking a NEW drink does not redden it), and
// the link to the app asset: every ml row of assets/data/food_database.json, with its cloud id derived
// here (uuid v5 of 'food_database|<asset id>', the seed script's rule), must be marked by SOME migration
// that sets food_database.weight_unit. Changing the asset's ml set without such a migration fails this
// test (the seed scripts do not name the column, so nothing else would carry the change to the cloud).
//
// Mutants (each reddens a test below): the lock timeout dropped or moved; the CHECK widened; the guard count
// changed or removed; a second column set by the UPDATE; the comment text changed; an asset ml row with no
// migration marking it; an id list that is not 145 distinct ids; a later migration that touches the column
// in a way this file does not know (it is listed, not ignored).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

const _namespace = '5a1f0b0c-9dad-11d1-80b4-00c04fd430c8';
const _file202 = 'supabase/migrations/202_food_database_weight_unit.sql';
// OI-685: a second, data-only migration marks 16 ghee / cooking-oil rows (the guard count is 16).
// Until the founder's go applies it, the SQL is a DRAFT outside supabase/migrations (Gate 14: a file there
// cannot be committed before its apply); after the apply it is copied byte for byte to the migration name and
// the draft is deleted. This file follows whichever of the two exists.
const _migration210 = 'supabase/migrations/210_food_database_weight_unit_fats_oils.sql';
const _draft210 = 'test/sql/food_database_weight_unit_fats_oils_draft.sql';
String get _file210 => File(_migration210).existsSync() ? _migration210 : _draft210;
final _uuidRe = RegExp(r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}');

/// Lower-cased, comments stripped (whole-line AND trailing `-- ...`), whitespace collapsed.
String _normalise(String sql) {
  final lines = sql.split('\n').where((l) => !l.trimLeft().startsWith('--')).map(
        (l) => l.replaceFirst(RegExp(r'\s--.*$'), ''),
      );
  return lines.join('\n').replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
}

/// The whole expected migration with the id list replaced by `<ids>`.
const _skeleton = "set local lock_timeout = '5s'; "
    'alter table public.food_database add column if not exists weight_unit text; '
    'alter table public.food_database drop constraint if exists food_database_weight_unit_check; '
    'alter table public.food_database add constraint food_database_weight_unit_check '
    "check (weight_unit is null or weight_unit in ('g', 'ml')); "
    'comment on column public.food_database.weight_unit is '
    "'unit of standard_serving_g and of the per-100 values: null or g = grams, ml = millilitres "
    '(1 ml scales as 1 g). same field as the asset rows weight_unit and as '
    "user_custom_foods.weight_unit (migration 200).'; "
    'do \$do\$ declare n integer; begin update public.food_database set weight_unit = '
    "'ml' where id in (<ids>); get diagnostics n = row_count; if n <> 145 then "
    "raise exception 'food_database_weight_unit: expected 145 ml rows, updated %', n; "
    'end if; end \$do\$;';

String _migration202() => File(_file202).readAsStringSync();

/// Migrations whose live statements (comments stripped) name BOTH food_database and weight_unit.
Map<String, String> _migrationsSettingTheColumn() {
  final out = <String, String>{};
  for (final f in Directory('supabase/migrations').listSync().whereType<File>()) {
    if (!f.path.endsWith('.sql')) continue;
    final n = _normalise(f.readAsStringSync());
    if (n.contains('food_database') && n.contains('weight_unit')) out[f.path] = n;
  }
  return out;
}

Set<String> _assetMlCloudIds() {
  final rows = jsonDecode(File('assets/data/food_database.json').readAsStringSync()) as List;
  return {
    for (final r in rows)
      if ((r as Map)['weight_unit'] == 'ml') const Uuid().v5(_namespace, 'food_database|${r['id']}'),
  };
}

void main() {
  test('migration 202 exists and its whole text equals the pinned skeleton (ids aside)', () {
    expect(File(_file202).existsSync(), isTrue, reason: 'the applied migration file');
    final n = _normalise(_migration202());
    final a = n.indexOf('where id in (');
    final b = n.indexOf('); get diagnostics');
    expect(a, greaterThan(0));
    expect(b, greaterThan(a));
    final skeleton = '${n.substring(0, a)}where id in (<ids>${n.substring(b)}';
    expect(skeleton, _skeleton);
  });

  test('the first statement is the transaction-local lock timeout (before every ALTER)', () {
    expect(_normalise(_migration202()).startsWith("set local lock_timeout = '5s'; alter table"), isTrue);
  });

  test('the update names 145 distinct ids, all shaped as uuids', () {
    final n = _normalise(_migration202());
    final seg = n.substring(n.indexOf('where id in (') + 13, n.indexOf('); get diagnostics'));
    final ids = _uuidRe.allMatches(seg).map((m) => m.group(0)!).toList();
    expect(ids.length, 145);
    expect(ids.toSet().length, 145);
    // nothing else in the list: removing the ids leaves only quotes, parentheses, commas and spaces
    expect(seg.replaceAll(_uuidRe, '').replaceAll(RegExp(r"[\s(),']"), ''), isEmpty);
  });

  test('every ml row of the asset is marked by a migration that sets food_database.weight_unit', () {
    final marked = <String>{
      for (final n in _migrationsSettingTheColumn().values) ..._uuidRe.allMatches(n).map((m) => m.group(0)!),
      ..._uuidRe.allMatches(_normalise(File(_file210).readAsStringSync())).map((m) => m.group(0)!),
    };
    final assetIds = _assetMlCloudIds();
    expect(assetIds.length, 145 + 16, reason: 'the audited ml set of the asset (145 drinks + 16 fats and oils, OI-685)');
    expect(assetIds.difference(marked), isEmpty,
        reason: 'an asset ml row no migration marks (the seed scripts do not set the cloud column)');
  });

  test('migration 210 is the data-only fats and oils marking: 16 distinct ids, guard 16, nothing else', () {
    final n = _normalise(File(_file210).readAsStringSync());
    expect(
        n,
        "set local lock_timeout = '5s'; do \$do\$ declare n integer; begin update public.food_database "
        "set weight_unit = 'ml' where id in (<ids>); get diagnostics n = row_count; if n <> 16 then "
        "raise exception 'food_database_weight_unit_fats_oils: expected 16 ml rows, updated %', n; "
        "end if; end \$do\$;"
            .replaceFirst('<ids>', n.substring(n.indexOf('where id in (') + 13, n.indexOf('); get diagnostics'))));
    final seg = n.substring(n.indexOf('where id in (') + 13, n.indexOf('); get diagnostics'));
    final ids = _uuidRe.allMatches(seg).map((m) => m.group(0)!).toList();
    expect(ids.length, 16);
    expect(ids.toSet().length, 16);
    expect(seg.replaceAll(_uuidRe, '').replaceAll(RegExp(r"[\s(),']"), ''), isEmpty);
  });

  test('only migrations 202 and 210 name food_database.weight_unit; a later one must be read here', () {
    expect(File(_file210).existsSync(), isTrue, reason: 'the 210 draft or the applied migration');
    final expected = <String>[_file202, if (_file210 == _migration210) _migration210];
    expect(_migrationsSettingTheColumn().keys.toList()..sort(), expected,
        reason: 'a later migration touching the column needs its own pin entry here, not silence');
  });
}
