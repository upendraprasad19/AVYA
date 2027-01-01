import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:icanbefitter/core/services/coach_card_outcome_outbox.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';

import '../models/tool_intent.dart';
import '../services/coach_action_log.dart';
import '../services/executed_message.dart';
import '../services/tool_dispatcher.dart';
import '../services/tool_outcome.dart';

/// Holds the list of queued AI coach tool intents awaiting user confirmation
/// or in-flight / completed.
///
/// Lifecycle:
///   pending → confirming → executing → executed | failed
///   pending → rejected (user explicitly dismissed)
///   pending → expired (1h TTL)
///   failed → confirming (retry)
class PendingToolIntentsNotifier extends Notifier<List<ToolIntent>> {
  @override
  List<ToolIntent> build() {
    ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    return const [];
  }

  /// Add intents received from a new ai-proxy response.
  /// Filters out duplicates by id (idempotent if response is replayed).
  ///
  /// Coach workout parity S3: an auto-run intent ([kAutoRunIntentTypes], the
  /// "I'm done" tile) never enters `state`; it is dispatched once, at once.
  /// The partition lives here so it covers every caller. A replay of the same
  /// intent id is a no-op in the dispatcher (its Hive marker).
  void addIntents(List<ToolIntent> intents) {
    if (intents.isEmpty) return;
    final queued =
        intents.where((i) => !kAutoRunIntentTypes.contains(i.type)).toList();
    if (queued.isNotEmpty) {
      _expireStale(); // sweep before adding
      final existingIds = state.map((i) => i.id).toSet();
      final fresh =
          queued.where((i) => !existingIds.contains(i.id)).toList();
      if (fresh.isNotEmpty) state = [...state, ...fresh];
    }
    // After the queued cards are in state, so the dispatcher sees the whole
    // list (a log_set APPLY that is running blocks the tile; a card waiting
    // for APPLY does not). The dispatcher gets this state directly: this
    // notifier's ref cannot read its own provider.
    for (final intent in intents) {
      if (!kAutoRunIntentTypes.contains(intent.type)) continue;
      unawaited(
        ToolDispatcher.instance
            .execute(ref, intent, pendingIntents: state)
            .catchError(
          (Object e, StackTrace st) {
            unawaited(ErrorTelemetry.recordNonFatal(e, st,
                reason: 'auto_run_intent_dispatch'));
            return ToolExecutionResult.failure(e.toString());
          },
        ),
      );
    }
  }

  /// User confirmed an intent. Sets status=executing, dispatches, then
  /// updates to executed | failed.
  Future<ToolExecutionResult> confirm(String intentId) async {
    final intent = _findById(intentId);
    if (intent == null) {
      return const ToolExecutionResult.failure('Intent not found.');
    }
    if (!intent.isActionable) {
      return ToolExecutionResult.failure(
        intent.isExpired
            ? 'This suggestion has expired.'
            : 'Already handled.',
      );
    }

    _updateStatus(intentId, ToolIntentStatus.executing);

    // OI-538 Landing 3c: the owner and the replay marker are read BEFORE the
    // action runs. A replay (the dispatcher returns a bare success for an
    // intent it already ran) records nothing; an owner change while it ran
    // is refused by the record.
    final owner = HiveUserSession.currentOwnerFullId;
    final replay = CoachActionLog.wasDispatched(intent.id);

    final result = await ToolDispatcher.instance.execute(ref, intent);

    if (result.success) {
      // b3d5f8: a success that left part of the offer undone is stored WITH
      // what it left out, in the same state write as `executed` (a second
      // write would show a green "Applied" for a frame).
      final outcome = toolOutcomeOf(intent.type, result.data);
      state = state
          .map((i) => i.id == intentId
              ? i.copyWith(
                  status: ToolIntentStatus.executed,
                  outcomeLabel:
                      outcome.hasGaps ? partialPillLabel(outcome) : null,
                  outcomeNote: toolOutcomeNote(outcome),
                  nothingChanged: isNothingChanged(result.data),
                  executedLine: executedMessageFor(intent, result.data),
                )
              : i)
          .toList();
    } else {
      _updateStatusWithError(
        intentId,
        ToolIntentStatus.failed,
        result.errorMessage ?? 'Failed.',
      );
    }
    if (!replay) {
      await CoachActionLog.record(intent,
          expectedOwner: owner,
          success: result.success,
          data: result.data,
          errorMessage: result.errorMessage);
      // OI-663: the outcome also goes to the cloud (the card's element of the
      // reply row), so it survives a sign-out. A failed apply records nothing
      // (the card keeps its retry); a replay records nothing.
      final outcome = result.success
          ? CoachCardOutcome.fromActionResult(
              CoachActionLog.resultOf(intent.type, result.data))
          : null;
      if (outcome != null) {
        unawaited(CoachCardOutcomeOutbox.record(intent.id, outcome,
            expectedOwner: owner));
      }
    }
    return result;
  }

