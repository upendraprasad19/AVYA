---
reviewed_at: 2026-12-22T13:58:44+05:30
staged_against: 45e2ae31b6aa0fc8cc65b3be5f7cac2bbb8f4851
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, blast_radius_mismatch, guard_without_its_mirror, function_exception_swallow, unawaited_no_error_sink]
findings_count: 7
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding terminal; the fix is CI-checked before the merge.
---

# Code Review — 45e2ae31b (AS5a-1b, base f30711a24)

0 P0, 0 P1, 0 P2, 7 P3. Nothing unsafe found; OFF is the old behaviour apart from F2.

## Finding 1 — P3 — writer_reader_drift (moved-reads / inserted-lines)
- **file:line:** lib/features/train/CLAUDE.md:78 (`active_workout_weight_prefill` row)
- **claim:** the row still says "`weight: '0kg'` (`train_provider.dart:516`)". The diff inserts 83 lines above it; the line is now `train_provider.dart:599` (base: 516). The sot_registry ranges WERE shifted correctly (I mapped all 64 cites of the 7 touched files through the diff: starts and ends hold the same text as at the base), but this prose cite was missed.
- **verification:** `grep -n "weight: '0kg'" lib/features/train/providers/train_provider.dart` -> 599.
- **suggested-fix:** cite 599 (or drop the number).
- **status:** fixed: the cite names the file only, so a later shift cannot make it false.

## Finding 2 — P3 — blast_radius_mismatch (OFF is not byte-identical)
- **file:line:** lib/features/train/providers/train_provider.dart:116
- **claim:** OFF, lift with no history: the base returned a `const LastPerformanceData(...)` (one canonical instance, `==` by identity, so a recompute notified nobody). Now it returns `LastPerformanceData(learned: ...)`, a new instance each build, and the class has no `==`, so every recompute of that provider (account change, restore tick, invalidate) notifies its watchers. Also one extra `configBox.get` per `_getLastPerformance` (line 153, and line 116) and per `resolve` (progression_resolver.dart:118) when OFF. Harmless (cost only, the getter is guarded), but the commit says "OFF is unchanged".
- **verification:** `git show f30711a24:lib/features/train/providers/train_provider.dart | sed -n 85,100p`; `grep -n "operator ==" lib/features/train/providers/train_provider.dart` -> none.
- **suggested-fix:** none needed; or return `const LastPerformanceData()` when the switch is OFF.
- **status:** fixed: an unlogged lift returns the `const` empty value again, ON or OFF. The one extra guarded `configBox.get` per read stays: it is the switch.

## Finding 3 — P3 — writer_reader_drift (docs, plan)
- **file:line:** docs/plans/athlete-state-as5a1b-learned-try.md:54-56
- **claim:** three false statements in the Tests list: T4 names `test/features/train/learned_try_line_test.dart` (real: `test/features/train/log_exercise/learned_try_line_test.dart`); T5 names `test/contracts/learned_next_load_flag_off_identity_test.dart`, which does not exist (the OFF identity is the tests in `learned_try_behavioral_test.dart` plus 'a value of the old rule is drawn as before'); T6 says the dev panel may spell the switch's key, the pin allows only `plan_engine_flags.dart` (the panel calls the setter).
- **verification:** `ls` of both paths -> No such file; the pin is athlete_state_registry_test.dart:1911-1917.
- **suggested-fix:** correct the three names.
- **status:** fixed: the three plan lines corrected.

## Finding 4 — P3 — blast_radius_mismatch (ship-dark deletion list incomplete)
- **file:line:** docs/ship_dark_pending_review.yaml (enable_learned_next_load, DELETION LIST)
- **claim:** the list omits the pieces that go red or dangle when the switch goes: the `'enable_learned_next_load'` key constant `_learnedNextLoad` (plan_engine_flags.dart:155), the dev-panel import and the new "one file spells the key" pin in athlete_state_registry_test.dart (it expects exactly `plan_engine_flags.dart`, so it fails after the deletion), and `LastPerformanceData.learned` on the empty-history path. The list names the rest correctly.
- **verification:** `grep -rn "enable_learned_next_load" lib test`.
- **suggested-fix:** add those three items.
- **status:** fixed: the key constant, the dev-panel import and the one-file pin are on the list. `learned` on the empty path is gone (finding 2).

