// Scale phase 2b: who marks rows as unsent, who takes the mark away, and which restores ask first (SoT concept
// `unsent_pushes`; Gate 9 requires this file by name). SOURCE SCAN, presence only; the behaviour is
// test/sync/delayed_push_sync_test.dart.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _code(String path) => File(path)
    .readAsStringSync()
    .split('\n')
    .map((l) => l.contains('//') ? l.substring(0, l.indexOf('//')) : l)
    .join('\n');

Map<String, int> _uses(String what) => {
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') && what.allMatches(_code(f.path)).isNotEmpty)
          f.path.replaceAll('\\', '/').split('/').last: what.allMatches(_code(f.path)).length,
    };

void main() {
  test('one writer, one remover', () {
    expect(_uses('UnsentPushes.note('), {'sync_service.dart': 1});
    expect(_uses('UnsentPushes.confirm('), {'sync_service.dart': 1});
  });

  test('every restore that replaces a local row asks, and marks before it fetches', () {
    expect(_uses('UnsentPushes.protects('), {'sync_workout.dart': 2, 'sync_nutrition.dart': 1});
    expect(_uses('mark ?? UnsentPushes.fetchMark()'), {'sync_workout.dart': 2, 'sync_nutrition.dart': 1});
    final sync = _code('lib/core/services/sync_service.dart');
    expect('mark: unsentMark'.allMatches(sync), hasLength(3));
    expect(sync.indexOf('final unsentMark = UnsentPushes.fetchMark();'),
        lessThan(sync.indexOf(".callFunction('restore-user-snapshot'")));
  });

  test('where a user signs out, the question comes first', () {
    for (final p in ['screens/settings_screen.dart', 'screens/profile/perform_sign_out.dart']) {
      final code = _code('lib/features/profile/$p');
      final ask = code.indexOf('if (!await confirmUnsentBeforeSignOut(context)) return;');
      expect(ask, greaterThan(0), reason: p);
      expect(ask, lessThan(code.indexOf('.signOut()')), reason: p);
    }
    expect(_uses('.flushForSignOut('), {'auth_provider.dart': 1, 'unsent_before_sign_out.dart': 1});
  });

  test('the rest of the wiring', () {
    expect(_uses('.flushBeforeCoachTurn('), {'ai_coach_provider.dart': 2});
    expect(_uses('SyncService.instance.flushPendingSyncs('), {'train_provider.dart': 1, 'onboarding_provider.dart': 1});
    expect(_uses('_checkAndRollover(spread: true)'), {'day_rollover_service.dart': 1});
    expect(_code('lib/features/profile/screens/delete_account_screen.dart'), contains('SyncService.instance.cancelDelayedPushes();'));
  });
}
