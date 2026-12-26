// test/contracts/exercise_library_cloud_seeded_test.dart
//
// Contract for closes-diagnose ada3fb (2026-05-27):
//
// Cloud `exercise_library` must be seeded — the coach's `getFormCues`
// tool (supabase/functions/_shared/tools/exercise/getFormCues.ts) reads
// it, and so did the `beat-my-coach` Edge Function until its source was
// removed (OI-395). Until 2026-05-27 it was empty (bundled seed
// shipped to Hive but never to cloud), silently degrading the coach's
// form-cue answers.
//
// This is a source-grep contract — it asserts that the seed
// migration file exists with the expected INSERT row count, and
// that the ledger records the apply. It does NOT hit live cloud
// (that requires integration test infra). The behavioral assertion
// "live cloud has rows" is enforced via the build-time Gate path:
//   `node .claude/apply_migration_via_api.js dedsavbjuwgarrhphgnl supabase/migrations/074_seed_exercise_library.sql`
// is re-runnable; any future schema-wipe is caught by the
// supabase/migrations apply ledger pair-update rule.
//
// Batch C1 (library v15, 914 rows) adds: the generator CLI (`<name> [--split] [--out <dir>]`, no default name), the
// per-row cloud-uuid check, the rollback pin (`source = 'exercise-gif-set'`), and mutations of each on the GENERATED text.
// The tests that read the newest seed file on disk are red until that file exists (Task 7); the generator tests run now.
//
// See:
//   - docs/diagnoses/2026-05-27-exercise-library-cloud-empty-ada3fb.md
//   - scripts/seed_exercise_library.js (regenerator)
//   - supabase/functions/_shared/tools/exercise/getFormCues.ts (the cloud reader: exact and alias stages; OI-538 4e-iii)
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

import 'package:icanbefitter/core/services/library_retired_ids.dart';

import '../helpers/library_texts_v33.dart';
import '../helpers/library_v30_rows.dart';
import '../helpers/spawn.dart';

/// scripts/seed_exercise_library.js NAMESPACE: cloud ids are UUID v5 of
/// `exercise_library|` followed by the library id (E001, G0380, N10).
const _namespace = '5a1f0b0c-9dad-11d1-80b4-00c04fd430c8';
String _cloudId(String libraryId) =>
    const Uuid().v5(_namespace, 'exercise_library|$libraryId');

/// Rows the Batch C1 importer writes carry this `source`: the C1 rows plus the four Batch C2b twins.
const _newRowSource = 'exercise-gif-set';

/// Batch C2a: the `decision: remove` library ids of scripts/data/library_batch_c2_removals.json, ascending.
List<String> _removedIds() {
  final entries = ((jsonDecode(File('scripts/data/library_batch_c2_removals.json').readAsStringSync()) as Map<String, dynamic>)['entries'] as List)
      .cast<Map<String, dynamic>>();
  return [for (final e in entries) if (e['decision'] == 'remove') e['id'] as String]..sort();
}

/// Batch C2b: the removals this batch made itself (`removed_in: c2b`) and the twins that replace them. ALL removals are deactivated
/// (idempotent); only this batch's own are reactivated by its rollback, and its twins are deactivated by it (cloud never deletes).
List<Map<String, dynamic>> _removalEntries() =>
    ((jsonDecode(File('scripts/data/library_batch_c2_removals.json').readAsStringSync()) as Map<String, dynamic>)['entries'] as List)
        .cast<Map<String, dynamic>>()
        .where((e) => e['decision'] == 'remove')
        .toList();
List<String> _ownRemovedIds() => [for (final e in _removalEntries()) if (e['removed_in'] == 'c2b') e['id'] as String]..sort();
List<String> _twinIds() =>
    {for (final e in _removalEntries()) if (e['removed_in'] == 'c2b' && e['replacement_new'] == true) e['replacement'] as String}.toList()..sort();

String _rollbackLine() =>
    "UPDATE exercise_library SET is_active = true WHERE id IN (${_ownRemovedIds().map((i) => "'${_cloudId(i)}'").join(', ')});";
String _twinRollbackLine() =>
    "UPDATE exercise_library SET is_active = false WHERE id IN (${_twinIds().map((i) => "'${_cloudId(i)}'").join(', ')});";
const _generator = 'scripts/seed_exercise_library.js';
final _tupleStart = RegExp(r"^\('[0-9a-f]{8}-", multiLine: true);

/// The highest-numbered `*_*seed_exercise_library.sql` on disk.
///
/// Sorted by the numeric prefix, not lexically: '99' sorts above '125' as a
/// string, which would silently pick an older file the day the numbering passes
/// three digits -- and it already has.
File _newestSeedMigration() {
  final dir = Directory('supabase/migrations');
  final seeds = dir
      .listSync()
      .whereType<File>()
      .where((f) => RegExp(r'[/\\]\d+_\w*seed_exercise_library\.sql$')
          .hasMatch(f.path))
      .toList();
  int num(File f) =>
      int.parse(RegExp(r'[/\\](\d+)_').firstMatch(f.path)!.group(1)!);
  seeds.sort((a, b) => num(a).compareTo(num(b)));
  return seeds.last;
}

/// Every library row has exactly one VALUES tuple carrying its cloud uuid, and no tuple is extra.
List<String> _tupleViolations(String sql, List<Map<String, dynamic>> rows) {
  final tupleIds = RegExp(r"^\('([0-9a-f-]{36})'", multiLine: true).allMatches(sql).map((m) => m.group(1)!).toList();
  final want = {for (final r in rows) _cloudId(r['id'] as String): r['id'] as String};
  final out = <String>[];
  final seen = <String>{};
  for (final id in tupleIds) {
    if (!want.containsKey(id)) out.add('tuple $id is no library row');
    if (!seen.add(id)) out.add('tuple $id appears twice');
  }
  for (final e in want.entries) {
    if (!seen.contains(e.key)) out.add('${e.value} (${e.key}) has no tuple');
  }
  return out;
}

/// Batch C2c (OI-474): the E230 retag record. `before` is what the migration's inline rollback restores.
Map<String, dynamic> _retagRecord() => jsonDecode(File('scripts/data/library_e230_retag.json').readAsStringSync()) as Map<String, dynamic>;

String _sqlArray(List<dynamic> values) => "ARRAY[${values.map((s) => "'${'$s'.replaceAll("'", "''")}'").join(',')}]::text[]";

/// The restore line of the C2c migration, built in Dart from the record's `before`: the four cloud columns of E230.
String _retagRollbackLine() {
  final rec = _retagRecord();
  final before = (rec['before'] as Map).cast<String, dynamic>();
  return 'UPDATE exercise_library SET equipment_needed = ${_sqlArray(before['equipment_needed'] as List)}, '
      "logging_type = '${before['logging_type']}', "
      'coaching_cues = ${_sqlArray(before['coaching_cues'] as List)}, '
      'common_mistakes = ${_sqlArray(before['common_mistakes'] as List)} '
      "WHERE id = '${_cloudId(rec['id'] as String)}';";
}

/// The batch a seed file names in its Intent line: `(862 exercises, library v20, Batch C2c)`, `(871 exercises, library v23,
/// Batch S1b-2)`, `(870 exercises, library v24, Batch S1b-3)`, `(870 exercises, library v27, Unit 1B-F2)`, `(870 exercises,
/// library v28, OI-523)`. The rollback text is
/// shaped by the batch, so the checks are too; a label this test does not know is a violation, never a pass.
String? _batchLabel(String sql) {
  final m = RegExp(r'exercises, library v\d+, (?:Batch (C2[a-z]|S1b-[23])|Unit (1B-F2)|(OI-523|OI-443|OI-766))\)').firstMatch(sql);
  return m == null ? null : (m.group(1) ?? m.group(2) ?? m.group(3));
}

/// Library Batch S1b-2: the suitable_for record (E010, E045) and the nine rows the batch inserts (restated from the plan).
Map<String, dynamic> _s1b2Record() =>
    jsonDecode(File('scripts/data/library_s1b2_suitable_for.json').readAsStringSync()) as Map<String, dynamic>;
const _s1b2NewIds = ['N14', 'N15', 'N16', 'N17', 'N18', 'N19', 'N20', 'N21', 'N22'];

/// The restore lines of the S1b-2 migration, built in Dart from the record's `before`.
List<String> _s1b2RestoreLines() => [
      for (final e in (_s1b2Record()['rows'] as List).cast<Map<String, dynamic>>())
        "UPDATE exercise_library SET suitable_for = ${_sqlArray(e['before'] as List)} WHERE id = '${_cloudId(e['id'] as String)}';",
    ];
String _s1b2DeactivateLine() =>
    "UPDATE exercise_library SET is_active = false WHERE id IN (${_s1b2NewIds.map((i) => "'${_cloudId(i)}'").join(', ')});";

/// Library Batch S1b-2: the rollback restores E010 / E045 suitable_for from the record's `before` and deactivates the nine
/// inserted rows (the cloud never deletes); the batch owns no removal, so there is no reactivation line.
List<String> _rollbackViolationsS1b2(String sql) {
  final out = <String>[];
  final restores = _s1b2RestoreLines();
  final deactivate = _s1b2DeactivateLine();
  if (restores.length != 2) out.add('the S1b-2 record holds ${restores.length} rows, not E010 and E045');
  if (!sql.contains('-- Rollback strategy: inline   -- ${restores.join(' ')} $deactivate')) {
    out.add('the Rollback strategy header does not name the two restores and the deactivation');
  }
  for (final l in [...restores, deactivate]) {
    if (!sql.contains('--   $l')) out.add('the commented rollback block does not hold: ${l.substring(0, 60)}');
  }
  if (!sql.contains('and INSERTs 9 new row(s)')) out.add('the Destructive header does not count the 9 inserted rows');
  if (sql.contains('IN ()')) out.add('an empty IN () list (a SQL syntax error)');
  if (RegExp(r'^--   UPDATE exercise_library SET is_active = true WHERE id IN', multiLine: true).hasMatch(sql)) {
    out.add('Batch S1b-2 removes no row, so its rollback has no reactivation line');
  }
  if (_removalEntries().any((e) => e['removed_in'] == 's1b2')) out.add('the removals file has an entry removed_in s1b2; this batch owns none');
  return out;
}

/// Library Batch S1b-3 (OI-147): the name_aliases record (G1373), and E053, merged into G1373 by the importer's merge stage.
Map<String, dynamic> _s1b3Record() =>
    jsonDecode(File('scripts/data/library_s1b3_name_aliases.json').readAsStringSync()) as Map<String, dynamic>;
/// E053 as the v23 bundle shipped it (restated; migration 174 seeded these cues).
Map<String, dynamic> _e053V23() =>
    (jsonDecode(File('test/fixtures/library_e053_row_v23.json').readAsStringSync()) as Map<String, dynamic>)['row'] as Map<String, dynamic>;
String _s1b3RestoreLine() {
  final e = (_s1b3Record()['rows'] as List).cast<Map<String, dynamic>>().single;
  expect(e['id'], 'G1373');
  expect(e['before'], isNull);
  return "UPDATE exercise_library SET name_aliases = NULL WHERE id = '${_cloudId('G1373')}';";
}
/// Built in Dart from the restated v23 row, never from the generator's scan of 174.
String _s1b3ReactivateLine() {
  final e = _e053V23();
  return 'UPDATE exercise_library SET is_active = true, coaching_cues = ${_sqlArray(e['coaching_cues'] as List)}, '
      "common_mistakes = ${_sqlArray(e['common_mistakes'] as List)} WHERE id = '${_cloudId('E053')}';";
}

/// Library Batch S1b-3: the rollback restores G1373 name_aliases to NULL and reactivates E053 with its OWN cues (the retire
/// UPDATE gave it G1373's); the batch inserts no row and owns no removals-file entry, so there is no deactivation line and no
/// IN () list. The header says E053's retire UPDATE is a first-time deactivation, not an idempotent repeat.
List<String> _rollbackViolationsS1b3(String sql) {
  final out = <String>[];
  final restore = _s1b3RestoreLine();
  final reactivate = _s1b3ReactivateLine();
  if (!sql.contains('-- Rollback strategy: inline   -- $restore $reactivate  (')) {
    out.add('the Rollback strategy header does not name the G1373 restore and the E053 reactivation');
  }
  for (final l in [restore, reactivate]) {
    if (!sql.contains('--   $l')) out.add('the commented rollback block does not hold: ${l.substring(0, 60)}');
  }
  if (!sql.contains('and INSERTs 0 new row(s)')) out.add('the Destructive header does not say no row is inserted');
  if (!sql.contains("1 first-time, this batch's merge of E053 Donkey Calf Raise into G1373")) {
    out.add('the Intent line does not name E053 as a first-time deactivation');
  }
  if (!sql.contains('on the 1 row(s) this batch merged away (E053 Donkey Calf Raise into G1373)')) {
    out.add('the Destructive line does not name the merged row');
  }
  if (sql.contains('this batch removes and adds no row')) out.add('the header claims the batch touches no row');
  if (sql.contains('IN ()')) out.add('an empty IN () list (a SQL syntax error)');
  if (RegExp(r'^--   UPDATE exercise_library SET is_active = (true|false) WHERE id IN', multiLine: true).hasMatch(sql)) {
    out.add('Batch S1b-3 owns no removals-file entry and inserts no row, so its rollback has no IN-list line');
  }
  if (_removalEntries().any((e) => e['removed_in'] == 's1b3')) out.add('the removals file has an entry removed_in s1b3; this batch owns none');
  return out;
}

