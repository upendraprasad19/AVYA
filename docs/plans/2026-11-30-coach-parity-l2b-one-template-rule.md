# Landing 2b: a template is one day, for the coach and for Train (OI-538 item 6)

Status: v3, CONVERGED (two context-blind review rounds folded, sections 7 and 8; round 2: 0 P0, 0 P1). Branch `coach-parity-l2b`, base `main` after PR #373.
Tier: L (Edge Function tool schema changes). Execution mode: inline, one worktree.

## 0. What was found (measured)

OI-538 item (6) said: "A coach multi-day template appears in Train as separate `<name> - <day>`
templates; Train schedules one day, the coach schedules the whole group from any one id."

Probe run 2026-11-30 between 23:03 and 23:14 IST at `d33fa266` (temporary test, real `WorkoutRepository.createTemplate`,
real `ScheduleTemplatePlanner`, real `SyncService.restoreWorkoutTemplatesForTest`; deleted after):

| Step | Result |
|---|---|
| `createTemplate(name: 'PPL', days: Push, Pull, Legs)`; list the box | `PPL - Pull, PPL - Push, PPL - Legs` (key order = random UUID order, not the coach's order) |
| plan(seed = Push id, 3 dates) before any restore | `Push, Pull, Legs` (the group fan-out works) |
| one template restore with the cloud's own rows | `group_id` is `null` on all three rows |
| plan(same seed, same dates) after the restore | `PPL - Push, PPL - Push, PPL - Push` (one day on every date) |
| `createTemplate(name: 'PPL', ...)` again after the restore | accepted: six templates, three names twice |

Why: `group_id`, `group_day_index`, `group_total_days`, `group_name`, `day_name` are written only by
`WorkoutRepository.createTemplate` (`workout_repository.dart:1778-1782` at `d33fa266`). The push
(`sync_workout.dart` `_syncWorkoutTemplates` `headerPayload`) sends `id, user_id, name, workout_type,
source, is_active, created_at, last_used_at`. The restore (`_restoreWorkoutTemplates`, every launch)
REPLACES the local row with a map built from the cloud columns. The cloud table has no group column
(live `information_schema`, 2026-11-30: `id, user_id, name, description, workout_type,
estimated_duration_mins, source, is_active, created_at, last_used_at, deleted_at`).

So the "group" lives from the APPLY that created it until the next template restore (next launch, or
a background restore). After that:
- W1. The coach's `scheduleTemplate` puts ONE day on every date, while its tool text
  (`scheduleTemplate.ts`) tells the model that any day's id resolves the whole group.
- W2. The duplicate-name guard of `createTemplate` (a scan for the same `group_id`) no longer sees the
  first set, so the coach can create it again. The cloud has `UNIQUE (user_id, name)` (live
  `pg_constraint` `workout_templates_user_id_name_key`, 2026-11-30), and the push upserts on `id`, so
  the second set's rows are refused (23505) on every pass. Read from the constraint, not run.
- W3. The Template Builder has no name guard at all (`template_builder_screen.dart` `_saveTemplate`),
  so two templates with one name can be made by hand with the same cloud result. Read, not run.
- W4. `createTemplate` writes with a raw `box.put` (`workout_repository.dart:1792`), not through
  `WorkoutWriteService.upsertTemplate` (the registered writer of `workout_templates`): no
  `updated_at`, no `source`, no per-template lock.
- W5. Train lists templates in box order (`TemplatesNotifier.build`), which since OI-252 is UUID
  order: a coach set is shown out of order and mixed in with other templates.

Bug history (CLAUDE.md 4.1.5): `5a36ad` (2026-05-08, templates not deduped, UNIQUE added),
`f4a8c2` / OI-252 (stable template identity), `f1c6b4` (restore write-if-changed). W1/W2 are the
recurrence class "a local-only field read as if it were durable" (restore completeness, Test #12.8).
Not a recurrence of a fixed bug: no earlier diagnose covers the group fields.

## 1. Decision D1: a template is ONE day everywhere; the hidden group is removed

The app's own rule (Train SCHEDULE, Template Builder, `assignTemplateToDate`) is: one template is one
workout, put on a date. The coach's `createCustomTemplate` text already says each day "becomes its own
template entry the user can schedule independently". The group fan-out is a second rule that only the
coach has, and it does not survive a restore. Per the founder's standing rule (coach and app follow
one rule; a second copy is a defect) the coach adopts the app's rule:

- `scheduleTemplate` names a template FOR EACH date (`assignments: [{templateId, date}]`). One
  confirm still schedules a whole split, and the preview lists date -> template. Nothing is resolved
  behind the model's back.
- The five group fields are no longer written or read.

Not chosen, recorded for the founder: keep sets and show them in Train as one card with a
whole-set SCHEDULE. That needs four new cloud columns (a schema migration), push + restore of them, a
set card and a set scheduling sheet in Train, and a way to build a set by hand. It can be added on top
of this landing; nothing here blocks it.

## 2. Changes

### U1. Planner: pairs, not a seed (`lib/features/ai_coach/services/schedule_template_planner.dart`)
- New pure `scheduleTemplatePairsOf(Map payload)` -> `List<({String date, String templateId})>`:
  new shape `assignments: [{template_id, date}]`; old shape `{template_id, dates}` (an older server,
  a replayed intent) = that template on each date. An entry is dropped when its date does not match
  `^\d{4}-\d{2}-\d{2}$` or does not parse (`utcDateOfIstDateStr`), or its id is not a non-empty
  string; a date that appears twice keeps its FIRST pair (two writes to one date would report two
  days and leave one). The dropped count is logged (`schedule_template_pairs_dropped`) AND carried
  on the result (`droppedCount`) so the preview says so (round 2 F6).
- `plan({required List<({String date, String templateId})> pairs})`: each pair resolves its own
  template by id. `_findTemplateById` now accepts only a row that IS a template (`type ==
  'template'`, or a `tmpl_` key for the older rows that lack the field): today any Map under the
  given key counts, so with up to 14 model-supplied ids a `schedule_<date>` key would pass
  (round 1 F10). A pair whose template is not in the library is a display row with `willSkip: true,
  skipReason: 'template_missing'`; a pair whose date is before IST today is `skipReason: 'past'`
  (Train's picker cannot select a past day; the coach route had no such rule, round 1 F15). Neither
  is in the cached assignments (as a completed day is today). No group lookup. A date past
  `plan_end` is scheduled, as on Train SCHEDULE (only the Builder clamps): unchanged, stated.
- `ScheduleTemplateResult`: `groupName` / `totalDaysInGroup` -> `title` (the template's name when
  every pair names one template, else `N templates`) and `templateCount`; new
  `skipMissingCount`, `skipPastCount`, `droppedCount`. When every pair names a missing template the
  title is `N templates` (there is no name to show, round 2 F11). Row `templateName` = the template's own `name`; `dayName`
  removed. New `nothingToScheduleText` (pure, from the three skip counts), used by the dispatcher.
- Terminal-row rule from 2a (`b3d5f8`) unchanged.

### U2. Preview (`widgets/diff_preview/schedule_template_diff.dart`)
- Reads the pairs through `scheduleTemplatePairsOf`; an empty list shows
  `This schedule request is not readable. Ask the coach again.` The plan is cached in EVERY case
  (also with zero rows), so APPLY answers with `nothingToScheduleText` (which carries that same
  sentence for the unreadable case) and not with "Open the diff preview first" (round 2 F11).
- Header line `N entries could not be read and were left out` when `droppedCount > 0`.
- Header: `title`, then `N of M dates will be scheduled`; lines for completed, missing-template and
  past rows. Row: weekday + date + that row's template name. The row badge and subtitle follow
  `skipReason`: `SKIP (DONE)` / `completed: <name>` only for a completed day, `NOT FOUND` /
  `this template is no longer in your library` for a missing template, `PAST` / `this day has
  passed` for a past date (today every skipped row says DONE, round 1 F4).
- Dispatcher `_executeScheduleTemplate`: the empty-list failure reads the cached plan's
  `nothingToScheduleText` BEFORE `clearCache` (today it always says every date was already
  completed, F4); the unreachable `scheduled.isEmpty && notApplied.isEmpty` guard goes (2a code
  review, seat A F4). The past rule is re-checked per pair at APPLY (an intent lives an hour: a
  23:50 preview for today, applied after midnight, would write a past planned row, which the streak
  reckon debits): a past pair is a gap with the new code `NotAppliedReason.past` (`that day has
  passed`), in `tool_outcome.dart`'s one table (round 2 F5).

### U3. One writer and one name rule for creating templates
- New `lib/core/services/template_names.dart`: `TemplateNames.takenBy(name, {String? exceptId})` ->
  the id of a template row holding that name, else null (reads `workoutBox`, `type == 'template'`),
  and `TemplateNames.alreadyExistsMessage(name)` = `A template called "<name>" already exists in
  your library.` (the coach's existing sentence, `tool_dispatcher.dart:1652`). "The same name" is
  the app's existing rule for a created name, `exerciseDuplicateKey`
  (`lib/core/utils/exercise_name_identity.dart`: case, spacing, curly apostrophes), not a new
  normaliser (round 1 F11). Stricter than the cloud's exact-text constraint on purpose.
- `WorkoutRepository.createTemplate`:
  - ONE pure step builds the rows this call will write (`plannedTemplateRows`: the existing skip rule
    for a day with no valid exercise, `Day N` for a missing or blank `dayName`, and the bare name
    ONLY when the INPUT `days` list has exactly one entry: today's rule is `days.length == 1`, so a
    three-day call with two empty days still saves `PPL - Push`, round 2 F2); the name check and the write loop both walk THAT list, so they cannot
    disagree (round 1 F6, the OI-358 pre-pass has the same rule);
  - the group-id scan is replaced by a name check over that list BEFORE the first write (each name
    against the library and against the others); `duplicate_name` names the taken name;
  - each row is written through `WorkoutWriteService.upsertTemplate(source: WriteSource.aiCoach)`
    (the enum has no `aiCoachTool`, F3); a failed write deletes the rows already written by this
    call (`deleteTemplate`) and throws `write_failed`. `deleteTemplate` queues a cloud tombstone
    also for a row that was never pushed; migration 146 makes that insert a renamed, inactive row,
    so the name stays free (F7; accepted, the queue is asserted in T3);
  - `source` and `updated_at` are local-only (the push sends `source: 'user'`, the restore writes
    `cloud_restore`), so they are asserted only before a restore;
  - `created_at` = one base stamp + `i` ms per day, in the write service's own stamp convention, so
    the days sort in the coach's order;
  - no `group_*` / `day_name` fields; returns `List<({String id, String name})>`.
- Dispatcher `_executeCreateCustomTemplate`: result data `{name, days_count, templates: [{id, name}]}`
  (`template_group_id` removed; no reader, grep). Message for `duplicate_name` is
  `TemplateNames.alreadyExistsMessage(<taken name>)`. The handler keeps its `on
  CreateTemplateException catch (e) {` window, the generic catch and the op type
  `tool_dispatch_create_custom_template_validation_failed` (source-grepped by
  `tool_dispatcher_telemetry_gaps_test.dart:196-240`).
- Template Builder `_saveTemplate`: BEFORE `_isSaving = true`, and only for a create or an edit
  whose name key changed (`exerciseDuplicateKey(new) != exerciseDuplicateKey(original)`; the
  original is `editData['templateData']['name']`, kept in a field at `initState`, not re-read from
  Hive: the existing widget test pumps the Builder with a row that is not in Hive, round 2 F7):
  `TemplateNames.takenBy(name, exceptId: _editingTemplateId)`; taken -> snackbar
  `alreadyExistsMessage(name)` and return. An edit that keeps its name always saves, also when a
  duplicate of it already exists from before this landing (round 1 F5). Known and accepted: a
  case-only rename (`ppl` -> `PPL`) has an unchanged key and is not checked.
- `createTemplate` keeps minting ids with `newTemplateKey()` and its doc comment keeps naming
  `saveTemplate`: `workout_templates_writer_to_reader_test.dart:38-55` source-greps both strings in
  `workout_repository.dart` (round 2 F4); repointed, never loosened, if the comment moves.

### U4. One library order (`lib/core/services/template_names.dart` `templatesInLibraryOrder`)
- `templatesInLibraryOrder(Iterable rows)`: ASCENDING by `created_at` (`DateTime.tryParse`,
  unparseable last), then name; the oldest template is first and a new one is added at the end. Used by `TemplatesNotifier.build` (Train) AND `AiSnapshotBuilder._readSavedTemplates`
  (what the model reads; today both are UUID order, round 1 F13). A coach split is shown together,
  in its order, on both.
- Stated limit: three `created_at` spellings exist: `upsertTemplate` (IST wall time with a `Z`),
  today's `createTemplate` (device-local, no zone) and the restore (the cloud's own string). All
  parse; a row written before this landing by `createTemplate` can sort up to the device's UTC
  offset away from its true place (on an IST device the two conventions agree after a restore; on
  another zone the shift stays). And a split created BEFORE this landing has ONE shared stamp on all
  its days (`workout_repository.dart:1745`), which the restore keeps: its days stay together but in
  name order, not day order, for good (round 2 F1). Only a split created after this landing is in
  the coach's order. U3 writes coach rows in `upsertTemplate`'s convention.
  The restore keeps `created_at`, `upsertTemplate` keeps a passed `created_at`, and the push sends
  it (read at `d33fa266`: `workout_write_service.dart:1661-1664`, `sync_workout.dart:1783-1784`,
  `:2132`), so the per-day +i ms reach the cloud and come back.
- `saved_templates[].days_count` is `assigned_days.length`, else 1: unchanged; the new tool text does
  not mention it.

### U5. Server (`supabase/functions/_shared/tools/plan/`)
- `scheduleTemplate.ts`: args `assignments: [{templateId, date}]`, 1-14, dates unique (zod
  `superRefine`); description rewritten (each date names its template; a split saved by
  `createCustomTemplate` is N templates named `<split> - <day>` in `snapshot.saved_templates`; today
  or later; each date once; no "group"). The sentence `Saved! Want me to schedule it for
  Mon/Wed/Fri?` stays in it VERBATIM: `write_claim_prompt.ts` rewrites that exact sentence
  (`TEMPLATE_OLD_EXAMPLE`, `:212`, `:250-258`) and two Deno tests pin it
  (`write_claim_prompt_test.ts:167`, `tool-loop_write_claim_note_test.ts:98-109`), round 1 F1.
  Intent payload `{assignments: [{template_id, date}]}`; `previewSummary` counts dates.
- `createCustomTemplate.ts`: the tool description AND the field descriptions (`name`, lines 41-42:
  "Template group name ..."; `days`, lines 51-52) say each day is saved as its own template named
  `<name> - <dayName>` and is scheduled by its own id; the word `group` leaves the file
  (round 2 F10).
- `write_claim_prompt.ts`: not changed (it depends on the description sentence above, not the args).
- Deno tests: `scheduleTemplate_test.ts` rewritten for the new shape (valid, 14 max, empty, 15,
  bad date, duplicate date, intent payload shape); registry tests unchanged (tool name and tier stay).
- Rollout: merge the client first (it reads both payload shapes), then deploy `ai-proxy`. An OLD
  client build against the new server shows `Could not compute schedule` in the preview and APPLY
  refuses: no write. A NEW client against the OLD server gets the old payload: that template on
  every date, shown as such in the preview, while the old tool text still promises a fan-out; so the
  deploy follows the merge at once (F9). Stated for the founder's device check (needs a build from
  the merged `main`).

### U6. Removal
- `group_id`, `group_day_index`, `group_total_days`, `group_name`, `day_name`: zero writers and
  zero readers under `lib/` and `supabase/functions/` after U1/U3 (grep in the test T9).
  Rows that already carry them keep them until the next restore drops them; nothing reads them.

## 3. Not in this landing (filed, with the reason)
- Every Builder save first unschedules that template from today to `plan_end`
  (`cleanSyncTemplateSchedule`; completed and `moved` rows are left), then re-applies only the
  weekday pattern in `assigned_days`; days put there by SCHEDULE or by the coach are removed, and
  after a restore `assigned_days` itself is gone (not a cloud column). Also: `createTemplate` stamps
  `assigned_days: [weekday]` on a day without scheduling it, so opening and saving such a template
  in the Builder schedules four weeks of that weekday. The same for templates from either route, so
  not a coach/app difference; it needs a product decision. New OI (read from the code; the service
  half is probed at build before the OI is filed).
- Template sets shown as one card in Train (section 1).
- Residue of the name rule, stated: it reads this device's library. A template with the same name
  made on ANOTHER device and not yet restored here is not seen, and the cloud then refuses the
  second one's push on every pass (the pre-existing cloud behaviour, W2/W3; round 2 F8). Noted on
  the new OI.
- OI-544 (local-midnight date into `assignTemplateToDate`) stays as filed.

## 4. Tests (each new one mutated once; table in the diagnose doc)
- T1 `test/contracts/coach_template_one_rule_behavioral_test.dart` (Hive, real services):
  a. create a 3-day split, restore with the cloud's rows, schedule with three pairs -> three
     different templates on the three dates (pre-fix: one day three times);
  b. the same pairs BEFORE a restore give the same result (no dependence on local-only fields);
  c. old payload `{template_id, dates}` -> that template on every date;
  d. a pair naming a deleted template is a `template_missing` row, not scheduled, the others are;
     a pair whose id is a `schedule_<date>` key is `template_missing` too;
  e. a repeated date keeps the first pair; a past date is a `past` row;
  f. 14 pairs naming 14 templates all land; every pair missing -> APPLY fails with
     `nothingToScheduleText` (not "already completed").
- T2 same file: create twice with one name -> `duplicate_name`, also after a restore (pre-fix:
  accepted); a split whose day name collides with a hand-made template -> refused before any write;
  two days with one name inside one call -> refused; a day with no valid exercise does not refuse
  the call for its name; a blank `dayName` is `Day N`; a three-day call with two empty days saves
  `PPL - <day>`, not `PPL`. Through the dispatcher (`run(intent)` as in
  `coach_unique_exercise_names_test.dart:141-165`): a duplicate gives
  `TemplateNames.alreadyExistsMessage(<taken name>)` and a success carries
  `{name, days_count, templates: [{id, name}]}` (round 2 F9).
- T3 same file: every created row has `source`, `updated_at`, no `group_*` key; `created_at`
  strictly increasing in day order (asserted before a restore); a forced write failure on day 2
  leaves no row of that call and the pending-delete queue holds exactly the rolled-back ids.
  (Test seam on `upsertTemplate`: `debugUpsertTemplateResultForTests`, the 2a pattern.)
- T4 `test/train/templates_order_test.dart`: `templatesInLibraryOrder` table (no-zone, `Z` and
  `+00:00` with microseconds mixed; unparseable last; an equal stamp falls to the name: the
  pre-landing split case); `TemplatesNotifier` returns a split created by U3 in day order; the
  snapshot's `saved_templates` (through the builder's public entry if the existing snapshot test
  harness allows, else a source pin that `_readSavedTemplates` calls `templatesInLibraryOrder`,
  recorded as presence only) is in the same order.
