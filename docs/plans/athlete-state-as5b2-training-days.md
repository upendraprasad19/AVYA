# AS5b-2: T1, train on the weekdays you really train (dark)

Date: 2026-12-23 (v3, after rounds 1 and 2). Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS5b and the T1 row of section 4. Follows AS3b (the decision log, the PRO key). Behind `enable_proposals` (default OFF).
**Two landings.** A: the memory and its readers (D3), dark and without a writer: nothing changes for anyone. B: the rule, the mover, the card and the words (D1, D2, D4); it needs A, or the next phase would undo an accept.
Execution mode: inline, one worktree per landing. Two plan reviews, then a B-pass per landing. No sync file, no migration, no Edge Function.

## What exists (read 2026-12-23)
- The fact: `trainingPattern` (`lib/features/train/services/training_pattern.dart`), ISO weekdays (1 = Monday), usable from 6 session days over 21 days with one in the last 14.
- The key `preferred_training_days` (userBox, 0 = Monday). Nothing ever creates it: each caller that passes `preferredDays` read it from the key first. Sign-out clears it with the box; it never syncs.
- Without it: `_getDayPattern(daysPerWeek)` (public `getDayPattern`), Mon Tue Thu Sat for any count but 3, 5 and 6.
- Paths that ignore the key: auto-advance (`pro_phase_advance.dart`), the coach planner (which counts the pattern from TODAY, not from Monday), the hold week (it copies week 3 or 4), the sign-in bootstrapper.
- `WorkoutWriteService.swapScheduledDays` exchanges two dates' rows and backups: all four keys or none, refuses a completed day, marks both dates so a restore cannot undo them. `DaySwapRules.landed` / `travelBackup` put one day's content on another date's identity (week, phase, hold stamps stay with the date).

## D1. When the card is raised
Pure `trainingDaysProposal(...)`, null unless all hold:
1. the fact is usable, `usualWeekdays` is not empty and has `days_per_week` entries (T1 moves days, never their number);
2. a margin, so a changing week does not flip the card back and forth: every day the plan would gain was trained on at least 3 of 4 of its occurrences in the pattern's window, every day it would lose on at most 1 of 4. `trainingPattern` gains `occurrences` (it already counts them);
3. at least one MOVABLE week differs. A movable week: a whole Monday to Sunday from next Monday to `plan_end`, all seven rows present, each `planned` or `rest` (`DaySwapRules.movableStatuses`, not a completed or `moved` one), with exactly as many sessions as usual days. Weeks with another count (a template added, a session removed) are left alone, by the rule and by the apply.
What the plan uses is read from the ROWS (the first differing movable week), never from the key or a default: after a reinstall, a "no" to Edit Profile's reschedule or a hold, only the rows are true. Already moved rows make the card moot; no engine exception is needed (AS3b-1 D1.6 for T1 is replaced by this).
Key: `t1:<ISO digits of the usual days>`, a label only. Returns after 14 days when declined. No Gentle.
Not in phase 1's last week: no week is left to move. The next phase's first weeks can raise it.

## D2. Accepting moves sessions
New `lib/features/train/services/training_days_mover.dart`. `move(days, fromMonday, owner)`:
1. Under `withPhaseAdvanceLock` (no phase build, no second run in the process) it re-reads the movable weeks from `fromMonday`, the date the card SHOWED; refused when that is not after today.
2. Per week, earliest week first: the k-th session belongs on the k-th usual day. One exchange (`swapScheduledDays`) at a time, each chosen from the rows as they are: the LAST session that must go later, else the FIRST that must go earlier; it changes places with its target day, which is then always a rest day. At most one exchange per session, the order never breaks, and a stop at any point followed by a second run ends in the same week (checked over every pair of day sets; date order alone gets stuck in 931 of 2941). The content is `landed` / `travelBackup` without the `is_swapped` / `original_date` marks, on rows and backups (this is the plan's new shape, not a user's day swap), with `arranged_at_ms`. It spends no swap allowance. Exercises, sets, swaps, templates' backups, volume steps and repeat pins travel with the session.
3. Each exchange checks the owner inside its lock and stops the run on a refusal or a failure. There is no roll-back across exchanges: every stop leaves whole sessions on real dates, and running again finishes, because the target is computed from the rows.
4. A read-back decides the result: `moved` (every movable week is on the days, also when nothing had to move), `partly`, `none`; `busy` when the lock is held (it is a try-lock: no waiting, no deadlock).
   Not the coach's reschedule planner: it handles one week, drops a session that does not fit and leaves `moved` rows.