/// Generator Unit 1B-F2 (OI-495, seed v27): the movement_pattern record, 12 rows whose first element changes (the core-list
/// slot_pattern copied in; E064 keeps cardio).
Map<String, dynamic> _f2Record() =>
    jsonDecode(File('scripts/data/library_f2_movement_pattern.json').readAsStringSync()) as Map<String, dynamic>;
/// The 12 ids, restated from the plan (docs/plans/2026-11-12-generator-1bf2-overlay-copy.md Ruling 4), never read from the record.
const _f2Ids = ['E015', 'E046', 'E048', 'E050', 'E127', 'E198', 'E222', 'E274', 'E276', 'E277', 'E292', 'N20'];

/// The restore lines, built in Dart: cloud movement_pattern is TEXT, so each restores the FIRST element of the record's
/// `before` as a bare quoted string. A text[] literal is NOT refused there: Postgres assignment-casts it to the text
/// `{vertical_push}` and the rollback would corrupt the row silently (measured in the local rehearsal, 2026-11-12).
List<String> _f2RestoreLines() => [
      for (final e in (_f2Record()['rows'] as List).cast<Map<String, dynamic>>())
        "UPDATE exercise_library SET movement_pattern = '${(e['before'] as List).first}' WHERE id = '${_cloudId(e['id'] as String)}';",
    ];

/// Unit 1B-F2: the rollback restores the 12 movement_pattern values (TEXT, bare strings); the unit inserts, removes and
/// merges no row, so there is no IN-list line and the header says so.
List<String> _rollbackViolationsF2(String sql) {
  final out = <String>[];
  final restores = _f2RestoreLines();
  final ids = [for (final e in (_f2Record()['rows'] as List).cast<Map<String, dynamic>>()) e['id'] as String];
  if (ids.join(' ') != _f2Ids.join(' ')) out.add('the F2 record names ${ids.join(' ')}, not the 12 planned ids');
  if (!sql.contains('-- Rollback strategy: inline   -- ${restores.join(' ')}  (')) {
    out.add('the Rollback strategy header does not name the 12 movement_pattern restores');
  }
  for (final l in restores) {
    if (!sql.contains('--   $l')) out.add('the commented rollback block does not hold: ${l.substring(0, 70)}');
  }
  if (RegExp(r'SET movement_pattern = ARRAY\[').hasMatch(sql)) {
    out.add('a movement_pattern restore writes a text[] literal into a TEXT column');
  }
  if (!sql.contains('(12 carry new values) and INSERTs 0 new row(s)')) out.add('the Destructive header does not count 12 changed rows and 0 inserted');
  if (!sql.contains('no row is added or removed (this batch owns neither)')) out.add('the Intent line does not say the unit owns no row');
  if (!sql.contains('this batch removes and adds no row, so it has no reactivation or deactivation line')) {
    out.add('the rollback sentence does not say the unit removes and adds no row');
  }
  if (sql.contains('IN ()')) out.add('an empty IN () list (a SQL syntax error)');
  if (RegExp(r'^--   UPDATE exercise_library SET is_active = (true|false) WHERE id', multiLine: true).hasMatch(sql)) {
    out.add('Unit 1B-F2 removes, merges and adds no row, so its rollback has no is_active line');
  }
  if (_removalEntries().any((e) => e['removed_in'] == 'f2')) out.add('the removals file has an entry removed_in f2; this unit owns none');
  return out;
}

/// OI-523 (seed v28): the name_aliases record, one row (G3470 Forward Lunge loses its alias "Reverse Lunge"; the cloud value is NULL).
Map<String, dynamic> _v28Record() =>
    jsonDecode(File('scripts/data/library_v28_lunge_alias.json').readAsStringSync()) as Map<String, dynamic>;
/// The one id, restated from the plan (docs/plans/2026-11-23-oi523-lunge-alias-v28.md D1), never read from the record.
const _v28Ids = ['G3470'];

/// The restore line, built in Dart from the record's `before`: the alias comes back as a text[] (name_aliases IS a text[] column).
String _v28RestoreLine() {
  final e = (_v28Record()['rows'] as List).cast<Map<String, dynamic>>().single;
  return 'UPDATE exercise_library SET name_aliases = ${_sqlArray(e['before'] as List)} WHERE id = \'${_cloudId(e['id'] as String)}\';';
}

/// OI-523: the rollback restores G3470's name_aliases; the unit inserts, removes and merges no row, so there is no IN-list line.
List<String> _rollbackViolationsV28(String sql) {
  final out = <String>[];
  final restore = _v28RestoreLine();
  final recRows = (_v28Record()['rows'] as List).cast<Map<String, dynamic>>();
  final ids = [for (final e in recRows) e['id'] as String];
  if (ids.join(' ') != _v28Ids.join(' ')) out.add('the v28 record names ${ids.join(' ')}, not the planned id G3470');
  if (jsonEncode(recRows.single['before']) != '["Reverse Lunge"]' || recRows.single['after'] != null) {
    out.add('the v28 record is not before ["Reverse Lunge"] / after null');
  }
  if (!sql.contains('-- Rollback strategy: inline   -- $restore  (')) out.add('the Rollback strategy header does not name the G3470 restore');
  if (!sql.contains('--   $restore')) out.add('the commented rollback block does not hold the G3470 restore line');
  if (!sql.contains('(1 carry new values) and INSERTs 0 new row(s)')) out.add('the Destructive header does not count 1 changed row and 0 inserted');
  if (!sql.contains('no row is added or removed (this batch owns neither)')) out.add('the Intent line does not say the unit owns no row');
  if (!sql.contains('this batch removes and adds no row, so it has no reactivation or deactivation line')) {
    out.add('the rollback sentence does not say the unit removes and adds no row');
  }
  if (sql.contains('IN ()')) out.add('an empty IN () list (a SQL syntax error)');
  if (RegExp(r'^--   UPDATE exercise_library SET is_active = (true|false) WHERE id', multiLine: true).hasMatch(sql)) {
    out.add('OI-523 removes, merges and adds no row, so its rollback has no is_active line');
  }
  if (_removalEntries().any((e) => e['removed_in'] == 'v28')) out.add('the removals file has an entry removed_in v28; this unit owns none');
  return out;
}

/// Library v30 (OI-443): E027 changes two cloud columns and E120 one; the batch inserts G0592 and G0979.
const _v30NewIds = ['G0592', 'G0979'];

/// The three restore lines, built in Dart from the old values typed in test/helpers/library_v30_rows.dart (never from the
/// generator's records), in the order the generator writes them (by row, then by record).
List<String> _v30RestoreLines() => [
      for (final (id, column) in [('E027', 'equipment_needed'), ('E027', 'coaching_cues'), ('E120', 'equipment_needed')])
        "UPDATE exercise_library SET $column = ${_sqlArray(retaggedBeforeV30[id]![column]! as List)} WHERE id = '${_cloudId(id)}';",
    ];
String _v30DeactivateLine() =>
    "UPDATE exercise_library SET is_active = false WHERE id IN (${_v30NewIds.map((i) => "'${_cloudId(i)}'").join(', ')});";

List<String> _rollbackViolationsV30(String sql) {
  final out = <String>[];
  final restores = _v30RestoreLines();
  final deactivate = _v30DeactivateLine();
  if (!sql.contains('-- Rollback strategy: inline   -- ${restores.join(' ')} $deactivate  (')) {
    out.add('the Rollback strategy header does not name the three restores and the deactivation');
  }
  for (final l in [...restores, deactivate]) {
    if (!sql.contains('--   $l')) out.add('the commented rollback block does not hold: ${l.substring(0, 70)}');
  }
  if (!sql.contains('(2 carry new values) and INSERTs 2 new row(s)')) out.add('the Destructive header does not count 2 changed rows and 2 inserted');
  if (!sql.contains('the 2 changed row(s) are E027 T-Bar Row (equipment_needed, coaching_cues), E120 Svend Press (equipment_needed) ')) {
    out.add('the Intent line does not name the two changed rows with their columns');
  }
  if (!sql.contains('0 removed and 2 inserted row(s) belong to this batch (Machine Preacher Curl and Band Pallof Press: G0592 G0979)')) {
    out.add('the Intent line does not name the two inserted rows');
  }
  if (sql.contains('IN ()')) out.add('an empty IN () list (a SQL syntax error)');
  if (RegExp(r'^--   UPDATE exercise_library SET is_active = true WHERE id', multiLine: true).hasMatch(sql)) {
    out.add('library v30 removes and merges no row, so its rollback has no reactivation line');
  }
  if (_removalEntries().any((e) => e['removed_in'] == 'v30')) out.add('the removals file has an entry removed_in v30; this batch owns none');
  return out;
}

/// Library v33 (OI-766): seven texts, restored from the old values typed in test/helpers/library_texts_v33.dart (never from the
/// generator's record); the batch inserts, removes and merges no row.
List<String> _v33RestoreLines() => [
      for (final e in textsV33.entries)
        "UPDATE exercise_library SET default_reps = '${e.value.$1}' WHERE id = '${_cloudId(e.key)}';",
    ];

List<String> _rollbackViolationsV33(String sql) {
  final out = <String>[];
  final restores = _v33RestoreLines();
  if (!sql.contains('-- Rollback strategy: inline   -- ${restores.join(' ')}  (')) out.add('the Rollback strategy header does not name the seven restores');
  for (final l in restores) {
    if (!sql.contains('--   $l')) out.add('the commented rollback block does not hold: $l');
  }
  if (!sql.contains('(7 carry new values) and INSERTs 0 new row(s)')) out.add('the Destructive header does not count 7 changed rows and 0 inserted');
  if (!sql.contains('no row is added or removed (this batch owns neither)')) out.add('the Intent line does not say the batch owns no row');
  if (sql.contains('IN ()')) out.add('an empty IN () list (a SQL syntax error)');
  if (RegExp(r'^--   UPDATE exercise_library SET is_active = (true|false) WHERE id', multiLine: true).hasMatch(sql)) {
    out.add('library v33 removes, merges and adds no row, so its rollback has no is_active line');
  }
  if (_removalEntries().any((e) => e['removed_in'] == 'v33')) out.add('the removals file has an entry removed_in v33; this batch owns none');
  return out;
}

/// Batch C2c: the rollback restores E230's four cloud columns from the record's `before`; the batch owns no removal and no twin,
/// so there is no reactivation or deactivation line and no empty `IN ()` list.
List<String> _rollbackViolationsC2c(String sql) {
  final out = <String>[];
  final line = _retagRollbackLine();
  if (!sql.contains('-- Rollback strategy: inline')) out.add('no inline rollback strategy header');
  if (!sql.contains('--   $line')) out.add('the commented rollback block does not hold the E230 restore line');
  if (!sql.contains('-- Rollback strategy: inline   -- $line')) out.add('the Rollback strategy header does not name the E230 restore');
  if (sql.contains('IN ()')) out.add('an empty IN () list (a SQL syntax error)');
  if (RegExp(r'^--   UPDATE exercise_library SET is_active = (true|false) WHERE id IN', multiLine: true).hasMatch(sql)) {
    out.add('Batch C2c removes and adds no row, so its rollback has no reactivation or deactivation line');
  }
  if (_removalEntries().any((e) => e['removed_in'] == 'c2c')) out.add('the removals file has an entry removed_in c2c; this batch owns none');
  return out;
}

