// OI-538 Landing 4d-ii (diagnose 7b3e9d): the cloud's `exercise_library.exercise_type` is TEXT holding only the first
// element of the asset's list, so the server plateau scan's compound test reads `exercise_types` (text[]), which a
// backfill migration fills from the asset together with `breathing_cue` and `warmup_protocol` (read by 4e-iii).
// `scripts/seed_exercise_library.js` does not write these columns: a library change after the newest backfill reddens
// this guard until a new backfill is minted (intended).
//
// Pins:
// 1. the NEWEST backfill migration's embedded mapping equals the asset for every asset row (types verbatim, the cue
//    text, an empty warmup as NULL), keyed by the seed's uuid v5 ids;
// 2. its file name is not one the seed tests' newest-seed finder matches;
// 3. the server scan selects `exercise_types` from the library, never `exercise_type`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

const _seedNamespace = '5a1f0b0c-9dad-11d1-80b4-00c04fd430c8'; // scripts/seed_exercise_library.js NAMESPACE
final _backfillName = RegExp(r'[/\\](\d{3})[a-z]?_exercise_library_types_cues_backfill\.sql$');
final _seedFinder = RegExp(r'[/\\]\d+_\w*seed_exercise_library\.sql$'); // exercise_library_cloud_seeded_test.dart
final _line = RegExp(
    r"^UPDATE public\.exercise_library SET exercise_types = ARRAY\[(.*)\]::text\[\], "
    r"breathing_cue = (NULL|'(?:[^']|'')*'), warmup_protocol = (NULL|'(?:[^']|'')*') "
    r"WHERE id = '([0-9a-f-]{36})'; -- (\S+)$");

String? _sqlText(String lit) => lit == 'NULL' ? null : lit.substring(1, lit.length - 1).replaceAll("''", "'");

List<String> _sqlArray(String inner) =>
    RegExp(r"'((?:[^']|'')*)'").allMatches(inner).map((m) => m.group(1)!.replaceAll("''", "'")).toList();

String? _textOrNull(Object? v) => v is String && v.trim().isNotEmpty ? v : null;

// The reviewed draft before 198 is applied; deleted in the commit that adds the migration file.
const _draft = 'test/sql/exercise_library_types_cues_backfill_draft.sql';

/// The newest applied backfill; before the first one is applied, the draft. Never both 198 and the draft.
File _newestBackfill() {
  final files = Directory('supabase/migrations')
      .listSync()
      .whereType<File>()
      .where((f) => _backfillName.hasMatch(f.path))
      .toList()
    ..sort((a, b) => int.parse(_backfillName.firstMatch(a.path)!.group(1)!)
        .compareTo(int.parse(_backfillName.firstMatch(b.path)!.group(1)!)));
  final draft = File(_draft);
  if (files.isEmpty) {
    expect(draft.existsSync(), isTrue, reason: 'no backfill migration and no draft $_draft');
    return draft;
  }
  expect(draft.existsSync(), isFalse, reason: 'the draft must be deleted when the migration is added');
  return files.last;
}

void main() {
  test('the newest types/cues backfill equals the asset for every asset row', () {
    final file = _newestBackfill();
    final asset = (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List)
        .cast<Map<String, dynamic>>();
    const uuid = Uuid();

    final got = <String, (List<String>, String?, String?, String)>{};
    var updateLines = 0;
    for (final l in file.readAsLinesSync()) {
      if (!l.startsWith('UPDATE public.exercise_library')) continue;
      updateLines++;
      final m = _line.firstMatch(l);
      expect(m, isNotNull, reason: 'an UPDATE line the guard cannot read: $l');
      expect(got.containsKey(m!.group(4)), isFalse, reason: 'id ${m.group(4)} updated twice');
      got[m.group(4)!] = (_sqlArray(m.group(1)!), _sqlText(m.group(2)!), _sqlText(m.group(3)!), m.group(5)!);
    }
    expect(updateLines, asset.length, reason: 'one UPDATE per asset row');

    for (final row in asset) {
      final id = uuid.v5(_seedNamespace, 'exercise_library|${row['id']}');
      final g = got[id];
      expect(g, isNotNull, reason: '${row['id']} ${row['name']}: no UPDATE for its id $id');
      expect(g!.$4, row['id'], reason: 'the trailing comment names another asset id');
      expect(g.$1, (row['exercise_type'] as List).cast<String>(), reason: '${row['id']}: exercise_types');
      expect(g.$2, _textOrNull(row['breathing_cue']), reason: '${row['id']}: breathing_cue');
      expect(g.$3, _textOrNull(row['warmup_protocol']), reason: '${row['id']}: warmup_protocol');
    }
  });

  test('the backfill is not a file the seed tests read as the newest seed', () {
    final file = _newestBackfill();
    expect(_seedFinder.hasMatch(file.path), isFalse);
  });

  test('the server plateau scan reads exercise_types, never exercise_type', () {
    final src = File('supabase/functions/_shared/plateau_scan.ts').readAsStringSync();
    final code = src
        .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
        .split('\n')
        .where((l) => !RegExp(r'^\s*//').hasMatch(l))
        .join('\n');
    expect(code, contains('.from("exercise_library").select("id, name, name_aliases, exercise_types")'));
    expect(RegExp(r'\bexercise_type\b').hasMatch(code), isFalse,
        reason: 'the cloud exercise_type holds only the first type; the compound test needs the whole list');
    expect(code, contains('fieldContains(row.exercise_types, "compound")'));
  });
}
