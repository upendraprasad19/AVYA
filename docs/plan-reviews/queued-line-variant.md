---
branch: queued-line-variant
plan: docs/plan-reviews/queued-line-variant.md
blast_radius: account
review_rounds: 0
ground_truth_verified: false
verdict: pending
---

# Plan v2: a queued sentence the Coach words itself is settled too (diagnose 9d2c7f)

- **Execution mode (decided at start, §4.12.7):** INLINE in this worktree; reviews and the B-pass are context-blind subagents.
- **Tier:** M (`lib/features/ai_coach` is not an S path; `docs/blast_radius.yaml` grades it `account`). Plan review x2, B-pass, record.
- **Founder go:** 2026-12-08, after the web check of OI-663 ("ok" to: rewrite any sentence that starts "Queued. Tap APPLY" or "Tap APPLY below" up to its full stop; app only). Round 1 removed the "Tap APPLY below" half (finding 3 below); the founder is told in the report.
- **Round 1 (one reviewer, on v1, CI green on `c04a4a6b8`) said NOT CONVERGED:** three material findings, three minor. All folded in v2:
  1. MATERIAL: a full stop followed by a closing quote or bracket did not end the sentence, so the span swallowed the next sentence. Now `.`, `!`, `?` plus any closers `)]}"'` and the curly closing quotes, then a space or the end.
  2. MATERIAL: `**Queued.** Tap APPLY on the card.` left a stray `**` (the bubble renders `**x**` as an accent, so an unpaired `**` shows as text), and a test pinned it. Now a span that holds an ODD number of emphasis runs takes the run next to it along (before it, else after it), never past the previous span. This also changes two OI-654 expectations for prescribed sentences (`**Queued.** Tap APPLY  to log it.` reads `Applied.`, was `**Applied.`); a wrapped sentence (`**<sentence>**`) stays bold as before.
  3. MATERIAL: the lead-in "Tap APPLY below" matched prompt wording that has no card of its own ("Not in my data yet. Tap APPLY below if its card is up."), and an unlinked reply then read "That card is no longer open." Removed. Its one prescribed sentence stays in the closed list. Both live self-worded rows start "Queued. Tap APPLY".
  4. MINOR: sentence starts. Now: the start of the text, after a line break, or when the nearest character before it is not a letter, a digit, a comma or a semicolon (so a bullet, an emoji, a dash, an opening quote or bracket are starts). Lead-ins "Queued! Tap APPLY" and "Queued, tap APPLY" added.
  5. MINOR: a sentence ended by the end of the text no longer takes trailing whitespace.
  6. MINOR: "e.g." stated as a limit beside "approx.".
  Tests the reviewer found missing are added (`?`, the comma after the lead-in, the exact 160 boundary, the starts through the settled output, a lead-in over a line break). Mutants: 18, all red (three survived the first run and got a test each).

## 1. Ground truth

- Founder web check: "log 200 gms curd and 1.5 scopps whey", APPLY, sign out, sign in. Bubble: "Queued. Tap APPLY on the card to log the curd and whey." A dismissed card ("log mushrooms", reply "Queued. Tap APPLY to log it.") read "Dismissed."
- Live read (project `dedsavbjuwgarrhphgnl`, read-only): the curd row's queued `tool_calls` element holds `outcome: applied`, the mushrooms row `dismissed`. So OI-663 (cloud record, restore link) worked.
- READER: `lib/features/ai_coach/services/queued_line_settlement.dart` `findQueuedSpans` matches only the six sentences of `queuedApplyLines` (a port of `write_claim_detector.ts` `QUEUED_LINES`). `settledReplyText` returns the text untouched when no span is found. The curd sentence is not one of the six.
- WRITER: the reply is the model's text, stored as is (`CoachInteractionRepository.updateInteractionWithResponse`); `write_claim_prompt.ts` asks for the prescribed words but cannot force them.
- Live sample: 5 rows hold a queued tool call. 2 use a prescribed APPLY sentence, 2 are self-worded ("Queued. Tap APPLY on the card to log the curd and whey.", "Queued. Tap APPLY to confirm the goal switch to cutting."), 1 is the legacy SKIP line (a different card, not covered by OI-654 either).
- Bug history: `5e8b3a` (OI-654) built the closed list; its round 1 review found the list incomplete and the list was completed. This is the same gap from the other side: text the model words itself. Not otherwise diagnosed.

