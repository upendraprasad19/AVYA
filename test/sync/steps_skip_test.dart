@Timeout(Duration(minutes: 2))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync/sync_skip_index.dart';
import 'package:icanbefitter/core/services/sync_service.dart';

import '../helpers/hive_test_setup.dart';
import 'sync_domain_skip_harness.dart';

void main() {
  final h = SyncHarness();
  setUp(h.setUp);
  tearDown(h.tearDown);

  // OI-776: on the day of a new install the phone can have stored its part of
  // the day before the account's rows are back.
  test("a restore raises a day's smaller count and never lowers one", () async {
    final box = HiveService.instance.healthBox;
    Map<String, dynamic> cloud(String day, int steps) => {
          'id': day, 'user_id': kTestUserId, 'date': day, 'steps': steps,
          'source': 'health_connect', 'created_at': '${day}T10:00:00Z',
        };
    h.server.pagedTables['daily_steps'] = [
      cloud('2026-09-20', 5000), cloud('2026-09-21', 5000), cloud('2026-09-22', 5000),
    ];
    Future<void> local(String day, int steps) => box.put('step_$day',
        {'type': 'step_log', 'date': day, 'steps': steps, 'source': 'health_connect'});
    await local('2026-09-20', 120);
    await local('2026-09-21', 6000);
    await SyncService.instance.restoreStepsLogsForSyncDomain();
    expect([
      for (final d in ['20', '21', '22']) (box.get('step_2026-09-$d') as Map)['steps'],
    ], [5000, 6000, 5000]);
  });

  test('daily_steps: push/skip/edit/retry/kill-switch contract', () async {
    var steps = 5000;
    await HiveService.instance.healthBox
        .put('step_2026-09-20', {'type': 'step_log', 'date': '2026-09-20', 'steps': steps, 'source': 'health_connect'});
    await expectSkipContract(
      h: h,
      domain: SyncSkipDomain.steps,
      table: 'daily_steps',
      seed: () async {},
      runPass: () => SyncService.instance.pushStepsLogsForSyncDomain(),
      editOne: (gen) async {
        steps = 5000 + gen * 500;
        await HiveService.instance.healthBox.put('step_2026-09-20',
            {'type': 'step_log', 'date': '2026-09-20', 'steps': steps, 'source': 'health_connect'});
      },
      touchSentAtOnly: () async {
        // steps/source unchanged; only `synced_at` (excluded from the
        // fingerprint) differs between passes.
        await Future<void>.delayed(const Duration(milliseconds: 5));
      },
    );
  });
}
