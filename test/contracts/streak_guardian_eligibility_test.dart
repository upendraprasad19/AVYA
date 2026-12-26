// Contract for diagnose e3b9d7 — streak-guardian sent self-contradicting pushes.
//
// THE BUG (founder's phone, 2026-08-05): a single notification read
// "Don't break your 28-day streak" beside a streak of 0 days, and titled itself
// "You hit a PR recently!" about a PR set 75 days earlier.
//
// TWO INDEPENDENT ROOT CAUSES, both writer/reader drift:
//
//  1. TWO-CACHE DISAGREEMENT. Eligibility selected + gated on
//     `user_progress.current_streak_weeks` only, while the message body quoted
//     `current_streak_days` from the DAILY SNAPSHOT — a different cache,
//     refreshed by a different writer on a different schedule. The founder's
//     row had current_streak_weeks=4 (frozen; last workout 2026-05-22) and
//     current_streak_days=0. Both numbers now come from THIS row, so they
//     cannot disagree, and `>= 1` means a user whose live streak is already 0
//     is never told they have one to protect.
//
//  2. UNBOUNDED "RECENTLY". The `recent_pr_exercise` title branch had NO
//     recency check at all. The field comes from
//     ai_snapshot_builder._prTimelineSummary (the rule; the stored-flag walk was removed in 4e-i-b3-ii-a), which scans every exlog row
//     ever with no date cutoff — so "recently" could mean months ago. Removed
//     rather than date-bounded: `pr-detection` is a separate cron with a
//     correct 20-minute lookback that already owns "you just hit a PR" in real
//     time, so a second, later surface celebrating the same event is redundant
//     even when correctly bounded.
//
// Deno source, not runnable under `flutter test` — this is a source-grep
// contract (presence/absence + ordering). Its SoT registry entry carries
// `presence_only: true` for that reason rather than a fabricated
// behavioral_test_path.
//
// COMMENTS ARE STRIPPED FIRST, and that is load-bearing here, not boilerplate:
// the fix's own comments deliberately name `recentPR` and `recent_pr_exercise`
// to explain what was removed and why. An un-stripped absent-grep would match
// the explanation and pass while the code was broken — or fail while the code
// was right. Per feedback_source_grep_strip_comments_first.md.
//
// Run: flutter test test/contracts/streak_guardian_eligibility_test.dart

import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

String _strip(String src) => src
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .replaceAll(RegExp(r'(?<!:)//[^\n]*'), '');

