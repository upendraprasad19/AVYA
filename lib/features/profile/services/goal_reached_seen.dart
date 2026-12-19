// Weight photo timeline, slice 3b (docs/plans/weight-photo-goal-reached.md):
// the "target reached card was dismissed" mark.
import 'package:flutter/foundation.dart';
import 'package:icanbefitter/core/services/hive_service.dart';

/// What the user box says about the dismissed card.
sealed class GoalReachedSeenResult {
  const GoalReachedSeenResult();
}

/// No mark is stored.
class GoalReachedSeenNone extends GoalReachedSeenResult {
  const GoalReachedSeenNone();
}

/// The goal and target whose card was last dismissed.
class GoalReachedSeenMarker extends GoalReachedSeenResult {
  const GoalReachedSeenMarker(this.marker);
  final String marker;
}

/// The box could not be read, or holds another shape: the caller shows NO
/// card (a card the user already dismissed must not come back because of a
/// read failure).
class GoalReachedSeenUnreadable extends GoalReachedSeenResult {
  const GoalReachedSeenUnreadable();
}

/// The mark lives ONLY in the signed-in user's box (never the shared config
/// box, never the cloud): it is wiped with the box at sign-out and not
/// restored. One key, so it remembers the LAST dismissed goal and target.
class GoalReachedSeen {
  GoalReachedSeen._();

  static const String key = 'goal_reached_seen';

  /// How many times [read] reached for the box (test seam).
  @visibleForTesting
  static int debugReads = 0;

  /// Test seams: replace the box read / write.
  @visibleForTesting
  static Object? Function()? debugReadOverride;
  @visibleForTesting
  static Future<void> Function(String marker)? debugWriteOverride;

  @visibleForTesting
  static void debugResetForTests() {
    debugReads = 0;
    debugReadOverride = null;
    debugWriteOverride = null;
  }

  static GoalReachedSeenResult read() {
    debugReads++;
    try {
      final over = debugReadOverride;
      final raw =
          over != null ? over() : HiveService.instance.userBox.get(key);
      if (raw == null) return const GoalReachedSeenNone();
      if (raw is String) return GoalReachedSeenMarker(raw);
      return const GoalReachedSeenUnreadable();
    } catch (_) {
      return const GoalReachedSeenUnreadable();
    }
  }

  /// True when the mark was stored. The CALLER has checked the account in
  /// the same synchronous stretch (the box is resolved here, before any
  /// await).
  static Future<bool> write(String marker) async {
    try {
      final over = debugWriteOverride;
      final pending = over != null
          ? over(marker)
          : HiveService.instance.userBox.put(key, marker);
      await pending;
      return true;
    } catch (_) {
      return false;
    }
  }
}
