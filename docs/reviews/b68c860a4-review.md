---
reviewed_at: 2026-12-19T18:51:00+05:30
staged_against: b68c860a4
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 8
verdict: accepted
verdict_note: the five findings were fixed in a85379a71 and confirmed by the delta round (three new P3 notes on guard strength, none at P0 to P2).
---

# Code Review - b68c860a4

Scope: `git diff origin/main...HEAD` (31 files), tree detached at `b68c860a4`. Lenses: all eight. Mutations and a scratch differential test were run only in the scratch tree; the scratch test is deleted and `git status --porcelain` there is empty.

## Finding 1 - P2 - guard_without_its_mirror
- **file:line:** `test/contracts/athlete_state_registry_test.dart:31` (`formulaCalls`) and `:96` (the whitespace-insensitive count)
- **claim:** the "exactly one caller of the calorie formula in lib/" gate matches only the text `BmrCalculator.calculateTargets(`. Two ways of reaching the formula without that text pass it, so a future landing (the learned burn correction is the stated reason for the gate) can add a second route and the gate stays green. (a) A tear-off: `final f = BmrCalculator.calculateTargets;` followed by `f(...)`. (b) An unqualified call from inside `BmrCalculator` itself (a sibling static method calling `calculateTargets(...)`). Both mutants were applied (`grep -c` 2 and 1) and `athlete_state_registry_test.dart` stayed green (`+5: All tests passed!` for (b); `+15` across the three contract files for (a)).
- **verification:** append `final _tearOff = BmrCalculator.calculateTargets;` to `lib/features/onboarding/screens/plan_screen.dart` and run `TZ=Asia/Kolkata flutter test test/contracts/athlete_state_registry_test.dart`: green.
- **suggested-fix:** also count every occurrence of the bare identifier `calculateTargets` in `lib/` (comment-stripped) and require exactly two: the definition `static NutritionTargets calculateTargets({` and the one call inside `targetsFor`. Add both spellings to the "scan is live" fixture.
- **status:** accepted (fixed in a85379a71: `formulaNameMentions` counts every identifier mention of `calculateTargets` in lib/ and requires exactly two, with a live fixture for tear-off, sibling call and alias)

## Finding 2 - P2 - writer_reader_drift
- **file:line:** `lib/features/profile/services/profile_target_recompute.dart:9-13` (comment on `derivedTargetInputKeys`) and `lib/core/utils/target_inputs.dart:_derivationInputs`
- **claim:** moved prose. The comment says the list is the recompute's input contract and that a `profile[...]` read added to `[recomputeDerivedTargets]` without a key here blinds the restore gate. After this diff every read of the derivation lives in `_derivationInputs` in `target_inputs.dart`, which never mentions `derivedTargetInputKeys`, so the instruction now points at a function that reads nothing. The next input (AS4's burn correction) lands exactly there. The claimed pin ("Pinned by `profile_target_recompute_test.dart`") covers only the other direction (each declared key moves `derivedTargetInputsChanged`); no test ties the keys the derivation reads to the list, before or after this diff. Evidence: a mutant that adds `profile['burn_correction']` to `_derivationInputs` (applied, `grep -c` 1) left seven related test files green (`+62: All tests passed!`: `profile_target_recompute_test`, the characterisation, `target_inputs_test`, registry, gating, `age_years_one_rule`, `diet_strategy_targets_writer_to_reader`). On a restore, an input missing from the list means the stored four-pack is not recomputed when only that input changed.
- **verification:** `git grep -n "derivedTargetInputKeys" -- lib test` shows the list is referenced from `profile_target_recompute.dart` and `target_impact.dart` only, never from `target_inputs.dart`.
- **suggested-fix:** re-point the comment at `ProfileTargetPolicy.derivation` / `_derivationInputs` and add a comment on `_derivationInputs` naming the list; add a contract test that scans the comment-stripped `_derivationInputs` body for `profile['k']` and requires each `k` in `derivedTargetInputKeys` (the water read of `days_per_week` and `lifestyle_activity` is already in the list).
- **status:** accepted (fixed in a85379a71: `profileReads` test holds the keys `_derivationInputs` reads equal to `derivedTargetInputKeys`, and both comments are re-pointed)