## 2. The fix (render-time only; nothing stored changes)

In `findQueuedSpans`, beside the exact sentences:

1. `queuedApplyLeadIns = ['queued. tap apply', 'queued! tap apply', 'queued, tap apply']` (lower case, in the normalised form the function already builds).
2. START (`_variantSentenceEnd`): the start of the text, after a line break, or when the nearest character before the lead-in (spaces skipped) is not a letter, a digit, a comma or a semicolon. The character after the lead-in must be a space, a sentence ender, a comma or the end.
3. END: the sentence's `.`, `!` or `?` with any closing quote or bracket right after it, when a space or the end of the text follows (so "1.5 scoops" does not end it); or up to a line break (kept); or the end of the text without trailing whitespace. 160 normalised characters or more from the lead-in without an end: no match.
4. Spans are sorted by start; of two with one start the SHORTER wins, so a prescribed sentence keeps exactly the span it had. Overlaps keep the earlier span (as before).
5. `_overUnpairedEmphasis`, for EVERY span (prescribed too): an odd number of emphasis runs inside the span widens it over the run next to it (before, else after), never past the end of the previous span.
6. `_settledWord`, `intentFactOf`, `settledReplyText`, the kill switch `disable_queued_line_settle` and the pre-filter (`apply` must be in the text) are unchanged. Every lead-in holds "apply".

No server change: `write_claim_detector.ts` is telemetry and rewrites nothing; rule 25 does not apply (no number or rule the app shows is stated by the server here).

## 3. Behaviour for an unlinked reply

An unlinked reply (rows before OI-654, restored rows before OI-663) with a self-worded "Queued. Tap APPLY ..." sentence now reads "That card is no longer open." for that sentence, as a prescribed one already does. That sentence claims a card of its own reply, so the line is true once no card is live.

## 4. Stated limits

- An abbreviation with a full stop and a space inside the sentence ("approx. 200 g", "e.g. paneer") ends the span early and leaves the tail.
- A sentence of 160 characters or more is left as it is.
- A self-worded sentence that starts with no lead-in is not matched: "Tap APPLY below ...", "I've queued the curd below. Tap APPLY to log it.", "Queued — tap APPLY ...".
- A reply whose text before the lead-in ends in a letter or digit with no punctuation ("Meal 2 queued. Tap APPLY ...") is read as prose.

## 5. Tests

- `test/contracts/queued_line_settlement_rules_test.dart`, group "a self-worded queued sentence" (19 tests): the two live sentences; the `!` and `,` lead-ins; a decimal; `!`, `?` and a comma after the lead-in; closing quotes and brackets; a line break; a lead-in over a line break; the end of the text and trailing whitespace; thirteen sentence starts through the settled output; seven prose inputs left alone (two of them "Tap APPLY below"); a longer word; the exact 160 boundary; a live card; the prescribed spans unchanged and never widened; the emphasis cases (unpaired before, unpaired after, wrapped, paired inside, a run on each side, the floor).
- `test/ai_coach/queued_line_text_test.dart`: the founder's reproduction through `settledReplyText` (restored ref with `outcome: applied`), and a live card keeps the sentence.
- Mutation proof: 18 mutants, each red (listed in the diagnose doc).

## 6. Files

`lib/features/ai_coach/services/queued_line_settlement.dart`; the two test files; `docs/diagnoses/2026-12-08-coach-queued-line-self-worded-9d2c7f.md`; `lib/features/ai_coach/CLAUDE.md` (one sentence on the lead-in rule); `.claude/skills/debugging/bug-classes.md` if the class is new; this record.