- T5 `test/train/template_builder_name_guard_test.dart` (widget): saving a new template under a taken
  name shows the sentence, writes nothing and leaves SAVE usable; editing a template under its own
  name saves, also when another row already has that name and when the pumped row is not in Hive;
  renaming onto a taken name is refused.
  If the Builder cannot be pumped in a widget test (PRO gate, router), the decision is extracted to
  a pure `templateNameBlocksSave(...)` and tested there, with a source pin that `_saveTemplate`
  calls it before `_isSaving = true`.
- T6 `test/ai_coach/schedule_template_diff_pairs_test.dart` (widget): header and rows for a
  two-template preview; unreadable payload line.
- T7 `test/ai_coach/schedule_template_pairs_test.dart` (pure): `scheduleTemplatePairsOf` table (new
  shape, old shape, empty list, bad date, unparseable date, empty id, repeated date).
- T8 Deno `scheduleTemplate_test.ts`; `write_claim_prompt_test.ts` and
  `tool-loop_write_claim_note_test.ts` stay green unchanged (they pin the kept sentence).
- T9 `test/contracts/template_group_fields_removed_test.dart`: no `group_id` / `group_day_index` /
  `group_total_days` / `group_name` under `lib/` and `supabase/functions/` (presence only), and the
  two tool FILES (`scheduleTemplate.ts`, `createCustomTemplate.ts`, whole text, any case) do not
  contain `group`. It REPLACES the test in
  `test/contracts/workout_templates_writer_to_reader_test.dart:57-67`, which today requires the
  group fields in the writer's source (round 1 F2). Registry: `presence_only: true` with the reason.
