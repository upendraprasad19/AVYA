---
reviewed_at: 2026-12-24T10:50:58+05:30
staged_against: 493a7a748ee146bcba35923858f177e6b58fcd17
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input]
findings_count: 9
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding is terminal, GitHub's 17 checks were green on the reviewed branch head 8eb723a53 (PR 631)
---

# Code Review — 493a7a748 (R1, the usual training time card, dark behind enable_reminder_time; PR 631, head 8eb723a53)

Method: the diff `493a7a748^..493a7a748` read in full; the R1 files are byte-identical at head 8eb723a53 (`git diff 493a7a748 HEAD` empty for them). The rule hand-checked with a Python port (`cr_rule.py`); the two R1 test files run green in a copy (`usual_start_test` 8 tests, 34 s with the compile; `usual_time_card_behavioral_test` 17 tests, 47 s with the compile, 8 s of tests). Eight mutants of my own (list in Seat notes). No product code defect found; three P2 and six P3, most of them holes in what the tests pin or sentences that are not true.

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** lib/features/train/services/usual_start_reader.dart:21 (test: test/contracts/usual_time_card_behavioral_test.dart, `workout(...)` helper and the first test)
- **claim:** No test has a workout finished TODAY. The writer stores the session under the day it was finished (`recordSessionChanges`, workout_write_service.dart:186, called from train_provider.dart:2930), so the workout the user has just done is the key `i = 0` of the walk. Mutant 1, `var i = 1`, leaves the whole behavioural file (17 of 17) and `signed_out_provider_rebuild_behavioral_test` (284 of 284) green. With that mutant the card comes one workout late and the plan's "from the fifth workout" (plan "What a user sees") is false; the fixtures start at day -1 (`evenings()`, `_fiveEvenings`).
- **verification:** in the copy, `for (var i = 0; ...` to `i = 1` in usual_start_reader.dart; run `usual_time_card_behavioral_test.dart` and the signed-out test: both pass.
- **suggested-fix:** one case in the reader test: a workout at day 0 is in `starts()` and is the first of the list; a card test with the fifth workout done today.
- **status:** fixed: the reader test holds a workout finished today; mutant red.

## Finding 2 — P2 — guard_without_its_mirror
- **file:line:** lib/features/profile/providers/proposals_provider.dart:556 (`ref.watch(calendarWeekProvider)`)
- **claim:** The provider's follow of the calendar week (the plan's "a new day, a workout written") is pinned by nothing. The behavioural test overrides `calendarWeekProvider` with a `_Week` that returns an empty list for ever, and every `raised()` / `open()` invalidates `reminderTimeCandidateProvider` by hand, so a provider that never rebuilds on its own is indistinguishable. Mutant 3 (the line removed) left the behavioural file 17 of 17 and the signed-out test 284 of 284 green (my first run of it printed RED with no failing test named; it was a tool message, a rerun was green). The real chain (train_provider.dart:2994 `ref.invalidate(calendarWeekProvider)` after the session record, the strip rebuild) is what makes the fifth workout show a card, and nothing would notice its loss.
- **verification:** copy, delete lines 556 only; `sh capped_test.sh --timeout 90s test/contracts/usual_time_card_behavioral_test.dart` passes.
- **suggested-fix:** a test with the real `CalendarWeekNotifier` (or one that counts builds): record a fifth session through `recordSessionChanges`, invalidate only `calendarWeekProvider`, expect the card without touching the candidate provider.
- **status:** fixed: the fifth workout is stored while the card's provider is listened to, and the week is read again: the card comes. Mutant red.

