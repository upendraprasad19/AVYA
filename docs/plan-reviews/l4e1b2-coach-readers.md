---
branch: l4e1b2-coach-readers
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 5
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4e1b2-coach-readers-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4e-i-b2a-ii, the coach and the morning push read the app's PR rule (OI-538)

- **Scope of this merge:** the AI coach snapshot reads the app's ONE PR rule (`prFlagDetailsOf`), built once per
  `buildAiContext` (`_snapshotPrFlags` / `snapshotPrFlagsOf`; off or unreadable = today's code): the today / yesterday
  rows' `is_pr` by Hive key, `pr_timeline_summary` from the rule's flagged rows (feeding the top-level
  `recent_pr_exercise` / `recent_pr_weight`), and `exercise_history` over the matched name keys. A new
  `exercisePrRepsAtValue`. The free morning push names `pr_timeline_summary.recent_prs[0]` with its own text, dated
  inside the 7 days ending yesterday (`recentPrLine`). Totality: `ExercisePR.formattedValue` and
  `aggregateDistanceKm` no longer throw on a non-finite value; the Dart distance rule is the TS port's exactly.
- **Not in this merge:** the OI-567 twin merge (b2b); the badge, the FINISH banner, deleting the device rescans and
  both kill switches (b3); 4e-ii, 4e-iii, 4f.
- **Founder decisions:** ruling (c) one rule for coach, pushes and app, a difference is a defect; the coach-parity
  board run autonomously with pushes, merges and deploys authorised; pre-launch, every account is a test account.
- **Blast radius:** platform (`exercise_pr_flags.dart`, `workout_read_service.dart`, `supabase/functions/morning-alert/**`;
  ai_coach is account). Pipeline: plan review, the 4.12.8 gate loop (whole-project analyze, pre-commit gates, CI via
  `land_pr --ci-only`), B-pass, merge via `land_pr`, then the `morning-alert` deploy.
- **Execution mode (decided at batch start):** inline, one worktree (`l4e1b2-coach-readers`), fresh Sonnet reviewers
  per round.
- **Plan rounds (sections "4e-i-b2a" to "4e-i-b2a-ii v6.2" of the plan):** rounds 1 to 3 reviewed b2a whole (the UI
  readers plus the coach and S7) and did not converge, so b2a was split; the coach and S7 findings were routed to
  b2a-ii (v6). Round 6 (seats 11 and 12) on b2a-ii: no P0 and no P1; seat 12 F1 changed the design (the server's
  key-by-key snapshot merge could mix separate top-level PR keys from two pushes, so the push reads the summary's one
  entry instead; v6.1). Round 7 (seats 13 and 14) on the post-round-6 plan: no P0 and no P1; P2/P3 folded as v6.2
  (the summary's row walk and guard, non-finite numbers, the keep set left as is, the handler wiring test, the
  records). Converged.
- **Ground truth:** every cite re-read against the tree (the builder's three old summary walks, the shallow
  `mergeSnapshotJson` spread, `trimSnapshotToBudget`'s map halving, every server reader of `recent_pr_*` by grep,
  the live `morning-alert` v45 byte-compared with `aa962aca0` for the rollback payload); the cost measured on the VPS
  (2,000 rows: ON 65-106 ms, OFF 48-50 ms, absolute budget 2,000 ms).
- **Build-time evidence:**
  - Tests: `test/contracts/device_pr_rule_coach_readers_behavioral_test.dart` (42 cases), the repointed
    `closeout_snapshot_keys_test` and `snapshot_contract_consolidated_test`, `morning-alert` `index_test.ts` /
    `handler_test.ts` (46), `_shared/pr_value_test.ts` and the PR value parity suite.
  - Mutation proof: 36 Dart and 14 TS build / fold mutants (three first-run Dart survivors and one TS equivalent
    clause resolved in the diagnose doc); B-pass seat B's 22 of its own (18 red, 4 green, all four pinned in the fold
    and red on re-run).
  - Whole-project `flutter analyze --no-fatal-infos`: 0 warnings, 0 errors. CI on PR #410 green on `cd798d9ea` (full
    suite, sweeps ran) before the B-pass.
  - B-pass (three fresh seats, no P0/P1): `docs/reviews/l4e1b2-coach-readers-bpass.md`; closure
    `docs/audit/l4e1b2-coach-readers.closure.yaml`.
