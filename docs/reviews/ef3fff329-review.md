---
reviewed_at: 2026-12-20T00:09:19+05:30
staged_against: ef3fff329
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 7
verdict: accepted
verdict_note: delta seat on d530f898f; all seven findings closed by mutation, no P0 to P2 open, three P3 notes below
---

# Code Review - ef3fff329

## Finding 1 - P3 - guard_without_its_mirror
- **file:line:** lib/features/ai_coach/services/ai_snapshot_builder.dart:2004
- **claim:** The flag-OFF snapshot body is not pinned against a non-String stored `goal_changed_at`. Mutant `profile?['goal_changed_at']?.toString() ?? profile?['primary_goal_updated_at']?.toString()` (a total body instead of the `as String?` casts) survives `goal_change_stamp_flag_off_identity_test.dart`, `closeout_snapshot_keys_test.dart` and `goal_change_stamp_writer_to_reader_test.dart` (115 passed). The OFF path can therefore differ from before (cast throws vs stringifies) with no test noticing. Low real risk: the writer only stores strings.
- **verification:** apply the mutant in the scratch tree, run the three files above.
- **suggested-fix:** add one OFF case storing a non-String (e.g. `5`) and asserting the old behaviour (throw or null, whichever origin/main did).
- **status:** fixed (next commit on the branch): `test/ai_coach/closeout_snapshot_keys_test.dart` "flag OFF: a stamp or a fallback that is not a String throws, as before"; mutants B1 to B3 red

## Finding 2 - P3 - writer_reader_drift
- **file:line:** docs/snapshot_contract.yaml:662
- **claim:** `goal_changed_at` `writer_line: 308` is stale; the key is written at ai_snapshot_builder.dart:334 (the commit also added two import lines). Already off before the commit (a hint, no gate reads it), so the cite mapper did not move it.
- **verification:** `grep -n "'goal_changed_at': _getGoalChangedAt" lib/features/ai_coach/services/ai_snapshot_builder.dart`
- **suggested-fix:** set `writer_line: 334`.
- **status:** fixed, wider: all 56 `writer_line` hints re-derived from the builder; the header's dead test path repointed

## Checked and found clean, by lens
- **Flag-OFF identity (diff).** `_stamped` returns `next` before any read; `readStored` is a closure never called OFF. The three service methods build the same maps and key order. The tool's OFF branch spreads the same three keys, in the same order, after `...change.patch`. The OFF snapshot body is verbatim. `GoalChangeStampFlag.enabled` catches every throw (`getBox` has no telemetry side effect). Equivalent mutants, not findings: `_stamped` reading the box before the flag check (the put would throw the same way); swapped arguments in `isGoalChange(change.patch, current)` (the rule is symmetric); OFF key order in the tool (map equality ignores order).
- **Mutants run (scratch tree, TZ=Asia/Kolkata):**
  - `raw.length <= 9`: killed (2 reds in writer_to_reader).
  - `_stampOf(next) ?? _stampOf(next)`: killed (4 reds).
  - `updateProfile` stored reader `() => null`: killed (3 reds).
  - OFF snapshot `toString()` body: SURVIVED (Finding 1).
  - Not run: the other ideas in the brief (swapped call order, stamp after `updated_at`, `<= 11`, belt swallowing the read, armed seam). `<= 11` is equivalent in practice, since an 11-character string does not parse as a date.
- **TZ=UTC** run of goal_change_stamp_writer_to_reader_test.dart: 50 passed.
- **Spec against code.** Design 1 to 3b match the code: step order of `withGoalChangeStamp`, the legacy table, the bare-date refusal, the read outside the belt, the tool's `else if (isGoalChange(current, change.patch))`. The stored stamp beats the caller's on no change.
- **Readers.** In `lib/` and `supabase/`, the only readers of `goal_changed_at` are the snapshot builder and the null placeholder at ai_coach_repository.dart:322. No reader of `goal_changed_via`, `previous_goal` or `primary_goal_updated_at` other than the OFF fallback. Nothing in `supabase/` names them.
- **Cites.** Only the snapshot_contract entry was spot-checked (Finding 2). The fifteen `docs/sot_registry.yaml` cites and the five free-text cites were not hand-checked in this pass.
- **Dev panel, docs, boards.** Toggle matches the `_toggleBodyMeasurements` shape. The doc and board entries were not each read line by line.
- **blast_radius_mismatch:** platform tier is consistent with the blast_radius.yaml edits. **secrets_in_tree:** no credential-shaped literals in the changed files. **function_exception_swallow:** no `functions.invoke` in the diff. **unawaited_no_error_sink:** the one `unawaited` in `_stamped` calls `recordNonFatal`, which is the sink.

