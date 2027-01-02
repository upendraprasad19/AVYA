// Batch M1 (seed v16, docs/plans/2026-10-27-library-batch-m1-media-data.md, Task 2.4) - an install that already holds the
// v15 library must receive the media fields (`media_slug`, `media_version`, `media_source`) on exactly the rows the media
// table maps on its next launch, and must keep every other field and every row it already has. The OI-443 data step
// (seed v17, docs/plans/2026-11-01-library-old-rows-media.md) repeats that for an install at v16: the old rows of the
// founder's picks gain the keys. The file keeps its v16 name: the SoT registry cites it as the behavioural test path.
//
// Presence of the number 16 in seed_service.dart proves nothing about a box: this drives the REAL
// SeedService.seedIfNeeded against a box holding the 914 v15 library rows without the media keys, a custom exercise and a
// community exercise, both UUID-keyed.
// Mutation: put `_exerciseLibraryVersion` back to 15 and nothing is re-seeded, which reddens the first expectation.
//
// A plain test(), not testWidgets: real file I/O inside testWidgets hangs (CLAUDE.md section 4.9).
//
// ignore_for_file: deprecated_member_use

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/seed_service.dart';

import '../helpers/hive_test_setup.dart';

const _customId = '7b1f6c1e-6f43-4d52-9d0c-0c0a3f1f0a01';
const _communityId = '0d0e0f10-1112-4314-9516-171819202122';
const _mediaKeys = ['media_slug', 'media_version', 'media_source'];

/// `SeedService._exerciseLibraryVersion` (private): 33 since library v33 of 2026-12-26 (seven texts, OI-766; v32: 9 more Codex animations; E282 / E283 out of automatic picks, E254 on the core list); 31 was the 95 Codex animations of 2026-12-02 (30 was the two new rows and two retags of 2026-11-28, 29 was the three old-row animations of 2026-11-26, 28 was OI-523, 27 was Unit 1B-F2, 26 was Unit 1B-R, 25 was Unit 1B-F, 24 was Library Batch S1b-3, 23 was Library Batch S1b-2, 22 was Library Batch S1b-1, 21 was Library Batch S1a, 20 was Batch C2c, 19 Batch C2b, 18 Batch C2a, 17 the OI-443 data step). The mutation "put the
/// constant back to 17" reddens every test below that expects an upgrade or this number.
const _currentVersion = 33;

/// The rows the committed media table maps (G/N rows and, since v17, the old rows of the founder's picks).
int _tableRowCount() {
  final t = jsonDecode(File('scripts/data/library_media_v16.json').readAsStringSync()) as Map<String, dynamic>;
  return (t['rows'] as Map).length;
}

