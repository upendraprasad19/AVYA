---
reviewed_at: 2026-12-22T04:03:51+05:30
staged_against: 5b7b7e29e (origin/main...5b7b7e29e, base 0245588b7); delta 86b94837f (CI green on 86b94837)
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, unawaited_no_error_sink, moved_reads, inserted_lines_cites]
findings_count: 8
verdict: accepted
---

# Code Review — as2d3-sleep (OI-695 + OI-726)

No P0 or P1. Production code reads correct against the plugin source (health 13.3.1), Hive's put (readable at once), the restore and the push.

## Finding 1 — P2 — behaviour_change_worse_row (naps)
- **file:line:** lib/core/services/sleep_nights.dart:19-38 (`sleptHoursOfNight`), lib/core/services/health_write_service.dart:150-160
- **claim:** An ordinary user in India who sleeps 23:00-06:30, opens the app at 07:00 (row 7.5 h) and naps 14:00-14:40 now gets today's row raised to 8.17 h by the next sync (the nap's middle falls in the 18:00-18:00 day, and `keepFullerSleep` raises). Before, the first write of the day stuck at 7.5 h. The same happens to yesterday's row for yesterday's afternoon nap, raised the next day. The readiness SLEEP axis, the coach's `sleep_7d`, and the cloud row the server callout reads then state a night that was not slept in one stretch. The plan (D1) calls this "as today when the first sync comes after it"; that is true only for a first sync after the nap, not for the common first-sync-in-the-morning user, so the claim understates the change. Also stated nowhere in diagnose 7b3e90 impact_analysis.
- **verification:** `sleptHoursOfNight([s(20 23:00,21 06:30), s(21 14:00,21 14:40)], 21 18:00)` is 8.17; the existing test line "A nap is part of the day" pins it as intended. The decision is founder-level: keep, or count only sessions of a minimum length (for example 3 h) toward the night.
- **status:** kept, as the converged plan decided (naps belong to the day); stated in the plan's limits and on the founder's list (point 14) in 86b94837f.

## Finding 2 — P2 — guard_without_its_mirror (test never runs in CI)
- **file:line:** test/contracts/sleep_nights_behavioral_test.dart (last test, `skip:` unless TZ=America/New_York); lib/core/services/sleep_nights.dart:71
- **claim:** The only test of the abroad guard `if (dayKeyOf(wall.toLocal()) == todayKey)` is skipped under CI's IST pin and under capped_test.sh (it exports TZ=Asia/Kolkata). Mutant 2 (the guard replaced by `if (true)`) leaves both sleep_nights_behavioral_test.dart (13 pass, 1 skipped) and sleep_night_key_parity_test.dart green. The diagnose doc admits this for one mutant; the guard's only protection in the merge flow is nothing. Same shape for every "the pass" test: all 8 are skipped unless TZ=Asia/Kolkata, so a plain `flutter test` on a UTC box (the VPS without the TZ prefix) reports them as skipped, not run.
- **verification:** mutant 2 below. Fix idea: make the guard a pure function of (wall, offsetHint) or inject the zone so the abroad case runs in IST.
- **status:** fixed in 86b94837f: the phone's offset is a test seam (`debugPhoneUtcOffset`); the abroad test runs on any machine and the guard's mutants redden under IST (delta item 1).

## Finding 3 — P3 — docs_false_statement
- **file:line:** lib/core/services/CLAUDE.md (new `sleep_logs from the phone` row), docs/sot_registry.yaml `sleep_logs` readers
- **claim:** The row says "ONE row rule in health_read_service.dart ...: never read the hours of a row yourself". `nutrition_repository.dart:316-333` `getSleepStats` (used by `pattern_detector.dart:275`) reads `duration_hrs ?? sleep_hours` itself, over every Hive value (not the `sleep_log_` keys), without the (0, 24] rule. It knows both fields (no drift today) but is a second copy of the rule. The registry keeps `reader_manifest_complete: true` for `sleep_logs` while listing neither it nor `sleepHoursForDate`; `BiometricNotifier.build`'s `fields_read: [type, sleep_hours, date]` no longer lists `duration_hrs` it now reads.
- **suggested-fix:** point `getSleepStats` at the shared rule or soften the sentence and list the reader.
- **status:** fixed in 86b94837f: `getSleepStats` reads through `HealthReadService.sleepHoursOfRow`; registry readers and fields_read updated (delta items 2, 3).

