// OI-538 Landing 4e-iii: the app's ONE cue parser (exerciseCuesOf,
// lib/shared/widgets/exercise_plate/exercise_cues.dart: the FORM & CUES panel,
// the plate sheet and the logging viewer) and its server port
// (supabase/functions/_shared/exercise_cues.ts, used by the coach's getFormCues)
// give the same answers over ONE fixture
// (supabase/functions/_shared/testdata/exercise_cues_fixture.json, written by
// capture_exercise_cues_fixture.ts and also run by _shared/exercise_cues_test.ts).
// The rows go through jsonDecode, as a cloud row does on the device.
//
// Run: TZ=Asia/Kolkata flutter test test/contracts/server_exercise_cues_parity_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/widgets/exercise_plate/exercise_cues.dart';

void main() {
  final fixture = jsonDecode(File(
          'supabase/functions/_shared/testdata/exercise_cues_fixture.json')
      .readAsStringSync()) as Map<String, dynamic>;
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();

  test('the fixture holds every branch', () {
    expect(cases.length, greaterThanOrEqualTo(15));
    expect(cases.where((c) => c['row'] == null), isNotEmpty);
    expect(
        cases.where((c) =>
            ((c['expected'] as Map)['mistakes'] as List)
                .any((m) => (m as String).contains(';'))),
        isNotEmpty);
    expect(
        cases.where((c) =>
            (c['row'] as Map?)?['breathing_cue'] is String &&
            (c['expected'] as Map)['breathing'] == null),
        isNotEmpty);
  });

  for (final c in cases) {
    test('exerciseCuesOf: ${c['name']}', () {
      final row = c['row'] == null
          ? null
          : Map<String, dynamic>.from(c['row'] as Map);
      final e = c['expected'] as Map<String, dynamic>;
      final got = exerciseCuesOf(row);
      expect(got.cues, (e['cues'] as List).cast<String>());
      expect(got.mistakes, (e['mistakes'] as List).cast<String>());
      expect(got.breathing, e['breathing']);
      expect(got.warmup, e['warmup']);
      expect(got.isEmpty, c['empty'] as bool); // the port's isEmptyCues (B-pass A-F2)
    });
  }
}
