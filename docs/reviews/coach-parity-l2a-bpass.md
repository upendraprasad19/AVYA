---
reviewed_at: 2026-11-30T23:47:00+05:30
branch: coach-parity-l2
review_type: b-pass
staged_against: d33fa266
blast_radius: account
reviewer: claude-sonnet-via-agent (four fresh context-blind seats on origin/main...d33fa266, CI-green head; one delta seat on the folds)
lens_set: [writer_reader_drift, function_exception_swallow, guard_without_its_mirror, asserted_fixture_value, test_passes_for_wrong_reason, ist_date_handling, unawaited_no_error_sink]
findings_count: 25
verdict: accepted
verdict_note: no P0/P1; nine P2 (eight test gaps, one of them also a real edge case in the reschedule handler) and eleven P3 from the four seats, eighteen fixed, two closed as verified with the reason; the folds change product code, so a delta seat reviewed them and raised five more (two P2, three P3): three fixed, one false alarm, one equivalent mutant
---

# B-pass review - coach/app one rule, Landing 2a ("a coach action never reports more than it did")

Scope: PR #373 at `d33fa266`, CI green with the plan-generator sweeps run. Plan
`docs/plans/2026-11-30-coach-parity-l2a-truthful-results.md`; record `docs/plan-reviews/coach-parity-l2.md`;
diagnoses `7c2e91`, `b3d5f8`.

Seats (all fresh, context-blind Sonnet; every brief quoted decisions D-A to D-G, listed the 50 mutants the author
had already run so the seat aimed elsewhere, and carried an exhaustive command list: file reads, read-only git,
named test files, no scripts, no network, no database). The mutating seats ran one after another on disjoint
file lists; the read-only seat read git objects only.
- **Seat A (the six handlers, `tool_dispatcher.dart`).** Outcome table per handler, sequences in reschedule,
  keys of a no-gap success against `origin/main`, the behavioural test read in full, 10 mutants. It did not
  reach its step on the repointed tests; that step became seat D.
- **Seat B (services and Train screens).** `template_service`, `swap_service`, the write seam, the date helper,
  both Train routes' snackbar walk, the source sweep attacked with constructed inputs, 9 mutants.
- **Seat C (outcome module, intent, sheet, pill, filter, previews).** Edge cases of `tool_outcome.dart`, every
  `copyWith`, old versus new sheet condition, the extracted pill against the old private method, 17 mutants.
  It read two of its five test files in full and the other three by name only (stated); its 14 kills ran
  against them.
- **Seat D (the four repointed tests and the extended filter test, read-only).** Old versus new assertion,
  one by one, each tied to the decision that changed it.

Verdict: no P0/P1. Twenty findings: nine P2 (eight tests that could not catch a named regression, of which A1
is also a real edge case in the reschedule handler) and eleven P3. Every one terminal in
`docs/audit/coach-parity-l2a-bpass.closure.yaml`.

## Findings + disposition

