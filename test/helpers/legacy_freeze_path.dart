// OI-674: the streak freeze is decided by the server (`settle_streak_freezes`);
// a device on the default path spends, credits, grants, clamps and merges
// nothing on its own. The on-device bodies are still in the build behind the
// device switch `configBox['disable_server_freeze_settle']` (CLAUDE.md 4.6:
// the old path stays reachable until its removal OI).
//
// A test file that pins the OLD on-device behaviour registers
// `setUp(useLegacyFreezePath)` as the first statement of its `main()`. Nothing
// in such a test is loosened: it runs the same bodies it always ran, selected
// through the getter the device switch feeds
// (`SyncFlags.serverFreezeSettleEnabled`). The override is used instead of a
// configBox write because these files open Hive in their own, later setUps.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/streak_settle.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';

const String kLegacyFreezeSwitch = 'disable_server_freeze_settle';

/// Selects the old on-device freeze bodies for the current test.
void useLegacyFreezePath() {
  // ignore: invalid_use_of_visible_for_testing_member
  StreakSettle.instance.resetForTests();
  // ignore: invalid_use_of_visible_for_testing_member
  SyncFlags.serverFreezeSettleOverrideForTests = false;
  addTearDown(() {
    // ignore: invalid_use_of_visible_for_testing_member
    SyncFlags.serverFreezeSettleOverrideForTests = null;
    // ignore: invalid_use_of_visible_for_testing_member
    StreakSettle.instance.resetForTests();
  });
}

/// Engages the REAL device switch (the shared configBox must be open).
Future<void> engageDeviceFreezeSwitch() =>
    HiveService.instance.configBox.put(kLegacyFreezeSwitch, true);

/// Releases the real device switch.
Future<void> releaseDeviceFreezeSwitch() =>
    HiveService.instance.configBox.delete(kLegacyFreezeSwitch);