## Finding 3 — P2 — writer_reader_drift
- **file:line:** docs/plans/athlete-state-r1-usual-start.md:10 and docs/plan-reviews/r1-usual-start.md:15 (the claim); lib/core/services/sync/sync_workout.dart:3174, 3234 (the facts); lib/features/profile/providers/proposals_provider.dart:554 (the reader)
- **claim:** "A new phone holds five starts only after five workouts on it" is false. `_restoreSessionChanges` reads ALL rows of `user_session_changes` (`_fetchSessionChangesRows`, no window) and `mergeRestoredSessionChanges` adds them under their IST day, `started_at` intact; the restore is on by default (`SyncFlags.sessionChangesSyncEnabled`, sync_flags.dart:782, off only with `disable_session_changes_sync`) and is run by `checkAndSync` as an UNAWAITED op of its own (sync_service.dart:1570), so it ends after `restoreSettledForCurrentUser`. The v2 plan had a marker for exactly this and v3 cut it on the false sentence. Effect: on a new phone or a re-login, `_ownLogsAreBack` turns true, the provider builds on the records that are there (often none), and nothing it watches changes when the records land (not the restore tick, which is the profile and log restore; `calendarWeekProvider` only if Home's `invalidateOnRetry` runs afterwards). The card can be missing until the next workout write or day rollover. Small and dark, but the plan's reason for a cut is wrong.
- **verification:** read sync_workout.dart:3174-3260 and sync_service.dart:1566-1572; grep `restoreCompletedTick` in proposals_provider.dart: only through `_ownLogsAreBack`.
- **suggested-fix:** either watch what the restore of the records bumps (a tick, or the marker `cloud_restored_session_changes` read at build) or write in the plan that the card may come late after a restore, and drop the false sentence from plan and record.
- **status:** fixed: the plan and the record say what happens (the card is missing until the records are back, never wrong). No marker: T2 and T4 live without one.

## Finding 4 — P3 — guard_without_its_mirror
- **file:line:** lib/features/profile/widgets/proposal_cards.dart:213 (`if (to is! String) return false;`)
- **claim:** The plan promises "a payload without `value` (the bare one of a test) records nothing" and lists a bare r1 in `proposal_pro_gate_test`, but that test was changed in this commit to hand r1 a full payload, and no test taps an r1 without `value`. Mutant 4 (the line removed) is green in both `usual_time_card_behavioral_test` (17/17) and `proposal_pro_gate_test` (14/14). By reading, without the line the accept writes `preferred_workout_time: null` over the stored time, and then `clockWords(to)` on a dynamic null throws after the write; a payload with `value: 'x'` writes `x`: the guard checks the type, not the shape.
- **verification:** copy, delete line 213; run both files.
- **suggested-fix:** a test with `payload: const {}` that expects no write, no record; consider `clockOf(to) == to` instead of `is String`.
- **status:** fixed: only a time of day is written; null, a text and a number are tested. Mutant red.

## Finding 5 — P3 — guard_without_its_mirror
- **file:line:** test/contracts/usual_time_card_behavioral_test.dart:283; docs/ship_dark_pending_review.yaml (the new row, "no read of the stored sessions"); plan "Switch off"
- **claim:** The test is called "...and no session is read with the card's own switch off" and the ship-dark row cites it for "no read of the stored sessions", but the body only asserts `raised()` is null. Mutant 8 (the switch tested after `recentStarts` instead of first) has the same output and the behavioural file stays green (17/17). Mutant 5 (the switch removed) is red, so the output is pinned, the "no read" is not.
- **verification:** copy, remove the first-line `ReminderTimeFlag.enabled` test, add `if (!ReminderTimeFlag.enabled) return null;` after `if (start == null) return null;`.
- **suggested-fix:** count reads (a box whose `get` counts, or a spy on `recentStarts`) or drop the claim from the test name and the row.
- **status:** fixed: with the box closed the walk reports an error; switched off, nothing is reported. Mutant red. The title no longer claims what the test does not show.

## Finding 6 — P3 — writer_reader_drift (doc)
- **file:line:** docs/architecture/athlete-state.md:29
- **claim:** The "Session changes (stored facts)" row still says its readers are "the three rows below (AS5c-1, AS5c-2, AS5b-3)" and its test is "only the writer, the save, the sync and the three cards' readers touch the store". The diff added the R1 row ABOVE (line 22), made the test say four, and the SoT registry, train/CLAUDE.md and services/CLAUDE.md say four. This row is false twice: three, and "below".
- **verification:** `sed -n 29p docs/architecture/athlete-state.md`; the test title at session_changes_walks_and_scans_test.dart ("four cards").
- **suggested-fix:** "the four rows (R1 above, AS5c-1, AS5c-2, AS5b-3)" and "four cards' readers".
- **status:** fixed: four cards, named.

## Finding 7 — P3 — writer_reader_drift (doc)
- **file:line:** docs/architecture/functionality-flow.md:288 (PROF-27); same words in the commit message
- **claim:** "at least 7 in 10 ... began within an hour of each other" is not the rule. `usualStartMinute` counts the starts within 60 minutes of ONE start (a window of 120 minutes), so starts two hours apart can be one habit: `[300, 360, 420, 360, 360]` (5:00, 6:00, 7:00, 6:00, 6:00) gives 06:00 (Python port, same arithmetic as usual_start.dart; the Dart test only goes to 60 and 61 from an anchor). The registry row in athlete-state.md ("within an hour of one") is right.
- **suggested-fix:** "within an hour of one of them".
- **status:** fixed in PROF-27; the commit message stays as it is.

## Finding 8 — P3 — blast_radius_mismatch / copy
- **file:line:** lib/features/profile/providers/proposals_provider.dart:560; lib/core/copy/proposal_copy.dart (`r1Change`); plan D2 "so a change shows when the screen is opened again"
- **claim:** The card says "Your coach reads it, and so does the workout reminder." The reminder switch is read once when the card is built and watched by nothing. A user who turns the workout reminder OFF in Notifications while Home's `proposalsProvider` (autoDispose, alive while Home is mounted) holds the card keeps a card whose second sentence is no longer true, until the profile, the calendar week, the decisions or the restore tick change. The plan's "when the screen is opened again" holds only if nothing keeps the provider alive; Home does. Tapping it still writes a time (right, it is the profile) but the sentence is wrong for that user. I did not run a widget test with Home mounted.
- **suggested-fix:** watch the preferences (a small provider over `NotificationPrefsRepository`), or say it in the plan as accepted.
- **status:** accepted, as the plan says (D2): the switch is read when the card is built, and a change shows when the screen is opened again.

## Finding 9 — P3 — blast_radius_mismatch (record)
- **file:line:** docs/plan-reviews/r1-usual-start.md:6, 14-15
- **claim:** `review_rounds: 3` while the record lists two rounds (round 1: two seats on v1; round 2: one seat on v2, `needs-changes`, 1 P1 and 4 P2); the plan header says "three independent reviews". Two seats on one plan are one round for rule 4.12.1. The record then says `verdict: converged` for a v3 no reviewer saw. Not blocking (two rounds do satisfy the gate), but the number overstates. Also the record file and the ship-dark row are named for the branch `r1-usual-start`; the PR branch is `as4a4-burn-cards`; I did not check how `check_plan_review_record_exists.dart` resolves it.
- **suggested-fix:** `review_rounds: 2`, or list the third round; check the gate's branch lookup.
- **status:** fixed: two rounds. v3 folded the second; this review read the result.

## Founder triage notes
Dispositions by the author, 2026-12-24: 8 fixed, 1 accepted with the reason. The seat's open items: the full suite ran on GitHub for 8eb723a53 (17 checks, all green). The merge gate reads the record named after the branch (`docs/plan-reviews/as4a4-burn-cards.md`); the other three records name the same reviews.

## Tuning entry
- **2026-12-24** - blast-radius account - 9 findings; 0 false_alarm; tuning: a test for a card behind a ship-dark flag needs the boundary key of its walk (today), the real provider chain it relies on (not an override plus a hand invalidation), and a counter where a title says "no read"; none added to the skill yet.

## Seat notes

Result lines:
- C1 Rule: by hand and by Python port, all as the plan's D1. Five starts 23:30..00:10 give 00:00 (23:53 x5 also 00:00); 6:07 x5 gives 06:00 and 6:08 x5 gives 06:15; an even count of six (6:00 to 6:50) gives the mean of the middle two, 06:30; 3/3 and 4/2 two habits give none, 5 of 7 and 4 of 5 pass, 3 of 5 none; 60 apart is one habit, 61 not; a list of 11 is cut to the newest 10 (an odd 11th is ignored, a newest odd one counts); -10 x5 gives 23:45, 1440 x5 gives 00:00, [] and 4 starts give none. `0.7 * 10 == 7.0`, `0.7 * 5 == 3.5`, so 7 of 10 and 4 of 5 pass. The result is always in 0..1439. No defect. The window is 120 minutes wide (Finding 7).
- C2 Reader: 42 keys, today first (Finding 1: untested), stops at 10; one start a key, the earliest instant (a 23:40 start finished after midnight beats a 06:30 start of the same key: the plan accepts it); a session with no start, a start that is not a String or does not parse is skipped, and the key gives none; a future start is read as it is (no clamp, harmless); the minute is `istDateOf(utc instant)`, right for `Z`, `+00:00` and `+05:30`; no check of the number of completed sets (the record is written only after `markCompleted` and the finish guard blocks a zero-set finish, as far as I read); a cancelled or open workout writes no record; one left open overnight stands under its finish day with its true start. Restore: Finding 3.
- C3 Provider: follows `_mayAsk` (tier, decisions, token, restore tick), `calendarWeekProvider` (untested, Finding 2), the profile's clock. Misses: the reminder switch (Finding 8), the arrival of restored records (Finding 3), the day rollover except through the calendar week (same as T1 and T2). A decision from another phone reaches `proposalsProvider` through the decisions it watches. Account switch: the token. The switch is read as the server reads it (`enabled === false` only; `emissionMap` takes the plural key, then the singular). 44 minutes: none; 45: card; over midnight: the circle, tested. A stored text that is no time: none, card says "no set time", the accept overwrites it, tested.
- C4 Accept: profile first under the profile lock with `stillOwner`, record after (`_recordAfter` keeps the "stop on the other place" last answer; that is pinned by T2's test, which my mutant 7 turned red, and not by R1's own); the time changed meanwhile: nothing written or recorded, tested; another user: nothing, tested; a write that fails: `r1NotSaved`, nothing recorded, tapped again works, tested; a payload without value: Finding 4. T2: `_planShorter` has the same closure, the same copy (`ProposalCopy.notSaved`), the same order; I find no change in what it does. After a successful write the profile state is replaced, the card leaves at once, `context` is the ProposalCards one, which stays mounted.
- C5 Words: "You usually start training around 6:45 PM" is true for 5:00 AM and for 12:00 AM; "SET IT TO 12:45 AM" fits (pinned). "Your coach reads it, and so does the workout reminder" is true for every state except a reminder switched off while the card is up (Finding 8) and, until the server's flip, for everyone (the flag keeps the card dark). `clockWords` against the old `_formatTime` for all 24 hours: identical for `HH:MM` (12:xx PM, 00:xx AM); the Notifications screen only passes `HH:MM` (its options and `wakeUpTimeProvider`, which is `clockOf`), so the new `substring` cannot throw there; it says what it said (notification_rows test, my mutant 6 red).
- C6 Switch off: `ReminderTimeFlag.enabled` is the first line, so nothing of R1 is watched or read; the only new work is two `configBox` reads per rebuild of `proposalCandidatesProvider` and one more provider in its list. `enable_proposals` or `enable_captains_log` OFF: `ProposalsFlag.enabled` is false, no cards are mounted. The Notifications screen's formatter is shared and not behind the flag (output the same). "No read" is not pinned (Finding 5).
- C7 Tests: not vacuous where they assert (the rule's file reddens 4 of 8 under a sign flip); not clock, zone or order dependent (`setTestClockTo`, IST by construction, the helper builds UTC instants); not green by a fallback that I found; 8 s of tests after a 35-40 s compile each, fine for CI. Holes: Findings 1, 2, 4, 5. Mutants (my own, none in mut.py except 5):
  1. reader `for (var i = 0` to `i = 1`: SURVIVED (behavioural 17/17, signed-out 284/284).
  2. rule `clockMinutesBetween(a, s)` to `(s, a)`: RED (usual_start_test, 4 of 8 fail).
  3. provider, `ref.watch(calendarWeekProvider);` deleted: SURVIVED (behavioural 17/17 on the rerun; first run printed RED with no test named, a tool line; signed-out 284/284).
  4. accept, `if (to is! String) return false;` deleted: SURVIVED (behavioural 17/17, proposal_pro_gate 14/14).
  5. provider, `ReminderTimeFlag.enabled` removed from the first line: RED (2 tests). Same as mut.py number 19, counted anyway.
  6. Notifications screen `clockWords(t)` to `t`: RED (notification_rows_writer_to_reader_test, 4 fail).
  7. shared `_changeProfile`, `_recordAfter(...)` to `record()`: RED in T2's `session_length_card_behavioral_test` ("Don't suggest this" on the other place); SURVIVED in R1's own file (17/17).
  8. provider, the switch tested after `recentStarts` (same output, the walk runs with the switch off): SURVIVED (behavioural 17/17).
- C8 Docs, false statements found: Finding 3 (plan line 10 and record line 15), Finding 6 (athlete-state.md:29), Finding 7 (PROF-27), Finding 5's cite in the ship-dark row, Finding 9 (round count). Checked and true: OI-708 text, the design row, naming (usual start, R1, `workout_reminder_open` exists in migration 220), blast_radius.yaml (two account globs; the flag file is not listed, as for several siblings), ship-dark row (`WORKOUT_REMINDER_TIMING_BUILT` exists, reminder_timing.ts:7), SoT registry (reader entry, "four cards", the third writer of `preferred_workout_time`: edit_profile_screen.dart:2160, induction_service.dart:165-169, proposal_cards.dart:210), profile/train/services CLAUDE.md lines (four cards, `_changeProfile (T2, R1)`), AS7 figures (22 profiles, 10 without an early reminder: as7 plan line 45), the Edit Profile shape `HH:MM` (edit_profile_screen.dart:2132).

Not done:
- Did not run the whole suite, `flutter analyze` of the project, or deno (not allowed); CI's 17 green checks are taken as given.
- Did not mount Home with the reminder switched off in a widget test (Finding 8 is by reading).
- Did not run mutants against `proposals_flag_off_identity_test`, `athlete_state_registry_test` or `session_changes_walks_and_scans_test`; mutant 1 and 3 only against the two files named.
- Did not verify live Supabase state, the cloud restore on a real second phone, or that Home's tab stays mounted under a pushed Notifications route.
- Did not check how `check_plan_review_record_exists.dart` resolves the record by branch name (Finding 9).
- Did not run `validate_agent_diagnose_stanza.dart` (command not allowed); the stanza is in stanza_cr.md.
- Did not review the copy against the Wardroom brand soul or the psychology lens.
- Did not read the other unchanged tests that mention r1 (`proposal_card` tests, `ward_button_label_fits_test` beyond its one added line).
