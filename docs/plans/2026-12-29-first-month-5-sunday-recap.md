# First month, piece 5: the free Sunday recap and the weekly aim

Tier L (migrations 234 and 236, three Edge Functions). Inline, branch `fm-recap` on top of piece 4, PR into `develop`. Agreed by
the founder 2026-12-28. No model call anywhere. PRO keeps its Sunday Brief and weekly report unchanged and has no aim.

## What a free user gets

1. **Sunday 20:00 IST, one message**: "3 workouts and 5 days of meals, {name}. See your week." or, without a workout,
   "Your plan is still here, {name}. One workout restarts it." Only with a workout due that week, not on a sick day, not
   with `weekly_recap` off, not to an app that lacks the screen (a `user_day_cards` row exists from build 55 on), not to
   somebody away for 14 days. It is the one message of the evening: `streak-guardian` (the missed-workout question and
   the streak message, 20:00) leaves out whom it is for, `workout-window-closing` (21:00) who really had it.
2. **The recap** (`/profile/recap`; the message opens it, and "See the recap" on Reports). On a Sunday this week, else the
   week that ended last Sunday. Seal `RECAP WK n`, headline, the week without red, three numbers, the rank row, the aim.
   - Headline: "3 of 3. That is how it starts." (first week), "3 of 3. A full week.", "1 of 2. One is still open today.",
     "2 of 3. You are still in it.", "A quiet week. Your plan is still here.", "A rest week. Your plan is still here."
   - Best lift: the heaviest set of the week with its reps; with body weight only, the most reps in one set. Meals: days
     with food. Protein: full days that are over with at least 90 % of the target. "days so far" on a Sunday.
   - Without a workout: meals, how many still wait, "1 to restart".
3. **One thing for next week**, asked on Sunday and on the Monday it starts:
   - no workout this week: "One workout, {day}";
   - else protein on fewer than 4 days: "Protein on 4 days"; after a missed protein aim a smaller one;
   - else the next workout, "{Monday}'s {Push}", and the rank it gives when one streak day is missing.
   The daily grams never change. A reminder is promised only when one reaches this person.
4. **Home**, from that Monday to Sunday: "This week's aim", n of goal, and "58 g more today makes it 3." Today's protein
   counts once the day is over.
5. **The next recap** opens with the result: "You said 4 days. You have 5." and "Aim met". Not met is said without red.

## How it works

- `WeeklyAimStore` (`workoutBox['weekly_aims']`, one JSON string, Hive first): an aim per Monday, kinds `protein`,
  `workout`, `restart`. An aim that was taken stands; "Not this week" is not stored. `public.user_weekly_aims` +
  `record_weekly_aims(aims)` (own row; the stored aim of a week stands, the eight newest weeks stay, returned). The
  phone asks once per opening of the boxes.
- `OwnerExchange` (`owner_exchange.dart`): the exchange with the server that `FirstWeekStore` had, now shared by both.
- `week_recap.dart` holds the rules, pure. Workouts are counted as the strip counts them (`stripDayOf`,
  `weekTrainingCounts`), protein with `hitOf`, the best lift with the PR list's own value rule.
- A workout aim is met when the workout meant was done that week, on whatever day.
- Who had it: a row of kind `recap` in `workout_reminder_sends` (migration 236), written when the push was accepted. It
  keeps a second run silent, is what the 21:00 nudge looks at, and makes the reminder's claim answer `taken`.
- Server: `_shared/free_recap.ts` (whom, the week, the words); `weekly-recap-ready` runs it after the PRO messages, now
  with `{"dry_run": true}`. A failed read writes to nobody and ends the row `failed`; the other evening messages then go
  out as before.
- Switches: `configBox['disable_week_recap']` (screen, card, exchange) and the server's `DISABLE_FREE_RECAP`.

## Limits, accepted

- An aim that was taken cannot be changed that week.
- At 20:00 `streak-guardian` cannot see yet who had the recap: it asks the same rule at the same minute. Somebody whose
  recap then fails has no streak message, and still the 21:00 nudge.
- Two runs of `weekly-recap-ready` in the same minute would both send: the row is written after the push, so that a
  refused push keeps the 21:00 nudge. pg_cron runs a job once and does not repeat it.
- Somebody who trains around 20:00 on a Sunday can have the early reminder before it and the recap: they are about
  different things. After the recap there is no reminder.
- Protein "makes it 3" does not look at the calorie floor of a full day (25 % of the target).
- A sick day that was not trained on is not a workout due: somebody sick all week gets no recap message.

## Tests

Store and SQL rehearsal as piece 4's. Screens over real Hive: a good, a quiet and a body-weight week, a workout still
open, the result met and not met, the Monday and the Tuesday after, PRO, switched off, joined this week, a phase being
built, Home's lines, a narrow phone with large text. Server: whom, whom not, the words, dry run, failed reads, and that
the other evening messages leave the same people out.