## Finding 3 - P3 - guard_without_its_mirror
- **file:line:** `test/contracts/target_recompute_call_site_gating_test.dart:82`
- **claim:** the gate "every caller passes the body-fat kill switch" tests only that the call text contains `bodyFatCalcDisabled:`. A caller that passes a literal `bodyFatCalcDisabled: false,` passes. Mutant applied in `weigh_in_target_refresh.dart:148` (`grep -c` 1): `+4: All tests passed!`. This is the same strength as the claim in the file header ("passes the body-fat switch"), so it is a note, not a defect of the diff.
- **verification:** replace `bodyFatCalcDisabled: bodyFatCalcDisabled,` by `bodyFatCalcDisabled: false,` in that file and run the gating test.
- **suggested-fix:** pin the argument text per caller (as the onboarding test does for its nine expressions) or accept the weaker pin and say so in the header.
- **status:** accepted (fixed in a85379a71: `switchArguments` / `switchArgumentProblem` reject any literal or unknown expression for `bodyFatCalcDisabled:` across lib/)

## Finding 4 - P3 - asserted_fixture_value
- **file:line:** `test/contracts/target_inputs_characterisation_test.dart:485`
- **claim:** the comparison loop is not guarded against being narrowed. Skipping column `b` in the loop (`if (c == 'b') continue;`, applied, `grep -c` 1) or iterating `_columns.take(2)` (applied) leaves all three tests green (`+3: All tests passed!` both times); the vacuity test counts the STORED outcomes, not the compared ones. A reviewer-proof guard is one counter: the number of (cell, column) pairs compared must equal `cells.length * _columns.length`.
- **verification:** insert `if (c == 'b') continue;` after line 485 and run the file.
- **suggested-fix:** count compared pairs in the main test and assert the product.
- **status:** accepted (fixed in a85379a71: the loop counts compared pairs per column and the cell count is pinned at 511)

## Finding 5 - P3 - writer_reader_drift
- **file:line:** unchanged comments and docs that cite moved lines (no gate reads them)
- **claim:** the diff moves lines of `user_repository.dart` (-2 before line 1162, -60 after), `onboarding_provider.dart` (+1 from line 5), `plan_screen.dart` (+1 from line 17) and `profile_content.dart` (+1 from line 51). Mapped through `git diff -U0`, the structured `line_range` cites of `docs/sot_registry.yaml` for `user_repository.dart` were all updated correctly (12 of 12 re-mapped, none wrong). The same file's cites for `onboarding_provider.dart` (for example 345-355, 748-815, 905-951), `plan_screen.dart` (583-598) and `profile_content.dart` (70-225, 106-114) were not shifted and are now off by one; the parity gate's window is plus or minus 5 lines (`scripts/check_sot_registry_parity.dart:234`), so they stay valid. Prose cites in live comments are off by 1 to 60 lines, for example `lib/core/services/sync/sync_profile.dart:223,636,971`, `sync_service.dart:1769`, `workout_schedule_read_service.dart:211`, `auth_provider.dart:1064`, `scripts/check_authed_invoke_fresh_token.dart:52`, `test/contracts/profile_target_recompute_test.dart:195`; several were already stale on `origin/main` (for example `measurement_flags.dart:13` cites `user_repository.dart:1211`, which sat inside the deleted function). No cite of `profile_target_recompute.dart` or `nutrition_targets_resolver.dart` in a live file is affected. Historical diagnose, audit and closed-issue files cite old lines by design.
- **verification:** `git diff -U0 origin/main HEAD -- lib/features/onboarding/providers/onboarding_provider.dart` (hunk at line 5, one added line) against the cites above.
- **suggested-fix:** none required; optionally shift the onboarding and plan-screen registry ranges by one in the same commit.
- **status:** accepted (fixed in a85379a71: all 28 changed registry cites re-mapped and verified, and the stale prose cites shifted)

