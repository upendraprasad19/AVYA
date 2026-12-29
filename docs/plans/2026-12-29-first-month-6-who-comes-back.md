# First month, piece 6: "Who comes back" in the founder's digest

Tier L (migration 235, `founder-digest` and `telegram-admin-bot`). Inline, branch `fm-digest` on top of piece 5, PR into
`develop`. Nothing changes for a user. Agreed by the founder 2026-12-28.

## What the 08:00 message says

    Who comes back
    Joined last week: 12. Back next day: 4. First workout: 3.
    Joined 4 weeks ago: 9. Still here: 1.
    Of those who joined last week:
    finished sign-up 10 · set a workout time 7 · allowed notifications 6 · first workout 3 · first meal 5
    3 workouts in 14 days: 1 of 9 who joined 2 to 3 weeks ago
    Missed, last 7 days: No time 4, Too tired 2, Forgot 1, No gym 1, Sick 0, Hurt 0, Other 2.

(The numbers are an example.) `/digest` in the bot says the same.

- "Last week" = joined 8 to 2 days ago by the Indian day, so everyone counted has had a whole next day.
- "4 weeks ago" = joined 35 to 29 days ago; "still here" = opened the app in the last seven days.
- Days of opening are recorded since 2026-12-27. Until that record is old enough the two numbers are left out, not 0.
- Somebody without a recorded day up to the day after joining had an app that does not record them: "(3 not known: older app)" beside the number.
- An app from before the first month sends neither the time nor the permission: how many such people there are is said.
- A failed or incomplete read says "unreadable", never zero.

## Test accounts

`public.test_accounts` holds the ids the founder marks (dashboard or SQL). It starts empty: nobody is guessed from an
email, and while it is empty the block ends with "No test account is marked: testers are counted too." Whoever is in it counts nowhere in this block. The other blocks of the digest are unchanged.

## How it works

`public.founder_first_month_counts()` counts, service role only; `_shared/first_month_counts.ts` checks that every number
is there and words it; `founder_digest_content.ts` adds the block after the sign-ups. Counts only: no name, no id, never
what a person typed about a missed workout.

## Tests

`test/sql/founder_first_month_counts_local.sh` (each window at both edges, the marked list, roles, the words never leave),
`_shared/first_month_counts_test.ts` (the lines, what is not known yet, a missing number, the digest around it).
