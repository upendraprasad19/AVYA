---
reviewed_at: 2026-12-08T18:49:29+05:30
staged_against: 3c101f7aa
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, performance_in_build, unicode, test_mutation_survivors]
findings_count: 8
verdict: accepted
---

# Code Review (B-pass) - queued-line-variant (diagnose 9d2c7f)

One fresh, context-blind Sonnet reviewer, run in a scratch copy of the pure functions (no file of the tree edited). Diff reviewed: `origin/main...3c101f7aa`.

## Finding 1 - P2 - guard_without_its_mirror
- **file:line:** lib/features/ai_coach/services/queued_line_settlement.dart (`_variantSentenceEnd` END rule)
- **claim:** a full stop followed by an emoji or any non-space, non-closer character did not end the sentence, so the variant swallowed the next sentence (`...curd.\u{1F44D} Your protein is at 80 g today.` became the settled word alone).
- **status:** accepted, fixed: the END is the first sentence end whatever follows (`_endsSentence`); tests "the first sentence end, whatever follows it".

## Finding 2 - P2 - guard_without_its_mirror
- **claim:** a self-worded span that ended inside the sixth prescribed sentence dropped it (the prescribed span overlapped and was skipped), leaving "Review the details and tap APPLY to confirm." behind; the old code replaced it whole.
- **status:** accepted, fixed: a prescribed span that starts inside the span before it joins it; test "runs into a prescribed one is ONE stretch".

## Finding 3 - P3 - guard_without_its_mirror
- **claim:** "approx. 200 g" ends the span early and leaves "200 g curd." visible.
- **status:** accepted, fixed: an abbreviation list (approx, vs, no, eg, ie) and "a full stop followed by a space and a lower-case letter is not an end"; tests "not a sentence end".

## Finding 4 - P3 - unicode
- **claim:** a decomposed accent (U+0301) is not \p{L}, so "café Queued. ..." was read as a sentence start; non-Latin letters before the lead-in count as prose (same as English).
- **status:** accepted, fixed for the combining mark (\p{M} in the letter test); test "a decomposed accent". No RangeError, no length-changing lower-casing found.

## Finding 5 - lens 3 (performance in build)
- **claim:** none. 2k, 8k and 32k character inputs (many lead-ins, long emphasis runs, long variants, no ender) took 0-14 ms; the pre-filter still holds.
- **status:** verified clean (and a 20,000-input seeded fuzz now pins order, range and no-throw).

## Finding 6 - lens 1 (writer_reader_drift)
- **claim:** sot_registry cites of the file are all `1-9999`; the diagnose doc's cites matched. A self-worded sentence with another lead-in stays stale: stated in the doc, not a defect.
- **status:** verified clean; the cites were re-read after the final edit (123, 499).

## Finding 7 - P3 - test_mutation_survivors
- **claim:** surviving mutations: the sentence-ender clause after the lead-in, the closers set, \p{M}, emoji handling; no tests for findings 1 and 2.
- **status:** accepted, fixed: tests added for each; 33 mutants run over the three rounds, each red.

## Finding 8 - P3 - doc claims
- **claim:** the doc's "nineteen tests" and "eighteen mutants" looked high or unverified.
- **status:** accepted, fixed: the group counts 23 tests (counted), the mutant proof is restated as self-attested with the run list.

## Founder triage notes
Not applicable (agent-run review, all findings folded in the next commit).

## Tuning entry
- **2026-12-08** - blast-radius account - 8 findings; 0 false_alarm; tuning: none (the lens set caught real holes in an end-of-sentence rule; keep "mutate the end rule" as a prompt line for the next text-matching review).
