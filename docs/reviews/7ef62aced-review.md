---
reviewed_at: 2026-12-31T04:47:47+05:30
staged_against: cde9f166c
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, test_passes_for_wrong_reason, account_change_during_await]
findings_count: 11
verdict: accepted
---

# Code Review: `web-check-fixes` (`git diff origin/web-check-screens...HEAD`)

Two seats without the author's conclusions: A (burn, Home, setup, profile form), B (coach, logs, server texts). Each read first and was then sent back to RUN what it had only read. B then checked the fixes (7400fb9ab). What `origin/web-check-screens` holds was reviewed in `c96fb4c48-review.md`.

## Finding 1 — P1 — writer_reader_drift
- **file:line:** conversational_log_handler.dart:562, ai_coach_provider.dart:1745
- **claim:** the draft card logged the typed words, the tool the library's name: one run, two rows, and the double-log check compared two different names.
- **status:** fixed (`coachLogExercise` for every coach door)

## Finding 2 — P2 — writer_reader_drift
- **file:line:** tool_dispatcher.dart:444, coach_day_completion.dart:111
- **claim:** a plan row with an older spelling: the log went under the library's name and the day did not count it.
- **status:** fixed (the day's plan row first, by the plan's name)

## Finding 3 — P2 — guard_without_its_mirror
- **file:line:** low_food_days_provider.dart:41
- **claim:** an answer about the first days of a Monday window was dropped by the clean-up in the same write and asked again.
- **status:** fixed (`oldestBurnDay`, tested on each weekday)

## Finding 4 — P2 — writer_reader_drift
- **file:line:** workout logs stored under typed words before this change
- **claim:** they stay beside the new name; records are compared inside each name.
- **status:** accepted as is: testing accounts only, no sets lost, the plan says old rows are not moved

## Finding 5 — P3 — account_change_during_await
- **file:line:** edit_workout_log_sheet.dart:214
- **claim:** another account while the question is open: its log of that name went.
- **status:** fixed

## Finding 6 — P3 — writer_reader_drift
- **file:line:** train_provider.dart:2122
- **claim:** a running workout went on showing a deleted coach log as done; FINISH would have saved nothing.
- **status:** fixed, also for a workout resumed after a restart

## Finding 7 — P3 — writer_reader_drift
- **file:line:** common_exercise_names.dart
- **claim:** "tricep dips" went to Bench Dips although the library has Tricep Dip; plurals of library names found nothing.
- **status:** fixed (a rule for plurals; the whole list is run against the real library)

## Finding 8 — P3 — copy
- **file:line:** log_set_day.dart:37
- **claim:** "These are added to it" is not true for a repeated set within a minute.
- **status:** fixed ("A new set is added to it.")

## Finding 9 — P3 — lowDaysToAsk
- **file:line:** daily_burn_provider.dart:103
- **claim:** days since Monday are asked about before they count, and older days of a longer window are not asked about while a shorter one gives the number.
- **status:** intended: asked while the user remembers; no number is wrong

## Finding 10 — P3 — second look, D1 to D3
- **file:line:** coach_exercise_name.dart, swap_service.dart, common_exercise_names.dart
- **claim:** a run under an older plan name was stored as a hold; an exercise swapped out of the day, or a plan row without an id, was not counted under an older spelling; "push ups" and "-ches" plurals found nothing.
- **status:** fixed, each with a test

## Finding 11 — P3 — test_passes_for_wrong_reason
- **file:line:** 15 breaks of seat A and 11 of seat B that turned no test red
- **claim:** the protections were there and unguarded.
- **status:** fixed for those that protect something (range for very low intake, week and window of the answers, account change, double tap, junk, profile chip, setup answer, save during delete, the two ways a row is found, the card's line, the day of a log); left: breaks the reviewers judged equal in effect, and second guards behind a disabled button

## Checked, no finding
Delete against restore (before and after the cloud row is marked) and undo; sign-out and account switch of the low-day answers; the Home rebuild with the real generator (17 to 9 sets, a finished day stays); 320 and 360 px at 1.0, 1.3 and 2.0 with the real fonts; the texts' off switch byte for byte; 9 server breaks all red; 749 plurals, none to a wrong exercise.

## Not checked
A delete that lands between the account check and the writer's own lock. A draft confirmed after midnight uses the plan of the day it was made for its name.

## Dispositions
Accepted by the author under the founder's delegation of 2026-12-16. Found before this review by a look in a real browser: a97e24, f07d3b, and the suggestion on the swap card.

## Founder triage notes

## Tuning entry
- **2026-12-31** - blast-radius platform - 11 findings; 0 false_alarm; tuning: send a seat back to run its own "not checked" list: the second pass found five of the eleven and every unguarded break.