| # | Seat | Sev | Finding | Disposition |
|---|---|---|---|---|
| 1 | A | P2 | Reschedule: a throw AFTER a move's rows were written (`moveExerciseLogs`, `CompletionPromptStore.resolve`; same after a drop's stamp) was listed as an `error` gap and not as a move; with every move hit, `_settle` returned a FAILURE for a workout that had moved, so `execute()` skipped its refresh / sync / stamp tail (against "failure means nothing changed") | FIXED: the post-steps run in their own `try` (the move or drop is counted, the error goes to `recordNonFatal`); the flag is now `wroteRows`, set as soon as the destination row is written. Three tests, seam `debugAfterRescheduleRowsWrittenForTests` |
| 2 | A | P2 | Regenerate: `changedOtherState: swept.removed > 0` and `'cleared': swept.workouts` could each be swapped for the other field with every test green (the one sweep fixture removed only workout rows) | FIXED (test): a rest-only sweep with every write failing: a success, `cleared == 0`, stamped |
| 3 | A | P2 | No behavioural test for a thrown error in any of the six loops (`NotAppliedReason.error`) | FIXED (tests): one per handler through the seam `debugBeforeApplyDayForTests` |
| 4 | A | P3 | `_executeScheduleTemplate`'s guard `scheduled.isEmpty && notApplied.isEmpty` is unreachable | FIXED: deleted |
| 5 | A | P3 | `_settle`'s two events were pinned by source text only | FIXED (tests): the logged events are asserted (full success: none; partial: `_partial`; all gaps: `_failed`; all gaps with a changed state: both) |
| 6 | B | P2 | `swapExerciseInDay`'s terminal check: only `moved` was tested; `== 'moved'` alone passed | FIXED (tests): `moved` and `dropped`, for swap and for shorten |
| 7 | B | P2 | `shortenDay`'s IST-safe instant was not asserted (only the swap's) | FIXED (test) |
| 8 | B | P2 | `utcDateOfIstDateStr` had no test of its own; it also rolled an impossible day over to another day (`2026-13-45`) | FIXED: null for a day that does not exist; `test/core/utc_date_of_ist_date_str_test.dart`; `dayLabel` now reads through it (one parser) |
| 9 | B | P2 | Both Train screens were guarded by string-presence pins: removing the screen's own tally of refused days announced them as scheduled with every test green (the bug the change set out to fix) | FIXED: the decisions moved into pure `TemplateAssignCopy.scheduleMessages` and `builderLine`; the screens hold no tally and no text; behaviour tests on the functions, presence pins on the two call sites |
| 10 | B | P3 | `unscheduleTemplateFromDate`'s `true` for a completed day was untested | FIXED (test) |
| 11 | B | P3 | A `dropped` row was answered "That workout was moved to another day." | FIXED: "That workout is no longer on that day." (both coach maps); the service message says "moved or dropped" |
| 12 | B | P3 | `cleanSyncTemplateSchedule` ignores the new `false` of a failed restore | NO CHANGE: the failing call itself logs `template_unschedule_restore_failed` and keeps the backup (the pre-fix code lost it); the caller has nothing else to decide. Re-read at `template_service.dart` |
| 13 | C | P2 | The 30-minute rule's key (`outcomeNote`) was not pinned: keying on `outcomeLabel` passed | FIXED (test): note-only kept, label-only not |
| 14 | C | P2 | The template preview test never asserted `willSkip` for a moved / dropped day: `isCompleted \|\| isTerminal` passed and would badge a day SKIP (DONE) that is still written | FIXED (test) |
| 15 | C | P3 | `PendingToolIntentsNotifier.prune()` (no caller in `lib/` today) would cut the amber pill at 5 minutes | FIXED: a noted intent is kept; test |
| 16 | C | P3 | `dayLabel`'s `day.day != d` clause was redundant | FIXED by finding 8 (the function is three lines over the one parser) |
| 17 | D | P3 | A stale `reason:` string ("on a failed apply") in `goal_target_weight_two_doors_behavioral_test.dart` | FIXED |
| 18 | D | P3 | `tool_dispatcher_telemetry_gaps_test.dart` test 5 calls the behavioural file its behaviour, but no test executed the event | FIXED by finding 5 |
| 19 | D | P3 | The all-completed regenerate failure is checked by `startsWith` + `contains`, not an exact string | NO CHANGE: the exact sentence shape is pinned literally by the hotel all-fail test and `tool_outcome_test.dart`; this test pins the lead and the reason, and its day list depends on the planner's layout |
| 20 | D | P3 | The developer strings of a refused destination were no longer asserted anywhere | FIXED (tests): read from the logged `_failed` event |

## My own measurements while folding

- Every seat claim was re-read by me at the cited line before folding. Finding 1 was confirmed against the
  committed handler (the two awaits after `movedRes`, and the one after `dropRes`, sat inside the outer `try`
  whose `catch` records a gap and counts nothing).
- Tests green on the folded tree (each file named): `coach_apply_write_result_behavioral_test.dart` and
  `swap_shorten_write_result_test.dart` (46 together), `template_assign_write_result_test.dart` (21),
  `test/core/utc_date_of_ist_date_str_test.dart` (4), `tool_outcome_test.dart`,
  `coach_preview_terminal_row_test.dart`, `dispatched_card_filter_test.dart`,
  `test/features/ai_coach/pending_tool_intents_provider_test.dart`,
  `goal_target_weight_two_doors_behavioral_test.dart`, `reschedule_week_terminal_row_test.dart`.
- Mutants run by me on the folds: 31, each applied once (marker count 1), none a compile error, the file restored
  after each, ALL red. They are listed in diagnose `7c2e91` ("B-pass fold"). The first run had 30 with one
  survivor: the new rollover check in `utcDateOfIstDateStr` compared year, month and day, and dropping the day
  clause changed nothing. That was a redundant clause, not a missing test: the check is now month and day (month
  catches `2026-13-15`, day catches `2026-01-366`), each with its own mutant red.
- Seat mutants (36 in all): A 6 of 10 killed (3 survivors are findings 1, 2 and 3; 1 equivalent, finding 4);
  B 3 of 9 killed (6 survivors are findings 6 to 10); C 14 of 17 killed (2 survivors are findings 13 and 14;
  1 equivalent, finding 16). Each survivor is now red or its code is gone.
