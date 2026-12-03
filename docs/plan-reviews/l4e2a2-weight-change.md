---
branch: l4e2a2-weight-change
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4e2a2-weight-change-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4e-ii-a2-i, the server states weight change as the app does (OI-538)

- **Scope of this merge:** the app's weight-change rule (Nutrition History `weightFor`) written once per language:
  `lib/core/utils/weight_change.dart` (`weighIns`, `weightChangeText` moved there, `weightChangeOver` new, `weightFor`
  a thin caller) with `parseDayKey` moved to `lib/core/utils/day_key.dart` (re-exported), and `_shared/weight_change.ts`,
  held equal by one fixture; the coach's `getProgressSummary` (an anchor read, `weight_change_kg` one decimal,
  `weight_change_text`, `weight_change_since`, the count as days) and `weekly-report` (`weight_block.ts`: the two reads
  and the line, a failed read says unavailable) on it; the description pair. Also the owed Live section of diagnose
  `4e2a5c` (a1). Diagnose: new id (in the build commit).
- **Not in this merge:** 4e-ii-a2-ii (the device surfaces: snapshot `weight_trend` and its manual text,
  `_weightTrendAlert`, the nudge's rows, the comparison screen, deleting `getWeightHistory`), 4e-ii-b (adherence),
  4e-iii, 4f.
- **Founder decisions:** ruling (c) one rule for coach, pushes and app; the board run autonomously with pushes,
  merges and deploys authorised; pre-launch, every account is a test account (CLAUDE.md 1).
- **Blast radius:** platform (`ai-proxy` through `_shared/tools`, `weekly-report`, a new `lib/core/utils` rule).
  Pipeline: plan review, the 4.12.8 gate loop, CI via `land_pr --ci-only`, B-pass, merge via `land_pr`, then deploy
  `ai-proxy` and `weekly-report` (standing go). No migration, no new kill switch (the text switch
  `DISABLE_COACH_PARITY_TEXT_RULES` covers the description; OFF golden unchanged).
- **Execution mode (decided at batch start):** inline, one worktree (`l4e2a2-weight-change`), fresh Sonnet reviewers
  per round.
- **Plan rounds (sections "4e-ii-a2-i normative spec, v3.1" in the plan; v1 and v2 in the scratch history):** round 1
  (seats 38, 39) on the a2 v1 spec: not converged (2 P0: a new snapshot key without a `_branchMessages` row, an anchor
  read the Unit C fake could not run; 7 P1 across the server lines, the alert and the manual text); a2 was split on
  the findings' own line (a2-i server, a2-ii device) and a2-i rewritten as v2. Round 2 (seats 40, 41) on v2: seat 41
  converged; seat 40 one P0 (a new `.gte("date", sevenDaysAgoStr)` in index.ts breaks `week_rows_test.ts`'s count
  pin; fixed by moving both weight reads into `weight_block.ts`) and three P2; all 16 folded as v3. Round 3 (seat 42)
  on v3: converged, no P0/P1; ten P2/P3 folded as v3.1.
- **Ground truth:** the round-3 seat re-read every cite against `00c72aec3`; the golden of Nutrition History's monthly
  weight change (5 cases, every `weightFor` branch) was captured on the base before any edit.
- **Mutation proof:** see the diagnose doc (section D of the spec lists the mutants).