## What was checked and found clean

- **Equivalence of the moved code (the main question): clean.** Read statement by statement against `origin/main`: `_derivationInputs` keeps the casts in the old order (weight, height, dob, gender, goal; null checks; age; lifestyle, days; activity; target weight; body fat through `bodyFatForCalc`), and the pace cast still runs after the body-fat value is computed, because `TargetInputs(...)` evaluates its named arguments in source order exactly as the old call did. `_screenFallbackInputs` keeps weight, height, gender, then goal, activity, dob, age rule, body fat, then pace and target weight in the same order. `WaterTargetService.computeFromProfile` still runs after `targetsFor`. `now ?? DateTime.now()` moved to the resolver's call and has no throwing path. Differential test (scratch, deleted): the verbatim old bodies of `recomputeDerivedTargets` and `resolveBaseMacroTargets` from `origin/main` against the new functions on 450,000 random profiles (wrong types, NaN, infinities, absent keys, stored packs; three clocks; both kill-switch values; typed comparison): 0 differences; outcome kinds present included about 111k maps for the recompute and 126k for the fallback, plus nulls and TypeError, AssertionError, UnsupportedError throws. `resolveBaseMacroTargets(null)` also equal.
- **Onboarding sites: clean.** `git diff` of `plan_screen.dart` and `onboarding_provider.dart` shows one import line each and the call expression only (`BmrCalculator.calculateTargets(` becomes `targetsFor(TargetInputs(`, `);` becomes `));`); the nine argument expressions and their order are untouched, and `targetsFor` forwards all nine.
- **`ensureComputedTargets`: clean.** `git grep ensureComputedTargets -- lib test integration_test scripts supabase .claude` returns nothing; remaining hits are historical docs only. Its two test pins were repointed or removed in the same commit.
- **Fixture computed, not reasoned:** a scratch test ran the verbatim OLD code over every cell of `target_inputs_characterisation.json` (1,533 cell-column pairs: bases, stored-pack cells, throw-order, late-cast, NaN and infinity, the 210-cell activity grid, target-weight grid, body-fat grid, 100 random cells, date-of-birth shapes, a `DateTime` date of birth): 0 differences, so the recording is the old code's output and the `"=a"` shortcuts are sound (the old `a_bf_off` equals `a` on every cell marked `=a`). No column is vacuous (a: 380 map / 91 null / 40 throws; a_bf_off 379/91/41; b 396/82/33; the kill switch changes 123 cells). The outcome does not depend on clock, locale or time zone: green under `TZ=Asia/Kolkata`, `UTC`, `America/Los_Angeles` and `Pacific/Kiritimati`. Note: the thrown-error category is coarse (all wrong-typed casts are `TypeError`), so the order of two late casts among themselves is unobservable by this matrix; it is also unobservable by any caller.
- **My mutants, lib side (each: applied by `grep -c`, first red test):** derivation age falls back to 25 (`ruleAge0`, 2): `target_inputs_characterisation_test: every cell gives the recorded outcome`; screen fallback resolves activity from lifestyle (`lifestyleM`, 3): same test; derivation ignores `bodyFatCalcDisabled` (raw body fat): same test; derivation defaults goal to `general_fitness`: same test; screen fallback drops the weight above zero guard: same test; resolver ignores its `now` (`now: DateTime.now()`): same test and `age_years_one_rule_test: source: one age computation ...`; screen fallback passes target weight through the `> 0` guard (equivalent in outcome, the formula guards it): characterisation stayed green, `target_inputs_test: screenFallback: its own defaults, which differ from the derivation` went red (so it is pinned, by the unit test only).
- **My mutants, test-helper side:** `typedEquals` returns true for any Map against any Map: the main cell test stayed green and `the comparison is typed and live` went red (the self-test is what protects it, good); `_storedOutcome` returns `{'null': true}` for `"=a"`: `every cell gives the recorded outcome`; column `b` skipped in the loop: nothing red (Finding 4); `_decodeValue` decodes `NaN` as 0.0: `every cell gives the recorded outcome`; `_inputOf` ignores the cell's overrides: same; column `a` run with the switch on, and column `a_bf_off` run with it off: same test red each time; `_argExprs` splits at any depth (not depth 0): `OI-702 - the nine argument expressions ...` and `the expression reader cuts at depth 0 only`; `callsOf` without its identifier lookbehind: `the call reader is live`; `_strip` of the registry test made a no-op: `the scan is live: a second direct call, in any spelling, is found`. One first attempt (a `typedEquals` edit that did not compile) was a load failure and is not counted.
- **Gating and "one caller" mutants:** a literal `false` passed to the recompute (Finding 3: green); a tear-off and a sibling call (Finding 1: green); a new key read in the derivation only (Finding 2: green).
- **lens 2 function_exception_swallow:** no `try`/`catch` is added; `targetInputsFromProfile` documents that it throws like the old sites and the two catching callers are unchanged.
- **lens 3 blast_radius_mismatch:** `docs/blast_radius.yaml` puts `lib/core/utils/*` (no explicit rule) and `lib/features/profile/services/profile_target_recompute.dart` at account, so moving the rules from the second file to the first does not lower their tier; the recorded decision stands. The `_declined` entry for `bmr_calculator.dart` was removed because `user_repository.dart` no longer imports it; `profile_target_recompute.dart` still declines on its own entry.
- **lens 4 secrets_in_tree:** `git diff origin/main...HEAD | grep "^+"` for `eyJ`, `sk_`, `rzp_`, `AIza`, `apikey`, `secret`, `password` and e-mail shapes: only fixture ids and the word `desk_job` matched; no secret.
- **lens 5 unawaited_no_error_sink:** no future is created in the diff.
- **lens 7 guard_without_its_mirror (beyond Findings 1 and 3):** the recompute's callers (seven) were counted and each reads the switch; the screen fallback taking no switch is the recorded OI-710 difference, pinned by `resolveBaseMacroTargets` signature and by cell.
- **lens 8 asserted_fixture_value:** done above (fixture computed against the old code).
- **Docs and registries:** `docs/audit/open_issues.md` has 0 `## OI-702` headings; `docs/audit/closed_issues.md` holds it once (`grep -c "^## OI-702 "` 1) with `Status: CLOSED`; OI-703's `Blocked on` and `Fix` were updated for the moved confidence type; OI-710 is well formed (Status OPEN, Blocked on with `reopen_when: store launch` prose, Verified, Identified, Surfaces, Why, the seven differences, Fix with choices a and b), and every difference it lists matches the recorded cells (for example `dob/garbage` a null, b map; `key/current_weight_kg/zero` a map, b null; `nonfinite/current_weight_kg/nan` a throws, b null). `athlete_state_registry_test` itself checks that every `lib|test|docs` path cited in `athlete-state.md` exists; the new SoT writer entry cites `lib/core/utils/target_inputs.dart` and the characterisation test, both present. "0 of 50 live profiles" could not be verified (no database access allowed).
- **Not verifiable here:** live profile counts; CI results on the head; the 20 author mutants (not repeated, as instructed).

