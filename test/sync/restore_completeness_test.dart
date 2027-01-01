// test/sync/restore_completeness_test.dart
//
// Source-scan contract tests for Theme A (APK Test #11) restore pull side.
// These tests assert that restoreFromCloudForUser invokes the 5 new restore
// helpers and that SubscriptionService.refreshFromSupabase is folded in.
//
// They are intentionally source-scan tests (read the .dart file as text)
// rather than integration tests so they catch regressions during normal
// `flutter test` runs without requiring a device or Supabase connection.

import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_source_scan.dart';
import '../contracts/_sync_service_source.dart';

/// Extract the body of a private method by finding its `Future<void>` definition
/// and grabbing up to [maxChars] characters from that point.
///
/// Default raised 2000 → 4000 chars in batch 2026-05-19 / diagnose 9c4a17
/// after the max-merge fix grew `_restoreFreezes` body past 2000 chars
/// while preserving all required contract markers (`try {`, `catch (e`,
/// `'user_progress'`). Raised again 4000 → 5000 in Unit 3b (B-pass round-2,
/// 2026-07-30) after the Hermes-C2 second-merge-pass fix pushed
/// `_restoreFreezes`'s `catch (e` clause to offset 4330 — past the old
/// 4000 window, so this exact test was silently checking a body that had
/// been truncated before its own catch clause. 5000 was chosen to land
/// comfortably past that (headroom for near-term growth) while staying
/// short of the next method's signature at offset 5485, so the window
/// still describes ONLY `_restoreFreezes`, not a neighbor. This class of
/// bug (a fixed-size text window silently outliving its own margin) has
/// now recurred twice on this same method — if it recurs a third time,
/// replace this with a brace-balance extractor instead of raising the
/// constant again.
String _methodBody(String src, String methodName, {int maxChars = 5000}) {
  final sig = 'Future<void> $methodName(';
  final start = src.indexOf(sig);
  if (start == -1) return '';
  final end = (start + maxChars).clamp(0, src.length);
  return src.substring(start, end);
}

