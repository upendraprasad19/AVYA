# Plan — Coach/app parity, Landing 2a: a coach action never reports more than it did

**Version:** v3 (2026-11-30): CONVERGED after plan review rounds 1 (2 P1, 9 P2, 4 P3) and 2 (no P0/P1, 7 P2, 4 P3, all on decisions added after round 1). Every finding was verified against the code and folded (sections 10 and 11).
**Umbrella:** OI-538. Builds the on-screen half of OI-536 (a partly applied coach action is shown as a full success); OI-536 stays OPEN until Landing 3 gives the coach the result of its last action, which its "Done when" also asks for.
**Board:** https://claude.ai/artifact/LHnXT2bocT3XvEj4kcRJKM.
**Branch / worktree:** `coach-parity-l2`. **Mode:** inline, one coordinator (decided at batch start, §4.12.7).
**Tier:** L by path (`lib/core/services/**` write services, the coach dispatcher). **Blast radius:** `account`, measured with `dart run scripts/blast_radius_from_diff.dart <paths>` on the 42 paths of the built diff (the plan expected `platform`; the record follows the measured value).
**Commit type:** `fix(coach,train)`, with two diagnose docs (section 8). No Edge Function, no migration, no schema change, so no deploy.
**Not in this plan:** Landing 2b (a coach-made multi-day template shown and scheduled as one set in Train) is its own plan; Landing 3 owns what the coach is told. Nothing here waits on either.

All `file:line` citations are at `acb0a297` (the branch base).

---

## 0. What is wrong today

Six coach actions apply a list of changes one by one: reschedule week, hotel workout, regenerate plan, switch goal, schedule template, modify for injury. All six are `destructive` (`supabase/functions/_shared/tools/{workout,plan}/*.ts`), so the user never sees the inline card for them: `chat_area.dart:146-148` sends every destructive intent to a tile, APPLY opens `ToolConfirmSheet`, and after the sheet closes the tile becomes a one-line pill `Applied: <preview>`. Three defects sit on that path, and the same class reaches two Train screens.

1. **A write that fails is reported as done.** The loop calls the write service, throws away the result and adds the day to "done".
2. **A refusal is swallowed.** Template scheduling returns "rejected" and two of the three callers ignore the reason.
3. **A partly applied action looks fully applied (OI-536).** The dispatcher returns the failures under a key (`partial_errors`) that nothing in `lib/` reads. The sheet closes without a word and the pill says `Applied`.

Two of these lose data:

- Reschedule week: when the write to the new day fails, the old day is still stamped `moved`, so the workout is on neither day (W2).
- Removing a template from a day: when restoring the workout that was there fails, its backup is deleted anyway (W11).

And one hides a change: `ToolDispatcher.execute` returns at `tool_dispatcher.dart:226` (`if (!result.success) return result;`) before the provider invalidation, the sync and the dispatched marker (`:245-291`). Any handler that changed rows and then reports a failure leaves Train showing the old rows (regenerate after its sweep, `:1311-1323`; switch goal after the profile write, `:1553-1565`).

## 1. Writers and readers (verified by reading the code, 2026-11-30)

### Writers that ignore a write result

| # | Writer | file:line | What is ignored |
|---|---|---|---|
| W1 | `_executeGenerateHotelWorkout` | `lib/features/ai_coach/services/tool_dispatcher.dart:1094-1102` | `upsertScheduled` result; the date is added to `results` regardless |
| W2 | `_executeRescheduleWeek`, move | `tool_dispatcher.dart:924-928` | destination `upsertScheduled` result; lines 931-965 then stamp the source `moved`, move the logs and resolve the completion prompt |
| W3 | `_executeRescheduleWeek`, move | `tool_dispatcher.dart:944-970` | a failed `moved` stamp adds an error (950-954) but the logs are still moved (957-958), the prompt resolved (964) and the move counted (966-970) |
| W4 | `_executeRescheduleWeek`, drop | `tool_dispatcher.dart:977-1001` | a failed `dropped` stamp adds an error but the prompt is resolved and the drop counted; a drop whose source row is missing is counted too (998-1001 run when `dropped == null`) |
| W5 | `_executeRegeneratePlanBlock` | `tool_dispatcher.dart:1230-1239` | as W1 |
| W6 | `_executeSwitchGoal` | `tool_dispatcher.dart:1479-1488` | as W1 |
| W7 | `TemplateService.assignTemplateToDate` | `lib/core/services/template_service.dart:211-215` | `upsertScheduled` result; returns `AssignTemplateOk` (224), having already written `displaced_<date>` (106-111) and going on to stamp `last_used_at` (217-222) |
| W8 | `SwapService.swapExerciseInDay` | `lib/core/services/swap_service.dart:795-799` | `upsertScheduled` result; returns a `SwapExerciseResult` |
| W9 | `SwapService.shortenDay` | `lib/core/services/swap_service.dart:913-917` | as W8, returns a `ShortenDayResult` |
| W10 | `_executeScheduleTemplate` | `tool_dispatcher.dart:1686-1689` | the `AssignTemplateResult`; a rejected day is added to `scheduled` |
| W11 | `TemplateService.unscheduleTemplateFromDate` | `template_service.dart:244-252` | `upsertScheduled` result when restoring the displaced workout; line 251 deletes the backup regardless. Sole caller: `cleanSyncTemplateSchedule` (`:284`) |

