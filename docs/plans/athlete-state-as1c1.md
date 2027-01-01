# Athlete state AS1c1: the training hour in IST, and one streak-warning rule

Landing AS1c1 of `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` (§5 AS1c, the sentence "The usual training hour in IST with Home's reader moved to it (a fix: diagnose doc, regression test; OI-397's inventory gains this site)"; G9). Board: OI-704. Plan v4, 2026-12-20, base `3fd846e03`. v1 and v2 were each reviewed by two context-blind seats and v3 (cut down to the fix) by one, all `needs-changes` with no P0 (Review log).

## Scope

**This landing is the fix and nothing else** (CLAUDE.md §4.3: a separable defect; §4.12.1: two rounds kept finding material issues, the shared one of round 2 in the pattern fact, so the unit is split and the smallest piece ships first).

- **AS1c1 (this plan, OI-704):** the training hour read in IST, the usual hour as one function, the streak warning as one rule on the IST clock.
- **The training pattern (usual weekdays, usual session length): OI-719,** the next landing, a `feat` with its own plan. It was D4 and D5 of v2; the rules as reviewed and the review points it still owes are recorded on OI-719 by this landing.
- **The session-changes store (OI-717) and its sync (OI-718):** the design's remaining AS1c scope, not started. Owners of the design's three "plan must" items: item 1 (OQ-AS1, whether the store syncs) is the founder's answer, asked when the store's plan is written; items 2 and 3 are the store's; the restore half of item 3 is the sync's. Whether the store and its sync land as one landing or two follows from that answer and is not decided here; the two board entries are retitled without landing numbers.

In: `lib/features/train/services/training_hour.dart` (new, pure), `lib/features/train/repositories/workout_repository.dart` (one method body), `lib/features/home/providers/home_provider.dart` (the streak-warning notifier and its doc comments), `lib/shared/widgets/streak_warning_banner.dart`, tests, docs. One unit, executed inline (§4.12.7).