## Delta round (a85379a71)

Fresh seat, tree detached at `a85379a71`. Every mutant below was applied only in the scratch tree under `lib/` or `test/` and restored; `git status --porcelain` there is empty. The author's own nine mutants were not repeated. A load or compile failure is never counted as red.

**Test run.** `TZ=Asia/Kolkata flutter test` on the five named files: `+34: All tests passed!`.

**The fix commit's `lib/` and `scripts/` hunks are comment-only.** `git diff -U0 b68c860a4 a85379a71 -- lib scripts` filtered for lines that are not `//` or `///` prints nothing. The hunks are: one new `//` comment above `_derivationInputs`; a rewritten `///` on `derivedTargetInputKeys`; and line-cite edits in comments of `measurement_flags.dart`, `sync_profile.dart` (3), `sync_service.dart`, `workout_schedule_read_service.dart`, `auth_provider.dart`, `workout_repository.dart`, `pro_phase_advance.dart` (2) and `scripts/check_authed_invoke_fresh_token.dart`. No behaviour changed.

### Finding 1 (name scan): closed
Mutants (applied by `grep -c`, then first failing test):
- tear-off spelled across two lines (`BmrCalculator\n    .calculateTargets;`) in `plan_screen.dart` (2): `the formula's name appears in lib/ exactly twice: its definition and the one call`.
- `const _alias = BmrCalculator.calculateTargets;` (1): same test.
- `Function.apply(BmrCalculator.calculateTargets, ...)` (1): same test.
- second public wrapper `targetsForBoosted` next to `targetsFor`, calling `targetsFor` with a changed weight (1): nothing red. Out of the test's claim (one caller of the formula, which still holds); no test cares, by design.
- new static `dupFormula` in `BmrCalculator` duplicating arithmetic without the name (1): nothing red. Out of claim, same reason.
- `final _u = 'a//b'; final _f = BmrCalculator.calculateTargets;` (1): nothing red. `_strip` cuts a line at any `//` that is not preceded by a colon, so a same-line tear-off after a `//` inside a string is hidden. Reachable in Dart but needs a string with `//` on the same line as the formula's name; theoretical, not filed.
- A string-built call needs `dart:mirrors`, which Flutter does not have: not reachable.

