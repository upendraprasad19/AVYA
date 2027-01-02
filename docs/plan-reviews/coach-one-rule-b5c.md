---
branch: coach-one-rule-b5c
date: 2026-12-18
blast_radius: platform
review_rounds: 5
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/65c7ef288-review.md
---

# Plan-review record — coach one-rule Batch 5 PR 3 (OI-599)

Plan: `docs/plans/coach-one-rule-batch5.md` (section PR 3). Rule 25. Execution mode: inline, one worktree, PR #559.
Edge Function bytes change (`ai-proxy` is the one bundle that holds `suggestMeal.ts`), the food asset and the seed
version change, so L-tier. Not catastrophic (platform). No schema change; no migration is applied or committed (the
data change is a draft under `test/sql`).

## Founder direction (chat)

- 2026-12-16: the coordinator accepts a B-pass once every finding is terminal and CI is green, then merges; reviews
  are still written by independent seats.
- 2026-12-17: routine merges and deploys of this programme need no separate go.
- The two choices of OI-599 were asked in chat on 2026-12-17 with a recommendation and built as recommended,
  changeable later: (1a) the five foods are corrected in the food data; (1b) Low carb follows the app (no per-food
  carbs cap).
- NOT covered by any of the above, and not done: the correction of the five tags in the LIVE table. It needs the
  founder's own go (asked 2026-12-17 and 2026-12-18): OI-699.

## Plan review rounds (context-blind seats, each on the text the round before produced)

1. Round 1 (v1): NOT-CONVERGED. It re-measured the app and the coach over the 1,444 library rows (the plan's table
   confirmed) and found the existing tests the plan had not listed, and that an unapplied migration file may not be
   committed (now a draft under `test/sql`).
2. Round 2 (v2): NOT-CONVERGED. Patching one word list toward the other left holes from the opposite side ("Egg
   Hotdog" would have reached an eggetarian, "Tuna Egg Salad" would have left a pescatarian). The mechanism was
   replaced: ONE name rule, the union, with the pattern strings themselves in the fixture.
3. Round 3 (v3): NOT-CONVERGED. It built the rule and ran it over the 196 `is_veg: false` rows (0 differences) and
   about 300 further names; findings were list content (`basa` matched "Basanti Pulao": added words are whole
   words) and one missed test.
4. Round 4 (v4): one P1 (the wording of the algorithm: all three tests run on the rewritten name), the rest P2 / P3.
5. Round 5 (v5): CONVERGED. 0 P0, 0 P1. It rebuilt v5 and got 24 of 24 hand-row verdicts and 0 library changes.

Ground truth: every round measured against the asset rather than reading the plan's claims; the build repeated the
measurement (0 of 1,444 library rows change verdict against verdicts recorded from `main` before the first edit) and
read the live table read-only (1,431 rows, none with a missing tag, 196 with `is_veg = false`, the five rows present
under the derived ids).

## Build proof

- Golden first: `supabase/functions/_shared/testdata/suggest_meal_pre_oi599.json` (76 requests) was recorded from the
  untouched handler before any edit; the new switch reproduces it byte for byte (the B-pass seat confirmed the golden
  equals `origin/main`'s code).
- Gate loop: whole-project `flutter analyze --no-fatal-infos` 0 warnings and 0 errors; the pre-commit gates; the
  whole Deno suite (the six known port and permission files of this machine aside); `test/nutrition`,
  `test/features/nutrition`, `test/contracts`, `test/ai_coach`, `test/features/ai_coach`, `test/train`,
  `test/features/train`, `test/widgets` (one failure found there, an unclassified environment switch, fixed before
  the first commit). CI on the PR: green on `65c7ef288` before the review, with the plan-generator sweeps run.
- Mutation proof: 76 mutants before the review (74 red, 2 explained) and 10 in the fold (9 red, 1 equivalent), each
  applied once with a match count of 1 and restored (diagnose doc `b5c599`).
- The draft: a local docker rehearsal of 10 cases (a missing row, a row already corrected, a second run, the
  rollback) and a pin test.

## B-pass

`docs/reviews/65c7ef288-review.md`, an independent seat on the CI-green head, with 37 mutants of its own in its own
scratch copy. 5 findings (1 P2, 4 P3), all terminal: 4 fixed, 1 stated. The one that changes behaviour: with the
cap gone and a ranking by protein alone, a Low carb caller's five picks were protein shakes of 36 to 140 g carbs; a
Low carb plan now lists the picks at or under 25 g carbs first (a preference, never a filter) and keeps protein
powders out, and the note says so.

## Not done in this PR

The live table's five tags (OI-699, the founder's go). Until then the coach's vegan name check hides the five foods
from a vegan, as before this change.
