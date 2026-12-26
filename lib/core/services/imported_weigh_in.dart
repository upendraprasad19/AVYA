import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:health/health.dart';
import 'package:icanbefitter/features/profile/services/weigh_in_profile_write.dart';
import 'package:icanbefitter/features/profile/services/weigh_in_target_refresh.dart' show WeighInRefresh, kWeighInWindowDays;

import '../utils/ist_date.dart';
import 'badge_service.dart';
import 'error_telemetry.dart';
import 'hive_service.dart';
import 'hive_user_session.dart';
import 'sync_service.dart';

/// A weight read from Health Connect / HealthKit, with the moment it was measured.
typedef ImportedWeight = ({double kg, DateTime measuredAt});

/// The newest weight among [points], under the moment it was measured; null without one.
ImportedWeight? newestWeightOf(Iterable<HealthDataPoint> points) {
  HealthDataPoint? newest;
  for (final p in points) {
    if (newest == null || p.dateTo.isAfter(newest.dateTo)) newest = p;
  }
  final value = newest?.value;
  return value is NumericHealthValue ? (kg: value.numericValue.toDouble(), measuredAt: newest!.dateTo) : null;
}

/// From when on a weight is read at [now]: an older one stands outside the mean the targets follow ([kWeighInWindowDays]).
DateTime weightReadFrom(DateTime now) => now.subtract(const Duration(days: kWeighInWindowDays - 1));

/// OI-713: the weigh-in the phone's health app holds. The health sync runs before this start's restore, and a phone that
/// lay in a drawer knows neither the weigh-ins nor the profile another phone wrote. A row stored now would go up over the
/// account's own one for that day, and the old profile over the new one. So a reading waits here until the user's own
/// logs are back ([SyncService.ownLogsBackForCurrentUser]). One that never gets its turn is read again at the next start.
class ImportedWeighIns {
  ImportedWeighIns._();
  static final ImportedWeighIns instance = ImportedWeighIns._();

  /// Called after a weigh-in was stored, with what it did to the targets (null: nothing, or the profile kept its weight).
  /// Set by the app widget.
  static void Function(WeighInRefresh? refresh)? onStored;

  ({String owner, ImportedWeight reading})? _waiting;
  bool _listening = false;

  static const String _source = 'health_connect';

  /// Never throws. Completes when the reading is stored, refused, or waiting.
  Future<void> take(ImportedWeight reading) async {
    final owner = HiveUserSession.currentOwnerFullId;
    if (owner == null) return;
    _waiting = (owner: owner, reading: reading);
    if (!_listening) {
      _listening = true;
      SyncService.instance.restoreCompletedTick.addListener(_onRestoreOver);
      SyncService.instance.restoreGaveUpTick.addListener(_onRestoreOver);
    }
    await _storeWaiting();
  }

  void _onRestoreOver() => unawaited(_storeWaiting());

  Future<void> _storeWaiting() async {
    final waiting = _waiting;
    if (waiting == null) return;
    try {
      if (HiveUserSession.currentOwnerFullId != waiting.owner) {
        // Somebody else is here by now: a weight is not kept for a later sign-in, whose own start reads it again.
        _waiting = null;
        return;
      }
      if (!SyncService.instance.ownLogsBackForCurrentUser) return;
      _waiting = null;
      await _store(waiting.reading, waiting.owner);
    } catch (e, st) {
      debugPrint('[ImportedWeighIns] $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'imported_weigh_in'));
    }
  }

  /// The reading becomes the weigh-in of the day it was MEASURED on, unless that day has one (an earlier reading of the
  /// same day is replaced: [newestWeightOf] never gives an older one later), and the profile's weight
  /// too when no later weigh-in exists. Until then the last reading of seven days was stored as today's weigh-in, every
  /// day again, and the profile never heard of it.
  Future<void> _store(ImportedWeight reading, String owner) async {
    final kg = reading.kg;
    if (!kg.isFinite || kg <= 0 || kg > 500) return;
    final now = nowWall();
    final day = istDateStr(reading.measuredAt);
    if (day.compareTo(istDateStr(now)) > 0) return;

    final profile = HiveService.instance.userBox.get('profile');
    if (profile is! Map || profile['current_weight_kg'] is! num) return;

    final box = HiveService.instance.healthBox;
    final key = 'weight_$day';
    final held = box.get(key);
    if (held != null && !(held is Map && held['source'] == _source && held['weight_kg'] != kg)) return;
    final row = {
      'type': 'weight_log',
      'date': day,
      'weight_kg': kg,
      'source': _source,
      'created_at': now.toUtc().toIso8601String(),
    };
    await box.put(key, row);

    WeighInRefresh? refresh;
    try {
      // Asked under the profile's lock: a weigh-in the user typed meanwhile has the last word.
      final result = await writeWeighInToProfile(kg,
          owner: owner,
          onlyWhile: () =>
              identical(box.get(key), row) &&
              !box.keys.any((k) => k is String && k.startsWith('weight_') && k.compareTo(key) > 0));
      refresh = result.refresh;
    } catch (_) {
      // Reported where it was thrown. The weigh-in goes too, unless another one took its place: with it the next start
      // would find the day done, and the profile would keep the old weight for good.
      if (identical(box.get(key), row)) {
        await (held == null ? box.delete(key) : box.put(key, held));
      }
      return;
    }
    BadgeService.instance.checkAll();
    unawaited(SyncService.instance.syncWeightNow());
    unawaited(SyncService.instance.pushSnapshot());
    onStored?.call(refresh);
  }
}