### Finding 2 (key reads): closed, with a residual hole (finding 6 below)
- `profile.containsKey('burn_correction')` in `_derivationInputs` (1): `the derivation reads exactly the keys the restore gate watches, by literal key only`.
- `profile["burn_correction"]` double-quoted (1) and `profile['burn_correction']` (1): same test.
- destructuring `final {'burn_correction': _x} = profile;` (1): went red only through runtime `profile_target_recompute_test` cases (a map pattern needs the key present); not a clean proof, not counted.
- helper `_extraRead(profile)` with a top-level function reading `p['burn_correction']` (1): nothing red.
- alias `final Map<String, dynamic> p = profile; p['burn_correction']` (1): nothing red.
- `profile['burn_correction']` added in `recomputeDerivedTargets` instead (1): nothing red (the scan covers the `_derivationInputs` body only, as the finding asked).
- The body cut `\n}\n` cannot stop early at a legal point (a top-level `}` is the only column-0 brace in a function); a missing signature or a renamed parameter goes red (`signature not found`, or keys differ).

### Finding 3 (switch arguments): closed, with a residual hole (finding 7 below)
- argument removed at `profile_provider.dart:275` (0 left): the old gating test and the new one both red.
- `bodyFatCalcDisabled: false || bodyFatOff` (1): `every bodyFatCalcDisabled argument in lib/ carries the stored switch, never a literal`.
- `bodyFatCalcDisabled && false` in `goal_change_patch.dart` (1): same test.
- `final bodyFatOff = false; final _unused =` shadowing in `home_provider.dart` (1): same test (the local must be assigned from the stored read).
- `required bool bodyFatCalcDisabled` made `bool ... = false` in `goal_change_patch.dart` plus the argument dropped from `switch_goal_diff.dart`: red only because the argument count falls from 13 to 12 (`seen >= 13`); with one extra legitimate caller added elsewhere (14 arguments) the same pair is green. See finding 7.
- Unanchored pieces: the stored-read regex is anchored on both sides; the parameter regex and the local-assignment regex are unanchored on the left and the local one uses `[^;]*`, which accepts `false && box.get('disable_bodyfat_calc') == true;` (contrived, not filed).

