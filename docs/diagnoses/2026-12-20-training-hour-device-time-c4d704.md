---
bug_id: c4d704
date: 2026-12-20
batch: as1c-session-changes-training-hour (AS1c1, OI-704)
status: fixed
blast_radius: feature
symptom: >-
  On a phone whose time zone is not IST, Home's streak warning ("N-day streak at risk") used the wrong hours in three places. (1) The usual training hour
  was the median of the completion hours read in the zone the phone is in NOW (`toLocal().hour`), so a user who trains at 20:15 IST and is in New York
  had a usual hour of 9 and one in Tokyo of 23. (2) Whether the warning is due compared that hour with the phone's clock hour. (3) The banner's "NH LEFT"
  counted to the phone's midnight. Every other clock of the app (day keys, the streak itself, counter resets) is IST, so the warning could show hours
  after the IST day had ended, or count hours to a midnight that is not when the streak day ends. Not seen on a device: found by reading the code for the
  Captain's Log design (row G9), and reproduced by running the old body in child processes under Tokyo, UTC and New York. On an IST phone nothing was
  wrong and nothing changes.
concept: hive_field_name_wlog
sot_registry_entry: hive_field_name_wlog
writers:
  - { file: lib/core/services/workout_write_service.dart, method: "markCompleted (stamps completed_at as a UTC instant, `...Z`; since 2026-07-02)", line: 748 }
  - { file: lib/core/services/sync/sync_workout.dart, method: "_restoreWorkoutLogs (the cloud's logged_at text, an instant with an offset, possibly empty)", line: 1049 }
  - { file: lib/core/services/sync/sync_workout.dart, method: "_restoreScheduleCompletions (the cloud value, possibly null)", line: 1464 }
  - { file: lib/core/services/wlog_type_backfill_migrator.dart, method: "WlogTypeBackfillMigrator (derives completed_at from completed_at_ms as text with NO zone)", line: 81 }
readers:
  - { file: lib/features/train/services/training_hour.dart, method_or_widget: "istHourOfCompletion (the one hour rule; new)", line: 20 }
  - { file: lib/features/train/services/training_hour.dart, method_or_widget: "recentCompletionHours (the newest readable hours; new)", line: 40 }
  - { file: lib/features/train/repositories/workout_repository.dart, method_or_widget: "getRecentWorkoutCompletionHours (now one call of the rule; was the walk with toLocal().hour at :897 of 3fd846e03)", line: 891 }
  - { file: lib/features/home/providers/home_provider.dart, method_or_widget: "StreakWarningEligibilityNotifier.build (usualTrainingHour + streakWarningDue on istHourNow(); was an inline median at :431-443 and _evaluate with DateTime.now().hour at :465-481 of 3fd846e03)", line: 433 }
  - { file: lib/shared/widgets/streak_warning_banner.dart, method_or_widget: "StreakWarningBanner.build (streakWarningHoursLeft(istHourNow()); was DateTime.now() at :55 of 3fd846e03)", line: 34 }
