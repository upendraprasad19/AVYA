---
reviewed_at: 2026-12-22T01:36:52+05:30
staged_against: fc7af7f90 (base 14860a28f; plus 441c7275b test limit change, HEAD 38d8180be)
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, unawaited_no_error_sink, function_exception_swallow, guard_without_its_mirror, blast_radius_mismatch]
findings_count: 5
verdict: accepted
---

# Code Review — fc7af7f90 (AS2d2, OI-724)

No P0, P1 or P2 found. Five P3 findings.

## Finding 1 — P3 — guard_without_its_mirror (test gap, mutant survives)
- **file:line:** lib/core/services/steps_reread.dart:50 (`_runningOwner == owner`), test/contracts/steps_reread_behavioral_test.dart (no case)
- **claim:** Mutant M4 (join any running pass, drop the owner term) leaves all 12 tests green. The code is right (account B starts its own pass); nothing pins it. With the mutant, B's sync would join A's pass, which ends at the owner check, and B gets no re-read until its next sync.
- **verification:** seat copy, M4 below; baseline 12 pass.
- **suggested-fix:** one test: a pass of A is parked inside `read`, B opens, `run` is called, B's days are asked.
- **status:** fixed. A test in which one account's pass still runs while the other calls; the mutant is red.

## Finding 2 — P3 — writer_reader_drift (stale cite in docs)
- **file:line:** docs/diagnoses/2026-12-21-past-days-keep-a-partial-step-count-5d2a7e.md (writers: health_sync_service.dart line 401; ist_handling line 18)
- **claim:** the step put is at health_sync_service.dart:419 (401 is inside the sleep/permission block); `istDayInterval` is at steps_reread.dart:17, not 18. The sot_registry shifts I checked are right: health_write_service +2 before logHydration and +62 after (setWaterMl 347, logWeight 176, measurementRecordWith 574, range 561-594 and 72-543 all fit); _syncToHiveLocked moved 347 -> 356 (+9, ranges 304-394 -> 313-403 fit the +9).
- **verification:** grep -n "await hive.healthBox.put(stepKey" lib/core/services/health_sync_service.dart
- **status:** fixed. The registry's range of `_syncToHiveLocked`, about 40 lines off on main already, is corrected too.

## Finding 3 — P3 — false/unsupported statement + presence-only coverage
- **file:line:** diagnose 5d2a7e (touched_layers tier 1: "tests in two time zones"; regression_test_planned: "also run with TZ=America/New_York")
- **claim:** the test file only carries a comment "Run also with TZ=America/New_York"; nothing in CI or the test runs it in that zone (CI and capped runs pin IST). The new behaviour of today's row (IST midnight to `stepsWall`, one instant for key and interval) has only a source regex (test line 258-260): replacing `istMidnightUtc(wall)` by a local midnight reddens only the regex, and no test computes today's interval in another zone. The registry entry now cites the behavioural test as `behavioral_test_path`, which covers the re-read but not this half.
- **suggested-fix:** extract the interval (`istDayInterval(istDateStr(wall))` with `to = wall`) and test it under a non-IST `TZ`, or reword the diagnose to "one run, by hand".
- **status:** reworded: the New York run is by hand (13 of 13 passed there after the fixes), CI runs India time only.

## Finding 4 — P3 — writer_reader_drift (one sync, two day keys across midnight)
- **file:line:** lib/core/services/health_sync_service.dart:409-447
- **claim:** the steps row is now keyed by `istDateStr(stepsWall)` (inner `todayStr`, shadows the outer one) but the weight row below still uses the OUTER `todayStr` read at the top of the method. A sync that crosses IST midnight writes steps under D+1 and weight under D. The weight half is old behaviour, but the comment "a sync that crosses midnight must not write into yesterday's row" is true only of steps, and the shadowed name invites the next edit to use the wrong one.
- **suggested-fix:** rename the inner variable (`stepsDay`) or key weight from `stepsWall` too.
- **status:** fixed. One day name for the steps and the weight of a sync, from one instant; the test pins that there is one.

## Finding 5 — P3 — blast_radius / behaviour west of India
- **file:line:** lib/core/services/health_sync_service.dart:122
- **claim:** C3. For a device in IST nothing changes (checked: `istMidnightUtc` of an instant equals local midnight there). East of India the row is no longer too high (plan says so). WEST of India (a phone in New York) today's row now counts from IST midnight: at 20:00 New York (05:30 IST next day) it holds 5.5 hours, and it drops at every IST midnight (14:30 New York). The plan and diagnose mention only the east. Not a regression for a user in India; product is India-only.
- **status:** stated in the plan and the diagnose doc.

