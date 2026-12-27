---
reviewed_at: 2026-12-27T12:00:24+05:30
staged_against: 8be0c63b9d09b293baac007241fd706d71e91220
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, unawaited_no_error_sink, guard_without_its_mirror, missing_input]
findings_count: 8
verdict: accepted
verdict_note: accepted by the author under the founder's delegation of 2026-12-16; all eight findings answered; the answers make the change platform tier (the restore)
---

# Code Review — steps-reconnect (OI-776), base 6d917f1fd, head 8be0c63b9

No P0/P1. Two tests the record calls complete leave a real guard unpinned (found by trying the break); the rest is design edges and doc overclaims.

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** lib/core/services/health_sync_service.dart:114-115, 196, 255 (the `.timeout(answerWithin)` calls); test/helpers/fake_health_phone.dart:62-63
- **claim:** The ten-second end is pinned for ONE call only (`getTotalStepsInInterval`): `FakeHealthPhone.hangs` hangs nothing else. The same guard on the permission question (`isAllowed`), the weight read and the sleep read has no test. A real hang there blocks `_syncInFlight` for good: every later `syncToHive` is a follower of it (line 282-283), so the splash `await syncToHive()` (splash_screen.dart:309), `readAgain` and `resumeSync` all wait on it.
- **verification:** In my own tree I removed `.timeout(answerWithin)` from `has()` in `isAllowed` AND from the weight read in `fetchLatestWeight`: `test/contracts/health_sync_read_again_test.dart` stayed 10/10 green (put back). The diagnose table says "no end to a count that never comes | 1" — that is the steps call alone.
- **suggested-fix:** let `FakeHealthPhone` hang `hasPermissions` and `getData` (and the sleep call) per type; one test each: the read ends and the next one works.
- **status:** fixed: the fake phone holds up whichever call it is told; the test runs the permission (also on the very first read), the steps, and the sleep and weight reads.

## Finding 2 — P2 — guard_without_its_mirror
- **file:line:** lib/features/home/widgets/health_reconnect_slot.dart:109
- **claim:** `if (!wanted() || asked == owner) return;` after `await resumeSync(...)` is the only guard against a sheet over a page, another tab or another account that arrived during the wait (the wait is up to 2 × 10 s of phone answers). No test finds it gone.
- **verification:** replaced the line by `if (asked == owner) {` : `test/widgets/health_reconnect_slot_test.dart` 10/10 green (put back). Tests 193/212 put the window over Home BEFORE the check starts, never during `resumeSync`.
- **suggested-fix:** a test whose fake phone holds `hasPermissions` open, then pushes a page / signs out / switches tab, then releases it; expect no sheet and no mark.
- **status:** fixed: a test opens another page while the phone is being asked; no sheet and no mark.