`WorkoutWriteService.upsertScheduled` (`lib/core/services/workout_write_service.dart:718-800`) returns `WriteResult.fail` in three cases: a completed day written by `WriteSource.planGenerator` (750-756), an `ifUnchangedFrom` mismatch (759-761), and any exception from the Hive put (793-798). None of the eleven writers above passes `planGenerator` or `ifUnchangedFrom`, so for them a failure is a thrown Hive error caught inside the service. That is rare, and it is exactly when a false "done" does the most damage.

**Every other `upsertScheduled(` call site in `lib/`, and why it is not in this plan** (`grep -rn "upsertScheduled(" lib/`):

| Site | Result | Why not here |
|---|---|---|
| `tool_dispatcher.dart:945`, `:984` | read | W3, W4 above (read, then ignored for the count) |
| `workout_schedule_write_service.dart:403` (`_upsertHoldRow`) | returned and checked by `holdWeek` | correct |
| `l2_custom_append_repair_migrator.dart:187` | checked | correct |
| `workout_schedule_read_service.dart:297`, `:329`, `:518`, `:575`, `:608`; `deload_evaluator.dart:188` | dropped | plan generation with `WriteSource.planGenerator`: a refusal there is the intended "leave a completed day alone", and these loops report no per-day result to anyone |
| `workout_schedule_write_service.dart:93` (`markCompleted`), `:108` (`markSkipped`); `train_provider.dart:2427` (superset save, `unawaited`) | dropped | the app's own routes, same class, not a coach/app difference and not a list apply. Filed as a new OI in this batch (minted at build, cited in the closure ledger with `terminal_state: upstream_blocked` on that OI) so the class is on the board with its sites |

`assignTemplateToDate(` callers: the coach (W10), Train SCHEDULE (R5), Template Builder (R6); `workout_schedule_service.dart:250` is a pass-through. `swapExerciseInDay(` callers: `tool_dispatcher.dart:356` and `:778`. `shortenDay(` caller: `tool_dispatcher.dart:673`.

### Readers that never see a refusal or a partial result

| # | Reader | file:line | What it shows |
|---|---|---|---|
| R1 | `executedMessageFor` / `_executedMessage` | `lib/features/ai_coach/widgets/tool_confirm_card.dart:484-533` (moved to `lib/features/ai_coach/services/executed_message.dart` by Landing 3c; the card re-exports it) | fixed text per tool; reads the result only for injury and shorten. For the six tools its only caller is the sheet (R3) |
| R2 | destructive tile pill | `lib/features/ai_coach/screens/ai_coach/destructive_intent.dart:13-20`, `114-143` | `Applied: <previewSummary>`, one line, ellipsis; reads no result |
| R3 | `ToolConfirmSheet._confirm` | `lib/features/ai_coach/widgets/tool_confirm_sheet.dart:47-68` | a snackbar on failure, and on success only for the two injury cases |
| R4 | `PendingToolIntentsNotifier.confirm` | `lib/features/ai_coach/providers/pending_tool_intents_provider.dart:66-93` | stores `executed` or `failed`; `ToolIntent` (`models/tool_intent.dart:51-89`) has no field for an outcome |
| R5 | Train SCHEDULE sheet | `lib/features/train/screens/train/schedule_template.dart:171-225` | handles `alreadyCompleted` only; a `templateMissing` day is announced as scheduled |
| R6 | Template Builder save | `lib/features/train/screens/template_builder_screen.dart:452-476` | counts `AssignTemplateOk`; zero written always says "your current Phase ends soon", a partial result says nothing |
| R7 | `AiCoachScreen.filterVisibleIntents` | `lib/features/ai_coach/screens/ai_coach/screen.dart:86-117` | hides an executed pill 2 minutes after its `intent_<id>_dispatched_at` stamp, so the only standing trace of an applied action is gone in 2 minutes |
| R8 | `ToolDispatcher.execute` | `tool_dispatcher.dart:226`, `245-291` | a failure result skips invalidation, sync and the dispatched stamp |

The six partial returns are `tool_dispatcher.dart:838-843` (injury), `1023-1027` (reschedule), `1123-1127` (hotel), `1324-1330` (regenerate), `1566-1568` (switch goal), `1713-1717` (schedule template). `grep -rn partial_errors lib/` finds only those six producers. One test reads the key: `test/ai_coach/coach_unique_exercise_names_test.dart:132`.

### Previews that name a workout that is no longer there

| # | Site | file:line | Today |
|---|---|---|---|
| P1 | `RegeneratePlanPlanner` | `lib/features/ai_coach/services/regenerate_plan_planner.dart:316` | `replacing = existing is Map && !isCompleted`, true for a `moved` / `dropped` row |
| P2 | `HotelWorkoutPlanner` | `lib/features/ai_coach/services/hotel_workout_planner.dart:154` | same |
| P3 | `ScheduleTemplatePlanner` | `lib/features/ai_coach/services/schedule_template_planner.dart:183` | `willReplace` true and "was: <name>" for a terminal row |

A `moved` row keeps the old workout's name as an audit record; the workout itself lives on the day it moved to. Showing "replaces Push Day" on that row tells the user a workout will be lost that is in fact safe on another day.

