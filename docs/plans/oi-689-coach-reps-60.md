# OI-689: a custom exercise's default reps cap at 60, coach and app (v2, round 1 folded)

Founder call 2026-12-15 (chat, "ok" to "Should I cap the coach at 60?"): a custom exercise's default reps use the same top as a logged set, 60 (`kLogRepsMax`, `lib/features/train/services/log_exercise_logic.dart:86`). Today the coach tool and the app's custom-exercise bounds allow 100 (number-field 3c-2d, PR 529), so an exercise can be created with a default the LOG button then refuses.

Tier L (an Edge Function changes). Execution mode: inline, one worktree (`oi-689-coach-reps-60`).

## Changes

1. `supabase/functions/_shared/tools/workout/createCustomExercise.ts:44`: `defaultReps` `.max(100)` -> `.max(60)`. The Gemini declaration carries no min/max (`parity_texts_pre_3d_iii.json` holds only type/nullable/description), so no prompt fixture changes; the description text is unchanged.
2. `lib/core/services/custom_exercise_rules.dart`: `kCustomExerciseDefaultBounds.repsMax` 100 -> 60; the doc comment drops the "gap is an OI" sentence. `kCustomRepsBoundMessage` reads the record, so it becomes `Default reps: 1 to 60, like 10 or 8-12.`
3. `lib/features/train/widgets/create_custom_exercise_sheet.dart` `CustomRepsInputFormatter`: the base digit limit 3 -> 2 (the live set row's REPS box is 2 digits, 3c-2a). A legacy longer value keeps its own digit count (unchanged rule), and any deletion is still accepted. The line `Logged sets allow up to $kLogRepsMax` stays (it is still true, and states the limit before SAVE).
4. Parity: `test/contracts/custom_exercise_bounds_parity_test.dart` gains `repsMax == kLogRepsMax`, so the custom default, the coach tool and the logged-set rule are pinned together (the tool to the record already, the record to the set rule now).
5. Tests (round 1 P2 folds: every assertion on the old bound is listed). `custom_exercise_defaults_bounds_behavioral_test.dart`: the fine list (`:36`) `'100'`/`'1-100'` -> `'60'`/`'1-60'`; the refused list (`:41`) `'101'`/`'8-101'` -> `'61'`/`'8-61'`; `:58` and `:166` `'101'` -> `'61'`; the writer stores the edge `'60'` (`:179`, `:187` `{'8-12','60'}`). Formatter (`:99-116`): 2 digits each from empty or a short value (`''`+`'123'`, `'10'`+`'0'` and `'8-12'`+`'0'` refused); a legacy `'100'` and `'8-100'` keep their own 3-digit count; `'1000'` keeps 4. New edit case: a stored `'80'` edited to `'70'` is refused (the changed field is checked against 60) and a stored `'80'` left untouched saves. `planTopReps('100')` / `planRepsPrefill('100')` stay (legacy plan readers). After the edit, `grep` `test/` for `'101'`, `'100'`, `8-120`. Deno: `createCustomExercise_test.ts` gains 60 accepted and 61 refused. Mutation (rule 21): the record at 61 (parity + behavioral red), the tool at 61 (parity red), the formatter base back to 3 (formatter red).
6. Existing rows: never bounded on read, restore or untouched edit (3c-2d `customExerciseDefaultsError` checks changed fields only), so a stored 80 or 100 survives; pre-launch every account is a testing account.
7. Docs: `docs/architecture/coach-one-rule.md` row 76 becomes 1-60 reps and row 77 (OI-689) is removed; OI-689 moves to `docs/audit/closed_issues.md` (closes-oi trailer); `docs/sot_registry.yaml` `train_number_field_bounds` text (1-60, the OI sentence dropped); `lib/features/train/CLAUDE.md` row `custom_exercise_default_bounds`; the sheet's class doc comment (round 1 nit) where it names the gap; diagnose doc. History stays as written: the 3c-2d diagnose doc and `docs/audit/number_field_3c.closure.yaml`. OI-604's text is re-read so it still holds (logSet only).

## Order (live)

The ai-proxy deploy (founder go, per-action) goes BEFORE the merge: with the EF at 60 and the app still at 100, nothing the coach sends is refused by the app; the reverse order would refuse a coach 61-100 at the client writer with `invalid_input`. Deploy via `.claude/emit_payload.js` + `deploy_via_api.js` (edge-function-deploy-rollback skill), smoke with a real user token, rollback = the previous version's payload.

## Not in scope

`logSet.ts` reps 1-100 (the coach logging a set) is OI-604, already open.
