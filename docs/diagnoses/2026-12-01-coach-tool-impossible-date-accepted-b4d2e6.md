---
bug_id: b4d2e6
date: 2026-12-01
batch: coach-parity-l3d-i
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538, Landing 2b B-pass finding 16), not reported by a
  user. Nine date fields of seven coach tools checked the shape only
  (/^\d{4}-\d{2}-\d{2}$/), so the model could send an impossible day such as
  2026-02-30 and the server accepted it. In the app the day then rolled over
  silently: Dart's DateTime.parse turns 2026-02-30 into 2026-03-02 and
  2026-13-01 into 2027-01-01 (measured at build), so "reschedule the week of
  Feb 30", a hotel block or a regenerated / goal-switched plan started on a
  different day than the coach named. A shortened workout failed with "No
  scheduled workout found for 2026-02-30"; the PR timeline compared the bad
  string and could answer "no PR records found"; the nutrition history sent
  it to Postgres. The model was never told which argument was wrong.
concept: >
  One real-date rule for a tool date field. Landing 2b moved it into
  `_shared/tools/iso_date.ts` (ISO_DATE, isRealCalendarDate, REAL_DATE_MESSAGE)
  and used it for scheduleTemplate and swapWorkoutDays; logMealByText refuses
  any day but today. The other nine fields kept a shape-only regex: the same
  input meant "refused" for two tools and "accepted, rolled over" for seven.
sot_registry_entry: >
  None: the rule is server-internal and has no Hive or cloud writer/reader
  pair. Its users are listed in supabase/functions/CLAUDE.md (the
  `_shared/tools/` paragraph), updated in this commit.
writers:
  - { file: supabase/functions/_shared/tools/progress/getPRTimeline.ts, method: "schema from (24) / to (32) (read tool; the args are its own reader)", line: 24 }
  - { file: supabase/functions/_shared/tools/nutrition/getNutritionHistory.ts, method: "schema date_from / date_to (read tool; keeps its own regex messages)", line: 25 }
  - { file: supabase/functions/_shared/tools/workout/shortenWorkout.ts, method: "schema date -> intent payload.date", line: 9 }
  - { file: supabase/functions/_shared/tools/workout/rescheduleWeek.ts, method: "schema weekStart -> intent payload.weekStart; since the B-pass also a Monday (isMondayIfRealDate)", line: 17 }
  - { file: supabase/functions/_shared/tools/workout/generateHotelWorkout.ts, method: "schema startDate -> intent payload.startDate", line: 11 }
  - { file: supabase/functions/_shared/tools/plan/switchGoal.ts, method: "schema startDate -> intent payload.start_date", line: 17 }
  - { file: supabase/functions/_shared/tools/plan/regeneratePlanBlock.ts, method: "schema startDate -> intent payload.start_date", line: 28 }
  - { file: supabase/functions/_shared/tools/iso_date.ts, method: "isMondayIfRealDate / MONDAY_MESSAGE (B-pass: a week start is a Monday; a value that is not a real date passes it, so no second issue)", line: 35 }
  - { file: supabase/functions/_shared/tool-loop.ts, method: "invalidArgsDetails — the invalid_args details the model reads (first three {path, message} issues; extracted, unchanged)", line: 119 }
readers:
  - { file: supabase/functions/_shared/tools/progress/getPRTimeline.ts, method: "string compare x.day >= from / <= to", line: 95 }
  - { file: supabase/functions/_shared/tools/nutrition/getNutritionHistory.ts, method: ".gte/.lte on the date column; rangeDays", line: 131 }
  - { file: lib/features/ai_coach/services/tool_dispatcher.dart, method: "_executeShortenWorkout — payload date -> schedule_<date> key", line: 673 }
  - { file: lib/features/ai_coach/services/reschedule_week_planner.dart, method: "plan — DateTime.parse(weekStart) (rolls over) and reads seven days FROM it as the Monday", line: 63 }
  - { file: lib/features/ai_coach/services/hotel_workout_planner.dart, method: "plan — DateTime.parse(startDate) (rolls over)", line: 83 }
  - { file: lib/features/ai_coach/services/regenerate_plan_planner.dart, method: "plan — DateTime.parse(startDate) (rolls over; lib/features/ai_coach/widgets/diff_preview/switch_goal_diff.dart:94 reuses it)", line: 172 }