5. One plan push after the lock, bounded, not awaited by the card.
Then the accept is recorded, only for `moved`: payload `{value: [1,3,5], before: [1,2,4], from: 2026-12-28}`, ISO weekdays. Killed between move and record: the rows are right and the card is moot; only D3's memory is missing, and the next phase may raise the card again.
The card: the T1 `Proposal` carries its days and its Monday. `onDecide` returns `FutureOr<bool>`, a Future for T1 only; every other code still answers at once (pinned); while a Future runs, the buttons are off, and a process-wide flag keeps Home's copy of the card from starting a second run. The gate runs first (AS3b-2); the move starts inside `onPro`, with the notifier and the owner taken before the first await, so a disposed card still records. The provider container is taken before the first await. After it: invalidate `currentPlanProvider`, `todayWorkoutProvider`, `calendarWeekProvider`, `aiInsightProvider`.

## D3. Keeping it (landing A)
The last recorded T1 accept is the memory: it syncs, survives sign-out and has an order. `chosenTrainingDays(daysPerWeek)` (`lib/features/train/services/chosen_training_days.dart`) returns the `value` of the last `t1` ACCEPT in the log that fits (a list of distinct ISO weekdays with `daysPerWeek` entries; a later decline or stop of the card says nothing about the days) as 0-based days; else the key's list, which is 0-based already, by the same test; else null, which is today's behaviour. With `enable_proposals` OFF it reads the key only.
Readers:
1. first plan (`train_provider.dart`), Edit Profile's reschedule, graduation: they read the key today;
2. auto-advance (`pro_phase_advance.dart`): passes nothing today;
3. the coach planner: without chosen days its pattern counts from the start day, as today. With them the block is laid on calendar weeks: the k-th chosen day holds the week's k-th workout, `week` and `day_of_week` are the calendar's, days before the start are skipped with their workout, and the block covers the same dates as today (start day, weeks times seven). Started on a Wednesday for Mon Wed Fri: Wed and Fri of this week, Mon of the next, nothing dropped. Preview and apply share the planner;
4. `holdWeek`: with chosen days the copied week is laid out on them while it is written (`layoutOn`: the k-th session of the source week on the k-th chosen day, rest rows on the others, order kept); a completed day keeps its row as today. The days are those chosen for the profile's `days_per_week`. A source week with a missing row or another number of sessions, and no chosen days, give the straight copy of today.
Not the sign-in bootstrapper: it builds a plan only when none could be restored, before the log is read. It uses the default days and the card can come again. The first plan reads the log as it is; an unread log gives today's behaviour.
Every user today has no accept and no key: the tests compare the written rows of the coach's rebuild and the hold week; the first plan, the automatic next phase and graduation are driven with a choice on real Hive; Edit Profile's call is pinned in its source (the same generator call as before). The two schedule generators store the days they are given in the key, as they do today, so after a flip back OFF the last days stay in use until the days per week change or a sign-out.
Going from 4 days to 3 and back to 4 brings the chosen days back.
Coach and app: no server function or tool states a weekday pattern; the rows of `coach-one-rule.md` stay.