## Second seat (the parts the first seat did not run)

## Finding 3 - P3 - writer_reader_drift
- **file:line:** lib/features/dev/dev_panel_screen.dart:278-288
- **claim:** `_toggleGoalChangeStamp` was inserted between the doc comment of `_toggleBodyMeasurements` ("L2b Landing B: the flag of the body-measurements surfaces ... Three statements, in this order ... invalidate `measurementsEnabledProvider` ... Pinned by a function-sliced source test.") and that function. The old comment now heads the new function's doc and describes the wrong function; `_toggleBodyMeasurements` (line 301) has lost its doc. No test notices (the slice tests pass).
- **verification:** `sed -n 276,302p lib/features/dev/dev_panel_screen.dart`
- **suggested-fix:** move the new method and its three-line comment above the `/// L2b Landing B` block (or below `_toggleBodyMeasurements`).
- **status:** fixed: the method and its comment moved above the `/// L2b Landing B` block

## Finding 4 - P3 - guard_without_its_mirror
- **file:line:** lib/features/dev/dev_panel_screen.dart:292
- **claim:** Mutant A13a (`put(kGoalChangeStampFlag, 'true')` instead of the bool) SURVIVES T plus the three dev-panel readers (193 passed). A toggle that stores a String leaves the flag OFF for ever (`== true`) and the dev panel says ON; the device check before the flip would then silently test nothing. The brief's other mutant (`put(..., false)` instead of `delete`) is equivalent for every reader (a stored false reads OFF; the next toggle reads `enabled` false and puts true).
- **verification:** `sed -i "292s/put(kGoalChangeStampFlag, true)/put(kGoalChangeStampFlag, 'true')/" lib/features/dev/dev_panel_screen.dart` in the scratch tree, run goal_change_stamp_writer_to_reader_test.dart.
- **suggested-fix:** one source pin on the function slice (`put(kGoalChangeStampFlag, true)` present, `delete(kGoalChangeStampFlag)` present), in the style of the existing `_toggleBodyMeasurements` slice test.
- **status:** fixed by structure rather than the suggested source pin: the write moved beside the read (`GoalChangeStampFlag.debugSet`), a round-trip test plus source pins in `goal_change_stamp_flag_off_identity_test.dart`; mutants B4 to B7 and B13 red

