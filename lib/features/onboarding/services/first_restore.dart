import 'dart:async';

import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/restore_health.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/auth/screens/restoring_screen.dart'
    show restoreAndHealForRetry;

/// The reload a brand-new account never had. Its first one is stopped on the way
/// to onboarding (`restoring_screen.dart`), and everything that waits for "your
/// own logs are on this phone" (`SyncService.ownLogsBackForCurrentUser`: the
/// Captain's Log, the suggestions, the Progress Review, the coach) then said
/// they were still loading until the next start of the app.
///
/// [upload] first, so the plan just made is in the cloud before anything is read
/// back from it. Nothing happens when a reload ended meanwhile or one runs.
/// The named parameters are test seams.
Future<void> reloadOnceAfterOnboarding(
  Future<void> upload, {
  bool Function()? alreadyBack,
  bool Function()? reloading,
  Future<void> Function() restoreAndHeal = restoreAndHealForRetry,
}) async {
  try {
    await upload;
    final back = alreadyBack ??
        () => SyncService.instance.ownLogsBackForCurrentUser;
    final running = reloading ?? () => RestoreHealth.instance.isRestoring;
    if (back() || running()) return;
    await restoreAndHeal();
  } catch (e, st) {
    // The next start of the app reloads anyway.
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'reload_after_onboarding'));
  }
}
