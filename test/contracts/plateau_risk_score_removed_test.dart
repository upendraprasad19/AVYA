// test/contracts/plateau_risk_score_removed_test.dart
//
// OI-606 (founder go 2026-12-19): coach_memory.plateau_risk_score is removed: the column, the third column of
// compute_coach_signals_for_user, the CoachMemory field on both sides and the two strips. Once the column is
// gone, ANY server code that sends the key fails its whole upsert (PostgREST rejects an unknown column), and the
// deploy order (compute-coach-signals first, then the drop) relies on no other code sending it. This test fails
// when a code line of an Edge Function (tests excluded) or of the app names the field again.
// Comment lines are skipped (history may name it); a code line is one that does not start with //, /*, * or ///.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _token = RegExp(r'plateau_risk_score|plateauRiskScore');

/// Every code line (comments skipped) in [files] that names the retired field, as `path:line`.
List<String> namedIn(Iterable<File> files) => [
      for (final f in files)
        for (final (i, line) in f.readAsLinesSync().indexed)
          if (!RegExp(r'^\s*(//|/\*|\*)').hasMatch(line) && _token.hasMatch(line)) '${f.path}:${i + 1}',
    ];

Iterable<File> _files(String dir, String ext, {bool Function(String)? skip}) => Directory(dir)
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith(ext) && !(skip?.call(f.path) ?? false));

void main() {
  test('no Edge Function code line names plateau_risk_score (tests excluded)', () {
    final hits = namedIn(_files('supabase/functions', '.ts',
        skip: (p) => p.endsWith('_test.ts') || p.contains('/testdata/') || p.contains('/__tests__/')));
    expect(hits, isEmpty, reason: 'a function that sends the key fails every coach_memory upsert once the column is gone');
  });

  test('no app code line names the retired field', () {
    expect(namedIn(_files('lib', '.dart')), isEmpty);
  });

  test('the scanner sees a code line and skips a comment line', () {
    final dir = Directory.systemTemp.createTempSync('plateau_scan');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/x.ts')
      ..writeAsStringSync('// plateau_risk_score in a comment\n * plateau_risk_score in a block\n'
          '  upsert({ plateau_risk_score: null });\n');
    expect(namedIn([f]), ['${f.path}:3']);
  });
}
