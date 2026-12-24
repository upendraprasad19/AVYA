// AS6a: the Captain's Log for one chat turn. Plan
// docs/plans/athlete-state-as6a-coach-reads-log.md, D2. AS6b-1: and the open
// suggestion. Plan docs/plans/athlete-state-as6b1-open-suggestion.md, D1.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/services/coach_athlete_state_flag.dart';
import 'package:icanbefitter/features/profile/services/coach_block.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart'
    show Proposal;
import 'package:icanbefitter/features/profile/services/proposals_flag.dart';

/// The reads that failed once: a broken one must not send a report every message.
final _reported = <String>{};

@visibleForTesting
void debugResetCoachLogReport() => _reported.clear();

/// What the coach reads of the log, or null when the log says nothing. See
/// [_forTurn].
Map<String, List<String>>? coachLogForTurn(Ref ref) =>
    _forTurn(ref, 'coach_captains_log', () {
      final log = ref.read(captainsLogProvider);
      return log == null ? null : coachBlockOf(log);
    });

/// The suggestion Home shows, or null without one; `openSuggestionOf` has its
/// words. With the suggestions off no provider of them is created. See [_forTurn].
Proposal? coachSuggestionForTurn(Ref ref) => ProposalsFlag.enabled
    ? _forTurn(ref, 'coach_open_suggestion',
        () => ref.read(proposalsProvider).firstOrNull)
    : null;

/// [read], or null: the switch is off, no user's boxes are open, or the plan,
/// workouts and profile of a restore are not back yet (food and weight may still
/// be coming: the log's own screen has the same gap). Call it in one stretch with
/// `buildAiContext`, so that both speak of one user. A failure costs what it
/// reads, never the message.
T? _forTurn<T>(Ref ref, String name, T? Function() read) {
  if (!CoachAthleteStateFlag.enabled) return null;
  try {
    final owner = HiveUserSession.currentOwnerFullId;
    if (owner == null || ref.read(authUserIdTokenProvider) != owner) return null;
    if (!SyncService.instance.restoreSettledForCurrentUser) return null;
    return read();
  } catch (e, st) {
    debugPrint('[$name] $e');
    if (_reported.add(name)) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: name));
    }
    return null;
  }
}
