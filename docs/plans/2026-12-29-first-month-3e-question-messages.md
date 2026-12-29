# First month, piece 3e: the server asks

Tier L (migration 230, three Edge Functions). Inline, on top of 3d in the pull request of piece 3
(`fm-missed-workout`). Agreed by the founder 2026-12-28.

## What the person gets

The question of 3a reaches somebody who does not open the app.

- Trains before noon: at 20:00 the same day. Title `No {Workout} yet today`, body `What got in the way? Tap and tell me.
  We'll find it a place.` "Yet", because somebody may be training right now. It takes the place of the streak warning
  and of the 21:00 reminder that evening.
- Everybody else, also when nobody knows the time: the next morning, as the last sentence of the morning message they
  get anyway: `{Workout} didn't happen yesterday. What got in the way? Tap and tell me.` No morning message, no question:
  the card on Home still asks.

Once a week at most, the same week as the card's. Both open Home, where the card stands. Never about a Sunday, a day
begun but not finished, a rest, moved or sick day; not with workout reminders off.

## How it works

- `missed_workout_questions.told_at`, written only by the server. A row of the week made by the message holds the missed
  day; the card adopts it (3a), and a day the card took already is the only one a message may still ask about, while it
  is unanswered.
- Three functions for the service role: `missed_question_due` (whom), `missed_question_claim` (takes the week right
  before the message), `missed_question_release` (a message that surely did not go).
- **Only builds from 55 on.** The pick takes users with a row in `user_day_cards`, which only those builds write.
- Who trains mornings is 3a's rule (`isMorningPerson`): the usual time, else the newest answer. One fixture for both.
- `_shared/missed_question.ts`: planned and not vetoed (`loadPlannedToday`, for the missed day), nothing logged,
  nothing begun (`loadPartialDays`), reminders on.
  - `streak-guardian`: the step runs first, 45 s at most, 20 people at a time; who was or may have been asked gets no
    streak message. An unknown push answer counts as asked.
  - `workout-window-closing`, 21:00: leaves out who has `told_at` for today. An unreadable table leaves out nobody.
  - `morning-alert`, deliver: one read per page of people, 15 s at most; after a failure this run asks nobody more.
    Claimed after the dedup check, right before the push.
- Nothing here stops another message. A failure is named in `cron_call_log` and ends the row `failed`.
- Off: `DISABLE_MISSED_QUESTION` = `true` (the sending; who was asked is still left out at 21:00). Dry runs count
  (`would_ask`, `questions_asked`), send and write nothing.

## Accepted

- A phone that was offline with a finished workout can be asked about it; the card does not stand then.
- A phone that already asked about Monday without network, and a message about Tuesday: an answer given on the phone
  takes the week (migration 233); without one the server's day keeps it.
- A part of the day alone ("when do you train?") does not travel while the server holds another day; the answer brings it.
- A claim whose answer never came is given back, so a second run the same evening can ask once more: rather that than a
  week taken without a word.
- Somebody who wakes at 11:30 AM or later and trains between 12:00 and 12:15 PM has the early message instead of the
  morning one, so their missed workout is asked about on Home only.

## Tests

- SQL in the local image: who, the edges, the claim once a week, dry the same, release, grants, the phone's answer to a
  message; mutants.
- Deno through the real handlers: words, order, one message in the evening, every failure, both deadlines, dry runs,
  the switch.

## Live

Migration 230 with 3a, then the three functions together, then dry runs. No real send: nobody has build 55.