### Finding 4 (compared pairs): closed for the reported mutants, residual in finding 8
- `.take(100)` on the loaded cells (1): `every cell gives the recorded outcome` and `no column is vacuous` (the 511 pin).
- `_storedOutcome(cell, c == 'b' ? 'a' : c)` (320, pattern too broad; the edit is the one ternary): `every cell gives the recorded outcome`.
- `if (c == 'b') continue;` placed AFTER the counter line (1): nothing red. `final want = got[c];` (the output compared with itself, 5 matches of the pattern, one edit): nothing red. Both are in finding 8.

### Finding 5 (cites): closed
- Registry: every `line_range:` cite for the six files, 34 of them, paired by order between `origin/main` and HEAD and mapped through `git diff -U0 origin/main HEAD -- <file>`: 34 of 34 equal the mapped value (the six `1-9999` whole-file sentinels are unchanged and correct). 28 cites changed in the registry diff, all in those six files and all correct; no cite of a file the branch never touched changed.
- Prose cites the fix changed, opened at the new line (13 checked). Correct after the fix: `measurement_flags.dart` to `user_repository.dart:1235` (the `configBox.clear()` line; on main the cite said 1211, which was `age: age`, so this is a real repair). Stale on `origin/main` and only shifted, not a defect of this branch: `sync_profile.dart` to `user_repository.dart:719` (text there is a comment about "adopt cloud", the upsert is elsewhere; same text at main:721); `auth_provider.dart` to `:604` (restore-writer comment, the per-box clear is near 1235; main:606); `workout_repository.dart` to `:144` (a closing brace; `updateProgress` is at 1030; main:146); `pro_phase_advance.dart` to `:127` (a doc line; main:129) and to `:9` (the `streak_settle` import; the `features/` import is at line 14, main 16); `sync_profile.dart` `:315-325 and :340-350` (a getter tail and a doc comment; the kill-switch readers are at 497-566; the first range was shifted by 2 and the second left alone, inconsistent within one comment, both wrong on main); `sync_service.dart` to `onboarding_provider.dart:578-579` (the two `onboarding_completed_at`/`updated_at` writes are at 575-576 in HEAD, 574-575 on main: already 3 off); `workout_schedule_read_service.dart` to `onboarding_provider.dart:555` (a `body_fat_percent` map entry; main:554); `check_authed_invoke_fresh_token.dart` to `:538-539` (the `redeem-referral` call is at 804; on main the cite sat on `pace_preference`); `sync_profile.dart` to `onboarding_provider.dart:472-479` (the skip-user comment is at 472, the map write is nearby: roughly right).
- The fix commit made no cite worse; the stale ones are mechanical shifts of cites that were already wrong on main. A note for the founder, not a finding of this branch.

### New findings

