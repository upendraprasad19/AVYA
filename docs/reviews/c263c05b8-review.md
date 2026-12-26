---
reviewed_at: 2026-12-27T01:50:00+05:30
staged_against: c263c05b8e7c75030064c0cfe4f02e20c075fde8
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, unawaited_no_error_sink, guard_without_its_mirror, blast_radius_mismatch, test_green_for_the_wrong_reason, moved_prose_and_cites]
findings_count: 7
verdict: accepted
verdict_note: accepted by the author under the founder's delegation of 2026-12-16; all seven findings answered
---

# Code Review — BASE 678f046ac..HEAD c263c05b8 (one-weight-two-stores, OI-713)

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** lib/core/services/imported_weigh_in.dart:93-95 (the `held` early return) with :98-107 (row put, then profile patch in its own try/catch)
- **claim:** The row is stored first and the profile patch second. When the patch throws (Hive refused, `debugFailNextPatchWith`) or returns `wrote == false` for a cause other than "a later weigh-in exists", the row stays and the profile keeps the old weight. At the next start the same reading hits `held != null && !(source == health_connect && weight_kg != kg)` and returns before the profile write, for every later start. The profile never takes the weight, and the two stores differ for good (the exact fault OI-713 is about). The plan says "the weigh-in stands", the record says a throw "stands", and athlete-state.md lists "Hive refused one of the two (reported)" as a known difference, but nothing ever repairs it; the old `fetch` path had no profile write, so this is new.
- **verification:** Probe test (own tree, deleted again): profile 80.0, `ProfileWriteService.instance.debugFailNextPatchWith = StateError('disk')`, `take((kg: 79.0, measuredAt: yesterday))`, then `take` of the same reading again. Printed `profile weight after the 2nd take: 80.0`, expected 79.0 (red).
- **suggested-fix:** In `_store`, when `held` is the import's own row with the same kg, do not return before the profile step: run `writeWeighInToProfile` (still with `onlyWhile`) when the profile's `current_weight_kg != kg` and the row is the newest; or put the profile patch before the row put and keep the row only after it. Add the probe as a test.
- **status:** fixed another way: the row is taken back when the profile cannot be written (an earlier reading of the day is put back, a weigh-in typed meanwhile stays), so the next start tries both again. The suggested fix would let an old reading of the import overwrite a newer weight of the profile at every start, when that weight came from data without a weigh-in. The probe is a test.

## Finding 2 — P3 — test_green_for_the_wrong_reason
- **file:line:** lib/features/profile/services/imported_weigh_in_shown.dart:21 ; test/profile/imported_weigh_in_shown_test.dart
- **claim:** `refresh` is non-null for EVERY import that is the newest and not under the kill switch (`weigh_in_profile_write.dart:41` sets `refresh = r` even when `r.targetsMoved` is false: an in-band weigh-in gives `WeighInRefresh()` or a basis-only patch). The guard `!refresh.targetsMoved` is therefore the only thing that keeps "New weight from your health app. Targets updated: 2,000 kcal ... (was 2,000 kcal ...)" off the screen after every ordinary scale reading. No test has a non-null refresh with `targetsMoved: false`.
- **verification:** Break 2 (own tree): `if (refresh == null || !refresh.targetsMoved || context == null) return;` -> `if (refresh == null || context == null) return;`. `test/profile/imported_weigh_in_shown_test.dart` stays green (1 test, passed).
- **suggested-fix:** add a case `showImportedWeighIn(read.add, const WeighInRefresh(), context: context)` and `WeighInRefresh(patch: {...basis})` expecting no SnackBar.
- **status:** fixed: a refresh whose targets stay is a case of the test; the break is red now.

## Finding 3 — P3 — test_green_for_the_wrong_reason
- **file:line:** lib/features/profile/screens/edit_profile_screen.dart:2224-2225
- **claim:** Edit Profile's two invalidations (`weightHistoryProvider`, `todayWeightLoggedProvider`) are the only thing that makes the Home chart and the "log weight" row follow a changed weight; the record (round 1, finding 6) names them as left without a test. Taking both back reddens nothing.
- **verification:** Break 1: both `container.invalidate(...)` lines deleted; `test/profile/edit_profile_target_impact_test.dart` 11 tests, all passed.
- **suggested-fix:** in the real-screen test read `weightHistoryProvider` before Save and after, or watch both providers with a `ProviderContainer` listener and count rebuilds.
- **status:** fixed: the real-screen test reads both providers before and after the Save; each invalidation has its own red break.

