# R1: a card that offers the time they really start as the usual training time (dark)

Date: 2026-12-24 (v3, after three independent reviews: two of v1, which also held OI-737, one of v2). OI-708. Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, §4 row R1, AS7, §8 point 7. The server half is on main (`docs/plans/athlete-state-as7-server-reminder.md`, migration 220); its switch-on has its own plan (`docs/plans/athlete-state-as7-switch-on.md`). Built on AS4a-4 (the accept switch) and OI-737 (`clock_text.dart`): both merged first. Execution: inline, one worktree. Tier `account` (a profile write). No migration, no Edge Function, no sync file.

**One sentence.** For someone who starts their workouts at a steady time that their profile does not know, a card offers to write it into the profile, where the coach and the workout reminder read it.

## Cut, and why
- **The reminder's own minute** (6:15 PM for a start at 6:45) is not shown anywhere in the app. The founder's rule for this card: a reminder time it shows must come from the server's rule, never from a second copy. The card does not need it: what it changes is the usual training time, and that is what it says.
- **Any promise about when the reminder comes.** By the server's rule there is no early reminder for a usual time up to half an hour after waking (07:30 with the default wake-up time) and between 00:00 and 00:29; 10 of the 22 live profiles that hold a time get none (AS7 §3). So the card says that the reminder reads the time, not that it goes by it. A sentence per case would be the second copy.
- **The marker of the restored session records** (v2). A new phone gets the records back a little after the rest of the restore (`restoreSessionChangesIfOwed`). Until they are there the card is missing, never wrong, and it comes when the screen is opened again, at the next workout or the next day. T2 and T4 read the same records without the marker.