## Finding 4 — P3 — rule 25 difference not recorded
- **file:line:** supabase/functions/i-see-you-callout/pr_moment.ts:45-51 vs lib/core/services/health_read_service.dart:67-73
- **claim:** The server's `sleepHoursOf` accepts any finite `duration_hrs` ("A logged 0 is 0", no upper bound, numeric strings); the app's new row rule treats 0 and >24 as no night. No real writer stores 0 or >24 (`logSleep` and `keepFullerSleep` refuse them), so no live effect; `docs/architecture/coach-one-rule.md` row 112 covers only the date.
- **status:** recorded as OI-727 and coach-one-rule row 113 (the server port needs an Edge Function deploy, the founder's go) in 86b94837f.

## Finding 5 — P3 — process / plan scope
- **file:line:** docs/plans/athlete-state-as2d3-sleep.md, docs/plan-reviews/as2d3-sleep.md
- **claim:** OI-726 (diagnose 9e47d1: `health_read_service.dart`, `ai_snapshot_builder.dart`, `profile_provider.dart`, account tier) is in the branch but not in the plan or in the two review rounds the record states ("Docs" and "Tests" sections name OI-695 only). The plan also says `keepFullerSleep` gives "a failed result"; it returns `false`. Diagnose 9e47d1 `readers` cites `_getSleep7d` at line 1577 for the old reader (old line 1593); diagnose 7b3e90 cites `_syncSleepLogs` at 311 (function is at 318; the registry's 311-361 predates this diff).
- **status:** fixed in 86b94837f (plan wording, OI-726 in the plan, 9e47d1 cite); the 7b3e90 cite fixed with delta N1.

## Finding 6 — P3 — stale rows survive (stated limit, one addition)
- **file:line:** lib/core/services/health_write_service.dart:155-160
- **claim:** A `health_connect` row written by the OLD build with two apps' overlapping sessions summed (for example 15 h) is never lowered: the rule only raises. A restored (`cloud_restore`) row never changes, and a `health_connect` row with no `sleep_hours` is left alone (`stored is! num`). Both are fail-safe and stated for restored rows; the inflated-old-row case is not stated.
- **status:** stated in the plan's limits in 86b94837f (an old summed health_connect row is never lowered).

## C7 and the last commit (anti_fabrication_grounding_test rewrite)
The old fixture (`sleep_log_<milliseconds>`, field `hours`) is a shape no writer stores: `git log -S` over lib finds no writer of `hours` or of a millisecond `sleep_log_` key, and `_restoreSleepLogs` uses the cloud `date` as the key. The rewrite (4 logged rows, 1 restored row with `duration_hrs` only, 1 nine days old; count 5) covers both real row shapes and the 7-day limit (mutant 3 reddens it). It does not hide a regression for any row a real writer or the restore stores. Real change, not a hidden regression: a stored row with no usable hours (for example a restored row whose cloud `duration_hrs` is NULL) was counted before (as a night of 0 h) and is not now; `sleep_logs_behavioral_test.dart` "a row without hours is no night" pins it, and diagnose 9e47d1 impact_analysis states it. The coach's `sleep_logs_count_7d` for an ordinary user (rows from `logSleep`, `keepFullerSleep`, restore) is unchanged.

## Delta pass on 86b94837f (same seat)
P0 0, P1 0, P2 0, P3 2. Both P2s fixed; mutants of the guard red under IST.

## Finding 7 — P3 — inserted_lines_cites (delta N1)
- **file:line:** docs/diagnoses/2026-12-22-a-night-synced-while-asleep-stays-short-7b3e90.md:17, :26
- **claim:** `_syncSleepLogs` cited at 311 (function at 318); `sleep_nights.dart` cited at 70 for the row day (now 88).
- **status:** fixed in the acceptance commit (318; 88, `syncSleepNights`, the row day through `sleepRowDateFor`).

## Finding 8 — P3 — stale_statement (delta N2)
- **file:line:** same doc, lines 37, 39, 43
- **claim:** still says the abroad case needs TZ=America/New_York.
- **status:** fixed in the acceptance commit (the offset seam; CI runs both halves).

Delta detail:


1. FIXED. Seam: `debugPhoneUtcOffset` null gives `t.toLocal()` and the original `DateTime(local.y, m, d - back, 18)` (sleep_nights.dart `_phoneWall`, `_sixPm`), byte-for-byte the old path. Mutants in seat_delta, run under IST (capped_test.sh), with the guard line replaced: (A) back to `wall.toLocal()`: abroad half red (expected 4, got 10.0); (B) `if (true)`: red; (C) `if (false)`: 2 red (the abroad test's at-home half and the existing yesterday test). The test is no longer skipped anywhere (14 pass, 0 skipped).
2. FIXED. `sleepHoursOfRow` is public static, used by `sleepHoursForDate`, `sleepHoursByDay` and `getSleepStats` (import present). Mutant: `getSleepStats` back to `duration_hrs ?? sleep_hours`: sleep_logs_behavioral_test 1 red (the 25 h row is counted). Fixture arithmetic checked (5 and 24 give 14.5, one below 7).
3. FIXED. Cites at 86b94837f: sleepHoursForDate 38-47 (doc 38, close 47), getSleepStats 312-361 (doc 312, close 361), sleepHoursByDay 52-63 unmoved (the +1 line sits after it); nutrition_repository hunk is net 0; BiometricNotifier fields_read lists duration_hrs; new readers present.
4. FIXED. OI-727 is appended at the end with the same fields as its neighbours, Status OPEN, the deploy blocker in prose, `pr_moment.ts:45` correct. coach-one-rule row 113 has the six columns, app rule `sleepHoursOfRow`, server `pr_moment.ts sleepHoursOf`, `-` fixture, `OI-727`; both cited symbols exist. I could not check the mint script's allocation (not run).
5. Review P3s: 3 (second copy of the rule, registry) FIXED; 4 FIXED by OI-727; finding 1 (naps) and 6 (old inflated rows) explained in the plan's stated limits (not in the diagnose doc's impact_analysis); finding 5: plan `false` wording, OI-726 in the plan, and diagnose 9e47d1 cite 1593 FIXED; diagnose 7b3e90's `_syncSleepLogs` cite 311 NOT FIXED (see N1). Finding 2 FIXED (item 1).

### Findings
- N1, P3, NEW (inserted-lines cite drift): docs/diagnoses/2026-12-22-a-night-synced-while-asleep-stays-short-7b3e90.md:26 cites `sleep_nights.dart line: 70` for `sleepRowDateFor`; the 18 added lines moved it to 88 (`final todayKey`, sleep_nights.dart:88). Line 17 still cites `_syncSleepLogs` at 311 (function at 318).
- N2, P3, NEW (stale statement): the same doc says the abroad mutant is red "only with TZ=America/New_York, which CI does not run" (line 39), lists "a phone in New York (TZ=America/New_York)" (line 37) and "tests in two time zones" (line 43). Since 86b94837f the test sets the offset itself and runs everywhere.

### Not done
- Full suite, analyze and gates not run (CI green per the brief); no Deno test; OI allocation by mint_oi.sh not verified; the nap decision (founder list) not located on any board; no mutants of `_sixPm`'s offset branch itself beyond the guard.

## Founder triage notes
Accepted by the author under the founder's delegation (2026-12-16): every finding terminal, CI green on 86b94837. Founder decisions still open on the board: naps (point 14), OI-727 deploy (point 15).


## Tuning entry
- **2026-12-22** - blast-radius account - 6 findings; 0 false_alarm; tuning: none (a skipped-in-CI test is a mutation survivor class: run each mutant also in the zone the test needs).

## Seat notes

Counts: P0 0, P1 0, P2 2, P3 4. Advice: accept after a decision on finding 1 and either a CI-runnable abroad test or an explicit note that the guard is unprotected in CI (finding 2). The rest are doc fixes.

Result lines:
- C1 sleptHoursOfNight: merge, middle, borders (18:00 exact middle goes to the earlier day, next day excludes it, so no double count), touching sessions merged, DST (local-calendar 18:00 by the DateTime constructor, durations absolute): correct. Plugin points: Android returns one `SLEEP_SESSION` point per record, start to end, UTC or local instants compared as instants; only SLEEP_SESSION is requested (`_sleepTypes`), `removeDuplicates` is exact-equality only. Worse row for an ordinary Indian user: the napper (finding 1). Night workers and split nights better than before.
- C2 keepFullerSleep: the check and the put have no await between; Hive's `put` inserts into the keystore in `beginTransaction` before its first await (hive 2.2.3 box_impl.dart `_writeFrames`), so the "readable at once" claim is true; a manual entry in flight wins either way (logSleep overwrites unconditionally, keepFullerSleep skips non-health_connect). Row shape equals the old logSleep row (duration_hrs + sleep_hours + source + created_at), so `_syncSleepLogs` fingerprint changes on a raise and pushes; `_restoreSleepLogs` skips an existing key. Only other writers of `sleep_log_*`: logSleep (manual, coach, Profile), `_restoreSleepLogs`, dev simulation clear. No defect; finding 6 for stale rows.
- C3 syncSleepNights: owner null returns false before any read (before: the splash sync's `healthBox.get` threw inside the sync, so this is better); owner re-checked in the writer; account change during read tested; read window 06:00 two days ago to the test-clock `wall` covers both nights and Health Connect returns overlapping records; a read error returns null (told), the Android plugin returns an empty list on error (not told, nothing written); no timeout on a slow read, as before. Yesterday rule correct in IST; abroad guard unprotected in CI (finding 2). The today path is not guarded abroad (its key is the IST day, as before; same as old behaviour).
- C4 callers: both go through `syncSleepOnly` (catches all, never throws, so a sleep error no longer aborts the steps sync); `fetchSleepSessions` keeps the quiet `hasPermissions` check and never requests; the sleep pass still runs before the steps permission; the readiness sheet calls `syncSleepOnly` after the grant and reads `sleepHoursForDate` afterwards; web returns early; iOS `SLEEP_SESSION` is unavailable, `getHealthDataFromTypes` throws inside the try, returns null as before. Two concurrent passes are monotone (tested).
- C5 removed members: `fetchSleepHoursLastNight`, `shouldWriteSyncedSleep`, `_countSleepLogsLast7Days` have no live reference (only old docs, a comment in sleep_chat_routes test, and an old plan). The four `shouldWriteSyncedSleep` tests were dropped from readiness_sleep_axis_test: their rules (no reading, zero/negative, existing row wins, reading with no row writes) live in "the writer" (0 and >24), "any other row stays", "no answer writes nothing", "03:00 then 08:00"; negative hours are covered only through the 0 case (`hours <= 0`). The two removed profile-source tests in sleep_logs_writer_to_reader_test were "contains sleep_log_" presence checks, replaced by stronger ones. No rule dropped.
- C6 tests, mutants (each exact `sed`, `grep -c` = 1 confirmed, run in the seat copy): 
  1. health_write_service.dart `stored >= hours` to `stored > hours`: sleep_nights_behavioral_test 1 red (killed).
  2. sleep_nights.dart abroad guard `if (dayKeyOf(wall.toLocal()) == todayKey) {` to `if (true) {`: 0 red in sleep_nights_behavioral_test (13 pass, 1 skipped) and 0 red in sleep_night_key_parity_test. SURVIVES (finding 2).
  3. ai_snapshot_builder.dart `_getSleep7d` cutoff removed (`if (true) {`): anti_fabrication_grounding_test 1 red, sleep_logs_behavioral_test 1 red (killed).
  4. health_read_service.dart `sleepHoursByDay` without `_isRealIstDateKey(day)`: sleep_logs_behavioral_test 1 red (killed); anti_fabrication green (expected, no junk key there).
  5. `_sleepHoursOf` `v <= 24` to `v < 24`: sleep_logs_behavioral_test 1 red (killed).
  6. profile_provider.dart reader reverted to `sleep_hours` of the key only: sleep_logs_behavioral_test 1 red (killed; the source-pin test also reddens).
  The tests are not green for a wrong reason in the cases run: the anti_fabrication rewrite needs both the 7-day cut and the `duration_hrs` field (the commit's two claims reproduce: mutant 3, and by reading, the restored row is the fifth).
- Last item, docs line by line: false or stale statements only: findings 3, 5, plus the registry `fields_read` for BiometricNotifier. Cites checked by hand: sot_registry `keepFullerSleep 137-173` (signature 137, close 173), `sleepHoursByDay 52-63`, profile_provider `688-754` / `780-788` / `793` (the 780-788 range starts mid-comment and ends mid-body, same as its base 783-791, not new), health_write_service shifts all +53 (setWaterMl, logWeight, logReadiness, logMeasurement(s), measurementRecordWith, the 72-596 span) correct, ai_snapshot_builder -16 between 1177 and 1578 and -25 after (1217-1284, 1442-1485, 1493-1560, 1658-1732, 1785-1812, 1819-1883, 1893-1965) correct, health_sync_service `_syncToHiveLocked 316-397` correct. diagnose cites: `_restoreSleepLogs 542` correct, `sleepHoursForDate 44` is the body (43 is the signature). Plan, plan-review record (`bpass: pending` is expected), closed_issues (OI-695, OI-726 moved, none left OPEN), naming_conventions row: no false statement beyond finding 5.
- C7 readers of a `sleep_log_*` row: lib: `sleepHoursForDate`, `sleepHoursByDay` (rule), `BiometricNotifier.build` (via the rule; its typed-entry and legacy `sleep_logs` list branches read `sleep_hours` only, and the list's only writer, a pre-2026-05-16 chat build, wrote `sleep_hours`), `_getSleep7d` (rule), `getSleepStats` (own copy, both fields, finding 3), `_syncSleepLogs` (pushes `duration_hrs`, no fallback; every writer sets it), `_restoreSleepLogs`. supabase/functions: only `i-see-you-callout` reads cloud `duration_hrs` (finding 4); no function reads `sleep_7d` or `sleep_logs_count_7d` by name. Coach list/count for an ordinary user: unchanged except a restored night now carries its hours instead of 0, and a row without hours no longer counts. Signed-out / account switch: Profile still returns early on `<anon>` and reads the same `HiveService.healthBox` getter as before.

Not done:
- No run under TZ=America/New_York (capped_test.sh pins IST; I did not change it), so the abroad test and mutant 2 under NY are unrun.
- No device or real Health Connect read; plugin behaviour is from source (Dart and Kotlin) only.
- The full suite, `flutter analyze` and the gates were not run (CI is green on the commit per the brief).
- The 26 and the other mutants in the diagnose docs were not re-run; only my 6.
- Edge Function tests (Deno) not run; server rule compared by reading.
- Whether Health Connect returns session records with `recordingMethodsToFilter` empty includes manual entries was read, not tried.
