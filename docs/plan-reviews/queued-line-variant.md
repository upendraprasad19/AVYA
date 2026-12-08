---
branch: queued-line-variant
plan: docs/plan-reviews/queued-line-variant.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: pending
bpass: pending
bpass_review: docs/reviews/queued-line-variant-bpass.md
---

# Plan v6: a queued sentence the Coach words itself is settled too (diagnose 9d2c7f)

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
- **Round 2 (one reviewer, on v2, CI green on `3c101f7aa`) said NOT CONVERGED, and the B-pass (a second, independent reviewer, same HEAD) found two more:** both reviewers found that the sentence-END rule kept opening holes (each fold of round 1 opened one). Folded in v3 by replacing the rule, not patching it:
  7. (round 2 MATERIAL) the emphasis widening counted `_`, a backtick and a lone `*` as pair tokens, so `**Queued. Tap APPLY to log_meal.**` left a stray `**`. Now only the tokens the bubble renders in pairs count: `**`, `!!`, `++` (`_overUnpairedToken`).
  8. (round 2 MATERIAL) `!` ends a sentence but `!!` is a token, so `!!Queued. Tap APPLY on the card.!!` lost half its wrapper. A run of one ender character ("...", `!!`) is never an end; the widening now covers `!!` and `++`.
  9. (B-pass P2) a full stop followed by an emoji or any non-space character did not end the sentence, so the span swallowed the next one (`...curd.👍 Your protein is at 80 g today.`). The END is now the FIRST `.`, `!` or `?` that ends a sentence, whatever follows. Not an end: one directly followed by a letter or digit ("1.5", "p.m"), one inside a run of the same character, a `.` after `approx`, `vs`, `no`, `eg`, `ie`, a `.` followed by a space and a lower-case letter ("e.g. paneer", "p.m. today"). A closing bracket or quote is taken after the end only when it was opened INSIDE the span; one opened before the lead-in keeps its closer (`He said "Queued. Tap APPLY to go." Then left.` reads `He said "Applied." Then left.`); a closing bracket with no opener inside ends the span (kept). `?!` and `!?` are one end.
  10. (B-pass P2) a self-worded span that ended inside the sixth prescribed sentence dropped it and left its tail. A PRESCRIBED span that starts inside the span before it now joins it (union). A self-worded span never widens the one before it.
  11. (B-pass P3, round 2 MINOR) `\p{M}` added to the letter test (a decomposed accent is a letter); "approx.", "e.g.", "p.m.", an ellipsis are no longer listed limits (handled), the plan's §5 test count corrected (23 in the group, was claimed 19).
  Added tests: the first-end rule, the abbreviation list, brackets opened before the lead-in, the union, `?` and `?!`, the pair tokens, and a 20,000-input seeded fuzz (spans ordered, apart, in range; no throw). Mutants: each red once its test was added (`?` as an ender and one bracket case survived a first run and got a test each).