## Finding 4 — P3 — test_green_for_the_wrong_reason
- **file:line:** lib/core/services/health_sync_service.dart:234 ; test/contracts/imported_weigh_in_behavioral_test.dart (the "wirings (source)" test)
- **claim:** The six-day window is pinned only by the presence of the text `now.subtract(const Duration(days: kWeighInWindowDays - 1))`. The variable `from` can stop being used (the old 7+ day read, or any longer one) and the pin stays green; the older reading then moves the targets alone, which round 2 finding 3 was about.
- **verification:** Break 3: `startTime: from,` (the weight call, with `types: [HealthDataType.WEIGHT],` above it) -> `startTime: now.subtract(const Duration(days: 30)),`. `imported_weigh_in_behavioral_test.dart` 18 passed, `health_sync_service_dedup_test.dart` 6 passed.
- **suggested-fix:** make the window a pure function (`weightReadFrom(now)`) and test it, or assert the `startTime: from,` line in the weight call.
- **status:** fixed: `weightReadFrom(now)` with its own test, and the weight call is pinned to it.

## Finding 5 — P3 — guard_without_its_mirror
- **file:line:** lib/features/profile/screens/edit_profile_screen.dart:2214-2227
- **claim:** Order is profile weight (`updateProfile`), then `await recalculateTargets()`, then the weigh-in row. Between the first and the last, an import landing (`_store` on a restore tick) passes `onlyWhile` (no later key yet: today's row is not written), patches the profile with the OLDER measured weight, and Edit Profile then writes today's row. Result: profile = older import weight, newest row = typed weight, targets from either. Same split if `recalculateTargets` or any step before `logWeight` throws: the profile weight is saved, no row exists, the form shows "Failed to save". `logWeight`'s `WriteResult` is dropped (record 4a, kept on purpose).
- **verification:** read of `patchProfileWith` (profile_write_service.dart:126-158) and `_store`:98-107; not run (window is tens of ms). The order on BASE was the same for the profile, so only the row is new.
- **suggested-fix:** write the weigh-in row first (as `WeightLogNotifier.logWeight` does), then the profile; or hold `ProfileWriteService` lock across both.
- **status:** fixed as suggested: the weigh-in is written first. The test holds the profile's lock and sees the row while the profile still has the old weight. A Save that fails after it leaves the weigh-in; the form says so and the next Save writes both.

## Finding 6 — P3 — unawaited_no_error_sink
- **file:line:** lib/core/services/imported_weigh_in.dart:39,52-53,60-69
- **claim:** `_waiting` is cleared only by a successful `_storeWaiting`. A sign-out or an account switch leaves the previous account's reading (a body weight) in memory. It is stored when that account's next restore ends, however many days later, and listeners are never removed. The plan names "two accounts one after the other" but has a test only for the switch followed by the new account's restore, not for the stale reading outliving the process's other accounts. Harmless for data (day key, `held`, newest checks) but it is the only holder of user data not cleared at sign-out.
- **verification:** read; Break 4 (`_waiting = null;` before `await _store` removed) leaves all 18 tests green, which shows the clearing is not pinned either (near-equivalent mutant: retries on every tick).
- **suggested-fix:** clear `_waiting` in `_onUserChanged`/sign-out, or when `currentOwnerFullId != waiting.owner`.
- **status:** fixed as suggested: a waiting reading is dropped as soon as somebody else is signed in.

## Finding 7 — P3 — moved_prose_and_cites
- **file:line:** lib/core/services/.claude/rules/health.md (row `weight_logs` from the phone); docs/architecture/athlete-state.md:79 ; docs/sot_registry.yaml (`lib/app.dart` `line_range: 44-93`, and `58-118`)
- **claim:** (a) health.md calls `writeWeighInToProfile` "the one profile writer of a weigh-in"; Edit Profile writes the weight into the profile through `updateProfile` and the weigh-in separately. (b) athlete-state.md lists the cases in which the stores still differ and omits the one of Finding 1 (row stored, profile patch failed, never repaired) and the one of Finding 5. (c) the registry range for `ICanBeFitterApp init / dispose` was moved by +2 and now ends at 93 while initState runs 42-~110 and dispose 112-123 with the new `ImportedWeighIns.onStored` set (line ~100) and clear (line 122) outside it; the `ErrorWidget.builder` cite 58-118 does not contain line 134, where it is. Both cites were already off on BASE (122 vs 56-107), so this is shifted, not corrected.
- **verification:** `grep -n "void initState\|void dispose\|ErrorWidget.builder" lib/app.dart` (42, 112, 134); `git show 678f046ac:lib/app.dart` (40, 101, 122).
- **suggested-fix:** re-cite by hand; reword (a) to "the one writer of a weigh-in's targets"; add the two cases to (b) or fix Finding 1.
- **status:** fixed: the rule row, the list of cases and both cites of `lib/app.dart`.

## Triage

All seven are true, none a false alarm. Finding 1 was fixed another way than suggested; the reason stands there. Eleven new breaks were run on the changed code; the table stands in the diagnosis.

## Seat notes

K1 lib diff line by line: logWeight's moved block is intact (kill switch, bodyfat switch, `health.success` guard, IST `now`, same `refresh` capture after the await, owner check kept, `onlyWhile` added with `?? true`); `weighInSnackbar` text is byte-identical after the split into `_targets`. No lost step found. `_lastSyncWroteData` is no longer set by the weight, read only in a debugPrint (sync_service.dart:1541). Result: clean.
K2 imported_weigh_in.dart: held-row guard and half-way failure -> Finding 1 (probe run, red); stale waiting reading -> Finding 6; day in India uses `istDateStr(measuredAt)` (UTC converted), a day after today is refused, a clock set behind drops the reading silently until it is read again; "newest" is a key comparison (`weight_<date>` strings sort as dates; no other `weight_` key exists in lib/); a restore that ends twice stores once (`_waiting` cleared before the store). Result: 1 P2, 1 P3.
K3 weigh_in_profile_write.dart: owner and `onlyWhile` are asked under the lock inside `stillOwner`; the builder reads the health box only after they passed, so no other user's rows; an older import cannot take a newer typed weight (the typed row replaces the key, `identical` fails). Seven-day mean: import and app share `smoothedWeightKg` over rows that already include the new one; Edit Profile does not use it (targets recalculated from the typed weight, as before) and basis is reset by `recomputeDerivedTargets`. Break 7 (kill switch dropped) and Break 8 (mean replaced by the raw weight) stay green in the files I was allowed to run; the logWeight tests that probably pin them were outside my list. Result: no bug; 2 breaks green.
K4 edit_profile_screen.dart: untouched weight not written (`resolveFieldKg` gives the stored kg, kg and lb), changed one logged once through `HealthWriteService.logWeight`, targets from the one `recalculateTargets`, not counted twice; goal/height changes do not touch the logging decision. Order and failure in the middle -> Finding 5; invalidations unpinned -> Finding 3. Result: 1 P3 + 1 P3.
K5 app.dart / imported_weigh_in_shown.dart: callback set in initState, cleared in dispose, the call is inside try/catch so a disposed `ref` is swallowed; `take` refuses with no owner so nothing is read or said signed out (a sign-out inside the awaits could still show the snackbar, narrow); read again: both weight providers + the seven profile surfaces; pushed: row, snapshot (profile push via `patchProfileWith`). The sentence guard -> Finding 2. Result: 1 P3.
K6 plan-review answers: R1 1 (wait for the restore) present and right; R1 2 clock read at store: present; R1 3 never throws: present (`take` catches everything after the owner read); R1 4a/4b/4c present; R1 5 one callback present; R1 7 lock question present; R2 1 tests present (next account, two readings, hand-over, pushes, sentence); R2 3 six days present but pinned weakly (Finding 4); R2 4 same-day replacement present. New hole opened by the answers: the early return on the same reading (Finding 1) and the stale waiting reading (Finding 6). Result: all present in code; 2 new holes.
K7 breaks run on my own tree (each put back, `git status` clean): B1 Edit Profile invalidations removed - green (11); B2 `!refresh.targetsMoved` removed - green (1); B3 weight read window `from` -> 30 days - green (18 + 6); B4 `_waiting = null` removed - green (18); B5 row source `'health_connect'` -> `'health_import'` - green (18, no reader of the string found in lib/ beyond a push default); B6 (probe, not a break) Finding 1 - red as expected; B7 kill switch dropped - green (18); B8 mean replaced by raw - green (18). Runs used: 14 of 20.
K8 documents: false or loose statements are in Finding 7 (health.md "the one profile writer"; athlete-state.md list of differing cases; stale registry cites for lib/app.dart). The diagnosis break tables (20 + 9, "26 green") were not re-run by me. Plan, record, closed_issues OI-713 entry, athlete-state table row and the other changed rows read without other false statements; `verdict: in_review` in the record is the expected state before the B-pass.

## Not done
- No run of test/contracts/weigh_in_target_refresh_behavioral_test.dart, the legacy-goal and other tests outside my list: Breaks 7 and 8 are therefore "green in the allowed files" only.
- The diagnosis break tables were not re-run (only 8 breaks of my own).
- Finding 5 (Edit Profile ordering race) was read, not reproduced.
- No device or real Health Connect run; `HealthDataPoint.dateTo` semantics and the Hive `identical(box.get(key), row)` assumption were read from the tests, not from the plugin.
- The registry gates (`check_sot_registry_parity.dart` and friends) and the doc validators were not run.
- Every `docs/sot_registry.yaml` row outside the hunks around weight_logs / lib/app.dart / home_provider was checked only by sampling.

## Tuning entry
- **2026-12-27** - blast-radius account - 7 findings; 0 false_alarm; tuning: none (the "profile patch is a second step after the row" shape belongs under guard_without_its_mirror: ask what the NEXT start does when the second step failed once).
