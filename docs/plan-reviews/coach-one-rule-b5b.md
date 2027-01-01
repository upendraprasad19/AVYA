---
branch: coach-one-rule-b5b
date: 2026-12-18
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/74024becc-review.md
---

# Plan-review record — coach one-rule Batch 5 PR 2 (OI-650)

Plan: `docs/plans/coach-one-rule-batch5.md` (section PR 2). Rule 25. Execution mode: inline, one worktree, PR #557.
Edge Function bytes change; `ai-proxy` is the one bundle whose behaviour changes (the only caller of `runToolLoop` and
`geminiChatWithTools`), so L-tier. Not catastrophic (platform). No schema change, no migration, no app code.

## Founder direction (chat)

- 2026-12-16: the coordinator accepts a B-pass once every finding is terminal and CI is green, then merges; reviews
  are still written by independent seats.
- 2026-12-17: routine merges and deploys of this programme need no separate go.
- The open choice of OI-650 (may a saved food below the protein cut ever be offered) was asked in chat on 2026-12-17
  with a recommendation and built as recommended, changeable later: at most one of five places goes to the user's
  best-ranked saved food.

## Plan review rounds (context-blind seats, each on the text the round before produced)

1. Round 1 (v1): NOT-CONVERGED. 4 P1, 5 P2, 3 P3, all taken into v2. The material ones: the founder's own failing
   message was not matched; "what do I have today" (a workout question) would have been forced; the fail-safe cost
   was understated (the fallback model was forced too) and its planned test would have passed for the wrong reason;
   the ai-proxy wiring had no test.
2. Round 2 (v2): NOT-CONVERGED. 2 P1, 5 P2, 4 P3, all taken into v3. The fail-safe set its isolate flag on any 400
   (now only after an unforced success). The classifier still forced wrong messages ("what should I eat tomorrow",
   "suggest a dinner for my wife"): rather than extend the deny list a third time, the mechanism was replaced by one
   grammar anchored at both ends (an unknown word is a "no"); the replacement was reviewed in round 3.
3. Round 3 (v3): CONVERGED. 0 P0, 0 P1; 4 P2 and several P3, all taken into the plan's "After round 3" section
   (a narrower core for "what can / do I eat", fixture rows for each mandatory "for <meal>", the decision computed
   into a const before the loop call so an existing windowed source pin keeps its window).

Ground truth: OI-650 was re-read on `main` before the plan (a fact-gathering seat, then the code read by the
coordinator); round 2 applied the change to a scratch copy and measured that exactly two existing tests change
expectation, which the build confirmed; every reviewer claim acted on was re-read in the code. One reviewer claim was
not acted on because it was wrong (a switch list in `docs/architecture/ai.md` that does not exist).

## Build proof

- Golden first: `supabase/functions/_shared/testdata/suggest_meal_pre_oi650.json` (27 requests) was recorded from the
  untouched handler before any edit; the new switch reproduces it byte for byte.
- Gate loop: whole-project `flutter analyze --no-fatal-infos` 0 warnings and 0 errors; the pre-commit gates; the
  whole Deno suite (the six known port-in-use files of this machine aside); `test/contracts`, `test/ai_coach`,
  `test/features/ai_coach`, `test/train`, `test/features/train`, `test/widgets`. CI on the PR: green on `74024becc`
  before the review (the plan-generator sweeps were out of scope for this diff and did not run).
- Mutation proof: 46 mutants before the review and 7 in the fold, each applied once with a match count of 1, each
  red, each restored (listed in the diagnose doc `b5b650`).

## B-pass

`docs/reviews/74024becc-review.md`, an independent seat on the CI-green head, with 58 mutants of its own in its own
scratch copy (3 real survivors became findings). 5 findings (2 P2, 3 P3), all terminal: 3 fixed, 2 stated. The one
that changes behaviour: a forced attempt that came back with no reply (an empty candidate,
`MALFORMED_FUNCTION_CALL`) was retried forced until the user got an apology; it is now re-sent once unforced.

## Not proven before the deploy

Nothing in the repo proves the model accepts `functionCallingConfig` mode `ANY` with `allowedFunctionNames`. The
fail-safe answers unforced on a plain HTTP 400 and on an empty reply, and two log lines say what happened
(`suggest_meal_forced=`, `forced_first_tool=applied|not_applied`). The first production meal ask settles it; the
removal of the switches and the fate of the isolate flag are OI-698.
