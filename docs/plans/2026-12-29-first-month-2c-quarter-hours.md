# First month, piece 2c: quarter-hour times, and a reminder promised only when it can arrive

Branch `fm-quarter-hours` (holds 2b too), one PR into `develop`. Agreed by the founder 2026-12-28 (brief,
piece 2, points 4 and 6; piece 1, "never promise a reminder that cannot arrive"). Needs 2a-2.

## Today

The finish screen's card already offers 4:00 AM to 10:45 PM in quarter hours; Edit Profile has a dial with
every minute, while the server looks every 15 minutes. "I'll be there" says only "See you tomorrow.",
because nothing in the app knows whether a reminder will come.

## Times

One list (`core/utils/workout_times.dart`) and one picker (`shared/widgets/workout_time_sheet.dart`,
moved from the card), used by the card and Edit Profile. A stored time off the quarter (6:40) is shown as it
is, marks the nearest choice, and stays until another one is picked. No data is rewritten. The usual-time
card's own suggestions are not a picker and stay.

## Will a reminder reach this person, and when

`features/profile/services/workout_reminder_reach.dart`:

- `workoutReminderOf(usual, wake, morningOn)`: the database's rule (`workout_reminder_open`), asked every
  quarter of an hour: the first open quarter and its kind (`early`, `morning`), or nothing.
- `workoutReminderReaching(profile)`: nothing on the web, with notifications off on the phone, or with
  "Workout reminders" off; and no early message while the day cards it needs are switched off.

Pinned both ways (rule 25): `workout_reminder_reach_fixture.json` is written by
`test/sql/workout_reminder_reach_fixture.sh` from the real function on a local Postgres (682 cases) and holds
the hash of the function text. The Dart test runs every case and compares the hash with the newest
migration, so a change of the rule in the database reddens it.

What the app cannot know: the server's kill switch, a phone that is off, a workout moved later, day cards that did
not reach the server yet. Times are Indian time, as everywhere in the app. Nothing is promised for a workout more than
13 days away, which the day cards do not hold.

## Used by

- The goodbye: "See you on Wednesday. I'll remind you at 6:30 AM." A workout of today gets no promise: its
  reminder may be gone already.
- The booked extra week: "I'll remind you at 5:30 PM." under the next workout.
- The first-week question (piece 4) asks the same function.

## Tests

Parity over the fixture and the hash; each switch before the rule; the goodbye with a time picked a moment
before; the booked week with and without a time; Edit Profile: mark, look, pick. Breaks of each.
