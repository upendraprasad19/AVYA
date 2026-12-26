@Timeout(Duration(minutes: 2))
library;

// AS1c session changes sync (OI-718): SyncSkipDomain.sessionChanges. The push
// writes its index and is the only reader of it; the restore is the second
// writer (added sessions only).
// Plan: docs/plans/athlete-state-as1c-session-changes-sync.md (D2, D3).
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync/sync_skip_index.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/train/services/session_changes.dart';

import '../sync/sync_domain_skip_harness.dart';

const _id1 = '3f2b8c1e-0a4d-4e6f-9b7a-000000000001';
const _id2 = '3f2b8c1e-0a4d-4e6f-9b7a-000000000002';

Map<String, dynamic> _session(String id) => buildSession(
  id: id,
  startedAt: '2026-12-20T04:00:00.000Z',
  completedAt: '2026-12-20T05:00:00.000Z',
  readiness: null,
  planned: const [],
  readinessDrop: null,
  finals: const [],
);

void main() {
  final h = SyncHarness();
  setUp(h.setUp);
  tearDown(h.tearDown);

  Map<String, String> index() => SyncSkipIndex.readIndex(
    HiveService.instance.workoutBox,
    'sync_session_changes_payload_hash_index',
  );

  test(
    'a confirmed push is recorded by session id, the same pass reads it '
    'back to skip, and a session that left the device leaves the index',
    () async {
      final box = HiveService.instance.workoutBox;
      h.server.clear();
      await box.put(
        sessionChangesKey('2026-12-20'),
        withSession(withSession(null, _session(_id1)), _session(_id2)),
      );
      await SyncService.instance.pushSessionChangesForSyncDomain();
      expect(index().keys.toSet(), {_id1, _id2});

      h.server.clear();
      await SyncService.instance.pushSessionChangesForSyncDomain();
      expect(h.server.writesTo('user_session_changes'), isEmpty);

      await box.put(
        sessionChangesKey('2026-12-20'),
        withSession(null, _session(_id2)),
      );
      await SyncService.instance.pushSessionChangesForSyncDomain();
      expect(index().keys.toSet(), {_id2});
    },
  );

  test('the domain: keys, op type and box', () {
    const d = SyncSkipDomain.sessionChanges;
    expect(d.indexKey, 'sync_session_changes_payload_hash_index');
    expect(d.killSwitchKey, 'disable_session_changes_hash_skip');
    expect(d.opType, 'upsert_session_changes');
    expect(d.box, SyncSkipBox.workout);
  });
}
