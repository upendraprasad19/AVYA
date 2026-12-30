/// The one writer of an assessed body fat figure (photo or tape).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';

/// Stores an AI body-fat assessment or an accepted tape estimate, with or
/// without the screen that asked for it. A photo answer has been counted by the
/// server by then (a free account's only one) and the server keeps only the
/// last, so a result dropped because the screen closed during the AI call would
/// be lost. Writes nothing when the signed-in account changed meanwhile, or when
/// the stored body fat is no longer what it was when the assessment started: a
/// value saved since then is the newer one. Both are checked under the profile
/// write lock.
Future<bool> saveBodyFatAssessment({
  required ProviderContainer container,
  required String? ownerAtStart,
  required String? Function() ownerNow,
  required Object? bodyFatAtStart,
  required Map<String, dynamic> updates,
}) async {
  double? number(Object? v) =>
      v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
  var superseded = false;
  final wrote =
      await container.read(userProfileProvider.notifier).updateProfileIf((current) {
    superseded =
        number(current['body_fat_percent']) != number(bodyFatAtStart);
    return superseded ? null : updates;
  }, stillOwner: () => ownerNow() == ownerAtStart);
  if (!wrote) {
    unawaited(ErrorTelemetry.logEvent(superseded
        ? 'body_fat_assessment_superseded'
        : 'body_fat_assessment_owner_changed'));
  }
  return wrote;
}
