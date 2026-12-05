---
reviewed_at: 2026-11-30T20:06:00+05:30
branch: coach-partial-success
review_type: b-pass
staged_against: 7a0ad911
blast_radius: platform
reviewer: claude-sonnet-via-agent (four fresh context-blind seats on origin/main...7a0ad911, CI-green head)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 16
verdict: accepted
verdict_note: no P0/P1; six P2 (all test gaps, five of them on guards this change edited or sits beside) and ten P3 (stale comments, record wording), all folded; no product behaviour changed by the folds
---

# B-pass review - coach/app one rule, Landing 1 (pause, Travel Mode and copy week removed; ADR-0023)

Scope: PR #370 at `7a0ad911` (the removal `2a461708`, the closure ledger `7a0ad911`), CI green with the
plan-generator sweeps run. Plan `docs/plans/2026-11-30-coach-parity-l1-removals.md`; record
`docs/plan-reviews/coach-partial-success.md`.

Seats (all fresh, context-blind Sonnet; every brief quoted the founder's rulings and decisions D1 to D7 and carried
an exhaustive command list: file reads, read-only git, named test files, no scripts, no network, no database):
- **Seat A (app, whole diff).** Returned in 95 seconds with four stale-comment notes and its own statement that it
  ran no mutation and did not read three of the key test diffs. Treated as incomplete; its four notes were kept
  and the app side was re-reviewed by two narrower seats.
- **Seat B (server and records).** Registry, status twins, the push filter, the captain manual, every changed doc,
  all 82 re-based registry ranges (recomputed independently from `git diff -U0`, 17 opened by hand over 8 files),
  bundle completeness (the six functions to redeploy are the complete set), 3 server mutants.
- **Seat A2 (streak, rank rate, lapse count, day swap, eligibility).** Old-versus-new outcome per status at every
  reader, the replaced streak test read in full against the deleted one, 10 mutants.
- **Seat A3 (dispatcher, coach sheets, snapshot, template scheduling, Home strip).** The default arm's side-effect
  order, every guard that lost its pause half, the two re-pointed overwrite tests, 14 mutants.
The mutating seats ran one after another on disjoint file lists, so no run was contaminated by another seat.

Verdict: no P0/P1. No seat found a behaviour change for any status other than the two removed ones. Sixteen
findings, every one terminal in `docs/audit/coach-parity-l1-bpass.closure.yaml`.

## Findings + disposition

