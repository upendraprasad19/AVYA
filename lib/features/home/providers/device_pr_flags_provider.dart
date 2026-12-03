// Every device reader of a row's PR state reads the app's ONE PR rule
// (OI-538 Landing 4e-i-b2a-i, plan docs/plans/2026-12-01-coach-parity-l4.md
// "4e-i-b2a-i", v4 + v5 + v5.1): the receipt's PR lines, the Train rows and
// the exercise preview sheet. The rule is `prFlagDetailsOf`, the same walk the
// exercise-log push uses (`prFlagsOf`, 4e-i-b1), so the app, the cloud and the
// PR list agree.
//
// Freshness by construction: the provider records when it was built. A row
// written at or after that instant (`updated_at_ms`, stamped by every exlog
// writer), or a key the provider has not seen, reads the row's stored
// `is_pr`, which its writer set at write time, exactly as today. The rule
// takes over at the next PR-list invalidation, which every UI writer fires
// right after its write.
//
// Kill switch `configBox['disable_device_pr_rule']` (`SyncFlags.
// devicePrRuleEnabled`): every reader runs today's code.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_flags.dart';

import 'home_provider.dart' show allExercisePRsProvider;

/// The rule's answer for every exercise-log row on the device, or
/// [DevicePrFlags.unavailable] (every reader then shows the stored flag).
///
/// Identity equality on purpose (round 5, seat 9 F1): every rebuild notifies,
/// so no watcher keeps an object with an older [builtAtMs].
class DevicePrFlags {
  DevicePrFlags({
    required this.ruleOn,
    required this.builtAtMs,
    required Map<String, PrFlag> byKey,
  }) : byKey = Map.unmodifiable(byKey);

  /// The rule is off or could not be read: every reader runs today's code.
  static final DevicePrFlags unavailable =
      DevicePrFlags(ruleOn: false, builtAtMs: 0, byKey: const {});

  final bool ruleOn;

  /// `DateTime.now().millisecondsSinceEpoch` read before the box was read:
  /// the clock the exlog writers stamp `updated_at_ms` with.
  final int builtAtMs;

  /// Hive key -> the rule's answer, for every exlog row at build time.
  final Map<String, PrFlag> byKey;

  /// The rule's details for [key] when the rule decides that row (see
  /// [isPrOf]), else null.
  PrFlag? ruleFlagOf(String key, Map row) {
    if (!ruleOn) return null;
    final flag = byKey[key];
    if (flag == null) return null;
    final stamp = row['updated_at_ms'];
    if (stamp is num) {
      final writtenMs = stamp.toInt();
      // A row written at or after the build reads its stored flag.
      if (writtenMs >= builtAtMs) return null;
    }
    return flag;
  }

  /// Whether the row at [key] is a PR: the rule when it decides the row
  /// ([ruleFlagOf]), else the row's stored flag (today's read).
  bool isPrOf(String key, Map row) {
    final flag = ruleFlagOf(key, row);
    if (flag != null) return flag.isPr;
    return row['is_pr'] == true;
  }
}

class DevicePrFlagsNotifier extends Notifier<DevicePrFlags> {
  @override
  DevicePrFlags build() {
    final token = ref.watch(authUserIdTokenProvider);
    if (token == '<anon>') return DevicePrFlags.unavailable;
    try {
      // Watch before any read: a failed PR list registers the dependency, so
      // this rebuilds when the list recovers.
      ref.watch(allExercisePRsProvider);
      if (!SyncFlags.devicePrRuleEnabled) return DevicePrFlags.unavailable;
      if (HiveUserSession.isSessionWipeRunning) {
        return DevicePrFlags.unavailable;
      }
      final builtAtMs = DateTime.now().millisecondsSinceEpoch;
      final rows = WorkoutReadService.keyedExlogRows(
              HiveService.instance.workoutBox)
          .toList();
      return DevicePrFlags(
        ruleOn: true,
        builtAtMs: builtAtMs,
        byKey: prFlagDetailsOf(rows),
      );
    } catch (_) {
      // A watched provider in error, a closed or guarded box: the readers
      // fall back to the stored flag, never to "no PR anywhere".
      return DevicePrFlags.unavailable;
    }
  }
}

final devicePrFlagsProvider =
    NotifierProvider<DevicePrFlagsNotifier, DevicePrFlags>(
        DevicePrFlagsNotifier.new);
