---
reviewed_at: 2026-12-30T12:00:00+05:30
staged_against: 35dbf003d
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, unawaited_no_error_sink, missing_input]
findings_count: 4
verdict: accepted
---

# Code Review - 35dbf003d (PR 750, welcome back)

Swap engine (`workoutHost` reachable from `welcomeBack` only; `rescuedDate` derived from the live host row; no other origin changes), the re-engagement run (PostgREST filters, once-a-day guard, dry run) and the Deno suite (8 passed) were read and found sound. Findings:

## Finding 1 - P2 - writer_reader_drift
- **file:line:** lib/features/home/providers/welcome_back_provider.dart:60-135 (store reads at 106-122)
- **claim:** The plan (section 1) says the provider watches the stores' revisions "as the question's does". It watches only `welcomeBackRevisionProvider`. `MissedQuestionStore.revision` (a private `_storeRevision` in missed_question_provider.dart:54) is not watched, yet `ask` reads `store.week(...)`, `outcome` and `partOfDay`. `MissedQuestionCard.initState` calls `_store.sync()` after the first build, and a server answer from another phone or the 8 PM path lands there. Scenario: Friday, card up with "What got in the way?" for Thursday; sync brings Thursday's week answered; the card still offers the button until some other watched input changes.
- **verification:** `grep -n "revision\|_storeRevision" lib/features/home/providers/welcome_back_provider.dart`
- **suggested-fix:** make `_storeRevision` public (or watch `MissedQuestionStore.instance.revision` the same way) in `welcomeBackProvider`; add a widget test that answers the week after the card is shown.
- **status:** accepted, fixed (watches the question store's revision; test "answered elsewhere while the card stands").

## Finding 2 - P2 - blast_radius_mismatch (cost on the hot path)
- **file:line:** lib/features/home/providers/welcome_back_provider.dart:81 (`swaps.trainedOn(today)`), lib/core/services/swap_service.dart:419 and 428-445
- **claim:** For EVERY signed-in user with a profile, on every rebuild (todayWorkout, profile, sick, noGym, firstWeek, streak, store revisions, and `missedQuestionProvider` now watches this provider), `trainedOn(today)` runs: today is usually not `completed`, so `_hasAnyLogs` calls `datesWithExerciseLogs()`, a regex over every `workoutBox` key. `missedRun()` then builds its OWN lazy set and scans again. Two full key scans per rebuild before any cheap exit, also for people who trained yesterday. `_missed` also parses `UnfinishedWorkoutStore.read()` once per candidate day (up to 34 JSON decodes).
- **verification:** add a counter around `WorkoutReadService.datesWithExerciseLogs` in a provider test with a few thousand `exlog_` keys; one `container.read(welcomeBackProvider)` shows 2 scans.
- **suggested-fix:** exit before the scan: read yesterday's row first (completed or no planned workout means no card); use `exerciseLogsForIstDate`/the `exercise_log_index_<date>` key for the single-day question; share one `logDates` closure between `trainedOn(today)` and `missedRun`; hoist `UnfinishedWorkoutStore.read()` out of the loop.
- **status:** accepted, fixed (today is asked by its own index in `missedRun`, then one key pass and only when yesterday was not completed). The draft read per missed day stays: the card needs no draft, so it is one empty key.

## Finding 3 - P3 - guard_without_its_mirror
- **file:line:** lib/features/home/widgets/welcome_back_card.dart:96-101 (START TODAY), 105-110 (ask button)
- **claim:** `_busy` guards only `_move`. START TODAY calls `putAway()` then `widget.onStart()` with no latch; two taps in one frame (before the revision rebuild removes the card) call `onStart` twice. If `onStart` is then declined (a sheet the user cancels), the card is already put away for the whole break with today not started.
- **verification:** `tester.tap` twice without `pump` in welcome_back_card_test and count `onStart`.
- **suggested-fix:** set a local flag at the first tap (or call `onStart` first and `putAway` only when it returned a started workout).
- **status:** accepted, fixed (a tap after it was put away does nothing; test "two taps on START TODAY in one frame"). A start that is then cancelled leaves today's workout on its own card with its own START.

## Finding 4 - P3 - copy promise
- **file:line:** lib/core/copy/welcome_back_copy.dart:22-24
- **claim:** "Your streak starts again today." is shown on a workout day before anything is trained; if the person does not train, that is false. "Then {Lower} is left out this week." is true (Lower lands on the past day as missed) but the DO button gives no hint that it will then read as missed.
- **suggested-fix:** "Train today and your streak starts again."
- **status:** accepted, fixed with the suggested words.

## Founder triage notes
All four fixed in the commit after 35dbf003d; three breaks of the fixes were red.

## Tuning entry
- **2026-12-30** - blast-radius platform - 4 findings; 0 false_alarm; tuning: none (a provider that mirrors another provider's inputs should be diffed against that provider's watch list; a derived scan placed before the cheap exits runs for every user).