hive_key_prefix: none changed
hive_key_formula: "none changed (shorten reads schedule_<YYYY-MM-DD>)"
sync_methods: none changed
restore_methods: none changed
cloud_table: none written. getNutritionHistory reads daily nutrition rows by date (read only).
cloud_columns: none changed
contract_test_path: supabase/functions/_shared/tools/__tests__/date_fields_real_day_test.ts
related_bugs: [9d4e1b, c3e8b2]
recurrence: >
  A recurrence of the class "one rule, several copies" that this initiative
  exists to remove (OI-538 ruling (c)), not of a fixed bug: c3e8b2 added
  isRealCalendarDate for swapWorkoutDays, 9d4e1b (Landing 2b B-pass) made it
  the shared rule and used it for scheduleTemplate, and recorded the nine
  remaining fields for this landing. The known-good fix is applied: the
  shared rule, refine before optional.
ist_handling: >
  Unchanged. The rule checks that the string is a real calendar day; which
  IST day the app means is decided where it was before (the readers above).
cross_account_guard: >
  Not applicable: schema validation of the model's arguments, before any
  read or write.
provider_invalidations: >
  None.
telemetry_op_types: >
  None new. An impossible date is now an invalid_args tool result (the same
  path every other schema refusal takes; logged by the tool loop as before).
forbidden_patterns_checked: >
  No kill switch: a check that refuses an impossible day cannot refuse a
  real one (the test accepts a real day and a leap day for every field), and
  the declared Gemini schema is byte-identical (golden), so the model sees
  no change. The refine sits before .optional() (after it, it would run on
  undefined and refuse every omitted date: mutant M1).
proposed_fix: >
  Each of the nine fields becomes z.string().regex(ISO_DATE, <its existing
  message, else "must be YYYY-MM-DD">).refine(isRealCalendarDate, {message:
  REAL_DATE_MESSAGE}) before .optional() / .describe(). The invalid_args
  details move into an exported invalidArgsDetails (same output) so the text
  the model reads is tested directly.
regression_test_planned: >
  supabase/functions/_shared/tools/__tests__/date_fields_real_day_test.ts
  (new): per field, 2026-02-30 / 2026-13-01 / 2026-04-31 refused with the
  real-date message as the only detail; a malformed string gets the shape
  message then the real-date message (getNutritionHistory keeps
  "date_from must be YYYY-MM-DD"); a real day and 2028-02-29 accepted; an
  omitted optional date accepted; both range fields bad gives four issues of
  which the model is told the first three, in order; the declarations of the
  seven tools are byte-identical to the golden captured from main before the
  edit (_shared/testdata/tool_declarations_pre_3d_i.json).
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "Read only: the five client readers above; DateTime.parse('2026-02-30') printed 2026-03-02 and '2026-13-01' printed 2027-01-01 (dart run, 2026-12-01). No client change." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "No Hive change; an impossible date never reaches the app now." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema change." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No write changed." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "The seven tools are bundled by ai-proxy only (runToolLoop, ai-proxy/index.ts); deployed right after the merge, the version recorded in the plan-review record. deno check ai-proxy/index.ts and ai-media-proxy/index.ts: clean." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "None touched." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None touched." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: verified, evidence: "Gemini function declarations: toolToFunctionDeclaration output of the seven tools byte-identical to main's (golden test)." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "The intent payloads keep their keys and shapes; only impossible days are refused before an intent exists. An old client is unaffected." }
impact_analysis: >
  Platform tier. What a user can meet: when the coach names a day that does
  not exist, it now gets a refusal naming the field and asks or corrects
  itself, instead of the app starting a reschedule, hotel block or new plan
  on a rolled-over day. Nothing changes for a real day or an omitted one.
  The Gemini declarations are unchanged. Server only; rollback is the
  previous ai-proxy payload.
---

# A coach tool date that is not a real day was accepted

Plan and review rounds: `docs/plans/2026-12-01-coach-parity-l3d.md` (section 3d-i, appendix rounds 1-3);
record `docs/plan-reviews/coach-parity-l3d-i.md`.

## What was measured

