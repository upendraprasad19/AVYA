// test/contracts/food_database_asset_cloud_parity_test.dart
//
// OI-700: the app reads its food list from the asset (assets/data/food_database.json, seeded into the device's
// food box) while the coach's suggestMeal reads the cloud table public.food_database. 13 asset foods were
// missing from the cloud for months (migration 213) and eight vegan tags differed (migration 214), because
// nothing compared the two lists. This test compares the asset with the cloud as last READ LIVE
// (backups/food_database_cloud_fingerprint.json):
//   * the asset's rows, as cloud ids (uuid v5 of 'food_database|<asset id>', the rule of migrations 202 / 210 /
//     212 / 213 / 214), equal the cloud's ids (count + sha256 of the sorted list);
//   * each row's is_veg / is_vegan equals the cloud's (sha256 of the sorted `id|is_veg|is_vegan` lines);
//   * the snapshot lists every migration file that names food_database, so a new one forces a fresh live read
//     in the same commit.
// When it fails: the asset gained, lost or re-tagged a row. Ship a reviewed migration that makes the cloud
// equal, apply it, then run the snapshot's `query` live and record the answer (never compute the snapshot from
// the asset: then the test compares the asset with itself).
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

const _namespace = '5a1f0b0c-9dad-11d1-80b4-00c04fd430c8';
const _snapshotPath = 'backups/food_database_cloud_fingerprint.json';

/// The asset's fingerprint in the snapshot's shape. Pure, so the tests below can feed it a changed asset.
Map<String, Object> assetFingerprint(List<Map<String, dynamic>> rows) {
  final ids = <String>[];
  final tagLines = <String>[];
  for (final r in rows) {
    final id = const Uuid().v5(_namespace, 'food_database|${r['id']}');
    ids.add(id);
    tagLines.add('$id|${r['is_veg'] == true}|${r['is_vegan'] == true}');
  }
  ids.sort();
  tagLines.sort();
  return {
    'n': rows.length,
    'vegan': rows.where((r) => r['is_vegan'] == true).length,
    'veg': rows.where((r) => r['is_veg'] == true).length,
    'ids_sha256': sha256.convert(utf8.encode(ids.join('\n'))).toString(),
    'tags_sha256': sha256.convert(utf8.encode(tagLines.join('\n'))).toString(),
  };
}

/// Every field of the snapshot the asset differs on (empty = equal).
List<String> differences(Map<String, Object> asset, Map<String, dynamic> cloud) => [
      for (final k in const ['n', 'vegan', 'veg', 'ids_sha256', 'tags_sha256'])
        if (asset[k] != cloud[k]) '$k: asset ${asset[k]} vs cloud ${cloud[k]}',
    ];

void main() {
  final rows = (jsonDecode(File('assets/data/food_database.json').readAsStringSync()) as List)
      .cast<Map<String, dynamic>>();
  final cloud = jsonDecode(File(_snapshotPath).readAsStringSync()) as Map<String, dynamic>;

  test('the app asset and the cloud food_database hold the same foods with the same veg / vegan tags', () {
    final diff = differences(assetFingerprint(rows), cloud);
    expect(diff, isEmpty,
        reason: 'The app asset and the cloud table (as read live ${cloud['read_at']}) differ: $diff. '
            'Make the cloud equal with a reviewed migration, apply it, then re-record $_snapshotPath '
            'from its `query` run live (OI-700).');
  });

  test('the snapshot is read after every migration that names food_database', () {
    // Compared by file NAME, not by number: three migrations are date-named (20260330_...), so a numeric
    // "newer than" would let one of them fail the test for good (review 7cef70579, F1).
    final recorded = (cloud['migrations_naming_food_database'] as List).cast<String>();
    final current = [
      for (final f in Directory('supabase/migrations').listSync().whereType<File>())
        if (f.path.endsWith('.sql') &&
            !f.path.endsWith('all_migrations_combined.sql') &&
            f.readAsStringSync().contains('food_database'))
          f.uri.pathSegments.last,
    ]..sort();
    expect(current, recorded,
        reason: 'The migrations naming food_database changed since the live read of ${cloud['read_at']} '
            '(recorded: $recorded). Re-record $_snapshotPath from its `query` run live after the apply '
            'and list the new file.');
  });

  test('the snapshot is a live read: it carries the query and every fingerprint field', () {
    expect(cloud['query'], contains('from public.food_database'));
    expect(cloud['read_at'], isA<String>());
    for (final k in const ['n', 'vegan', 'veg', 'ids_sha256', 'tags_sha256']) {
      expect(cloud[k], isNotNull, reason: k);
    }
  });

  group('the comparison catches each kind of drift (a changed copy of the asset)', () {
    List<Map<String, dynamic>> copy() => [for (final r in rows) Map<String, dynamic>.of(r)];

    test('a row added to the asset only', () {
      final c = copy()..add({...rows.first, 'id': 'F9999'});
      expect(differences(assetFingerprint(c), cloud), isNotEmpty);
    });

    test('a row removed from the asset only', () {
      final c = copy()..removeLast();
      expect(differences(assetFingerprint(c), cloud), isNotEmpty);
    });

    test('one row re-tagged vegan in the asset only', () {
      final c = copy();
      final i = c.indexWhere((r) => r['is_vegan'] != true);
      c[i]['is_vegan'] = true;
      expect(differences(assetFingerprint(c), cloud), isNotEmpty);
    });

    test('two tags swapped between rows (the counts stay equal)', () {
      final c = copy();
      final a = c.indexWhere((r) => r['is_vegan'] == true);
      final b = c.indexWhere((r) => r['is_vegan'] != true && r['is_veg'] == true);
      c[a]['is_vegan'] = false;
      c[b]['is_vegan'] = true;
      final d = differences(assetFingerprint(c), cloud);
      expect(d.single, startsWith('tags_sha256'));
    });

    test('one asset id renamed (the counts stay equal)', () {
      final c = copy();
      c[0]['id'] = 'F9998';
      final d = differences(assetFingerprint(c), cloud);
      expect(d, hasLength(2));
      expect(d.first, startsWith('ids_sha256'));
    });
  });
}