## Finding 3 — P3 — writer_reader_drift (cross-account, K2/K4)
- **file:line:** lib/features/profile/providers/profile_provider.dart:889-895 (`health_sync_turned_off_by`); lib/features/home/widgets/health_reconnect_slot.dart:109-113 (`health_reconnect_asked`)
- **claim:** Both marks hold ONE account id in one key. A turns off (mark=A); B signs in and turns off (mark=B, A's lost); A signs in again with step rows from the last 30 days and the phone still allowing: `resumeSync` turns the sync on for A who turned it off. The asked-mark has the mirror: A, B, A, B on one phone shows the sheet each time the owner changes. The plan's "both marks hold the account" and the record's "the off is kept" are true for one account per phone only. Same cell: an account that turned the sync off with the OLD build (`health_sync_enabled=false`, no mark) and signs out/in is resumed silently (sign-out clears the key to null, `healthSyncLapsed` then true).
- **verification:** read `toggleSync` (put overwrites; delete only if equal to owner) and `_check`; the test "another account's off removed" covers B turning ON, not B turning OFF.
- **suggested-fix:** store a set/map keyed by account id (one key per account: `health_sync_turned_off_by_<uid>`); optionally treat a stored `false` before the sign-out as an off (not possible after `clear()`), so accept or note for testing accounts only.
- **status:** fixed: one choice and one mark for each account (`health_sync_choice:<uid>`, `health_reconnect_asked:<uid>`), and a silent return needs that account's own yes on this phone. An off of an older version has no choice stored, so that account gets the sheet once and is not resumed silently.

## Finding 4 — P3 — writer_reader_drift (K3)
- **file:line:** lib/core/services/health_sync_service.dart:370-385; lib/core/services/sync/sync_health.dart:618 (restore skips a day that has a local row), :389-410 (push upserts the local count)
- **claim:** "A day's count only grows ... here and in the cloud" holds only when the account's own row is ALREADY local. If the sync runs before the restore (sync_service.dart:1540 runs it first; a quick tap on Connect before the restore tick), the phone's partial count X (or 0 on a new install: `stored is! num` writes 0) becomes the local row, the restore skips the day (`healthBox.get(key) != null`), and `_syncStepsLogs` upserts X over the cloud's Y>X. The lapsed path itself is safe (it waits for the rows). The record's answer to round 1 finding 2 overstates.
- **verification:** read the three sites above; no test runs the sync before a restore with a higher cloud row.
- **suggested-fix:** either say so in the record, or make `_restoreStepsLogs` raise a local row that holds fewer steps than the cloud's, never lower.
- **status:** fixed: `_restoreStepsLogs` raises a local row that holds fewer steps than the cloud's and never lowers one (test in `steps_skip_test.dart`).

## Finding 5 — P3 — blast_radius_mismatch / CLAUDE.md §4.4 rule 4
- **file:line:** lib/features/home/widgets/health_reconnect_slot.dart:84-96, 113
- **claim:** A widget reads `configBox`, `migrationBox`, `healthBox` and writes `migrationBox` directly; rule 4 says widgets never call Hive. Same file defines the box key (`kHealthReconnectAskedKey`) that no repository owns.
- **verification:** grep `HiveService.instance` in the file.
- **suggested-fix:** move the two reads and the mark write behind `BiometricNotifier` (it already owns the other mark).
- **status:** fixed: the slot touches no box; `BiometricNotifier` owns both keys (`isLapsed`, `takeReconnectAsk`).

## Finding 6 — P3 — guard_without_its_mirror (iOS)
- **file:line:** lib/core/services/health_sync_service.dart:117
- **claim:** On iOS `hasPermissions` is always null, so `isAllowed()` is true for both types: `resumeSync` switches the sync on for a lapsed account without any permission asked, and a revoked permission never turns the switch off. Not a window, not built yet; the plan says "no missing state" on iPhone but not this.
- **verification:** read `has()`; `resumeSync` (profile_provider.dart:862).
- **suggested-fix:** on iOS return null (no answer) from `isAllowed` so `resumeSync` falls to the sheet; or note it in the plan's Not done.
- **status:** fixed: on an iPhone `resumeSync` is always false, so it is the sheet.

## Finding 7 — P3 — writer_reader_drift (K7/K9)
- **file:line:** lib/features/home/widgets/health_reconnect_slot.dart:109-113; lib/features/home/widgets/today_workout_card.dart:885-887
- **claim:** (a) `health_reconnect_asked` is never cleared by a successful connect, so a second lapse (Android auto-reset of unused permissions) never shows the sheet again for that account on that phone. (b) `stepsTileNote` is null while `steps > 0`: after a reinstall the restore brings today's earlier count, Home shows it as today's, no CONNECT, until midnight; the plan states this on purpose, so only the second-lapse part is new.
- **verification:** read `toggleSync` (does not touch the asked-mark) and `stepsTileNote`.
- **suggested-fix:** clear the asked-mark in `toggleSync(true)`.
- **status:** fixed: a new on clears the mark. (b) stays as it is: steps that came from the account's own row are shown.

## Finding 8 — P3 — missing_input / test weakening (K7)
- **file:line:** test/widgets/new_user_walk_details_test.dart:168-175; lib/features/profile/widgets/biometric_sync_card.dart:140, 183
- **claim:** The sheet-height pin went from `< 400` to `< card + 60` plus `< 600` where the page is 600 high: the second line is vacuous. Texts: "AVYA only reads" and "AVYA Fit" (the Android label, AndroidManifest.xml:37) name the app two ways; the settings path "Health Connect > App permissions" is the Android 13 and older layout (Android 14+ keeps it in Settings > Health Connect, "App permissions" too, so this is right enough). READ-only claim verified true (manifest holds only READ_STEPS, READ_WEIGHT, READ_SLEEP).
- **verification:** read the test diff and the manifest.
- **suggested-fix:** drop the vacuous line; one name for the app.
- **status:** no change: a sheet that fills the page is 600 high, so the second line does go red for it; "AVYA Fit" is the name Android's own list shows, where the text sends the user.

## Seat notes
K1 PASS. `requestAuthorization` (requestPermissions:91, requestSleepPermission:230) has callers `toggleSync` (profile_provider.dart:873, 885, reached only from the card's tap) and readiness_sheet.dart:179 (tap). `syncToHive`, `readAgain`, `resumeSync`, slot, splash (309) and sync_service (1540) never ask; the plugin's reads (health-13.3.1 getTotalStepsInInterval, getHealthDataFromTypes, hasPermissions) never ask. No loop path found.
K2 PASS with finding 3 (one-account marks) and 7a. Sign-out clears configBox (user_repository.dart:1236), leaves migrationBox. Unknown answer (exception, timeout) keeps the switch; Android with no Health Connect throws UnsupportedError in the plugin (null here, not false); permission taken back: false, switch deleted, sheet once.
K3 PASS locally (monotone guard at :372; midnight: one `stepsWall` for the day name and the interval; a clock set back only gives a lower count that is not stored; legacy keys are written inside the same `if`, and read nowhere in lib/supabase); NOT PASS across restore, finding 4.
K4 PASS for the same account and phone state (`stillOwner`, `isAllowed != true`, `turnedOff == owner`); finding 3 and 6 are the holes.
K5 PASS. `_onTop` walks both navigators and TickerMode (go_router 17.2.3 route.dart:1695 wraps a branch in `TickerMode(enabled: isActive)`); `_checking` drops a trigger during the wait but `wanted()` is read again after it and `didChangeDependencies` re-triggers; widget gone: `mounted &&` first. Guard after the wait is unpinned: finding 2.
K6 PASS in code (late answers die with `.timeout`; `_stepsAllowed` is assigned only on the awaited path), worst case 60 s per sync (sleep 20 + permissions 20 + steps 10 + weight 10); only the steps hang is tested: finding 1. `fetchStepsBetween` and `isAvailable` have no timeout (the first has StepsReread's own 5 s; `isAvailable` is reached only after a tap).
K7 PASS with notes. The time is the device's local clock (`nowWall()` is `DateTime.now()`, `.toLocal()` right), "today" is the IST day (a phone in another zone can say "today at 11 pm" for another day: P4); an older weight names its day; texts true (finding 8).
K8 PASS. Keys, boxes and types agree (bool/null/String owner); registry cites checked by hand: profile_provider shifts (+2, +77 and BiometricNotifier.build 762-845), health_sync_service 331-398 (= `_syncToHiveLocked`), home_screen 542 (`MeasurementDueSlot`) are right; no cloud column for the switch (grep supabase).
K9 PARTLY. Round-1 answers 1, 3, 4, 5, 6 hold in code; answer 2 ("here and in the cloud") is true only for a day that already has a local row (finding 4); "the three breaks no test found are found" left two more (1, 2).
K10 DONE. Two breaks no test found: (1) remove `.timeout(answerWithin)` from `isAllowed`'s `has()` and from `fetchLatestWeight`: 10/10 green. (2) slot line 109 without `!wanted() ||`: 10/10 green. Also tried and found red: unconditional delete of the off-mark (1 red), `_readToday` without the day test (1 red). Baseline of the seven files: all green (10, 10, 6, 5+4, 8, 6, 14 tests); every break put back (git status clean).

## Not done
- No device or emulator run; no screenshots; the plan's "Phone Check" proof is not checked.
- Did not run `flutter analyze`, the gates, `test/contracts` registry/parity gates, or the whole suite (not allowed).
- Did not read the nested CLAUDE.md/rules text or functionality-flow.md changes line by line, nor every `sot_registry.yaml` cite of the diffed files (sampled seven, all right).
- No probe test for finding 4 (read from code); no run for the sleep-call timeout (same class as finding 1).
- iOS behaviour read from the plugin source only.

## Triage

Seven fixed, one left with its reason. The second plan review (same commit) found the first, third, fourth and sixth independently. New breaks for every new guard: see the diagnosis.

## Tuning entry
- **2026-12-27** - blast-radius account - 8 findings; 0 false_alarm; tuning: none (new sub-check candidate for guard_without_its_mirror: when a guard is added to N calls of one family, the fake of the phone must hang EACH of them, and the post-await re-check of a wait must be tested with a change DURING the wait).