## Finding 5 — P3 — guard_without_its_mirror (untested guards)
- **file:line:** train_provider.dart:116 and exercise_last_try_lines.dart:94
- **claim:** two guards no test reaches (my mutants M5, M8, both survived; M10 is an equivalent mutant): `tryWeight > 0` cannot be false (a rule weight is the base >0 or a back-off floored at the base), and `learned: true` on the empty-history return is invisible to the widget (no weight, so no TRY either way) and no test reads `.learned` on that path. Dead guards, not defects; the first is cheap defence, the second is a field that says "which rule built this" and is wrong-by-nothing.
- **verification:** mutants in the seat copy (see Seat notes).
- **suggested-fix:** add one assertion `learned == true` for an unlogged lift, or drop the field there.
- **status:** fixed for the second guard: it is removed with finding 2. `tryWeight > 0` is no new guard: the base has the same check on `suggestedWeight`, and it stays.

## Finding 6 — P3 — blast_radius_mismatch (scripts allowlist, judged as asked)
- **file:line:** scripts/check_hive_map_field_drift.dart:342-345
- **claim:** `rep_range` in `_alwaysOk` is global: line 249 skips the name for EVERY file and EVERY prefix (exlog_, schedule_, wlog_), not for train_provider.dart. A future `['rep_range']` read off an exlog row anywhere would pass the gate. Real exlog rows have no such field, so today it is right, and the comment is true (read off `ExerciseRepository.getByExactName`, a library row; `swap_service.dart:854` also touches the key on a library row). Precedent: `last_workout_date`, `reason` were added the same way. Verdict: acceptable, but the narrower fix is a repository method (`ExerciseRepository.repRangeOf(name)`) so the literal read leaves train_provider.dart and no allowlist entry is needed.
- **verification:** `sed -n 225,252p scripts/check_hive_map_field_drift.dart`.
- **status:** fixed the narrow way: `ExerciseRepository.repRangeByExactName`; the allowlist entry is removed and the gate script equals main's.

## Finding 7 — P3 — writer_reader_drift (the toggle's refresh set)
- **file:line:** lib/features/dev/learned_next_load_toggle.dart:11
- **claim:** the toggle invalidates `lastPerformanceProvider` only. Not refreshed on a flip: a session's `ActiveWorkoutData.lastBeforeSave` (keeps the pre-flip value with its `learned` flag; session-only), the stored plan rows (their `suggested_weight` was frozen at generation, and the new beginner rule reaches them only at the next phase build; this matches the ship-dark text "in the plan's starting weights"), and `previewPlanProvider` (it calls generateV4 -> resolve; I did not verify whether it is auto-disposed). Debug-only door, so a restart clears all three; the ledger's device check should say so.
- **verification:** `grep -rn "lastBeforeSave" lib`; `grep -n "ProgressionResolver.resolve" lib/shared/repositories/plan_engine/plan_generator.dart`.
- **status:** fixed: the toggle also drops `previewPlanProvider` (a plain family, so it is cached), with a test that reddens without it. An open session's kept TRY and stored plan rows are stated in the ledger's device check.

## Founder triage notes
Accepted by the author under the founder's delegation (2026-12-16). Dispositions are on each finding.

## Tuning entry
- **2026-12-22** - blast-radius platform - 7 findings (0 P0, 0 P1, 0 P2, 7 P3); 0 false_alarm; tuning: none (the inserted-lines sub-check found the prose cite that the registry sweep had missed: sweep prose cites too, `grep -rn "train_provider.dart:5"`).

## Seat notes
Result lines (C1-C7, Last), then Not done.

