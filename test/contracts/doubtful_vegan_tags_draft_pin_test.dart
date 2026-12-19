// test/contracts/doubtful_vegan_tags_draft_pin_test.dart
//
// OI-701 (founder decision in chat 2026-12-18): eight library rows are tagged vegan whose usual recipe or
// label holds an animal product (Imarti, Thai Green / Red / Yellow Curry, Kimchi, Worcestershire Sauce,
// Ferrero Rocher, Winkies Fruit Cake). The app asset untags them at food library v13; the cloud change is a
// DRAFT (test/sql/doubtful_vegan_tags_draft.sql) until it is reviewed, never an unapplied file under
// supabase/migrations/. Its behaviour (each row guarded, an abort changes nothing, the rollback) is rehearsed
// in a local database by test/sql/doubtful_vegan_tags_local.sh; this file is the PRESENCE pin: the whole text
// of the draft (comment- and whitespace-insensitive, the id list replaced by a placeholder) and the link to
// the app asset: the ids are exactly the cloud ids of the eight asset rows (uuid v5 of
// 'food_database|<asset id>', the seed script's rule), and those rows are not vegan in the asset.
//
// Mutants (each reddens a test below): one id changed; a ninth id; the `AND is_vegan = true` guard or the
// row-count check dropped; a second column set; the lock timeout dropped; the rollback naming other ids.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

const _namespace = '5a1f0b0c-9dad-11d1-80b4-00c04fd430c8';
// Applied 2026-12-18 as migration 214 (copied byte for byte from the reviewed draft, which is deleted).
const _draft = 'supabase/migrations/214_doubtful_vegan_tags.sql';
const _assetIds = ['F0591', 'F0779', 'F0780', 'F0781', 'F1063', 'F1189', 'F1222', 'F1364'];
final _uuidRe = RegExp(r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}');

/// Lower-cased, comments stripped (whole-line AND trailing `-- ...`), whitespace collapsed.
String _normalise(String sql) {
  final lines = sql.split('\n').where((l) => !l.trimLeft().startsWith('--')).map(
        (l) => l.replaceFirst(RegExp(r'\s--.*$'), ''),
      );
  return lines.join('\n').replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
}

const _skeleton = "set local lock_timeout = '5s'; "
    r'do $do$ declare n integer; v_id uuid; v_ids uuid[] := array[<ids>]::uuid[]; begin '
    'foreach v_id in array v_ids loop update public.food_database set is_vegan = false '
    'where id = v_id and is_vegan = true; get diagnostics n = row_count; if n <> 1 then '
    "raise exception 'doubtful_vegan_tags: expected 1 vegan row for %, updated %', v_id, n; "
    r'end if; end loop; end $do$;';

List<String> _cloudIds() =>
    [for (final id in _assetIds) const Uuid().v5(_namespace, 'food_database|$id')];

void main() {
  final text = File(_draft).readAsStringSync();
  final n = _normalise(text);
  final a = n.indexOf('array[') + 6;
  final b = n.indexOf(']::uuid[]');

  test('the change is ONE applied migration: the draft is gone and no other file carries it', () {
    expect(File('test/sql/doubtful_vegan_tags_draft.sql').existsSync(), isFalse);
    final holders = [
      for (final f in Directory('supabase/migrations').listSync().whereType<File>())
        if (f.path.endsWith('.sql') &&
            !f.path.endsWith('all_migrations_combined.sql') &&
            f.readAsStringSync().contains('doubtful_vegan_tags'))
          f.path.split('/').last,
    ];
    expect(holders, ['214_doubtful_vegan_tags.sql']);
    final ledger = (jsonDecode(File('backups/applied_migrations.json').readAsStringSync()) as List)
        .cast<Map<String, dynamic>>()
        .where((e) => e['migration'] == '214')
        .toList();
    expect(ledger, hasLength(1));
    expect(ledger.single['slug'], 'doubtful_vegan_tags');
    // the applied file is the draft byte for byte, so it keeps the draft's header line
    expect(text.contains('-- DRAFT:'), isTrue);
  });

  test('the whole text equals the pinned skeleton (ids aside)', () {
    expect(a, greaterThan(6));
    expect(b, greaterThan(a));
    expect('${n.substring(0, a)}<ids>${n.substring(b)}', _skeleton);
  });

  test('the ids are exactly the cloud ids of the eight asset rows, in order', () {
    final seg = n.substring(a, b);
    final ids = _uuidRe.allMatches(seg).map((m) => m.group(0)!).toList();
    expect(ids, _cloudIds());
    expect(seg.replaceAll(_uuidRe, '').replaceAll(RegExp(r"[\s,']"), ''), isEmpty);
  });

  test('the inline rollback names the same eight ids and only sets is_vegan back', () {
    final lines = text.split('\n').where((l) => l.startsWith('-- UPDATE public.food_database SET is_vegan = true ')).toList();
    expect(lines.length, 1);
    final rb = lines.single;
    expect(rb.startsWith('-- UPDATE public.food_database SET is_vegan = true WHERE is_vegan = false AND id IN ('), isTrue);
    expect(_uuidRe.allMatches(rb).map((m) => m.group(0)!).toList(), _cloudIds());
  });

  test('the eight asset rows are vegetarian and not vegan, and the array names each by id', () {
    final rows = (jsonDecode(File('assets/data/food_database.json').readAsStringSync()) as List)
        .cast<Map<String, dynamic>>();
    final byId = {for (final r in rows) r['id']: r};
    for (final id in _assetIds) {
      expect(byId[id]!['is_vegan'], isFalse, reason: id);
      expect(byId[id]!['is_veg'], isTrue, reason: id);
      expect(text.contains('-- $id ${byId[id]!['name']}'), isTrue, reason: 'the id line names $id');
    }
  });

  test('the four header tags are present', () {
    for (final tag in ['-- Intent:', '-- Destructive?:', '-- Rollback strategy:', '-- Linked diagnose-doc:']) {
      expect(text.contains(tag), isTrue, reason: tag);
    }
  });
}
