---
branch: snackbar-persist-and-slot-delete-sync
blast_radius: account
review_rounds: 2
mechanical_only: false
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/snackbar-persist-bpass.md
tier: standard
date: 2026-12-11
---

# Plan review: `snackbar-persist-and-slot-delete-sync` (OI-676; OI-677 parked)

One unit: action snackbars obey their duration (six `persist: false` sites), a 30 s undo window in
`NutritionWriteService`, and the gate `check_snackbar_action_persist.dart`. Spec: diagnose
`docs/diagnoses/2026-12-11-snackbar-action-persist-5f1c9e.md`. OI-677 (web delete only after refresh)
was decided by the founder as not built now, so it is not part of this unit.

Execution mode: inline (one worktree, one unit).

## Review rounds (context-blind, `docs/agent_brief_preamble.md` read first)

| Round | Scope | Findings | Material | Result |
|---|---|---|---|---|
| 1 | PR 504 at `9025620ab`: SDK claim read from the pinned 3.41.4 source, missed sites, undo-window flows, gate scan edge cases | 1 P2 + 3 mechanical | 0 | converged; P2 fixed: the gate missed the `SnackBar.new(` spelling (regex, test, mutant 1 red) |
| 2 | the post-round-1 head `e97235833`, with the reviewer mutating the fix itself | 2 P2 + mechanical | 0 | converged; both P2 fixed: raw-string handling and `${...}` interpolation were unpinned (two fixtures, each mutant 1 red) |

Round 2 also recomputed the three registry ranges from their anchors and found them right; the B-pass later
found the other 14 cites of the same file still unshifted (fixed, see the B-pass file).

CI: green on `66df28e0` and again on `018b7c6f` (sweeps ran).