C1 Switch OFF: same TRY text, icon (`learned?.step` null -> `arrow_upward`), visibility, same plan weights (`beginnerNeedsReps` false -> `reps < lo` branch never taken; `.weight` of the record equals the old double in every arm, read by the parity test), no new Hive WRITE or telemetry call; `_learnedTry` and `_libraryRepRange` are not reached (`learned ? ... : null`). Differences: one extra `configBox.get` per LAST build and per resolve, and a non-const empty LastPerformanceData (F2). OFF code that can throw: `learnedNextLoadEnabled` is try/catch; nothing else.

C2 `_learnedTry` ON: no unsafe or contradictory TRY found. Whole body is in try/catch (null + telemetry `learned_try`). LAST and TRY are the same row ALWAYS: one `logs` list, `logs.last` in both (LAST draws the first set of it, TRY the heaviest; the plan lists the warm-up pair as a flip item). Row shapes: missing/empty/non-List `sets` -> null; type other than the two (incl. null) -> null; set weights all 0 -> `topSetOf` returns null -> null; unparseable date -> `logsForExercise` already drops it; two rows on one day = one `exlog_` key (same name hash); only duplicate-key rogue rows could tie, and `List.sort` is unstable above 32 entries (LAST and TRY still agree, which row is arbitrary; resolver ties go first-seen: not a TRY defect, noted). Timestamp as date: `DateTime.tryParse` accepts it; `detrainingFactorSince` mixes UTC and a local date-only, skew under a day, only at a 21/22 edge. Future date: gap negative -> factor 1.0 -> shown (same as the resolver). Custom exercise: no range -> fixed 10/5 rule. Renamed lift: exact-name rows only, as LAST; the resolver also matches by id, so plan and TRY can differ for a renamed lift (existing LAST limit). The gap gate ignores `disable_detraining_decay` by design (plan D3). REVIEW WORKOUT: `lastBeforeSave` takes `ref.read(lastPerformanceProvider)` before the save, so it carries the pre-save value with its `learned`/`learnedTry`; the line there is the TRY that was shown during the session, as with the old number.

C3 tryRepsOf: proved, not broken. A hold is returned only by: fixed rule `reps >= 5 && < 10`, `reps < 5` is back-off (so hold < 10 = the no-range top); graded in-range `lo <= reps < hi`; graded below-lo with fewer than two bad days (reps < lo <= hi); beginner needsReps `reps < lo` (or `< 5` with no range). Every arm has reps < top, so reps + 1 <= top. Epley cap and decay (1.0 here) change the weight, never `step`. `topReps > 0` guard covers reps 0. The pinning test (next_load_rule_test.dart:251-268) is not vacuous: over 5 ranges x graded x beginner x reps 0..25 it hits holds (reps 8..11 on 8-12 etc.) and asserts `reps < hi`; mutant M1 of the plan's family (hold arm returning at `reps >= hi`) is the kind it kills; I did not run that one, only the ones below. One gap: it asserts `reps < top`, not the string `tryRepsOf` returns; the behavioral walk (60x10 -> 11 -> 12 -> 62.5x10) covers that.

C4 resolver: readers of the map: plan_generator.dart:243-352 (previousWeights) -> periodization_engine.dart:121 (`suggestedWeight`), preview_plan_provider.dart:154 (`weightKg`), the coach log sheet via the stored field. None assumes a rise; ON only lowers a beginner's weight to the old base (`<=`, the parity test asserts it). Switch read once per `resolve` (progression_resolver.dart:118, outside the per-exercise loop) and passed to every `nextLoad`; it is read even when `graded` is false, where it has no effect (M10 is the equivalent mutant for `graded &&`).

C5 writer: `debugSetLearnedNextLoad` is public static; the only lib caller is `setLearnedNextLoad` (learned_next_load_toggle.dart:10), only caller of that is the dev panel, route registered under `kDebugMode` (app_router.dart:384). Key spelled in one file (pinned). Sign-out: `UserRepository.clearAllData` clears `configBox` (user_repository.dart:1235), so the ledger sentence is true. Refresh on toggle: LAST/TRY yes (family invalidate; `sessionLastPerformanceProvider` rebuilds from it); plan weights no (stored rows; next build) and see F7.