## D1. The usual start (pure, `lib/features/train/services/usual_start.dart`)
`usualStartMinute(List<int> starts) -> int?`, `starts` = minutes of the IST day, at most 10, the newest first:
- under 5 starts: none;
- the clock is a circle (23:50 and 00:10 are 20 minutes apart). For each start count the starts at most 60 minutes from it, itself included; the one with the most is the anchor, the newer one of a tie. Under 7 in 10 of all of them (4 of 5, 5 of 6 and 7, 6 of 8, 7 of 9 and 10): none;
- the answer is the median of the anchor's neighbours, on the line through the anchor (the mean of the middle two of an even count), to the nearest quarter hour, half up, back on the circle.
What it gives (the third reviewer's runs of this text, 20,000 each): a steady start with 20 minutes of scatter always gets a card, within a quarter hour of the truth; with 45 minutes, 98%; a habit changed three weeks ago gives none and then the new one; weekdays 6:30 AM and weekends 6:30 PM gives 6:30 AM or none. Someone with two habits, half and half, has none in two windows of three and one of the two in the rest: they can say no. One session left open overnight is one start out of ten.
**Why not `usualTrainingHour`** (the rule of Home's warning and of the Captain's Log, the design's word for R1): that is the hour a workout is LOGGED as finished, whole hours, from three on. A reminder must come before the start. Two rules for two questions, both in the registry (`athlete-state.md`), each saying so; the Captain's Log keeps saying "log the finish around".
**The starts** (`usual_start_reader.dart`, the one walk, like `session_length_reader.dart`): `started_at` of the sessions in `session_changes_<day>`, the last 42 day keys, the newest first, one a key, the earliest instant. The key is the day the workout was FINISHED (`resolveSessionDate`), so a start at 23:40 stands under the next day, with its own minute: that is all the rule needs. The minute is the instant's, in IST. The records are written by the Active Workout screen alone: a user who logs through the chat has none, and gets no card. A phone abroad: the time is read in India's, as the server does for everyone.

## D2. The card (`reminderTimeCandidateProvider`, `proposals_provider.dart`)
Behind `enable_reminder_time` (default OFF; needs `enable_proposals`, which needs `enable_captains_log`). It goes on only after the server's switch-on is live (its job and its deploy), because before that no reminder reads the time; the ship-dark row says so.
Raised when all hold: `_mayAsk(r1)` (every tier, own logs back); the workout reminder is on (`NotificationPrefsRepository.emissionMap()`, which knows the old singular key, read as the server reads it: not `== false`); a usual start; and `clockOf(preferred_workout_time)` is none or 45 minutes or more from it on the circle.
It watches: what `_mayAsk` watches; `calendarWeekProvider` (a new day, a workout written); `preferred_workout_time` of `userProfileProvider`. The reminder's switch has no provider: it is read when the card is built, so a change shows when the screen is opened again.
- Why: `You usually start training around 6:45 PM.`
- What: `Your profile says 8:00 PM.` or, for none and for a text that is no time, `Your profile has no set time for it.` Then `Your coach reads it, and so does the workout reminder.`
- Button: `SET IT TO 6:45 PM`. After it: `Your usual training time is 6:45 PM now. You can change it in Edit Profile.`
Accept: a case `ProposalCode.r1` in the accept switch of `proposal_cards.dart`: `updateProfileIf` writes `preferred_workout_time: 'HH:MM'` (the shape Edit Profile writes) while `clockOf` of the stored value is still the one the card saw and the same user is signed in; then the record, through the `_recordAfter` of T2. Payload: `value` and `was`, both clocks or null, never the raw text. When the time changed meanwhile the tap writes and records nothing, as T2's does; the card has by then redrawn. A payload without `value` (the bare one of a test) records nothing.
Key: `r1:<HH:MM>`. Returns after 14 days (the catalogue's default) and only while the profile and the starts still disagree. 00:00 can be offered to someone who starts around midnight: it is their time, and the card promises nothing about it.
The words of a time ("6:45 PM") come from ONE function: the private one of the Notifications screen moves to `clock_text.dart` and both use it.

## Files, pins, docs
New: `usual_start.dart`, `usual_start_reader.dart`, `reminder_time_flag.dart`. Changed: `clock_text.dart`, `notification_settings_screen.dart` (its formatter moves), `proposals_provider.dart`, `proposal_cards.dart`, `proposal_copy.dart` (`nameR1` becomes `Usual training time`), the dev panel.
Pins: `athlete_state_registry_test.dart` (a rule of its own, its readers), `session_changes_walks_and_scans_test.dart` (the fourth reader), `signed_out_provider_rebuild_behavioral_test.dart`, `proposal_pro_gate_test.dart` (a bare r1), `proposals_flag_off_identity_test.dart`, `ward_button_label_fits_test.dart` (`SET IT TO 12:45 AM`).
Docs: `athlete-state.md`, sot_registry (`session_changes_store`; the third writer of `preferred_workout_time`), naming (`usual start`, not `usual training hour`), functionality flow, `ship_dark_pending_review.yaml` (its own row and the ORDER line after AS7), `profile/CLAUDE.md`, `train/CLAUDE.md` and `core/services/CLAUDE.md` (four cards read the session records), OI-708, the design's R1 row (from the start, not from `usualTrainingHour`; no reminder minute).

## Tests (each mutated once)
Rule: 4 and 5 starts; 5 of 7 and 5 of 8; 60 and 61 minutes; 23:55 and 00:10 mixed; two habits; a tie; an even count; the quarter at 7 and 8 minutes; back over midnight.
Reader: an IST minute from a UTC instant at 18:29 and 18:31 UTC; two sessions under one key; key 42 and 43; a start before midnight finished after it; a session without a readable start.
Card, on real Hive: no time, 44 and 45 minutes, `07:30:00`, a text that is no time; the reminder off by the plural key alone and by the singular key alone; free and PRO, and each with their logs not back; each flag alone, with everything else in place; the time changed in the profile while the card is up; the accept, Edit Profile's value and the push map after it, the record; a time changed between the card and the write; another account in between; a write that fails; 14 days; stop and TURN ON.
Switch off: no card, no read of the session records.

## What a user sees
After the server's flip and the switches: from the fifth workout logged on the workout screen (about week 2) one card, free or PRO, if their profile holds no time or another one. It is the last in the order, so on Home, which shows one card, it waits behind any other; the Captain's Log shows all. Nothing for who already set the right time.
