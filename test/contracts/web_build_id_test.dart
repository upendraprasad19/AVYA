// The marker of a web build follows the content of the app and nothing else
// (docs/plans/web-update-bar.md). Runs the script's own lines.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/spawn.dart';

void main() {
  final script = File('scripts/vercel_build.sh').readAsStringSync();

  test('the id changes with the app, not with the rest', () {
    final lines =
        script.split('# build-id:start\n')[1].split('# build-id:end')[0];
    final dir = Directory.systemTemp.createTempSync('build_id_');
    addTearDown(() => dir.deleteSync(recursive: true));
    void write(String path, String text) => File('${dir.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    String id() {
      final run = runSpawn(
          'bash', ['-c', 'set -euo pipefail\n$lines\nprintf %s "\$WEB_BUILD_ID"'],
          why: 'the build id lines', workingDirectory: dir.path);
      expect(run.exitCode, 0, reason: '${run.stderr}');
      return run.stdout as String;
    }

    write('lib/b.dart', 'b');
    write('lib/a file.dart', 'a');
    write('web/index.html', 'w');
    write('assets/x.json', '{}');
    write('pubspec.yaml', 'p');
    write('pubspec.lock', 'l');
    write('scripts/vercel_build.sh', 's');
    final first = id();
    expect(first, matches(RegExp(r'^[0-9a-f]{16}$')));

    write('docs/plan.md', 'new');
    write('test/a_test.dart', 'new');
    write('supabase/functions/f.ts', 'new');
    // The same file, written again later.
    File('${dir.path}/lib/b.dart').deleteSync();
    write('lib/b.dart', 'b');
    expect(id(), first);

    final seen = {first};
    for (final path in [
      'lib/a file.dart',
      'web/index.html',
      'assets/x.json',
      'pubspec.yaml',
      'pubspec.lock',
      'scripts/vercel_build.sh',
    ]) {
      write(path, 'changed');
      expect(seen.add(id()), isTrue, reason: path);
    }
    File('${dir.path}/lib/b.dart').renameSync('${dir.path}/lib/c.dart');
    expect(seen.add(id()), isTrue, reason: 'a file with another name');
  }, skip: Platform.isLinux ? false : 'sha256sum, as on the build machine');

  test('the build compiles the id in and writes it beside the app', () {
    final made = script.indexOf('WEB_BUILD_ID="\$(');
    final build = script.indexOf('flutter build web');
    final passed = script.indexOf('--dart-define=WEB_BUILD_ID="\$WEB_BUILD_ID"');
    final written = script.indexOf('> build/web/build_id.json');
    expect([made, build, passed, written], everyElement(isNonNegative));
    expect(made < build && build < passed && passed < written, isTrue);
    expect(File('lib/core/services/web_update_fetch_web.dart').readAsStringSync(),
        contains("'/build_id.json'"));
  });

  test('every tab reports what opens on it, and the shell has the bar', () {
    final router =
        File('lib/core/router/app_router.dart').readAsStringSync();
    final tabs = 'StatefulShellBranch('.allMatches(router).length;
    expect(tabs, 5);
    expect('observers: [TabActivityObserver()]'.allMatches(router).length, tabs);
    expect(router, contains('const WebUpdateBar()'));
  });

  test('the coach marks an upload and a dictation as unsaved', () {
    expect(
        File('lib/features/ai_coach/screens/ai_coach/screen.dart')
            .readAsStringSync(),
        contains('isUnsaved: () => _isUploadingMedia || _composerListening'));
  });
}
