---
branch: coach-one-rule-b3f
date: 2026-12-17
blast_radius: platform
review_rounds: 4
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/337815f99-review.md
---

# Plan-review record — coach one-rule Batch 3, PR 2a (OI-604 part 1: the logSet tool and Train)

Plan: `docs/plans/coach-one-rule-batch3.md`, Unit F, the PR 2a scope (the pure rule, the Train live and flag-off
validators, the edit sheet, `addSet`, the server port and the `logSet` tool, the `tool:logSet` registry row). The plan
file is on branch `coach-one-rule-b3` (PR #548) and reaches `main` with it. Rule 25. Execution mode: inline, one
worktree, PR #549. An Edge Function changes bytes (`ai-proxy` bundles the tool), so L-tier. Not catastrophic
(platform). No schema change. OI-604 stays OPEN: the coach's doors on the device and the name rules are PR 2b.

## Founder direction (chat)

- 2026-12-16: the coordinator accepts a B-pass once every finding is terminal and CI is green, then merges; reviews
  are still written by independent seats.
- 2026-12-17: routine merges and deploys of this programme need no separate go.
- The limits were asked in chat on 2026-12-17 and built as recommended, changeable later: reps 1 to 60, weight up to
  500 kg, at most 20 sets, the same at every door.

## Review arc (context-blind Sonnet seats, read-only, every claim checked against the code)

- **Whole-plan rounds 1 and 2**: round 2 found this unit's design still open, so it left the first PR of the batch.
- **Section round 1**: 6 P1, 4 P2, all taken (one pure rule with a null-type meaning; a `superRefine` in place of
  per-field maximums so the declaration and the frozen goldens do not change; the edit sheet checks a changed box only).
- **Section round 2**: not converged, on three points that all sit in the coach doors and the names (the Template
  Builder cap, the tag draft's input set, the coach sheet's type). Nothing material on the Train doors or the tool.
- **Section round 3**: not converged, again only on the coach doors and the names (four P1). Nothing material on the
  Train doors or the tool. Per §4.12.1 the unit was split: THIS PR is the piece two consecutive rounds left without a
  P0 or P1; the rest is PR 2b, which converged in section round 4 and carries its own record.

## Ground truth

OI-604 was re-read on `main` before planning. At build time the registry test corrected two plan details: the
validators call `logSetBoundsError` itself (a `pinned` row needs the app symbol on two code lines), and the OI's
Surfaces line drops `tool:logSet` in the commit that pins its row.

## B-pass

B-pass ran 2026-12-17 on `337815f99` after CI was green (fresh Sonnet seat, 33 mutants in its own scratch copies): 6
findings (0 P0, 0 P1, 2 P2, 4 P3), 0 false alarms; review `docs/reviews/337815f99-review.md`. The seat confirmed the
Dart rule and the TS port agree on every fixture row and on its own edge inputs, and that the tool's emitted
declaration is byte-identical to `main`. All 6 are terminal in commit `4708eb481`: 4 fixed with tests (eight mutants
re-run, each red), 1 verified clean, 1 tracked by the OI this PR leaves open; the pre-existing gap behind finding 2
(the tool has no duration field) is filed as OI-693. Accepted by the coordinator under the founder's delegation.
