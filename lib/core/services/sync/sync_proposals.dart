part of '../sync_service.dart';

/// AS3b-1 (plan docs/plans/athlete-state-as3b1-decision-log.md, D4): the cloud
/// copy of what the user did with each proposal, `user_proposal_decisions`.
///
/// One op does both ways: it sends the events the cloud has not confirmed, then
/// reads the user's rows back (which confirms them and brings another device's).
extension ProposalsSync on SyncService {
  static Future<void>? _flight;

  /// Whose pass is running.
  static String? _passOf;

  /// Users whose call arrived while a pass ran: one more pass each.
  static final Set<String> _again = <String>{};

  /// How long one pass may hold the flight. A test shortens it.
  @visibleForTesting
  static Duration flightLimit = const Duration(seconds: 60);

  /// At a cold launch: only while something is owed or this box has never read
  /// the cloud, so an ordinary app opening sends nothing.
  Future<void> syncProposalDecisionsAtLaunch(String userId) async {
    if (HiveUserSession.currentOwnerFullId != userId) return;
    if (ProposalDecisionStore.pulled && ProposalDecisionStore.owed().isEmpty) {
      return;
    }
    await syncProposalDecisions(userId);
  }

  /// How long a plan build waits for the first read.
  @visibleForTesting
  static Duration firstReadLimit = const Duration(seconds: 5);

  /// Test seam: the read of [firstReadOfProposalDecisions]. Null in production.
  @visibleForTesting
  static Future<void> Function(String userId)? debugFirstRead;

  /// True until this box has read the user's decisions from the cloud once.
  bool get proposalDecisionsNeverRead => !ProposalDecisionStore.pulled;

  /// For a plan built right after a restore: what the user accepted shapes it,
  /// and a new phone reads that only after the restore. Returns at once when
  /// this box has read the cloud before; never throws, never waits longer than
  /// [firstReadLimit]. The restore's own pass, when it still runs, is waited for:
  /// a call of [syncProposalDecisions] would ask it for a second one.
  Future<void> firstReadOfProposalDecisions(String userId) async {
    if (!proposalDecisionsNeverRead) return;
    final running = _passOf == userId ? _flight : null;
    await (debugFirstRead?.call(userId) ??
            running ??
            syncProposalDecisions(userId))
        .then<void>((_) {})
        .timeout(firstReadLimit, onTimeout: () {});
  }

  /// One pass at a time; a call during a pass asks for one more after it.
  /// Never throws.
  Future<void> syncProposalDecisions(String userId) {
    if (SyncService.pausedForSimulation) return Future<void>.value();
    final live = _flight;
    if (live != null) {
      _again.add(userId);
      return live;
    }
    final flight = () async {
      try {
        String? next = userId;
        while (next != null) {
          _again.remove(next);
          _passOf = next;
          // Past the limit the pass is over: it ends at its next await, so it
          // never runs on beside the next one. The one request it still waits
          // for may land late; that event is the first the next pass sends.
          var over = false;
          await _proposalDecisionsPass(next, () => over)
              .timeout(flightLimit, onTimeout: () => over = true);
          next = _again.isEmpty ? null : _again.first;
        }
      } finally {
        _flight = null;
        _passOf = null;
        _again.clear();
      }
    }();
    _flight = flight;
    return flight;
  }

  Future<void> _proposalDecisionsPass(
      String userId, bool Function() over) async {
    // The generation sees a switch away and back during a request.
    final session = HiveUserSession.sessionOpenGeneration;
    bool gone() =>
        over() ||
        ownerChangedSince(userId) ||
        HiveUserSession.currentOwnerFullId != userId ||
        HiveUserSession.sessionOpenGeneration != session;
    if (gone()) return;
    try {
      await _supabase.ensureFreshToken();
      if (gone()) return;
      Object? sendError;
      for (final event in ProposalDecisionStore.owed()) {
        try {
          await _supabase.client.from('user_proposal_decisions').upsert(
              ProposalDecisionStore.rowOf(event, userId),
              onConflict: 'user_id,id',
              ignoreDuplicates: true);
          if (gone()) return;
        } catch (e) {
          if (gone()) return;
          if (e is PostgrestException && isDecisionRefusal(e)) {
            await ProposalDecisionStore.countRefusal(event['id'] as String,
                expectedOwner: userId);
            if (gone()) return;
            continue;
          }
          // Not about this event: stop sending, still read.
          sendError = e;
          break;
        }
      }
      final rows = await _fetchAllRows('user_proposal_decisions', userId,
          tieBreak: const ['id']);
      if (gone()) return;
      await ProposalDecisionStore.mergeCloudRows(rows, expectedOwner: userId);
      if (sendError != null) throw sendError;
    } catch (e, st) {
      if (gone()) return;
      debugPrint('[SyncService.syncProposalDecisions] ${e.runtimeType}');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_proposal_decisions', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'sync_proposal_decisions', error: e);
      } catch (_) {}
    }
  }
}
