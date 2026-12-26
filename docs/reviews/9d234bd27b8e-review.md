---
reviewed_at: 2026-12-02T11:05:50+05:30
staged_against: HEAD 2305bf3d + index (hash 9d234bd27b8e after the triage fixes; the seat read the index at hash d8b2c5c2f0e3, before them)
blast_radius: catastrophic
reviewer: context-blind Sonnet subagent
lens_set: [writer_reader_drift, guard_without_its_mirror, test_passes_for_wrong_reason, fail_direction, record_accuracy, migration_immutability, secrets_in_tree, missing_input]
findings_count: 3
verdict: accepted
verdict_note: 0 P0, 0 P1, 0 P2, 3 P3 (a sibling reader that still judged a cut read, a model-facing note missing, a duplicated closure id), all accepted and fixed in this commit; triaged by the coordinating session under the founder's standing authorisation of 2026-12-01 for this initiative.
---

# Code Review — OI-538 Landing 4c round-2 folds and the migration 195 apply record

Scope: the staged commit on PR #388. It contains the round-2 review folds (the read deadline and the worker catch
removed from `_shared/schedule_completion.ts`, the per-user bounds retry capped at three failures in a row,
morning-alert's per-page whole-read rule `pageLostAWholeRead`, `historyAsOf` pins, protein-gap pins,
`getNutritionHistory`'s `logs_truncated`), and `supabase/migrations/195_schedule_day_bounds.sql`. Migration 195 was
applied live on 2026-12-02 and is byte-identical to the reviewed draft, which this commit deletes. The commit also
carries the 195 ledger entry and the records (the diagnose, the B-pass review, the hermes report, the closure ledger,
the registry, the functions CLAUDE.md, the cron registry and a skill entry).

The seat ran read-only while the local full suite ran in the same worktree. It found no defect in the code under
review. What it checked:
- No live reference to the removed deadline remains (`git grep` for `deadline`, `COMPLETION_READ_BUDGET`,
  `deadlineHit`, `completion_deadline_hit`); every caller of `loadCompletionRates` passes five arguments.
- `loadCompletionRates` cannot throw (`loadScheduleDays` and `loadBounds` catch; the rate is pure); a throw would
  reach weekly-recalc's outer catch (500, failed, nothing written).
- The isolation cap: a user is either rated or failed, never both, and never dropped silently.
- `pageLostAWholeRead`: each page counted once; a dry run, no users and a later users-page error behave as stated.
- `logs_truncated`: statuses, complete days, averages and the share are null on a cut read; `truncated` stays set.
- The registry line ranges for both concepts, the migration hash (file = draft = ledger), the record counts, and no
  user id, email or token in an added line.

## Finding 1 — P3 — guard_without_its_mirror
`supabase/functions/_shared/tools/progress/getProgressSummary.ts` judged a nutrition read cut by its page budget,
while its sibling `getNutritionHistory` now judges nothing in that case.
**Fixed:** `nutritionWindow(..., targetsUnavailable || nutrition.truncated, ...)`; a test with 12 rows over a
1-row page cap; the mutant without the term is red.

## Finding 2 — P3 — missing_input
The model was never told what `logs_truncated: true` means, so `on_target: null` could read as "no data".
**Fixed:** `LOGS_TRUNCATED_NOTE` goes into the answer's `note` for both aggregations (joined with the items note when
both apply); the header comment and the registry notes say so; two mutants red.

## Finding 3 — P3 — record_accuracy
The closure ledger listed the old-builds finding twice (`HC-4` and `HB-5`).
**Fixed:** merged into `HB-5-OLD-BUILDS`; the ledger now also carries these three findings (ST-1..3): 56 entries, all
terminal.

## Tuning entry
- **2026-12-02** - blast-radius catastrophic - 3 findings; 0 false_alarm; tuning: when a fold adds a guard to one
  reader of a shared helper (`nutritionWindow`), grep every other caller of that helper for the same input and apply
  the guard there too in the same fold; the seat found the sibling in one grep. Second: a new result flag the model
  reads needs model-facing words in the same commit, or the flag reads as missing data.
