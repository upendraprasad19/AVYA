---
branch: coach-one-rule-b3f2
date: 2026-12-17
blast_radius: platform
review_rounds: 4
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/dd7ec5413-review.md
---

# Plan-review record — coach one-rule Batch 3, PR 2b (OI-604 part 2: the coach's device doors, names, the prompt types)

Plan: `docs/plans/coach-one-rule-batch3.md`, Unit F, the PR 2b scope (the coach Log workout sheet, the dispatcher's
`log_set` branch, the tag draft; the one name rule in the app and both coach tools; the tag instructions' logging
types; the remaining registry rows; the OI-604 close). Rule 25. Execution mode: inline, one worktree, PR #551. Two Edge
Functions change bytes (`ai-proxy`, `ai-media-proxy`), so L-tier. Not catastrophic (platform). No schema change.

## Founder direction (chat)

- 2026-12-16: the coordinator accepts a B-pass once every finding is terminal and CI is green, then merges; reviews
  are still written by independent seats.
- 2026-12-17: routine merges and deploys of this programme need no separate go.
- The limits were asked in chat on 2026-12-17 and built as recommended, changeable later: reps 1 to 60, weight up to
  500 kg, at most 20 sets, the same at every door.

## Review arc (context-blind Sonnet seats, read-only, every claim checked against the code)

- **Section rounds 1 to 3** (with PR 2a): rounds 2 and 3 did not converge, each time only on this PR's scope (the
  Template Builder's cap against stored longer names, the tag draft's input set, the type the coach sheet passes), so
  the unit was split per §4.12.1 and PR 2a shipped first (#549).
- **Section round 4** (this scope alone): converged, no P0 or P1; its P2 points were written into the plan (the row
  index the card names, the builder's trimmed comparison, the prefill past the rule shown on open).

## Ground truth

OI-604 was re-read on `main` before planning. At build time: the tool-text table holds the NEW text in the tool file
and maps back to the old one with the switch off (the plan worded it the other way round; the served texts are as
planned); the Template Builder screen sits at the 800-line gate, so its two pure helpers live in
`lib/core/services/template_names.dart`; the first CI run failed on one older create-sheet test that expected a
silent stop on a blank name (rewritten to the stated behaviour).

## B-pass

B-pass ran 2026-12-17 on `dd7ec5413` after CI was green (fresh Sonnet seat, 11 mutants in its own clone, all 65536
UTF-16 units run through Dart `trim()` and the port's `dartTrim` with identical results, the two tools' emitted
declarations diffed against `main`): 5 findings (0 P0, 0 P1, 2 P2, 3 P3), 0 false alarms; review
`docs/reviews/dd7ec5413-review.md`. All 5 are terminal in commit `f18b258c2`: 4 fixed with tests (the rule and its
port gained the lower bound of 1 set; the draft is checked with no type, since the writer resolves the type from the
library; CONFIRM needs an exercise it would write; a registry row for the chat prompt; eight mutants re-run, each
red), 1 pre-existing gap filed as OI-694. Accepted by the coordinator under the founder's delegation.
