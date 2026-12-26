---
reviewed_at: 2026-12-24T10:46:10+05:30
staged_against: 40bcddb48 (base 6124e9825, PR 631 branch as4a4-burn-cards)
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, missing_input, unawaited_no_error_sink]
findings_count: 5
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding is terminal, GitHub's 17 checks were green on the reviewed branch head 8eb723a53 (PR 631)
---

# Code Review — 40bcddb48 (OI-737, the times under Notifications)

No P0, no P1, no P2. Five P3. The eight mutants (below) all turned the test file red.

## Finding 1 — P3 — writer_reader_drift
- **file:line:** lib/core/utils/clock_text.dart:7-14 against lib/features/ai_coach/services/induction_service.dart:157-161 and lib/features/profile/screens/edit_profile_screen.dart:386-394
- **claim:** `clockOf` accepts only `HH:MM[:SS]` with a two-digit hour. The profile's `wake_up_time` has one more writer that stores free text: coach induction copies `coach.get('typical_wake_time')` as it is when the profile has none (`updates['wake_up_time'] = cbWake`, then `UserRepository.updateProfileFields`). Edit Profile's own parser (`int.tryParse(parts[0])`) reads `6:30` as 06:30, and a Postgres `time` column reads `6:30` and `6:30 AM` as 06:30 (so the morning message does go by it), but the chip shows `7:00 AM` (the 07:00 default) and the row says "Around your wake-up time" for 07:00. A pick of 07:00 would also be written as a change. The test fixture `('soon', '7:00 AM') // the server falls back to 07:00 as well` states something false: the column is `time`, NULL is what falls back, and a stored `soon` would be rejected by PostgREST on the profile push (the historic 400 in `sync_profile.dart`'s comment).
- **verification:** `grep -n "typical_wake_time" lib/features/ai_coach/services/induction_service.dart` (line 157-161); `grep -n "wake_up_time" supabase/migrations/001_create_users.sql` (`time`); `grep -n "'soon'" test/contracts/notification_rows_writer_to_reader_test.dart`. Reached only where a coach-memory value exists and the profile has none; no live row measured by this seat.
- **suggested-fix:** allow a one-digit hour in `clockOf` (`\d{1,2}`, pad) and drop the false comment, or have induction store `HH:MM:00`.
- **status:** no change of the rule, the comment is fixed. The one writer of that coach key was the Muster screen (retired 2026-11-14), and its `_formatTime` always wrote two digits (`git show 0f42e2f3d`), so no stored value has the shape. The test's comment no longer speaks for the server.

## Finding 2 — P3 — accessibility (not on the lens list)
- **file:line:** lib/features/profile/screens/notification_settings_screen.dart:477-512
- **claim:** the chip is a `PopupMenuButton` whose child is a 10 pt text in an 8x4 padded box. Flutter's default tooltip/semantics label is "Show menu" (`popup_menu.dart:1748`, `1780`), so a screen reader says the time and "Show menu" without naming what it sets (the line is a separate node). The hit area is the child's size (about 24 pt high), below the 48 pt minimum. Same as the removed pickers; not a regression, but this screen is now the only place the time is set from Notifications.
- **verification:** `grep -n "showMenuTooltip" <flutter>/packages/flutter/lib/src/material/popup_menu.dart`; no `tooltip:` in `_TimePicker`.
- **suggested-fix:** `tooltip: 'Wake-up time'` and `Semantics`/min-size padding around the chip.
- **status:** fixed for the screen reader: the chip says `Change your wake-up time`, tested, mutant red. The tap area is what it was.

## Finding 3 — P3 — copy against the server after AS7 (C2)
- **file:line:** lib/core/copy/notification_rows_copy.dart:15-16
- **claim:** "On training days, when your workout is not finished yet" holds today (planned, no `workout_logs` row) and for the early reminder, but docs/plans/athlete-state-as7-server-reminder.md section 3, points 4 and 6, state two cases where a user whose workout is not finished gets no push that day (a usual time after 21:00 whose two ticks fail; a stale usual time after an early push). It is a description, not a promise, and I count it as true; flagged only because the diagnose doc says the words "hold before and after".
- **verification:** read section 3 of the plan against `workout-window-closing/index.ts` (planned strip day, no log, `workout_reminders` not `enabled:false`).
- **status:** accepted: the line says when the reminder comes and promises none; the seat counts it as true.

## Finding 4 — P3 — docs (C8)
- **file:line:** docs/diagnoses/2026-12-24-notification-times-do-nothing-a3e7d5.md, `readers:` third entry (`isNotificationEnabled ... line: 29`)
- **claim:** the function is at supabase/functions/_shared/notification_prefs.ts:258, not 29 (line 29 is inside the header comment). The other cites check out against the base file (`_getEnabled` 89, `_getTime` 99, `_setTime` 120, `profile/screen.dart` 285, `morning_alert_pick_quarter` 16). `restore_methods`/`sync_methods` names exist (`profile_sync_domain.dart:10-12`).
- **verification:** `grep -n "export function isNotificationEnabled" supabase/functions/_shared/notification_prefs.ts`
- **suggested-fix:** line: 258.
- **status:** fixed: line 258.

## Finding 5 — P3 — tests (C7)
- **file:line:** test/contracts/notification_rows_writer_to_reader_test.dart (whole group)
- **claim:** (a) one red test leaves the Hive session of its `setUp` open in a way that makes the following tests fail and, in mutant 8, the file hung until the 240 s cap ("loading ... [E]", 03:50): a real regression costs minutes of CI and a misleading list of failures, the first failure is the one to read. (b) There is no test for a profile that does not exist yet: `patchProfileWith` then writes `{wake_up_time, updated_at}` as the whole profile (`profile_write_service.dart:140-146`) and fires the profile push; harmless where the screen is reached after onboarding, unpinned. (c) the runtime of the file is 9 s of test time, 63 s with the compile: fine for CI. No clock, zone or order dependence found (the only clock is `nowWall()` for `updated_at`, which the tests remove or do not assert).
- **status:** accepted. A profile that does not exist yet is written like by Edit Profile, through the same service; the screen opens from the Profile tab, which needs one. That a red test leaves the box open is so in every widget test on real Hive here.

## Items checked and found clean
C1 (stored shapes: none, `07:00`, `07:00:00`, spaces; odd time in the menu once and sorted; a pick equal to the stored one writes nothing; another owner in between writes nothing; a failing write shows the line and the chip keeps the stored time). C2 (every sentence of the copy against 046, `morning-alert` (`floorToQuarterIst`, `getTodayIST`), `weekly-recap-ready` (cron `30 14 * * 0` = Sunday 20:00 IST, PRO only, active 14 days), `workout-window-closing`; edges 03:30 and 12:29 both reached by the two crons, and 03:29 and 12:30 not; `backups/live_cron_jobs.json` has the same two schedules). C3 (server reads only a literal `enabled === false` of the plural key; the screen and the Profile count (`normalize`) now agree). C4 (nothing reads `time` or `day` on the client or in `supabase/functions`; an old app version keeps writing them and lies as before; no new harm). C5 (provider follows token, restore tick and the key; misses only writers that bypass the notifier, i.e. coach induction, not reachable while the screen is open).

## Founder triage notes
Dispositions by the author, 2026-12-24: 3 fixed, 2 accepted with the reason. The seat's open items: the four test files it did not run are green on GitHub (8eb723a53, 17 checks).

## Tuning entry
- **2026-12-24** - blast-radius account - 5 findings; 0 false_alarm; tuning: none (every finding P3; a fixture comment naming the server as the reason for a fallback was false, so a comment that states a server rule needs the server code beside it).

## Seat notes
Mutants, each applied in the copy and confirmed with `grep -c`, run as `capped_test.sh` on `test/contracts/notification_rows_writer_to_reader_test.dart` (baseline: 13 pass):
1. `pref['enabled'] != false` to `== true` in `_getEnabled`: red (the "stored time without enabled" test).
2. `stillOwner: () => HiveUserSession.currentOwnerFullId == owner` to `() => true`: red ("another account signed in").
3. `ref.watch(restoreCompletedTickProvider)` removed from the provider: red (3 tests, including "a restore that ends").
4. the provider's owner comparison replaced by `token == '<anon>'`: red ("the open boxes of another account").
5. the equal-pick guard `clockOf(now['wake_up_time']) == clock` replaced by `now['wake_up_time'] == 'x'`: red ("picked again, writes nothing").
6. `options: {..._options, wake}.toList()..sort()` to `options: _options`: red ("a pick writes ... the menu holds the stored time once").
7. `if (when != null && enabled)` to `if (when != null)`: red ("a row turned off has neither line nor chip"; then the file hung to the cap).
8. `Expanded` around the line text removed: red ("twice the text size on a narrow phone", and "outside the hours").
(The hours of the crons were not mutated: the 1440-minute test compares `morningMessageReaches` with the two schedules read from the migration.)

Result lines: C1 clean + F1; C2 clean + F3; C3 clean; C4 clean; C5 clean (note above); C6 F2, no overflow at 320 pt and 2x (tested, and mutant 8 shows the test sees one); C7 F5, 8 mutants all red; C8 F4, other docs checked true (sot_registry initState range 49-68 is right: lines 49-68 of the new file).

Not done: no device or screen-reader run; no live database read (the cron schedules were read from migration 046 and `backups/live_cron_jobs.json`, not from `cron.job`); the weekly report function was not read (the Weekly Recap row maps to `weekly-recap-ready`); the other changed test files (`morning_message_hours_test`, `clock_text_test`, `signed_out_provider_rebuild_behavioral_test`, `notification_settings_weekly_checkin_row_test`) were read but not run by this seat (CI is green); the hours mutants (`kMorningMessageFrom`/`To`) were not run (8-mutant limit); commit 493a7a748 (shared clock formatting) was not reviewed; the plan-review record's `bpass: pending` was not touched.
