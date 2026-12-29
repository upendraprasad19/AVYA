# First month, piece 4: the first week

Tier L (migration 232, sign-up, notification permission, one schedule move). Inline, branch `fm-first-week` on top of
piece 3, PR into `develop`. Agreed by the founder 2026-12-28: no tour.

## Who

Accounts whose sign-up ends on a build with this piece. Sign-up writes the mark `started`; nobody else ever gets one, so
existing accounts see nothing new. The marks follow the account.

## What the person sees

1. **First Home, one sheet.**
   - First workout today: "Your first workout is {Workout}, today. When will you train?" 7 AM (Early start), 6 PM (After
     work), Pick a time (the one quarter-hour list), "Later" / "Remind me".
   - Rest day, first workout later in the same week: "Your first workout is {Workout}, on {day}. Want to start today?"
     "Start today" / "Keep {day}". Then the time sheet as above, on the workout day it now is.
   - First workout next week: the time sheet, naming the day.
   A saved usual time skips the time sheet. Closing a sheet is its quiet answer. Never two sheets, never over another one.
2. **The permission to notify is asked right after the time is picked**, not on the splash screen, for a new account. The
   splash screen asks once this question is over (also after "Later", or once trained without it) and for everybody else as
   today, but not while nobody is signed in: whoever signs in after it is asked when Home opens, a
   young account only when the server has said whether it is in its first week. Once in a run of the app. What is said after it asks the phone's real state: "Set. On workout days I'll remind you at 5:30
   PM." or "Set. This phone doesn't get my messages, so 6:00 PM shows on your Home instead." Then the Today card names it.
3. **"Your first week"**, a card under the day's workout: Plan made, Set your workout time, Finish your first workout, Log
   a meal, Ask the coach. A row opens its real screen: the time sheet, today's workout (or its day), Nutrition, the coach.
   Ticks come from what is really there. Gone seven days after sign-up, or the day after all five.
4. **Help in the workout.** The box every account sees once before its first set ("On every exercise": swap, move) gets a
   first line for a new account, how to log a set, and a small "How this works" opens the box again later.

## How it works

- `FirstWeekStore` (`workoutBox['first_week']`, one JSON string, Hive first): marks, each the IST day it first happened:
  `started`, `rest_asked`, `time_asked`, `time_set`, `push_on`, `workout`, `meal`, `coach`, `all_done`. A mark is only ever added, the earlier day stands, on both sides; so two phones and a reinstall merge.
- `public.user_first_weeks` + `record_first_week(marks)` (own row; returns the merged marks). An account without marks on
  the phone asks the server only within ten days of its sign-up, once per opening of the boxes.
- `time_set` and `push_on` are what the founder's numbers read (piece 6), durable, without a 30-day limit.
- The move: `SwapService.swapDays` with the origin `firstDay`: as `missedCard`, neither asks nor spends the week's free
  move, onto a true rest row only, and only a planned workout. One workout moves and its day becomes the rest day.
- Kill switch `configBox['disable_first_week'] = true`: no sheet, card or help line; the splash screen asks as before.

## Tests

- Store: first day stands, merge, another account, offline then sent, a reply after sign-out, the server without the
  function. SQL rehearsal as 3a's.
- Pure rule: which sheet, for a workout day, a rest day, Sunday, a time saved, each answer; when the card goes.
- Widgets over the real services: each path, the permission asked after the pick and never before, the words for on, off
  and web, the move without a free move spent, existing accounts see nothing, a narrow phone with large text.
- Splash: whom it asks.
