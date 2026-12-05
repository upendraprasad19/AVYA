---
branch: coach-parity-l3b
plan: docs/plans/coach-parity-l3b.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/coach-parity-l3b-bpass.md
---

# Plan Review — Coach/app one rule, Landing 3b: the coach is told the numbers the app shows (OI-538, OI-536)

- **Scope of this merge:** every number in the coach snapshot comes from the screen's own function, or is named a
  raw fact. The streak (Home's walk), the freezes and their cap, the nutrition targets (the one resolver, rounded;
  `null` plus `targets_are_default: true` where the screens show a placeholder), today's / yesterday's / the 7-day
  totals (`totalMacrosForDate`, rounded once), today's meals (the card's slot rule), the PR list (Home's, up to 8,
  with the card's text), the week's counts (Home's strip), today's steps, the latest weight, what this build sells,
  and the wall clock for today's and yesterday's workout. PRO is read once per build. Where the screen's rule was
  inline in a provider, it moved into a pure function under `lib/core/utils/` that both call. Client only: no Edge
  Function, no migration, no deploy (a Deno test of the unchanged merge function is added).
- **Found and folded on the way (app-vs-app copies of the same concept):** the weight-log sheet, the promotion stat
  snapshot (`StatSnapshotService._latestWeight`, which took the row written last) and `HealthReadService
  .latestWeightKg` each had their own "latest weight" rule; the Profile service record showed freezes with its own
  default and cap. All now call the shared functions.
- **Not in this merge:** Landing 3c (what the coach just did), 3d (the server manual and tool texts, including the
  `targets_are_default` manual line, the `purchase_mode` rule and the texts that still describe `personal_records`
  as a map), Landing 4 (the rank block, `cadence`, the server jobs, OI-550). Filed: OI-547, OI-548 (the coach now
  sees both the weight-only `recent_pr_*` and the real PR list), OI-549.
- **Founder decisions:** the standing instruction of 2026-11-30 (run the board autonomously; pushes, merges and
  deploys authorised) and ruling (c), coach and app follow one rule.
- **Blast radius:** `platform` (`scripts/blast_radius_from_diff.dart` over the changed paths: the sync engine reaches
  `lib/core/utils/streak_freezes.dart` through the freeze writer). The B-pass runs before the merge (section 4.3).
- **Execution mode (decided at batch start):** inline, one worktree, one writer.
- **Plan rounds:** 3 context-blind Sonnet rounds, each on the plan after the previous round's folds.
  - Round 1 (v1): NOT converged: eleven findings (F1 to F11; the per-severity counts were not kept in a file). The
    load-bearing ones: the server merges a day's pushes key by key, so a key the client omits keeps an earlier value
    (F1: every key this landing may blank is now always emitted); the visible strip `WeeklyCalendar` had its own
    chain (F2: a Landing 3a defect, fixed by 3a's amendment); PRO was read several times per build (F4).
  - Round 2 (v2): no P0 / P1; 7 P2, 4 P3 and an uncovered-keys list. Folded: the fourth PRO read, the steps day, the
    balanced-on-fallback pin, two items from the uncovered list (N9 `latest_weight`, N10 the clock).
  - Round 3 (v3): CONVERGED, no P0 / P1; 5 P2, all folded into v4 (the meal slot for a meal with no type; the
    purchase inventory count; the weight tie-break by `updated_at_ms`, `created_at`, key; the shared functions under
    `lib/core/utils/`; the OI-548 note).
- **Commit type:** `fix`, diagnose doc `c7d4e2` (cited by `closes-diagnose:`).

## Ground truth verified (this session, 2026-12-01)

- The merge: `daily-snapshot` stores `mergeSnapshotJson(existing, incoming)` = `{...existing, ...incoming}`
  (`supabase/functions/_shared/snapshot_merge.ts`); the new Deno test runs both orders with the literal shapes.
- The two server readers of the targets: `protein-gap-alert/index.ts` reads `daily_targets.protein` behind a
  `typeof === "number"` check; `morning-alert/message.ts` reads `daily_calorie_target` behind a falsy check. A `null`
  is "no target" for both.
- Every weight-row writer stores `weight_<istDate>` (`health_write_service.dart`, `health_sync_service.dart`, the two
  restore paths), so one row per day in practice; the tie-break and the type-less row are defined for legacy rows.
- `logMeal` stores whole-number totals; only the restore copies a cloud total as it is (the source of a fractional
  total), so the rounding test seeds the restore's shape and says so.

## Build-time evidence

- `flutter analyze --no-fatal-infos` (whole project): see the commit's gate loop.
- New tests: `test/contracts/coach_snapshot_numbers_behavioral_test.dart` (34 tests on real Hive, the app's writers,
  the test clock on a day the real clock is not; run under Asia/Kolkata and UTC), `test/core/streak_freezes_test.dart`,
  a Deno case in `supabase/functions/_shared/snapshot_merge_test.ts`. Repointed, none loosened: listed in diagnose
  `c7d4e2`.
- **Mutations (rule 21):** see diagnose `c7d4e2`.

## What the founder checks on a device (after the next APK)

Ask the coach "what's my streak?", "how many freezes do I have?", "what are my targets?", "what did I eat today?",
"what are my PRs?" and "how many workouts this week?": each answer matches Home, Nutrition and Train. On a build
with no purchase UI, the coach no longer offers an upgrade once Landing 3d's manual line is live.

## B-pass

Pending (run on the CI-green head before the merge).
