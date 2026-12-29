---
reviewed_at: 2026-12-29T19:44:00+05:30
staged_against: ebbb943f19e7ea9e9972cefa01914c92d575184f
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 14
verdict: accepted
---

# Code review: first month 4, the first week

Round 1 on 1f3c35892, two context-blind Sonnet seats (what the person sees; the data). Round 2 on ebbb943f1, one seat,
told to attack the folds of round 1 and then the whole. No P0, no P1.

## Finding 1 — P2 — an account that signed in after the splash screen was asked to notify only at its second start
- **file:line:** lib/features/auth/screens/splash_screen.dart, lib/core/services/first_week_store.dart `takeNotifyAsk`
- **status:** fixed (Home asks, once in a run of the app)

## Finding 2 — P2 — trained before the time was asked: nobody asked to notify for a week
- **file:line:** lib/features/home/providers/first_week_provider.dart
- **status:** fixed (`time_asked` when the question can no longer come)

## Finding 3 — P2 — a meal row under a plain id counts in the day's totals, not as a first meal
- **file:line:** lib/core/services/nutrition_read_service.dart `hasAnyLoggedRow`
- **status:** fixed

## Finding 4 — P2 (round 2) — the fold of finding 1 asked a young account before its first week was back from the server
- **file:line:** lib/core/services/first_week_store.dart `takeNotifyAsk`
- **status:** fixed (waits for the server's answer; six breaks of this fold, all red)

## Finding 5 — P3 (round 2) — the ask after the time did not count as the one of this run
- **status:** fixed (`leaveNotifyAsk`)

## Finding 6 — P3 — the usual time on the Today card was not tested on a narrow card with large text
- **status:** fixed (test)

## Finding 7 — P3 — the first send may meet a missing users row
- **status:** false_alarm (the live trigger `on_auth_user_created` makes the row at sign-up)

## Finding 8 — P3 — a mark carries the day Home saw it, so a workout of day 7 seen on day 8 has none
- **status:** no_change_needed (the founder's numbers count workouts and meals from their own rows)

## Finding 9 — P3 — the coach step is not worked out again on a second phone
- **status:** no_change_needed (it comes back with the account's marks; lost only when made before the first answer)

## Finding 10 — P3 — a phone clock days ahead at sign-up makes a longer first week
- **status:** no_change_needed

## Finding 11 — P3 — the list names the next planned workout while the missed one is being asked about
- **status:** no_change_needed (both lines are true)

## Finding 12 — P3 — the help box stays open after a set is ticked
- **status:** no_change_needed (the person opened it)

## Finding 13 — P3 (round 2) — the coach step is ticked before the message has gone
- **status:** no_change_needed (the step is to ask)

## Finding 14 — P3 (round 2) — no planned workout at all: the time question does not come, so nobody asks to notify that week
- **status:** no_change_needed (sign-up always leaves a plan; the row in the list still opens the question)

## Founder triage notes
Accepted by the session under the founder's go of 2026-12-29 (work alone, merges approved).

## Tuning entry
- **2026-12-29** - blast-radius platform - 14 findings; 1 false_alarm; tuning: none.
