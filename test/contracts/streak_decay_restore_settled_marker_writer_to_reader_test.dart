// b4e7a1 — writer -> reader contract for the per-account RESTORE-SETTLED MARKER
// that gates the streak-decay persist (SoT concept
// `streak_decay_restore_settled_marker`; Gate 9 requires this file by name).
//
// SOURCE-GREP, so it proves PRESENCE ONLY
// (`feedback_source_grep_false_confidence`). The behaviour — the marker is set
// only by a settled restore, cleared on a swap, withheld on a reported failure —
// is `streak_reckon_restore_settled_behavioral_test.dart`, which carries the
// mutation proof. What this file adds is a MANIFEST: who may write the marker
// and who may read it. A new writer (a second place that "also" marks a restore
// settled) or a new reader (another decision keyed on the marker) must be a
// deliberate edit HERE, not a drive-by. The old gate was a process-wide counter
// that three screens read for three purposes; that is how it came to gate
// something it was never meant to.
//
// Comments are stripped before every assertion
// (`feedback_source_grep_strip_comments_first`).
//
// Run: flutter test test/contracts/streak_decay_restore_settled_marker_writer_to_reader_test.dart

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _stripComments(String s) => s
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ')
    .split('\n')
    .map((l) {
      final i = l.indexOf('//');
      return i == -1 ? l : l.substring(0, i);
    })
    .join('\n');

Iterable<File> _dartFilesUnder(String dir) => Directory(dir)
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart'));

String _norm(String p) => p.replaceAll('\\', '/');

