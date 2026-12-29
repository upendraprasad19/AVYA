// Saves the usual workout time picked on a card (finish screen, Home's question
// about a missed workout). The same field as Edit Profile's.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../providers/profile_provider.dart' show userProfileProvider;

/// False when it could not be saved. [providers] outlives the card: the user may
/// leave while it saves.
Future<bool> saveWorkoutTime(ProviderContainer providers, String time) async {
  try {
    await UserRepository.instance
        .updateProfileFields({'preferred_workout_time': time});
  } catch (e) {
    unawaited(ErrorTelemetry.logEvent('finish_time_save_failed',
        message: e.runtimeType.toString()));
    return false;
  }
  providers.invalidate(userProfileProvider);
  // The coach reads the time from the snapshot, as after an Edit Profile save.
  unawaited(SyncService.instance.pushSnapshot());
  return true;
}
