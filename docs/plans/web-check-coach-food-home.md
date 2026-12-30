# Web check, second half: food days, coach, deleting a log, Home card

Execution: inline. Full pipeline. Branch `web-check-fixes`, on top of `web-check-screens` (PR 759, held); both land in
ONE merge, one web build. No schema change. Four units, built and committed apart: A, B+D, C-app, C-server. Only
C-server needs a deploy (`ai-proxy`, `weekly-report`), which waits for the founder's own yes; the app half works
without it. The free AI end is not touched. Founder decisions: chat of 2026-12-30/31 (O3, O6 to O9, O14).
Rounds 1 and 2 and a delta round are folded in.

## A. Low food days (O3)
Today: `_foodDays` (daily_burn.dart:205) counts every day with food at two meals, 340 kcal included. Readers of the
result: `dailyBurnProvider` -> `captainsLogProvider` (card, coach_block.dart) and `proposals_provider.dart`.
A1 rule, in `dailyBurnOf` / `dailyBurnThisWeek`, still pure: two new named parameters with defaults that keep today's
behaviour, `double? restingKcal` (null: no day is low) and `Map<String, LowDayAnswer> answers` (empty).
- Low day = a good logging day in the window under half of `restingKcal`.
- "That was all" -> counts, and is left out of the `cut` in `_estimate` (:277): it is known to be finished. Every other
  day under the cut keeps today's widening; the two lines are different on purpose (the cut is about spread, the
  question about days nobody eats by accident).
- "I missed some" -> does not count. No answer -> does not count.
- An answer holds for the rounded kcal it was given for; another total asks again.
- Limit: unanswered low days > 1/10 of (counted + unanswered low) days -> `DailyBurnGap.lowDays`. Order in `_missing`:
  foodDays, weighIns, lastWeighIn, lowDays, weekend, spread: today's order, or a user short of food AND weigh-ins would lose
  the "log more" suggestion (`logAskDue`). foodDays steps back for lowDays, which stands when the window is over the limit AND holds
  `kBurnMinFoodDays` with those days; with fewer it is foodDays. A window over the limit gives no number and the next
  shorter one is tried, as simulated. "I missed some" is not in that count.
  Simulated (400 users a row, day 56): 1/10 hides the number for 95 % of people with one fast day a week who do not
  answer and for 2 to 9 % of ordinary loggers; 0.05 for 18 to 34 % of those; 0.15 lets a third of the fasters through,
  54 % right. No limit: 42 % right.
