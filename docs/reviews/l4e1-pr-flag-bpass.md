---
reviewed_at: 2026-12-03T03:30:00+05:30
staged_against: 4e2f847c / af6c91b1 (seats A and B, PR #402, CI green); f2d449c2 (fix-round seat C)
blast_radius: platform
reviewer: claude-sonnet-via-skill (three fresh seats; context-blind; each in its own detached worktree; mutations restored byte for byte)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 19
verdict: accepted
verdict_note: no P0 in any seat; one P1 in the fix round (the callout's night), fixed with tests and red mutants; every finding is closed in a commit or stated in the diagnose; the founder was not asked to triage (standing authorisation for this programme)
---

# Code Review (B-pass) - OI-538 Landing 4e-i-a, PR #402

Three fresh seats reviewed this landing:
- **Seat A** reviewed the port and the loader: `_shared/pr_value.ts`, the `plateau_scan.ts` extraction, the fixture and
  the parity test.
- **Seat B** reviewed the readers: the two coach tools, `pr-detection`, `i-see-you-callout`, `future-prediction`, and
  the parity texts.
- **Seat C** (fix round, on `f2d449c2`) reviewed only what the A/B folds changed.

Seats A and B found no P0 or P1. Neither found:
- a number or unit stated that the app would not show;
- a weight or total-reps fallback;
- a push for an unvalued row, a double push, or a spent slot without a push;
- a changed plateau result.

Each seat had its own worktree, so no seat's mutation could redden another seat's run (in 4b-ii-b two seats shared one).

## Seat A (port and loader)

### A1 - P2 - guard_without_its_mirror
- **file:line:** `supabase/functions/_shared/pr_value.ts`, the distinct `workout_log_id` list of the set read.
- **claim:** no test pinned the dedupe. A repeated id across chunks would double a km sum.
- **status:** fixed in `f2d449c2`. A load test with a case-variant pair on one log id among 120 logs asserts each id is requested once; the mutant is red.

### A2 - P2 - guard_without_its_mirror
- **file:line:** `pr_value.ts`, the set read's `.gte("completed_at", RESTORE_SINCE)`.
- **claim:** unpinned.
- **status:** fixed in `f2d449c2`. Stray set rows (before 2020, or a null `completed_at`) are attached to a summary whose count keeps them inside the rank cut; the mutant is red. The first draft of this test was green under the mutant: the cut dropped the strays anyway. It was rebuilt so the cut would keep them.

### A3 - P2 - writer_reader_drift
- **file:line:** `plateau_scan.ts` `restoredLogOf`: `created_at`, `is_pr`, `set_number`.
- **claim:** the restored row's own fields were compared on neither side.
- **status:** fixed in `f2d449c2`. The fixture's `expect.meta` is derived from each log's one winning summary; case I names its winner by hand. Both the Deno test and the app's restore (`server_pr_value_parity_test.dart`) must match it. `created_at: ""` reddens 11 tests, `is_pr: false` reddens 1. The app matched on the first run.

### A4 - P3 - wording
- `SET_COLUMNS =` spacing. Fixed.

### A5 - P3 - under-specified edge
- **claim:** an asked name with outer spaces found no rows (`getExerciseHistory` passes it untrimmed).
- **status:** fixed. `escapeLike(name.trim())`, with a test; the mutant is red.

### A6 - P3 - function_exception_swallow
- **claim:** after one set chunk threw, the pool kept starting chunks.
- **status:** fixed. A stop flag; the test fails chunk 0 and delays the rest; the mutant is red. The first draft failed every chunk, which is green without the flag, because all four workers fail on their first call. It was rebuilt.

### A7 - P3 - port vs Dart
- Dart `trim` also strips U+0085. Stated in the diagnose (exotic names only).

## Seat B (readers)

### B1 - P2 - guard_without_its_mirror
- **file:line:** `pr-detection/index.ts`, the week recency and the week-real-run refusal.
- **claim:** both mutants were green across all 35 tests.
- **status:** fixed in `f2d449c2`. `run_mode.ts` `runModeOf` (pure; `run_mode_test.ts` covers every body and a 6-day-old PR through `celebratablePrsInWindow`), plus a pin on the handler's wiring. Five mutants are red: the recency days, the refusal, the index passing 2, the `valuingFailed` connective, and the failed-row branch.

### B2 - P2 - guard_without_its_mirror
- **file:line:** `i-see-you-callout/index.ts`, `const pr = valued.row`.
- **claim:** `prs[0]` was green; only source pins guarded the link between the date, the name and the value.
- **status:** fixed. The whole decision moved into `pr_moment.ts` `prAfterBadSleep`, with behavioural tests and four red mutants.

### B3 - P2 - blast_radius_mismatch (cost)
- **claim:** a full-history load ran before the cheap sleep check.
- **status:** fixed. Sleep is read first; a test counts zero loads for a good night or no sleep log.

### B4 - P2 - function_exception_swallow
- **claim:** a cut read said "No PR records found" / "No history".
- **status:** fixed. The note says the read limit was reached and not to tell the user there are none. "older" became "some". Tests in both tool files; both mutants are red.

### B5 - P2 - function_exception_swallow (alerting)
- **claim:** a read outage now ended the run `success` with zero pushes.
- **status:** fixed. `valuingFailed` (nothing valued and a load failed twice) ends the row `failed`, so it pages; a dry run stays `success` (as 4a).

### B6 - P3
- A failed callout load was silent. It now logs its label.

### B7 - P3 - docs
- The registry's recency text now has the week exception, and constraint 1 has the future-prediction exception. The `index_test` comment is corrected.

### B8 - P3
- At most 10 read labels per log line (`readLabelsLine`, tested). No retry on an unavailable load: the spec's choice, stated in the diagnose.

## Seat C (fix round, on f2d449c2)

### C1 - P1 - writer_reader_drift
- **file:line:** `i-see-you-callout/pr_moment.ts` `sleepNightOf`.
- **claim:** the night came from the IST date of `completed_at` (the write time), while the value came from the resolved
  workout day. Yesterday's workout logged today was judged by the wrong night. The pre-landing code had the same flaw;
  the fold's "one row" claim was not yet true.
- **status:** fixed in `6f86cb30`. `sleepNightOf(row, dayMap)` = `resolveDay` minus one day, with a test for
  yesterday's workout logged today; the `completed_at` mutant reddens 2 tests. Follow-on: the copy says "the night
  before" when the night is not last night (tested, mutant red).

### C2 - P2 - guard_without_its_mirror
- **claim:** both `"failed"` row ends were changed to `"success"` and every test stayed green.
- **status:** fixed. `cronStatusOf` (pure, tested); the handler's `logCronEnd(logId, status, ...)` is pinned. Both mutants are red.

### C3 - P2 - vacuous test
- **claim:** the sleep reader's null guard was untested (`Number(null)` = a 0.0h night).
- **status:** fixed. `sleepHoursOf` is tested over null, blank, text, NaN, a boolean and 0, and the handler's use of it is pinned (mutant red). A redundant null clause was an equivalent mutant, so it was removed.

### C4 - P2 - function_exception_swallow
- **claim:** a failed sleep read was silent.
- **status:** fixed. It logs the error code only.

## Founder triage notes

Not asked: the founder's standing authorisation for this programme covers pushes, merges and deploys.

## Tuning entry
- **2026-12-03** - blast-radius platform - 19 findings; 0 false_alarm; tuning: the fix-round seat found a P1 that a fold's own claim ('the date, name and value come from one row') made checkable; give every fold that states an invariant a fresh seat. Also: two seat findings needed their first test draft rebuilt because it was green under its own mutant (a rank cut that already dropped the strays; an all-chunks failure that never exercised the stop flag). For a guard on a pooled or cut read, build the fixture so the guard is the ONLY thing that changes the outcome, then mutate. Seats now get one detached worktree each.