- Existing tests that construct `ScheduleTemplateResult` or call `ScheduleTemplatePlanner.plan`:
  `coach_apply_write_result_behavioral_test.dart:415-423`, `coach_preview_terminal_row_test.dart:133`
  (the only two, `git grep` at `d33fa266`): repointed. Re-run unchanged:
  `exercise_name_unique_in_day_behavioral_test.dart:750-775` and
  `coach_unique_exercise_names_test.dart:141-165` (they call `createTemplate` and drop its return).
- Gate 19 (`check_hive_map_field_drift.dart`) is run on the new planner and `template_names.dart`;
  the stale baseline entries for `group_id` / `group_day_index` are tolerated by that gate.
- Mutants (each applied once, a compile error is not a kill): a group lookup put back in the planner
  (T1a only: before a restore no row carries group fields any more, so T1b cannot see it); the APPLY
  past re-check removed; the bare-name rule keyed on written rows; the name check deleted, and its skip rule changed to check every day (T2); one
  `created_at` for every day (T3); the rollback delete removed (T3); sort by name only (T4); the
  first-pair rule dropped (T1e, T7); the `type == 'template'` filter removed (T1d); the past rule
  removed (T1e); the builder guard moved after the write (T5); badge by `willSkip` only (T6).

## 5. Records
Diagnose doc (full template; id checked free at build), SoT registry (`workout_templates`: the
group fields leave `fields_read`, the cloud `columns` list (which names columns the cloud never
had), `class_constraints` and the prose, lines 5184 / 5242 / 5252 / 5325 / 5341 at `d33fa266`; new
concept `coach_schedule_template_pairs` with T1 as its `behavioral_test_path`),
`docs/architecture/sync.md:90`, `lib/features/ai_coach/CLAUDE.md`,
`lib/features/train/CLAUDE.md` (`workout_templates` row), `supabase/functions/CLAUDE.md` if it cites
the args, `docs/architecture/ai.md`, `functionality-flow.md`, OI-538 note, plan-review record,
closure yaml, B-pass review file.