- The 50 mutants of the build were run at `d33fa266`; the folds renamed one flag and reworded one sentence
  they targeted, and the fold mutants n03 and n17 take their place.

## Delta seat (the folds change product code)

One fresh context-blind Sonnet seat on the staged fold diff (same command list; it was given the 31 fold mutants).
No P0/P1. Five findings, numbered on from the table above:

| # | Sev | Finding | Disposition |
|---|---|---|---|
| 21 | P2 | "No test makes the injury loop throw" | FALSE ALARM: the test is `injury: a day that THROWS is listed as an error` in `test/contracts/swap_shorten_write_result_test.dart` (the seat ran the other behavioural file); mutant n06 is red against it |
| 22 | P2 | The swap-exercise mapper's `workout_moved` sentence was unpinned (reverting that one line survived) | FIXED, and the reading corrected: the swap handler's own terminal-row guard (a `ConcurrentEditException`) answers a moved / dropped day before the service runs, so the mapper's case is reached only when the row changes between the two reads. One constant now holds the sentence for both mappers; the swap mapper is `@visibleForTesting static` and pinned directly; two tests pin what the handler answers on a moved and a dropped day (row byte-identical). Mutants n17, n38, n39 |
| 23 | P3 | `prune()` now kept a noted intent for ever | FIXED: kept until `kToolIntentTtl + kPartialPillVisibleFor` after it was created (the last moment the screen's filter can still show its pill); the two constants live in `models/tool_intent.dart`. Mutants n29, n36, n37 |
| 24 | P3 (treated as P2) | The folds made `utcDateOfIstDateStr` return null for a day that does not exist, but four dispatcher callers fell back to `DateTime.now()` (or to the destination instant): a reshuffle onto `2026-02-30`, which the server's pattern admits, would have written the moved workout under TODAY's key; before the fold the same input rolled over to 2 March | FIXED: reschedule resolves both days before any write and lists the move (or drop) as `invalid_date`; log set refuses an impossible date. Five tests (today's row byte-identical, no write attempted, a real date still logs). Mutants n32 to n35. `SwapService`'s two `?? DateTime.parse(date)` are left: both run only after the row was found under `schedule_<that string>`, and every schedule key is written through `istDateStr` |
| 25 | P3 | `wroteRows` when a move's `fromDate` equals its `toDate` | NO CHANGE (equivalent): on that path the destination write is the stamp write, and `results` is non-empty whenever it proceeds, so `_settle` already returns a success; no input separates the two flags |

## Checked clean (seats)

- A no-gap success carries the same keys as before the change in all six handlers (seat A, against
  `origin/main`); the `_failed` event is logged in every case it was logged before.
- `unscheduleTemplateFromDate`'s new `bool` has no caller that mishandles `false`; the write seam is read inside
  the lock, before any read or write, and is null unless a test sets it (seat B; moving it after the put turned
  12 tests red).
- The terminal check sits before the `completed` check and the two sets are disjoint; neither swap nor shorten
  does week or weekday arithmetic on the instant (seat B).
- `copyWith` cannot leave a stale note on an intent that is not `executed`; `confirm` makes one state write; the
  sheet's new condition is the old one plus gaps; the extracted pill renders the three old states exactly as
  the private method did (seat C, read).
- The four repointed tests: every changed assertion follows from a recorded decision and none is looser about
  anything that did not change; `dayLabel` in an expectation is not circular (it is pinned by literals in
  `tool_outcome_test.dart`) (seat D).

## Noted, out of scope

- `A -> B` then `B -> A` in one reschedule list, and a drop listed after a move onto the same day: planner
  ordering, older than this change (`e8f4a3` finding 6).
- The source sweep `droppedUpsertResults` checks that a result is bound, not that it is read (seat B): stated
  in the test; the three files it guards read every result today.
- OI-543, OI-544 (filed by the build).

## Tuning entry
- **2026-11-30** - blast-radius account - 25 findings; 1 false_alarm (a delta seat that ran one of two behavioural files and reported the other's test as missing: name every test file a claim of "no test" was checked against); tuning: three narrow mutating seats plus one read-only seat for the test-only diff worked (36 seat mutants, 12 real survivors); two things to repeat: (1) list the author's own mutants in the brief so a seat aims where they are not (every survivor was outside that list), (2) a seat that runs short should be told to say which task it skipped, and that task goes to a small read-only seat on git objects, which can run beside a mutating seat; one thing to change: a screen guarded only by a source-text pin is a finding class of its own (finding 9: the bug the change fixed could return with all tests green), so ask each seat "which behaviour here is pinned only by a string in a source file?"
