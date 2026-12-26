@Timeout(Duration(minutes: 2))
library;

// OI-676. End-to-end coverage for scripts/check_snackbar_action_persist.dart
// against the REAL script process: the lib test proves the scan; this proves
// main() is wired to it and exits 1 (the Gate-44 class: a gate whose test
// never runs main()).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/spawn.dart';

late final String _gate;

ProcessResult _runGate(String cwd) => runSpawn(
      dartBin(),
      ['run', _gate],
      why: 'snackbar action persist gate against a fixture',
      workingDirectory: cwd,
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
      runInShell: true,
    );

const _bad = "Widget f() {\n"
    "  return SnackBar(\n"
    "    content: Text('x'),\n"
    "    action: SnackBarAction(label: 'UNDO', onPressed: () {}),\n"
    "  );\n"
    "}\n";
const _good = "Widget f() {\n"
    "  return SnackBar(\n"
    "    content: Text('x'),\n"
    "    persist: false,\n"
    "    action: SnackBarAction(label: 'UNDO', onPressed: () {}),\n"
    "  );\n"
    "}\n";

void main() {
  late Directory tmp;

  setUpAll(() {
    _gate = '${Directory.current.path}/scripts/check_snackbar_action_persist.dart';
    expect(File(_gate).existsSync(), isTrue,
        reason: 'the gate must exist where this test spawns it from');
  });

  setUp(() =>
      tmp = Directory.systemTemp.createTempSync('snackbar_persist_e2e_'));

  tearDown(() {
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } on FileSystemException {
      // deliberately ignored: cleanup must not mask the real failure
    }
  });

  void writeFixture(String body) {
    final dir = Directory('${tmp.path}/lib/features/x')
      ..createSync(recursive: true);
    File('${dir.path}/screen.dart').writeAsStringSync(body);
  }

  test('an action bar with no persist: false FAILS (exit 1) and names '
      'file:line', () {
    writeFixture(_bad);
    final r = _runGate(tmp.path);
    expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
    expect(r.stderr, contains('FAIL'));
    expect(r.stderr, contains('lib/features/x/screen.dart:2'));
  });

  test('the same bar with persist: false PASSES (exit 0)', () {
    writeFixture(_good);
    final r = _runGate(tmp.path);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(r.stdout, contains('OK'));
  });

  test('a tree with no SnackBar( at all FAILS: a scan that sees nothing is '
      'not scanning', () {
    writeFixture('void f() {}\n');
    final r = _runGate(tmp.path);
    expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
    expect(r.stderr, contains('scan is broken'));
  });
}
