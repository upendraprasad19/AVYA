# Gate 50 reads its forbidden patterns undecoded; the 8 hits they hid (plan v3, 2026-12-01; R1 folds [R1-Fn]; R2 converged, its P3 notes [R2-Fn])

Board: OI-538 run, task x2. Tier M (scripts + registry + one `lib/features/profile` file; not S: a gate change).
Execution: inline, one worktree `gate50-pattern-decode`, branched from `main` after Landing 3d-iii merges.

## The defect

`scripts/check_reader_manifest_complete.dart` (Gate 50) phase 1 reads every `forbidden_legacy_patterns:` entry of
`docs/sot_registry.yaml` with `_readQuoted` (~L447-467), which returns the raw text between the quotes. The registry
writes those values as YAML double-quoted strings, where a backslash is escaped as `\\`. Undecoded, `log\\['x'\\]`
compiles (`RegExp(pattern)`, ~L89) to `log\` + a one-character class, so a pattern that needs a regex escape can never
match the code it forbids. Inventory [R1-F9]: 37 `pattern:` lines = 34 brace-form entries in forbidden blocks (Gate 50
reads only `      - {` lines) + 2 block-form `pattern: |` entries (registry ~10782, ~10877, never evaluated by any
gate: stated in the diagnose) + 1 other; of the 34, the ones written with `\\` are dead today (recounted at build
time from the file, not hand-counted). Escape sequences present (R1 measured): `\.` 36, `\(` 18, `\)` 11, `\s` 14,
`\b` 5, `\[` 5, `\]` 5, `\w` 2, `\$` 1, `\{` 1, `\}` 1, `\?` 1, every one from a `\\x` pair EXCEPT four values
written with SINGLE backslashes (registry 678, 1089, 4765, 4766: `workoutBox\.put\('schedule_`, `istDateStr\(istNow\(\)\)`,
`configBox\.put\('is_pro|...`, `configBox\.get\('isPro`), invalid YAML escapes that work today only because the raw text
is a valid regex [R1-F1]. No `\"`, no `\n` / `\t`, no single-quoted values. `reason:` / `allow_files:` / `key_prefix:`
(also read by `_readQuoted`, L340) hold no backslashes, so decoding changes patterns only. `_stripComments` also strips
`//` inside string literals (can only hide a hit) [R1-F9]. Found when one of them matched the TS text `log\n` (a false positive in
Landing 3d-iii's manual). The same `_readQuoted` reads `reason:` and `allow_files:`.

Probe (a copy of the gate with the values decoded; `scratchpad/gate_unescape/probe_gate.dart`, at 9d75edca): 8
FAIL blocks (8 patterns), H1-H8 below. (v1 listed 7: the eighth line was prefixed by build-hook output and a `^FAIL`
grep missed it; R1-F2 found it by reading the code.) Investigation (read-only, report `scratchpad/gate50/inv_report.md`, claims
spot-checked: `home_screen.dart:669-671`, `workout_write_service.dart:1383-1403`, `nutrition_provider.dart:1764`):

| # | Pattern | Hit | Verdict | Action |
|---|---|---|---|---|
| H1 | `\bwaterMl\s*[><=!]=?\s*3000\b\|...` | `lib/features/profile/screens/profile/daily_completion.dart:23` `waterDone = waterMl >= 3000` | **REAL**: the Profile daily-goals water dot ignores the user's water target (2500-4000 ml computed, or an override) while Home (`home_screen.dart:669-671`), the hydration card and the history judge against `waterTargetProvider`. Missed site of diagnose `11bcfb` (2026-05-04, "4 hardcoded 3000 sites") | Fix: watch `waterTargetProvider`, compare `waterMl >= target` (Home's rule; no new constant). Diagnose (recurrence of 11bcfb), behavioural widget test |
| H2 | `\[.sets_completed.\]\s*=` | `edit_workout_log_sheet.dart:1058..` | allowed: `WorkoutWriteService.editLog` maps `sets_completed` -> `set_number` (1383-1386) and recomputes from `sets` (1441-1469) | `allow_files` + reason |
| H3 | `\[.sets_detail.\]\s*=` | edit sheet 1131; `logging_type_repair_migrator.dart:309,424` | allowed: `editLog` maps `sets_detail` -> `sets` (1387-1403); the migrator repairs an existing `sets_detail` in step with `sets` | `allow_files` + reason (both files) |
| H4 | `log\['best_single_set_reps'\]` | `train_provider.dart:2507` | stale premise: the edit sheet writes it (1132) from the same set rows; the reader uses the per-set max first | retire the `reps` pattern (a legitimate fallback reader exists) with a dated note; KEEP the `best_single_set_duration` pattern (no hit; still a cheap repo-wide guard: readers use `bestPerSetDuration`) with its reason corrected to "written only by the edit sheet; read the per-set helper" [R2-F1] |
| H5 | `SubscriptionService\.instance\.isPro\(\)\s*\?\s\|isPro\s*==\s*true\b` | `streak_freeze_clamp_migrator.dart:82` | allowed: a one-shot migrator in a service, not a widget build | `allow_files` + reason |
| H6 | `WorkoutScheduleService\.instance\.(generate\|getSchedule\|...)` | 8 files (onboarding_provider, home_screen, edit_profile_screen, ai_snapshot_builder, train screen, train_provider, workout_completion_bookkeeping, auth_session_bootstrapper) | the class is a `@Deprecated` shim that forwards to the split services (behaviour identical); the pattern's job is to stop NEW callers, which nothing does today (Gate 47 checks the split exists, not callers) | `allow_files` listing today's callers + reason; the caller migration and the shim deletion get an OI (the shim's header leaves it to later work: an intention with no tracker) |
| H7 | `...instance\.(swapExerciseInDay\|shortenDay)` | `tool_dispatcher.dart:357,681,801` | same | same |
| H8 [R1-F2] | `nutritionBox\.delete\(` (registry ~982) | `lib/core/services/sync/sync_nutrition.dart:866` `await _hive.nutritionBox.delete(oldKey)` in the slot-sync merge loop (replaces a slot's old keys with the one merged row; the merged row holds the union, so no item is lost) | allowed: the pattern guards USER deletes (audit row + UNDO through `deleteLog`); a sync merge is not a user delete and must not create an UNDO or an audit row | `allow_files` + reason (the slot-sync merge, diagnose a6c4e2 lineage); confirm at build that the merge cannot drop an unsynced item (read the loop + its test) |

Note for H6: the probe's matches include prefix matches (`getScheduleForDate` matches `getSchedule`): the allow-list
names the files the decoded pattern hits, not a hand count.

## Changes

1. **Shared lib [R1-F3, R1-F4]:** new `scripts/forbidden_patterns_lib.dart` (no `check_` prefix, no `exit`):
   `decodeYamlDoubleQuoted(raw)` (`\\` -> `\`, `\"` -> `"`; any other escape -> a thrown `FormatException` naming it),
   `extractForbiddenPatterns(registryText)` -> entries {pattern, reason, allowFiles, line} for every `      - {` entry in
   a `forbidden_legacy_patterns:` block, and `compileForbidden(entry)` (a regex compile error THROWS: no
   `RegExp.escape` fallback). **The four single-backslash registry values (678, 1089, 4765, 4766) are rewritten to
   `\\` in the same commit [R1-F1]**, so they decode to exactly today's regex, and the decoder stays strict on the
   real registry. Gate 50 (`check_reader_manifest_complete.dart`) phase 1 uses the lib; a thrown decode / compile
   error is exit 1 naming the registry line.
2. **Gate 8 [R1-F3]:** `scripts/check_naming_audit.dart` (L53-59) and its mirror `test/contracts/naming_audit_test.dart`
   (L47-59) read the same patterns undecoded with their own regex (`{ pattern, reason }` entries only, so entries with
   `allow_files` are skipped; invalid regex = WARN + continue; `lib/` only; whole-file `_allowedPathFragments`). Both
   move to the shared lib: decoded, every entry (honouring `allow_files`), compile errors fail. Gate 8's own scan scope
   (`lib/`, comment-line skip) and `_allowedPathFragments` stay as they are (not widened). Both gates then agree on the
   real tree (the same allow-lists make both green). `check_naming_conventions.dart` does not read these patterns
   (R1 checked).
3. **Registry:** H2, H3, H5, H6, H7, H8 `allow_files` (with the reason extended; H6/H7's reason states the residual:
   a new caller inside an allow-listed file is not caught, the migration OI removes the entries [R1-F7]; H3's reason
   notes `workout_repository.dart:774` `saveWorkoutLog` writes `'sets_completed'` in a map literal the regex does not
   match [R1-F6]); H4 the `reps` pattern retired and the `duration` reason corrected [R2-F1] (a dated
   comment line explains why; the pins in `load_all_exercise_prs_per_set_semantic_test.dart:214-220` check absence in
   `workout_repository.dart` only and stay valid).
4. **H1 fix** in `daily_completion.dart` (one file); `daily_completion.dart` added to the `3000` source-grep file list in
   `test/contracts/water_target_writer_to_reader_test.dart` (~90-103) [R1-F5]. Reviewed and out of scope:
   `rest_day_sheet.dart:57` static copy "Drink at least 3L of water" (advice text, not a target comparison).
   **H6/H7 shim check at build [R1-F7]:** diff the named-parameter defaults of each forwarded method
   (`generateAndSchedule*`, `markCompleted`, ...) against the split service before calling it behaviour-identical.
5. **Tests:**
   - Gate (rule 24: Gate 50's ledger entry (`gate_test_ledger.yaml` ~787) is `grandfathered: 2026-08-10`; this batch
     moves it to `mutation_proven: true` (precedent: ledger ~20) with `evidence:` naming the mutants and red counts,
     `test_path:` `test/scripts/forbidden_patterns_lib_test.dart`, which contains the literal
     `check_reader_manifest_complete` and a red-path assertion (`violations, isNotEmpty` / `exitCode, 1`)) [R1-F4]:
     unit tests on the lib with a fixture registry: `log\\['x'\\]` matches `log['x']` and not `log\n`; an unknown escape fails;
     a bad regex fails; and an end-to-end case over the REAL registry (read through the lib, no subprocess): every decoded pattern
     compiles, and each
     pattern of a small table matches a real sample of the code it forbids (so a parser regression reddens).
   - H1: widget test (override 3500 + 3000 drunk -> not done; target 2500 + 2600 -> done; signed out `<anon>` ->
     the 2500 floor, as Home) through the real provider.
6. **Records:** diagnose for the gate (it also records [R2-F2]: Gate 8's regex accepted only `{ pattern, reason }`, so the
   `allow_files` entries (registry ~981, 982, 8461, 9381) were invisible to it, and Gate 8 + its mirror skip a bad regex;
   recurrence class "a gate that never fired": `feedback_verify_gate_fires...`),
   diagnose for H1 (recurrence of 11bcfb; records the open-question answer: no current writer makes `sets: []` with a filled
   `sets_detail`, stale legacy only, `perSetList` guards it, `workout_read_service.dart:198-205` [R1-F6]), SoT `water_target` readers + the daily_completion reader, the
   `nutrition_provider.dart:1764` comment ("All 4 ... sites") corrected, OI for the shim migration (mint), plan-review
   record, closure ledger (8 hits + the gate + the parsers), B-pass.

## Mutants

Decoder dropped; `\\` decoded but not `\"`; unknown escape passes; regex-error fallback restored; one allow_files entry
removed (Gate 50 AND Gate 8 must redden on the real tree); Gate 8 back to its own regex (skips allow_files entries);
one of the four rewritten registry values back to single backslashes (strict decode reddens); H1 back to 3000; H1
compares `>` instead of `>=`.

## Answered question (R1-F6)

The `log['sets'] ?? log['sets_detail']` reads (`edit_workout_log_sheet.dart:870`, `workout_receipt_card.dart:438`,
`exercise_preview_sheet.dart:173`): no current writer produces `sets: []` with a filled `sets_detail` (the sheet's
`sets_detail` is translated by `editLog`; `logExercise` / `moveExerciseLogs` strip it; restore writes `sets` only; the
migrator repairs in step). Not a defect; recorded in the diagnose.
