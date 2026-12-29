---
reviewed_at: 2026-12-29T20:42:00+05:30
staged_against: dd69e2eb245d96d532c49e93cea550bf2aad1011
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 15
verdict: accepted
---

# Code review: first month 5, the Sunday recap and the weekly aim

Round 1 on 3954e16f3, two context-blind Sonnet seats (the phone; the server). Round 2 on dd69e2eb2, one seat, told to
attack the folds of round 1 and then the whole. No P0, no P1.

## Finding 1 — P2 — a person could lose the recap and the 21:00 nudge
- **file:line:** supabase/functions/_shared/free_recap.ts, workout-window-closing/index.ts
- **claim:** the once-a-day check reads `coach_memory.updated_at`, which any chat moves; and 21:00 left out whom the recap was for, sent or not
- **status:** fixed (the recap that was sent is a row of kind `recap`, migration 236; 21:00 reads that; nine breaks, all red). The older messages that use the check: OI-792

## Finding 2 — P2 — 20:00 and 21:00 each worked out whom the recap is for
- **status:** fixed for 21:00 (the same row); for `streak-guardian`, in the same minute, accepted (plan, limits)

## Finding 3 — P2 — a failed read of the sick days still sent the recap
- **file:line:** supabase/functions/_shared/sick_today.ts
- **status:** fixed (`fetchSickTodayOrThrow`)

## Finding 4 — P2 (round 2) — two runs in the same minute both send
- **file:line:** supabase/functions/_shared/free_recap.ts `sendFreeRecaps`
- **status:** no_change_needed (the row is written after the push so that a refused push keeps the 21:00 nudge; pg_cron runs a job once and does not repeat it; written in the plan)

## Finding 5 — P3 — a recap opened later did not hear of an aim another phone took
- **status:** fixed (`lookAgain`; round 2: also while an exchange is under way)

## Finding 6 — P3 — a workout name longer than the server takes lost the aim
- **status:** fixed (cut to 80 characters; round 2: compared as cut)

## Finding 7 — P3 — the empty text was wrong for somebody who became PRO
- **status:** fixed ("Your week is in Reports")

## Finding 8 — P3 — an early reminder can come before the recap
- **status:** no_change_needed (another subject; none after it)

## Finding 9 — P3 — the message's counts had no row in the one-rule table
- **status:** fixed

## Finding 10 — P3 — "makes it 3" does not look at the calorie floor
- **status:** no_change_needed (plan, limits)

## Finding 11 — P3 — a workout aim is met by any workout of that name in the week
- **status:** no_change_needed (agreed: on whatever day)

## Finding 12 — P3 — "I'll aim for this" does nothing without a signed-in owner
- **status:** no_change_needed (the screen is behind the sign-in)

## Finding 13 — P3 (round 2) — an aim the server refuses goes from the phone
- **status:** no_change_needed (its answer stands; the name was the one thing it could refuse, finding 6)

## Finding 14 — P3 (round 2) — "One workout restarts it" for somebody who has not trained yet
- **status:** no_change_needed (the agreed sentence; listed for the founder)

## Finding 15 — P3 (round 2) — no test held the upsert to one row a person
- **status:** fixed

## Tuning entry
- **2026-12-29** - blast-radius platform - 15 findings; 0 false_alarm; tuning: none.
