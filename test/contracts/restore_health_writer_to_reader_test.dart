// 6d2f9b: who may write and who may read the health of the last full reload (SoT concept `restore_health`; Gate 9
// requires this file by name). SOURCE SCAN, so presence only: the behaviour is test/sync/restore_honest_result_test.dart
// and test/sync/restore_health_test.dart. Comments are stripped first.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _code(String path) => File(path)
    .readAsStringSync()
    .split('\n')
    .map((l) => l.contains('//') ? l.substring(0, l.indexOf('//')) : l)
    .join('\n');

List<String> _using(String needle) => [
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') && _code(f.path).contains(needle)) f.path.replaceAll('\\', '/'),
    ]..sort();

void main() {
  const sync = 'lib/core/services/sync_service.dart';

  test('only the full restore reports, once, and only an account change resets', () {
    for (final call in ['RestoreHealth.instance.begin(', 'RestoreHealth.instance.end(', 'RestoreHealth.instance.ownerChanged(']) {
      expect(_using(call), [sync], reason: call);
      expect(call.allMatches(_code(sync)), hasLength(1), reason: call);
    }
  });

  test('a full restore has ONE successful end, and both paths use it', () {
    final code = _code(sync);
    expect('RestoreResult.success()'.allMatches(code), hasLength(2), reason: 'the constructor and _finishRestore');
    expect('return _finishRestore('.allMatches(code), hasLength(2));
  });

  test('app.dart binds the retry and listens for the return to the app', () {
    final code = _code('lib/app.dart');
    expect(code, contains('RestoreHealth.instance.bind('));
    expect(code, contains('probe: SyncService.instance.probeBackendReachable'));
    expect(code, contains('restoreAndHeal: restoreAndHealForRetry'));
    expect(
        code.replaceAll(RegExp(r'\s+'), ' '),
        contains('busy: () => ref.read(activeWorkoutProvider).hasInProgressSession && '
            '!ref.read(activeWorkoutProvider.notifier).isPaused,'));
    expect(
        code,
        matches(RegExp(r'AppLifecycleListener\(onResume: \(\) \{\s*'
            r'unawaited\(RestoreHealth\.instance\.onResumed\(\)\);')));
    expect(code, contains('_resumeListener?.dispose()'));
  });

  test('the background restore heals whenever the restore reached its end', () {
    expect(_code('lib/features/auth/screens/restoring_screen.dart'),
        contains('if (result.reachedEnd) _healAfterRestoreInBackground();'));
  });

  test('Home shows the banner, above the streak warning', () {
    expect(_using('RestoreIssueBanner()'), ['lib/features/home/screens/home_screen.dart']);
    expect(_code('lib/features/home/screens/home_screen.dart'),
        matches(RegExp(r'const RestoreIssueBanner\(\),\s*WelcomeBackCard\([^\n]*\),\s*(?:const \w+\(\),\s*)*_buildStreakWarning\(ref\)')));
  });
}
