---
reviewed_at: 2026-12-29T18:26:00+05:30
staged_against: ac9b7f29eee01a75e02a4d01d9674c1d1c938a1a
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 14
verdict: accepted
---

# Code review: first month 3, the missed workout (3a to 3e)

Round 1 on 98ca978f6, four context-blind Sonnet seats (the question and its messages; sick days; no gym; something
hurts and the whole). Round 2 on ac9b7f29e, two seats, told to attack the folds of round 1. No P0.

## Finding 1 — P1 — two phones undid each other's sick days
- **file:line:** lib/core/services/sick_days/sick_days_store.dart
- **status:** fixed (d8ed7c9a1: merged day by day with the time of each word, looks before it sends)

## Finding 2 — P2 — an answer about another day was lost once the server had asked
- **status:** fixed (migration 233 and the same rule in `mergedWith`)

## Finding 3 — P2 — two reminders did not know of sick days
- **file:line:** supabase/functions/re-engagement/index.ts, protein-gap-alert/index.ts
- **status:** fixed (`_shared/sick_today.ts`)

## Finding 4 — P2 — two cards at once: the second change of the profile undid the first
- **file:line:** lib/features/profile/services/plan_change.dart
- **status:** fixed (one at a time, on the profile as it then is; the owner is checked)

## Finding 5 — P2 (round 2) — "Please try again" over a card that closed
- **file:line:** lib/features/home/widgets/missed_question_card.dart `_startNoGym`
- **status:** fixed (nothing begins, the card stays)

## Finding 6 — P3 — the answer was stored before the days stood; the no-gym switch was read in one place only
- **status:** fixed

## Finding 7 — P3 (round 2) — a change that breaks left the card dead, or asked again and added three days more
- **status:** fixed (the answer and the card's state in a `finally`; a plan change that throws is a no)

## Finding 8 — P3 (round 2) — a damaged date broke Home's provider
- **status:** fixed (`parseDayKey` everywhere in the store)

## Finding 9 — P3 (round 2) — when the person trains, said by the server with another day, was dropped
- **status:** fixed on the phone; the part of the day alone does not travel then (accepted, plan 3e)

## Finding 10 — P3 (round 2) — the morning asked about yesterday of somebody who fell sick today
- **file:line:** supabase/functions/_shared/missed_question.ts
- **status:** fixed

## Finding 11 — P3 (round 2) — the 3e plan contradicted migration 233
- **status:** fixed

## Finding 12 — P3 (round 2) — a claim without an answer is given back, so a second run could ask twice
- **status:** no_change_needed (plan 3e: rather that than a week taken without a word)

## Finding 13 — P3 (round 2) — a phone whose clock runs a day ahead wins that day; the sore places travel as one value
- **status:** no_change_needed (written in plan 3b; a place must also be an injury of the profile to be asked about)

## Finding 14 — P3 — a plan built again leaves the converted rows of days without a gym to the next pass
- **status:** no_change_needed (`NoGymService` makes them follow at once)

## Tuning entry
- **2026-12-29** - blast-radius platform - 14 findings; 0 false_alarm; tuning: none.