Out: the other OI-397 sites, the two greeting lines `home_provider.dart:127,155` among them (a greeting follows the phone's own clock on purpose).

## Facts (read 2026-12-20 at `3fd846e03`; confirmed by the review seats)

- **F1 (writers of a `wlog_` row's `completed_at`).** (a) `WorkoutWriteService.markCompleted` (`lib/core/services/workout_write_service.dart:656`): a UTC instant ending in `Z` since the 2026-07-02 fix F19 (before it, the device's wall clock with no zone); one row per day key. (b) `_restoreWorkoutLogs` (`lib/core/services/sync/sync_workout.dart:1023,1049`): the cloud's `logged_at` text (an instant with an offset), possibly `''`. (c) `_restoreScheduleCompletions` (`:1460-1465`): the cloud value, possibly null. (d) `wlog_type_backfill_migrator.dart:81`: a no-zone ISO built from `completed_at_ms` in the device zone of the time. (e) `saveWorkoutLog` (`workout_repository.dart:873`): no-zone ISO, no caller. The stored forms are: text with `Z` or an offset, text with no zone, `''`, null. No writer stores a number there.
- **F2 (reader, the defect).** `WorkoutRepository.getRecentWorkoutCompletionHours({int limit = 10})` (`workout_repository.dart:889-902`) walks `getWorkoutLogs()` (`:903`: every `type == 'workout_log'` row, a `List<Map<String, dynamic>>` sorted by the `completed_at` STRING, descending; a row needs no valid `date`). Per row: `log['completed_at'] as String?` (a non-String value would throw); null or `''` is skipped; unparseable is skipped; else it ADDS `completedAt.toLocal().hour` (`:897`) and THEN stops when the count has reached `limit` (so a `limit` under 1 still returns one hour). For an INSTANT (text with `Z` or an offset) the hour is the DEVICE zone's (design G9; OI-397's inventory lists the site). For text with no zone `toLocal()` does nothing (the parsed value is already local), so the hour is the one written, in every zone, today (a seat ran the body under four zones). A date-only string parses and gives hour 0.
- **F3 (its one reader).** `StreakWarningEligibilityNotifier.build` (`lib/features/home/providers/home_provider.dart:400-482`; the class ends before `streakWarningEligibilityProvider` at `:484`): it calls the method with `limit: 10` (`:433`); under 3 hours it uses 19; else the median (a sorted COPY; odd count: index `len ~/ 2`; even: `((a + b) / 2).round()`, so 18.5 gives 19). Its private `_evaluate` (`:465-481`) is, in the file's own words, an "inline copy" of `StreakWarningBanner.shouldShow` (`lib/shared/widgets/streak_warning_banner.dart:31`): both read `DateTime.now().hour` and show the warning from `(median + 3).clamp(18, 23)` on. `shouldShow` has NO caller in `lib/`, `test/` or `integration_test/`. The banner's `build` reads `final clock = DateTime.now()` and shows `hoursLeft ?? (23 - clock.hour).clamp(0, 23)` as `"<n>H LEFT · …"` (`:55-59`); Home passes no `hoursLeft` (`home_screen.dart:635`). `medianWorkoutHour` is read by the notifier, the result type and `signed_out_provider_rebuild_behavioral_test.dart:756` only. `home_provider.dart` already imports `ist_date.dart`; the banner does not.
- **F4.** `lib/core/utils/ist_date.dart` imports nothing. `istDateOf(t)` = `t.toUtc() + 5:30` (read its components); `istNow()` = `_wallNow().toUtc() + 5:30`, following the test clock; `nowWall()` the seam-aware instant; `setTestClockTo(DateTime.utc(...))` makes `nowWall()` return that UTC-flagged value, whose `.hour` is the UTC hour. `DateTime.tryParse` gives `isUtc == true` for `Z` and every offset form, `false` for no zone, the space-separated form and a date-only string, null for `'x'` and `'19:10'` (run by a seat). On an IST device `istNow().hour == DateTime.now().hour` at every instant (a fixed +5:30 offset, no daylight saving, midnight included).
- **F5 (history, §4.1.5).** The class "a device-local hour or date where IST is meant" recurs: diagnose `157d0c` (device-local date keys in many readers, this provider's date math among them), `26b360` (counter resets on UTC or device dates), three local stamps into `_at` fields (OI-652). A recurrence: the diagnose doc takes the FULL template and cites them.
- **F6 (tier).** The full path list, the skill files of F7 included, measures `feature`. Tier M. No plan-review record is required below `account`; the plan still took two review rounds and takes a confirming one.
- **F7 (tests and docs today).** `streak_warning_eligibility_logged_test.dart` and `signed_out_provider_rebuild_behavioral_test.dart` read the provider; neither pins a zone or breaks. The rule's two copies, or "local" time for this warning, are cited by: `lib/features/home/CLAUDE.md` (lines 66, 87, 98), `docs/architecture/functionality-flow.md:106` (HOME-09), `.claude/skills/psychology-pass-fitness/SKILL.md:103`, `.claude/skills/psychology-pass-fitness/references/surface-taxonomy.md:68,70`, `docs/reference/directory-structure.md:88`, and the comments at `home_provider.dart:378-379` ("a 15:00 floor": already false), `:445`, `:462`, `:477`. Two of them cite `test/contracts/streak_warning_banner_threshold_test.dart`, which does not exist.
- **F8 (machine).** `dart` on this machine honours `TZ` (a seat ran it: offsets 9:00 for Asia/Tokyo, 0:00 for UTC, -5:00 for America/New_York); a cold `dart run` takes about 0.3 s. A Windows Dart runtime ignores an IANA `TZ` (the repository's diagnose `d0b7e4`). CI runs on Linux with `TZ` pinned to IST.

## Design

All six functions and their constants live in `lib/features/train/services/training_hour.dart`, which imports `package:icanbefitter/core/utils/ist_date.dart` and nothing else (so a plain `dart` process can load it).

### D1. The hour of one completion: `istHourOfCompletion`

```dart
/// The IST hour (0-23) of a stored `completed_at`, or null when it is not a
/// readable time. An instant (text with `Z` or an offset) is shifted to IST.
/// Text with NO zone is read as written, on every device.
int? istHourOfCompletion(Object? completedAt)
```

- Not a `String` (null, a number), `''`, or unparseable: null.
- `isUtc` after `DateTime.tryParse` (F4): `istDateOf(parsed).hour`.
- No zone: `parsed.hour`, with no conversion. A date-only string gives 0, as today.
- In an IST process the answer equals today's parse-then-`toLocal().hour` for every stored form of F1 (T1).
- **What changes and what does not.** Only the hour of an instant changes, and only outside IST. A no-zone value is read as written today as well (F2), so for it the rule is today's behaviour, kept: it is the wall clock of the device that wrote it. Whether every no-zone row was written in IST is not measured (the rows are on devices); every account is a testing account in India (CLAUDE.md §1).
- **A limit, recorded on OI-397 as a dated note in its body (to be looked at again at store launch; its "Blocked on" field is left as it is):** a no-zone row PUSHED before 2026-07-02 was stored by the cloud as if it were UTC, so a restore brings it back as an instant 5:30 late. That is F19's residue in stored cloud data; no rule on the device can tell it from a true instant.

### D2. The newest hours and the usual hour

```dart
const int kUsualHourSessions = 10;      // the newest hours read
const int kUsualHourMinSessions = 3;    // under this there is no usual hour

/// The IST hours of the rows of [logsNewestFirst] that have a readable
/// `completed_at`, in the given order: each is added, and the walk stops once
/// [limit] hours are held (so a limit under 1 still gives one hour, as the
/// method it replaces did). A row with no readable hour is passed over.
List<int> recentCompletionHours(Iterable<Map<dynamic, dynamic>> logsNewestFirst,
    {int limit = kUsualHourSessions})

/// The median of [hours] (a sorted copy; odd count: the middle value; even:
/// the mean of the two middle values as a double, then `.round()`, so 18.5 is
/// 19), or null under 3 values. [hours] itself is not changed.
int? usualTrainingHour(List<int> hours)
```

- `getRecentWorkoutCompletionHours` keeps its signature and becomes exactly `return recentCompletionHours(getWorkoutLogs(), limit: limit);`. For every row list the stored forms of F1 can make, and every `limit`, the list equals today's in an IST process (T1). One difference, for an input no writer produces: a `completed_at` that is not text made today's code throw; it is now passed over.
- **The usual training hour of the app is `usualTrainingHour(repo.getRecentWorkoutCompletionHours(limit: kUsualHourSessions))`:** one function over one population. Home reads it now; the Captain's Log screen (AS2) reads the same call.
- A limit, written into the registry: "newest" is the order of `getWorkoutLogs`, a sort of the stored TEXT. Across mixed forms (a `Z` value against a no-zone or `+05:30` value of nearly the same moment) text order is not always time order. This landing keeps that order (changing it would change which 10 are read on an IST device).

### D3. The streak warning: one rule, on the IST clock

```dart
const int kStreakWarningDefaultHour = 19;
const int kStreakWarningLeadHours = 3;
const int kStreakWarningEarliestHour = 18;
const int kStreakWarningLatestHour = 23;

/// From which hour the "train now" warning shows: 3 hours after the usual
/// training hour (19 when there is none), never before 18, never after 23.
int streakWarningFromHour(int? usualHour)

bool streakWarningDue({
  required int streakDays,
  required bool isWorkoutDayToday,
  required bool isTodayCompleted,
  required int? usualHour,
  required int currentHour,
})

/// The whole hours left in the day shown on the warning: 23 minus the hour,
/// within 0 to 23 (`(23 - currentHour).clamp(0, 23).toInt()`).
int streakWarningHoursLeft(int currentHour)
```

- `streakWarningFromHour` is `((usualHour ?? 19) + 3).clamp(18, 23).toInt()` (`clamp` on an `int` is typed `num`). `streakWarningDue` is false for `streakDays == 0`, for a non-workout day, for a completed day; else `currentHour >= streakWarningFromHour(usualHour)`.
- The notifier: `final usual = usualTrainingHour(WorkoutRepository.instance.getRecentWorkoutCompletionHours(limit: kUsualHourSessions));` then `streakWarningDue(..., usualHour: usual, currentHour: istNow().hour)`. Its result field `medianWorkoutHour` keeps its name and meaning (`usual ?? kStreakWarningDefaultHour`). The inline median and the private `_evaluate` are deleted. Nothing else the notifier reads changes (today's schedule row, the streak).
- The banner: `StreakWarningBanner.shouldShow` is deleted (no caller, F3). `build` shows `hoursLeft ?? streakWarningHoursLeft(istNow().hour)`; the widget reads no other clock.
- Both clocks move to IST together: the usual hour and the current hour are compared, so moving one alone would make the warning wrong on a non-IST device in a new way. On an IST device nothing changes (F4). One intended difference, pinned by T2: `istNow()` follows the dev time-travel clock and `DateTime.now()` did not, so a time-travelled debug build now shows the warning for the travelled hour.
- No third place decides this warning: there is no push, cron or coach copy of it (round 1, seat B).

### No flag

In an IST process every changed line gives today's answer (T1), and every account is in IST. Design §5 AS1c: "Flag: none for ... the IST fix (identical on an IST device)". Not a §4.6 area.

### Rule 25

No coach tool, prompt or server function states a learned usual training hour. Nearby statements that are something else, left alone: the coach snapshot's `preferred_workout_time` (the time the user STATED, `ai_snapshot_builder.dart:743`); `i-see-you-callout/index.ts:285-310`, which names the IST hour of ONE logged session from the cloud instant. `docs/architecture/coach-one-rule.md` gains no row.

## Tests (written first)

| | File | What it pins |
|---|---|---|
| T1 | `test/contracts/training_hour_as1c1_characterisation_test.dart` (new; it imports the new rule file, so it cannot run on the base tree: it is written and green once that file exists and BEFORE the three call sites are edited, against reference copies of today's three bodies, the repository walk, the notifier's median and `_evaluate`, which the code review compares with `git show 3fd846e03:`) | First statement: the process zone is IST (`DateTime(2026, 12, 1, 12).timeZoneOffset` is 5:30, the form `server_completion_parity_test.dart:48` uses), failing with "run with TZ=Asia/Kolkata"; the comparison with the base means nothing elsewhere. (a) Stored forms of F1 only (`Z`, `+00:00`, `+05:30`, no zone, space-separated, date-only, `''`, null, `'x'`): every UTC hour 0 to 23 at minutes :00, :29, :30 and :59 (so a +5:00 shift is caught), the last day of a year, each in every zoned form: `istHourOfCompletion` equals the base (null where the base skips). (b) Generated row lists (300 seeds: mixed forms, rows with no `date`, 0 to 25 rows) with limits -1, 0, 1, 3, 10, 11: `recentCompletionHours` equals the base walk. (c) Every hour list of length 0 to 11 from a generated set (unsorted, with repeats) plus hand cases (even counts with a .5 mean, all equal): `usualTrainingHour(h) ?? 19` equals the base median code, and the input list is unchanged afterwards. (d) Every (median 0 to 23, current hour 0 to 23, the two booleans, streak 0 and 5): `streakWarningDue` equals the base `_evaluate` body: 24 x 24 x 4 x 2 = 4,608 cells (plus a streak of -1, which both treat as a streak), counted, with counters proving cells on both sides of the 18 floor, the 23 ceiling and `median + 3 == current`. |
| T2 | `test/features/train/training_hour_test.dart` (new; a Hive session, no widget) and `test/widgets/streak_warning_banner_clock_test.dart` (new; a widget pump, no Hive: the two are separate files because a file that mocks `path_provider` makes GoogleFonts fail loudly, CLAUDE.md §4.9) | Literal cases for every rule: each stored form and a number (null); `recentCompletionHours` (order kept, an unreadable row not using the limit, limit 0 gives one); the median (lengths 0, 2, 3, 4 with a .5 mean, 10); `streakWarningFromHour` for null, 6, 15, 19, 20, 23 (22, 18, 18, 22, 23, 23); `streakWarningHoursLeft` for 0, 22, 23. **On a real Hive box** (the project's test helper): `markCompleted` stamps the real clock and has no seam, so the rows are PUT into the workout box in the exact stored forms of F1 (`Z`, an offset, no zone, `''`), with chosen instants: `getRecentWorkoutCompletionHours()` returns the LITERAL IST hours, newest first; with 11 rows in ONE stored form (so text order is time order) whose oldest is an outlier, the notifier's `medianWorkoutHour` is the median of the newest 10 (the outlier does not move it); with 2 rows it is 19. One case goes through the real `markCompleted` (under the write-service test setup `wwsTestSetup`, which stubs the sync it fires): the hour that comes back is the IST hour of the real clock read just before and just after the call (either, if the hour turned between them). **The provider on the test clock** (`tearDown(resetTestClock)` in both files that set the clock): three stored rows at IST 19 (so the warning is due from 22); with the clock at `DateTime.utc(.., 6, 30)` (IST 12:00, UTC hour 6) `shouldShow` is false, at `DateTime.utc(.., 16, 30)` (IST 22:00, UTC hour 16) it is true. A reader of `DateTime.now().hour` cannot pass both (the real hour is one number); a reader of `nowWall().hour` sees 6 and 16 and fails the second (F4). **The banner file** pumps `StreakWarningBanner` alone on the test clock: at `DateTime.utc(.., 16, 30)` it shows `1H LEFT`, at `DateTime.utc(.., 6, 30)` `11H LEFT` (a `DateTime.now()` reader cannot show both; a `nowWall()` reader shows 7 and 17). These test-clock cases and T3's text bans are the whole proof of the two clock readers: neither is run in a non-IST process. |
| T2z | `test/contracts/training_hour_zone_probe_test.dart` (new) with `test/fixtures/training_hour_zone_probe.dart` | **The proof that the stored hour no longer follows the device zone**, which no test in an IST process can give (there the old and the new code agree by construction). The test spawns `dartBin()` with `run test/fixtures/training_hour_zone_probe.dart` through the shared helper's `runSpawnAsync` (the zone passed in `extraEnv`: `TZ` is not a control variable and needs no manifest entry), each call under `.timeout(60 s)`, three times, with `TZ=Asia/Tokyo`, `TZ=UTC` and `TZ=America/New_York`. The probe first prints its own `DateTime(2026, 12, 1, 12).timeZoneOffset`, which the test requires to be 9:00, 0:00 and -5:00, so a child that ignored `TZ` fails loudly instead of passing; then it prints `recentCompletionHours` and `istHourOfCompletion` for a fixed row list (instants either side of IST midnight, no-zone rows, an unreadable row). The test expects the SAME literal IST hours from all three. The probe file also holds the base walk (`toLocal().hour`) behind an argument `--base`: the test runs that too and requires it to DIFFER from the IST hours under Tokyo and New York, which proves the probe can see the defect; under all three, the no-zone rows of the `--base` run equal the new rule's (F2: that part never followed the zone). The probe resolves `package:` imports from the package config `flutter test` has already written. Skipped on Windows with the reason of F8 (never on Linux or macOS). File-level `@Timeout`, `library;`, declared wherever `spawn_sites_guard_test.dart` and `spawn_env_manifest_test.dart` require (both run in the gate loop). |
| T3 | `test/contracts/athlete_state_registry_test.dart` (extended; scans on `codeOnly` text, each with liveness cases) | The registry rows name each function, the file and the tests. (i) The body of `getRecentWorkoutCompletionHours`, white space collapsed, is exactly `return recentCompletionHours(getWorkoutLogs(), limit: limit);`. (ii) The slice of `class StreakWarningEligibilityNotifier` (to the next top-level declaration) contains `usualTrainingHour(`, `kUsualHourSessions`, `streakWarningDue(` and `istNow().hour`, and none of `DateTime.now(`, `nowWall(`, `.toLocal(`, `.sort(`, `TimeOfDay`, `fromMillisecondsSinceEpoch`, `_evaluate`; every `.hour` in it is `istNow().hour`. (iii) `streak_warning_banner.dart` contains `streakWarningHoursLeft(` and none of `DateTime.now(`, `nowWall(`, `shouldShow`; every `.hour` in it is `istNow().hour`. Liveness cases include `final clock = DateTime.now(); clock.hour` (v1's literal scan passed on the unfixed banner). (iv) `.toLocal().hour` occurs nowhere in the four product files. The two greeting lines of `home_provider.dart` are outside slice (ii) by construction. A limit, stated: a helper OUTSIDE the slice that the notifier called for its hour would pass (ii); T2's test-clock cases are what catch it. |

Mutation proof (rule 21), one mutant at a time in a scratch worktree, all four test files in the run: the IST shift removed, applied to a no-zone row, applied twice, +5:00 for +5:30 (T1 and T2); `toLocal().hour` restored inside `recentCompletionHours` (green in every IST-process test by construction: red ONLY in T2z, which is why T2z exists); the repository method re-written inline or given `getWorkoutLogs(from: ...)` (T3 i); the limit checked before the add; an unreadable row counted against the limit; the order reversed; each constant by one; `<` and `<=` at the 3-value edge; the median's middle index, its rounding, sorting the input in place; the clamp's two ends and the lead; the notifier's `limit: 5`, a re-inlined median, `?? 19` dropped; the notifier's and the banner's current hour as `DateTime.now().hour` and as `nowWall().hour` (T2 on the test clock; T3 slices second); the banner's `24 - hour` and no clamp. Every survivor is a missing test.

What no test here covers, stated: the Hive repository is never run in a non-IST process (its method is the pinned one-line call of a function that is).

## Registry, docs

- `docs/architecture/athlete-state.md`: Rules rows "Training hour (IST)" (`istHourOfCompletion`, `recentCompletionHours`; reader `getRecentWorkoutCompletionHours`) and "Usual training hour and the streak warning" (`usualTrainingHour`, `streakWarningFromHour`, `streakWarningDue`, `streakWarningHoursLeft`; readers `StreakWarningEligibilityNotifier`, `StreakWarningBanner`); a Learned-facts row "Usual training hour" (3 of the newest 10 sessions, since AS1c1); a short section with D1's kept no-zone behaviour, its limit, and D2's order limit.
- Design doc: the §3 training-pattern row (line 112) split in two (the usual hour: its own function over the newest 10 logs, bar 3, AS1c1; weekdays and session length: OI-719); §5 AS1c gains the split and the owner of each "plan must" item; the other place the design names the pattern's sources (line 209) is brought in line.
- `docs/sot_registry.yaml`: concept `hive_field_name_wlog` (line 3034), the `getRecentWorkoutCompletionHours` reader entry: the IST semantic and the test paths. The diagnose doc's concept is that one.
- Every place of F7: `lib/features/home/CLAUDE.md` (three lines), `functionality-flow.md` HOME-09 ("IST", one rule, the real test paths), the two psychology-pass skill files, `directory-structure.md:88`, the doc comments of `home_provider.dart`. `lib/features/train/CLAUDE.md`: one sentence on the hour rule's file.
- `docs/naming_conventions.md` §9: usual training hour, streak warning hour.
- Diagnose doc `docs/diagnoses/2026-12-20-training-hour-device-time-<id>.md` (the id grepped as unused first), FULL template (F5), `touched_layers_checked` (client code and the Hive read path fixed; cloud tiers not applicable: nothing stored changes).
- Board: OI-704 rescoped in its text to the training hour and closed by the landing (`closes-oi: OI-704`, archived in the same commit; its in-session half is OI-717's); OI-717 and OI-718 retitled without landing numbers and filled in (scope from the design, tier, the "plan must" items each owns, OQ-AS1); OI-719 filled in IN THIS COMMIT with the pattern rules as reviewed in v2 of this plan, written out in the entry (they exist nowhere else that is tracked), and the points its plan must fold ( the duration rule must be reachable without Flutter or the pattern file must not be loaded by a plain-Dart probe; a coach-logged session on an unplanned day IS in the skip-rate walk; `fromDay` is the earliest session day, not a history start; "a length beats none" for a day named twice; the count of sessions that have a length); the weekday and session-length clause of OI-704's text moves to OI-719 when OI-704 is rescoped; OI-397: the `:897` inventory line marked done, D1's limit added.
- The context-artifact budget is re-recorded if a tracked doc moves a band (§5 row).
- The commit is a `fix(train)` with `closes-diagnose:` and `closes-oi:` trailers.

## Tier, reviews, landing

Tier M, blast radius `feature` (F6). Three review rounds and a confirming pass on v4 are done (Review log). Then tests first (T1 green against the reference copies once the rule file exists and before the call sites change; T2z's `--base` run differing under Tokyo and New York), the build, the mutants, the local gate loop, CI through `land_pr.sh <pr> --ci-only`, an independent code review on `ci-green`, findings folded, `land_pr.sh <pr>`.

## Rollback

`git revert` of the merge. Nothing stored changes shape and nothing is migrated.

## Review log

**Round 1 (2026-12-20, two context-blind seats on v1, both `needs-changes`, no P0; reports kept with the PR).** Confirmed: the writer facts, the median arithmetic, `_evaluate` equal to `shouldShow`, no caller of `shouldShow`, the diagnose ids, every new name free, no third copy of the warning, `fix(train)` with a diagnose doc.

| Finding | Where it stands in v3 |
|---|---|
| R1A-1, R1B-4 (P1) the fact's usual hour was a second population beside Home's | D2: one walk, one median; no second definition anywhere |
| R1B-1 (P1) "no `DateTime.now().hour` in `home_provider.dart`" is false on the fixed tree (two greetings) | T3 (ii): the notifier's slice; Scope names the greetings as out |
| R1B-2 (P1) the banner scan passed on the unfixed banner (`clock.hour`) | T3 (iii), with that form as a liveness case; T2 pumps the banner |
| R1B-3 (P1) no test in an IST process proves the zone fix | T2z (the pure rule under three zones, with a `--base` run that must differ) and T2's test-clock cases for the two clock readers |
| R1A-3 (P2) the grid is 4,608 cells | T1 (d) |
| R1B-10, R1A-8 the base comparison is meaningless outside IST | T1's first statement |
| R1B-9 (P2) "no local rule can tell" was too wide | D1: a decision and a limit, each worded for what it is |
| R1A-4, R1B-11 (P2) more docs cite the two copies; a cited test does not exist | F7; "Registry, docs" |
| R1A-5 (P2) the Rule 25 sentence was too wide | Rule 25 |
| R1B-12 (P2) no landing owned the design's "plan must" items; the store / sync split had no founder call | Scope |
| R1B-13 (P3) `clamp` on an `int` is typed `num` | D3: `.toInt()` |
| R1A-6, R1A-7, R1A-10 (P3) F1 named one restore writer of four; a date-only string; line numbers | F1, D1, F2 |
| R1A-2, R1B-5, R1B-6, R1B-7, R1B-8, R1A-9 (the pattern fact: the false equality, the weekday rule, the hour inside the fact, the minutes rounding) | moved with the pattern fact to OI-719; v2's answers to them are in that entry |

**Round 2 (2026-12-20, two fresh context-blind seats on v2, both `needs-changes`, no P0).** Confirmed: 20 of 22 round-1 findings folded in the body; on an IST device every changed line returns today's value; the D3 arithmetic by hand; `istNow().hour == DateTime.now().hour` on an IST device; the 4,608 count; `dart` honours `TZ` here. The shared P1 was in the pattern fact, so the unit was cut (Scope).

| Finding | Where it stands in v3 |
|---|---|
| R2A-1, R2B-1 (P1) the pattern's duration rule lives in a file that imports Flutter, so the plain-Dart probe could not load the rule file | the rule file holds the hour rules only and imports `ist_date.dart` alone; the point is on OI-719 for the pattern's plan |
| R2B-2, R2A-3 (P1/P2) `limit <= 0`: the base returns one hour; a number or a non-Map cannot be compared with the base | D2: the add-then-stop order stated and kept; the parameter is a list of Maps; T1 (a) uses stored forms only and (b) the limits -1 to 11; the non-text difference stated in D2 and pinned in T2 |
| R2A-2 (P1) D5 said the skip-rate walk never sees a coach-logged session on an unplanned day (it does) | D5 is out of this plan; the correction is on OI-719 |
| R2B-3 (P2) "IST shift removed" is not red only in T2z | the mutation list: only `toLocal().hour` restored is |
| R2B-4 (P2) a UTC-flagged test clock lets T2 kill the `nowWall().hour` reader | T2: clock instants whose UTC and IST hours differ |
| R2B-5, R2B-15 (P2) nothing pinned that Home uses the one function over the one population | T3 (i) exact body, (ii) required and banned text; T2: the 11-session and 2-session cases |
| R2B-6, R2A-5 (P2) the banner's hours-left had only a source scan | D3 `streakWarningHoursLeft`; T2 pumps the banner on the test clock |
| R2A-4 (P2) the probe goes red on Windows | T2z: skipped on Windows only, with the reason |
| R2A-6 (P2) three more doc places and three comments | F7; "Registry, docs" |
| R2A-7 (P2) a T2 equality held by construction | T2: literal hours |
| R2A-8 (P2) the board stubs carried landing numbers the Scope called undecided | Scope; "Registry, docs": retitled |
| R2B-7 (P2) the pattern fact was a feature riding a fix | Scope: its own landing, OI-719 |
| R2B-14 (P2) the grid lacked :29 / :30, limits, unsorted lists, a year end | T1 (a) to (c) |
| R2B-17 (P2) D1's "limit (i)" was a decision with an unmeasured claim | D1: worded as a decision; the claim removed |
| R2B-8, R2B-10, R2B-11, R2B-12 (the pattern's `fromDay`, a day named twice, a length count, the design row's words) | OI-719; the design row's split is in "Registry, docs" |
| R2B-16 (P3) more mutants; R2B-11 `usualTrainingHour` must not sort its input | the mutation list; D2 and T1 (c) |
| P3 cites (`:1049`, `:903`) | F1, F2 |

**Round 3 (2026-12-20, one fresh context-blind seat on v3: `needs-changes`, two P1, no P0).** Confirmed by running both bodies: the new walk equals the base in 78 of 78 cases under Kolkata and is identical under Tokyo, New York and UTC, where the base differs in 66 of 78; D3 has no difference for any usual hour or hour of day; `medianWorkoutHour` and the signed-out test hold; every doc line of F7 says what the plan claims; moving the pattern fact out is honest provided OI-719 is filled.

| Finding | Where it stands in v4 |
|---|---|
| R3-1 (P1) D1 called the no-zone rule a decision and said today's code moves that hour with the device zone; `toLocal()` on a local value does nothing, so today reads it as written in every zone | F2 and D1 reworded: only an instant's hour changes; T2z also requires the no-zone rows of the `--base` run to equal the new rule's |
| R3-2 (P1) `markCompleted` stamps the real clock with no seam, so "sessions at set instants" could not be written | T2: rows are put into the box in the exact stored forms; one real-clock `markCompleted` case |
| R3-3 (P2) one file with a Hive session and a font-rendering pump is the GoogleFonts pitfall | T2 is two files; `tearDown(resetTestClock)` |
| R3-4 (P2) `runSpawn` is synchronous, so a per-spawn limit needs the async form | T2z: `runSpawnAsync(...).timeout`, `dartBin()`, `extraEnv`, the package config |
| R3-5 (P2) the three board entries were blank and the pattern rules lived only in a scratch file | "Registry, docs": OI-719 is written out in this commit; OI-704's pattern clause moves there |
| P3: T1 cannot run on the base tree (the open half of R2A-10); six functions, not five; `.toInt()` on hours left; a streak of -1; `upstream_blocked` is board prose; design line 209; a helper outside the slice; the clock readers are proved by test-clock cases and text bans only | T1's first cell; D (heading); D3; T1 (d); D1; "Registry, docs"; T3; T2's last sentence |

**Confirming pass (2026-12-20, the round-3 seat on v4): `converged`**, no P0 or P1; every round-3 finding folded in the body; T2 writable as described. Folded: R4-1 (P2) the landing paragraph still said "T1 green on the base"; R4-2 (P2) the banner file needs the clock reset too; R4-3 "D1's decision" in the registry bullet; R4-4 the setup of the real-clock case; R4-5 one stored form for the 11-row case; R4-6 where the OI-397 note goes.

**Build correction (2026-12-20, after the PR's first CI run).** D3 and T3 above say the notifier and the banner read `istNow().hour`. That is wrong for this codebase and is NOT what was built: `istNow` is banned in `lib/` outside `ist_date.dart` (OI-494; `test/contracts/ist_now_double_shift_behavioral_test.dart` case D), which neither F4, nor three review rounds, nor my local test selection caught; CI did. Built instead: one function in the rule file, `istHourNow()` = `istDateOf(nowWall()).hour`, called by both readers; T3 requires `istHourNow()` in each reader, bans `istNow(` beside the other clocks, and allows no `.hour` read in either. Same hour on every clock (real, test, time-travel). The text above is left as reviewed; this paragraph and the diagnose doc are the record of the difference, and the code review checks the built form.

