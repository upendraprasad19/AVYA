---
branch: queued-line-variant
plan: docs/plan-reviews/queued-line-variant.md
blast_radius: account
review_rounds: 0
ground_truth_verified: false
verdict: pending
---

# Plan v1: a queued sentence the Coach words itself is settled too (diagnose 9d2c7f)

- **Execution mode (decided at start, §4.12.7):** INLINE in this worktree; reviews and the B-pass are context-blind subagents.
- **Tier:** M (`lib/features/ai_coach` is not an S path; `docs/blast_radius.yaml` grades it `account`). Plan review x2, B-pass, record.
- **Founder go:** 2026-12-08, after the web check of OI-663 ("ok" to: rewrite any sentence that starts "Queued. Tap APPLY" or "Tap APPLY below" up to its full stop; app only).

## 1. Ground truth

- Founder web check: "log 200 gms curd and 1.5 scopps whey", APPLY, sign out, sign in. Bubble: "Queued. Tap APPLY on the card to log the curd and whey." A dismissed card ("log mushrooms", reply "Queued. Tap APPLY to log it.") read "Dismissed."
- Live read (project `dedsavbjuwgarrhphgnl`, read-only): the curd row's queued `tool_calls` element holds `outcome: applied`, the mushrooms row `dismissed`. So OI-663 (cloud record, restore link) worked.
- READER: `lib/features/ai_coach/services/queued_line_settlement.dart` `findQueuedSpans` matches only the six sentences of `queuedApplyLines` (a port of `write_claim_detector.ts` `QUEUED_LINES`). `settledReplyText` returns the text untouched when no span is found. The curd sentence is not one of the six.
- WRITER: the reply is the model's text, stored as is (`CoachInteractionRepository.updateInteractionWithResponse`); `write_claim_prompt.ts` asks for the prescribed words but cannot force them.
- Live sample: 5 rows hold a queued tool call. 2 use a prescribed APPLY sentence, 2 are self-worded ("Queued. Tap APPLY on the card to log the curd and whey.", "Queued. Tap APPLY to confirm the goal switch to cutting."), 1 is the legacy SKIP line (a different card, not covered by OI-654 either).
- Bug history: `5e8b3a` (OI-654) built the closed list; its round 1 review found the list incomplete and the list was completed. This is the same gap from the other side: text the model words itself. Not otherwise diagnosed.

## 2. The fix (render-time only; nothing stored changes)

In `findQueuedSpans`, beside the exact sentences:

1. `queuedApplyLeadIns = ['queued. tap apply', 'tap apply below']` (lower case, in the normalised form the function already builds).
2. A lead-in counts only at the START of a sentence: the start of the text, after a line break, or after `.`, `!`, `?` or `:` and a space. The character after the lead-in must be a space, a sentence ender, a comma or the end (not the start of a longer word).
3. The span runs to the END of that sentence: its `.`, `!` or `?` when a space or the end of the text follows (so "1.5 scoops" does not end it), or up to a line break (the break is kept), or the end of the text. Longer than 160 normalised characters: no match.
4. Spans are sorted by start; of two with one start the SHORTER wins, so a prescribed sentence keeps exactly the span it had. Overlaps keep the earlier span (as before).
5. `_settledWord`, `intentFactOf`, `settledReplyText`, the kill switch `disable_queued_line_settle` and the pre-filter (`apply` must be in the text) are unchanged. Both lead-ins hold "apply".

No server change: `write_claim_detector.ts` is telemetry and rewrites nothing; rule 25 does not apply (no number or rule the app shows is stated by the server here).

## 3. Behaviour for an unlinked reply

An unlinked reply (rows before OI-654, restored rows before OI-663) with a self-worded queued sentence now reads "That card is no longer open." for that sentence, as a prescribed one already does. A coach sentence that begins "Tap APPLY below ..." with no card at all would read the same; the sentence-start rule keeps prose in the middle of a sentence untouched.

## 4. Stated limits

- An abbreviation with a full stop and a space inside the sentence ("approx. 200 g") ends the span early.
- A sentence past 160 characters is left as it is.
- A self-worded sentence that starts with neither lead-in is not matched ("I've queued it, tap APPLY when ready.").

## 5. Tests

- `test/contracts/queued_line_settlement_rules_test.dart`, group "a self-worded queued sentence": the two live sentences; a decimal; a sentence that begins like a prescribed one; markdown and a line break; the end of the text; prose in the middle of a sentence; sentence starts after `:`, `!` and a line break; a longer word; the length bound; a live card; the prescribed spans unchanged; a prescribed sentence never widened.
- `test/ai_coach/queued_line_text_test.dart`: the founder's reproduction through `settledReplyText` (restored ref with `outcome: applied`), and a live card keeps the sentence.
- Mutation proof: seven mutants, each red (listed in the diagnose doc).

## 6. Files

`lib/features/ai_coach/services/queued_line_settlement.dart`; the two test files; `docs/diagnoses/2026-12-08-coach-queued-line-self-worded-9d2c7f.md`; `lib/features/ai_coach/CLAUDE.md` (one sentence on the lead-in rule); `.claude/skills/debugging/bug-classes.md` if the class is new; this record.
