// test/contracts/custom_exercise_switch_reads_test.dart
//
// Source test, PRESENCE ONLY (root CLAUDE.md section 4.4 rule 21): the two
// custom-exercise switches are read only in the files the plan
// `docs/plans/custom-exercise-delete.md` names. It asserts on the SET OF FILES
// under `lib/` that read each getter (comments stripped first), not on counts.
// Files in the ALLOWED set may or may not read it; a file outside it fails; the
// REQUIRED files must read it.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _stripComments(String src) {
  final noBlock = src.replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '');
  return noBlock
      .split('\n')
      .map((l) {
        final i = l.indexOf('//');
        return i < 0 ? l : l.substring(0, i);
      })
      .join('\n');
}

Set<String> _readers(String symbol) {
  final out = <String>{};
  final re = RegExp(r'\b' + symbol + r'\b');
  for (final f in Directory('lib').listSync(recursive: true)) {
    if (f is! File || !f.path.endsWith('.dart')) continue;
    final rel = f.path.replaceAll('\\', '/');
    if (re.hasMatch(_stripComments(f.readAsStringSync()))) out.add(rel);
  }
  return out;
}

void main() {
  test('customExerciseDeleteEnabled is read only in the planned files', () {
    const allowed = {
      'lib/core/services/sync_flags.dart',
      'lib/core/services/workout_write_service.dart',
      'lib/core/services/sync/sync_community.dart',
      'lib/features/train/widgets/create_custom_exercise_sheet.dart',
    };
    const required = {
      'lib/core/services/sync_flags.dart',
      'lib/core/services/workout_write_service.dart',
      'lib/features/train/widgets/create_custom_exercise_sheet.dart',
    };
    final readers = _readers('customExerciseDeleteEnabled');
    expect(readers.difference(allowed), isEmpty,
        reason: 'a new reader of the delete switch needs the plan updated');
    expect(required.difference(readers), isEmpty,
        reason: 'a required reader lost its read');
  });

  test('customExerciseApprovedSyncEnabled is read only in the planned files',
      () {
    const allowed = {
      'lib/core/services/sync_flags.dart',
      'lib/core/services/workout_write_service.dart',
      'lib/core/services/sync/sync_community.dart',
    };
    const required = {'lib/core/services/sync_flags.dart'};
    final readers = _readers('customExerciseApprovedSyncEnabled');
    expect(readers.difference(allowed), isEmpty,
        reason: 'a new reader of the approved-sync switch needs the plan updated');
    expect(required.difference(readers), isEmpty,
        reason: 'the definition must exist');
  });
}
