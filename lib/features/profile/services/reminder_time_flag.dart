// R1: the switch of the usual-training-time card. Plan
// docs/plans/athlete-state-r1-usual-start.md, D2.

import 'package:icanbefitter/core/services/hive_service.dart';

import 'proposals_flag.dart';

/// `configBox['enable_reminder_time']`, default OFF, also on a read error. It
/// goes on only once the server sends the early workout reminder (AS7): before
/// that no reminder reads the time. The debug-only dev panel is the only
/// writer; sign-out clears `configBox`.
class ReminderTimeFlag {
  ReminderTimeFlag._();

  static const String _key = 'enable_reminder_time';

  /// The stored switch alone, for the dev panel.
  static bool get stored {
    try {
      return HiveService.instance.configBox.get(_key) == true;
    } catch (_) {
      return false;
    }
  }

  static bool get enabled => stored && ProposalsFlag.enabled;

  static Future<void> debugSet(bool on) => on
      ? HiveService.instance.configBox.put(_key, true)
      : HiveService.instance.configBox.delete(_key);
}