List<Map<String, dynamic>> _bundled() =>
    (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();

Map<String, dynamic> _withoutMedia(Map<String, dynamic> row) =>
    {for (final e in row.entries) if (!_mediaKeys.contains(e.key)) e.key: e.value};

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await setUpHiveForTests();
  });

  tearDown(() async {
    await tearDownHiveForTests(tempDir);
  });

  Future<void> markSeeded(int version) async {
    final hive = HiveService.instance;
    await hive.configBox.put('seeded', true);
    await hive.configBox.put('seeded_exercises', true);
    await hive.configBox.put('seeded_foods', true);
    await hive.configBox.put('exercise_library_version', version);
    // A version far above the food constant, so this never seeds foods into a box the test did not open.
    await hive.configBox.put('food_library_version', 9999);
    await hive.exerciseBox.put(_customId, {'id': _customId, 'name': 'My Own Curl', 'is_custom': true, 'equipment_needed': ['dumbbells']});
    await hive.exerciseBox.put(_communityId, {'id': _communityId, 'name': 'Shared Row', 'source': 'community', 'equipment_needed': ['cables']});
  }

  void expectSeededLikeBundled(List<Map<String, dynamic>> bundled) {
    final hive = HiveService.instance;
    final mapped = bundled.where((r) => r.containsKey('media_slug')).toList();
    expect(mapped, hasLength(_tableRowCount()), reason: 'the bundled library carries the media fields on exactly the rows the media table maps');
    for (final r in bundled) {
      final stored = Map<String, dynamic>.from(hive.exerciseBox.get(r['id']) as Map);
      expect(stored.containsKey('media_slug'), r.containsKey('media_slug'), reason: '${r['id']} media keys');
      expect(stored, equals(r), reason: '${r['id']} must equal the bundled row after the upgrade');
    }
    expect(Map<String, dynamic>.from(hive.exerciseBox.get(_customId) as Map)['name'], 'My Own Curl');
    expect(Map<String, dynamic>.from(hive.exerciseBox.get(_communityId) as Map)['name'], 'Shared Row');
    expect(hive.exerciseBox.length, bundled.length + 2);
    expect(hive.configBox.get('exercise_library_version') as int, _currentVersion);
  }

  test('a v15 box gets the media fields on exactly the mapped ids and the current version; every other field and row stays', () async {
    final bundled = _bundled();
    final hive = HiveService.instance;
    for (final r in bundled) {
      await hive.exerciseBox.put(r['id'], _withoutMedia(r)); // what a v15 install holds
    }
    await markSeeded(15);
    expect(hive.exerciseBox.values.where((v) => (v as Map).containsKey('media_slug')), isEmpty, reason: 'the precondition: no media keys yet');

    await SeedService.instance.seedIfNeeded();

    expectSeededLikeBundled(bundled);
    // E274 keeps the v15 relabel; the upgrade changed nothing but the three keys.
    // (Mid Back present, Upper Back gone: since seed v27 the row also carries the copied overlay label Rear Delts.)
    expect(Map<String, dynamic>.from(hive.exerciseBox.get('E274') as Map)['target_focus'], allOf(contains('Mid Back'), isNot(contains('Upper Back'))));
  });

  test('an install that skipped v15 (stored 13) also reaches the current version with the new rows and the media fields', () async {
    final bundled = _bundled();
    final hive = HiveService.instance;
    for (final r in bundled.where((r) => RegExp(r'^E\d').hasMatch(r['id'] as String))) {
      await hive.exerciseBox.put(r['id'], _withoutMedia(r));
    }
    await markSeeded(13);

    await SeedService.instance.seedIfNeeded();

    expectSeededLikeBundled(bundled);
  });

  test('a v16 box (617 G/N media rows, no old-row media) gains the keys on exactly the old rows the table maps; custom and community rows stay', () async {
    // OI-443 data step: what a device holds after Batch M1 is the bundled library with every E row WITHOUT media keys.
    final bundled = _bundled();
    final hive = HiveService.instance;
    final oldMapped = bundled.where((r) => RegExp(r'^E\d+$').hasMatch(r['id'] as String) && r.containsKey('media_slug')).toList();
    expect(oldMapped, isNotEmpty, reason: 'the bundled library carries media keys on old rows (the precondition of this release)');
    for (final r in bundled) {
      final isOld = RegExp(r'^E\d+$').hasMatch(r['id'] as String);
      await hive.exerciseBox.put(r['id'], isOld ? _withoutMedia(r) : r); // the v16 install
    }
    await markSeeded(16);
    expect(
      hive.exerciseBox.values.where((v) => (v as Map).containsKey('media_slug')).length,
      _tableRowCount() - oldMapped.length,
      reason: 'the precondition: only the G/N rows carry media keys on the v16 install',
    );

    await SeedService.instance.seedIfNeeded();

    expectSeededLikeBundled(bundled);
    for (final r in oldMapped) {
      expect((hive.exerciseBox.get(r['id']) as Map)['media_slug'], r['media_slug'], reason: '${r['id']} gains its animation');
    }
  });

  test('the current version is left alone (the fast path): a row edited in the box is not overwritten', () async {
    final bundled = _bundled();
    final hive = HiveService.instance;
    for (final r in bundled) {
      await hive.exerciseBox.put(r['id'], r);
    }
    await markSeeded(_currentVersion);
    final edited = Map<String, dynamic>.from(hive.exerciseBox.get('E001') as Map)..['name'] = 'Edited On Device';
    await hive.exerciseBox.put('E001', edited);

    await SeedService.instance.seedIfNeeded();

    expect((hive.exerciseBox.get('E001') as Map)['name'], 'Edited On Device');
    expect(hive.configBox.get('exercise_library_version') as int, _currentVersion);
  });
}
