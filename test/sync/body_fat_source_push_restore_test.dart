// Where the body fat figure came from (`user_profile.body_fat_source`,
// migration 239) reaches the cloud through the profile push and comes back
// through the profile restore.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/tape_body_fat.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../helpers/hive_test_setup.dart' show kTestUserId;
import 'sync_domain_skip_harness.dart';

const _label = 'tape|17.0|2026-12-30';

Map<String, dynamic> _figure() => {
      'body_fat_percent': 17.0,
      'body_fat_assessed_at': '2026-12-30T04:00:00.000Z',
      kBodyFatSourceKey: _label,
    };

void main() {
  final h = SyncHarness();

  setUp(() async {
    await h.setUp();
    SyncService.pausedForSimulation = true;
    h.server.clear();
  });

  tearDown(() async {
    SyncService.pausedForSimulation = false;
    await h.tearDown();
  });

  Future<void> seed(Map<String, dynamic> extra) =>
      HiveService.instance.userBox.put('profile', <String, dynamic>{
        'full_name': 'T',
        'goal': 'build_muscle',
        'current_weight_kg': 75.0,
        ...extra,
      });

  Future<Map<String, dynamic>> pushedRow() async {
    h.server.clear();
    SyncService.pausedForSimulation = false;
    try {
      await SyncService.instance
          .pushUserProfileForSyncDomain()
          .timeout(const Duration(minutes: 2));
    } finally {
      SyncService.pausedForSimulation = true;
    }
    final rows = [
      for (final r in h.server.writesTo('user_profile')) ...r.rows,
    ];
    expect(rows, hasLength(1), reason: 'one user_profile upsert row');
    return rows.single;
  }

  Future<void> restore(Map<String, dynamic> cloud) async {
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    await SyncService.instance.restoreUserProfileForTest(kTestUserId,
        preFetched: [
          {'full_name': 'T', 'user_id': kTestUserId, ...cloud}
        ],
        preFetchedUsers: null);
  }

  Map<dynamic, dynamic> local() => UserRepository.instance.getProfile()!;

  test('the upsert row carries the source with the figure', () async {
    await seed(_figure());
    final row = await pushedRow();
    expect(row['body_fat_percent'], 17.0);
    expect(row['body_fat_source'], _label);
  });

  test('a profile without one sends no key (never NULL over a stored one)',
      () async {
    await seed({'body_fat_percent': 17.0});
    final row = await pushedRow();
    expect(row.containsKey('body_fat_source'), isFalse);
  });

  test('a restore brings figure and source, and the label reads', () async {
    await seed({});
    await restore(_figure());
    expect(bodyFatSourceOf(local())!.kind, BodyFatSourceKind.tape);
  });

  test('a cloud NULL keeps the local source', () async {
    await seed(_figure());
    await restore({'body_fat_percent': 17.0, 'body_fat_source': null});
    expect(local()[kBodyFatSourceKey], _label);
  });

  test('a newer number from the cloud with no source drops the label', () async {
    await seed(_figure());
    await restore({'body_fat_percent': 22.0, 'body_fat_source': null});
    expect(local()['body_fat_percent'], 22.0);
    expect(bodyFatSourceOf(local()), isNull);
  });
}
