import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../repositories/progress_photo_repository.dart';
import '../services/photo_crop.dart';
import '../services/photo_crop_result.dart';

/// How one weekly photo check-in attempt ended (weight photo timeline, slice
/// 1; plan `docs/plans/weight-photo-checkin.md`, 3.3).
enum PhotoCheckInOutcome {
  /// The photo is uploaded and its row exists.
  added,

  /// The user backed out (the source sheet, the OS picker) or the host went
  /// away before anything was picked. Nothing to say.
  cancelled,

  /// This IST week's photo is already held (the client's slot check, or the
  /// server's refusal confirmed by a forced verify).
  weeklyUsed,

  /// The server refused while the account's paid state could not be settled
  /// (a payment still activating, or the verify still says paid).
  tryLater,

  /// The upload or the row insert failed.
  failed,
}

/// The calls [runPhotoCheckIn] makes. Every field is optional: a null one is
/// the real call. Tests hand in fakes to script the answers and to observe
/// each argument (the repository's own seams do not pass the weight on).
class PhotoCheckInDeps {
  const PhotoCheckInDeps({
    this.gate,
    this.ensureFreeSlotOpen,
    this.cleanupOrphans,
    this.pickSource,
    this.capture,
    this.paymentInFlight,
    this.verifyStillPro,
    this.refreshIndex,
    this.crop,
  });

  /// The server-verified verdict: true = no weekly limit, false = the free
  /// weekly photo, null = no verdict.
  final Future<bool?> Function()? gate;

  /// Throws [PhotoQuotaException] when this IST week's free photo is held.
  final Future<void> Function()? ensureFreeSlotOpen;
  final Future<void> Function()? cleanupOrphans;
  final Future<ImageSource?> Function(BuildContext context)? pickSource;
  final Future<String?> Function({
    required ImageSource source,
    required String bodyArea,
    double? weightKgAtTime,
    void Function()? onPickCancelled,
    PhotoCropper? crop,
  })? capture;
  final bool Function()? paymentInFlight;

  /// A FORCED server verify; a timeout counts as still paid.
  final Future<bool> Function()? verifyStillPro;
  final Future<void> Function()? refreshIndex;

  /// The crop after the pick; null = [cropProgressPhoto] (the 3:4 frame).
  final PhotoCropper? crop;
}

/// The `body_area` label of a photo added from the weight sheet (any pose:
/// the sheet asks no angle question, founder decision D5).
const String kPhotoCheckInBodyArea = 'checkin';

const Duration _verifyTimeout = Duration(seconds: 10);

/// One weekly photo check-in from the weight sheet: the same decisions, in
/// the same order, as the Photos screen's Add button.
///
///  1. the server-verified gate decides free or no-limit (rule 19);
///  2. a free user's weekly slot is checked BEFORE anything is picked;
///  3. Camera or Gallery;
///  4. the repository picks, uploads and inserts the row ([weightKg] is
///     stored with it), and records it in the local index.
///
/// [context] is used only up to the source sheet (step 3): the weight sheet
/// may be closed by SAVE while the upload runs. Never throws.
Future<PhotoCheckInOutcome> runPhotoCheckIn(
  BuildContext context, {
  double? weightKg,
  PhotoCheckInDeps deps = const PhotoCheckInDeps(),
}) async {
  final repo = ProgressPhotoRepository.instance;
  final refreshIndex = deps.refreshIndex ?? repo.refreshIndex;
  try {
    final pro = await (deps.gate ?? _serverVerifiedGate)();
    if (pro == null) return PhotoCheckInOutcome.failed;
    if (!pro) {
      try {
        await (deps.ensureFreeSlotOpen ?? repo.ensureFreeSlotOpen)();
      } on PhotoQuotaException {
        // The server holds a photo the local index may not know yet.
        unawaited(refreshIndex());
        return PhotoCheckInOutcome.weeklyUsed;
      }
    } else {
      unawaited((deps.cleanupOrphans ?? repo.cleanupOrphanedStorage)());
    }
    if (!context.mounted) return PhotoCheckInOutcome.cancelled;
    final source = await (deps.pickSource ?? _pickSource)(context);
    if (source == null) return PhotoCheckInOutcome.cancelled;

    var pickCancelled = false;
    final String? id;
    try {
      id = await (deps.capture ?? repo.capture)(
        source: source,
        bodyArea: kPhotoCheckInBodyArea,
        weightKgAtTime: weightKg,
        onPickCancelled: () => pickCancelled = true,
        crop: deps.crop ?? cropProgressPhoto,
      );
    } on ProgressPhotoProRequiredException {
      final inFlight = (deps.paymentInFlight ??
          () => SubscriptionService.instance.isPaymentInFlight)();
      if (inFlight) {
        unawaited(refreshIndex());
        return PhotoCheckInOutcome.tryLater;
      }
      final stillPro = await (deps.verifyStillPro ?? _forcedVerify)();
      unawaited(refreshIndex());
      return stillPro
          ? PhotoCheckInOutcome.tryLater
          : PhotoCheckInOutcome.weeklyUsed;
    }
    if (id != null) {
      // Brings the server's own `created_at`, and heals the index when the
      // capture's local record was refused (no open session for this user).
      unawaited(refreshIndex());
      return PhotoCheckInOutcome.added;
    }
    if (pickCancelled) return PhotoCheckInOutcome.cancelled;
    // An insert that committed while its answer was lost leaves a row the
    // index does not know.
    unawaited(refreshIndex());
    return PhotoCheckInOutcome.failed;
  } catch (e) {
    if (kDebugMode) debugPrint('[runPhotoCheckIn] $e');
    return PhotoCheckInOutcome.failed;
  }
}

Future<bool?> _serverVerifiedGate() async {
  bool? pro;
  await SubscriptionService.instance.gateAndVerify(
    AppConstants.featureProgressPhotos,
    onPro: () => pro = true,
    onFree: () => pro = false,
  );
  return pro;
}

Future<bool> _forcedVerify() => SubscriptionService.instance
    .verifyFromServer(force: true)
    .timeout(_verifyTimeout, onTimeout: () => true);

Future<ImageSource?> _pickSource(BuildContext context) {
  return showWardSheet<ImageSource>(
    context,
    tall: false,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.camera_alt, color: AppColors.accent),
            title: const Text('Camera',
                style: TextStyle(color: AppColors.textPrimary)),
            onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library, color: AppColors.accent),
            title: const Text('Gallery',
                style: TextStyle(color: AppColors.textPrimary)),
            onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
          ),
        ],
      ),
    ),
  );
}
