# First month, piece 3b: sick days

Tier L (migration, schedule writes, Edge Functions). Inline, branch `fm-sick-days` on top of 3a, PR into
`develop`. Agreed by the founder 2026-12-28.

## The rule

"I'm sick" makes today and the next two days sick days (a day already done is left out). On the last one Home
asks "Still unwell?"; one tap adds the next three. "I'm better" ends today's and every later one.

- **Protected** day: its row becomes a rest day (`type` and `status` `rest`, no exercises) with
  `reason: 'sick'`. The streak walk, the server's freeze settle, adherence and rank already leave a rest day
  out, so the streak holds, does not grow and spends no freeze.
- **Unprotected** day: the row stays the workout it was, with `reason: 'sick'`. The streak rules are the normal
  ones; the reminders are silent.
- Protected days in any 90 calendar days: free 7, PRO 21 (`protectedSickDays`, pure). Said before the tap.
- `reason` is one of the keys a day swap leaves with the date and the server's day reader already returns, so no
  other database function changes.

## Where it lives: `workoutBox['sick_days']`, `public.user_sick_days`

`SickDaysStore` holds, per date, protected or not, whether it was ended, and the day's own row as it was
(`o`), which "I'm better" puts back. The rows are a projection of this store, so nothing that rewrites rows can
lose a sick day or its workout:

- `WorkoutWriteService.upsertScheduled`, the one writer of a planned row, asks the store: on a protected sick day
  from today on a rebuild (`planGenerator`, `schedSwap`: Edit Profile, a new phase, an extra week) becomes the
  day's kept workout and the row stays rest; a completed row passes; any other writer is refused.
- `SickDaysService.reconcile()` makes the rows match the store again: after a restore, on return to the app, and
  after each change. It runs in full any number of times. Store first, then rows; an ended day keeps its workout
  in the store until the row is back.
- A row is only put back while it still is the sick row, never over a completed one.

Two phones merge day by day (from the review: a phone that stayed open used to undo "I'm better" of the other): the
later word on a day wins (`c`), and so does the later copy of its workout (`r`); what stands beside the days carries
its own time, the sore places together as one value. The time is the phone's own clock: one that runs a day ahead wins
that day. A phone looks at the server before it sends, and again after an hour. One row per user in the cloud
(`record_sick_days(days, at)`, the server's clock caps `at`). The kept workouts go along, so a second phone or a reinstall can put a day back.
Dates older than 100 days are dropped. The workout of a past day stays as long: an extra week and a repeated
phase copy past days, and read them through `asPlanned(row)`, else they would copy the rest.

The week rows are pushed after each change and at every return to the app while a day stands (`SwapService.pushPlan`;
an unchanged week is not sent): the server's reminders read them.

## Locks

`DaySwapRules.isSick(row)`: `lockOf` and `rescueLockOf` answer `sick`; `isRescueHost` and `isMissed` say no;
`swapScheduledDays` refuses either date (Edit Profile's day mover goes there directly); assigning a template
refuses a sick day; the coach's plan-changing tools answer "You're on sick days. Tap I'M BETTER on Home
first." while a sick day stands. No question about a missed sick day.

## Server

`isMutedDay(row)` (`_shared/strip_day.ts`, `reason === "sick"`) takes a day out of `loadPlannedToday` (9 PM nudge,
early reminder, early message), out of `streak-guardian`, and out of the morning message's line about today (rest
line included). The morning message is written at 02:00, so `morning-alert` asks `user_sick_days` again when it sends:
whoever is sick that day gets none, the Monday sentence included (from the final review). The app's day cards leave sick days out too. `re-engagement` and `protein-gap-alert`, which read no schedule,
ask `user_sick_days` (`_shared/sick_today.ts`). A plateau notice, a celebration and a payment message are no reminders.

## Screens

- Missed card: Another reason gains "Sick or hurt" with "I'm sick" ("Something hurts" comes with 3d).
- Home, in the place of the streak warning: "Sick days", "Until {day}", I'M BETTER; on the last day "Still unwell?",
  3 MORE DAYS / I'M BETTER. The red banner is hidden on a sick day.
- Week strip and Train's week: grey-blue S / "Sick day", never red.

An unprotected sick day keeps its workout, but nobody is asked to train on it: it is not the next workout (finish
screen, rest-day line, recap, aim, first week, missed-workout card), and no reminder is promised for it. In "N of M this week" it counts as ever.
The last day without a gym is asked about also while sick, below the sick card.

## Limits, accepted

- A reinstall in the seconds between the plan's push and the sick days' own send leaves up to three rest days
  without "I'm better"; they pass by themselves. Holding the plan back instead would let reminders through.

## Risk

Switch `configBox['disable_sick_days']`: no way in, no hook, no new hold on a row; a running sick period is ended
by "I'm better", which stays and still puts the workouts back. Plan generator untouched. The plan still ends on the same date.

## Tests

Pure rule over the 90-day window. Store and service over real Hive: a rebuild through the real Edit Profile path
during sick days, a phase build, an extra week, a restore merge, a crash between store and row (each half alone),
ended on another phone, another account. Streak walk and freeze: protected holds, unprotected breaks as normal.
Swaps and coach refused. SQL rehearsal. Deno: each function silent on a sick day, unchanged otherwise. Widgets.