- The nine fields (server, at `cc8100aa`): `getPRTimeline` `from`, `to`; `getNutritionHistory` `date_from`,
  `date_to`; `shortenWorkout` `date`; `rescheduleWeek` `weekStart`; `generateHotelWorkout` `startDate`;
  `switchGoal` `startDate`; `regeneratePlanBlock` `startDate`. Each was `z.string().regex(/^\d{4}-\d{2}-\d{2}$/)`.
- The client: `DateTime.parse` in three planners rolls an impossible day over (printed above); `shortenWorkout`'s
  reader builds `schedule_2026-02-30` and fails with "No scheduled workout found".
- Not measured: what Postgres answers `getNutritionHistory` for an impossible date (no query was sent to the live
  project for this); the refusal now happens before the query, so it no longer matters.

## Fix

The shared rule on each field, before `.optional()`. Zod 3 runs a refinement on a value that already failed the
regex, so a malformed string gets two issues (shape, then real day). `invalidArgsDetails` is the old inline
`issues.slice(0, 3).map(...)`, now exported and tested.

## Found here, fixed elsewhere

Plan review round 4: the Gemini declaration marks every optional field nullable (`zodToGemini.ts:30-34`), but
the tool loop validates the model's args as sent (`tool-loop.ts:536`) and `.optional()` refuses `null`, so a
`null` for any optional field of any tool is an `invalid_args` refusal. Not a date defect and not introduced
here; it is 3d-iii's (the piece that rewrites the declaration output), recorded in the plan. (Plan round 5 split it
into its own piece, 3d-iv, fixed by a pre-parse in the tool loop: diagnose `c8e1f4`.)

## B-pass (three context-blind seats on `f9583a87`)

Review `docs/reviews/coach-parity-l3d-i-bpass.md`, closure `docs/audit/coach-parity-l3d-i-bpass.closure.yaml`.
No P0/P1. Found and fixed here:
- **`rescheduleWeek.weekStart` must be a Monday** (seats A and C, measured): the description said so, nothing checked
  it, and `RescheduleWeekPlanner.plan` reads seven days FROM `weekStart` as the Monday
  (`reschedule_week_planner.dart:61-63`), so a Wednesday made a "week" across two weeks. `iso_date.ts`
  `isMondayIfRealDate` + `MONDAY_MESSAGE`, a second refine on the field; an impossible day still gets one issue.
- Tests: the regex anchors (trailing time / space, leading space), a non-leap Feb 29 both ways, `invalidArgsDetails`
  on hand-built issues (dotted path with an index, empty path, five issues cut to three).
- Records: the writer lines above corrected; the shape message of five fields changed from zod's default "Invalid" to
  "must be YYYY-MM-DD" (intended; the declarations are unchanged). The placement pin for a refine moved after
  `.optional()` with an `undefined` guard is the declarations golden (the omitted-field tests cannot tell the two
  apart), stated.

| Mutant | Tests red |
|---|---|
| N1 `ISO_DATE` unanchored | 9 |
| N2 `shortenWorkout`'s field regex unanchored | 1 |
| N3 `invalidArgsDetails` joins with "/" | 1 |
| N4 the Monday refine dropped | 1 |
| N5 Sunday instead of Monday | 3 |
| N6 the Monday check without the real-date skip (an impossible day gets two issues) | 2 |
| N7 the month clause of `isRealCalendarDate` dropped | 0: EQUIVALENT (with a two-digit month and day, an overflow always changes the year or the day too) |
| N8 the day clause dropped | 0: EQUIVALENT (an overflow always changes the month or the year); both clauses dropped is red (seat A's M12) |
| D-M `MONDAY_MESSAGE = REAL_DATE_MESSAGE` (delta seat) | 1, after the test-only fold pinning the literal text |

## Mutations (rule 21)

Script `scratchpad/l3d_i/mut.py`; each mutant applied (count checked), the new test file run, the source restored.

| # | Mutant | Result |
|---|---|---|
| M1 | `shortenWorkout`: refine moved after `.optional()` | red (omitted date refused; the golden also changes) |
| M2 | `rescheduleWeek`: refine dropped | red |
| M3 | `switchGoal`: message changed | red |
| M4 | `getNutritionHistory` `date_to`: its own regex message changed | red |
| M5 | `invalidArgsDetails`: three issues -> four | survived the first test draft (no case had more than three issues); the range test now pins the four-issue case cut to three; red |
| M6 | `getPRTimeline` `to`: refine dropped | red |

Final run: all six red, the clean file 36/36.
