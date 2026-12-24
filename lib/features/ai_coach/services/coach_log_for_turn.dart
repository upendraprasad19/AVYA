// AS6a: the Captain's Log for one chat turn. Plan
// docs/plans/athlete-state-as6a-coach-reads-log.md, D2.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/services/coach_athlete_state_flag.dart';
import 'package:icanbefitter/features/profile/services/coach_block.dart';

/// One broken read must not send a report every message.
bool _reported = false;

@visibleForTesting
void debugResetCoachLogReport() => _reported = false;

/// What the coach reads of the log, or null: the switch is off, no user's boxes
/// are open, or the user's own logs are not back yet (half a history says
/// nothing). Call it in one stretch with `buildAiContext`, so that both speak of
/// one user. A failure costs the block, never the message.
Map<String, List<String>>? coachLogForTurn(Ref ref) {
  if (!CoachAthleteStateFlag.enabled) return null;
  try {
    final owner = HiveUserSession.currentOwnerFullId;
    if (owner == null || ref.read(authUserIdTokenProvider) != owner) return null;
    if (!SyncService.instance.restoreSettledForCurrentUser) return null;
    final log = ref.read(captainsLogProvider);
    return log == null ? null : coachBlockOf(log);
  } catch (e, st) {
    debugPrint('[coachLogForTurn] $e');
    if (!_reported) {
      _reported = true;
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'coach_captains_log'));
    }
    return null;
  }
}