## Finding 5 - P3 - function_exception_swallow
- **file:line:** lib/features/profile/services/profile_write_service.dart:212
- **claim:** Decision "the read of the stored profile is OUTSIDE the belt" is not pinned. Mutant A5 (`final stored = readStored();` moved inside the `try`) SURVIVES (163 passed). With it the failing read is reported twice (the `_stamped` belt, then the caller's catch) and the write continues until the put throws; the plan says "reports once and rethrows".
- **verification:** move line 212 inside the `try` in the scratch tree; run the six files of set T.
- **suggested-fix:** one test: flag ON, `updateProfile` with the user box closed (or an owner mismatch); assert the call throws and exactly one non-fatal report is recorded.
- **status:** fixed: `goal_change_stamp_writer_to_reader_test.dart` "a failing read of the stored profile is outside the belt" (user box closed, flag ON, exactly one report); mutant B8 red

## Finding 6 - P3 - guard_without_its_mirror
- **file:line:** lib/features/profile/services/goal_change_stamp.dart:102
- **claim:** `goalChangeDayKey` is not total. A stored stamp at the DateTime limit (`+275760-09-13T00:00:00.000Z`) parses, then `istDateOf` adds 5:30 and throws `RangeError`; `9999-12-31T18:30:00Z` returns `10000-01-01` (a five-digit-year key). The call at ai_snapshot_builder.dart:334 is not guarded. Not reachable through any writer (the rule writes `utcInstantStamp(now)`), only through a hand-edited or corrupted stored string, so P3. The plan/doc say "unreadable -> null".
- **verification:** call `goalChangeDayKey({'goal_changed_at': '+275760-09-13T00:00:00.000Z'})` in a throw-away test.
- **suggested-fix:** wrap the parse and `istDateStr` in try/catch returning null, and return null when the year is above 9999.
- **status:** fixed with a bound, not a try/catch: an instant whose UTC year is outside 1 to 9998 is unreadable; mutants B9 to B12 red (B12 first survived; a zone-less case was added)

## Finding 7 - P3 - writer_reader_drift
- **file:line:** docs/snapshot_contract.yaml (every `writer_line:` from 138 to 312)
- **claim:** Finding 2 says `goal_changed_at` is stale; in fact ALL 44 `writer_line:` hints into ai_snapshot_builder.dart are stale on origin/main already (e.g. `is_first_ever_message` 138 vs actual 142 old / 144 now; `goal_changed_at` 308 vs 332 old / 334 now; `workout_adherence_4w` 295 vs 304 / 306). This commit makes each 2 lines worse (two imports). Hint only, no gate. Also the registry method string at docs/sot_registry.yaml:14134 says "the second put is at line 1581" (that line is `newGoal: newGoal,` on both sides; the puts are at 1465 and 1713): stale before, not changed.
- **verification:** `grep -n "^ *'is_first_ever_message':" lib/features/ai_coach/services/ai_snapshot_builder.dart`
- **suggested-fix:** none for this commit beyond Finding 2; note for the doc-hygiene board.
- **status:** fixed: see finding 2; the registry cite now points at the first put (1465) and names the second (1713)

## Second seat: what was run
Scratch tree, TZ=Asia/Kolkata, set T = 163 tests green before any mutant. Every mutant applied alone (`git diff --stat` showed one file), restored with `git checkout -- .`.
- A1 `() => base` in patchProfile: SURVIVED, equivalent (`base` is a copy of `existing` when it is a Map; otherwise `{}` and null both read "no goal, no stamp").
- A2 the same in patchProfileWith: SURVIVED, equivalent for the same reason.
- A3 stamp before the null return: SURVIVED (compiles; the stamped map is discarded, only the seam/telemetry side effect would differ). The stronger form (a null patch no longer returns, writes the map): RED, 4 tests.
- A4 order of the stamp and `updated_at`: all three separate statements; swapped in each method, three mutants: SURVIVED x3, equivalent (the rule touches one key and `Map.from` keeps `updated_at`).
- A5 read inside the belt: SURVIVED (Finding 5).
- A6 seam never cleared: RED, 1 test.
- A7 read above the flag check: SURVIVED. Equivalent for OFF: origin/main `updateProfile` called `HiveService.instance.userBox.put` (the same `userBox` getter) at the next statement, inside the same try, so a closed or wiped box throws the same StateError, reported once, rethrown. The two patch methods pass a closure that does nothing.
- A8 three old keys before `...change.patch`: RED, 1 test ("the keys come after the patch, in the old order"; goal_target_weight_two_doors_behavioral_test.dart:282 does compare key order). `change.patch` cannot contain any of the three keys (grep of goal_change_patch.dart: none), so order never decides a value.
- A9 `isGoalChange(...)` -> `true`: RED, 3. -> raw `primary_goal !=`: RED, 1.
- A10 `storedGoalOf` reads `goal`: RED, 16. `< 10`: RED, 2. `raw is String` without isNotEmpty: RED, 2. caller's stamp kept on a change: RED, 2. `tryParse(raw)?.toUtc()`: SURVIVED, equivalent (`istDateOf` calls `toUtc()` itself; the instant is the same).
- A11 flag `!= null`: RED, 24. `!= false`: RED, 29.
- A12 snapshot falls back to `primary_goal_updated_at` when ON: RED, 1.
- A13 dev panel `'true'` String: SURVIVED (Finding 4). `put(false)` for delete: SURVIVED, equivalent. The three dev-panel readers plus T: 193 passed unmutated.
- B probe (test/_scratch_review/probe_test.dart, deleted): every result matched the plan: `Lose_Fat`, ` lose_fat `, a List and an int are no goal; a first goal and a case change are not changes; `next` stamp as DateTime, int, '' or null is removed unless a change stamps now; 10-character stamps null, 11 and 12 characters parse only when really a time; `+00:00` and `Z` both give 2026-12-20 for 23:30 UTC; the zone-less space form is read as local (2026-12-19 under IST); `18:29:59Z` -> 2026-12-19 and `18:30:00Z` -> 2026-12-20; a local and a UTC `now` store the identical `2026-12-19T10:00:00.000Z`; the output map is a new instance. Differences: only Finding 6 (RangeError at the DateTime limit, five-digit year at 9999). TZ=UTC run of goal_change_stamp_writer_to_reader_test.dart: 50 passed.
- C cites compared, all right (0 wrong): ai_snapshot_builder.dart 40 sot_registry ranges (start and end text equal old vs new, all shifted +2, none reaches the edited function at 1994-2003) plus 8 free-text cites in open_issues.md; tool_dispatcher.dart 5 sot_registry entries (7 endpoints, +2) plus 11 free-text cites (1594 -> 1603 is the same `'goal_changed_at': DateTime.now()` line); profile_write_service.dart 1 range (1-206 -> 1-252, the file grew 215 -> 261, same 9-line margin as before) plus 3 free-text; goal_change_patch.dart and dev_panel_screen.dart: no structured line cite exists (registry entries name no lines), 1 free-text cite for the dev panel (274 -> 276, same `}` and context). All 29 changed registry cite lines are in the three shifted files; none in a file the commit did not touch. snapshot_contract.yaml: no reader `line:` points into ai_snapshot_builder.dart; writer_line hints are all stale (Finding 7), none made stale by this commit alone (all were stale before; +2 each).
- D clean: sot_registry `goal_change_stamp` concept, athlete-state.md row and Interim sentence, coach-one-rule.md row (the file named, the test named, both exist), lib/features/profile/CLAUDE.md and lib/features/ai_coach/CLAUDE.md, naming_conventions.md, blast_radius.yaml, ship_dark_pending_review.yaml, the OI-306 and OI-711 notes (cites 65-87 and 1603-1605 right to within one line), the diagnose doc (writer and reader line cites 68, 102, 65, 95, 126, 207, 1602, 2001 all exact; the mutation list sums 9+8+15+4+4+5+4 = 49). Checked: "three product readers" = one `GoalChangeStampFlag.enabled` each in ai_snapshot_builder.dart:2003, tool_dispatcher.dart:1602, profile_write_service.dart:211, plus the dev panel; the dev panel is the only writer of the key in `lib/`; `configBox.clear()` is at user_repository.dart:1235 in the sign-out wipe. One caveat only: the diagnose says "49 red, none survived" about its own list; Findings 4 and 5 are mutants outside it that survive (no false sentence). Finding 3 is the only doc defect (a comment in code).
- E three flag-ON tests with the flag line removed (line 171 of goal_change_stamp_writer_to_reader_test.dart, group setUp): `a goal-only patch over a garbage stamp replaces it`, `updateProfile is a full replace: a fresh map without the stamp keeps the stored one` and `updateProfile: an older stamp in the caller's map loses to the stored one` all went RED (11 reds in all, 39 passed). `a patch that does not name the goal keeps the stamp` stayed green: it is an identity and the OFF path also keeps the key, so it proves nothing about ON (not wrong, only weak).

## Delta round (d530f898f)
Third seat, context-blind, scratch tree detached at d530f898f (TZ=Asia/Kolkata unless named). Every mutant applied alone, restored with `git checkout -- .`, status clean at the end.

**Set T and extras, unmutated:** 169 passed (set T); the writer-to-reader file also green under UTC, Pacific/Kiritimati and America/Los_Angeles (53 each); `measurement_flag_off_identity`, `log_exercise_screen_flip`, `snapshot_contract_consolidated`, `athlete_state_registry`, `coach_one_rule_registry`: 92 passed. `--test-randomize-ordering-seed=1,2,3` on the three changed test files: 121 passed each (the closed user box does not leak).

**The seven findings, re-run**
- F1 `?.toString()` body: RED (`closeout_snapshot_keys_test.dart` "flag OFF: a stamp or a fallback that is not a String throws, as before"). Closed.
- F2 and F7: python over `docs/snapshot_contract.yaml`: 56 `writer_line:` hints, 56 right, 0 wrong (each line of ai_snapshot_builder.dart contains `'<key>':`); the header test path exists. `sot_registry.yaml` coach `current_plan` entry: `line: 1465` and 1713 are both `put('current_plan'` lines of tool_dispatcher.dart. Closed.
- F3: `sed -n 262,312p`: each doc comment is directly above its own function. Closed.
- F4: `'true'` String in `debugSet`: RED (identity test "ON stores the bool true"). Closed.
- F5: read moved inside the `try`: RED (writer-to-reader "a failing read of the stored profile is outside the belt"). Closed.
- F6: bound removed: RED; `goalChangeDayKey` of `+275760-09-13T00:00:00.000Z` and `9999-12-31T18:30:00Z` both null. Closed.

**New mutants and probes (all alone)** `>= 9998`: RED (2). `<= 1`: RED. only upper bound: RED. only lower: RED. `> 9999`: RED. bound after `istDateStr`: RED. `at.year` for `at.toUtc().year`: RED under Asia/Kolkata and Pacific/Kiritimati, survives under UTC and America/Los_Angeles (equivalent there; CI pins IST). `debugSet` branches swapped: RED. `put(..., on)` in both: RED. `debugSet` reading `enabled`: RED. Dev panel `debugSet(true)` always: RED. Panel `next` not negated: RED. Old and new `goalChangeDayKey` compared on 28 inputs under IST and Los_Angeles: no difference for any stamp from 1970 to 2101 (with or without zone, offsets, fractions); the 9 differences are all the intended ones (years below 1 or above 9998, the limit). `debugSet` has one caller (dev_panel_screen.dart:284); the route is `if (kDebugMode)` at app_router.dart:381.
Flag forced ON (`enabled` returns true): 38 tests red, split 32 / 3 / 3 exactly as OI-306 says.

**Fix commit weakened nothing:** `git diff ef3fff329..d530f898f -- test` removes no line; every test name is kept. `git diff ef3fff329..d530f898f -- lib/features/profile/services/profile_write_service.dart lib/features/ai_coach/` is empty; `enabled` is textually unchanged. Documents read: Design 1, 2, 6 sentences, the eight B-pass log rows, the diagnose section (reader `line: 108` is right), the sot_registry entries, the SKILL sub-check (files and tests exist), `build_commit: ef3fff329` exists: all true.

**P3 notes (none blocks)**
1. Dev-panel toast shown with the old state (`!next`) survives every test (cosmetic). Verify: replace `next ? 'ON'` with `!next ? 'ON'` at dev_panel_screen.dart:287.
2. The toggle's source pin accepts extra statements after `debugSet(next);` and `ownWrites` matches only the constant: a helper writing the literal key `'enable_goal_change_stamp'` as a String would pass it (needs a deliberate bypass; the round-trip test covers `debugSet` itself).
3. The new belt test passes with the flag OFF and with `_stamped` never called (it pins the report count only; the neighbouring ON tests go red for those). Plan Design 2 cites `_toggleBodyMeasurements` as `:284`; it is at line 298 (stale before this commit too).

## Founder triage notes
<filled in by founder during triage>

### Author triage note (2026-12-20, not a verdict)
All seven findings are fixed in the next commit on the branch; none is disputed. Item E of the second seat (a flag-ON test that also passes with the flag off) is fixed too: the test has a step where the patch carries its own stamp and the stored one wins. The mutation driver was run again on the fixed code: 62 mutants (the 49 of the build and 13 for these fixes), each alone, 62 red. The verdict line above is left for the delta seat.

### Author note on the delta round's three P3 notes (2026-12-20, after the verdict)
Closed in the commit after `d530f898f`, tests and one plan cite only, no product code: (1) and (2) the toggle's whole body is pinned (a wrong toast or a statement after the write is seen) and every use of the name `kGoalChangeStampFlag` in `lib/` is counted (an alias handed to a helper changes a count); mutants: the toast showing the old state, a second aliased write inside the toggle, an aliased write elsewhere in the panel, each alone, each red. (3) The belt test now says in its comment that it pins the report count; the plan's `:284` cite is `:298`.

## Tuning entry
- **2026-12-20** - blast-radius platform - 2 findings; 0 false_alarm; tuning: none (a flag-OFF identity test should include one non-String stored value for any reader whose OFF body casts).