hive_key_prefix: wlog_
hive_key_formula: "wlog_<istDateStr(day)> (unchanged; this fix changes a reader of the row's completed_at only)"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: not_applicable
contract_test_path: test/contracts/training_hour_zone_probe_test.dart
ist_handling: >-
  The subject of the fix. An instant (text with Z or an offset) is shifted to IST with istDateOf (lib/core/utils/ist_date.dart). Text with no zone is read
  as written: it is a wall clock, nothing stored says of which zone, and converting it through the device's current zone would move the hour when the
  user travels. The warning's current hour and the banner's hours left read istHourNow(), which follows the test clock.
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "n/a (no write; the reads go through WorkoutRepository.getWorkoutLogs, whose box is the user-scoped workout box as before)"
forbidden_patterns_checked:
  - { pattern: "\\.toLocal\\(\\)\\.hour", absent: true, scope: "training_hour.dart, workout_repository.dart, home_provider.dart, streak_warning_banner.dart (comments and strings removed, white space ignored)" }
  - { pattern: "DateTime\\.now\\(|nowWall\\(|TimeOfDay|fromMillisecondsSinceEpoch|_evaluate|\\.sort\\(", absent: true, scope: "the text of class StreakWarningEligibilityNotifier (the two greeting providers of the same file keep DateTime.now().hour by decision and are outside the slice)" }
  - { pattern: "DateTime\\.now\\(|nowWall\\(|shouldShow", absent: true, scope: "lib/shared/widgets/streak_warning_banner.dart" }
  - { pattern: "istNow\\(", absent: true, scope: "all of lib/ outside lib/core/utils/ist_date.dart (the standing OI-494 ban, test/contracts/ist_now_double_shift_behavioral_test.dart)" }
  - { pattern: "any `.hour` read", absent: true, scope: "the notifier class and the banner file (counted: every `.hour` must be the IST one)" }
proposed_fix: >-
  One pure file, lib/features/train/services/training_hour.dart (it imports the IST helpers only, so a plain `dart` process can load it):
  istHourOfCompletion, recentCompletionHours, usualTrainingHour, streakWarningFromHour, streakWarningDue, streakWarningHoursLeft and their constants.
  WorkoutRepository.getRecentWorkoutCompletionHours becomes one call of recentCompletionHours over getWorkoutLogs(). The notifier takes the usual hour
  from usualTrainingHour and the decision from streakWarningDue with istHourNow(); its inline median and its private _evaluate are deleted. The banner
  prints streakWarningHoursLeft(istHourNow()); its unused static shouldShow (a second copy of the decision, called by nothing) is deleted. No flag: on
  an IST device every answer is what it was. Nothing stored changes.