### Finding 6 - P3 - guard_without_its_mirror
- **file:line:** `test/contracts/athlete_state_registry_test.dart:77` (`profileReads`, the `other` regex)
- **claim:** the "literal key only" scan flags `profile[`, `profile.`, `profile?.` and `profile?[` but not a bare `profile` handed on. A helper that receives the map (`_extraRead(profile)`) or an alias (`final p = profile;`) reads keys the scan never sees, so the next input (the burn correction) can be read without being listed in `derivedTargetInputKeys`. Both mutants were applied (`grep -c` 1 each): `+32: All tests passed!` over the registry, recompute and `target_inputs_test` files. The new comment above `_derivationInputs` says "every `profile['key']` read below", so a helper is outside what it promises; the test name says "by literal key only", which a bare pass-through contradicts.
- **verification:** add `final _x = _extraRead(profile);` after the weight line plus `num? _extraRead(Map<String, dynamic> p) => p['burn_correction'] as num?;` and run the registry test.
- **suggested-fix:** also put every occurrence of the identifier `profile` that is not followed by `['literal']` into `other` (the water function's `computeFromProfile(profile)` is on the recompute side and not in this body).
- **status:** accepted (fixed in the commit after a85379a71: `profileReads` classifies EVERY use of the identifier `profile`; a hand-on to any call is reported in `passedTo` and the derivation must have none; the recompute and the adapter are pinned to the calls they hand the map to. Author mutants: a helper call, an alias, a read placed in the recompute: registry test red each)

### Finding 7 - P3 - guard_without_its_mirror
- **file:line:** `test/contracts/target_recompute_call_site_gating_test.dart:158` (`seen >= 13`) and the parameter regex in `switchArgumentProblem`
- **claim:** a caller that OMITS the argument is caught only by the count floor. The floor is the current count of 13, so adding one legitimate caller raises the real count to 14 and lets one omission through. A wrapper's `required bool bodyFatCalcDisabled` changed to `bool bodyFatCalcDisabled = false` is accepted by the parameter regex (`(?: = false)?`). Applied: that edit in `goal_change_patch.dart`, the argument dropped from `switch_goal_diff.dart`, and a 14th valid call appended to `tool_dispatcher.dart` (`grep -c` 1): `+6: All tests passed!`. Without the 14th call the run is red on the count.
- **verification:** as above, run the gating test.
- **suggested-fix:** make the count exact (`equals(13)` with the list of files) or, for each wrapper, reject a default on the parameter; the `required` keyword is what makes an omission a compile error today.
- **status:** accepted (fixed in the commit after a85379a71: the arguments are an exact per-file inventory instead of a floor; a new test pins every `bool bodyFatCalcDisabled` declaration in lib/, so only the recompute and the adapter default it, and the adapter's one derivation caller must pass it. Author mutants: a required parameter given a default, the recompute dropping the switch on the way to the adapter, one valid argument added elsewhere: gating test red each)

### Finding 8 - P3 - asserted_fixture_value
- **file:line:** `test/contracts/target_inputs_characterisation_test.dart:491`
- **claim:** the new counter is incremented on the line before the comparison, so it counts iterations, not comparisons. `if (c == 'b') continue;` placed after the counter line (the original finding 4 mutant, one line lower) and `final want = got[c];` (the output compared with itself) both leave all three tests green (`+3: All tests passed!`, `grep -c` 1 and 5). The original mutants (skip before the counter, `take(2)`) are caught.
- **verification:** insert `if (c == 'b') continue;` after `compared[c] = (compared[c] ?? 0) + 1;` and run the file.
- **suggested-fix:** increment the counter in the same statement that does the comparison (for example build the list of `(cell, column, equal)` and count it), or count after the `typedEquals` call.
- **status:** accepted (fixed in the commit after a85379a71: the loop is a function, `compareWithRecording`, and a new test runs that same function over a recording corrupted in one known cell per column and requires exactly those three differences. Author mutants: `continue` after the count, the recording compared with itself, the fresh result compared with itself: that test red each)

## Founder triage notes
Author triage, 2026-12-19 (the two seats wrote everything above this section; only the three `status:` lines of findings 6 to 8 and this note are the author's):
- Findings 1 to 5: fixed in `a85379a71`, confirmed closed by the delta seat.
- Findings 6 to 8 (P3, raised by the delta seat): fixed in the commit that follows `a85379a71`, each proven by mutants listed on its status line (ten mutants, none a compile or load failure; one first attempt that did not compile was discarded and re-run in a compiling form).
- The delta seat's note on `sync_profile.dart` ("shifts `:315-325` but not `:340-350`, and both ranges are wrong", stale on `main`): re-cited by hand to the two kill-switch readers it describes, `user_repository.dart:497-505 and :520-530`.
- No finding was a false alarm.

## Tuning entry
- **2026-12-19** - blast-radius platform - 5 findings; 0 false_alarm; tuning: add to the guard_without_its_mirror lens a check that a "one caller" source gate also matches a tear-off (`X.method` with no parenthesis) and an unqualified call inside the class, and a check that a comment naming "the list of keys the function reads" is re-pointed when the reads move to another file. Delta round a85379a71: 3 new findings.
