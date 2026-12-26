---
branch: l4c-on-target
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: catastrophic
review_rounds: 4
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4c-on-target-bpass.md
hermes: accepted
hermes_report: docs/audit/2026-12-02-hermes-l4c-on-target.md
---

# Plan Review — Coach/app one rule, Landing 4c: one on-target rule, one completion rule, the morning push reads today (OI-538)

- **Scope of this merge:** piece 4c of the Landing 4 plan. One additive SQL function `public.schedule_day_bounds`
  (migration 195, reviewed as the draft `test/sql/schedule_day_bounds_draft.sql`), two ports of app rules
  (`_shared/on_target.ts`: Nutrition History's day judgement over the restored rows and the target history as a restore
  leaves it; `_shared/schedule_completion.ts`: the rank completion rate with its box-wide bounds), and their readers:
  `weekly-report` (the nutrition part), the coach tools `getNutritionHistory` / `getProgressSummary`, `morning-alert`
  (today from the strip with 4a's vetoes, the streak only when fresh, yesterday on target; a seam, a strict body, dry
  runs), `protein-gap-alert` (80 %, today's target and intake by the app's rules), `re-engagement` (an IST cutoff),
  `weekly-recalc` (the app's completion rate; failed users keep their level), and the app's Reports card ("Nutrition on
  target"). Diagnose `4c7e1a`.
- **Not in this merge:** pieces 4d, 4b-i, 4b-ii, 4e-i, 4e-ii, 4e-iii, 4f (their own branches and records).
- **Founder decisions:** the standing instruction (run the board autonomously; pushes, merges and deploys authorised),
  ruling (c) (coach, pushes and app follow one rule), decision 3 (compliance = on-target days over complete days),
  decision 4 (the protein push at 80 %).
- **Blast radius:** catastrophic (forced by migration 195's SECURITY DEFINER function; six Edge Functions, `_shared`,
  one app widget and provider). Tier L (schema + EF). Catastrophic gates: hermes (below), the staged review file under
  `docs/reviews/`, a local full suite (`sh scripts/run_full_suite.sh`).
- **Execution mode (decided at batch start):** inline, one worktree per piece, one writer.
- **Plan rounds:** rounds 1-2 over the whole Landing 4 plan (round 2: 4c no P1); then per piece (CLAUDE.md 4.12.1):
  round 3 found one P1 in 4c (weekly-recalc's failed-read direction would demote levels) and P2s, folded as
  `[R3-4c ..]`; round 4: 4c CONVERGED (no P0 / P1; eight P2 wording or completeness folds, seven P3).
- **Ground truth:** every anchor re-read at build on `f1953628`: `nutrition_history.dart` (`buildNutritionDays`,
  `dayStatusOf`), `target_history_service.dart` (`targetFor`, `mergedHistories`), the slot engine's restore
  (`clampRestoredNutritionRow`, `nslotDayPass`, `nslotNormLoggedAt`), `workout_repository.dart`
  (`completionRateOverWindow`, `_scheduleRowBounds`), migration 196 (the shape 195 copies), the five functions in full.
- **Deviations from the plan text, decided at build:** the plan's "Build deviations" under 4c (the restore's clamp,
  195 on 196's shape with a skip report, weekly-recalc's user set, the strict body's `modes`, the tool converter's
  default description) and the B-pass / hermes folds recorded there and in the diagnose (the 260-entry bound, the
  entry-id dedupe, `historyAsOf`, the protein-gap target, the per-user bounds retry; a read deadline added and removed).
- **Build-time evidence:** Deno whole tree green except the two port-8000 suites that fail on this machine only;
  `flutter analyze` 0 warnings / errors; Dart parity tests (`server_on_target_parity_test.dart` scenarios A-F through
  the app's restore, `server_completion_parity_test.dart`), the migration pin and the card tests; SQL
  `test/sql/schedule_day_bounds_local.sh` (cases + 27 mutants on the migration file); review CI green on `72000726` and
  `2305bf3d`; the local full suite on the staged tree: exit 0, 18600 tests. Mutations: the diagnose's tables (every
  survivor killed by a new case).
- **B-pass:** accepted (three seats + a delta seat; `docs/reviews/l4c-on-target-bpass.md`).
- **Hermes:** accepted (three seats + the delta seat on the B-pass fold, then two delta seats on the hermes fold, then
  the staged review of the final commit; `docs/audit/2026-12-02-hermes-l4c-on-target.md`). Closure: 56 findings, all
  terminal (`docs/audit/l4c-on-target.closure.yaml`); staged review `docs/reviews/9d234bd27b8e-review.md` (3 P3, fixed).
- **Live steps (each under the standing authorisation):** migration 195 applied 2026-12-02 09:05 IST, copied byte for
  byte from its reviewed draft, rehearsed, applied as one transaction, ledger entry + live post-check (stored statement
  md5 = file md5; definer, path, ACL; a counts-only call). Then the six functions deployed from `main`, dry-run invokes
  for the push jobs.
