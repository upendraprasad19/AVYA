// test/contracts/library_seed_v33_upgrade_behavioral_test.dart
//
// Seed v33 (OI-766, docs/plans/seven-exercise-texts.md): seven rows had a `default_reps` that did not fit their `logging_type`. Six
// holds had one in reps or metres, and the digits were read as seconds (Dead Bug "8-10 each": 9 seconds); Mountain Climber, counted
// in reps, had "30 sec". A device at v32 keeps the old texts without the version bump. A plain test(), not testWidgets (CLAUDE.md 4.9).
@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/seed_service.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/session_budget.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/library_texts_v33.dart';

List<Map<String, dynamic>> _bundled() =>
    (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();

Map<String, dynamic> _asJson(Object? row) => jsonDecode(jsonEncode(row)) as Map<String, dynamic>;

Future<void> _seedV32(HiveService hive, {required int markedVersion}) async {
  for (final r in _bundled()) {
    await hive.exerciseBox.put(r['id'], beforeV33(r));
  }
  await hive.configBox.put('seeded', true);
  await hive.configBox.put('seeded_exercises', true);
  await hive.configBox.put('seeded_foods', true);
  await hive.configBox.put('exercise_library_version', markedVersion);
  await hive.configBox.put('food_library_version', 9999);
}

/// What a `default_reps` text says it counts, read from the text alone.
String _unitOf(String text) {
  final t = text.toLowerCase();
  if (RegExp(r'\breps?\b').hasMatch(t)) return 'reps';
  if (RegExp(r'\d\s*(s|secs?|seconds?|mins?|minutes?)\b').hasMatch(t)) return 'time';
  if (RegExp(r'\d\s*(m|km|met(er|re)s?)\b').hasMatch(t)) return 'distance';
  return 'reps';
}

const _unitOfType = {
  'timed': {'time'},
  'cardio': {'time', 'distance'},
  'distance': {'distance'},
  'weight_reps': {'reps'},
  'weighted_bodyweight': {'reps'},
  'bodyweight_reps': {'reps'},
};

void main() {
  late Directory tempDir;
  setUp(() async => tempDir = await setUpHiveForTests());
  tearDown(() async => tearDownHiveForTests(tempDir));

  test('every row of the library says its amount in what the row is counted in', () {
    final wrong = [
      for (final r in _bundled())
        if (!_unitOfType[r['logging_type']]!.contains(_unitOf(r['default_reps'] as String)))
          '${r['id']} ${r['name']}: ${r['logging_type']}, "${r['default_reps']}"'
    ];
    expect(wrong, isEmpty);
  });

  test('the check above finds exactly the seven rows in the library as it was', () {
    expect({
      for (final r in _bundled().map(beforeV33))
        if (!_unitOfType[r['logging_type']]!.contains(_unitOf(r['default_reps'] as String))) r['id']
    }, textsV33.keys.toSet());
  });

  test('a hold of these is as long as its text says', () {
    final byId = {for (final r in _bundled()) r['id']: r};
    final secs = {
      for (final id in textsV33.keys)
        if (id != 'E067') id: SessionBudget.timedItemSeconds({'default_reps': byId[id]!['default_reps']})
    };
    expect(secs, {'E055': 45, 'E083': 45, 'E085': 45, 'E135': 45, 'E136': 45, 'G1368': 25});
  });

  // sha256 of the v32 asset (git show of the branch's base, Python's compact json.dumps, ensure_ascii off).
  test('the v33 bundle is the v32 bundle with seven texts changed, and nothing else', () {
    expect(_bundled().length, 872);
    expect(sha256.convert(utf8.encode(jsonEncode([for (final r in _bundled()) beforeV33(r)]))).toString(),
        '9014ce3f54be8f6c6bd4d7ba134ed833f72a0690ea0ce309ccd4452c7b8bb4ac');
    final byId = {for (final r in _bundled()) r['id']: r};
    for (final e in textsV33.entries) {
      expect(byId[e.key]!['default_reps'], e.value.$2, reason: e.key);
    }
  });

  test('a v32 box ends at v33: the seven rows are written as bundled, every other row is unchanged', () async {
    final hive = HiveService.instance;
    await _seedV32(hive, markedVersion: 32);
    expect(_asJson(hive.exerciseBox.get('E055'))['default_reps'], '8-10 each', reason: 'precondition');
    await SeedService.instance.seedIfNeeded();
    for (final r in _bundled()) {
      expect(jsonEncode(_asJson(hive.exerciseBox.get(r['id']))), jsonEncode(r), reason: '${r['id']}');
    }
    expect(hive.configBox.get('exercise_library_version') as int, 33);
  });

  test('MIRROR: a box already at v33 is not rewritten', () async {
    final hive = HiveService.instance;
    await _seedV32(hive, markedVersion: 33);
    await SeedService.instance.seedIfNeeded();
    expect(_asJson(hive.exerciseBox.get('E055'))['default_reps'], '8-10 each');
  });
}
