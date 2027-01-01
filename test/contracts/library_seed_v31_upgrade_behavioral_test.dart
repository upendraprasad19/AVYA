// test/contracts/library_seed_v31_upgrade_behavioral_test.dart
//
// Seed v31 (docs/plans/2026-12-02-media-codex-95.md): 95 rows (76 E, 19 N) gain their three media keys, the Codex animations the
// founder reviewed on 2026-12-02. A device at v30 holds the rows without them in its Hive box; without the version bump it would
// never show the 95 animations. Pattern: library_seed_v29_upgrade_behavioral_test.dart. A plain test(), not testWidgets
// (CLAUDE.md section 4.9).
//
// ignore_for_file: deprecated_member_use
@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/seed_service.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/library_media_codex_v31.dart';
import '../helpers/library_media_codex_v32.dart';
import '../helpers/library_texts_v33.dart';

List<Map<String, dynamic>> _bundled() =>
    (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();

List<Map<String, dynamic>> _v30Bundle() => [for (final r in _bundled()) withoutMediaV31(r)];

// The v30 asset as shipped: also undo library v32 (digest only; the box is seeded from [_v30Bundle], so rows v32 did not touch stay
// byte-equal across the upgrade).
List<Map<String, dynamic>> _v30Digest() => [for (final r in _bundled()) withoutMediaV31(beforeV32(beforeV33(r)))];

Map<String, dynamic> _asJson(Object? row) => jsonDecode(jsonEncode(row)) as Map<String, dynamic>;

Future<void> _seedV30(HiveService hive, {required int markedVersion}) async {
  for (final r in _v30Bundle()) {
    await hive.exerciseBox.put(r['id'], r);
  }
  await hive.configBox.put('seeded', true);
  await hive.configBox.put('seeded_exercises', true);
  await hive.configBox.put('seeded_foods', true);
  await hive.configBox.put('exercise_library_version', markedVersion);
  await hive.configBox.put('food_library_version', 9999);
}

void main() {
  late Directory tempDir;
  setUp(() async => tempDir = await setUpHiveForTests());
  tearDown(() async => tearDownHiveForTests(tempDir));

  // sha256 of the shipped v30 asset (origin/main 70d9f4c7), computed from git with Python's compact json.dumps (ensure_ascii off).
  test('the v31 bundle is the v30 bundle plus the media keys of 95 rows, and nothing else', () {
    expect(_bundled().length, 872);
    expect(sha256.convert(utf8.encode(jsonEncode(_v30Digest()))).toString(),
        '524c445c70da7ef541e4f771e6ff9fa736e4e365b1d92f8e4f6e2441425ee502');
    final withMedia = [for (final r in _bundled()) if (mediaCodexRowIdsV31.contains(r['id'])) r];
    expect(withMedia.length, 95);
    for (final r in withMedia) {
      expect(r['media_slug'], isA<String>(), reason: '${r['id']}');
      expect(r['media_version'], 1);
      expect(r['media_source'], 'wardroom');
    }
  });

  test('a v30 box ends at the current version (v33): the 95 rows get their animation, every other row is unchanged', () async {
    final hive = HiveService.instance;
    await _seedV30(hive, markedVersion: 30);
    for (final id in mediaCodexRowIdsV31) {
      expect(_asJson(hive.exerciseBox.get(id)).containsKey('media_slug'), isFalse, reason: 'precondition $id');
    }
    final others = {
      for (final id in hive.exerciseBox.keys.where((k) => !mediaCodexRowIdsV31.contains(k)))
        id as String: jsonEncode(_asJson(hive.exerciseBox.get(id)))
    };

    await SeedService.instance.seedIfNeeded();

    final bundled = {for (final r in _bundled()) r['id'] as String: r};
    for (final id in mediaCodexRowIdsV31) {
      final row = _asJson(hive.exerciseBox.get(id));
      expect(row['media_slug'], bundled[id]!['media_slug'], reason: id);
      expect(row['media_version'], 1, reason: id);
      expect(row['media_source'], 'wardroom', reason: id);
    }
    for (final e in others.entries) {
      expect(jsonEncode(_asJson(hive.exerciseBox.get(e.key))), e.value, reason: '${e.key} must be unchanged');
    }
    expect(hive.configBox.get('exercise_library_version') as int, 33);
  });

  test('MIRROR: a box already at the current version (v33) is not rewritten', () async {
    final hive = HiveService.instance;
    await _seedV30(hive, markedVersion: 33);
    await SeedService.instance.seedIfNeeded();
    for (final id in mediaCodexRowIdsV31) {
      expect(_asJson(hive.exerciseBox.get(id)).containsKey('media_slug'), isFalse, reason: id);
    }
  });
}
