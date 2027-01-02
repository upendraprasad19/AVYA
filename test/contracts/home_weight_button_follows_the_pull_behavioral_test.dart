// OI-784 (diagnose c9e4d1): weight logged on the phone, the web app opened the
// same day: the launch pull wrote it and Home's Weight button stayed grey until a
// reload. Real pull, the stub server, the real provider.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';

import '../helpers/hive_test_setup.dart';
import '../sync/sync_domain_skip_harness.dart';

void main() {
  final h = SyncHarness();
  setUp(h.setUp);
  tearDown(h.tearDown);

  test('the button turns green when the launch pull brings the weight, and grey when it goes', () async {
    final today = istDateStr(DateTime.now());
    final c = ProviderContainer(overrides: [authUserIdTokenProvider.overrideWithValue(kTestUserId)]);
    final seen = <bool>[];
    final sub = c.listen(todayWeightLoggedProvider, (_, now) => seen.add(now), fireImmediately: true);
    expect(seen, [false]);

    h.server.getResponders['weight_logs'] = (_) => [
          {'date': today, 'weight_kg': 74.5, 'created_at': DateTime.now().toUtc().toIso8601String()},
        ];
    await SyncService.instance.pullRecentCrossChannelLogsForUser(kTestUserId);
    await pumpEventQueue();
    expect(HiveService.instance.healthBox.get('weight_$today'), isNotNull);
    expect(seen, [false, true]);

    await HiveService.instance.healthBox.delete('weight_$today');
    await pumpEventQueue();
    expect(seen, [false, true, false]);
    sub.close();
    c.dispose();
    // The listener goes with the provider: a late write reaches nobody.
    await HiveService.instance.healthBox.put('weight_$today', {'weight_kg': 75});
    await pumpEventQueue();
    expect(seen, hasLength(3));
  });
}