void main() {
  const syncService = 'lib/core/services/sync_service.dart';

  group('writers of the marker', () {
    test('only sync_service.dart assigns _restoreSettledUserId, at exactly '
        'three sites (clear on swap, settle, test seam)', () {
      final assigners = <String>[];
      var sites = 0;
      for (final f in _dartFilesUnder('lib')) {
        final src = _stripComments(f.readAsStringSync());
        final n = RegExp(r'_restoreSettledUserId\s*=[^=]').allMatches(src).length;
        if (n > 0) {
          assigners.add(_norm(f.path));
          sites += n;
        }
      }
      expect(assigners, [syncService],
          reason: 'the marker is private to SyncService; a part file or a '
              'second library assigning it is a second writer');
      expect(sites, 3,
          reason: 'expected the _onUserChanged clear, _settleRestoreMarker and '
              'the debugSetRestoreSettledUserIdForTest seam; a fourth is a new '
              'place that can mark a restore settled');
    });

    test('the settle write sits behind shouldSettleRestoreMarker', () {
      final src = _stripComments(File(syncService).readAsStringSync());
      final at = src.indexOf('void _settleRestoreMarker(');
      expect(at, isNonNegative);
      final body = src.substring(at, src.indexOf('\n  }\n', at));
      final guard = body.indexOf('shouldSettleRestoreMarker(');
      final write = body.indexOf('_restoreSettledUserId = uid');
      expect(guard, isNonNegative);
      expect(write, greaterThan(guard),
          reason: 'the marker would be written before the decision is taken');
    });
  });

  group('readers of the marker', () {
    test('the getter is read by exactly its definition, the reckon gate and the '
        'post-restore reckon', () {
      final readers = <String>{};
      for (final f in _dartFilesUnder('lib')) {
        if (_stripComments(f.readAsStringSync())
            .contains('restoreSettledForCurrentUser')) {
          readers.add(_norm(f.path));
        }
      }
      expect(readers, {
        syncService,
        'lib/features/train/repositories/workout_repository.dart',
        'lib/core/services/day_rollover_service.dart',
        // PRO post-restore phase ensure (2026-10-16): builds the next phase only
        // behind the settled marker (a third deciding reader, on purpose).
        'lib/shared/services/pro_phase_advance.dart',
        // L2 custom repair (c3e9a4, 2026-10-21): strips future planned rows
        // only once the restore for THIS account settled (a fourth deciding
        // reader, on purpose; re-checked before every write).
        'lib/core/services/l2_custom_append_repair_migrator.dart',
        // Weekly freeze credit (freeze-order-d1, 2026-11-02): `refillIfNewWeek`
        // defers until the restore for THIS account settled (a fifth deciding
        // reader, on purpose), so the credit never lands before the settle.
        'lib/core/services/streak_progress_service.dart',
        // Coach workout parity 1a (0ebfcb, 2026-11-10): the shared
        // after-completion step writes the streak fields only behind the same
        // gate as the reckon (a sixth deciding reader, on purpose).
        'lib/features/train/services/workout_completion_bookkeeping.dart',
        // Unit preference adopter (OI-348 B9, e9a6c1, 2026-11-23): the legacy
        // device units value is copied into the profile only once the restore
        // for THIS account settled, so a cloud value is never overwritten by
        // the device one (a seventh deciding reader, on purpose).
        'lib/core/services/units_pref_adopter.dart',
        // Rank promotion write (OI-538 Landing 4b-i, 4b1e7d, 2026-12-02):
        // `evaluateAndPromote` writes no promotion while the restore for THIS
        // account is unsettled and `last_workout_date` is absent (an eighth
        // deciding reader, on purpose; `shouldSkipRankWrite`).
        'lib/core/services/rank_service.dart',
        // Server freeze settle (OI-674, 7e4b1d, code review of PR 501): no
        // settle call before the restore for THIS account settled, so the
        // weekly credit never lands before last week's rows (a ninth deciding
        // reader, on purpose; `StreakSettle.historyReady`).
        'lib/core/services/streak_settle.dart',
        // The finish screen's rank row (first month 1c): a partial history
        // gives a wrong streak, so no row before the settle.
        'lib/features/train/providers/finish_rank_provider.dart',
        // The coming days Home shows, sent to the server (first month 2a-1):
        // not before the restore for THIS account settled, so an old copy of
        // the plan does not replace what another phone sent (on purpose).
        'lib/core/services/day_card_recorder.dart',
      },
          reason: 'a new file deciding on the marker must be added here on '
              'purpose (the dev simulator only MENTIONS it, in a comment)');
    });

    test('whoever judges the user\'s own logs asks the other question: every '
        'part of them came back to this phone (OI-744)', () {
      final readers = <String>{
        for (final f in _dartFilesUnder('lib'))
          if (_stripComments(f.readAsStringSync())
              .contains('ownLogsBackForCurrentUser'))
            _norm(f.path),
      };
      expect(readers, {
        syncService,
        // Home's Captain's Log news (AS2c): no look, and no note of what was
        // announced, before the rows are back, so entries that came with the
        // user's data are never called new.
        'lib/features/profile/providers/captains_log_news_provider.dart',
        // The log's page, the suggestion cards (AS5b-2) and the Progress Review
        // (AS6e-1c): half a history is never judged.
        'lib/features/profile/providers/own_logs_back.dart',
        // The coach's copy of the log (AS6a): nothing of it goes with a message
        // before.
        'lib/features/ai_coach/services/coach_log_for_turn.dart',
        // Home's word that a Progress Review can be written (AS6e-3b).
        'lib/features/profile/providers/progress_review_news_provider.dart',
        // A new account's one reload after onboarding: not when it is back.
        'lib/features/onboarding/providers/onboarding_provider.dart',
        // A weight from the health app (OI-713): not stored before the user's
        // own weigh-ins are back, so it never takes the place of one of them.
        'lib/core/services/imported_weigh_in.dart',
        // FINISH's earned headlines (first month 1c): the first workout and
        // "Four weeks done" count the user's own history.
        'lib/features/train/providers/train_provider.dart',
      }, reason: 'a new reader is added here on purpose');
      // one writer, behind the end of the restore and the account it was for
      final writers = {
        for (final f in _dartFilesUnder('lib'))
          if (_stripComments(f.readAsStringSync()).contains('OwnLogsBackMarks.record('))
            _norm(f.path),
      };
      expect(writers, {syncService});
      final src = _stripComments(File(syncService).readAsStringSync());
      expect('OwnLogsBackMarks.record('.allMatches(src).length, 1);
      final settle = src.indexOf('void _settleRestoreMarker(');
      final write = src.indexOf('OwnLogsBackMarks.record(', settle);
      expect(src.indexOf('result.reachedEnd', settle), inExclusiveRange(settle, write));
      expect(write, lessThan(src.indexOf('\n  }\n', settle)));
    });

    test('the gate (reckonStreakDecayAndPersist) reads the marker, not the tick, '
        'except behind the kill switch', () {
      final src = _stripComments(
          File('lib/features/train/repositories/workout_repository.dart')
              .readAsStringSync());
      final at = src.indexOf('int reckonStreakDecayAndPersist(');
      expect(at, isNonNegative);
      final body = src.substring(at, src.indexOf('\n  }\n', at));
      expect(body, contains('SyncFlags.streakReckonUserGateEnabled'));
      expect(body, contains('SyncService.instance.restoreSettledForCurrentUser'));
      // The tick may appear ONLY as the kill-switch arm of the ternary.
      final tick = RegExp(r'restoreCompletedTick').allMatches(body).length;
      expect(tick, 1,
          reason: 'the tick is the kill-switch fallback only; a second read is '
              'the process-wide gate coming back');
    });

    test('the getter requires the marker, the live account AND the Hive owner',
        () {
      final src = _stripComments(File(syncService).readAsStringSync());
      final at = src.indexOf('bool get restoreSettledForCurrentUser');
      expect(at, isNonNegative);
      final body = src.substring(at, src.indexOf('\n  }\n', at));
      expect(body, contains('marker == _liveUserId'));
      expect(body, contains('HiveUserSession.currentOwnerFullId'));
    });
  });
}
