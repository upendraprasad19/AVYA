---
reviewed_at: 2026-12-14T12:01:00+05:30
staged_against: ca63d9465
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 3
verdict: accepted
verdict_note: self-triaged B-pass at account tier (advisory); all three findings closed in the fix commit on this branch.
---

# Code Review — ca63d9465 (PR 512, OI-686: invite message with a bold code, code fields accept a pasted message)

One fresh read-only seat on the committed diff of `b6001187c` (CI green on `ca63d9465`). The
seat ran no tests; its formatter claims are hand traces. No P0, P1 or P2.

## Finding 1 — P3 — writer_reader_drift (doc claim against code)
- **file:line:** `lib/features/profile/CLAUDE.md` row `referral_invite_message`; `lib/core/utils/referral_code_input.dart` doc comment of `ReferralCodeInputFormatter`
- **claim:** "text already in the field is never touched" is only half true: no code is read out of old text, but a paste that holds a code replaces the WHOLE field text with the code (old `hello` + pasted message gives the code alone).
- **verification:** test "the message ... at every caret of existing text" in `test/core/referral_code_input_test.dart` asserts exactly this result.
- **suggested-fix:** reword both texts; no code change (the replacement is the intended behaviour).
- **status:** accepted. Both texts reworded.

## Finding 2 — P3 — writer_reader_drift (inserted-lines sub-check)
- **file:line:** `docs/sot_registry.yaml:11505` (`apply_referral_sheet.dart`, `_submit`, `55-72`)
- **claim:** the new import moved `_submit` from 54 to 55; the range was not re-cited. The seat also saw three bare cites of `sign_in_screen.dart` (150, 167, 202) that the new import shifts and that already pointed at a closing brace on `main`.
- **verification:** `grep -n "_submit" lib/features/profile/screens/apply_referral_sheet.dart`; `git show b6001187c^:lib/features/auth/screens/sign_in_screen.dart | sed -n 150p`
- **suggested-fix:** re-cite from anchors.
- **status:** accepted. `_submit` re-cited 55-81 (the whole method); the three sign-in cites verified stale on the base (a `}`, `t.cancel();`, a `}`) and re-cited from their anchors: `ref.listen` 186 (two entries), the `isLoading` read in `build` 234.

## Finding 3 — P3 — guard_without_its_mirror (platform undo)
- **file:line:** `lib/core/utils/referral_code_input.dart` `formatEditUpdate`
- **claim:** UNVERIFIED by the seat. If a platform reports an undo as one text replacement, hand-typed `AVYA-6Z9LLH15 x` cleared and then undone arrives as one inserted stretch and is reduced to the code (the ` x` is lost, lower case uppercased). A valid code still results.
- **verification:** trace old `""`, new `AVYA-6Z9LLH15 x`.
- **suggested-fix:** none.
- **status:** accepted as recorded behaviour, no code change: the restored text is a code plus characters the server would refuse, and the result is the code the person typed. Written into the plan (section 7).

## Founder triage notes
Self-triaged (advisory at account tier). Not verified by this review or any test: real keyboards (Gboard, Samsung), whether WhatsApp's copy keeps the asterisks. Both are in the founder device check.

## Tuning entry
- **2026-12-14** - blast-radius account - 3 findings; 0 false_alarm; tuning: none. The inserted-lines sub-check again found cites that were stale on `main` before the diff (three bare cites pointing at a closing brace); compare the base text at the base cite before shifting.