| # | Seat | Sev | Finding | Disposition |
|---|---|---|---|---|
| 1 | A | P3 | `workout_schedule_service.dart:47-48` still says "(mark / pause / copy)" and "(swap + travel)" | closed: reworded |
| 2 | A | P3 | `swap_service.dart:105` class doc says "Swap + travel-mode portion" | closed: reworded |
| 3 | A | P3 | `write_result.dart:100` lists "travel" among the `schedSwap` writers | closed: reworded |
| 4 | A | P3 | `user_config_migrator.dart:84-89` comment says "travel suspension"; the two keys stay in the list | closed: the keys stay on purpose (an old value still moves with the user's config), the comment now says so |
| 5 | me | P3 | `weekly_calendar.dart:22` state list still names a travel state | closed: line removed |
| 6 | B | P2 | `workout-window-closing/index.ts:137`: the due-today filter this change edited had no test naming any status | closed: new Deno case (five statuses, only planned and a leftover row are nudged); 4 mutants of the filter, 4 red |
| 7 | B | P3 | the plan-review record says "82 changed paths"; the head has 84 | closed: reworded (82 at the time of measuring; the records came after) |
| 8 | B | P3 | registry prose cite `allTools (confirmed :83)` was already stale | closed: the line number is dropped |
| 9 | B | P3 | ADR-0012 still lists `pausePlan` as kept, with no pointer | closed: one-line amendment note in ADR-0012; ADR-0023 says it amends ADR-0012 |
| 10 | A2 | P2 | `lapseFacts` (edited by this change) has no test of its status rules: deleting the `completed` skip reddened nothing | closed: new `test/contracts/lapse_facts_status_rules_test.dart` (one case per status, the window bounds, a mixed week); 7 mutants, 7 red |
| 11 | A2 | P2 | `DaySwapRules.rescueLockOf` lost its pause arm and no test pins a leftover row there | closed: new `rescueLockOf` group in `day_swap_rules_test.dart`; 2 mutants, 2 red |
| 12 | A2 | P3 | the deleted streak test ran the freeze-CONSUMING walk over a skipped day; the replacement did not, for moved / dropped | closed: new case in `streak_terminal_rows_invisible_test.dart` (no freeze spent, used dates empty) |
| 13 | A3 | P2 | the reschedule destination guard (`tool_dispatcher.dart:893`, pause half removed here) has no test of its completed half | closed: new case in `reschedule_week_terminal_row_test.dart`; guard neutered, 1 red |
| 14 | A3 | P2 | `assignTemplateToDate`'s completed-day refusal has source pins only once the paused case is gone | closed: two behavioural cases in `template_scheduling_behavioral_test.dart` (completed day byte-identical, no displaced backup; missing template); guard neutered, 1 red |
| 15 | A3 | P3 | D2 said "blank on the Home week strip"; the strip widget shows a PAST leftover row as missed, the provider's weekly counter does not count it | closed: the decision record and the plan now state both readers exactly; no code change (a past due day that was not done is shown as missed, which is what the streak counts; zero such rows exist) |
| 16 | A3 | P2 | the switch-goal apply loop's `completed` guard (not edited by this change) can be neutered with every test green | closed: new case in `oi189_plan_end_bound_behavioral_test.dart` (a day completed after the preview survives the goal change); guard neutered, 1 red |

False alarms: 0 of 16.

## My own measurements while folding

- Every seat claim above was re-read by me at the cited line before folding. Seat A's four comments: confirmed,
  plus a fifth it missed (finding 5).
- New tests green on the unmutated tree: `lapse_facts_status_rules_test.dart`, `day_swap_rules_test.dart`,
  `streak_terminal_rows_invisible_test.dart` (60 tests), `reschedule_week_terminal_row_test.dart`,
  `template_scheduling_behavioral_test.dart` (21), `oi189_plan_end_bound_behavioral_test.dart` (29), Deno
  `workout-window-closing/index_test.ts` (21).
- Mutants run by me on the folds, each confirmed applied by a marker count, none a compile error, the file
  restored after each: the push filter 4 of 4 red; `lapseFacts` 7 of 7 (completed skip deleted, invisible skip
  deleted, a pause skip restored, a travel skip restored, the pre-onboarding skip deleted, rest-by-status dropped,
  today counted); `rescueLockOf` / `isMissed` 2 of 2; the three dispatcher and template guards 3 of 3.
- Seat mutants (27 in all): B 3 of 3 runnable killed; A2 8 of 10 killed, the 2 survivors are findings 10 and 11;
  A3 10 of 14 killed, the survivors are findings 13, 14 and 16 (16 counted twice by the seat, against two files).
- Both registry gates pass after the folds (one file lost one comment line; its registry entries are sentinels).

## No delta seat, and why

The folds add tests and correct comments and records. The only `lib/` changes are five comment lines; no
statement that executes changed after the reviewed head, and each new test is proven by a mutant of the guard
it pins. CI on the folded head is the remaining check.

## Checked clean (seats, re-read by me where marked)

- For `planned`, `completed`, `rest`, `skipped`, `moved`, `dropped`, null and an unknown word, the streak walk,
  the freeze-consuming walk, the rank rate, the lapse count, day-of-week eligibility, the phase rate and the day-swap
  lock behave as on `origin/main` (seat A2's per-status table; the server chain and filter by seat B).
- The dispatcher's default arm returns before every invalidation, sync, snapshot push and dispatched-marker stamp
  (seat A3, re-read by me: the arm is inside the `try`, the side effects follow the `if (!result.success) return`).
- The dispatcher refusal test reaches the default arm (valid payload, fresh intent, no prior marker): seat A3's
  three mutants of the arm each turned it red.
- The two re-pointed overwrite tests exercise the dispatcher's `completed` guard, not a planner filter.
- Client and server status sets agree; the Deno parity test parses the Dart literal and passes.
- Tool counts in every live doc match `registry.ts` (21; 19 / 20 / 21 for PRO by capability set; 9 / 10 free).
- The six functions named for redeploy are the complete set of bundles that import a changed shared file.
- No secret, no new swallowed exception, no new unawaited call without a sink.
- Sweep blind spots (presence-only by declaration): non-Dart, non-TypeScript files and string concatenation are
  not swept; the behavioural tests are what protect the rule.

## Noted, out of scope (owned by landings 2 to 4 of the same work, on the board)

Rebuilds and template scheduling overwriting `moved` rows; previews and partial-success messages (OI-536);
`workout-window-closing` treating `moved` / `dropped` rows as due; `streak-guardian` on rest days.

## Tuning entry
- **2026-11-30** - blast-radius platform - 16 findings; 0 false_alarm; tuning: a whole-diff seat over an 84-path removal returned a thin pass (no mutants, key test diffs unread); split a large diff into narrow seats with a reading budget ("per-file diffs and line windows, do not read the skill or the plan") and a mandatory mutation table, and run mutating seats one after another on disjoint file lists. Removal-specific lens that paid: for every guard that LOSES one half (`completed || paused` -> `completed`), ask whether the surviving half was ever tested on its own; here four were not.
