# First month, piece 3a: the missed-workout question on Home

Tier L (migration + schedule write). Inline, branch `fm-missed-card`, PR into `develop`. Agreed by the
founder 2026-12-28. Later slices: 3b sick days, 3c no gym, 3d something hurts, 3e the server's messages.
Until those land "Another reason" offers only "Something else? Tell us"; nothing is released in between.

## When (pure: `features/home/services/missed_question.dart`)

`D` is a planned workout nobody logged (`SwapService.missedOn`: row `planned` and no rest, no log, no
session in progress, no draft that can still be finished, not before the user's first day). The question
about `D` stands:

- on `D` itself from 8 PM IST when the usual time is before noon (or, without one, the person answered
  "Mornings"): the evening form;
- on the day after `D`, all day: the morning form. Also for a morning person who did not open the app
  the evening before.

Never when `D` is a Sunday (the next slot is in another week). At most one `D` per Monday-to-Sunday week:
the first one shown takes the week, answered or not. A second missed day of that week asks nothing.
Without a usual time the card first asks "Mornings or Evenings" (`part_of_day`); that sets no time.
Nothing while the "wasn't saved" or the Resume notice stands, before the profile is there, or with
`configBox['disable_missed_question'] = true`.

## The card (`features/home/widgets/missed_question_card.dart`)

In the place of the streak warning, which is hidden while the card shows. Steps come from the stored
answer, so a closed app resumes where it was:

1. "What got in the way?" No time / Too tired, or not in the mood / Forgot / Another reason. X: "Closed. I
   won't ask again this week."
2. No time, Too tired: the offer. Forgot: first "{time}. Still right?" (Keep it / Change: four large times
   and Pick a time, the 2c list) or, without a time, "What time suits you?"; the time is the one Edit
   Profile holds. Then the offer, with "I'll remind you at {time} on workout days." only when
   `workoutReminderReaching` says one arrives.
3. The offer: evening and tomorrow is a rest day: "Tomorrow is your rest day. Do {Workout} then?" Move to
   tomorrow / I'll do it tonight / Not this time. Morning form and today is a rest day: "Today is your rest
   day. Do {Monday}'s {Workout} this evening?" ("today" for a morning person) Move to today / Not this
   time. Else "It's okay, life happens, {name}. Let's get back to it tomorrow." (today / on {day}) and OK;
   no later rest day is offered.
4. Something else: up to 200 characters, then "Stay strong, {name}. Come back tomorrow stronger." (today /
   on {day}).

## The move

`SwapService.swapDays` with the new origin `missedCard`: the same checks, write, plan push, rescue mark and
freeze refund; it neither asks nor spends the week's swap allowance, so `consume-day-swap` is not called.
`preview` follows the same rule. Nothing the person has not missed moves: the other side is always a
true rest row (`isRescueHost`), checked again inside the write. A reload cannot undo it: a week's rows are
merged by `arranged_at_ms`, which the write stamps like every swap; no server count is involved.

## Where the answer lives: `missed_workout_questions`

One row per user and IST week: `week_start`, `missed_on`, `part_of_day`, `answer`, `note` (at most 200
characters), `outcome`, `asked_at`, `updated_at`. Phone: `workoutBox['missed_question']`
(`MissedQuestionStore`), Hive first, sent in the background by `record_missed_question(...)`, which merges
(the first answer and outcome win, a week belongs to its first missed day) and returns the row; the phone
adopts it, so a second phone or a reinstall does not ask twice. It also returns the newest `part_of_day`.
Row security: own rows, no delete. Weeks from five weeks back to this one. Offline answers go at the next
start or return to the app. Readers later: the server's evening and morning messages (3e), the founder's
numbers (piece 6). The note never goes to Telegram.

The typed note is cleaned (`pgSafeText`) and cut to 200 code points on the phone, as the server's check counts them:
a refused row would take the answer with it. The profile's data export holds these answers, the sick days, the weekly
aims and the first-week marks.

## Tests

- Pure: every rule of "When" and of the offer, with the week's edges.
- Swap: the allowance untouched and `recordSwap` not called for `missedCard`, with the free move spent the
  day still moves; the other origins as before; past to today marks and refunds; a non-rest other side is refused.
- Store: merge of the reply, another account, offline then sent, sign-out.
- Widget: each path of the card, the resume of a stored answer, the red banner hidden.
- SQL rehearsal in the local image: merge, week guard, lengths, grants, row security, cascade.
