import 'dart:async';

import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/legacy_goal_healer.dart' show LegacyGoalHealer;
import 'package:icanbefitter/core/utils/ist_date.dart';

import 'profile_write_service.dart';
import 'weigh_in_target_refresh.dart';

/// Writes a weigh-in into the profile: the raw weight as `current_weight_kg`, and on top of it the targets when the
/// 7-day mean has left the band (`weigh_in_target_refresh.dart`). ONE patch under the profile lock, for every weigh-in
/// that is the newest one: the app's own (`WeightLogNotifier.logWeight`) and the health import (OI-713).
///
/// [owner] is the account the weigh-in belongs to; nothing is written when it is no longer the open one.
/// [onlyWhile] is asked under the lock; false writes nothing.
/// [refreshTargets] false: the raw weight only. Any throw of the refresh leaves the raw weight too.
Future<({bool wrote, WeighInRefresh? refresh})> writeWeighInToProfile(
  double weightKg, {
  required String? owner,
  bool refreshTargets = true,
  bool Function()? onlyWhile,
}) async {
  final config = HiveService.instance.configBox;
  final killSwitch = config.get(LegacyGoalHealer.recomputeKillSwitch) == true;
  final bodyFatOff = config.get('disable_bodyfat_calc') == true;
  WeighInRefresh? refresh;
  final wrote = await ProfileWriteService.instance.patchProfileWith(
    (current) {
      final patch = <String, dynamic>{'current_weight_kg': weightKg};
      if (!refreshTargets || killSwitch) return patch;
      try {
        final health = HiveService.instance.healthBox;
        final now = DateTime.now();
        final kgs = recentWeighInKgs(
          [
            for (final k in health.keys)
              if (k is String && k.startsWith('weight_'))
                MapEntry<dynamic, dynamic>(k, health.get(k)),
          ],
          istDateStr(now),
        );
        final r = weighInTargetRefresh(
          Map<String, dynamic>.from(current),
          smoothedKg: smoothedWeightKg(kgs, weightKg),
          now: now,
          bodyFatCalcDisabled: bodyFatOff,
        );
        if (r.patch != null) patch.addAll(r.patch!);
        refresh = r;
      } catch (e, st) {
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'weigh_in_target_refresh'));
      }
      return patch;
    },
    stillOwner: () => HiveUserSession.currentOwnerFullId == owner && (onlyWhile?.call() ?? true),
  );
  return (wrote: wrote, refresh: refresh);
}
