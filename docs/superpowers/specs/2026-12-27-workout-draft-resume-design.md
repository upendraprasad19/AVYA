# Unfinished workout: keep it, resume it, count it for the right day

Status: awaiting founder approval. Nothing built. Facts about today's code were read, not run.

## Why

Logged sets live only in the app's memory until COMPLETE. If the phone closes the app, the workout is lost.
Separately, a workout finished after midnight is saved under the finish day: Friday's Push finished at 00:20
ticks off Saturday's Pull and leaves Push missed.

## Rules (founder, 2026-12-27)

1. The unfinished workout is kept on the phone and updated on every LOG, undo, swap and added exercise. No internet.
2. Same day: Home shows "Unfinished workout: 12 sets logged" with RESUME and DISCARD.
3. A workout counts for the day it STARTED.
4. Past midnight, RESUME stays for 3 hours after the last logged set. After that the workout is missed.
   It cannot be saved later.
5. A workout started after midnight counts for the new day. Opening the app after midnight shows the new day's
   workout; an undone workout of the day before is missed.
6. The time stops at the last logged set.
7. COMPLETE and CANCEL delete the kept workout.
8. A finished workout raises the streak and uses no freeze, also when it was finished after midnight.

## Approaches

- **A. Keep a draft on the phone, offer RESUME (picked).** History stays clean. Needs an expiry rule (rule 4).
- B. Write each set straight into history. Nothing to resume, but half-done workouts reach records and streaks.
- C. Keep the app alive with a permanent notification. Does not survive a crash or an empty battery.

## Behaviour

**The draft.** Kept from START, so a workout begun at 11:50 pm with its first set at 12:10 am still counts for the day it
started. Holds what RESUME needs to rebuild the screen as it was: exercises
with swaps and additions, logged sets, typed values, start time, last-set time, the finish panel's state. One per
account, on this phone only, in the account's own storage. It is never read as history.

**RESUME** opens the workout as it was left. If everything was logged, FINISH is at the bottom.
**DISCARD** asks once more. **START** on another workout while a draft exists asks RESUME or discard, as the app
already does while it is alive.

**After midnight** Home shows the new day's workout, with the unfinished one above it while rule 4 allows.
The 3-hour limit is the same whether the app was closed or stayed open. On the same day there is no limit.

**Which day.** The start day is fixed at START and used for saving sets, ticking the plan and all counts. It is the
day the user trained, never the plan's day: a missed Tuesday workout done on Thursday still counts for Thursday.

## Midnight and the streak

Food, water, steps and AI limits turn over at 00:00 as now. While an unfinished workout from the day before can still
be resumed, two things wait, together:

- judging that day as missed (and using a freeze);
- Monday's new freeze. Given first, it would leave a missed Sunday that no freeze can cover, and the streak breaks.

They run when the workout is completed, discarded or runs out of time. Until then the streak shows as unbroken.

- **Completed:** streak +1, no freeze used.
- **Discarded or expired:** missed, freeze used if there is one, as on any other day.
- **Weekly streak:** a Sunday workout finished on Monday counts in Sunday's week. Today's code would not count it.
- **A second device** does not know about the draft and may use a freeze. The server already gives it back when that
  day's workout was completed before 06:00 the next day and there is room under the cap.

## Calls made here, for the founder to check

- The next time the app opens after a workout ran out, it says once: "Yesterday's workout wasn't completed, so it
  wasn't saved."
- No logged set: there is nothing to resume, and after the app was closed that workout is gone.
- The phone closes the app while COMPLETE is saving: the workout is offered again, and COMPLETE counts each set once.
- A day completed another way meanwhile (the coach, another phone) is done: no freeze, no missed line.

## Not included

Resuming on another phone. Saving an expired workout. A gym-closed or rest-day button.

## Left to the builder

Storage format and how an unreadable draft is handled (never crash, never write to history). The switch that turns the
feature off. Where the Home card sits exactly.

## Done when

Tests prove, each failing without the change: app closed mid-workout then resumed with nothing lost; the 11:15 pm to
12:20 am case on a weekday and on Sunday to Monday, with and without a freeze; expiry at 3 hours; a workout started at
12:10 am; a missed day trained later; a second account never sees the draft. Then one check on a real phone: force-close
the app mid-workout and resume.