- An answer about a day in Monday's window changes this week's number at once: intended (the user just told us).
- `isGoodLoggingDay` keeps its meaning for every other reader.
- Safety: while `veryLowIntake` (progress_review_findings.dart:259, the review's own rule) holds, nobody is asked, no
  "That was all" counts and there is no number: the line is "Your logged days are too low to read a number from." An app
  must not have somebody confirm 400 kcal a day. Evaluated in `dailyBurnProvider` over `recentDays(history.days,
  todayKey)`, the review's 28 days on purpose (it is about now), never inside daily_burn.dart (import cycle).
  `DailyBurnView.tooLow`; with it the card shows the line and asks nothing, and `burnCandidateProvider` gets no reading.
  It hides a number such a user may see today: intended. A median of 700 kcal is over that rule: asked and counted. Tests: that user sees no question; confirmed days under the floor give
  no lower-target card (`_stepOf`, burn_proposal.dart:150-200, guards on `kcalAsLogged`, which then equals `kcal`).
A2 readers of the gap: `logAskDue` (burn_proposal.dart:238) false for `lowDays`; `_burnNeedsMore`
(captains_log_text.dart:164) new line; the x of 14 count leaves low days out, and the question under it says why.
A3 inputs: `dailyBurnProvider`'s select also takes height, age, gender, body fat; `restingKcal` = `calculateBmr` with
the forecast's current weight and the usable body fat; 0 or a missing input -> null. Never the stored `bmr`.
`restingKcal` and `answers` go to BOTH calls in the provider (the reading and `lastWeeks`, :68-72).
A4 storage: `userBox['low_food_day_answers']` = `{date: {kcal, all}}` behind a small store and a Riverpod notifier that
`dailyBurnProvider` watches (rebuild on auth change, owner check before the write); a failed write says so and keeps the
question. Days older than the longest window go at each write. Local only: a new phone asks again.
A5 card: under the burn entry, newest first, one day at a time, days up to yesterday of the window that
answered, or of the longest one while there is no number: "Only 340
kcal logged on 28 Dec. Was that all you ate?" [That was all] [I missed some]. More waiting: "2 more low days wait for
your answer." Limit line: "Answer for your low days to get your own number." No pop-up. Also shown beside a number.
Tests: a day between the two lines is not asked about and still widens; a clean 42-day window asks nothing about day 50.

## B. Deleting a logged exercise (O7)
`WorkoutWriteService.deleteLog` (:1880) has no caller. `EditWorkoutLogSheet._buildEditRow` gets a 48 px delete button
with a confirm ("Delete Plank from this day?"), then `deleteLog(allowUndo: false, source: editSheet)` and the six
invalidations of `_save` on the captured container. The row leaves the sheet, its controllers are disposed after the
frame; unsaved edits of other rows stay. A day marked done stays done; with the last exercise the confirm says so.
A failed delete keeps the row and says so. DELETE is off while SAVE runs and SAVE while a delete runs. Tests: cloud tombstone queued, index clean, no `undo_` key, readers refresh, the
same exercise logged again after a delete stays, a done day without logs still reads done on the calendar, in the
streak and in the receipt (which then lists nothing and does not throw).

## C-app. Coach names and finished days (O6, O8)
C1 one function `coachExerciseRow(idOrName)` = `SwapService.resolveCoachExercise`; the four name-only copies call it:
`coachExerciseNameForId` (tool_dispatcher:2308), `_resolveExerciseName` (tool_confirm_card:403),
`_resolveExerciseNameForDedup` (ai_coach_provider:1949), diff_preview/swap_exercise_diff.dart:103. The card remembers its
answer (a name lookup walks both boxes) instead of asking in every build. A name nobody knows is stored as typed, as
today; rows already stored under a typed name are not moved. The cloud's `exercise_id` is the name, so the library name
also makes the coach's history lookup find these logs. `log_set` stores the ROW's id and name (:524 stores the typed
text today). `stillThere` in the swap (:372) and `swapExerciseInDay`'s from-lookup compare through the resolved row too.
C2 last step of `coachExerciseByName`, after every real name and alias: `common_exercise_names.dart`, everyday name ->
library name. Not `name_aliases` data: that is searched by the pickers and copied to the cloud library, so it would need
a library version, a reseed migration and a deploy. Comparison in this step only: hyphens as spaces, "db"/"bb"/"kb"
spelled out. Plurals are entries of the table, not a rule. `exerciseDuplicateKey` is not changed (it guards duplicate
names). Tests: about 150 names resolve to the expected id; every target exists; no entry equals a real name or alias;
"leg pres" and "row your boat" find nothing; own custom "Running" wins; log_set, swap and template end to end.
C3 not found: up to three closest names (word overlap, core rows first). With some: `"X" is not in your exercise library.
Did you mean A, B or C?`, else today's sentence. Swap: the same words appended to its own message.
C4 finished day: `_executeLogSet` still saves. `ToolExecutionResult.data` gets `day_already_done` and
`sets_before`, read by `logExercise` inside its lock and returned on `WriteResult`. `executedMessageFor` words it:
"Logged. This day was already complete." / "Logged. Plank already had 1 set on this day, now 2." The log card says
the same before the tap. `_maybeCompleteScheduledDay` already leaves a done day alone: pinned by a test.

## C-server (deploy: founder's yes)
S1 createCustomTemplate `name` text: named by training focus ("Upper Body Strength"), never by the user's name, a date or
"Custom", unless the user gives one. S2 the prompt: there is no delete tool; open the Workout tab, EDIT LOG on that day,
delete there. S3 OI-781 second half, the diff in `coach-next` (own_weight.ts + test). S4 week_facts.ts:105 stops
"Average RPE: N/A". Text pins updated where they name the changed lines: createCustomTemplate_test,
chat_suffix_test, parity_text_rules_test, captain_manual_*_test, week_facts_test:87. coach-one-rule.md rows. S2 is only true once the app half is live: app first.

## D. Home card (O14)
The dead tap was not reproduced (browser rig, 2026-12-30). Fixed faults:
D1 the card asks in place: "How long is your usual workout?" 30 / 45 / 60 (90 for advanced), 48 px, and "Not now" (the
3-day dismissal). One tap saves with `updateProfileIf` and an owner check. Another length than the plan uses: one
question, "Rebuild your workouts from today to fit N minutes?", then `replanFromToday(profile)`, extracted from Edit
Profile (:2585) and used by both; it reads the STORED
profile (repository, not the provider, which may lag) after the save; Edit Profile calls the same function: goal via `goalFormSeed`, `equipmentAccessOf`, `days_per_week` (default 4 as the form) and `chosenTrainingDays` of it,
injuries normalised as the form does (:370-377), `fitness_experience`, and `current_phase` of the progress; finished workouts are kept
(generateAndScheduleFromDate). A failed rebuild says "Saved. Your workouts could not be rebuilt; try again in Edit
Profile." and the old plan stays. 60 with nothing stored changes no plan: no
question.
D2 other missing fields still open the form; the dismiss target becomes 48 px.
D3 a form opened with `push` (profile_nudge_card.dart:48, body_fat_prompt_slot.dart:34, progress_review_screen.dart:70)
returns where it came from: BACK (:569) and SAVE (:2626) pop when they can, else go('/profile'). Tests: from Home, from
the review (which then reads again), the tab-tap question about
unsaved changes for a pushed form (BACK itself asks nothing today and stays so). features/profile/widgets/rank_chip_full_width.dart:41
checked the same way.
D4 SAVE stores a length only when one was stored or tapped (:365 seeds 60, :2306 writes it).
D5 setup step 04 asks it, 60 preselected and visible (90 offered when ADVANCED is chosen there; back
to 60 when it is changed), carried in `data` by details_screen and plan_screen (ADJUST PLAN keeps it) into completeOnboarding's profile map,
which is saved before the first plan is generated (onboarding_provider.dart: saveProfile, then generateAndSchedule).
The key is new in that map and is written only when it was asked: the chat setup (onboarding_chat_screen.dart:724) does
not ask, stores nothing, and the Home card asks. Sync already carries the column (:965, user_repository.dart:1566).

## Tests and landing
One behavioural test per fix, red against today's code; one diagnose-doc per fix; SoT rows `daily_burn`, the answers,
session length. Large-text tests for grown layouts. docs/audit/web-check-2026-12-30.closure.yaml, O1 to O14.
