import 'package:flutter/widgets.dart';

import '../error_telemetry.dart';
import '../hive_service.dart';
import '../hive_user_session.dart';
import '../supabase_service.dart';
import '../sync/telemetry_resend_queue.dart';
import '../sync_flags.dart';
import '../sync_service.dart';
import 'telemetry_batcher.dart';

AppLifecycleListener? _lifecycle;

/// Wires the batch queue to the app. Called once, after Hive is open.
void startTelemetryBatching() {
  if (_lifecycle != null) return;
  ErrorTelemetry.batcher = buildTelemetryBatcher();
  // `hide` as well as `pause`: web does not report `pause` reliably.
  _lifecycle = AppLifecycleListener(
    onHide: () => ErrorTelemetry.batcher?.flush(force: true),
    onPause: () => ErrorTelemetry.batcher?.flush(force: true),
  );
}

@visibleForTesting
TelemetryBatcher buildTelemetryBatcher() => TelemetryBatcher(
      box: () => HiveService.instance.syncBox,
      enabled: () =>
          SyncFlags.telemetryBatchingEnabled && !SyncService.pausedForSimulation,
      liveUserId: () =>
          // The same resolution as `SyncService._liveUserId`.
          // ignore: invalid_use_of_visible_for_testing_member
          HiveUserSession.debugCurrentUidResolverForTests?.call() ??
          SupabaseService.instance.currentUser?.id,
      hasFreshToken: () async =>
          await SupabaseService.instance.ensureFreshToken() != null,
      send: (rows) => SupabaseService.instance.client
          .from('client_errors')
          .upsert(rows, onConflict: 'id', ignoreDuplicates: true),
      sendRefusalNotice: (code) => SupabaseService.instance.callFunction(
        'log-client-error',
        body: {
          'error_code': 'event',
          'error_message': 'code=$code',
          'op_type': 'telemetry_batch_refused',
          'retry_count': 0,
          'client_version': ErrorTelemetry.clientVersion,
          'platform': ErrorTelemetry.platform,
        },
      ),
      // ignore: invalid_use_of_visible_for_testing_member
      isHighPriority: ErrorTelemetry.isHighPriorityOpType,
      clean: TelemetryResendQueue.cleanText,
      onInternalError: (e, st) => ErrorTelemetry.recordNonFatal(e, st,
          reason: 'telemetry_batcher_internal', skipServerPost: true),
      fullLogging: () => fullLoggingOn(
          SupabaseService.instance.currentUser?.appMetadata, DateTime.now()),
    );

/// `app_metadata.debug_log_until`, set by the founder for one user (plan 3.5).
bool fullLoggingOn(Map<String, dynamic>? appMetadata, DateTime now) {
  final until = DateTime.tryParse('${appMetadata?['debug_log_until']}');
  return until != null && now.isBefore(until);
}