regression_test_planned:
  - test/contracts/training_hour_zone_probe_test.dart (the rule run in child processes under Tokyo, UTC and New York gives the same IST hours; the old body differs under each)
  - test/fixtures/training_hour_zone_probe.dart (the probe those processes run; holds the old body behind --base)
  - test/contracts/training_hour_as1c1_characterisation_test.dart (in an IST process the rules equal reference copies of the three old bodies)
  - test/features/train/training_hour_test.dart (literal cases; the repository and the notifier on a real Hive box and on the test clock)
  - test/widgets/streak_warning_banner_clock_test.dart (the banner's hours left on the test clock)
  - test/contracts/athlete_state_registry_test.dart (source pins with liveness cases; the registry rows)
related_bugs:
  - 26b360  # IST snapshot and counter resets: device-local time where the app means IST
  - 157d0c  # the IST date-key cluster: date keys built from the device clock
  - 9c1e4b  # OI-652: a local wall-clock time stamped into an `_at` field as if it were UTC
recurrence: |
  Recurrence of the class "device-local time where the app means IST" (26b360, 157d0c; 9c1e4b is the writer-side twin). The known-good fix of those,
  route the read through lib/core/utils/ist_date.dart and delete the local copy, is applied as it is: istDateOf for a stored instant and for the
  clock (istHourNow, which is istDateOf(nowWall()).hour). What is new here is the HOUR: the earlier fixes were about the day key. Two things the earlier fixes did not need and this one adds. (1) A
  proof in other zones: a test in an IST process cannot tell `toLocal().hour` from the IST hour (CI and the VPS suite pin TZ=Asia/Kolkata), so the
  earlier fixes' tests would stay green with this defect restored. The probe test runs the rule under three other zones and requires the old body to
  differ, which shows the probe can see the defect. (2) A stated rule for text with no zone, which the day-key fixes never met. The remaining sites of
  the class are the inventory of OI-397; this site is marked done there, with the no-zone limit.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "training_hour.dart (new), workout_repository.dart, home_provider.dart, streak_warning_banner.dart; flutter analyze --no-fatal-infos on the whole project; the five test files above green; the mutation run of this doc" }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "No stored value changes. test/features/train/training_hour_test.dart puts wlog rows into a real workout box in every stored form (Z, an offset, no zone, empty) and reads them through the repository and the notifier; one case writes through the real markCompleted and reads the hour back." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema is read or changed." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No cloud data is read or changed; the reader is device-only." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No Edge Function. Rule 25 checked: no coach tool, prompt or server function states a learned usual training hour (the snapshot's preferred_workout_time is the time the user STATED; i-see-you-callout names the IST hour of one session from the cloud instant)." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "No policy." }
  - { tier: 9, name: storage_buckets_and_objects, status: not_applicable, evidence: "No storage." }
  - { tier: 10, name: secrets_and_api_keys, status: not_applicable, evidence: "No secret." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "No external service." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "The warning is computed and shown on the device from local rows; nothing is sent." }
impact_analysis: >-
  Who sees a change: only a user whose phone is not in IST. Their usual training hour becomes the IST hour of their sessions, the warning becomes due by
  the IST clock, and "NH LEFT" counts to IST midnight, the moment the streak day ends. A user in IST sees exactly what they saw: every decision cell and
  every generated history gives the old answer (held by reference copies of the three old bodies). Pre-launch every account is a test account in IST.
  Kept, not fixed: a row stored with no zone gives the wall-clock hour of the device that wrote it (it did before too; `toLocal()` of a local value
  changes nothing), recorded on OI-397; Home's greeting stays on the device clock by decision. Stated limit of the tests: the Hive repository method is
  never run in a non-IST process; it is a pinned one-line call of a function that is. Not checked on a device.
---

# The usual training hour and the streak warning read the device's time zone, not IST (OI-704, c4d704)

## Symptom

Home's streak warning shows in the evening when today's workout is not done: from 3 hours after the user's usual training hour, never before 18:00 or
after 23:00, with a line "NH LEFT". All three hours came from the phone's own time zone.

Measured with the probe of this fix (`test/fixtures/training_hour_zone_probe.dart`), the same five stored instants read by the old body and by the new
rule. The instants are 20:15, 23:59 and 00:00 IST (stored with `Z`), 05:40 IST (stored with `+05:30`) and 04:40 IST (stored with `+00:00`):

| Process zone | Old body (`toLocal().hour`) | New rule |
|---|---|---|
| Asia/Kolkata | 20, 23, 0, 5, 4 | 20, 23, 0, 5, 4 |
| Asia/Tokyo | 23, 3, 3, 9, 8 | 20, 23, 0, 5, 4 |
| UTC | 14, 18, 18, 0, 23 | 20, 23, 0, 5, 4 |
| America/New_York | 9, 13, 13, 19, 18 | 20, 23, 0, 5, 4 |

Two rows stored with no zone (`2026-12-18T19:10:00`, `2026-12-17 06:05:00`) read 19 and 6 in every zone, by the old body and by the new rule.

## Root cause

Three reads of device time in one feature whose every other clock is IST:

1. `WorkoutRepository.getRecentWorkoutCompletionHours` (`workout_repository.dart:889-902` of `3fd846e03`) parsed `completed_at` and took
   `completedAt.toLocal().hour`. For an instant, `toLocal()` converts to the zone the device is in at the moment of the read.
2. `StreakWarningEligibilityNotifier._evaluate` (`home_provider.dart:465-481`) compared `DateTime.now().hour` with the threshold.
3. `StreakWarningBanner.build` (`streak_warning_banner.dart:55-56`) printed `(23 - DateTime.now().hour).clamp(0, 23)`.

The rule itself was also written twice more than needed: the median inline in the notifier (`:431-443`), the decision in `_evaluate`, and a second copy
of the decision in the banner's static `shouldShow`, which nothing called.

What was NOT wrong, checked because the first two plan versions assumed otherwise: text with no zone never followed the device zone. `DateTime.tryParse`
gives a local value for it, and `toLocal()` of a local value changes nothing, so its hour was always the hour as written.

**Bug history (§4.1.5).** `docs/diagnoses/` searched for the training hour, `toLocal`, the streak warning and the three files: no earlier diagnose doc
of this site. The class has two earlier batches, `26b360` (snapshot and counter resets) and `157d0c` (the date-key cluster), and a writer-side twin,
`9c1e4b` (OI-652). OI-397 holds the inventory of the sites of the class that are left; this one was added to it on 2026-12-19 and is marked done by this
fix. `c1e598` (2026-12-16, the streak warning's two week rules) touched the same notifier for a different rule (which day is a workout day) and is not
this defect.

## Fix

`lib/features/train/services/training_hour.dart`, new and pure:

- `istHourOfCompletion(Object? completedAt)`: null unless the value is non-empty text that parses; an instant (`isUtc`) gives `istDateOf(parsed).hour`,
  text with no zone gives `parsed.hour`.
- `recentCompletionHours(logsNewestFirst, {limit = kUsualHourSessions})`: each readable hour is added, then the walk stops once `limit` hours are held
  (so a limit under 1 still gives one hour, as the old walk did); an unreadable row does not count against the limit; the order given is kept.
- `usualTrainingHour(hours)`: null under `kUsualHourMinSessions` (3); else the median on a sorted COPY (an even count: the mean of the two middle values,
  rounded).
- `streakWarningFromHour(usualHour)`: `(usualHour ?? 19) + 3`, within 18 to 23. `streakWarningDue(...)`: never with a streak of 0, on a day that is
  not a workout day, or once today is done; else `currentHour >= streakWarningFromHour(usualHour)`. `streakWarningHoursLeft(currentHour)`:
  `23 - currentHour`, within 0 to 23.

Call sites: the repository method is `return recentCompletionHours(getWorkoutLogs(), limit: limit);`. The notifier computes
`usualTrainingHour(getRecentWorkoutCompletionHours(limit: kUsualHourSessions))`, decides with `streakWarningDue(..., currentHour: istHourNow())` and
still publishes `medianWorkoutHour: usualHour ?? kStreakWarningDefaultHour`. The banner prints `streakWarningHoursLeft(istHourNow())`. Deleted: the
inline median, `_evaluate`, `shouldShow`.

The clock read is ONE function of the rule file, `istHourNow()` = `istDateOf(nowWall()).hour`, called by the notifier and the banner.

**A correction during the build, recorded because three plan-review rounds and the local checks all missed it.** The plan (v4) and the first commit
read the clock as `istNow().hour` in the notifier and the banner. `istNow` is banned in `lib/` outside `ist_date.dart` (OI-494: its value is the
instant plus 5:30 and is easy to shift twice); `test/contracts/ist_now_double_shift_behavioral_test.dart` case D keeps the list of users EMPTY, and it
failed on the PR's first CI run. My local run before the push was "every test file that names an edited file or doc" (293 files), and that test names
neither: it walks `lib/`. The plan's fact F4 described `istNow()` without reading the tests that govern it. Fix: the sanctioned form
(`istDateOf(nowWall())`), in one function instead of two call sites, with T3 repointed (the readers must call `istHourNow()`, may not contain
`istNow(`, and may read no `.hour` at all). For a time-travelled debug build and for every test clock the two forms give the same hour. The whole of
`test/contracts/`, `test/core/`, `test/home/`, `test/widgets/` and `test/features/train/` was then run locally before the second push.

No flag (design principle 6 is about user-visible changes: an IST device sees none). Rollback is a revert of the merge; nothing stored changes shape.

## Tests

| File | Cases | What it holds |
|---|---|---|
| `test/contracts/training_hour_zone_probe_test.dart` | 7 | The proof of the fix. The probe is spawned through the shared spawn helper under Tokyo, UTC and New York; each child first prints its own offset (540, 0, -300 minutes), so a child that ignored `TZ` fails loudly. The new rule prints the same literal IST hours from all three; the old body (`--base`) must differ from them under each zone for the instants and equal them for the no-zone rows. |
| `test/contracts/training_hour_as1c1_characterisation_test.dart` | 4 | In an IST process (asserted first) the rules equal reference copies of the three old bodies: 100 instants in 6 stored forms; 300 generated row lists at limits -1, 0, 1, 3, 10, 11; 3,610 hour lists; all 4,608 decision cells, a streak of -1 and no usual hour, with counters proving cells on both sides of the 18 floor, the 23 ceiling and the exact edge. It cannot prove the fix (old and new agree in IST by construction) and says so. |
| `test/features/train/training_hour_test.dart` | 13 | Literal cases for every rule; rows put into a real workout box in every stored form and read through the repository and the notifier; one write through the real `markCompleted`; a usual hour of 17 and of 21 moving the hour the warning is due from; the notifier on the test clock at IST 12:00 (not due) and IST 22:00 (due), which a `DateTime.now()` reader and a `nowWall()` reader each fail. |
| `test/widgets/streak_warning_banner_clock_test.dart` | 6 | The banner alone on the test clock: `1H LEFT` at IST 22:00, `11H LEFT` at IST 12:00, `23H LEFT` at 00:30 IST (a UTC reader shows 4), `0H LEFT` at 23:59; a passed `hoursLeft` wins; the freeze half of the line is unchanged. Green under IST, UTC and New York. |
| `test/contracts/athlete_state_registry_test.dart` | +7 | The repository method is exactly the one call; the notifier class and the banner contain the rule calls and `istHourNow()`, none of the banned clocks (`istNow(` among them), and no `.hour` read at all; no `.toLocal().hour` in the four files; the rule file imports the IST helpers only; liveness cases for every scan; the registry rows. |

Existing tests re-run green: `streak_warning_eligibility_logged_test.dart`, `signed_out_provider_rebuild_behavioral_test.dart`,
`markcompleted_wlog_counted_test.dart`.

### Mutation proof (rule 21)

60 mutants, one at a time in a scratch worktree (never the author's), each edit required to match exactly once, all five test files in every run
(and, after the build correction above, the OI-494 contract as a sixth), under `TZ=Asia/Kolkata`. A compile failure counts as no proof (there was
none). **60 red.** M01 to M55 ran on the first build; M42 to M55 were run again, with M56 to M60 added, on the corrected build. The first run had one
survivor, and the survivor was a missing test:

- **M46, the notifier passing `usualHour: null` to the rule, survived.** The notifier cases stored sessions at 19:00, and the rule's default for "no
  usual hour" is 19, so the decision was the same with and without the usual hour. Added the case "the usual hour moves the hour the warning is due
  from" (usual hour 17: due at 20:00 and not at 19:59; usual hour 21: not due at 22:30, due at 23:00); M46 is red on it.

What the run shows about which test holds what:

| Mutants | The edit | Red in |
|---|---|---|
| M01, M03, M04 | the IST shift removed, applied twice, +5:00 for +5:30 | T1, T2 and the zone probe |
| M02 | the IST shift applied to a no-zone row | the zone probe ONLY (in an IST process the shift of a local value gives the same hour) |
| M05 | `toLocal().hour` restored in the rule | the zone probe and the T3 text ban; green in T1 and T2, by construction |
| M06 | the device zone by a spelling no text ban can see (`add(DateTime(...).timeZoneOffset)`) | the zone probe ONLY |
| M07, M08 | an empty or unparseable value read as hour 0 | T1, T2 (M08 also the probe) |
| M09 to M12 | the repository method re-written inline, a narrowed read, the limit dropped, oldest first | T3 (i); M11 and M12 also T2 on the real box |
| M13 to M16 | the limit checked before the add, an unreadable row counted, the order reversed, `>` for `>=` | T1 (b), T2 |
| M17 to M26 | each constant of the usual hour by one, the 3-value edge, the median's index, rounding, upper value, sort in place, no sort | T1 (c), T2 |
| M27 to M39 | the default 19, the lead 3, the floor 18 and the ceiling 23 each by one, the clamp dropped, `>` for `>=`, each guard dropped | T1 (d), T2 (M37, a streak guard of `<= 0`, in T1 only: the streak of -1) |
| M40, M41 | hours left `24 - hour`, no clamp | T1, T2, the banner test |
| M42 to M46, M50 | the notifier's limit 5, no limit argument, a re-inlined median, the published default dropped, the usual hour not passed, the decision not published | T2 on the real box and T3 (ii) (M43, the default limit, is T3 only: the default is also 10) |
| M47 to M49 | the notifier's hour from `DateTime.now()`, from `nowWall()`, from a helper outside the class | T2 on the test clock and T3 (ii) |
| M51 to M54 | the banner's hour from `DateTime.now()`, from a device-clock helper of its own (`TimeOfDay.now()`), the rule re-inlined as `24 - hour`, a passed `hoursLeft` ignored | the banner test and T3 (iii) |
| M56 to M59 | `istHourNow` as the wall hour with no IST shift, on the real clock in place of the app clock, shifted twice, as the UTC hour | T2 on the test clock, the banner test, T3 (the rule file's pinned line) |
| M60 | the notifier's hour from `istNow().hour` (the first build's form) | T3 (ii) and the OI-494 contract; green in T2, since the hour is the same |
| M55 | a Flutter import in the rule file | the zone probe (a plain `dart` process cannot load it) and T3 |

M02, M05 and M06 are why the zone probe exists: they are red nowhere else that runs behaviour. Driver and log: the session scratch files
`mutate_as1c1.py` and `mutants.log` (the PR's first comment carries the log).

## Not done here, with its owner

- **A row stored with no zone** gives the device's wall-clock hour of the day it was written (kept on purpose, above). OI-397, dated note.
- **The rest of the device-time inventory** (streak anchor, plan status, generator keys and the others). OI-397.
- **Home's greeting** reads the device clock by decision: it greets the user where they are. Recorded in `docs/architecture/athlete-state.md`.
- **The banner's border** trips Flutter's debug paint assertion (a 2 px radius with a two-colour border; older than this fix, harmless in release).
  Found by the banner test, which allows that one report and no other. OI-720.
- **The weekday and session-length facts, the session-changes store and its sync**: OI-719, OI-717, OI-718 (split out of OI-704, CLAUDE.md §4.12.1).
- **Code review (independent seat, on `ci-green`, 35 mutants of its own, no survivor in behaviour): verdict needs-changes: one false doc sentence (P1), three
  board and doc inconsistencies (P2), six notes (P3); no code fault.** Folded in the third commit: the registry said `getWorkoutLogs()` sorts by `date`; it sorts by the `completed_at` TEXT, so "the newest
  10" is by that text across stored forms (now stated, with the plain median's behaviour around midnight, a no-zone time inside a daylight-saving gap,
  and the debug time-travel clock). OI-720's line and symptom corrected; the design's pattern row brought in line with OI-719; OI-708 re-pointed from
  the closed OI-704 to OI-719; the signed-out branch of the notifier uses `kStreakWarningDefaultHour` in place of a second literal 19. Noted, kept:
  `StreakWarningEligibility.medianWorkoutHour` has no reader in `lib/` (tests read it; it was so before).
- **Second review, of the fold alone: accepted.** Its notes are folded too: OI-708's blocker said the reminder reads the learned weekdays (it reads
  none: order only); OI-720 said this fix changed one line of the banner (it also deleted `shouldShow`); the sort-order sentence now names the
  fraction-digit case. T1 is red by design outside an IST process (its first assertion says so; CI and the documented test command pin IST).
- **Device check**: not run; the change is invisible on an IST device, and a device in another zone is the probe's job.
