---
branch: coach-one-rule-b5f
date: 2026-12-18
plan: docs/plans/coach-one-rule-batch5.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/a9d73fd6f-review.md
---

# Plan-review record: coach one-rule Batch 5 PR 4 (OI-610, OI-611)

Plan: `docs/plans/coach-one-rule-batch5.md` (section PR 4, plan v4). Rule 25. Execution mode: inline, one worktree, PR #567. The `plateau-alert`, `weekly-report` and `ai-proxy` bundles change (`_shared/plateau_scan.ts`, a comment in `getFormCues.ts`), so L-tier; platform. No schema change, no migration, no app code change.

## Founder direction (chat)

- 2026-11-30: the coach and the app use one rule; a difference is a defect.
- 2026-12-16: the coordinator accepts a B-pass once every finding is terminal and CI is green, then merges; reviews are written by independent seats.
- 2026-12-17: routine merges and deploys of this programme need no separate go. Choice (2) of that day, asked and built as recommended (changeable): for a name shared by a library exercise and a community exercise, the library exercise wins on the device and the coach follows.

## Plan review rounds (context-blind seats, each on the text the round before produced)

- **Round 1 (v1): NOT-CONVERGED.** 1 P1 (the registry test uses the removed rows as mutation anchors: 2 of 32 red) and 7 P2 / P3 (two more Deno tests go red; the restored-clause mutant was not caught at run time; case F's values underspecified; deploy list). The central claim held: the device's exercise box has two writers, the pull is off by default and the seed deletes the pulled copies, so no app change is needed.
- **Round 2 (v2): NOT-CONVERGED.** 1 P1 (the v2 re-anchor on OI-606 could not give a T7 mutant: T7 reads only "(one rule, OI-538 4f)" entries and none stays open) and P2 / P3 (the cast row must sort after the library row; a promised comment in `exercise_repository.dart` contradicted "no app code changes" and was dropped; the new Dart group was largely a duplicate and became one test).
- **Round 3 (v3): NOT-CONVERGED on one P2 and one P3**, both on the registry-test wording (the symbol-on-a-code-line rule is enforced twice, so neutering one copy stays green; the synthetic board entry must sit before a real section); everything else was built and run green by the seat. **v4** folded both; the same seat re-read v4, ran the both-copies mutant and answered CONVERGED.

## Ground truth

Read-only live reads 2026-12-18: 0 approved community exercises, 872 active library rows; no name is shared, so no verdict changes on the day of the change.

## Build and proof

Eight mutants by the author (M1 to M7b in diagnose `b5f610`), all as planned; local gates, whole-project analyze and the whole Deno suite; CI green on `a9d73fd6f` (sweeps out of scope for the diff).

## B-pass

`docs/reviews/a9d73fd6f-review.md`, an independent seat after green CI, with its own mutants in a scratch clone (the active filter dropped, an unflagged second read, a failed read as an empty list, the guard narrowed, the wrong column, the fixture's order and notice, the new Dart test's delete): no P0 or P1; 1 P2 (the SoT entry's description still stated the removed rule), fixed in the fix commit. Accepted by the coordinator under the 2026-12-16 direction.

## Stated

`pr-detection` and `i-see-you-callout` hold `plateau_scan.ts` only through `pr_value.ts` and call neither changed function; they are not redeployed for this change. Deploy after merge: `plateau-alert`, `weekly-report`, `ai-proxy`.

## Deployed

2026-12-18 12:50 IST, from the merge commit `edd940226`: `plateau-alert` v26, `weekly-report` v62, `ai-proxy` v151; each read back equal to the merge commit and booted. The `weekly-report` deploy also carried main's earlier `gemini.ts`, `captain_manual.ts` and `diet_strategies.ts` changes, and `plateau-alert` main's `set_rows.ts` (stated at their own merges as inert for these bundles). Rollback: the archives `plateau-alert/v4_e2028db.json` (the previous live code, commit `e2028dbc1`; the file name carries an old version label), `weekly-report/v61_384a06a.json` and `ai-proxy/v150_efd1cf1.json` under `backups/edge_function_payloads/`.