### Edits of a terminal row

`_executeSwapExercise` refuses a terminal row itself (`tool_dispatcher.dart:331-336`), and `InjurySwapPlanner` skips terminal rows when it plans (`injury_swap_planner.dart:86-89`). `SwapService.swapExerciseInDay` (`swap_service.dart:654`) and `shortenDay` (`:816`) refuse only "no row" and "completed", and `_executeShortenWorkout` (`tool_dispatcher.dart:663-681`) takes a date from the coach and has no terminal check. So the coach can shorten a row that is only an audit record, and an injury swap planned before a reschedule can still edit one.

### Dates

`upsertScheduled` keys the row by `istDateStr(date)` (`ist_date.dart:94-100`: the instant, shifted to IST). W1, W5, W6 and W10 build that instant with `DateTime.tryParse('YYYY-MM-DD')` (`tool_dispatcher.dart:1089`, `1225`, `1474`, `1680`) and W8, W9 with `DateTime.parse` (`swap_service.dart:796`, `914`): device-local midnight, which is the previous IST day on a device east of IST. The reschedule path already avoids this with `_utcDateFromIstDateStr` (`tool_dispatcher.dart:913-914`, `1909-1917`; diagnose `e8f4a3` finding 10).

## 2. Bug history (§4.1.5)

Recurrence class: **a write's result is ignored and the screen says done.** Prior instances, all read:

- `5aa251`: the chat workout card ignored `WriteResult` and showed "Logged".
- `8f3d22`: `assignTemplateToDate` returned void on a completed day; Train SCHEDULE and Template Builder announced success. That fix added `AssignTemplateResult` and wired exactly one reason (`alreadyCompleted`) into one caller. W7, W10, R5 and R6 are what it left.
- `d6b9c7` and `e8f4a3`: the terminal-row guards and the reschedule terminal stamp. `e8f4a3` added the `moved` stamp result check (W3) and stopped at recording the error; it also fixed the local-midnight date on the reschedule path only.

Because it is a recurrence, both diagnose docs use the FULL template and list these under `related_bugs:`. The known-good fix from `8f3d22` is reused: a sealed result with a reason, and every caller branches on it. What is new here is the forcing function T12 (a source sweep that fails on an `upsertScheduled` call whose result is dropped in the three files this plan fixes).

**Recorded decision that this plan keeps.** `docs/diagnoses/2026-09-18-paused-overwrite-guards-d6b9c7.md:134-146`: a hotel workout, a regenerate or a template that lands on a `moved` / `dropped` row replaces it on purpose, and "if the founder wants terminal-row confirmation prompts on those paths, that is a new decision". The app's own day swap is reset by a rebuild in the same way. This plan does not add protection for those rows. It makes the preview and the result say what happens. One consequence stays as it is: a template scheduled over a `moved` row still copies that audit row to `displaced_<date>` (`template_service.dart:106-111`), and removing the template later puts the audit row back, which is the state before the template.

**Value-semantics sweep (§4.1.5.3).** No stored value changes meaning. One result key is added (`not_applied`) beside `partial_errors`; the sweep for `partial_errors` covers `lib/`, `test/`, `integration_test/` and `supabase/functions/` (one test hit, above; the result is never sent to the server).

## 3. Decisions

- **D1. A day counts as done only when its write returned success.** Everywhere in section 1.
- **D2. Every change that was offered and not made is recorded with a reason code**, in a new result key `not_applied`: a list of `{date, reason}` plus `to` for a reschedule move. `date` is the IST day (`YYYY-MM-DD`) the preview showed the change on: the day itself for hotel, regenerate, switch goal, template and injury; the workout's ORIGINAL day for a reschedule move or drop, with `to` = the day it was going to. `partial_errors` (developer strings) stays for telemetry and for the one existing test. Reason codes, a closed set in one file:

  | code | when | words |
  |---|---|---|
  | `completed` | the day (for a move: the destination) was completed between preview and APPLY | `already completed` |
  | `rescheduled_elsewhere` | move: the destination is a `moved` / `dropped` row | `that day was changed by an earlier reschedule` |
  | `source_missing` | move or drop: the source row is gone | `no workout found on that day` |
  | `source_not_cleared` | move: the new day was written, the old day could not be stamped | `copied, but it still shows on the old day too` |
  | `write_failed` | the write service returned a failure | `could not be saved` |
  | `template_missing` | the template was deleted | `the template no longer exists` |
  | `invalid_date` | the date did not parse | `could not be changed` |
  | `swap_failed` | injury: `swapExerciseInDay` threw any other code | `could not be changed` |
  | `error` | anything else thrown | `could not be changed` |

  The injury loop maps the exception's code: `write_failed` -> `write_failed`, `workout_moved` (D5) -> `rescheduled_elsewhere`, anything else -> `swap_failed`.

  A day the user completed in between is listed (`completed`) instead of being skipped in silence (`tool_dispatcher.dart:1085-1087`, `1223-1226`, `1470-1473`, `1676-1678`): the preview offered a change for that day, and the result must account for it.
