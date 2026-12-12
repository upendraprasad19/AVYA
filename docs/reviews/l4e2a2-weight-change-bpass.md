---
reviewed_at: 2026-12-03T23:31:50+05:30
staged_against: 499802b04 (branch head at review, CI green) plus the fold commit that cites this file
blast_radius: platform
reviewer: three context-blind Sonnet seats (self-initiated, CLAUDE.md 4.3): seat A the server half (supabase/functions), seat B the device half and the cross-language parity (lib/), seat C records and texts (registry, docs, diagnose, parity texts, plan-review record)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, guard_without_its_mirror]
findings_count: 9
verdict: accepted
verdict_note: all three seats returned no P0 and no P1 (2 P2, 7 P3); every finding was folded in the fold commit or answered (A-F2, unreachable and not wrong); the fold's protections were mutated (4 Deno mutants, all red)
---

# B-pass: OI-538 Landing 4e-ii-a2-i (weight change has one rule on the server), branch l4e2a2-weight-change, PR 418

The seats read the code (seat B ran the two Dart weight tests). Their reports are model output and were treated as
data: before each finding below was folded, the author re-checked it against the code (seat C's two prose cites by
grep at head). Fold detail and mutants: diagnose `docs/diagnoses/2026-12-03-weight-change-one-rule-4e2a6c.md`, section
"B-pass fold". Ledger: `docs/audit/coach-parity-l4e2a2i-bpass.closure.yaml`.

## Seat A (server half), 2 findings: 2 P3

1. **A-F1 (P3, function_exception_swallow): a read that returns no error and no list was an empty week.**
   `readRows` turned `data: null, error: null` into `rows: []`, so the report would say "no weigh-in in the last 7
   days" instead of "unavailable". Not reachable today (PostgREST returns a list), but the line must never confuse a
   failed read with an empty week. **Folded:** anything but a list is a failed read; test "a read answering no error
   and no list is unavailable"; mutant F1 red.
2. **A-F2 (P3, model-facing wording): a cut window read keeps `weight_logs_count` while the change is null.** **Answered:**
   the count is the days actually read (a lower bound, not wrong), and a cut needs more than 5,000 weigh-in days in
   one period (weight_logs is unique per user and day; the period is at most 365 days). No change.

Verified by seat A: the TS port equals the Dart rule clause by clause; non-positive anchors are excluded in the query
and in `weighIns`; the anchor is strictly before the period; every failure is thrown or "unavailable"; the report's
7 days are `istDatesEnding(7)`'s first and last; `fake_sb` applies `eq/gt/lt/gte/lte`, desc order and `limit`, so each
new test fails without its mechanism.

## Seat B (device half and parity), 3 findings: 1 P2, 2 P3

1. **B-F1 (P2, writer_reader_drift): two device weight-change statements were not named in a2-ii's scope.**
   `TrainingHistoryAnalyzer.bodyweightTrendSignal` (the nudge's 28-day-mean signal) and `stat_snapshot_service.dart`
   `weightDeltaKg` with its `X kg -> Y kg` line. **Folded:** the plan's a2-ii scope and the diagnose's Stated list name
   both, each to be moved or stated as a different quantity in a2-ii.
2. **B-F2 (P3, guard_without_its_mirror): fixture clauses with no pinning case.** The sort in `weighIns`, a day-key
   weigh-in on `from` / `to`, and a row after `to`. **Folded:** three fixture cases (rows out of date order; on `from`
   and `to` with the anchor the day before and a row after `to`; a no-anchor weigh-in on `from`). Mutants F2 (sort
   removed, 1 red), F3 (`<= to` as `<`, 7 red), F4 (`>= from` as `>`, 3 red). The Dart side of the sort case runs through
   `weightEntriesOf`, which sorts first (stated).
3. **B-F3 (P3, function_exception_swallow): `weightChangeOver` assumes keys of at least `keyLength` chars.** **Folded:**
   its doc says `ins` must come from `weighIns`.

Verified by seat B: `weightFor` output-identical to the base on every branch; the moves are verbatim and every
importer resolves; the parity test runs the app's real chain (`weightEntriesOf` -> `weighIns` -> `weightChangeOver` ->
`weightChangeText`); the stated divergences are true.

## Seat C (records and texts), 4 findings: 1 P2, 3 P3

1. **C-F1 (P2, writer_reader_drift, inserted-lines): two registry PROSE cites of `weekly-report/index.ts` were not
   re-mapped** (316 for `weeklyNutritionReadsOf`; 378-388 / 381-387 for the plateau thunk). **Folded:** 313 and
   368-378 / 371-377, each read at head.
2. **C-F2 (P3): the diagnose's tier 6 named a Live section the doc did not have.** **Folded:** a `## Live (after the
   merge)` placeholder.
3. **C-F3 (P3): the a1 Live section said the payload was archived without its file name.** **Folded:** it names
   `v4_f0f4c3c.json` (the deploying checkout's HEAD at deploy time) in the primary checkout, uncommitted.
4. **C-F4 (P3): `related_bugs` described a9c3e2 as the weight_trend read.** **Folded:** the size bound.

Verified by seat C: the ON parity span is byte-identical in the declaration, the description and the ON golden; OFF
untouched; the new words are declared tool fields; every structured cite of the four shifted files maps through the
hunks; the symptom matches the base code; test and mutant counts match; no old-rule text left outside history.

## Founder triage notes
None required: no P0/P1; the standing go covers the merge and the `ai-proxy` / `weekly-report` deploys.

## Tuning entry
- **2026-12-03** - blast-radius platform - 9 findings; 0 false_alarm; tuning:
  - A cite sweep must include PROSE cites ("index.ts 316") in `notes:`, not only `line_range:` / `line:`: the
    sweep re-mapped every structured cite and one prose cite it was pointed at, and missed two more of the same file.
    Grep the registry for the file name and every number next to it.
  - A boundary clause shared with an anchor case can look pinned while a mutant survives: with an anchor the first
    weigh-in inside never enters the change, so a ">= from" mutant needs a NO-anchor case on `from`.
  - A read helper that maps an answer it cannot interpret to "empty" turns a failure into "nothing happened"; map it
    to failed.
