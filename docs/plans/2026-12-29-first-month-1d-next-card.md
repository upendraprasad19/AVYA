# First month, piece 1d: next workout card

Tier M. Inline, one worktree, branch `fm-next-card`, PR into `develop`. Agreed by the founder
2026-12-28. Out of this slice: `Move day` (next slice), the after-week-4 offer, the promotion screen,
and the reminder promise (`I'll remind you at …`), which needs the one reach rule pinned to the server
(piece 2); until then the toast never promises a reminder.

## Screen (`completion_sheet.dart`)

After the boxes and rank row, when there is a next session: a gold-edged `WardCard(hero)`:
eyebrow `NEXT, TOMORROW` / `NEXT, IN {n} DAYS`; `{name}, {weekday}`; the day's `workout_focus` (omitted
when blank); a row `Your workout time` with the saved time (`7:00 AM`) or `Pick a time`, opening a
bottom sheet list; a gold button `I'LL BE THERE`. Then `SHARE YOUR SESSION` (outline, unchanged), and
two text links `REVIEW WORKOUT` and `BACK TO HOME`. With no next session the screen is as today (gold
`BACK TO HOME`).

`I'LL BE THERE`: the same leave as `BACK TO HOME`, then a snack bar `See you on {weekday}.` (`See you
tomorrow.` when 1 day). The messenger is captured before leaving.

## Which session

Today's row first: when `calendarDayStatusOf` draws TODAY as planned (a session finished after
midnight or a resumed draft is saved on an earlier day; a failed mark leaves today planned), the card
shows today: eyebrow `NEXT, TODAY`. Otherwise Home's own `nextSessionProvider` (`home_provider.dart`,
tomorrow onwards, 14 days; refreshes on `todayWorkoutProvider`, which `completeWorkout` invalidates;
null for `<anon>`). Focus from `getScheduleForDate(date)`. From 7 days away the title adds the date
(`Pull, Wednesday 14 Jan`) and so does the goodbye. Days counted as calendar days.
Today's row is `getScheduleForDate(istMidnight(nowWall()))` (the clock `nextPlannedSession` uses);
`todayWorkoutProvider` is watched for refresh only. The goodbye for today is `See you later today.`
The save shows `Could not save the time.` only when the write throws; the provider invalidation is
outside that `try` and behind `context.mounted`.

## Data

- Time: `clockOf(profile['preferred_workout_time'])`. A value off the quarter hour stays stored; the
  list highlights the nearest quarter, clamped into its range. Choices 4:00 AM to 10:45 PM every 15
  minutes. Saving: `UserRepository.updateProfileFields({'preferred_workout_time': 'HH:MM'})` (Edit
  Profile's key and format), then invalidate `userProfileProvider`. `Saved. {time} is your time for
  every workout.` only when the write returns; a throw shows `Could not save the time.` Intended side
  effect: the server's usual-time reminder follows this value (none when it falls at or before wake-up).
- Snack bars: `hideCurrentSnackBar()` before each, so the goodbye is never queued behind `Saved`.
- Pure helpers in `services/next_card.dart`: the choices, nearest quarter, eyebrow, title, goodbye.
  Time labels use `clock_text.dart`.

## Tests

`test/contracts/first_month_next_card_behavioral_test.dart`, clock pinned: the helpers (first and last
choice, count 76, 6:40 -> 6:45, 12:00 AM/PM labels); widget on real Hive: card text for tomorrow and
for 3 days; no card with no planned day; today still planned shows `NEXT, TODAY`; picking a time then leaving shows
the goodbye at once; a rest row between is skipped; picking a time writes `HH:MM`
to the profile and shows the saved line; `I'LL BE THERE` leaves for Home and shows the goodbye; only one
gold button on the card screen; no overflow 360x640 at 2x text. Mutations: day count off by one; stored
format with seconds or 12-hour; goodbye always weekday; `BACK TO HOME` still gold with the card.

## Records

Rule topic for the new files; `docs/sot_registry.yaml`: add this writer to the `preferred_workout_time`
writers, a reader row and line cites. Two source pins on `completion_sheet.dart` keep their call text.