- **D3. Reschedule.**
  - Move, destination write fails (W2): record `write_failed`, and do nothing else for that move (no `moved` stamp, no log move, no prompt resolve, not counted). The workout stays on its old day.
  - Move, source stamp fails after the destination was written (W3): recorded as `source_not_cleared` and NOT counted in `moves` (every offered change is in exactly one of the two lists, so the counts in D7 never overlap). The new day was written, so the handler tells `_settle` that state changed (D6). The logs are not moved and the prompt is not resolved (the old day is still a live day that owns them). No rollback of the destination: it would be a third write on a box that has just failed one, and the outcome line names both days.
  - Drop, stamp fails (W4): record `write_failed`, prompt not resolved, not counted. Drop, source row missing: record `source_missing`, not counted.
  - A swap pair (A to B and B to A in one list) cannot come from the planner: destinations are free available days and sources are days being vacated, two disjoint sets (`reschedule_week_planner.dart:85-185`). The dispatcher's source snapshot (`tool_dispatcher.dart:858-873`) stays as the defence it is; no new guard is added for a list the planner cannot produce.
- **D4. `assignTemplateToDate` (W7)** gets a third rejection reason, `writeFailed`. On a failed write it removes the `displaced_<date>` backup only if this call wrote it (the branch at `:106-111`, that is `!isAlreadyTemplate && !alreadyBackedUp`), does not stamp `last_used_at`, and returns the rejection. **`unscheduleTemplateFromDate` (W11)** keeps the backup when the restore write fails, logs `template_unschedule_restore_failed`, and returns `false` (its return type becomes `Future<bool>`; `cleanSyncTemplateSchedule` and the pass-through wrapper compile unchanged, both discard it today and have no screen to report to).
- **D5. `swapExerciseInDay` / `shortenDay` (W8, W9)** throw their existing exception type with code `write_failed` when the write fails, and with a new code `workout_moved` when the row is terminal. The dispatcher's two message maps (`tool_dispatcher.dart:1948-1962`, `1965-1975`) get both: `Couldn't save that change. Try again.` and `That workout was moved to another day.`
- **D6. Failure means nothing changed.** One helper in the dispatcher, `_settle`, replaces the six copies of the three-way return and holds the rule once:
  - nothing done and nothing else changed: **failure**, with the reasons in user words (D9);
  - anything changed (a day written, a move made, rows swept by regenerate / switch goal, the goal written by switch goal): **success**, carrying `not_applied` when something was left out.

  "Anything else changed" is: regenerate / switch goal swept at least one row; switch goal wrote the goal; a reschedule move wrote its new day and failed to stamp the old one. When every offered day was completed between preview and APPLY and nothing else changed, the result is a failure that says so (today: a success with an empty list).

  This fixes R8 without touching `execute`: every result that changed state is a success, so invalidation, sync and the stamp run. It keeps the contract in `lib/features/ai_coach/CLAUDE.md:74` ("an empty regen whose sweep removed rows returns SUCCESS") and extends it to the loop path (swept rows, zero written: success with `count: 0, cleared: N` and the gaps listed). Switch goal with the goal written and no day written becomes a success with gaps (today a failure, so Profile and Train kept the old values on screen until the next rebuild); the telemetry event `tool_dispatch_switch_goal_failed` is still logged for it. With zero days written the `current_plan` blob is not re-spliced (`results.isNotEmpty`, `tool_dispatcher.dart:1260`, `1514`); that gate is the existing one, mirrors `generateAndScheduleFromDate`, and is not changed. A success is final: the intent is `executed`, its planner cache is cleared, and the way to finish what was left out is to ask the coach again (section 9 says so to the founder). **One existing exception stays:** injury with every swap failed and the injury saved is a failure with `profile_injury_added` (founder wording 2026-11-28; `execute` already invalidates for it, `tool_dispatcher.dart:219-224`).
- **D7. One pure function decides the outcome, one decides the words.** `lib/features/ai_coach/services/tool_outcome.dart`:
  - `ToolOutcome toolOutcomeOf(String type, Object? data)`: `applied` (length of the tool's done list: `moves`, `schedules`, `scheduled`, `swaps`), `notApplied` (parsed `not_applied`; a malformed entry is dropped, never thrown on), `hasGaps` (`notApplied.isNotEmpty`), `offered` (`applied + notApplied.length`; the two lists never share a change, D3). Called on success results only.
  - `String? toolOutcomeNote(ToolOutcome o)`: null without gaps; else `Tue 1 Dec (already completed), Thu 3 Dec (could not be saved)`; a move reads `Tue 1 Dec to Thu 3 Dec (could not be saved)`; at most three entries, then `+N more`. Day text is built from the date string with fixed English names (no clock, no locale).
  - `reasonText(code)`: the table in D2; an unknown code reads `could not be changed`.
  - `partialLine(String type, String base, ToolOutcome o)`: with `applied > 0`, `<base> in part · 2 of 5 changes had a problem` (`<base>` is the tool's existing executed text). With `applied == 0` (a success only because something else changed) the line must not read as applied: `Old plan days cleared, no new days saved` (regenerate), `Goal switched, plan not rebuilt` (switch goal), `Week not fully reshuffled` (reschedule); any other type falls back to `<base> in part`.
  - `partialPillLabel(ToolOutcome o)`: `Applied in part` with `applied > 0`, else `Changed, not finished`.
- **D8. Where the outcome shows** (all six tools: the sheet, then the pill).
  - Sheet (R3): ONE snackbar condition, `profileInjuryAdded(result) != null || _changedNoWorkout(result.data) || toolOutcomeOf(...).hasGaps`, text from `executedMessageFor`; with gaps the snackbar adds the note on a second line and stays 6 s. `executedMessageFor` (R1) returns `partialLine(...)` when the result has gaps, composed with the two existing injury suffixes; a result without gaps returns today's string, byte for byte.
  - Pill (R2): extracted from the private screen extension into a public widget `IntentTerminalPill` (`lib/features/ai_coach/widgets/intent_terminal_pill.dart`), same look for the three existing states. For an executed intent with an outcome: the D7 pill label, the note as its text, `AppColors.warn` (`lib/core/theme/colors.dart:119`), two lines.
  - The intent carries it (R4): `ToolIntent.outcomeLabel` and `ToolIntent.outcomeNote` (nullable, in `copyWith`), set by `PendingToolIntentsNotifier.confirm` on a success with gaps in the SAME state write that sets `executed` (one `copyWith`, so no frame shows a green `Applied` first). Only a success sets them and an executed intent is never retried, so a stale value cannot survive a retry (pinned by T8). They live in provider state, like `status` (gone on app restart or sign-out; nothing calls `prune()` today).
  - Lifetime (R7): `filterVisibleIntents` keeps an executed intent that has an `outcomeNote` for 30 minutes after its stamp (one constant, `kPartialPillVisibleFor`) where a plain one goes after 2. The 2-minute cut exists so a green tick does not sit beside a fresh attempt and read as its success; an amber pill is the opposite kind of message and is the only standing record of what was left out until Landing 3 tells the coach. It sits where every intent tile sits, after the last message (`chat_area.dart:132-148`), so a later card renders beside it; the bound keeps it from staying for the whole session, and no dismiss control is added.
- **D9. A total failure speaks in the same words.** `Could not move any workouts: 2026-12-01: destination not empty (completed)` becomes `Could not move any workouts. Tue 1 Dec to Wed 2 Dec (already completed)`. Same shape for hotel, regenerate and template.
- **D10. Template refusals, one wording for three routes.** `lib/core/services/template_assign_copy.dart`, pure: `TemplateAssignCopy.messages({required int scheduled, required Map<AssignTemplateRejectionReason, int> rejected})` returns the lines to show. Train SCHEDULE (R5) and Template Builder (R6) call it; the coach maps the reason to a D2 code (`alreadyCompleted` -> `completed`, `templateMissing` -> `template_missing`, `writeFailed` -> `write_failed`). Template Builder keeps its "Phase ends soon" line only when no day was attempted at all (every picked day fell outside the window).
- **D11. Previews (P1-P3):** a terminal row is not "replaced". `replacing` / `willReplace` are false and no old name is shown; the day reads as a new day.
- **D12. Dates.** One public helper `utcDateOfIstDateStr(String)` in `lib/core/utils/ist_date.dart` (the dispatcher's private `_utcDateFromIstDateStr` becomes a one-line call to it). W1, W5, W6 and W8, W9 use it for the instant they hand to the write service (none of the five does week or weekday arithmetic on it). **W10 is not changed:** `assignTemplateToDate` computes its week number as `date.difference(planStart).inDays ~/ 7 + 1` against a LOCAL-midnight plan start (`template_service.dart:113-126`, `workout_schedule_read_service.dart:1556-1557`), so a UTC-midnight instant would shift the week on a device west of UTC. That method takes a local date from all three of its routes (coach, Train SCHEDULE, Template Builder); the local-date class there is filed as its own OI in this batch, with the three call sites, and is not half-fixed for one route.
- **D13. Telemetry:** each success with gaps logs `tool_dispatch_<type>_partial` with the clipped developer strings, next to the existing `_failed` events.
- **D14. No kill switch, no ship-dark tier.** Not on the §4.6 list (payment, sync, auth, AI prompt, plan generator). The old behaviour is a false report or a lost row; there is no old path worth keeping reachable, so §4.12.4's one-round tier (which needs an OFF state that is byte-identical to today) does not apply and the plan takes the full two rounds.
- **D15. Test seam for a failing write:** `WorkoutWriteService.debugUpsertScheduledResultForTests`, a `@visibleForTesting static WriteResult? Function(DateTime date, WriteSource source)?`, read inside the per-date lock before the put; a non-null return is returned as the result and nothing is written. Null in production, like the existing `debugAfterPreMarkForTests` (`workout_write_service.dart:838`). It receives the raw `date`, so a test can also assert the instant is UTC midnight of the intended day (D12) in any process time zone. Every test that sets it clears it in `tearDown`.

## 4. Units

**A. Write results honoured (dispatcher).** A private helper `_putCoachRow({required String istDate, required Map<String, dynamic> entry})` parses with D12, calls `upsertScheduled`, and returns null or a reason code (`invalid_date` / `write_failed`) plus the developer text. W1, W5, W6 use it. W2-W4 per D3. `_notApplied(list, date, code, {to})` builds the entries. `_settle` per D6 (inputs: type, the done list and its key, `partial_errors`, `not_applied`, extra data, `changedOtherState`, the failure lead text) and D13.

**B. Write results honoured (services).** D4 in `template_service.dart`; D5 and D12 in `swap_service.dart`; D15 in `workout_write_service.dart`; D12 helper in `ist_date.dart`. `_executeScheduleTemplate` branches on the result (W10) and lists a day completed in between.

**C. Outcome shown.** `tool_outcome.dart` (D7); `executedMessageFor`; `ToolIntent.outcomeNote` + `confirm`; the sheet; `IntentTerminalPill` and its use in `destructive_intent.dart`; `filterVisibleIntents` (D8).

**D. Template refusals on the two Train routes.** `template_assign_copy.dart` (D10); `schedule_template.dart`; `template_builder_screen.dart`.

**E. Previews.** D11 in the three planners.

**F. Records.** Two diagnose docs; two new OIs minted with `sh scripts/mint_oi.sh` (the app-side dropped results of section 1; the local-midnight date handed to `assignTemplateToDate` by its three routes, D12); `docs/sot_registry.yaml` (line ranges of every touched registered file, recomputed once from the staged registry after the last code edit; a new concept `coach_tool_outcome`: writer = the dispatcher's `not_applied`, readers = `tool_outcome.dart` and its call sites, with `behavioral_test_path`); `lib/features/ai_coach/CLAUDE.md` (line 74 extended, one outcome-contract row); `lib/core/services/CLAUDE.md` (the `writeFailed` reason and the seam); `lib/features/train/CLAUDE.md:83` (the `exercise_name_unique_in_day` row names `swapExerciseInDay`: the two new codes); the registry entries that cite dispatcher lines by number in prose (`docs/sot_registry.yaml:9071`, `9084`, `9120`, `11520-11537`, `12638-12659`); `docs/architecture/functionality-flow.md` (one coach row, one Train row); OI-536 and OI-538 notes; `docs/plan-reviews/coach-parity-l2.md`; closure ledger `docs/audit/coach-parity-l2a.closure.yaml` (review findings and the out-of-scope call sites, each terminal).

## 5. What does not change

- A full success: same text, same result keys, same telemetry, the pill still hidden after 2 minutes.
- Which days a rebuild, hotel workout or template may replace (the recorded decision in section 2).
- `generateAndScheduleFromDate` and the Edit Profile rebuild.
- `ToolDispatcher.execute` itself.
- The injury total-failure wording and its invalidation exception.
- The server: no tool definition, prompt or snapshot change.
- `swapScheduledDays` / the day-swap engine (already all-or-nothing).

## 6. Tests (each new guard is mutated once, §4.4 rule 21)

| # | File | Asserts | Mutant that must redden it |
|---|---|---|---|
| T1 | `test/contracts/coach_apply_write_result_behavioral_test.dart` (new) | hotel, regenerate, switch goal through the real `ToolDispatcher.execute`: with the seam failing one date, that date is in `not_applied` as `write_failed`, absent from `schedules`, the row on disk unchanged; hotel with every date failing is a failure whose text has the day and `could not be saved`; the instant handed to the write is UTC midnight of the day | delete the `continue` after a failed `_putCoachRow` in each loop (three mutants); `DateTime.tryParse` back in the helper |
| T2 | same file, reschedule group | destination fails: source row still `planned`, logs still on the source day, prompt unresolved, `moves` empty, result a failure; source stamp fails (seam keyed on the source date): NOT in `moves`, `source_not_cleared` with `to`, logs not moved, prompt unresolved, result a success (the new day was written); drop stamp fails: not counted, prompt unresolved; drop of a missing row: `source_missing`, not counted | restore each old order (four mutants) |
| T3 | same file, "failure means nothing changed" group | regenerate with rows beyond the plan end swept and the seam failing every date: SUCCESS, `count: 0`, `cleared` > 0, gaps listed, and the dispatched stamp `intent_<id>_dispatched_at` written (proof `execute` ran its tail); switch goal with every date failing: success, goal changed on disk, gaps listed, `tool_dispatch_switch_goal_failed` still the event name in source | make `_settle` return a failure when `changedOtherState` is true and nothing was written |
| T4 | `test/contracts/template_scheduling_behavioral_test.dart` | assign, failed write: `writeFailed`, no `displaced_` key left, `last_used_at` unchanged; a backup that existed before the call survives. Unschedule, failed restore: returns false, backup still there, template row still there | return `AssignTemplateOk` regardless; delete the backup unconditionally (both methods) |
| T5 | `test/contracts/swap_shorten_write_result_test.dart` (new) | failed write: throws `write_failed`; terminal row: throws `workout_moved` and the row is byte-identical; the dispatcher maps both codes to the D5 sentences (through `execute` for shorten); injury through `execute` with two cached swaps, one onto a row that became `moved` after the preview and one whose write fails: `not_applied` holds `rescheduled_elsewhere` and `write_failed`, and with a third swap that works the result is a success with gaps | drop each check (four mutants); delete a map line; map every injury code to `swap_failed` |
| T6 | T1's file, schedule-template group | `templateMissing` day not in `scheduled`; a day completed in between listed as `completed`; all rejected is a failure whose text has the day and the reason; hotel with every offered day completed in between is a failure reading `already completed` | count a rejected result as scheduled; skip the completed day in silence again |
| T7 | `test/ai_coach/tool_outcome_test.dart` (new) | `toolOutcomeOf` for the six tools (no gaps, gaps, malformed entries); `offered` = applied + gaps (one clean move + one `source_not_cleared` reads `1 of 2`); the note (one, three, five entries; a move with `to`; unknown code); `partialLine` and `partialPillLabel` with `applied > 0` and with `applied == 0` for regenerate, switch goal, reschedule and a fallback type; `executedMessageFor` without gaps = today's exact strings for all six, with gaps = D8, injury with gaps + token keeps both | the cap; `to` dropped; the gaps branch; the `applied == 0` branch |
| T8 | `test/ai_coach/pending_intent_outcome_note_test.dart` (new) | `confirm` stores label and note on a success with gaps and null on one without (real notifier, real dispatcher, hotel + seam); a listener on the provider never sees a state with `executed` and a null note for the gapped intent; a failed-then-retried intent that then succeeds cleanly ends with a null note | never set it; set it in a second write |
| T9 | `test/ai_coach/tool_confirm_sheet_partial_test.dart` (new, modelled on `tool_confirm_sheet_injury_line_test.dart`) | the sheet shows one snackbar with line and note on gaps, none on a plain success, and for injury with gaps AND a saved token one snackbar holding both | remove the `hasGaps` clause |
| T10 | `test/ai_coach/intent_terminal_pill_test.dart` (new, widget) | executed without note: `Applied: <preview>`, ok colour, one line; with note: the stored label (`Applied in part` / `Changed, not finished`), the note, warn colour, `maxLines == 2`; dismissed / expired unchanged; source pin that `destructive_intent.dart` builds `IntentTerminalPill` | label / colour / lines |
| T11 | `test/ai_coach/dispatched_card_filter_test.dart` (existing, extended) | an executed intent 3 minutes after its stamp: hidden without a note, visible with one; 31 minutes after: hidden either way; a kept amber pill and a NEW pending destructive intent are both in the visible list | drop the `outcomeNote` clause; drop the 30-minute bound |
| T12 | `test/contracts/upsert_scheduled_result_not_dropped_test.dart` (new) | a pure function in the test, `droppedUpsertResults(source)`: for each `upsertScheduled(` it takes the statement (back to the previous `;`, `{` or `}` outside a string, comments stripped) and flags it unless the statement starts with `final <name> =`, `var <name> =`, `<name> =` or `return`, with `_` not accepted as a name. Run over `tool_dispatcher.dart`, `template_service.dart`, `swap_service.dart`: zero flagged. Negative controls on fixture strings: a bare `await x.upsertScheduled(...)`, a multi-line `await X\n.upsertScheduled(`, `final _ = await ...`, `unawaited(...)` and `if (!(await x.upsertScheduled(...)).success)` are flagged (the last on purpose: in these three files the result is bound to a name, which is what the next reader greps for); `final r = await X\n.upsertScheduled(` and `return X.upsertScheduled(` are not | the fixtures are the control; plus re-introduce one bare `await` in `swap_service.dart` |
| T13 | `test/contracts/coach_preview_terminal_row_test.dart` (new) | the three planners: a `moved` row gives `replacing == false` / `willReplace == false` and no old name; a `planned` row still gives true | drop the terminal clause (three mutants) |
| T14 | `test/contracts/template_assign_copy_test.dart` (new) | `TemplateAssignCopy.messages` for every reason alone and mixed, zero and non-zero scheduled; source pins that both Train screens call it and no longer build their own text | the wording per reason |

**Existing tests that pin what changes** (found by the round-1 reviewer's greps, re-run before the first edit together with a grep for every literal this plan changes; repointed, never loosened):

- `test/contracts/reschedule_week_terminal_row_test.dart:544` (`destination was rescheduled`), `:584` (`destination not empty (completed)`): the developer strings stay in `partial_errors`; the user text moves to D9. Each assertion is repointed to the field that still carries what it checks.
- `test/contracts/goal_target_weight_two_doors_behavioral_test.dart:300` (`Goal updated but plan regenerate failed`), `:433` (slices `_executeSwitchGoal`).
- `test/contracts/tool_dispatcher_telemetry_gaps_test.dart:161-183` and its two sibling tests (source slices of the failure branches, their comments and `tool_dispatch_*_failed` literals): the event names stay in each handler (passed to `_settle`), and the slices are repointed to where the literal now sits.
- `test/contracts/oi189_plan_end_bound_behavioral_test.dart:793`, `:944-947`, `:978` (`Nothing left to regenerate`, method-body order); `test/contracts/ai_proxy_goal_enum_parity_test.dart:131-139` (slices two handler bodies).
- `test/ai_coach/coach_unique_exercise_names_test.dart:132` (`partial_errors`, kept).
- `test/contracts/cardio_finisher_shown_pure_test.dart:282-283`, `test/ai_coach/tool_confirm_sheet_injury_line_test.dart:67` (executed strings, unchanged without gaps).
- `test/contracts/template_schedule_completed_day_test.dart` (source pins on the two Train screens).
- `test/ai_coach/dispatched_card_filter_test.dart`, `dismiss_card_terminal_state_test.dart` (the pill and the filter).

Gates that read the dispatcher's structure (`scripts/check_*` that name `tool_dispatcher.dart`) are listed with `grep -ln tool_dispatcher scripts/check_*.dart` before the first edit and run after the `_settle` change, before anything else is built on it.

## 7. Gate loop and landing

Whole-project `flutter analyze --no-fatal-infos`, `PRE_COMMIT_GATE_JOBS=1 sh scripts/pre-commit.sh` on the staged tree, the targeted tests under `TZ=Asia/Kolkata`, then commit, PR, `sh scripts/land_pr.sh <pr> --ci-only`, B-pass (`/code-review`, narrow seats one after another), folds, `sh scripts/land_pr.sh <pr>`.

## 8. Diagnose docs

- `docs/diagnoses/2026-11-30-coach-apply-write-result-ignored-7c2e91.md`: W1-W11, R5, R6, R8, the two data-loss paths, the dates. Full template; `related_bugs: [5aa251, 8f3d22, d6b9c7, e8f4a3]`. Cited by `closes-diagnose:` (the commit-msg hook validates the first id only, `scripts/commit-msg.sh:102`).
- `docs/diagnoses/2026-11-30-coach-partial-shown-as-success-b3d5f8.md`: R1-R4, R7, P1-P3 (OI-536). Full template. Validated by hand with `dart run scripts/validate_diagnose_doc.dart <path>` before the commit, and cited in the commit body.

Both ids were checked free with `grep -rl <id> docs/diagnoses`.

## 9. Device checks for the founder (after the next APK)

1. Ask the coach to reshuffle the week, and before tapping APPLY complete the workout on one of the target days: after APPLY a message names the day that was left out, and the amber "Applied in part" pill stays in the chat for 30 minutes. The coach does not yet know what was left out (Landing 3); to finish the job, ask it again.
2. Train, SCHEDULE a template on a completed day and a free day together: one line for the day that was skipped, one for the day that was scheduled.
3. Ask the coach for a hotel workout over a day it had moved earlier: the preview shows that day as a new day, with no "replaces".

## 10. Review round 1: findings and what changed

| # | Sev | Finding | Change |
|---|---|---|---|
| 1 | P1 | all six tools use the sheet and the pill, never the card; the pill is one line and gone in 2 minutes | section 0, R1, R7, D8: public pill widget with a widget test, two lines, kept past the cut; lifetime stated |
| 2 | P1 | a failure result skips invalidation, and the plan turned changed states into failures | R8, D6 ("failure means nothing changed"), T3 |
| 3 | P2 | `source_not_cleared` needs two days; the entry's `date` was undefined | D2 (`to`, date semantics, own wording), D3 (counted as moved), D7 |
| 4 | P2 | `unscheduleTemplateFromDate` drops the result and deletes the backup | W11, D4, T4 |
| 5 | P2 | local-midnight date parse | "Dates" in section 1, D12, D15, T1 |
| 6 | P2 | T12 unspecified | T12 rewritten: files named, statement rule, fixtures |
| 7 | P2 | pinned tests missing from the list | section 6 list |
| 8 | P2 | swap pair unreachable; a drop of a missing row is counted | D3 |
| 9 | P2 | regenerate: swept rows and zero written must not be a failure | D6, T3, CLAUDE.md line 74 |
| 10 | P2 | backup rule wording; a template over a terminal row still backs it up | D4, section 2 |
| 11 | P2 | `no_schedule` is false for a moved row | D5 (`workout_moved`), T5 |
| 12 | P3 | W7 line numbers | W7 |
| 13 | P3 | only the first `closes-diagnose` id is validated | section 8 |
| 14 | P3 | the sheet needs one snackbar condition | D8, T9 |
| 15 | P3 | say why ship-dark is not used | D14 |

Also from the reviewer's call-site table: every other `upsertScheduled(` site is now listed in section 1 with its reason, and the three app-side sites go to a new OI.

## 11. Review round 2: findings and what changed

No P0 or P1. Every P2 is on a decision that round 1 added.

| # | Sev | Finding | Change |
|---|---|---|---|
| 1 | P2 | a UTC-midnight instant shifts `assignTemplateToDate`'s week number west of UTC | D12: W10 not changed; the local-date class of that method is its own OI |
| 2 | P2 | the kept pill stays for the whole session and cannot be dismissed | D8: 30-minute bound, T11 |
| 3 | P2 | `source_not_cleared` was counted twice | D3 (not in `moves`), D7 (`offered`), T2, T7 |
| 4 | P2 | zero applied must not read as applied | D7 (`applied == 0` lines and pill label), D6 (the `current_plan` gate named), T7, T10 |
| 5 | P2 | status and note must be one state write | D8, T8 |
| 6 | P2 | no test for the injury loop's new outcomes | D2 (code mapping), T5 |
| 7 | P2 | T12 flags `if (!(await ...))` | T12: flagged on purpose, with a fixture |
| 8 | P3 | which D2 code the injury loop uses | D2 |
| 9 | P3 | a partial result has no retry | D6, section 9 |
| 10 | P3 | registry prose lines and `lib/features/train/CLAUDE.md:83` | section 4 F |
| 11 | P3 | every day completed in between becomes a failure | D6, T6 |

**Convergence.** Round 2 confirmed every round-1 fold against the code ("Verified true") and raised nothing on the writer table, the data-loss fixes or the reader list. Its folds remove or bound mechanisms (D12 narrowed, the pill bounded, one list per change) and add tests; none adds a new writer or reader. No third round.
