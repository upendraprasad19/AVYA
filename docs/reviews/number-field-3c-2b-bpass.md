---
reviewed_at: 2026-12-15T09:29:56+05:30
staged_against: 8a7535a6c
branch: number-field-3c-2b
blast_radius: account
reviewer: claude-sonnet-via-skill (context-blind adversarial B-pass, self-initiated, §4.3)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, function_exception_swallow]
findings_count: 4
verdict: accepted
verdict_note: 0 P0/P1/P2; three nits and one coverage gap, all folded and mutation-proven
---

# B-pass: the finish dialog's duration (PR 527, number-field 3c-2b)

The reviewer saw no conversation context. It reviewed `git diff origin/main...HEAD` at `8a7535a6c`, with CI green on that head (the plan-generator sweeps were out of scope). It ran 24 mutants in an archive copy and did not touch the worktree:
- 17 turned red;
- M3b (`duration ?? 0`) and M23 (no `trim()`) are equivalent mutants;
- M10 (padding back to 8) cannot be seen by a widget test: a TextField scrolls instead of overflowing. The fit was measured from the font file instead (diagnose doc);
- M1 (no dispose) is a leak that a widget test cannot observe;
- M13, M22 and M24 survived (Findings 3 and 4).

Checked and found clean:
- parity with the old dialog: blocked, scrollable, colours, the live re-check, the screen's `ref`;
- the `onComplete` → `pop` → `completeWorkout` order pin;
- controller dispose timing and the per-keystroke rebuild;
- a prefill the formatter would refuse (4-digit minutes, "05"), timers of 0 and 60005 s;
- the SoT cite `finishBlockedLine` 12-25.

## Finding 1 (nit): a stale line cite in a comment
- **file:line:** `lib/features/train/providers/train_provider.dart` (`completeWorkout` comment)
- **claim:** the comment cited `finish_dialog.dart:163` as the one caller. That was already stale on `main`.
- **fix:** it now names the caller (`_FinishDurationDialog`'s COMPLETE). One caller, confirmed by grep. The 3 SoT ranges after the added line are shifted +1 and their anchors re-read.
- **status:** fixed

## Finding 2 (nit): the disabled COMPLETE was explained by colour alone
- **fix:** a warn line `kFinishDurationInvalidMessage` ('Enter whole minutes and 0–59 seconds.') shows under the boxes while the duration is invalid. The dialog scrolls while it shows (the R7-01 rule), so it cannot overflow at 320 dp with a large font.
- **mutation:** removing the line makes 1 test red; the scroll rule ignoring it makes 1 red.
- **status:** fixed

## Finding 3 (nit): a "." in the boxes was unpinned (M13 survived)
- **fix:** a test types `12.` and `3.` and expects them refused.
- **mutation:** `maxDecimals` 0 to 1 makes 1 test red.
- **status:** fixed

## Finding 4 (coverage gap, already there on main): clearState and CONTINUE were unpinned (M22, M24 survived)
- **fix:** a test checks that COMPLETE clears the coach snapshot (`active_session` becomes null). Another checks that CONTINUE closes the dialog, completes nothing and applies nothing typed.
- **mutation:** removing `clearState()` makes 2 tests red; CONTINUE as a no-op makes 1 red.
- **status:** fixed

Every fold mutant was applied in place with an asserted single match and restored afterwards (`git diff` showed only the intended changes). Each failure was a test failure, not a compile error.

## Founder triage notes
None needed: no P0/P1/P2.

## Tuning entry
- **2026-12-15** - blast-radius account - 4 findings; 0 false_alarm; tuning: none (colour-only feedback and unpinned side effects of a handler fall under the existing guard-mirror and mutation lenses).