## D4. Words (the founder confirms them before the flip)
Reason: `In the last 5 weeks you mostly trained on Mon, Wed and Fri. Your plan has Mon, Tue and Thu.` (the weeks are the pattern's own span, 3 to 8).
Change: `Your sessions move to Mon, Wed and Fri from Monday 28 Dec, and later phases use those days. The exercises stay the same. A week with another number of sessions stays as it is.` (the last sentence only when such a week exists)
Button: `MOVE MY DAYS`, alone, no `Full:` prefix (`Proposal.askLabel`, the one way an ask is drawn; N6 and R1 use it later).
While it runs the button says `MOVING...`. `partly`: `Some weeks are moved. Tap again to finish.` `none`: `Nothing was moved. Tap again to try again.` `busy`: `Your plan is being updated. Try again in a moment.`

Limits to tell the founder with the words: a real change of days gets its card after about 6 weeks; a user whose extra day changes every week gets none; nor does one who trains fewer or more days than planned.

## Files
A: new `chosen_training_days.dart`; changed `train_provider.dart`, `edit_profile_screen.dart`, `pro_phase_advance.dart`, `regenerate_plan_planner.dart`, `workout_schedule_write_service.dart`; a registry concept `chosen_training_days`.
B: new `training_days_proposal.dart`, `training_days_mover.dart` (both `lib/features/train/services/`); changed `training_pattern.dart` (one field), `proposals_provider.dart`, `proposal_catalogue.dart`, `proposal_card.dart`, `proposal_cards.dart`, `proposal_copy.dart`.
Not touched by either: `home_screen.dart`, `sync_service.dart`, `day_rollover_service.dart`, `supabase_service.dart`, `auth_session_bootstrapper.dart`, `workout_schedule_read_service.dart`, `workout_write_service.dart`, `swap_service.dart`, `plan_generator.dart`.
Each: blast-radius rows for its new files, naming, functionality flow, ship-dark entry, nested CLAUDE.md, the review record, the context budget, and whether a touched file is an input of the plan-generator sweeps. B: the pattern's second reader (`athlete_state_registry_test.dart`, `sot_registry.yaml`, the file's header, athlete-state.md).

## Tests (each mutated once)
A. `chosenTrainingDays`: accept, two accepts, a later stop, another count, a malformed value, key only, flag OFF, no owner, after sign-out and a restore of the log. Each reader on real Hive with and without a memory (without: rows equal to the base). The coach planner started on a Wednesday. The hold: every planned and chosen pair for `layoutOn`, a completed day, another count, the deload hold.
B. Rule: every branch, the margin's edges, Monday and Sunday, both index bases, no plan, a hold week, a template week, a partly moved plan. Mover, pure: all pairs, a stop at each exchange, a second run. Mover on real Hive in three zones (IST, UTC, east of IST): this week unchanged, every row's exercises kept, week and hold stamps stay with the date, backups travel, a failure at each exchange, a completed row appearing midway, an owner change midway, no allowance spent, no moved mark, the lock busy. Card: double tap, both places mounted, disposed during the move, free user, PRO lapsed, every other code still answers at once. Flag OFF identity.

## Round 1 (two seats, on v1): needs-changes. A: 4 P1, 8 P2, 3 P3. B: 2 P0, 6 P1, 8 P2, 5 P3
v1 built the coming weeks again. That could leave holes, lost PRO volume steps and hold stamps, and its "unchanged" was false. v2 moves sessions, reads the rows, and remembers the days in the decision log. Also folded: the coach planner's offsets, the hold week, the margin, the noon date, the invalidations, the async tap, the registries. Dropped: the engine exception, the key as marker, "two devices build one key".

## Round 2 (a fresh seat, on v2): needs-changes, 0 P0, 2 P1, 6 P2, 6 P3
P1: the exchange order (D2.2); the hold week holds today, so the mover refuses it (now laid out while written, D3.4). Folded too: the unread log, the bootstrapper dropped, the words, the busy answer, the container, two landings, the limits. The two stamps and the restore merge were checked and are sound.

## Confirming pass (the same seat, on v3): 0 P0, 0 P1, 3 P2, 4 P3, all on landing A, folded
The last accept that FITS; the coach planner on calendar weeks (a mid-week start lost the last session); the hold week asks for the profile's days. The exchange order and `layoutOn` were checked over all pairs.


## Code review of landing B (2026-12-23): what changed against D1 and D2
The margin holds for every differing movable week. `from` is the Monday of the first week that differs. The rest row a template's day becomes takes the stamps of its week. Every exchange refuses a week that has begun. One run at a time without the lock too. A "Don't suggest this" given on the other mount during the move is recorded again after the accept. No card before `restoreSettledForCurrentUser`.
