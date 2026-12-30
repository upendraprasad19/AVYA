# Welcome back: the card after two or more missed workouts, and three check-ins instead of one a day

Tier L (schedule write, Edge Function). Inline, branch `welcome-back`, PR into `main`. Agreed by the founder
2026-12-30, merge and the live noon message included. No migration, no build, no version bump.

## 1. When the card stands (`features/home/services/welcome_back.dart`, pure; `providers/welcome_back_provider.dart`)

`run` = the missed workouts since the person last trained: walk back from yesterday, at most 34 days. A day that was
trained (row `completed`, or any log) ends it. A day `SwapService.missedOn` calls missed is taken. Every other day
(rest, sick, no row, before the first day) is passed over. `missedOn` alone cannot say which: false there means both
"trained" and "nothing planned". So one new method, `SwapService.missedRun()`, asks trained first (`completed` or
`_hasAnyLogs`), then missed, with one lazy log-date pass and one anchor read for the whole walk; empty once today is trained or begun; `missedOn` and it
share one private check.

The card stands when `run` has 2 or more and none of these holds:

- signed out, profile empty, a phase being built, no row for today, or today's slot is not a day (plan over);
- today is done, has logs, or a workout is in progress, unfinished or "wasn't saved";
- sick days hold today, or days without a gym run (`sickSpanProvider`, `noGymProvider`): those cards come first;
- the first week is on and nothing was trained yet, or its question is open (`firstWeekProvider`): the list has it;
- (the provider watches the store's revision, `todayWorkoutProvider`, `phaseBuildRunningProvider`, as the question's does)
- it was put away on or after the first day of this run (so once per break; after 34 more days it may come again);
- `configBox['disable_welcome_back'] == true`.

It stands until something is chosen, a workout is trained, or X, on every day until then. That includes somebody who
opens the app daily and does not train: told to the founder and wanted. The first-week list may stand below it once
something was trained.

## 2. The card (`widgets/welcome_back_card.dart`, words in `core/copy/welcome_back_copy.dart`)

Between the restore banner and the missed question, same box as the question, X to close.

- Title "Good to see you, {name}." (no name: "Good to see you.")
- Workout day: "No catching up needed. Today is {Lower}." Button START TODAY: puts the card away, then Home's own
  `_startTodayWorkout`.
- Rest day: "No catching up needed. Today is a rest day. Next is {Arms} {tomorrow / on Monday}." No main button.
- Streak 0 and something was trained before: "Train today and your streak starts again." (rest day: "Your streak starts again with
  your next workout.")
- "Do {Tuesday}'s {Pull} instead" (rest day: "Do ... today"): the FIRST missed workout of this Monday-to-Sunday week,
  shown only when `preview` has no refusal. On a workout day it asks first, in the card: "Do Pull today? Then Lower is
  left out this week." DO PULL / KEEP LOWER (back to the card). On a rest day it moves at once, as the question's card does. A move that
  failed says so and the card stays.
- "What got in the way?": the existing question about the LAST missed workout of the run that is Monday to Saturday and
  whose week has no answer yet; absent when there is none. When the evening question about today is due (a morning
  person from 8 PM, today missed), it is about today, in the evening form: the 8 PM message asked about that. An older
  message may name another day than the card asks about; the question's eyebrow says which.

The streak warning and the missed question are hidden while it stands.

Kept in `workoutBox['welcome_back']`, one JSON string `{done_on, ask}` (phone only: a second phone may greet once
more). `done_on` is the IST day it was put away: by START TODAY, X, a move that was done (the past day still reads as missed,
so the run alone would bring the card back) or the question's link. `ask` is the missed day whose question was opened from it.
The store follows `MissedQuestionStore`: owner check, Hive first, a revision.

## 3. The missed question beside it (`missed_question_provider.dart`, `missed_question_card.dart`)

- Card standing: no question.
- Put away today with `ask`: the question about that day, until it has an outcome; eyebrow "THURSDAY'S UPPER" when the
  day is not yesterday. For an `ask` day the provider reads the record of THAT day's week, the workout's name from that
  day's row (now: always yesterday's), and today as the target (`from` 0); a day of an earlier week has no target, the
  preview refuses it. Tomorrow the normal rule is back.
- Put away today without `ask`: the question about yesterday does not follow it; the evening one about today does.
- `MissedQuestionStore._change` returns today when the week holds another day. New: a day opened this way
  (`takeWeek(day)`) replaces a record without answer and without outcome, nothing else: the rule of migration 233. Its
  `part_of_day` stays. An answer another phone gave in the meantime wins and the question goes, as today.
- The server refuses a `missed_on` older than 35 days: `ask` days are at most 34 days old.
- "Something hurts" from a day of an earlier week rebuilds from today, not from that day.
- Fewer than two missed: unchanged.

