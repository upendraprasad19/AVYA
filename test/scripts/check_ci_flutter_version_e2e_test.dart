@Timeout(Duration(minutes: 3))
library;

// test/scripts/check_ci_flutter_version_e2e_test.dart
//
// scripts/check_ci_flutter_version.dart over small throwaway trees: since 2026-12-24 it reads EVERY workflow file, because
// a second workflow that runs tests (mutants.yml) on another Flutter would give verdicts the suite does not share.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/spawn.dart';

String wf(String? pin, {String quote = "'"}) => 'jobs:\n  a:\n    steps:\n${pin == null ? '      - run: echo\n' : '''
      - uses: subosito/flutter-action@v2
        with:
          flutter-version: $quote$pin$quote
'''}';

({int exitCode, String text}) gate(Map<String, String> workflows, {String vercel = '3.41.4', String sdk = '^3.11.1'}) {
  final d = Directory.systemTemp.createTempSync('flutter_version_gate_');
  addTearDown(() => d.deleteSync(recursive: true));
  Directory('${d.path}/.github/workflows').createSync(recursive: true);
  Directory('${d.path}/scripts').createSync();
  workflows.forEach((n, t) => File('${d.path}/.github/workflows/$n').writeAsStringSync(t));
  File('${d.path}/scripts/vercel_build.sh').writeAsStringSync('FLUTTER_VERSION="$vercel"\n');
  File('${d.path}/pubspec.yaml').writeAsStringSync('environment:\n  sdk: $sdk\n');
  final r = runSpawn(dartBin(), [File('scripts/check_ci_flutter_version.dart').absolute.path],
      why: 'check_ci_flutter_version', workingDirectory: d.path);
  return (exitCode: r.exitCode, text: '${r.stdout}${r.stderr}');
}

void main() {
  test('one pin everywhere passes, and a workflow without Flutter has nothing to pin', () {
    final r = gate({'test.yml': wf('3.41.4'), 'b.yaml': wf('3.41.4'), 'c.yml': wf(null)});
    expect(r.exitCode, 0, reason: r.text);
  });

  final bad = <String, (Map<String, String>, String)>{
    'another version in a second workflow': ({'test.yml': wf('3.41.4'), 'z.yml': wf('3.38.0')}, 'DIFFERENT flutter-versions'),
    'another version in a .yaml file': ({'test.yml': wf('3.41.4'), 'z.yaml': wf('3.38.0')}, 'DIFFERENT flutter-versions'),
    'a pin in other quotes, which nothing would compare': ({'test.yml': wf('3.41.4'), 'z.yml': wf('3.38.0', quote: '"')}, 'z.yml: 1 Flutter set-up step(s)'),
    'a set-up without a version': ({'test.yml': wf('3.41.4'), 'z.yml': '- uses: subosito/flutter-action@v2\n'}, 'z.yml: 1 Flutter set-up step(s)'),
    'a pin that is only a comment': ({'test.yml': wf('3.41.4'), 'z.yml': "- uses: subosito/flutter-action@v2\n  # flutter-version: '3.41.4'\n"}, 'z.yml: 1 Flutter set-up step(s)'),
    'a floating version': ({'test.yml': wf('3.41.x')}, 'not an exact pin'),
    'no test.yml': ({'z.yml': wf('3.41.4')}, 'test.yml missing'),
  };
  bad.forEach((what, c) => test('fails on $what', () {
        final r = gate(c.$1);
        expect(r.exitCode, 1, reason: r.text);
        expect(r.text, contains(c.$2));
      }));

  test('fails when Vercel builds with another version', () {
    final r = gate({'test.yml': wf('3.41.4')}, vercel: '3.41.5');
    expect(r.exitCode, 1);
    expect(r.text, contains('toolchains must match'));
  });
}
