---
reviewed_at: 2026-12-29T22:43:00+05:30
staged_against: f5f8869723c64d8d022a5bf250d7c893b01f0f9a
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 22
verdict: accepted
---

# Code review: the first month, all seven pieces together

Each piece had its own two rounds. This one read them together, against origin/main. Round 1, on 39633d4ce: three
context-blind Sonnet seats (the app across the pieces; all server messages and migrations 228 to 236; whether it is safe to
take to main). Round 2, on 3b5f69f22: one seat on the fixes of round 1; it did not check the words of the plans and rule
files, and only part of the sick card. Its two findings about readers were folded into f5f886972 with a test each, and every
reader of a planned day was then listed by hand. No P0, no P1.

## Finding 1 — P2 — the morning message, written at 02:00, went to somebody who had said since that they are sick
- **file:line:** supabase/functions/morning-alert/index.ts `deliverAlerts`
- **status:** fixed (asked again when it sends; nothing goes that day)

## Finding 2 — P2 — an unprotected sick day was named as the next workout, with a reminder promised
- **file:line:** lib/core/services/workout_schedule_read_service.dart `nextPlannedSession`, next_card_provider.dart, week_recap_provider.dart
- **status:** fixed

## Finding 3 — P2 — a typed note counted by eye, by the server in code points: refused, and its answer lost in silence
- **file:line:** lib/core/services/missed_question_store.dart, migration 230 `missed_workout_questions_note_check`
- **status:** fixed (cleaned and cut where it is stored; the field counts the same way)

## Finding 4 — P2 (round 2) — the missed-workout card and the first week named an unprotected sick day too
- **file:line:** lib/features/home/providers/missed_question_provider.dart, first_week_provider.dart
- **status:** fixed (test/contracts/sick_day_readers_scan_test.dart fails for a reader that forgets it)

## Finding 5 — P2 — a recap that fails also cost the streak message of that evening
- **status:** no_change_needed (written in the plan of piece 5; the 21:00 nudge still goes)

## Finding 6 — P2 (round 2) — a long note stored before the fix is still sent as it was
- **status:** false_alarm (no released version has the field)

## Finding 7 — P3 — "Still no gym?" was hidden when its last day was a sick day
- **status:** fixed

## Finding 8 — P3 — the free recap counted unprotected sick days as workouts due
- **status:** fixed

## Finding 9 — P3 — the data export left out what was told on Home
- **status:** fixed

## Finding 10 — P3 (round 2) — the recap said "one is still open today" on a sick day
- **status:** fixed

## Finding 11 — P3 — rest days use up protected sick days
- **status:** no_change_needed (the agreed rule; on the founder's list)

## Finding 12 — P3 — a reinstall between two sends can leave rest days without "I'm better"
- **status:** no_change_needed (at most three days; the plan of 3b says why)

## Finding 13 — P3 — "Four weeks done" after a sick week 4
- **status:** no_change_needed (the plan ends on the same date, as agreed)

## Finding 14 — P3 — a plateau notice comes on a sick day
- **status:** no_change_needed (no reminder, by the plan; on the founder's list)

## Finding 15 — P3 — a failed read of the sick days mutes nobody
- **status:** no_change_needed (documented; the recap does stop)

## Finding 16 — P3 — the early reminder and the recap can both come on a Sunday, and none after the recap
- **status:** no_change_needed (in the plan of piece 5)

## Finding 17 — P3 — waking at 11:30 or later with a workout time of 12:00 to 12:15: asked on Home only
- **status:** no_change_needed (written down in the plan of 3e)

## Finding 18 — P3 — somebody who joined on Saturday reads "One workout restarts it"
- **status:** no_change_needed (on the founder's list of words to check)

## Finding 19 — P3 — the privacy sentence does not name the workout cards, first-week marks and weekly aims
- **status:** no_change_needed (plan data like what is already stored; it says nothing false)

## Finding 20 — P3 — `isPro` read in two cards
- **status:** no_change_needed (it picks a number of days; nothing is locked)

## Finding 21 — P3 (round 2) — a full field refuses a keyboard's replacement of a word
- **status:** no_change_needed (as Flutter's own limit does on Android)

## Finding 22 — P3 — the switches on the phone cannot be turned from the server
- **status:** no_change_needed (how the repo's switches work; the server's senders have theirs)

## Tuning entry
- **2026-12-29** - blast-radius platform - 22 findings; 1 false_alarm; tuning: a rule for a new state of a stored row is checked by listing every reader of the status it hides behind, not the readers the review named.