## 6. Founder checks (device, after a build from merged `main` and the deploy)
- Ask the coach for a 3-day split, apply it, close and reopen the app, then ask it to schedule the
  split on three days next week: the preview lists a different day on each date, and Train shows them.
- Train > MY TEMPLATES lists the days of a split created AFTER this build together, in the coach's
  order (an older split's days are together, in name order).
- Ask the coach to create the same split again: it says the name already exists.
- Template Builder: save a new template under an existing name: it says the name already exists.

## 7. Review round 1 (2026-11-30, context-blind, code read at `d33fa266`): 0 P0, 0 P1, 6 P2, 9 P3
Every claim below was re-read by the author before folding.
| # | Sev | Finding | Folded as |
|---|---|---|---|
| 1 | P2 | `write_claim_prompt.ts` rewrites one exact sentence of the `scheduleTemplate` description; two Deno tests pin it | U5: the sentence stays verbatim; T8 |
| 2 | P2 | `workout_templates_writer_to_reader_test.dart:57-67` REQUIRES the group fields; registry and `sync.md` still describe them | T9 replaces it; section 5 |
| 3 | P2 | `WriteSource` has `aiCoach`, no `aiCoachTool`; `source` / `updated_at` are local-only | U3 |
| 4 | P2 | a missing-template row would be badged `SKIP (DONE)`; an all-missing request would say "already completed" | U2, T1f, T6 |
| 5 | P2 | the Builder guard would block editing a template that already has a duplicate; it must sit before `_isSaving` | U3, T5 |
| 6 | P2 | the name pre-check must use the write loop's skip rule; blank `dayName` | U3 `plannedTemplateRows`, T2 |
| 7 | P3 | rollback through `deleteTemplate` queues tombstones for never-pushed rows (harmless, migration 146) | U3, T3 |
| 8 | P3 | U4's limit sentence was cut off; three `created_at` spellings | U4, T4 |
| 9 | P3 | new client + old server window | U5 rollout |
| 10 | P3 | `_findTemplateById` accepts any Map under any key; a malformed date crashes the preview's `_dayLabel` | U1, T1d, T7 |
| 11 | P3 | line 1792; the coach's sentence ends "in your library"; test list; `exerciseNameKey` exists | sections 0, U3, 4 |
| 12 | P3 | "pre-fix" runs would be compile errors; name real mutants; registry needs | section 4 |
| 13 | P3 | the snapshot lists templates in UUID order too | U4 |
| 14 | P3 | section 3 wording; `assigned_days` stamped by `createTemplate` | section 3 |
| 15 | P3 | the coach route accepts a past date; Train's picker does not | U1 `past` rows; `plan_end` stated unchanged |

## 8. Review round 2 (2026-11-30, context-blind, on v2): 0 P0, 0 P1, 2 P2, 9 P3
The reviewer confirmed every round-1 fold present and correct. Each claim re-read by the author.
| # | Sev | Finding | Folded as |
|---|---|---|---|
| 1 | P2 | splits made before this landing share one `created_at`, so they sort by name for good; direction unstated; non-IST shift survives a restore | U4 limit, T4 tie case, section 6 |
| 2 | P2 | "bare name for a one-day template" must mean ONE INPUT day (`days.length == 1`), not one written row | U3, T2 |
| 3 | P3 | three line citations off by one to three lines | U3, U4 |
| 4 | P3 | the writer test also source-greps `saveTemplate` and `newTemplateKey` in `workout_repository.dart` | U3 |
| 5 | P3 | the past rule ran at preview only; an intent lives an hour | U2: re-check at APPLY, `NotAppliedReason.past` |
| 6 | P3 | dropped pairs were only logged | `droppedCount`, header line |
| 7 | P3 | where the Builder's "original name" comes from; case-only rename | U3, T5 |
| 8 | P3 | the name rule reads this device only | section 3 residue, OI |
| 9 | P3 | no dispatcher test for create; T1b cannot kill the group mutant; `_readSavedTemplates` is private | T2, mutant list, T4 |
| 10 | P3 | `group` also sits in the `name` / `days` field descriptions | U5, T9 |
| 11 | P3 | read-before-clear; title when all templates are missing; the unreadable case said "Open the diff preview first" | U1, U2 |
Convergence: round 1 had 6 P2, round 2 has 2 P2, both on text the first revision added or left vague; no finding in either round changes the design (D1).

## 9. Build notes (2026-12-01): where the build differs from the text above, and why
- **OI-270 fixed here (not in the plan).** U3's rollback deletes the rows a failed call had already written
  through `WorkoutWriteService.deleteTemplate`. T3's first run showed the queue empty: `PendingTemplateDeletes.add`
  mutated the `const []` that `read()` returns when nothing is queued, so the FIRST template delete on a device
  threw after its local delete, queued no cloud tombstone and returned a failure (filed 2026-09-29 as OI-270,
  never fixed). A rollback that queues nothing would let a pushed day come back at the next restore, so the
  three mutators now copy to a growable list (the sibling `PendingExlogDeletes` fix). Test
  `test/sync/pending_template_deletes_fresh_box_test.dart`.
- **Dropped entries include a repeated date.** `scheduleTemplatePairsOf` counts a date listed twice in `dropped`
  with the unreadable entries, so the preview line reads `N entries were left out (not readable, or a date
  listed twice)` instead of U2's `could not be read`.
- **`nothingToScheduleText`** keeps the old sentence (`All target dates were already completed ...`) when only
  completed days were skipped, and names each other reason with its count otherwise.
- **`days_count`** in the create result is the number of templates CREATED (a day with no valid exercise is
  left out), not the number asked for.
- **The create handler** returns `e.message` for every `CreateTemplateException`: the repository now words
  each refusal for the user (`TemplateNames.alreadyExistsMessage(<taken name>)` for a taken name; two days of
  one call with one name get their own sentence, since nothing "already exists" in the library).
- **T5** is both: a widget test of the refusal (it happens before any I/O) and of an edit that keeps its name,
  and the pure `TemplateNames.blocksSave` table, with a source pin for the guard's place before `_isSaving`.
- **T4's snapshot half is behavioural**: `AiCoachRepository.instance.buildAiContext()['saved_templates']` on
  real Hive rows, not a source pin.
- **`createCustomTemplate.ts`**: "target muscle groups" became "target muscles" so the file's text holds no
  `group` at all (T9 checks the whole file, any case).
- **`createTemplate` no longer calls the sync and the snapshot push itself**: `upsertTemplate` fires both for
  every row it writes (coalesced).
