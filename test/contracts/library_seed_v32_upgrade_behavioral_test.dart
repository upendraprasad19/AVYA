// test/contracts/library_seed_v32_upgrade_behavioral_test.dart
//
// Seed v32 (docs/plans/2026-12-05-media-codex-v32.md): 9 rows (7 E, 2 N) gain their three media keys (the Codex animations the
// founder approved, 104 of 107); E282 Doorway Isometric Curl leaves the core list and, with E283 Table Curl, loses
// `variant_family` (no automatic pick reaches either); E254 Doorframe Curl takes E282's core-list place at every level and joins
// biceps_curl. A device at v31 holds the old rows in its Hive box; without the version bump it would keep them. Pattern:
// library_seed_v31_upgrade_behavioral_test.dart. A plain test(), not testWidgets (CLAUDE.md section 4.9).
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
import '../helpers/library_media_codex_v32.dart';
import '../helpers/library_texts_v33.dart';

List<Map<String, dynamic>> _bundled() =>
    (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();

List<Map<String, dynamic>> _v31Bundle() => [for (final r in _bundled()) beforeV32(r)];

Map<String, dynamic> _asJson(Object? row) => jsonDecode(jsonEncode(row)) as Map<String, dynamic>;

final _changed = {...mediaCodexRowIdsV32, ...pickEligibilityRowIdsV32};

Future<void> _seedV31(HiveService hive, {required int markedVersion}) async {
  for (final r in _v31Bundle()) {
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

  // sha256 of the shipped v31 asset (origin/main a9d72d8d2), from `git show ... > file` read as UTF-8 with Python's compact json.dumps (ensure_ascii off; a console pipe re-encodes non-ASCII and gives a wrong digest).
  test('the v32 bundle is the v31 bundle plus the media keys of 9 rows and the three pick-eligibility rows, and nothing else', () {
    expect(_bundled().length, 872);
    expect(sha256.convert(utf8.encode(jsonEncode(_v31Bundle().map(beforeV33).toList()))).toString(),
        'ae41898e83c3729f274d9b9a89f1c9e9b700943f6ad290ad179d22c593ca9a19');
    final byId = {for (final r in _bundled()) r['id'] as String: r};
    for (final id in mediaCodexRowIdsV32) {
      expect(byId[id]!['media_slug'], isA<String>(), reason: id);
      expect(byId[id]!['media_version'], 1, reason: id);
      expect(byId[id]!['media_source'], 'wardroom', reason: id);
    }
    expect(byId['E282']!['core_levels'], isEmpty);
    expect(byId['E282']!.containsKey('variant_family'), isFalse);
    expect(byId['E283']!.containsKey('variant_family'), isFalse);
    expect(byId['E254']!['core_levels'], ['beginner', 'intermediate', 'advanced']);
    expect(byId['E254']!['variant_family'], 'biceps_curl');
  });

  test('a v31 box ends at the current version (v33): the 12 rows are written as bundled, every other row is unchanged', () async {
    final hive = HiveService.instance;
    await _seedV31(hive, markedVersion: 31);
    for (final id in mediaCodexRowIdsV32) {
      expect(_asJson(hive.exerciseBox.get(id)).containsKey('media_slug'), isFalse, reason: 'precondition $id');
    }
    expect(_asJson(hive.exerciseBox.get('E282'))['variant_family'], 'biceps_curl', reason: 'precondition E282');
    final others = {
      for (final id in hive.exerciseBox.keys.where((k) => !_changed.contains(k)))
        id as String: jsonEncode(_asJson(hive.exerciseBox.get(id)))
    };

    await SeedService.instance.seedIfNeeded();

    final bundled = {for (final r in _bundled()) r['id'] as String: r};
    for (final id in _changed) {
      expect(jsonEncode(_asJson(hive.exerciseBox.get(id))), jsonEncode(bundled[id]), reason: '$id is written as bundled');
    }
    for (final e in others.entries) {
      expect(jsonEncode(_asJson(hive.exerciseBox.get(e.key))), e.value, reason: '${e.key} must be unchanged');
    }
    expect(hive.configBox.get('exercise_library_version') as int, 33);
  });

  test('MIRROR: a box already at the current version (v33) is not rewritten', () async {
    final hive = HiveService.instance;
    await _seedV31(hive, markedVersion: 33);
    await SeedService.instance.seedIfNeeded();
    for (final id in mediaCodexRowIdsV32) {
      expect(_asJson(hive.exerciseBox.get(id)).containsKey('media_slug'), isFalse, reason: id);
    }
    expect(_asJson(hive.exerciseBox.get('E282'))['variant_family'], 'biceps_curl');
  });
}