## 4. The swap (`DaySwapOrigin.welcomeBack`)

Spends no free move, like `missedCard`. dateA must be before today and missed, dateB today. Today may be a true rest
day (as now: mark, freeze refund) or a planned workout that passes every lock of its own (not started, not sick, not
done). On a workout day the two change places: Lower lies on the past day, planned, so it reads as missed there, that
day gets NO `rescued_into` mark, no freeze comes back and the streak does not change. Every other origin keeps its
rules: the wider host is asked for by this origin alone. In `swap_service.dart`:

- `_firstLock` and `_weekHostsRescue` / `_todayHostsRescue` get `workoutHost` (default false), true only from `preview`
  and `build` for this origin; `weekStates` never passes it, so the pickers show and refuse what they do now;
- `build`'s own guard (`isRescueHost(rowB)`, `!isRest(rowA)`) takes a planned non-rest `rowB` for this origin only, and
  asks that dateB is today and dateA before it;
- the mark, `settleRescueRefunds` and the streak re-count run only when the live `rowB` was a rescue host. `rescuedDate`
  is decided inside `build`, from that row, and set again on every call of `build`;
- `spendsAllowance` false for it. No `switch` over the enum exists outside it (compile check).

## 5. The noon message (`supabase/functions/re-engagement`)

- Sent when the person's last day in the app (`users.last_active_at`, IST day) was exactly 3, 7 or 14 days ago. One
  paged read (`fetchAllPages`, by `id`) per day of the three, from `<day>T00:00:00+05:30` to the next one (as UTC
  instants), `is_deleted` NULL or false. The old
  72-hour cutoff goes: at noon a Monday-evening user is 66 hours away on Thursday.
- This replaces both old paths, and is NOT the same set. No longer written to: somebody who opens the app but has a
  risk score of 0.5 (they were told "haven't heard from you"), somebody at any other day, a NULL `last_active_at`
  (onboarding stamps it). Agreed by the founder: "only on day 3, 7 and 14, then stop". The RPC stays, unused;
  `mapFallbackCandidates` and `reengagementCutoffDate` go with their tests.
- `last_active_at` is stamped at sign-in, by the app's start and by `record_open_day` (mig 227, forward only). With
  `disable_open_day_record` on, older stamps remain; that switch is off.
- The name: `coach_memory.preferred_name` when there is a memory row, none in private mode; without a row the first
  word of `users.full_name`. As now.
- The switch, sick days, words and screen as now.
- "Already sent today" was read from `coach_memory.updated_at`, which any write moves (OI-792): day 14 would be
  skipped, because no other message goes out in between. Instead the run itself is once a day: after `logCronStart` it
  asks `cron_call_log` for another row of this function since IST midnight with status `started` or `success` and an
  id below its own; one there = nothing is sent (`already_ran`). A run that died halfway is not repeated (at most
  once), one that `failed` on a read may be. Our own row missing (the insert failed): any such row stops the run. That
  question failing does not stop it. `already_ran` ends its own row `success`. Two runs at once: the lower id sends; if
  that one then fails before sending, that day has no message. A day without a cron run has none either; the next of
  the three days does. `markProactiveSent` stays.
- `{"dry_run": true}` (`readCronRunBody`): counts, sends and marks nothing. The body is read before `logCronStart`, which a dry run skips, so it
  never counts as today's run, and it asks for no other run; a body it does not know is 400 and a `failed` row. The live `cron.job`
  body is read before the deploy (migration 031: `{}`).

## Tests

- Pure: the run (rest, sick, trained, 34 days, week edge), when it stands, what it offers.
- Swap: workout day and rest day; no move spent, mark and refund only on a rest day; started, done, sick, a future
  dateA and another week refused; `missedCard`, `firstDay`, the pickers still refuse a workout day.
- Widget: the founder's case (6 days, Tue to Thu missed, back on Friday) with real Hive and engine; each button; the
  question from the link, its resume and its answer kept; back on a rest day, on a Monday; one missed = the old question;
  sick, no gym, unfinished, first week; narrow phone and large text.
- Home: the streak warning hidden; the question absent after START.
- Deno: days 2, 3, 4, 7, 14, 15 at IST edges, NULL, deleted, switched off, sick, second run, dry run.
- Readers of the past row that now holds Lower: streak, completion rate and the owed refunds are the same before and
  after a workout-day swap (real rows).
- Adjusted: `re-engagement/index_test.ts`, `message_test.ts`, `sick_today_test.ts` (order of sick and claim),
  `missed_workout_questions_writer_to_reader_test.dart`, the signed-out rebuild list, SoT registry, naming,
  `CRON_REGISTRY.md`, `schedule.md`, `notices.md`, blast radius of the new files; then the scans over `lib/`.
- Breaks: each guard of 1, 4 and 5 broken once, red.