/// The inline rollback of the batch the file names: C2b reactivates exactly the rows it removed (not C2a's 50) and deactivates its
/// twins, C2c restores E230. The header counts what it does.
List<String> _rollbackViolations(String sql, List<Map<String, dynamic>> rows) {
  final label = _batchLabel(sql);
  if (label == 'OI-766') return _rollbackViolationsV33(sql);
  if (label == 'OI-443') return _rollbackViolationsV30(sql);
  if (label == 'OI-523') return _rollbackViolationsV28(sql);
  if (label == '1B-F2') return _rollbackViolationsF2(sql);
  if (label == 'S1b-3') return _rollbackViolationsS1b3(sql);
  if (label == 'S1b-2') return _rollbackViolationsS1b2(sql);
  if (label == 'C2c') return _rollbackViolationsC2c(sql);
  if (label != 'C2b') return ['the Intent line names batch ${label ?? '(none)'}, which this test has no rollback shape for'];
  final out = <String>[];
  final own = _ownRemovedIds().length;
  final earlier = _removedIds().length - own;
  final twins = _twinIds().length;
  if (!sql.contains('-- Rollback strategy: inline')) out.add('no inline rollback strategy header');
  if (!sql.contains('--   ${_rollbackLine()}')) out.add('the commented rollback block does not hold the reactivation line');
  if (!sql.contains('-- Rollback strategy: inline   -- ${_rollbackLine()}')) out.add('the Rollback strategy header does not name the reactivation');
  if (!sql.contains('--   ${_twinRollbackLine()}')) out.add('the commented rollback block does not hold the twin deactivation line');
  if (!sql.contains('(reactivates exactly the $own rows this batch removed, not the $earlier of Batch C2a; a second line deactivates the $twins inserted twins;')) {
    out.add('the header does not count the $own own removals, the $earlier of C2a and the $twins twins');
  }
  if (own != 6 || twins != 4) out.add('Batch C2b removes 6 rows into 4 twins, the removals file says $own into $twins');
  return out;
}

/// Batch C2a: every removed id is deactivated by exactly one statement, after the upsert, and no removed id is upserted.
List<String> _removalViolations(String sql) {
  final out = <String>[];
  final upsertEnd = sql.lastIndexOf('name_aliases = EXCLUDED.name_aliases;');
  for (final id in _removedIds()) {
    final u = _cloudId(id);
    final plain = "UPDATE exercise_library SET is_active = false WHERE id = '$u';";
    final cue = "UPDATE exercise_library r SET is_active = false, coaching_cues = k.coaching_cues, common_mistakes = k.common_mistakes FROM exercise_library k WHERE r.id = '$u' AND";
    final n = plain.allMatches(sql).length + cue.allMatches(sql).length;
    if (n != 1) out.add('$id ($u) is deactivated by $n statements');
    final at = sql.indexOf("id = '$u'");
    if (at >= 0 && at < upsertEnd) out.add('$id deactivation precedes the upsert');
    if (RegExp("^\\('$u'", multiLine: true).hasMatch(sql)) out.add('$id is still upserted');
  }
  return out;
}

Future<ProcessResult> _generateAsync(List<String> args, String why) =>
    runSpawnAsync('node', [_generator, ...args], why: why, report: (_) {})
        .timeout(const Duration(seconds: 60), onTimeout: () => throw TimeoutException('generator run timed out: $why'));

