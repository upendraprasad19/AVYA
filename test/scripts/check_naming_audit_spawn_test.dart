// test/scripts/check_naming_audit_spawn_test.dart
//
// Gate 8 (scripts/check_naming_audit.dart) run as a process against a
// synthetic project root (B-pass F1, diagnose c4e9a1): its exit code is 1 for
// a hit outside an entry's allow_files and for a value that does not decode,
// 0 when the only hit is in allow_files. The mirror test
// (test/contracts/naming_audit_test.dart) runs the same scan function in
// process; this file pins the script's own wiring.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/spawn.dart';

String _registry(String entry) => '''
concepts:
  - concept: demo
    forbidden_legacy_patterns:
$entry
''';

Future<ProcessResult> _runGate(Directory root) => runSpawnAsync(
      'dart',
      ['${Directory.current.path}/scripts/check_naming_audit.dart'],
      why: 'Gate 8 on a synthetic root',
      workingDirectory: root.path,
      runInShell: true,
    ).timeout(const Duration(seconds: 90));

Directory _root(String entry, Map<String, String> libFiles) {
  final d = Directory.systemTemp.createTempSync('gate8_');
  Directory('${d.path}/docs').createSync();
  File('${d.path}/docs/sot_registry.yaml').writeAsStringSync(_registry(entry));
  for (final f in libFiles.entries) {
    File('${d.path}/${f.key}')
      ..createSync(recursive: true)
      ..writeAsStringSync(f.value);
  }
  return d;
}

void main() {
  const entry =
      r'      - { pattern: "legacyBox\\.delete\\(", allow_files: "lib/ok.dart", reason: "r" }';

  test('a hit only in allow_files passes; a hit outside it fails', () async {
    // lib/ok.dart is in the entry's allow_files; nutrition_screen.dart is in
    // the script's own path allow-list.
    final pass = _root(entry, {
      'lib/ok.dart': 'legacyBox.delete(k);',
      'lib/features/nutrition/screens/nutrition_screen.dart': 'legacyBox.delete(k);',
    });
    addTearDown(() => pass.deleteSync(recursive: true));
    final r1 = await _runGate(pass);
    expect(r1.exitCode, 0, reason: '${r1.stdout}${r1.stderr}');
    // The PASS line's counts (delta seat F1).
    expect('${r1.stdout}', contains('(1 patterns checked across 2 files)'));

    final fail = _root(entry, {
      'lib/ok.dart': 'legacyBox.delete(k);',
      'lib/bad.dart': 'legacyBox.delete(k);',
    });
    addTearDown(() => fail.deleteSync(recursive: true));
    final r2 = await _runGate(fail);
    expect(r2.exitCode, 1, reason: '${r2.stdout}${r2.stderr}');
    expect('${r2.stderr}', contains('lib/bad.dart'));
    expect('${r2.stderr}', isNot(contains('lib/ok.dart')));
  });

  test('the report lists 20 hits, then "... and N more."', () async {
    final many = _root(entry, {
      for (var i = 0; i < 21; i++) 'lib/f$i.dart': 'legacyBox.delete(k);',
    });
    addTearDown(() => many.deleteSync(recursive: true));
    final r = await _runGate(many);
    expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
    expect('${r.stderr}', contains('FAIL — 21 forbidden-pattern violations'));
    expect(RegExp(r'— pattern: ').allMatches('${r.stderr}').length, 20);
    expect('${r.stderr}', contains('... and 1 more.'));
  });

  test('a value that does not decode fails the gate, naming the line', () async {
    final bad = _root(r'      - { pattern: "legacyBox\.delete", reason: "r" }',
        {'lib/a.dart': 'x'});
    addTearDown(() => bad.deleteSync(recursive: true));
    final r = await _runGate(bad);
    expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
    expect('${r.stderr}', contains('sot_registry.yaml:4'));
  });
}
