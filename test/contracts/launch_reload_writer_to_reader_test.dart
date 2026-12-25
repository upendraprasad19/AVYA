// PRESENCE only (scale phase 4a-2): who announces, starts and ends the one full reload of an app start, and who waits
// for it. Behaviour: test/sync/launch_reload_test.dart, launch_reload_sync_test.dart, test/auth/splash_launch_reload_test.dart.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _code(String path) => File(path).readAsStringSync().replaceAll('\r\n', '\n').replaceAll(RegExp(r'//[^\n]*'), '');

void main() {
  test('each call has its one place in lib/', () {
    final places = <String, List<String>>{};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final path = f.path.replaceAll(r'\', '/');
      for (final m in RegExp(r'launchReload\s*\.\s*(\w+)').allMatches(_code(f.path))) {
        places.putIfAbsent(m.group(1)!, () => []).add(path);
      }
    }
    const splash = 'lib/features/auth/screens/splash_screen.dart';
    const sync = 'lib/core/services/sync_service.dart';
    expect(places, {
      'expect': [splash],
      'withdraw': [splash],
      'running': [sync],
      'started': [sync],
      'end': [sync],
      'accountChanged': [sync],
      'knows': [sync],
      'settled': [sync],
    });
  });

  test('the end is said last, after the marker, the heals and the epoch', () {
    final src = _code('lib/core/services/sync_service.dart');
    final start = src.indexOf('Future<RestoreResult> restoreFromCloudForUser() async {');
    final body = src.substring(start, src.indexOf('\n  }\n', start));
    final order = [
      'going.result',
      'RestoreHealth.instance.begin(uid)',
      '_restoreFromCloudForUserCore()',
      '_settleRestoreMarker(uid, result, failures, ownLogFailures, session)',
      '_applySyncEpochAfterReload(uid)',
      '_noteRestoreEnded(uid, session,', // after the marks, OI-744
      'RestoreHealth.instance.end(',
      'launchReload.end(run,',
    ].map(body.indexOf).toList();
    expect(order, everyElement(greaterThan(0)));
    expect(order, [...order]..sort());
  });
}