C6 tests: not vacuous by my mutants; not clock/zone/order dependent. Ran the four new/changed test files plus athlete_state_registry_test in my copy under TZ=Asia/Kolkata (the wrapper), TZ=UTC and TZ=America/Los_Angeles (a sed copy of the wrapper with its TZ line changed, in the seat dir): 45 / 45 / 45 pass for the four files (the registry file adds to the 84 of the mutant runs). Default order only; the parity test's ON test sets the flag in a per-test Hive dir that `tearDownHiveForTests` removes, so no leak. Mutants (all in the seat copy, restored after each; applied checked by `cmp`; each run = the 5 files above):
 M1 `logs.last` -> `logs.first` in `_learnedTry`: 1 red (+83 -1).
 M2 type gate `&&` -> `||`: 14 red.
 M3 `tryRepsOf` guard `topReps > 0` -> `>= 0`: 1 red ('a weight with no reps shows the plan reps').
 M4 `repRange: _libraryRepRange(...)` -> `null`: 8 red.
 M5 drop `tryWeight > 0` in the widget: SURVIVED (unreachable, F5).
 M6 `tryRepsOf` non-hold arm returns `planReps` raw: 2 red.
 M7 `learnedTry` computed with the switch OFF: 1 red.
 M8 empty-history `learned: <switch>` -> `const LastPerformanceData()`: SURVIVED (F5).
 M9 drop the oldest session before `nextLoad`: 1 red.
 M10 resolver `graded && beginnerLinearNow()` -> `beginnerLinearNow()`: SURVIVED, equivalent (graded false never reads beginnerLinear).

C7 stale references: `_detrainingFactor` remains only in `test/helpers/frozen_progression_resolver.dart` (its own private frozen copy, correct to keep) and in history documents (plans, reviews). No stale name in lib, scripts or live docs (the registry, detraining.dart header, plan-engine-detail.md were all renamed). Source-grep users of the touched files (`provider_invalidation_test`, `null_guard_test`, `no_silent_debugprint_in_services_test`, the athlete-state registry pin, registry range cites): CI green; I additionally mapped all 64 `line_range` cites of the 7 touched files through the diff: no range moved onto other text (only the prose cite of F1 is stale). The `docs/ship_dark_pending_review.yaml:1229` cite `plan_engine_flags.dart:93` is above the insertion (line 143) and still right.

Last (docs, false statements only): F1 (CLAUDE.md `:516`), F3 (plan T4, T5, T6), F4 (deletion list incomplete, an omission rather than a false line). Checked true against code: ship-dark "only writer is the debug-only dev panel; sign-out clears configBox" (C5); OI-188 line ("shows nothing from day 22", "8 to 21 days builds on the undecayed weight while the resolver takes 7.5% off": decayFactor 1.0 at line 205 vs `detrainingFactorSince`); TRAIN-48; naming row (`learned` with no `learnedTry` = no TRY); athlete-state row ("every phase" for the TRY, "from phase 2" for the resolver); plan-engine CLAUDE.md "in both callers"; train CLAUDE.md learned-TRY paragraph (hold up to the range's top, `tryRepsOf`, widget never reads the switch, day 22: factor 0.825 < 0.925, day 21: 0.925 shown); plan-review record rounds as stated; plan-engine-detail.md rename; the commit message ("33 mutants: 32 red" is the author's, not rechecked).

## Not done
- No run of the plan's own mutant list (the brief asked for my own, different ones).
- Did not run the full test suite or any test beyond the five files; no analyze (CI green).
- `previewPlanProvider` disposal not verified (F7).
- Did not re-read every OI-board or registry row outside the diff.
- The two-rows-one-day tie order is argued from Dart's sort rules, not run.