  /// OI-654: take back cards that were registered ahead of a reply whose turn
  /// then failed (the error bubble replaces the reply, and a retry mints a new
  /// reply with new cards). Only a card still waiting for APPLY goes; one the
  /// user already dealt with stays.
  void retractPending(Iterable<String> ids) {
    final drop = ids.toSet();
    if (drop.isEmpty) return;
    final next = state
        .where((i) => !(drop.contains(i.id) &&
            i.status == ToolIntentStatus.pending))
        .toList();
    if (next.length != state.length) state = next;
  }

  /// User explicitly rejected an intent.
  ///
  /// OI-538 Landing 3c: a real decline (an intent found that the user could
  /// still apply: `isActionable`, i.e. `pending` or `failed` and not past its
  /// hour) is recorded for the coach after the state write; the state write
  /// stays synchronous and first.
  void reject(String intentId) {
    final intent = _findById(intentId);
    final declines = intent != null && intent.isActionable;
    // The marker outlives this list, so after a restart the coach's sentence
    // reads "Dismissed." from whichever door the no came. Not for a card that
    // is running: the chat hides a marked one, and its failure with it.
    if (intent != null &&
        (intent.status == ToolIntentStatus.pending ||
            intent.status == ToolIntentStatus.confirming ||
            intent.status == ToolIntentStatus.failed)) {
      // The no itself never waits for a store, nor fails with one.
      void lost(Object e, StackTrace st) =>
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'coach_dismissed_marker'));
      try {
        unawaited(HiveService.instance.coachBox
            .put(dismissedMarkerKey(intent.id),
                DateTime.now().toUtc().toIso8601String())
            .catchError(lost));
      } catch (e, st) {
        lost(e, st);
      }
    }
    _updateStatus(intentId, ToolIntentStatus.rejected);
    if (declines) {
      final owner = HiveUserSession.currentOwnerFullId;
      unawaited(
          CoachActionLog.record(intent, expectedOwner: owner, declined: true));
      // OI-663: a real dismissal is recorded in the cloud too.
      unawaited(CoachCardOutcomeOutbox.record(
          intent.id, CoachCardOutcome.dismissed,
          expectedOwner: owner));
    }
  }

  /// Retry a failed intent.
  Future<ToolExecutionResult> retry(String intentId) {
    return confirm(intentId);
  }

  /// Remove fully settled intents (executed, rejected, expired) older than 5 min
  /// to keep state lean. Call on app resume or before adding new intents.
  void prune() {
    final now = DateTime.now();
    state = state.where((i) {
      if (i.status == ToolIntentStatus.pending ||
          i.status == ToolIntentStatus.executing ||
          i.status == ToolIntentStatus.failed) {
        return true; // keep active
      }
      // b3d5f8: a partly applied action's amber pill is the only standing
      // record of what was left out; the screen's filter decides when it
      // goes (`kPartialPillVisibleFor` after the apply), not this sweep's
      // 5 minutes. Bounded all the same (B-pass delta F3): an intent can be
      // applied until `kToolIntentTtl` after it was created, so past that
      // plus the pill's own lifetime the filter no longer shows it and it
      // need not stay in state.
      if (i.outcomeNote != null) {
        return now.difference(i.createdAt) <
            kToolIntentTtl + kPartialPillVisibleFor;
      }
      // settled — keep if recent
      return now.difference(i.createdAt) < const Duration(minutes: 5);
    }).toList();
  }

  /// Internal: sweep intents past 1h TTL into expired status.
  void _expireStale() {
    bool changed = false;
    final updated = state.map((i) {
      if (i.isExpired && i.status == ToolIntentStatus.pending) {
        changed = true;
        return i.copyWith(status: ToolIntentStatus.expired);
      }
      return i;
    }).toList();
    if (changed) state = updated;
  }

  ToolIntent? _findById(String id) {
    for (final i in state) {
      if (i.id == id) return i;
    }
    return null;
  }

  void _updateStatus(String id, ToolIntentStatus status) {
    state =
        state.map((i) => i.id == id ? i.copyWith(status: status) : i).toList();
  }

  void _updateStatusWithError(
      String id, ToolIntentStatus status, String error) {
    state = state
        .map((i) => i.id == id
            ? i.copyWith(status: status, errorMessage: error)
            : i)
        .toList();
  }
}

final pendingToolIntentsProvider =
    NotifierProvider<PendingToolIntentsNotifier, List<ToolIntent>>(
  PendingToolIntentsNotifier.new,
);