void main() {
  late String syncSrc;
  late String authSrc;

  late String bootstrapperSrc;
  setUpAll(() async {
    syncSrc = await loadSyncServiceSource().readAsString();
    authSrc = await File(
      'lib/features/auth/providers/auth_provider.dart',
    ).readAsString();
    bootstrapperSrc = await File(
      'lib/core/services/auth_session_bootstrapper.dart',
    ).readAsString();
  });

  group('⑥ 6-C readiness_daily restore — wired on ALL paths (R2a P0-A)', () {
    test('_restoreReadiness is called (synced-but-never-restored guard)', () {
      // Readiness is NOT in the fail-closed single-call bundle, so it MUST run
      // standalone on all 3 restore paths (legacy ×2 + the fast path before its
      // success return) — else it is synced but never restored on reinstall.
      // Two occurrences = the two legacy lists; the third is the fast-path
      // insertion inside _attemptSingleCallRestore. Assert ≥3 call sites.
      final calls = '_restoreReadiness('.allMatches(syncSrc).length;
      expect(calls >= 3, isTrue,
          reason: 'readiness restore must be wired on legacy ×2 + the C3 '
              'fast-path (before its success return) — found $calls');
    });
  });

  group('session changes restore: one owed op, one call site (OI-718)', () {
    test('checkAndSync runs it right after _restoreIfNeeded, unawaited and '
        'wrapped', () {
      final src = stripDartComments(syncSrc).replaceAll(RegExp(r'\s+'), ' ');
      expect(
          src,
          contains('await _restoreIfNeeded(userId); '
              "unawaited(_safeRestoreOp( 'session_changes', "
              'restoreSessionChangesIfOwed(userId)));'));
      // The declaration, this call and the sync-domain entry.
      expect('restoreSessionChangesIfOwed('.allMatches(src), hasLength(3));
    });
  });

  group('the decision log: one op both ways, its call sites (AS3b-1)', () {
    test('the launch leg, the sign-in restore and the sweep', () {
      final src = stripDartComments(syncSrc).replaceAll(RegExp(r'\s+'), ' ');
      expect(
          src,
          contains('restoreSessionChangesIfOwed(userId))); '
              'unawaited(syncProposalDecisionsAtLaunch(userId));'));
      expect(
          src,
          contains('_settleRestoreMarker(uid, result, failures, ownLogFailures, session); '
              'final answersToo = session == null ? result.succeeded : result.reachedEnd; '
              'if (answersToo && uid != null) { '
              'unawaited(syncProposalDecisions(uid)); }'));
      expect(
          src,
          contains("_safeRestoreOp('sync_proposal_decisions', "
              'syncProposalDecisions(userId)),'));
    });
  });

  group('restoreFromCloudForUser — 5 restore surfaces wired', () {
    test('calls _restoreFreezes', () {
      expect(
        syncSrc,
        contains('_restoreFreezes'),
        reason: 'A1: streak-freeze restore must be wired into restoreFromCloudForUser',
      );
    });

    test('calls _restoreNotificationsInbox', () {
      expect(
        syncSrc,
        contains('_restoreNotificationsInbox'),
        reason: 'A4: notifications-inbox restore must be wired into restoreFromCloudForUser',
      );
    });

    test('calls _restoreSavedDietPlan', () {
      expect(
        syncSrc,
        contains('_restoreSavedDietPlan'),
        reason: 'A5: saved-diet-plan restore must be wired into restoreFromCloudForUser',
      );
    });

    test('calls _restoreRankPromotions', () {
      expect(
        syncSrc,
        contains('_restoreRankPromotions'),
        reason: 'A2: rank-promotions restore must be wired into restoreFromCloudForUser',
      );
    });

    test('coaching_notes is pulled inside _restoreCoachMemory', () {
      final body = _methodBody(syncSrc, '_restoreCoachMemory');
      expect(
        body,
        contains('coaching_notes'),
        reason: 'A6: coaching_notes must be included in the coach_memory SELECT and written to coachBox',
      );
    });
  });

  group('A3 — subscription refresh folded into SyncService', () {
    test('both ends of restoreFromCloudForUser refresh the subscription', () {
      // Scale phase 4b: through `refreshUnlessJustAnswered`, which calls
      // `refreshFromSupabase` unless the logo screen just got the answer
      // (behaviour: test/sync/ask_once_test.dart).
      expect(
        RegExp(r'await SubscriptionService\.instance\s*\.refreshUnlessJustAnswered\(\)')
            .allMatches(syncSrc)
            .length,
        2,
        reason: 'A3: the last step of the single call and of the single reads',
      );
    });

    test('auth-stack calls refreshFromSupabase as fast-path fallback', () {
      // Audit 2026-05-20 / A1: this call relocated to AuthSessionBootstrapper
      // .hydrateFromCloud. The fast-path subscription refresh now lives there
      // OR in the bootstrapper-coupled auth_provider flow. Per
      // feedback_source_grep_false_confidence, check both surfaces.
      final hasRefresh = authSrc
              .contains('SubscriptionService.instance.refreshFromSupabase') ||
          bootstrapperSrc
              .contains('SubscriptionService.instance.refreshFromSupabase');
      expect(hasRefresh, isTrue,
          reason:
              'auth_provider OR auth_session_bootstrapper must call '
              'SubscriptionService.instance.refreshFromSupabase as fast-path '
              'subscription refresh for sign-in flows that bypass '
              'RestoringScreen (silent re-auth, etc.).');
    });
  });

  group('implementation correctness — private method bodies', () {
    test('_restoreFreezes reads from user_progress table', () {
      final body = _methodBody(syncSrc, '_restoreFreezes');
      expect(
        body,
        contains("'user_progress'"),
        reason: '_restoreFreezes must query the user_progress table',
      );
    });

    test('_restoreNotificationsInbox reads from notifications_inbox table', () {
      final body = _methodBody(syncSrc, '_restoreNotificationsInbox');
      expect(
        body,
        contains("'notifications_inbox'"),
        reason: '_restoreNotificationsInbox must query the notifications_inbox table',
      );
    });

    test('_restoreSavedDietPlan reads from saved_diet_plans table', () {
      final body = _methodBody(syncSrc, '_restoreSavedDietPlan');
      expect(
        body,
        contains("'saved_diet_plans'"),
        reason: '_restoreSavedDietPlan must query the saved_diet_plans table',
      );
    });

    test('_restoreRankPromotions reads from rank_promotions table', () {
      final body = _methodBody(syncSrc, '_restoreRankPromotions');
      expect(
        body,
        contains("'rank_promotions'"),
        reason: '_restoreRankPromotions must query the rank_promotions table',
      );
    });

    test('_restoreNotificationsInbox limits to 200 rows', () {
      final body = _methodBody(syncSrc, '_restoreNotificationsInbox');
      expect(
        body,
        contains('.limit(200)'),
        reason: 'notifications_inbox restore must cap at 200 rows to avoid unbounded pull',
      );
    });

    test('_restoreRankPromotions limits to 20 rows', () {
      final body = _methodBody(syncSrc, '_restoreRankPromotions');
      expect(
        body,
        contains('.limit(20)'),
        reason: 'rank_promotions restore must cap at 20 rows',
      );
    });

    test('all 4 new restore methods have try/catch error handling', () {
      final methods = [
        '_restoreFreezes',
        '_restoreNotificationsInbox',
        '_restoreSavedDietPlan',
        '_restoreRankPromotions',
      ];
      for (final method in methods) {
        final body = _methodBody(syncSrc, method);
        expect(
          body,
          isNot(isEmpty),
          reason: '$method must be defined as a Future<void> method',
        );
        expect(
          body,
          contains('try {'),
          reason: '$method must have a try block for error isolation',
        );
        expect(
          body,
          contains('catch (e'),
          reason: '$method must catch errors so one failure does not abort the full restore',
        );
      }
    });
  });
}