- **Round 3 (one reviewer, on v3 at `e0c46404b`, CI green) said NOT CONVERGED again** (two material, two minor): a run of one ender character was never an end, so `...curd!! Your protein is 80 g.` and `...curd... Your protein` lost the next sentence; the look-ahead read the normalised copy (`*` stripped), so `curd.**Next bold** rest` was swallowed; `(approx. 200 g).` and a straight apostrophe closer left tails. Per §4.12.1 and `feedback_remove_mechanism_when_rounds_chase_its_symptoms`: three rounds in a row each found a hole in the END rule that the previous fold opened, so the clever parts were REMOVED, not patched. v4 END rule (the whole rule): the first `.`, `!`, `?`, `\u2026`, `\u3002` or `\u0964` WITH the rest of its run, except a lone `.` between two digits and the `!!` that opens an accent token. No abbreviation list, no look at the next word, no letter-after rule. The price is a stale tail after "approx. 200 g" / "e.g." (stated); the next sentence is never taken (fuzz-pinned: 60,000 seeded inputs, plus the reviewers' 300,000 and 400,000).

- **Round 4 (one reviewer, on v4 at `a8653b7ed`) said NOT CONVERGED on ONE P2 and three P3s; every earlier finding verified safe (old vs new on the six prescribed sentences: 0 differences apart from the intended cleanup over about 6x12x12x9 combinations; 1.5M fuzz cases: no throw, spans ordered and in range; 32k-character inputs 0.4 s at worst).** P2: a queued sentence ended by an emoji or a dash instead of a full stop swallowed the next sentence (`...log it 👍 Next sentence here.`). Folded in v5 in the SAFE direction (ending earlier, never later): an emoji (surrogate pair) or a symbol U+2600-27BF ends the span and is taken; a dash with a space before it ends the span and is kept. P3: `\r`, U+2028 and U+2029 count as line breaks (U+0085 is not whitespace to the normaliser, so it is not one); tests added for a number then a full stop at the end of the text (the reviewer found a RangeError mutant no test caught), `5.5.5`, and a closer with no opener after a space. Not folded, stated as limits: a text smiley (`:D`, `:)`) as the terminator, an unclosed `!!` opener, `***x***`, a `.` right after a closing `!!`. 11 new mutants, all red.

- **Round 5 (one reviewer, on the v5 delta at `e347f5535`) said NOT CONVERGED on one P2 and two P3s (500,000 fuzz cases: no throw, no overlap; the six prescribed sentences untouched; hyphen-minus is not a dash end):** the emoji branch took exactly one UTF-16 pair, so a multi-part emoji inside an accent token (`**👍🏽**`, a flag, `**✔️**`, a ZWJ family) left a stray `**` or a stray variation selector; a lone high surrogate took the next unit blindly. Folded in v6: after an emoji or symbol the span takes the WHOLE run of emoji parts (`_isPictographUnit`: any surrogate, U+FE0E, U+FE0F, U+200D, U+2600-27BF); a lone high surrogate then takes only itself. Tests: modifier, flag, both variation selectors, ZWJ family, the range ends U+2600 and U+27BF, U+25FF and U+2800 outside, a lone surrogate, hyphen-minus. 10 new mutants, all red (one survived the first run, the text variation selector, and got a case). Stated limit: an emoji followed by a full stop reads `Applied..`.

- **Round 5 (one reviewer, on the v5 delta at `e347f5535`) said NOT CONVERGED on one P2 and two P3s (500,000 fuzz cases: no throw, no overlap; the six prescribed sentences untouched; hyphen-minus is not a dash end):** the emoji branch took exactly one UTF-16 pair, so a multi-part emoji inside an accent token (`**👍🏽**`, a flag, `**✔️**`, a ZWJ family) left a stray `**` or a stray variation selector; a lone high surrogate took the next unit blindly. Folded in v6: after an emoji or symbol the span takes the WHOLE run of emoji parts (`_isPictographUnit`: any surrogate, U+FE0E, U+FE0F, U+200D, U+2600-27BF); a lone high surrogate then takes only itself. Tests: modifier, flag, both variation selectors, ZWJ family, the range ends U+2600 and U+27BF, U+25FF and U+2800 outside, a lone surrogate, hyphen-minus. 10 new mutants, all red (one survived the first run, the text variation selector, and got a case). Stated limit: an emoji followed by a full stop reads `Applied..`.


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
3. END (`_variantSentenceEnd`, `_isDecimalPoint`, `_opensPairToken`): the FIRST `.`, `!`, `?`, `\u2026`, `\u3002` or `\u0964`, together with the rest of its run (`...`, `!!`, `?!`, `!?`), whatever follows (a stale tail is better than a lost sentence). Not an end: a lone `.` between two digits, and the `!!` that opens an accent token (a space before it, a non-space after it). A closing bracket or quote right after the end is taken only when opened inside the span. Also an end: an emoji (taken), a symbol U+2600-27BF (taken), a dash with a space before it (kept), any line-break character (`\n`, `\r`, U+2028, U+2029; kept), a line break (kept), a closing bracket with no opener inside the span (kept), the end of the text (trailing whitespace is not taken). 160 normalised characters or more from the lead-in without an end: no match.
4. Spans are sorted by start; of two with one start the SHORTER wins, so a prescribed sentence keeps exactly the span it had. Overlaps keep the earlier span (as before).
5. `_overUnpairedToken`, for EVERY span (prescribed too): an odd number of `**`, `!!` or `++` inside the span widens it over that token next to it (before, else after), never past the neighbouring spans. A prescribed span that starts inside the span before it joins it.
6. `_settledWord`, `intentFactOf`, `settledReplyText`, the kill switch `disable_queued_line_settle` and the pre-filter (`apply` must be in the text) are unchanged. Every lead-in holds "apply".

No server change: `write_claim_detector.ts` is telemetry and rewrites nothing; rule 25 does not apply (no number or rule the app shows is stated by the server here).

## 3. Behaviour for an unlinked reply

An unlinked reply (rows before OI-654, restored rows before OI-663) with a self-worded "Queued. Tap APPLY ..." sentence now reads "That card is no longer open." for that sentence, as a prescribed one already does. That sentence claims a card of its own reply, so the line is true once no card is live.

## 4. Stated limits

- A sentence of 160 characters or more is left as it is.
- A self-worded sentence that starts with no lead-in is not matched: "Tap APPLY below ...", "I've queued the curd below. Tap APPLY to log it.", "Queued \u2014 tap APPLY ...", `!!Queued.!! Tap APPLY ...` (the server's normaliser strips only `*`, `_` and the backtick).
- A reply whose text before the lead-in ends in a letter or digit with no punctuation ("Meal 2 queued. Tap APPLY ...", `**Note** Queued. ...`, a Hindi word before it) is read as prose.
- The span ends at the FIRST end, so a stale tail stays after an abbreviation or a closing bracket: `...log approx. 200 g curd.` reads `Applied. 200 g curd.`, `...e.g. paneer.` reads `Applied.g. paneer.`, `(approx. 200 g).` leaves `200 g).`. The next sentence is never taken.
- A second lead-in inside the first span (`Queued. Tap APPLY Queued. Tap APPLY to log.`) leaves its tail (a variant never widens the one before it).
- A text smiley (`:D`, `:)`) or an unclosed `!!` opener as the terminator does not end the span: the next sentence is taken up to its first end (an emoji, a symbol, a spaced dash, a full stop or a line break all end it). `***x***` leaves a single `*`; a `.` right after a closing `!!` stays.
- A first end followed directly by a non-space character ends the span there and what follows stays (`...curd.\u{1F44D} Your protein ...`).

## 5. Tests

- `test/contracts/queued_line_settlement_rules_test.dart`, group "a self-worded queued sentence" (31 tests): the two live sentences; the `!` and `,` lead-ins; a decimal; `!`, `?`, `?!` and a comma after the lead-in; the first sentence end whatever follows; an emoji, a symbol or a spaced dash as the terminator; every line-break character; a number then a full stop at the end of the text; a stale tail after an abbreviation; runs of enders (`!!`, `??`, `...`, `\u2026`, `\u3002`, `\u0964`) and `.**`; the `!!` opener; a digit then a full stop; closing quotes and brackets, opened before or inside the span; a self-worded span that runs into a prescribed one; a prescribed span never widened by a longer self-worded one; a line break; a lead-in over a line break; the end of the text and trailing whitespace; thirteen sentence starts through the settled output; seven prose inputs left alone; a decomposed accent; a longer word; the exact 160 boundary; a live card; the prescribed spans unchanged; the pair-token cases (`**`, `!!`, `++`, `_`, a backtick, a lone `*`). Plus a 60,000-input seeded fuzz (spans ordered, apart, in range; the settle never throws).
- `test/ai_coach/queued_line_text_test.dart`: the founder's reproduction through `settledReplyText` (restored ref with `outcome: applied`), and a live card keeps the sentence.
- Mutation proof (self-attested): 57 mutants of the v4, v5 and v6 code, every one red except two EQUIVALENT ones (the `n[k + 2] != '!'` clause of the `!!` opener, and the pair-token ceiling: a span always starts on a letter, so a token can never overlap the next span); listed in the diagnose doc.

## 6. Files

`lib/features/ai_coach/services/queued_line_settlement.dart`; the two test files; `docs/diagnoses/2026-12-08-coach-queued-line-self-worded-9d2c7f.md`; `lib/features/ai_coach/CLAUDE.md` (one sentence on the lead-in rule); `.claude/skills/debugging/bug-classes.md` if the class is new; this record.