void main() {
  late String src;
  late String raw;
  late String messageSrc;

  setUpAll(() {
    raw = File('supabase/functions/streak-guardian/index.ts').readAsStringSync();
    src = _strip(raw);
    // cron-ai-removal batch (2026-09-16): the entire streakDays/weight
    // if-chain this file's "root cause 2" group pins was extracted out of
    // index.ts into a sibling file, message.ts (pickStreakMessage) —
    // read separately so those assertions can target where the chain
    // actually lives now.
    messageSrc = _strip(
        File('supabase/functions/streak-guardian/message.ts').readAsStringSync());
  });

  group('root cause 1 — one row gates the send AND supplies the copy', () {
    test('eligibility SELECTS current_streak_days, not just weeks', () {
      expect(
        // OI-538 Landing 4a: the row also supplies `last_workout_date` (the
        // freshness guard, `_shared/streak_fresh.ts`).
        // OI-598 (2026-12-16): `current_streak_weeks` left the select with the
        // weeks gate; the days number is the whole rule now.
        RegExp(r'\.select\(\s*"user_id,\s*'
                r'current_streak_days,\s*last_workout_date"\s*\)')
            .hasMatch(src),
        isTrue,
        reason: 'the number quoted in the copy must be fetched by the query '
            'that chose the recipient.',
      );
    });

    test('eligibility GATES on current_streak_days >= STREAK_RISK_MIN_DAYS', () {
      // Selecting it is not enough — without the gate a live-0 user is still
      // chosen and still told to protect a streak. OI-598 (founder
      // 2026-12-16): the gate is the app's coach-card rule, a 7-day live
      // streak (`_shared/streak_risk.ts`), which also excludes 0.
      expect(
        RegExp(r'\.gte\(\s*"current_streak_days"\s*,\s*STREAK_RISK_MIN_DAYS\s*\)')
            .hasMatch(src),
        isTrue,
        reason: 'THE FOUNDER CASE: current_streak_days=0 must not be eligible.',
      );
      expect(
        RegExp(r'import\s*\{\s*STREAK_RISK_MIN_DAYS,\s*streakRiskEligible\s*\}\s*'
                r'from\s*"\.\./_shared/streak_risk\.ts"')
            .hasMatch(src),
        isTrue,
      );
    });

    test('the weeks gate is gone: weeks never decide who is warned (OI-598)', () {
      // Replaces "the weeks gate survives": the push needed 2+ finished
      // weeks while the app's card needed 3+, and both left out new users.
      expect(src.contains('current_streak_weeks'), isFalse);
    });

    test('streakDays reads from the user_progress row, NOT the snapshot', () {
      expect(
        RegExp(r'const\s+streakDays\s*=\s*user\.current_streak_days')
            .hasMatch(src),
        isTrue,
        reason: 'reading it from `snap` is the two-cache drift itself.',
      );
      expect(
        RegExp(r'streakDays\s*=\s*\(?\s*snap[?.]').hasMatch(src),
        isFalse,
        reason: 'the snapshot must not be the source for this number again.',
      );
    });

    test('no weeks*7 fallback re-derives the contradiction', () {
      // `.gte("current_streak_days", 1)` means SQL already excluded NULL (NULL
      // fails `>=`), so a fallback would be unreachable today AND would
      // silently restore the exact two-source contradiction if that gate were
      // ever loosened. The guarantee lives in the query.
      expect(
        RegExp(r'streakDays\s*=.*\?\?\s*\w*[wW]eeks\s*\*\s*7').hasMatch(src),
        isFalse,
      );
    });
  });

  group('root cause 2 — the unbounded PR branch is gone from every surface',
      () {
    test('no recentPR identifier survives anywhere in the code', () {
      // Check both files: the milestone/weight chain this identifier used
      // to live beside moved to message.ts in the cron-ai-removal batch,
      // so a forbidden pattern could in principle have followed it there.
      for (final s in [src, messageSrc]) {
        expect(
          s.contains('recentPR'),
          isFalse,
          reason: 'both the declaration and the title branch are removed.',
        );
      }
    });

    test('the "You hit a PR recently!" title is gone', () {
      expect(src.contains('You hit a PR recently'), isFalse);
      expect(messageSrc.contains('You hit a PR recently'), isFalse);
    });

    test('recent_pr_exercise is NOT handed to Gemini', () {
      // The load-bearing second half. Dropping it from the title alone would
      // not have been enough: the model writes the body independently and
      // would happily narrate the same unbounded, possibly months-old PR into
      // the copy. The model can only say what it is given. (Doubly moot
      // since cron-ai-removal: streak-guardian no longer calls Gemini at
      // all — but the negative assertion still stands on its own merits.)
      expect(
        src.contains('recent_pr_exercise'),
        isFalse,
        reason: 'this is how the contradiction reached the phone even with a '
            'different title.',
      );
      expect(messageSrc.contains('recent_pr_exercise'), isFalse);
    });

    test('the surviving arms of the else-if chain still exist', () {
      // Removing a branch from the MIDDLE of an else-if chain is exactly where
      // a stray brace silently re-nests everything after it. Pin the arms
      // that must remain reachable.
      //
      // cron-ai-removal batch (2026-09-16): the whole chain moved from
      // index.ts's else-if ladder into message.ts's pickStreakMessage as a
      // sequence of early-return `if`s — check messageSrc, not src.
      expect(messageSrc.contains('milestone!'), isTrue);
      expect(messageSrc.contains('Almost at your goal weight!'), isTrue);
    });

    test('braces and parens balance — the chain was not broken by the removal',
        () {
      // Cheap structural proof for a Deno file no Dart test can execute.
      // Check both files: index.ts still exists as its own compilation
      // unit, and message.ts is where the actual chain lives now.
      int net(String s, String open, String close) =>
          s.split(open).length - s.split(close).length;
      expect(net(src, '{', '}'), 0, reason: 'unbalanced braces in index.ts');
      expect(net(src, '(', ')'), 0, reason: 'unbalanced parens in index.ts');
      expect(net(messageSrc, '{', '}'), 0,
          reason: 'unbalanced braces in message.ts');
      expect(net(messageSrc, '(', ')'), 0,
          reason: 'unbalanced parens in message.ts');
    });
  });

  test('the fix is attributed in-source for the next reader', () {
    // Against the RAW text — the citation lives in a comment by design.
    expect(raw.contains('e3b9d7'), isTrue);
  });
}
