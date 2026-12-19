---
branch: l4e1b2-twin-merge
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 7
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4e1b2-twin-merge-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4e-i-b2b, one stored spelling per exercise (OI-538, OI-567)

- **Scope of this merge:** `WorkoutWriteService.logExercise` stores the canonical spelling of the caller's exercise
  name (`storedExerciseNameFor` -> the pure `canonicalExerciseSpelling`: the one library, non-community, or own
  custom-exercise name equal under `exerciseNameKey`, raw; none or ambiguous -> the caller's name), so a coach log and
  a Train log of one known exercise keep one stored name and the push keys one cloud row. Kill switch
  `disable_exlog_canonical_name`. Also: the diagnose `4b8d2e` Live section (b2a-ii's deploy facts).
- **Not in this merge:** any cloud delete or twin merge (dropped, below); the unknown-name and mixed-build residuals
  (board row b2b-ii, OI-567 stays OPEN); b3, 4e-ii, 4e-iii, 4f.
- **Founder decisions:** ruling (c) one rule for coach, pushes and app; the board run autonomously with pushes,
  merges and deploys authorised; pre-launch, every account is a test account (CLAUDE.md 1).
- **Blast radius:** platform (`lib/core/services/sync_flags.dart`); `workout_write_service.dart` and
  `exercise_name_identity.dart` are account. Pipeline: plan review, the 4.12.8 gate loop, CI via `land_pr --ci-only`,
  B-pass, merge via `land_pr`. No migration, no deploy.
- **Execution mode (decided at batch start):** inline, one worktree (`l4e1b2-twin-merge`), fresh Sonnet reviewers per
  round.
- **Plan rounds (sections "4e-i-b2b normative spec, v1" to "4e-i-b2b v2.2"):** rounds 1 to 5 reviewed a device-side
  mechanism (v1 a sticky stored name; v1.2 to v1.4 a rename that queues a timed tombstone of the old spelling). Each
  round found a new P1: round 2 the exact-name readers (progression, e1RM) frozen on a coach spelling; rounds 3 to 5
  cross-device reach of the tombstone (the cloud key is a spelling every device writes and `completed_at` is a write
  time), round 5's two seats independently. The mechanism was REMOVED (v2: store the canonical spelling at the
  writer, no cloud delete). v2 round 1 (seats 11, 12): no P0; one P1 (the sticky step for unknown names froze a
  coach spelling against a retired library name) -> sticky removed (v2.1). v2 round 2 (seats 13, 14) on v2.1: no P0
  and no P1 from either seat; P2/P3 folded as v2.2 (the permanent old-spelling row of the one-time rename, community
  rows excluded, the custom predicate's two shapes, the raw-return fixture). Converged. `review_rounds: 7` counts the
  rounds of this branch's plan; the two that reviewed the final mechanism are v2 rounds 1 and 2.
- **Ground truth:** every cite re-read against the tree at `c0791d446`; the live count re-run read-only on
  `dedsavbjuwgarrhphgnl` (289 live rows, 8 accounts, 0 twin groups, 0 ids with outer spaces, 0 rows differing only by
  case from `exercise_library`); the bundled library checked (872 names, 0 outer spaces, 0 lowercase collisions);
  migration 155's `single_live` read in full.