## Founder triage notes

Accepted by the author under the founder's delegation (2026-12-16): five P3, all fixed or stated; the reviewed commit was green on GitHub, the fixes land only on a green run of their own commit. The seat's open iOS question: the plugin's Swift reader answers 0, never null, for a day without data (`HealthDataReader.swift` `getTotalStepsInInterval`), so a pass finishes there too.

## Tuning entry
- **2026-12-22** - blast-radius account - 5 findings; 0 false_alarm; tuning: none (no new bug class; the surviving mutant is a test gap, not a skill gap).

## Seat notes
Result lines:
- C1 steps_reread.dart: ok. Joins: same owner joins, another owner starts its own (code right, M4 shows no test, F1). Another account while a pass runs: owner re-checked after every read and again inside both writers; an A->B->A swap lets an old pass continue, harmless (raise only). Marker: written only when all 14 answered, key 'steps_reread_on' does not start with 'step_' (checked against sync_health.dart:386 and sim clear list). One-hour wait: one slot (owner, until) in memory; two accounts in turn, B's failure overwrites A's wait, A then retries at once (harmless). 5 s limit: `.timeout` keeps a listener, so a late error is not unhandled; mutant M1 (no timeout) reddens 1. Late answer dropped. Exceptions: whole pass in try/catch, `run` itself cannot throw (field reads only). `_running` set after `whenComplete` chain: callback runs in a later microtask, so `identical` holds.
- C2 raisePastSteps / markStepsReread: claim holds. Read Hive 2.2.3 box_impl.dart:82 and keystore.dart:184: `put` calls `keystore.beginTransaction` (inserts the frames) synchronously before the first await, so a put is readable at once. healthBox is `rawBox` (no wrapper awaits). Restore (`_restoreStepsLogs`, sync_health.dart:608) is get-then-put with no await between, put-if-absent; today's sync put is for day >= today, never a day the pass raises (ago >= 1). No lost-update window found.
- C3: see F5 and F4. India: no day's number worse.
- C4: readers of a raised row: coach `_getStepHistory` (read at snapshot build), `_syncStepsLogs` (fingerprint includes steps, so the row is re-sent at the next full sync), `stat_snapshot_service` averages (not traced; reads its own snapshot rows). No screen shows past step rows, so nothing is stale; the user sees only the coach's numbers change.
- C5: `unawaited(StepsReread.instance.run(...))` at the end of `_syncToHiveLocked`: no throw path (checked), errors reach `ErrorTelemetry` inside. Not reached on the early returns (permission denied) or when an earlier step throws; fine. Dedup guard (`_syncInFlight`) completes before the pass starts, so it does not extend the splash. Sign-out during a pass: owner check ends it. Web: `_syncToHiveLocked` returns first on web; `fetchStepsBetween` also returns null. iOS: plugin 13.3.1 returns an int? from the channel; I did not read the Swift answer for "no data" (if it were null, a day with no data would keep the pass unfinished and it would re-run hourly) — not verified.
- C6 mutants (seat copy, baseline 12 pass):
  - M1 drop `.timeout(limit)`: 1 red (killed).
  - M2 drop the pass-level owner check: 2 red (killed).
  - M3 `answered == kDays` -> `answered > 0`: 2 red (killed).
  - M4 `_runningOwner == owner` dropped from the join: 0 red (SURVIVES, F1).
  - M5 drop `_waitOwner == owner` in the wait check: 1 red (killed).
  - (6th not run.)
- 441c7275b (limit 100 ms -> 30 s default, 100 ms only in the error/late-answer test): sound. Only the test of the limit sets a short one; M1 is killed by that test alone. Cost: a hung `read` in another test would wait 30 s.
- Docs: sot_registry shifts correct (F2); naming_conventions row true; CLAUDE.md row true except it says "owner checked after every wait" (true); plan-review record: `bpass: pending` is consistent; closed_issues OI-724 entry true ("Built as StepsReread"). False/unsupported: F2, F3.

Not done: no run of the full test folder; no run in TZ=America/New_York; no iOS Swift read; stat_snapshot_service not traced; 6th mutant not run; no device run.