List<Map<String, dynamic>> _rows() =>
    (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();

/// The generator's BATCH as Library Batch S1b-3 shipped it (restated from migration 175's generation, scripts/seed_exercise_library.js
/// before Unit 1B-F2): the merge branch is taken only by a batch that owns a merge, so its tests run the sandbox generator
/// with this block in place of the current one.
const _s1b3Batch = r"""const BATCH = {
  label: 'library v24, Batch S1b-3',
  diagnose: '2026-11-10-library-batch-s1b3-retire-donkey-calf-raise-c3e8f1',
  newRowSource: 'exercise-gif-set',
  batchTag: 's1b3',
  removalsFile: path.join(ROOT, 'scripts', 'data', 'library_batch_c2_removals.json'),
  keptRowRecords: [
    {
      file: path.join(ROOT, 'scripts', 'data', 'library_s1b3_name_aliases.json'),
      column: 'name_aliases',
      note: 'OI-147: G1373 Bodyweight Standing Calf Raise takes the name of E053 Donkey Calf Raise, merged into it',
    },
  ],
  newRowIds: [],
  newRowNote: 'none',
  mergesFile: path.join(ROOT, 'scripts', 'data', 'library_s1b3_merges.json'),
  previousMigration: '174',
};
""";

/// The generator's BATCH as Unit 1B-F2 shipped it (restated from migration 176's generation, scripts/seed_exercise_library.js
/// before OI-523): the F2 guard tests run the sandbox generator with this block in place of the current one, with 175 as the
/// previous seed, exactly as the S1b-3 merge tests do with `_s1b3Batch`.
const _f2Batch = r"""const BATCH = {
  label: 'library v27, Unit 1B-F2',
  diagnose: '2026-11-12-generator-overlay-copy-f2c7a9',
  newRowSource: 'exercise-gif-set',
  batchTag: 'f2',
  removalsFile: path.join(ROOT, 'scripts', 'data', 'library_batch_c2_removals.json'),
  keptRowRecords: [
    {
      file: path.join(ROOT, 'scripts', 'data', 'library_f2_movement_pattern.json'),
      column: 'movement_pattern',
      note: "movement_pattern first element: the picker's slot pattern (12 rows; E064 keeps cardio)",
    },
  ],
  newRowIds: [],
  newRowNote: 'none',
  mergesFile: path.join(ROOT, 'scripts', 'data', 'library_s1b3_merges.json'),
  previousMigration: '175',
};
""";

/// The generator's BATCH as library v30 shipped it (the generation of migration 191), for the v30 guard test.
const _v30Batch = r"""const BATCH = {
  label: 'library v30, OI-443',
  diagnose: '2026-11-28-media-two-new-two-retag-c41a7e',
  // Rows the Batch C1 importer wrote carry this `source` literal: the C1 rows, the four Batch C2b twins, the S1b-2 nine
  // and the two v30 rows.
  newRowSource: 'exercise-gif-set',
  // The removals file carries `removed_in` ('c2a' | 'c2b') per remove entry: ALL are deactivated (idempotent), but a batch's
  // rollback reactivates only the ones it removed itself. Library v30 removes and merges no row (its tag matches no entry
  // of either file).
  batchTag: 'v30',
  removalsFile: path.join(ROOT, 'scripts', 'data', 'library_batch_c2_removals.json'),
  // Kept-row records ({id, before, after} rows for ONE cloud column each; one row may sit in several records, once per
  // column): the library row must equal `after` (a record that drifted from the library would seed one thing and roll back
  // to another); `before` is what the inline rollback restores. Library v30: E027 equipment and cues, E120 equipment. The
  // OI-523 name_aliases record is live (migration 183) and re-seeds as an unchanged row, so it is not a record of this batch.
  keptRowRecords: [
    {
      file: path.join(ROOT, 'scripts', 'data', 'library_v30_equipment.json'),
      column: 'equipment_needed',
      note: 'equipment_needed: E027 barbell to machines (plate-loaded T-bar station), E120 barbell to dumbbells (weight plate)',
    },
    {
      file: path.join(ROOT, 'scripts', 'data', 'library_v30_t_bar_cues.json'),
      column: 'coaching_cues',
      note: 'coaching_cues: E027 rewritten for the standing station',
    },
  ],
  // Rows this batch INSERTs. The cloud never deletes, so the rollback would deactivate them.
  newRowIds: ['G0592', 'G0979'],
  newRowNote: 'Machine Preacher Curl and Band Pallof Press',
  // The importer's merges record ({id, name, into, merged_in}): rows retired INTO a kept row. The rows whose merged_in is
  // batchTag are this batch's own: deactivated here for the first time, and reactivated (with their own cues from the
  // previous seed) by its rollback. A missing file is a hard stop. Library v30 owns no merge; the S1b-3 merge (E053 into
  // G1373) re-runs as an idempotent retire UPDATE.
  mergesFile: path.join(ROOT, 'scripts', 'data', 'library_s1b3_merges.json'),
  // The seed migration this one follows: its text is the other half of the rollback sentence.
  previousMigration: '183',
};
""";

/// The generator's BATCH as OI-523 shipped it (restated from the generator at d2d92832, the generation of migration 183):
/// the v28 guard test runs the sandbox generator with this block in place of the current one, with 176 as the previous seed.
const _v28Batch = r"""const BATCH = {
  label: 'library v28, OI-523',
  diagnose: '2026-11-23-lunge-alias-v28-b4d9e1',
  // Rows the Batch C1 importer wrote carry this `source` literal: the C1 rows, the four Batch C2b twins and the S1b-2 nine.
  newRowSource: 'exercise-gif-set',
  // The removals file carries `removed_in` ('c2a' | 'c2b') per remove entry: ALL are deactivated (idempotent), but a batch's
  // rollback reactivates only the ones it removed itself. OI-523 (library v28) removes and merges no row (its tag matches no entry
  // of either file).
  batchTag: 'v28',
  removalsFile: path.join(ROOT, 'scripts', 'data', 'library_batch_c2_removals.json'),
  // Kept-row records ({id, before, after} rows for ONE cloud column each): the library row must equal `after` (a record that
  // drifted from the library would seed one thing and roll back to another); `before` is what the inline rollback restores.
  // OI-523: name_aliases on G3470 Forward Lunge (the alias "Reverse Lunge" goes; the cloud value becomes NULL). The F2
  // movement_pattern record is live (migration 176) and the S1b-3 name_aliases record is live (migration 175): both re-seed as
  // unchanged rows, so neither is a record of this batch.
  keptRowRecords: [
    {
      file: path.join(ROOT, 'scripts', 'data', 'library_v28_lunge_alias.json'),
      column: 'name_aliases',
      note: 'name_aliases: the wrong-movement alias "Reverse Lunge" removed from G3470 Forward Lunge (1 row; the cloud value becomes NULL)',
    },
  ],
  // Rows this batch INSERTs. The cloud never deletes, so the rollback would deactivate them. OI-523 adds none.
  newRowIds: [],
  newRowNote: 'none',
  // The importer's merges record ({id, name, into, merged_in}): rows retired INTO a kept row. The rows whose merged_in is
  // batchTag are this batch's own: deactivated here for the first time, and reactivated (with their own cues from the
  // previous seed) by its rollback. A missing file is a hard stop. OI-523 owns no merge; the S1b-3 merge (E053 into
  // G1373) re-runs as an idempotent retire UPDATE.
  mergesFile: path.join(ROOT, 'scripts', 'data', 'library_s1b3_merges.json'),
  // The seed migration this one follows: its text is the other half of the rollback sentence.
  previousMigration: '176',
};
""";

const _sandboxName = '999_guard_seed_exercise_library.sql';
File _sandboxOut(Directory root) => File('${root.path}/out/$_sandboxName');
Future<ProcessResult> _runSandbox(Directory root, String why) =>
    runSpawnAsync('node', ['${root.path}/scripts/seed_exercise_library.js', _sandboxName, '--out', '${root.path}/out'],
            why: why, report: (_) {})
        .timeout(const Duration(seconds: 60));
Future<void> _refused(Directory root, String why, List<String> says) async {
  final r = await _runSandbox(root, why);
  expect(r.exitCode, 2, reason: '$why: ${r.stdout}${r.stderr}');
  for (final w in says) {
    expect('${r.stderr}', contains(w), reason: why);
  }
  expect(_sandboxOut(root).existsSync(), isFalse, reason: '$why: nothing written');
}

/// A temp copy of the generator and every input it reads (never the real tree): the library, the removals file, the merges
/// record, the kept-row records (v33, v30, v28, F2 and S1b-3) and the previous seed migration [prev].
Future<void> _withGeneratorSandbox(String prev, Future<void> Function(Directory root, File gen, String genText) body) async {
  final root = Directory.systemTemp.createTempSync('seed_guard_');
  try {
    Directory('${root.path}/scripts/data').createSync(recursive: true);
    Directory('${root.path}/assets/data').createSync(recursive: true);
    Directory('${root.path}/supabase/migrations').createSync(recursive: true);
    final gen = File('${root.path}/scripts/seed_exercise_library.js')..writeAsStringSync(File(_generator).readAsStringSync());
    for (final f in [
      'scripts/data/library_batch_c2_removals.json',
      'scripts/data/library_s1b3_merges.json',
      'scripts/data/library_f2_movement_pattern.json',
      'scripts/data/library_v28_lunge_alias.json',
      'scripts/data/library_s1b3_name_aliases.json',
      'scripts/data/library_v30_equipment.json',
      'scripts/data/library_v30_t_bar_cues.json',
      'scripts/data/library_v33_default_reps.json',
      'assets/data/exercise_library.json',
      'supabase/migrations/${prev}_reseed_exercise_library.sql',
    ]) {
      File('${root.path}/$f').writeAsStringSync(File(f).readAsStringSync());
    }
    await body(root, gen, gen.readAsStringSync());
  } finally {
    root.deleteSync(recursive: true);
  }
}

/// The cloud movement_pattern (the 4th field) of the tuple under [libraryId] in [sql].
String _tupleMovementPattern(String sql, String libraryId) {
  final line = sql.split('\n').singleWhere((l) => l.startsWith("('${_cloudId(libraryId)}'"));
  final m = RegExp(r"^\('[0-9a-f-]{36}', '(?:[^']|'')*', (?:'(?:[^']|'')*'|NULL), '((?:[^']|'')*)'").firstMatch(line);
  if (m == null) throw StateError('$libraryId: no movement_pattern field in $line');
  return m.group(1)!;
}

/// The VALUES tuples of [sql] by cloud uuid.
Map<String, String> _tuplesById(String sql) => {
      for (final l in sql.split('\n'))
        if (RegExp(r"^\('[0-9a-f-]{36}'").hasMatch(l)) l.substring(2, 38): l.replaceFirst(RegExp(r'[,;]$'), ''),
    };

void main() {
  group('exercise_library cloud seed (diagnose ada3fb)', () {
    // 074 was the ORIGINAL seed (259 rows) and is applied, therefore immutable.
    // A library change mints the NEXT seed migration rather than rewriting it, so
    // this resolves the newest one instead of naming a number that goes stale on
    // the next re-seed -- which is exactly what happened when OI-89 grew the
    // library to 271 and this test still measured 074.
    final seedFile = _newestSeedMigration();
    final originalSeed =
        File('supabase/migrations/074_seed_exercise_library.sql');
    final ledgerFile = File('backups/applied_migrations.json');
    final bundledSeed = File('assets/data/exercise_library.json');

    test('074_seed_exercise_library.sql exists with required header tags', () {
      expect(seedFile.existsSync(), isTrue,
          reason: 'Seed migration must be present on disk for re-apply.');
      expect(originalSeed.existsSync(), isTrue,
          reason: '074 is referenced by the applied ledger and must stay on '
              'disk -- it is also the rollback path for every later re-seed.');
      final content = seedFile.readAsStringSync();
      expect(content, contains('-- Intent:'),
          reason: 'Migration must have Intent header per supabase/migrations/CLAUDE.md.');
      expect(content, contains('-- Destructive?:'),
          reason: 'Migration must declare Destructive flag.');
      expect(content, contains('-- Rollback strategy:'),
          reason: 'Migration must declare Rollback strategy.');
      expect(content, contains('-- Linked diagnose-doc:'),
          reason: 'Migration must link to a diagnose-doc.');
      expect(content, contains('INSERT INTO exercise_library'),
          reason: 'Migration must perform the seed INSERT.');
      expect(content, contains('ON CONFLICT (id) DO UPDATE'),
          reason: 'Migration must be idempotent via ON CONFLICT DO UPDATE.');
    });

    test('seed row count matches bundled JSON entry count', () {
      final jsonData = jsonDecode(bundledSeed.readAsStringSync()) as List;
      final expectedRows = jsonData.length;
      // Count VALUES tuples by counting opening `(` at start of a line — each
      // single-line VALUES tuple from the generator begins with `(`.
      final sql = seedFile.readAsStringSync();
      final tupleStarts = _tupleStart.allMatches(sql).length;
      expect(tupleStarts, equals(expectedRows),
          reason:
              'Seed SQL must contain one VALUES tuple per bundled exercise '
              '(json=$expectedRows, sql=$tupleStarts). Re-run '
              'scripts/seed_exercise_library.js if drift detected.');
      // Sanity floor — the coach's form-cue tool needs a healthy library.
      expect(expectedRows, greaterThanOrEqualTo(250),
          reason:
              'Bundled exercise_library shrank below 250 entries; '
              'verify intentional curation OR investigate accidental deletion.');
    });

    // Batch C1: every shipped row, new ones included, reaches the cloud seed under the uuid the
    // namespace gives it (a tuple count alone passes if one row is dropped and another doubled).
    test('every library row has exactly one tuple under its cloud uuid, new rows included', () {
      final rows = (jsonDecode(bundledSeed.readAsStringSync()) as List).cast<Map<String, dynamic>>();
      expect(rows.where((r) => r['source'] == _newRowSource), isNotEmpty);
      expect(_tupleViolations(seedFile.readAsStringSync(), rows), isEmpty);
    });

    test('the inline rollback is the one the batch label names (C2b reactivates its removals, C2c restores E230, S1b-2 restores E010 / E045 and deactivates its nine rows, S1b-3 restores G1373 name_aliases and reactivates E053 with its own cues, 1B-F2 restores 12 movement_pattern values as TEXT), and the header counts it', () {
      final rows = (jsonDecode(bundledSeed.readAsStringSync()) as List).cast<Map<String, dynamic>>();
      expect(_rollbackViolations(seedFile.readAsStringSync(), rows), isEmpty);
    });

    test('Batch C2a: every removed id is deactivated once, after the upsert, and not upserted', () {
      expect(_removalViolations(seedFile.readAsStringSync()), isEmpty);
    });

    // Batch A (library v12): 7 rows were retired into a kept twin (merged_ids); Library Batch S1b-3 merged an 8th
    // (E053 into G1373) through the importer's merge stage, with the same cloud statement.
    // Cloud keeps the retired row (is_active = false) because nothing deletes
    // there, and it takes the kept row's cues (historical: getFormCues matched
    // by exact name with no is_active filter until OI-438/OI-469, and it now
    // skips retired rows), and three retired rows (E165/E167/E168)
    // are shifted rows whose own cue text is wrong.
    group('library v12 merges reach the cloud seed', () {
      final rows = (jsonDecode(bundledSeed.readAsStringSync()) as List)
          .cast<Map<String, dynamic>>();
      final sql = seedFile.readAsStringSync();

      test('the namespace still yields the ids live cloud holds', () {
        // E241 read back from live exercise_library on 2026-10-22.
        expect(_cloudId('E241'), '0916f91b-33e0-579f-9e1d-269520b60e47');
      });

      test('name_aliases is an INSERT column and is updated on conflict', () {
        final columns = RegExp(r'INSERT INTO exercise_library \(([^)]*)\)')
            .firstMatch(sql)!
            .group(1)!;
        expect(columns, contains('name_aliases'));
        expect(sql, contains('name_aliases = EXCLUDED.name_aliases'));
      });

      test('each retired row is deactivated and takes its kept twin\'s cues', () {
        final missing = <String>[];
        var pairs = 0;
        for (final kept in rows.where((r) => r['merged_ids'] is List)) {
          for (final retired in kept['merged_ids'] as List) {
            pairs++;
            final stmt = 'UPDATE exercise_library r SET is_active = false, '
                'coaching_cues = k.coaching_cues, '
                'common_mistakes = k.common_mistakes '
                'FROM exercise_library k '
                "WHERE r.id = '${_cloudId(retired as String)}' "
                "AND k.id = '${_cloudId(kept['id'] as String)}';";
            if (!sql.contains(stmt)) missing.add('$retired -> ${kept['id']}');
          }
        }
        expect(pairs, 8);
        expect(missing, isEmpty);
      });

      test('the retire UPDATEs run after the upsert has repaired the kept cues',
          () {
        // Each UPDATE copies the kept twin's cues. Before the upsert those are
        // still the shifted text, so the order is what makes the copy right.
        // lastIndexOf: a --split file ends the first statement earlier than the second.
        final upsertEnd = sql.lastIndexOf('name_aliases = EXCLUDED.name_aliases;');
        final firstUpdate = sql.indexOf('UPDATE exercise_library r ');
        expect(upsertEnd, greaterThan(0));
        expect(firstUpdate, greaterThan(upsertEnd));
      });

      test('no UPDATE line starts like a VALUES tuple', () {
        final bad = sql
            .split('\n')
            .where((l) => l.startsWith("('") && l.contains('UPDATE'))
            .toList();
        expect(bad, isEmpty);
      });

      test('the header declares the row rewrite and an inline rollback', () {
        // supabase/migrations/CLAUDE.md: "yes" when a migration rewrites rows.
        expect(sql, contains('-- Destructive?: yes'));
        expect(sql, contains('-- Rollback strategy: inline'));
      });
    });

    test('backups/applied_migrations.json records the 074 apply', () {
      expect(ledgerFile.existsSync(), isTrue);
      final raw = jsonDecode(ledgerFile.readAsStringSync()) as List;
      final entries = raw
          .map((e) => e is String ? {'migration': e} : e as Map<String, dynamic>)
          .toList();
      final has074 = entries.any((e) => e['migration'] == '074');
      expect(has074, isTrue,
          reason:
              'Migration 074 must be in backups/applied_migrations.json '
              'per CLAUDE.md §4.5 (feedback_migration_apply_record_pair.md).');
      final entry = entries.firstWhere((e) => e['migration'] == '074');
      expect(entry['diagnose'], equals('ada3fb'),
          reason: 'Entry should link to diagnose ada3fb for traceability.');
      expect(entry['hash'], isNotNull,
          reason: 'Entry must carry sha256 hash for integrity audit.');
    });

    test('getFormCues is a cloud reader of exercise_library and is listed in the tool registry', () {
      // Pin the cloud-reader contract — the coach's form-cue tool is the
      // remaining Edge Function code that SELECTs exercise_library (the
      // beat-my-coach reader's source was removed in OI-395; promote-community-item
      // only INSERTs). If someone refactors it away from exercise_library,
      // this test reminds them to update the SoT model in
      // docs/architecture/database.md.
      String stripComments(String src) => src
          .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
          .replaceAll(RegExp(r'(?<!:)//[^\n]*'), '');

      final tool =
          File('supabase/functions/_shared/tools/exercise/getFormCues.ts');
      expect(tool.existsSync(), isTrue);
      // Comment-stripped, and EXACTLY the two reads the app's getByExactName has
      // (stage 1 exact match, stage 2 alias match; OI-507; the partial stage the
      // app never had was removed in OI-538 Landing 4e-iii): a missing or
      // commented-out read fails, and so does a third (a partial stage put back).
      final reads = RegExp(r'\.from\("exercise_library"\)')
          .allMatches(stripComments(tool.readAsStringSync()))
          .length;
      // PRESENCE pin only (OI-438/OI-469/OI-507): every read skips retired rows. The
      // behavioural protection is getFormCues_test.ts (Deno), which applies the
      // filters to a fake table with the retired row listed first.
      final activeFilters = RegExp(r'\.eq\("is_active", true\)')
          .allMatches(stripComments(tool.readAsStringSync()))
          .length;
      expect(activeFilters, 2,
          reason: 'both getFormCues reads (exact + alias) must '
              'filter is_active = true; found $activeFilters '
              '(OI-438/OI-469/OI-507, OI-538 4e-iii).');
      expect(reads, 2,
          reason:
              'getFormCues is the canonical cloud reader for exercise_library '
              '(stage 1 exact + stage 2 alias, as the app; found $reads live reads). '
              'If you removed a read, also update docs/architecture/database.md '
              'and consider deleting migration 074.');

      // A reader nobody can reach is not a reader: the tool must still be an
      // ENTRY of the ALL_TOOLS array the tool loop offers. Scoped to the array
      // body (the import line also ends in `getFormCuesTool`, and once a
      // second exercise tool joins it the formatter makes the import
      // multi-line with trailing commas), comments stripped so a
      // commented-out entry does not count.
      final registry = File('supabase/functions/_shared/tools/registry.ts');
      expect(registry.existsSync(), isTrue);
      final raw = registry.readAsStringSync();
      final start = raw.indexOf('const ALL_TOOLS');
      final end = raw.indexOf('];', start);
      expect(start, greaterThan(0));
      expect(end, greaterThan(start));
      final arrayBody = stripComments(raw.substring(start, end));
      expect(arrayBody, contains('getFormCuesTool,'),
          reason:
              'getFormCuesTool must stay an ALL_TOOLS entry, or the '
              'cloud reader of exercise_library becomes an orphan file.');
    });
  });

  // The generator itself, run into a temp directory (never into supabase/migrations): these are green before the
  // migration file exists, and the mutations act on the GENERATED text.
  group('the seed generator CLI (Batch C1): <name> [--split] [--out <dir>]', () {
    late Directory tmp;
    late List<Map<String, dynamic>> rows;
    late String plain;
    late String split;
    setUpAll(() async {
      tmp = Directory.systemTemp.createTempSync('seedgen_');
      rows = (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
      final a = await _generateAsync(['999_reseed_exercise_library.sql', '--out', '${tmp.path}/plain'], 'generator, one statement');
      expect(a.exitCode, 0, reason: '${a.stdout}${a.stderr}');
      final b = await _generateAsync(['--split', '998_reseed_exercise_library.sql', '--out', '${tmp.path}/split'], 'generator --split with the flag first');
      expect(b.exitCode, 0, reason: '${b.stdout}${b.stderr}');
      plain = File('${tmp.path}/plain/999_reseed_exercise_library.sql').readAsStringSync();
      split = File('${tmp.path}/split/998_reseed_exercise_library.sql').readAsStringSync();
    });
    tearDownAll(() => tmp.deleteSync(recursive: true));

    test('a run without a file name exits non-zero and writes nothing (it never falls back to an applied migration)', () async {
      final r = await _generateAsync(const [], 'generator without a name');
      expect(r.exitCode, isNot(0));
      final r2 = await _generateAsync(['--out', '${tmp.path}/none'], 'generator with only --out');
      expect(r2.exitCode, isNot(0));
      expect(Directory('${tmp.path}/none').existsSync(), isFalse);
    });

    test('a name whose number the applied ledger records is refused unless --out redirects it', () async {
      final r = await _generateAsync(['162_reseed_exercise_library.sql'], 'generator against an applied number');
      expect(r.exitCode, isNot(0), reason: 'would have rewritten the immutable applied migration 162');
      expect('${r.stderr}', contains('already in the applied ledger'));
    });

    // B-pass finding (reviewer A, 2026-10-26): the ledger refusal ran only when --out was ABSENT, so the explicit spelling of
    // the default directory skipped it and rewrote the applied, immutable migration. The mirror of "default directory" is
    // "an --out that resolves to the default directory", in every spelling.
    test('an explicit --out that IS supabase/migrations is refused for an applied number, in every spelling, and writes nothing', () async {
      final applied = File('supabase/migrations/162_reseed_exercise_library.sql');
      final before = applied.readAsBytesSync();
      for (final out in ['supabase/migrations', './supabase/migrations', 'supabase/../supabase/migrations/', Directory('supabase/migrations').absolute.path]) {
        final r = await _generateAsync(['162_reseed_exercise_library.sql', '--out', out], 'generator, applied number, --out $out');
        expect(r.exitCode, isNot(0), reason: '--out $out rewrote the immutable applied migration 162');
        expect('${r.stderr}', contains('already in the applied ledger'), reason: '--out $out');
      }
      expect(applied.readAsBytesSync(), before);
    });

    test('--out and the name work in either order; the default output directory is not touched', () async {
      final r = await _generateAsync(['--out', '${tmp.path}/order', '997_reseed_exercise_library.sql'], 'generator with --out first');
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(File('${tmp.path}/order/997_reseed_exercise_library.sql').existsSync(), isTrue);
      expect(File('supabase/migrations/997_reseed_exercise_library.sql').existsSync(), isFalse);
    });

    test('one INSERT by default; --split gives two, each ending in the ON CONFLICT clause, tuples equal the JSON length', () {
      expect('INSERT INTO exercise_library'.allMatches(plain).length, 1);
      expect('INSERT INTO exercise_library'.allMatches(split).length, 2);
      expect('name_aliases = EXCLUDED.name_aliases;'.allMatches(split).length, 2);
      expect(_tupleStart.allMatches(plain).length, rows.length);
      expect(_tupleStart.allMatches(split).length, rows.length);
      // Each statement closes with its own conflict clause before the next one starts.
      final firstStart = split.indexOf('INSERT INTO exercise_library');
      final firstEnd = split.indexOf('name_aliases = EXCLUDED.name_aliases;');
      final secondStart = split.indexOf('INSERT INTO exercise_library', firstStart + 1);
      expect(firstStart, greaterThanOrEqualTo(0));
      expect(firstStart, lessThan(firstEnd));
      expect(firstEnd, lessThan(secondStart));
      expect(_tupleViolations(split, rows), isEmpty);
    });

    test('the generated file carries the C1 header, every row uuid and the pinned rollback', () {
      expect(plain, contains('-- Destructive?: yes'));
      expect(plain, contains('-- Linked diagnose-doc: 2026-12-26-library-text-not-in-its-unit-a61f0c'));
      expect(_batchLabel(plain), 'OI-766', reason: 'the generator names the batch the rollback checks are shaped by');
      expect(_removalViolations(plain), isEmpty);
      expect(_removalViolations(split), isEmpty);
      expect(_tupleViolations(plain, rows), isEmpty);
      expect(_rollbackViolations(plain, rows), isEmpty);
      expect(_rollbackViolations(split, rows), isEmpty);
    });

    test('MUTATION: a dropped tuple, a doubled tuple and a foreign tuple are each a violation', () {
      final lines = plain.split('\n');
      final i = lines.indexWhere((l) => l.startsWith("('"));
      final dropped = [...lines]..removeAt(i);
      expect(_tupleViolations(dropped.join('\n'), rows), isNotEmpty, reason: 'dropped');
      final doubled = [...lines]..insert(i, lines[i]);
      expect(_tupleViolations(doubled.join('\n'), rows), isNotEmpty, reason: 'doubled');
      final foreign = [...lines]..insert(i, lines[i].replaceFirst(RegExp(r"^\('[0-9a-f-]{36}'"), "('00000000-0000-5000-8000-000000000000'"));
      expect(_tupleViolations(foreign.join('\n'), rows), isNotEmpty, reason: 'foreign uuid');
    });

    // Batch C2b's rollback shape is still checked, against the applied file 171 (immutable, on disk): the shape-aware branch
    // for a label other than the newest batch's must keep catching what it caught.
    test('MUTATION (C2b branch, migration 171): deleting the reactivation line, or turning it into a deactivation, is a violation', () {
      final c2b = File('supabase/migrations/171_reseed_exercise_library.sql').readAsStringSync();
      expect(_batchLabel(c2b), 'C2b');
      expect(_rollbackViolations(c2b, rows), isEmpty, reason: 'the applied file 171 is green under its own shape');
      final gone = c2b.replaceAll(_rollbackLine(), '');
      expect(gone, isNot(c2b), reason: 'the mutation must apply');
      expect(_rollbackViolations(gone, rows), isNotEmpty, reason: 'line deleted');
      final other = c2b.replaceAll('SET is_active = true WHERE id IN', 'SET is_active = false WHERE id IN');
      expect(other, isNot(c2b), reason: 'the mutation must apply');
      expect(_rollbackViolations(other, rows), isNotEmpty, reason: 'wrong direction');
    });

    // Batch C2c (OI-474): the rollback restores E230's four cloud columns. Each mutation is a way the line is lost or changed.
    // Since Library Batch S1b-2 the generator emits the S1b-2 shape, so the C2c branch is checked against the applied file 173
    // (immutable, on disk), as the C2b branch is against 171.
    test('the C2c file (migration 173) restores the four E230 columns from the record before, and its arrays are verbatim those of migration 171', () {
      final c2c = File('supabase/migrations/173_reseed_exercise_library.sql').readAsStringSync();
      expect(_batchLabel(c2c), 'C2c');
      final before = (_retagRecord()['before'] as Map).cast<String, dynamic>();
      final line = _retagRollbackLine();
      expect(c2c, contains('--   $line'));
      expect(line, contains("equipment_needed = ARRAY['cables']::text[]"));
      expect(line, contains("logging_type = 'weight_reps'"));
      // MIRROR: the restored values are the ones the PREVIOUS seed gave the row, byte for byte (the tuple of E230 in 171).
      final c2b = File('supabase/migrations/171_reseed_exercise_library.sql').readAsStringSync();
      final tuple = c2b.split('\n').singleWhere((l) => l.startsWith("('${_cloudId('E230')}'"));
      for (final k in ['equipment_needed', 'coaching_cues', 'common_mistakes']) {
        expect(tuple, contains(_sqlArray(before[k] as List)), reason: '$k: before must be what 171 seeded');
      }
      expect(tuple, contains("'${before['logging_type']}'"));
    });

    test('MUTATION (C2c, migration 173): a deleted restore line, one changed cue, a dropped WHERE, an empty IN () and a stray reactivation are each a violation', () {
      final plain = File('supabase/migrations/173_reseed_exercise_library.sql').readAsStringSync();
      final line = _retagRollbackLine();
      expect(_rollbackViolations(plain, rows), isEmpty);
      final gone = plain.replaceAll('--   $line', '');
      expect(gone, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(gone, rows), isNotEmpty, reason: 'line deleted');
      final cue = ((_retagRecord()['before'] as Map)['coaching_cues'] as List).first as String;
      final edited = plain.replaceAll("'$cue'", "'${cue}x'");
      expect(edited, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(edited, rows), isNotEmpty, reason: 'one cue of the restore changed');
      final noWhere = plain.replaceAll(" WHERE id = '${_cloudId('E230')}';", ';');
      expect(noWhere, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(noWhere, rows), isNotEmpty, reason: 'WHERE dropped');
      expect(_rollbackViolations('$plain\n-- UPDATE exercise_library SET is_active = true WHERE id IN ();', rows), isNotEmpty, reason: 'empty IN ()');
      expect(_rollbackViolations('$plain\n--   UPDATE exercise_library SET is_active = true WHERE id IN (\'x\');', rows), isNotEmpty, reason: 'stray reactivation');
    });

    test('an Intent line that names a batch this test has no shape for (or none) is a violation, never a pass', () {
      final unknown = plain.replaceFirst('OI-766)', 'OI-999)');
      expect(unknown, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(unknown, rows), isNotEmpty);
      final batchWord = plain.replaceFirst('OI-766)', 'Batch OI-766)');
      expect(batchWord, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(batchWord, rows), isNotEmpty, reason: 'an OI label spelled as a Batch is no known shape');
      final none = plain.replaceFirst(RegExp(r'exercises, library v\d+, OI-766\)'), 'exercises)');
      expect(none, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(none, rows), isNotEmpty);
    });

    // Since Library Batch S1b-3 the generator emits the S1b-3 shape, so the S1b-2 checks run against the applied file 174
    // (immutable, on disk), as the C2c branch runs against 173 and C2b against 171.
    test('Batch S1b-2 (migration 174) owns no removal: no removals entry is removed_in s1b2; the file has no reactivation line and ONE deactivation of its nine rows', () {
      final plain = File('supabase/migrations/174_reseed_exercise_library.sql').readAsStringSync();
      expect(_batchLabel(plain), 'S1b-2');
      expect(_removalEntries().where((e) => e['removed_in'] == 's1b2'), isEmpty);
      expect(plain, isNot(contains('IN ()')));
      expect(plain, isNot(contains('SET is_active = true WHERE id IN')));
      expect('SET is_active = false WHERE id IN'.allMatches(plain).length, 2, reason: 'the header and the commented block');
      expect(plain, contains(_s1b2DeactivateLine()));
    });

    test('the S1b-2 restores are the values migration 173 seeded for E010 and E045, and the nine rows have no tuple in 173', () {
      final plain = File('supabase/migrations/174_reseed_exercise_library.sql').readAsStringSync();
      final c2c = File('supabase/migrations/173_reseed_exercise_library.sql').readAsStringSync();
      for (final e in (_s1b2Record()['rows'] as List).cast<Map<String, dynamic>>()) {
        final tuple = c2c.split('\n').singleWhere((l) => l.startsWith("('${_cloudId(e['id'] as String)}'"));
        expect(tuple, contains(_sqlArray(e['before'] as List)), reason: '${e['id']}: before must be what 173 seeded');
      }
      for (final id in _s1b2NewIds) {
        expect(c2c, isNot(contains("('${_cloudId(id)}'")), reason: '$id is new in S1b-2');
        expect(plain, contains("('${_cloudId(id)}'"), reason: '$id has a tuple in the S1b-2 file');
      }
    });

    test('MUTATION (S1b-2, migration 174): a deleted restore, a changed restore value, a dropped deactivation and a stray reactivation are each a violation', () {
      final plain = File('supabase/migrations/174_reseed_exercise_library.sql').readAsStringSync();
      expect(_rollbackViolations(plain, rows), isEmpty);
      final restore = _s1b2RestoreLines().first;
      final gone = plain.replaceAll('--   $restore', '');
      expect(gone, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(gone, rows), isNotEmpty, reason: 'restore deleted');
      final value = plain.replaceAll("ARRAY['Beginner','Intermediate']::text[] WHERE id = '${_cloudId('E010')}'",
          "ARRAY['Beginner','Intermediate','Advanced']::text[] WHERE id = '${_cloudId('E010')}'");
      expect(value, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(value, rows), isNotEmpty, reason: 'restore value changed');
      final noDeactivate = plain.replaceAll('--   ${_s1b2DeactivateLine()}', '');
      expect(noDeactivate, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(noDeactivate, rows), isNotEmpty, reason: 'deactivation dropped');
      expect(_rollbackViolations('$plain\n--   UPDATE exercise_library SET is_active = true WHERE id IN (\'x\');', rows), isNotEmpty,
          reason: 'stray reactivation');
    });

    // Since Unit 1B-F2 the generator emits the F2 shape, so the S1b-3 checks run against the applied file 175 (immutable, on
    // disk), as the S1b-2 checks run against 174.
    test('MUTATION (S1b-3, migration 175): a deleted restore, a reactivation that lost E053\'s own cue, a dropped reactivation, an idempotent claim and a stray IN-list line are each a violation', () {
      final plain = File('supabase/migrations/175_reseed_exercise_library.sql').readAsStringSync();
      expect(_batchLabel(plain), 'S1b-3');
      expect(_rollbackViolations(plain, rows), isEmpty);
      final restore = _s1b3RestoreLine();
      final gone = plain.replaceAll('--   $restore', '');
      expect(gone, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(gone, rows), isNotEmpty, reason: 'restore deleted');
      final cue = (_e053V23()['coaching_cues'] as List).first as String;
      final edited = plain.replaceAll("'${cue.replaceAll("'", "''")}','", "'${cue}x','");
      expect(edited, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(edited, rows), isNotEmpty, reason: 'one of E053\'s own cues changed');
      final noReactivate = plain.replaceAll('--   ${_s1b3ReactivateLine()}', '');
      expect(noReactivate, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(noReactivate, rows), isNotEmpty, reason: 'reactivation dropped');
      final idempotent = plain.replaceAll("1 first-time, this batch's merge of E053 Donkey Calf Raise into G1373", 'all idempotent');
      expect(idempotent, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(idempotent, rows), isNotEmpty, reason: 'E053 claimed already inactive');
      expect(_rollbackViolations('$plain\n--   UPDATE exercise_library SET is_active = false WHERE id IN (\'x\');', rows), isNotEmpty,
          reason: 'stray deactivation');
      // MIRROR: the reactivation's cues are the ones migration 174 seeded for E053, byte for byte.
      final m174 = File('supabase/migrations/174_reseed_exercise_library.sql').readAsStringSync();
      final tuple = m174.split('\n').singleWhere((l) => l.startsWith("('${_cloudId('E053')}'"));
      expect(tuple, contains(_sqlArray(_e053V23()['coaching_cues'] as List)));
      expect(tuple, contains(_sqlArray(_e053V23()['common_mistakes'] as List)));
    });

    // Unit 1B-F2 (seed v27, OI-495): the restores are what 175 seeded, the applied file 176 (immutable, on disk; since OI-523 the
    // generator emits the v28 shape) differs from 175 on exactly the 12 tuples, and each of those holds the first element of
    // the record's after.
    test('Unit 1B-F2: the 12 restores are the movement_pattern values migration 175 seeded, and the generated file differs from 175 on exactly those 12 tuples', () {
      final m175 = File('supabase/migrations/175_reseed_exercise_library.sql').readAsStringSync();
      final plain = File('supabase/migrations/176_reseed_exercise_library.sql').readAsStringSync();
      expect(_batchLabel(plain), '1B-F2');
      final byId = {for (final r in rows) r['id'] as String: r};
      for (final e in (_f2Record()['rows'] as List).cast<Map<String, dynamic>>()) {
        final id = e['id'] as String;
        expect(_tupleMovementPattern(m175, id), (e['before'] as List).first, reason: '$id: before must be what 175 seeded');
        expect(_tupleMovementPattern(plain, id), (e['after'] as List).first, reason: '$id: the new tuple holds the after');
        expect(e['after'], byId[id]!['movement_pattern'], reason: '$id: after is the library row');
        expect((e['before'] as List).first, isNot((e['after'] as List).first), reason: '$id: a record row changes the cloud value');
      }
      // E064 keeps its first element (cardio), so it is no record row and its tuple does not change.
      expect(_tupleMovementPattern(m175, 'E064'), 'cardio');
      expect(_tupleMovementPattern(plain, 'E064'), 'cardio');
      final a = _tuplesById(m175);
      final b = _tuplesById(plain);
      expect(b.keys.toSet(), a.keys.toSet(), reason: 'no row added or dropped');
      final differ = [for (final k in a.keys) if (a[k] != b[k]) k]..sort();
      expect(differ, ([for (final i in _f2Ids) _cloudId(i)]..sort()));
    });

    test('MUTATION (Unit 1B-F2, migration 176): a deleted restore, a changed restore value, an array-literal restore, a wrong changed-row count and a stray is_active line are each a violation', () {
      final plain = File('supabase/migrations/176_reseed_exercise_library.sql').readAsStringSync();
      expect(_batchLabel(plain), '1B-F2');
      expect(_rollbackViolations(plain, rows), isEmpty);
      final restore = _f2RestoreLines().first;
      expect(restore, "UPDATE exercise_library SET movement_pattern = 'vertical_push' WHERE id = '${_cloudId('E015')}';");
      final gone = plain.replaceAll('--   $restore', '');
      expect(gone, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(gone, rows), isNotEmpty, reason: 'restore deleted');
      final value = plain.replaceAll("SET movement_pattern = 'vertical_push' WHERE", "SET movement_pattern = 'shoulder_isolation' WHERE");
      expect(value, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(value, rows), isNotEmpty, reason: 'restore value changed');
      final array = plain.replaceAll("SET movement_pattern = 'vertical_push' WHERE", "SET movement_pattern = ARRAY['vertical_push']::text[] WHERE");
      expect(array, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(array, rows), isNotEmpty, reason: 'a text[] literal into a TEXT column');
      final count = plain.replaceAll('(12 carry new values)', '(11 carry new values)');
      expect(count, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(count, rows), isNotEmpty, reason: 'changed-row count');
      expect(_rollbackViolations('$plain\n--   UPDATE exercise_library SET is_active = true WHERE id = \'x\';', rows), isNotEmpty,
          reason: 'stray reactivation');
    });

    // Library v33 (OI-766): the restores are what 191 seeded, and the generated file differs from 191 on exactly the seven rows.
    test('library v33: the restores are the texts migration 191 seeded, and the generated file differs from 191 on exactly the seven rows', () {
      final a = _tuplesById(File('supabase/migrations/191_reseed_exercise_library.sql').readAsStringSync());
      final b = _tuplesById(plain);
      for (final e in textsV33.entries) {
        expect(a[_cloudId(e.key)], contains(", '${e.value.$1}', "), reason: '${e.key}: before is what 191 seeded');
        expect(b[_cloudId(e.key)], contains(", '${e.value.$2}', "), reason: '${e.key} changed');
      }
      expect(b.keys.toSet(), a.keys.toSet(), reason: 'no row added or dropped');
      expect({for (final k in a.keys) if (a[k] != b[k]) k}, {for (final id in textsV33.keys) _cloudId(id)});
    });

    test('MUTATION (library v33): each deleted restore, a changed restore value, a wrong count and a stray is_active line are each a violation', () {
      for (final sql in [plain, split]) {
        expect(_rollbackViolations(sql, rows), isEmpty);
      }
      for (final line in _v33RestoreLines()) {
        final gone = plain.replaceAll('--   $line', '');
        expect(gone, isNot(plain), reason: 'the mutation must apply');
        expect(_rollbackViolations(gone, rows), isNotEmpty, reason: 'deleted: $line');
      }
      final value = plain.replaceAll("SET default_reps = '8-10 each' WHERE", "SET default_reps = '30-60 sec' WHERE");
      expect(value, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(value, rows), isNotEmpty, reason: 'restore value changed');
      final owns = plain.replaceAll('no row is added or removed (this batch owns neither)', 'rows are removed');
      expect(owns, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(owns, rows), isNotEmpty, reason: 'the Intent line says it owns rows');
      final count = plain.replaceAll('(7 carry new values)', '(6 carry new values)');
      expect(count, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(count, rows), isNotEmpty, reason: 'changed-row count');
      expect(_rollbackViolations('$plain\n--   UPDATE exercise_library SET is_active = true WHERE id = \'x\';', rows), isNotEmpty,
          reason: 'stray reactivation');
    });

    test('the generator refuses (library v33): a missing record, a text 191 never seeded, and a library row that is not at after', () async {
      await _withGeneratorSandbox('191', (root, gen, genText) async {
        final recFile = File('${root.path}/scripts/data/library_v33_default_reps.json');
        final recText = recFile.readAsStringSync();
        final ok = await _runSandbox(root, 'seed generator with the unmodified v33 record');
        expect(ok.exitCode, 0, reason: '${ok.stdout}${ok.stderr}');
        expect(_rollbackViolations(_sandboxOut(root).readAsStringSync(), _rows()), isEmpty);
        _sandboxOut(root).deleteSync();
        recFile.deleteSync();
        await _refused(root, 'no record', ['kept-row record not found']);
        recFile.writeAsStringSync(recText.replaceFirst('"8-10 each"', '"8-12 each"'));
        await _refused(root, 'a wrong before', ['E055', 'previous seed migration (191)']);
        recFile.writeAsStringSync(recText.replaceFirst('"after": "20-30"', '"after": "20-40"'));
        await _refused(root, 'a library row that is not at after', ['E067', 'default_reps', 'differs']);
      });
    });

    // OI-523 (seed v28): the restore is what 176 seeded, and the applied file 183 differs from 176 on exactly the G3470 tuple.
    // Library v30: the restores are what 183 seeded, and the applied file 191 differs from 183 on the two retagged tuples and
    // the two inserted ones only.
    test('library v30: the restores are the values migration 183 seeded, and the applied file 191 differs from 183 on exactly E027 and E120 plus two inserts', () {
      final plain = File('supabase/migrations/191_reseed_exercise_library.sql').readAsStringSync();
      final m183 = File('supabase/migrations/183_reseed_exercise_library.sql').readAsStringSync();
      final a = _tuplesById(m183);
      final b = _tuplesById(plain);
      for (final (id, column) in [('E027', 'equipment_needed'), ('E027', 'coaching_cues'), ('E120', 'equipment_needed')]) {
        expect(a[_cloudId(id)], contains(_sqlArray(retaggedBeforeV30[id]![column]! as List)), reason: '$id $column: before is what 183 seeded');
        expect(b[_cloudId(id)], isNot(contains(_sqlArray(retaggedBeforeV30[id]![column]! as List))), reason: '$id $column changed');
      }
      expect(b.keys.toSet().difference(a.keys.toSet()), {for (final i in _v30NewIds) _cloudId(i)});
      expect(a.keys.toSet().difference(b.keys.toSet()), isEmpty, reason: 'no row dropped');
      // `created_at` is `now()` text in both files, so the tuple lines compare as they stand.
      final differ = [for (final k in a.keys) if (a[k] != b[k]) k]..sort();
      expect(differ, ([_cloudId('E027'), _cloudId('E120')]..sort()));
    });

    test('MUTATION (library v30): each deleted restore, a changed restore value, a dropped deactivation, a wrong count and a stray reactivation are each a violation', () {
      final plain = File('supabase/migrations/191_reseed_exercise_library.sql').readAsStringSync();
      expect(_batchLabel(plain), 'OI-443');
      expect(_rollbackViolations(plain, rows), isEmpty);
      for (final line in [..._v30RestoreLines(), _v30DeactivateLine()]) {
        final gone = plain.replaceAll('--   $line', '');
        expect(gone, isNot(plain), reason: 'the mutation must apply');
        expect(_rollbackViolations(gone, rows), isNotEmpty, reason: 'deleted: ${line.substring(0, 80)}');
      }
      final value = plain.replaceAll("SET equipment_needed = ARRAY['barbell']::text[] WHERE id = '${_cloudId('E120')}'",
          "SET equipment_needed = ARRAY['dumbbells']::text[] WHERE id = '${_cloudId('E120')}'");
      expect(value, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(value, rows), isNotEmpty, reason: 'restore value changed');
      final count = plain.replaceAll('(2 carry new values)', '(3 carry new values)');
      expect(count, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(count, rows), isNotEmpty, reason: 'rows counted per column');
      expect(_rollbackViolations('$plain\n--   UPDATE exercise_library SET is_active = true WHERE id = \'x\';', rows), isNotEmpty,
          reason: 'stray reactivation');
    });

    // The v30 generator guard: E027 changes TWO cloud columns, held by two records.
    test('the generator refuses (library v30): a missing record, a wrong before on either E027 column, two records naming one column, and a generator that reverts one column at a time', () async {
      await _withGeneratorSandbox('183', (root, gen, genText0) async {
        // Since library v33 the generator's BATCH is v33's: the sandbox is given the v30 BATCH back (restated above).
        final genText = genText0.replaceFirst(RegExp(r'const BATCH = \{[\s\S]*?\n\};\n'), _v30Batch);
        expect(genText, isNot(genText0), reason: 'the mutation must apply');
        gen.writeAsStringSync(genText);
        final equipment = File('${root.path}/scripts/data/library_v30_equipment.json');
        final cues = File('${root.path}/scripts/data/library_v30_t_bar_cues.json');
        final equipmentText = equipment.readAsStringSync();
        final cuesText = cues.readAsStringSync();
        Map<String, dynamic> decode(String t) => jsonDecode(t) as Map<String, dynamic>;
        String withBefore(String text, String id, List<String> before) {
          final rec = decode(text);
          return jsonEncode({...rec, 'rows': [
            for (final r in (rec['rows'] as List).cast<Map<String, dynamic>>()) r['id'] == id ? {...r, 'before': before} : r
          ]});
        }

        final ok = await _runSandbox(root, 'seed generator with the unmodified v30 records');
        expect(ok.exitCode, 0, reason: '${ok.stdout}${ok.stderr}');
        expect(_rollbackViolations(_sandboxOut(root).readAsStringSync(), _rows()), isEmpty);
        _sandboxOut(root).deleteSync();

        cues.deleteSync();
        await _refused(root, 'no cues record', ['kept-row record not found']);
        cues.writeAsStringSync(withBefore(cuesText, 'E027', ['Wide stance']));
        await _refused(root, 'a wrong cues before', ['E027', 'previous seed migration (183)']);
        cues.writeAsStringSync(cuesText);
        equipment.writeAsStringSync(withBefore(equipmentText, 'E027', ['cables']));
        await _refused(root, 'a wrong equipment before', ['E027', 'previous seed migration (183)']);
        equipment.writeAsStringSync(equipmentText);

        // Two records naming E027 equipment_needed.
        final doubled = decode(equipmentText);
        equipment.writeAsStringSync(jsonEncode({...doubled, 'rows': [...(doubled['rows'] as List), (doubled['rows'] as List).first]}));
        await _refused(root, 'one column named twice', ['two kept-row records name E027 equipment_needed']);
        equipment.writeAsStringSync(equipmentText);

        // MUTATION: revert only the first of a row's columns (the one-column rule this batch replaced).
        const all = 'for (const x of entries) reverted[x.rec.column] = x.e.before;';
        expect(genText, contains(all), reason: 'the mutation must apply');
        gen.writeAsStringSync(genText.replaceFirst(all, 'reverted[entries[0].rec.column] = entries[0].e.before;'));
        await _refused(root, 'a generator that reverts one column only', ['E027', 'previous seed migration (183)']);
        gen.writeAsStringSync(genText);
      });
    });

    test('OI-523: the restore is the name_aliases value migration 176 seeded, and the applied file 183 differs from 176 on exactly the G3470 tuple', () {
      final m176 = File('supabase/migrations/176_reseed_exercise_library.sql').readAsStringSync();
      final plain = File('supabase/migrations/183_reseed_exercise_library.sql').readAsStringSync();
      final byId = {for (final r in rows) r['id'] as String: r};
      final e = (_v28Record()['rows'] as List).cast<Map<String, dynamic>>().single;
      final id = e['id'] as String;
      expect(_v28Ids, [id]);
      expect(_tuplesById(m176)[_cloudId(id)], contains(_sqlArray(e['before'] as List)), reason: 'before is what 176 seeded');
      expect(_tuplesById(plain)[_cloudId(id)], isNot(contains('Reverse Lunge')), reason: 'the new tuple has no alias');
      expect(byId[id]!.containsKey('name_aliases'), isFalse, reason: 'after null is the library row: the key is absent');
      expect(e['after'], isNull);
      final a = _tuplesById(m176);
      final b = _tuplesById(plain);
      expect(b.keys.toSet(), a.keys.toSet(), reason: 'no row added or dropped');
      final differ = [for (final k in a.keys) if (a[k] != b[k]) k]..sort();
      expect(differ, [_cloudId(id)]);
    });

    test('MUTATION (OI-523): a deleted restore, a changed restore value, a wrong changed-row count and a stray is_active line are each a violation', () {
      final plain = File('supabase/migrations/183_reseed_exercise_library.sql').readAsStringSync();
      expect(_batchLabel(plain), 'OI-523');
      expect(_rollbackViolations(plain, rows), isEmpty);
      final restore = _v28RestoreLine();
      expect(restore, "UPDATE exercise_library SET name_aliases = ARRAY['Reverse Lunge']::text[] WHERE id = '${_cloudId('G3470')}';");
      final gone = plain.replaceAll('--   $restore', '');
      expect(gone, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(gone, rows), isNotEmpty, reason: 'restore deleted');
      final value = plain.replaceAll("SET name_aliases = ARRAY['Reverse Lunge']::text[] WHERE", "SET name_aliases = ARRAY['Reverse Lunges']::text[] WHERE");
      expect(value, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(value, rows), isNotEmpty, reason: 'restore value changed');
      final count = plain.replaceAll('(1 carry new values)', '(2 carry new values)');
      expect(count, isNot(plain), reason: 'the mutation must apply');
      expect(_rollbackViolations(count, rows), isNotEmpty, reason: 'changed-row count');
      expect(_rollbackViolations('$plain\n--   UPDATE exercise_library SET is_active = true WHERE id = \'x\';', rows), isNotEmpty,
          reason: 'stray reactivation');
    });

    // The generator's guard for the v28 record: the sandbox holds migration 176 as the previous seed and the v28 record.
    test('the generator refuses (OI-523): a missing or drifted record, a wrong before, a library row that still carries the alias, and a generator that compares after null to undefined; the unmodified files generate the v28 shape', () async {
      await _withGeneratorSandbox('176', (root, gen, genText0) async {
        // The generator's BATCH is a later batch's: the sandbox is given the v28 BATCH back (restated above).
        final genText = genText0.replaceFirst(RegExp(r'const BATCH = \{[\s\S]*?\n\};\n'), _v28Batch);
        expect(genText, isNot(genText0), reason: 'the mutation must apply');
        expect(genText, contains("label: 'library v28, OI-523'"));
        gen.writeAsStringSync(genText);
        final recFile = File('${root.path}/scripts/data/library_v28_lunge_alias.json');
        final recText = recFile.readAsStringSync();
        final rec = _v28Record();
        final row = (rec['rows'] as List).cast<Map<String, dynamic>>().single;
        final libFile = File('${root.path}/assets/data/exercise_library.json');
        final libText = libFile.readAsStringSync();

        // MIRROR: the unmodified files generate, and write the v28 shape.
        final ok = await _runSandbox(root, 'seed generator with the unmodified v28 record');
        expect(ok.exitCode, 0, reason: '${ok.stdout}${ok.stderr}');
        expect(_batchLabel(_sandboxOut(root).readAsStringSync()), 'OI-523');
        expect(_rollbackViolations(_sandboxOut(root).readAsStringSync(), _rows()), isEmpty);
        _sandboxOut(root).deleteSync();

        recFile.deleteSync();
        await _refused(root, 'no kept-row record', ['kept-row record not found']);
        // `after` is the library value: a record that says the alias is still there.
        recFile.writeAsStringSync(jsonEncode({...rec, 'rows': [{...row, 'after': ['Reverse Lunge']}]}));
        await _refused(root, 'a record whose after differs', ['G3470', 'name_aliases', 'differs']);
        // `before` is what the rollback restores: an alias 176 never seeded.
        recFile.writeAsStringSync(jsonEncode({...rec, 'rows': [{...row, 'before': ['Backward Lunge']}]}));
        await _refused(root, 'a record whose before is not what 176 seeded', ['G3470', 'previous seed migration (176)']);
        recFile.writeAsStringSync(recText);

        // A library that still carries the alias (a stale asset): the record says it is gone.
        final lib = (jsonDecode(libText) as List).cast<Map<String, dynamic>>();
        libFile.writeAsStringSync(jsonEncode([
          for (final r in lib) r['id'] == 'G3470' ? (Map<String, dynamic>.from(r)..['name_aliases'] = ['Reverse Lunge']) : r
        ]));
        await _refused(root, 'the library row still carries the alias', ['G3470', 'name_aliases', 'differs']);
        libFile.writeAsStringSync(libText);

        // MUTATION (the OI-523 comparison fix): a generator that compares the key-absent row (undefined) with `after: null`
        // would refuse the unmodified files.
        const fixed = 'JSON.stringify(row[rec.column] ?? null)';
        expect(genText, contains(fixed), reason: 'the mutation must apply');
        gen.writeAsStringSync(genText.replaceFirst(fixed, 'JSON.stringify(row[rec.column])'));
        await _refused(root, 'a generator without the null fix', ['G3470', 'name_aliases', 'differs']);
        gen.writeAsStringSync(genText);
      });
    });

    // The generator's own guard: it must refuse (exit 2, nothing written) rather than seed one thing and roll back to another.
    // Unit 1B-F2 (seed v27): the sandbox holds migration 175 as the previous seed, the F2 movement_pattern record and the F2 BATCH.
    test('the generator refuses: a missing or drifted kept-row record, a wrong before, a record naming no row or a new row, a missing previous seed, a missing new row and a missing merges record; the unmodified files still generate the F2 shape, and an emitter without firstOrNull is caught', () async {
      await _withGeneratorSandbox('175', (root, gen, genText0) async {
        // Since OI-523 the generator's BATCH is v28's: the sandbox is given the F2 BATCH back (restated above) with 175 as the
        // previous seed, so every F2 refusal keeps its test.
        final genText = genText0.replaceFirst(RegExp(r'const BATCH = \{[\s\S]*?\n\};\n'), _f2Batch);
        expect(genText, isNot(genText0), reason: 'the mutation must apply');
        expect(genText, contains("batchTag: 'f2'"));
        gen.writeAsStringSync(genText);
        final mergesFile = File('${root.path}/scripts/data/library_s1b3_merges.json');
        final mergesText = mergesFile.readAsStringSync();
        final prevFile = File('${root.path}/supabase/migrations/175_reseed_exercise_library.sql');
        final prevText = prevFile.readAsStringSync();
        final recFile = File('${root.path}/scripts/data/library_f2_movement_pattern.json');
        final recText = recFile.readAsStringSync();
        final rec = _f2Record();
        final recRows = (rec['rows'] as List).cast<Map<String, dynamic>>();
        final e015 = recRows.firstWhere((e) => e['id'] == 'E015');
        final rest = recRows.where((e) => e['id'] != 'E015').toList();

        // The merges record missing: a hard stop (the importer skips; the generator cannot know what it owns).
        mergesFile.deleteSync();
        await _refused(root, 'no merges record', ['merges record not found']);
        mergesFile.writeAsStringSync(mergesText);

        recFile.deleteSync();
        await _refused(root, 'no kept-row record', ['kept-row record not found']);
        recFile.writeAsStringSync(jsonEncode({...rec, 'rows': [{...e015, 'after': ['vertical_push']}, ...rest]}));
        await _refused(root, 'a record whose after differs', ['E015', 'movement_pattern']);
        recFile.writeAsStringSync(jsonEncode({...rec, 'rows': [...recRows, {'id': 'E999', 'before': ['core'], 'after': ['core']}]}));
        await _refused(root, 'a record naming no library row', ['E999', 'not a library row']);
        // `before` is what the rollback restores: E015 restored to a pattern 175 never seeded.
        recFile.writeAsStringSync(jsonEncode({...rec, 'rows': [{...e015, 'before': ['horizontal_push']}, ...rest]}));
        await _refused(root, 'a record whose before is not what 175 seeded', ['E015', 'previous seed migration (175)']);
        recFile.writeAsStringSync(recText);

        // The previous seed migration missing: the guard has no input, so it stops instead of passing.
        prevFile.deleteSync();
        await _refused(root, 'no previous seed migration', ['previous seed migration 175']);
        prevFile.writeAsStringSync(prevText);

        // A record row that is one of the batch's new rows, and a new row the library lacks (F2 inserts none, so the
        // sandbox generator is told it does).
        expect(genText, contains('  newRowIds: [],'), reason: 'the mutation must apply');
        gen.writeAsStringSync(genText.replaceFirst('  newRowIds: [],', "  newRowIds: ['E015'],"));
        await _refused(root, 'a record naming a new row', ['E015', 'BATCH.newRowIds']);
        gen.writeAsStringSync(genText.replaceFirst('  newRowIds: [],', "  newRowIds: ['N99'],"));
        await _refused(root, 'a new row missing from the library', ['N99', 'newRowIds']);
        gen.writeAsStringSync(genText);

        // MIRROR: the unmodified files generate, and write the F2 shape.
        final ok = await _runSandbox(root, 'seed generator with the unmodified records');
        expect(ok.exitCode, 0, reason: '${ok.stdout}${ok.stderr}');
        expect(_batchLabel(_sandboxOut(root).readAsStringSync()), '1B-F2');
        expect(_rollbackViolations(_sandboxOut(root).readAsStringSync(), _rows()), isEmpty);
        _sandboxOut(root).deleteSync();

        // MUTATION (the Unit 1B-F2 emitter fix): a rollback that restores the TEXT column through the array path writes a
        // text[] literal, which Postgres silently assignment-casts to the text `{vertical_push}` (no error). The sandbox
        // generator loses its firstOrNull mapping.
        const fixed = 'const restoreValue = (column, v) => COLUMN_SQL[column](v);';
        expect(genText, contains(fixed), reason: 'the mutation must apply');
        gen.writeAsStringSync(genText.replaceFirst(
            fixed, 'const restoreValue = (column, v) => (Array.isArray(v) ? sqlTextArray(v) : sqlEscape(v));'));
        final arrays = await _runSandbox(root, 'seed generator whose restore emitter writes arrays');
        expect(arrays.exitCode, 0, reason: '${arrays.stdout}${arrays.stderr}');
        final arraySql = _sandboxOut(root).readAsStringSync();
        expect(arraySql, contains("SET movement_pattern = ARRAY['vertical_push']::text[]"));
        expect(_rollbackViolations(arraySql, _rows()), isNotEmpty, reason: 'an array literal restore into a TEXT column');
        _sandboxOut(root).deleteSync();
        gen.writeAsStringSync(genText);

        // MIRROR (the branch the F2 shape never takes): a batch that owns removals and twins gets its reactivation and twin
        // lines, with non-empty lists. The sandbox generator is told its batch is c2b (6 own removals, 4 twins).
        expect(genText, contains("batchTag: 'f2'"), reason: 'the mutation must apply');
        gen.writeAsStringSync(genText.replaceFirst("batchTag: 'f2'", "batchTag: 'c2b'"));
        final owns = await _runSandbox(root, 'seed generator told it owns the C2b removals');
        expect(owns.exitCode, 0, reason: '${owns.stdout}${owns.stderr}');
        final sql = _sandboxOut(root).readAsStringSync();
        expect(sql, contains('--   ${_rollbackLine()}'));
        expect(sql, contains('--   ${_twinRollbackLine()}'));
        expect(sql, isNot(contains('IN ()')));
        expect(sql, isNot(contains('this batch removes and adds no row')), reason: 'the header must not claim "no row" for a batch that owns some');
        expect(sql, isNot(contains('first-time')), reason: 'the c2b tag owns no merge, so no merged row is called first-time');
      });
    });

    // The merge branch (Library Batch S1b-3, migration 175) is taken only by a batch that owns a merge. Since Unit 1B-F2 the
    // generator's BATCH is F2's, so the sandbox generator is given the S1b-3 BATCH back (restated below) with 174 as the
    // previous seed, and the merge refusals and the E053 reactivation splice keep their tests.
    test('the merge branch (S1b-3 BATCH, previous seed 174): a merged id still shipped or listed by no kept row, and a previous-seed tuple of the wrong shape, are refused; a quoted cue is spliced verbatim; the unmodified files generate the S1b-3 shape', () async {
      await _withGeneratorSandbox('174', (root, gen, genText) async {
        final s1b3 = genText.replaceFirst(RegExp(r'const BATCH = \{[\s\S]*?\n\};\n'), _s1b3Batch);
        expect(s1b3, isNot(genText), reason: 'the mutation must apply');
        expect(s1b3, contains("batchTag: 's1b3'"));
        gen.writeAsStringSync(s1b3);
        final prevFile = File('${root.path}/supabase/migrations/174_reseed_exercise_library.sql');
        final prevText = prevFile.readAsStringSync();
        final libFile = File('${root.path}/assets/data/exercise_library.json');
        final libText = libFile.readAsStringSync();

        // A merged id back in the library (it would be upserted active, then retired: a row that ships dead).
        final lib = (jsonDecode(libText) as List).cast<Map<String, dynamic>>();
        libFile.writeAsStringSync(jsonEncode([...lib, {..._e053V23()}]));
        await _refused(root, 'E053 back in the library', ['E053', 'still in the library']);
        // No kept row lists the merged id.
        libFile.writeAsStringSync(jsonEncode([for (final r in lib) r['id'] == 'G1373' ? (Map<String, dynamic>.from(r)..remove('merged_ids')) : r]));
        await _refused(root, 'G1373 without merged_ids', ['E053', 'no kept row lists it']);
        libFile.writeAsStringSync(libText);

        // E053's tuple in 174 of the wrong shape: a 7th array (a row with aliases), one array dropped, a changed tail.
        final e053 = prevText.split('\n').singleWhere((l) => l.startsWith("('${_cloudId('E053')}'"));
        expect(e053, endsWith('NULL, now()),'), reason: 'E053 is mid-slice in 174: the tail check must strip the comma');
        for (final (bad, says) in [
          (e053.replaceFirst('NULL, now()),', "ARRAY['x']::text[], now()),"), 'holds 7 array literals'),
          (e053.replaceFirst("ARRAY['Calves']::text[], ", "'Calves', "), 'holds 5 array literals'),
          (e053.replaceFirst('NULL, now()),', "'x', now()),"), 'does not end with'),
        ]) {
          prevFile.writeAsStringSync(prevText.replaceFirst(e053, bad));
          await _refused(root, 'E053 tuple: $says', ['E053', says]);
        }
        // A cue holding an escaped quote and a bracket inside the string is spliced verbatim (quote-aware scan).
        final tricky = e053.replaceFirst("'full range'", "'don''t [stop] short'");
        expect(tricky, isNot(e053), reason: 'the mutation must apply');
        prevFile.writeAsStringSync(prevText.replaceFirst(e053, tricky));
        final quoted = await _runSandbox(root, 'E053 cue with a quote and a bracket');
        expect(quoted.exitCode, 0, reason: '${quoted.stdout}${quoted.stderr}');
        expect(_sandboxOut(root).readAsStringSync(), contains("'weight on balls of feet','don''t [stop] short']::text[], common_mistakes = "));
        _sandboxOut(root).deleteSync();
        prevFile.writeAsStringSync(prevText);

        // B-pass 1B-F2 finding 3: a rollback restores through the INSERT's own coercion. G1373's 174 tuple writes
        // name_aliases as NULL; a record whose before is [] passes the tuple guard (the INSERT writes [] as NULL too) and
        // must restore NULL, never ARRAY[]::text[] (an empty array is not "no alias" to getFormCues' readers).
        final recFile = File('${root.path}/scripts/data/library_s1b3_name_aliases.json');
        final recText = recFile.readAsStringSync();
        final rec = _s1b3Record();
        final recRow = (rec['rows'] as List).cast<Map<String, dynamic>>().single;
        recFile.writeAsStringSync(jsonEncode({...rec, 'rows': [{...recRow, 'before': <String>[]}]}));
        final empty = await _runSandbox(root, 'a name_aliases record whose before is []');
        expect(empty.exitCode, 0, reason: '${empty.stdout}${empty.stderr}');
        final emptySql = _sandboxOut(root).readAsStringSync();
        expect(emptySql, contains("--   UPDATE exercise_library SET name_aliases = NULL WHERE id = '${_cloudId('G1373')}';"));
        expect(emptySql, isNot(contains('SET name_aliases = ARRAY[]')));
        _sandboxOut(root).deleteSync();
        recFile.writeAsStringSync(recText);

        // MIRROR: the unmodified files generate, and write the S1b-3 shape.
        final ok = await _runSandbox(root, 'seed generator with the S1b-3 BATCH');
        expect(ok.exitCode, 0, reason: '${ok.stdout}${ok.stderr}');
        expect(_batchLabel(_sandboxOut(root).readAsStringSync()), 'S1b-3');
        expect(_rollbackViolations(_sandboxOut(root).readAsStringSync(), _rows()), isEmpty);
      });
    });

    test('MUTATION (C2a): a dropped deactivation, a deactivation before the upsert and a still-upserted removed row are each a violation', () {
      final first = _removedIds().first;
      final stmt = "UPDATE exercise_library SET is_active = false WHERE id = '${_cloudId(first)}';";
      expect(plain, contains(stmt));
      final dropped = plain.replaceFirst(stmt, '');
      expect(dropped, isNot(plain), reason: 'the mutation must apply');
      expect(_removalViolations(dropped), isNotEmpty, reason: 'dropped');
      final early = '$stmt\n${plain.replaceFirst(stmt, '')}';
      expect(_removalViolations(early), isNotEmpty, reason: 'before the upsert');
      final lines = plain.split('\n');
      final i = lines.indexWhere((l) => l.startsWith("('"));
      final upserted = [...lines]..insert(i, lines[i].replaceFirst(RegExp(r"^\('[0-9a-f-]{36}'"), "('${_cloudId(first)}'"));
      expect(_removalViolations(upserted.join('\n')), isNotEmpty, reason: 'still upserted');
    });

    test('MUTATION (C2a): a removed id that is back in the library makes the generator refuse (exit 2), not ship it dead', () async {
      final lib = (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
      final back = Map<String, dynamic>.from(lib.first)..['id'] = _removedIds().first;
      final tmp = Directory.systemTemp.createTempSync('c2a_readded');
      try {
        final f = File('${tmp.path}/lib.json')..writeAsStringSync(jsonEncode([...lib, back]));
        final r = await runSpawnAsync('node', [_generator, '999_readded_seed_exercise_library.sql', '--out', tmp.path],
            why: 'seed generator on a library with a removed id re-added', extraEnv: {'SEED_LIBRARY_JSON': f.path}, report: (_) {})
            .timeout(const Duration(seconds: 60));
        expect(r.exitCode, 2, reason: 'stderr: ${r.stderr}');
        expect(r.stderr.toString(), contains(_removedIds().first));
        expect(File('${tmp.path}/999_readded_seed_exercise_library.sql').existsSync(), isFalse);
        // MIRROR: the unmodified library still generates.
        final ok = await _generateAsync(['999_readded_seed_exercise_library.sql', '--out', tmp.path], 'unmodified library still generates');
        expect(ok.exitCode, 0, reason: 'stderr: ${ok.stderr}');
      } finally {
        tmp.deleteSync(recursive: true);
      }
    });

    test('the generator, the removals file and the Dart prune set name the same ids', () {
      final fromSql = RegExp(r"UPDATE exercise_library SET is_active = false WHERE id = '([0-9a-f-]{36})';")
          .allMatches(plain)
          .map((m) => m.group(1)!)
          .toSet();
      // Batch C2b: four removed rows share a name with a twin, so they take the twin's cues (the cue-copy form); the seven Batch A
      // retire statements use the same form and are not removals.
      final cueForm = RegExp(r"UPDATE exercise_library r SET is_active = false, coaching_cues = k.coaching_cues, common_mistakes = k.common_mistakes FROM exercise_library k WHERE r.id = '([0-9a-f-]{36})' AND")
          .allMatches(plain)
          .map((m) => m.group(1)!)
          .toSet();
      final retiredBatchA = {
        for (final r in (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List).cast<Map<String, dynamic>>())
          for (final i in (r['merged_ids'] as List? ?? const [])) _cloudId(i as String),
      };
      final fromFile = {for (final i in _removedIds()) _cloudId(i)};
      expect({...fromSql, ...cueForm.difference(retiredBatchA)}, fromFile);
      expect(cueForm.difference(retiredBatchA).length, 4, reason: 'E084 E111 E169 E179 share a name with their twin');
      expect(_removedIds().toSet(), kRetiredLibraryIdsNoTwin);
    });

    test('MUTATION: a --split file that loses one conflict clause is caught by the clause count', () {
      final broken = split.replaceFirst('name_aliases = EXCLUDED.name_aliases;', 'name_aliases = EXCLUDED.name_aliases');
      expect(broken, isNot(split), reason: 'the mutation must apply');
      expect('name_aliases = EXCLUDED.name_aliases;'.allMatches(broken).length, isNot(2));
    });
  });
}
