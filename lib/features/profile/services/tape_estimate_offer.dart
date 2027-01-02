/// After a measurements save: the tape estimate of body fat, offered, never
/// applied without a tap (it changes the calorie and protein targets).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/landing.dart';
import 'package:icanbefitter/core/copy/measurement_copy.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/age_years.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/tape_body_fat.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/profile_provider.dart';
import '../providers/profile_surface_invalidation.dart';
import 'body_fat_save.dart';

/// Oldest stored value of another site that may complete this save.
const int kTapeValueMaxAgeDays = 30;

/// The estimate for this save, or null when there is none to offer: the save
/// held no site the formula uses, or a needed value (this save's, else the
/// latest stored one of the last [kTapeValueMaxAgeDays] days), the height or the
/// sex is missing, or the date of birth does not make the user 18 or older.
double? tapeEstimateFor({
  required Map<dynamic, dynamic> profile,
  required Map<String, double> saved,
  required Map<String, ({double cm, String date})> latest,
  required DateTime now,
}) {
  final female = profile['gender'] == 'female';
  final usedASite = saved.containsKey('waist') ||
      saved.containsKey('neck') ||
      (female && saved.containsKey('hips'));
  if (!usedASite) return null;
  // The formula is for adults; no usable date of birth is not adult.
  final age = ageYearsOn(profile['date_of_birth'], now);
  if (age == null || age < 18) return null;
  final oldest =
      istDateStr(now.subtract(const Duration(days: kTapeValueMaxAgeDays)));
  double? of(String site) {
    final fresh = saved[site];
    if (fresh != null) return fresh;
    final stored = latest[site];
    if (stored == null || stored.date.compareTo(oldest) < 0) return null;
    return stored.cm;
  }

  return tapeBodyFatPercent(
    gender: profile['gender'],
    heightCm: (profile['height_cm'] as num?)?.toDouble(),
    waistCm: of('waist'),
    neckCm: of('neck'),
    hipsCm: of('hips'),
  );
}

/// [context] must outlive the measurements sheet (the navigator's). [latest] is
/// what was stored BEFORE this save.
Future<void> offerTapeEstimate({
  required BuildContext context,
  required ProviderContainer container,
  required Map<String, double> saved,
  required Map<String, ({double cm, String date})> latest,
  VoidCallback? onApplied,
}) async {
  final profile = UserRepository.instance.getProfile();
  if (profile == null || !context.mounted) return;
  final owner = HiveUserSession.currentOwnerFullId;
  final now = DateTime.now();
  final estimate =
      tapeEstimateFor(profile: profile, saved: saved, latest: latest, now: now);
  if (estimate == null) return;
  final current = (profile['body_fat_percent'] as num?)?.toDouble();
  final source = bodyFatSourceOf(profile);
  // Already stored from today's tape: nothing to ask.
  if (current?.roundToDouble() == estimate &&
      source?.kind == BodyFatSourceKind.tape &&
      source?.date == istDateStr(now)) {
    return;
  }
  final use = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text(MeasurementCopy.tapeTitle),
      content: Text(MeasurementCopy.tapeQuestion(estimate, current)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(false),
          child: const Text(MeasurementCopy.tapeNotNow),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(true),
          child: const Text(MeasurementCopy.tapeUse),
        ),
      ],
    ),
  );
  if (use != true) return;
  // UTC: the cloud column is a timestamptz, and the label's day is read from it.
  final assessedAt = now.toUtc();
  var wrote = false;
  void say(String message, {String? spot, WardMessageTone tone = WardMessageTone.plain}) {
    if (context.mounted && HiveUserSession.currentOwnerFullId == owner) {
      // Read now: the sheet may be gone when the action is tapped.
      final router = spot == null ? null : GoRouter.maybeOf(context);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(wardMessage(
        message,
        tone: tone,
        action: router == null
            ? null
            : SnackBarAction(
                label: 'OPEN', onPressed: () => openEditProfile(router, spot)),
      ));
    }
  }

  try {
    wrote = await saveBodyFatAssessment(
      container: container,
      ownerAtStart: owner,
      ownerNow: () => HiveUserSession.currentOwnerFullId,
      bodyFatAtStart: profile['body_fat_percent'],
      updates: {
        'body_fat_percent': estimate,
        'body_fat_assessed_at': assessedAt.toIso8601String(),
        kBodyFatSourceKey:
            bodyFatSourceLabel(BodyFatSourceKind.tape, estimate, assessedAt),
      },
    );
    if (!wrote) {
      say(MeasurementCopy.tapeNewerKept);
      return;
    }
    await container.read(userProfileProvider.notifier).recalculateTargets();
  } catch (e, st) {
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'tape_estimate_apply_failed'));
    say(MeasurementCopy.tapeFailed, spot: Spot.bodyFat, tone: WardMessageTone.bad);
  }
  // The figure may be stored although the recompute failed: the screens and the
  // open form must still take it.
  if (!wrote) return;
  invalidateProfileDerivedSurfaces(container.invalidate,
      source: 'tape_body_fat');
  unawaited(SyncService.instance.pushSnapshot());
  onApplied?.call();
}
