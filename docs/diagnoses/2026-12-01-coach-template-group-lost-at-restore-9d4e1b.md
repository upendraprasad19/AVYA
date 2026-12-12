---
bug_id: 9d4e1b
date: 2026-12-01
batch: coach-parity-l2b
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538 item 6) and measured before the fix, not reported by
  a user. The coach creates a multi-day split (three templates named
  "PPL - Push", "PPL - Pull", "PPL - Legs") and tells the user it can put the
  whole split on the calendar from any one day's id. That works only until the
  app is next opened: after one template restore, scheduling the split puts
  ONE day ("PPL - Push") on every date, while the coach's tool text still
  promises the full split. After the same restore the coach can create the
  same split a second time (six templates, three names twice), and the cloud
  then refuses the second set's push on every sync. Train listed a split's
  days scattered among other templates in random order, and the Template
  Builder let two templates share one name.
concept: >
  A device-local field read as if it were durable. `group_id`,
  `group_day_index`, `group_total_days`, `group_name` and `day_name` were
  written only by `WorkoutRepository.createTemplate` (a raw box put), were not
  among the columns the push sends, and were dropped by `_restoreWorkoutTemplates`,
  which replaces the local row with one built from the cloud's columns on
  every launch. Two readers treated them as the truth: the coach's schedule
  planner (the fan-out) and `createTemplate`'s own duplicate guard.
sot_registry_entry: >
  coach_schedule_template_pairs (new in this batch; writer: the server tool's
  intent payload; readers: `scheduleTemplatePairsOf`, the preview, the
  dispatcher). `workout_templates` updated in the same commit: the group
  fields leave `fields_read`, `class_constraints` and the prose, the cloud
  `columns` list is corrected to the live table, `createTemplate` and
  `template_names.dart` are listed.
writers:
  - { file: lib/features/train/repositories/workout_repository.dart, method: "createTemplate — one upsertTemplate per planned day (was a raw box.put with the five group fields at :1778-1792 at d33fa266); plannedTemplateRows is the one list the name check and the write loop walk", line: 1705 }
  - { file: lib/core/services/workout_write_service.dart, method: "upsertTemplate — the registered template writer (source, updated_at, per-template lock); test seam debugUpsertTemplateResultForTests", line: 1645 }
  - { file: lib/core/services/pending_template_deletes.dart, method: "add / remove / removeByName — copy the queue to a growable list before mutating (OI-270)", line: 48 }
  - { file: supabase/functions/_shared/tools/plan/scheduleTemplate.ts, method: "intentBuilder — payload {assignments: [{template_id, date}]} (was {template_id, dates})", line: 47 }
readers:
  - { file: lib/features/ai_coach/services/schedule_template_pairs.dart, method: "scheduleTemplatePairsOf (the one reader of the payload; re-exported by the planner) and ScheduleTemplatePlanner.plan in schedule_template_planner.dart (was: group lookup by group_id, sorted by group_day_index, at :121-141 at d33fa266)", line: 40 }
  - { file: lib/features/ai_coach/widgets/diff_preview/schedule_template_diff.dart, method: "_compute — reads the pairs, plans, caches in every case", line: 38 }
  - { file: lib/features/ai_coach/services/tool_dispatcher.dart, method: "_executeScheduleTemplate — writes the cached pairs; the past re-check; nothingToScheduleText", line: 1751 }
  - { file: lib/core/services/template_names.dart, method: "TemplateNames.takenBy — the one-name rule for both create doors (replaces the group_id scan in createTemplate); templatesInLibraryOrder", line: 20 }
  - { file: lib/features/train/providers/train_provider.dart, method: "TemplatesNotifier.build — lists through templatesInLibraryOrder (was box order)", line: 2847 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "_readSavedTemplates — the coach's saved_templates, same order", line: 712 }
  - { file: lib/features/train/screens/template_builder_screen.dart, method: "_saveTemplate — TemplateNames.blocksSave before _isSaving is set", line: 401 }
hive_key_prefix: tmpl_
hive_key_formula: "tmpl_<uuid-v4> (WorkoutWriteService.newTemplateKey, unchanged). The delete queue is userBox['pending_template_deletes']."
sync_methods: none changed. _syncWorkoutTemplates still sends id, user_id, name, workout_type, source, is_active, created_at, last_used_at.
restore_methods: none changed. _restoreWorkoutTemplates still replaces the local row with one built from the cloud's columns; nothing now depends on a field it drops.
cloud_table: workout_templates (read only by this fix; UNIQUE (user_id, name), no group column; verified live 2026-11-30).
cloud_columns: none changed.
contract_test_path: test/contracts/coach_template_one_rule_behavioral_test.dart
related_bugs: [5a36ad, f4a8c2, f1c6b4, 7c2e91]
recurrence: >
  Not a recurrence of a fixed bug: no earlier diagnose covers the group
  fields. It IS the known class "restore completeness / a restore writer
  keyed or shaped differently from the production writer" (Test #12.8): a
  field one writer adds locally, that the push does not carry, does not
  survive the restore. 5a36ad (templates not deduped; the cloud UNIQUE was
  added) is why the second split's push is refused; f4a8c2 / OI-252 gave
  templates a stable identity and left these fields alone; f1c6b4 made the
  restore write only on change, which is why the loss shows at the first
  restore after create and not later. The known-good answer for the class is
  applied: do not keep the field (the app's own rule needs no group), rather
  than add columns to carry it. OI-270 (fixed here) is the sibling of the
  PendingExlogDeletes const-list crash fixed in the OI-246 batch.
ist_handling: >
  A pair's date is a real YYYY-MM-DD day (utcDateOfIstDateStr); "past" is a
  string compare against istTodayStr() at preview and again at APPLY.
  assignTemplateToDate still takes DateTime.tryParse(date) (local midnight):
  that is OI-544, unchanged here. created_at for a coach template is the
  write service's own stamp convention (IST wall time).
cross_account_guard: >
  Unchanged. Every template write and delete goes through
  WorkoutWriteService (user-scoped box); TemplateNames reads the same box.
  The delete queue lives in the user box.
provider_invalidations: >
  None added. TemplatesNotifier.build returns the same rows in a defined
  order. upsertTemplate fires syncWorkoutData and pushSnapshot per row
  (coalesced), so createTemplate no longer calls them itself.
telemetry_op_types: >
  New event: schedule_template_pairs_dropped (the preview, when entries of
  the request were left out). tool_dispatch_create_custom_template_validation_failed
  and tool_dispatch_schedule_template_failed are unchanged in name.
forbidden_patterns_checked: >
  The raw workoutBox.put in createTemplate is gone (the repository no longer
  writes a template row itself). No kill switch: the old path is one day on
  every date and a duplicate the cloud refuses, and the client reads both
  payload shapes, so the server half can be rolled back alone. No Hive read
  in a widget: the Builder asks TemplateNames (a core service). Two test
  seams, both @visibleForTesting and null in production.
proposed_fix: >
  (1) The coach adopts the app's rule: a template is ONE day. scheduleTemplate
  names a template for each date; scheduleTemplatePairsOf reads both payload
  shapes; the planner resolves each pair's own template, only from a row that
  IS a template, and shows a row that will not be written with its own reason
  (completed, template_missing, past). (2) The five group fields are neither
  written nor read. (3) createTemplate: one pure list of the rows it will
  write, the name check over that list before the first write
  (TemplateNames), each row through upsertTemplate, created_at one
  millisecond apart, the written rows deleted again if a later write fails.
  (4) The Template Builder refuses a taken name before it starts saving; an
  edit that keeps its name always saves. (5) One library order for Train and
  the coach's snapshot. (6) PendingTemplateDeletes copies before mutating
  (OI-270), since (3)'s rollback depends on that queue. (7) Server:
  scheduleTemplate.ts args and text, createCustomTemplate.ts text.
regression_test_planned: >
  test/contracts/coach_template_one_rule_behavioral_test.dart (new; real
  createTemplate, real template restore fed the rows the push sends, real
  planner and ToolDispatcher, Hive on disk),
  test/ai_coach/schedule_template_pairs_test.dart (new, pure),
  test/ai_coach/schedule_template_diff_pairs_test.dart (new, widget),
  test/train/templates_order_test.dart (new; pure table, TemplatesNotifier and
  the snapshot on real rows),
  test/train/template_builder_name_guard_test.dart (new; widget + pure),
  test/sync/pending_template_deletes_fresh_box_test.dart (new),
  test/contracts/template_group_fields_removed_test.dart (new, presence
  only), Deno supabase/functions/_shared/tools/__tests__/scheduleTemplate_test.ts
  (rewritten for the new shape). Repointed, none loosened:
  coach_apply_write_result_behavioral_test.dart and
  coach_preview_terminal_row_test.dart (the planner's new signature),
  workout_templates_writer_to_reader_test.dart (its test that REQUIRED the
  group fields is replaced by one that requires upsertTemplate and no raw
  put). MUTATIONS: see the body.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "schedule_template_planner.dart, schedule_template_diff.dart, tool_dispatcher.dart, tool_outcome.dart, workout_repository.dart, workout_write_service.dart (seam), template_names.dart (new), pending_template_deletes.dart, train_provider.dart, ai_snapshot_builder.dart, template_builder_screen.dart; flutter analyze --no-fatal-infos on the whole project: 0 errors, 0 warnings." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "The behavioural test creates a split, runs the real template restore with the rows the push sends, and reads schedule_<date> and tmpl_ rows back; before the fix (probe, 2026-11-30) the same sequence put one day on all three dates." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "Read only, live project dedsavbjuwgarrhphgnl, 2026-11-30: workout_templates has no group column and carries UNIQUE (user_id, name); the same column list is in backups/live_schema_columns.json. No schema change." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No server write changed. Every existing account is a testing account (not in a store); a split created before this landing keeps working as N separate templates." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "scheduleTemplate.ts and createCustomTemplate.ts are bundled by ai-proxy; deployed right after the merge (the deploy record is added to the plan-review record then). deno check on both files and ai-proxy/index.ts: clean." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "None touched." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None touched." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "None touched." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "The intent payload changes shape. The client reads both shapes (scheduleTemplatePairsOf), so it merges first; an OLD client against the new server shows 'Could not compute schedule' and APPLY refuses (no write). zodToGeminiSchema of the new schema printed at build: an ARRAY of {templateId, date} objects, both required." }
impact_analysis: >
  Platform tier (scripts/blast_radius_from_diff.dart over the changed paths).
  What a user can meet: (a) asking the coach to schedule a split now lists a
  different template per date and writes exactly that, also after a relaunch;
  (b) the coach and the Template Builder both refuse a template name the
  library already holds, in one sentence; (c) MY TEMPLATES and the coach's
  list are oldest-first with a split's days together (a split made before
  this landing is together but in name order: its days share one stamp);
  (d) a schedule request for a past day, or naming a template that is gone,
  shows that row as PAST / NOT FOUND and leaves it out; (e) a device's first
  template delete now reaches the cloud. Rollout: the client merges first and
  reads both payload shapes; ai-proxy is deployed right after. Until the
  founder installs a build from the merged main, the installed app (old
  client) cannot preview a schedule request from the new server: it shows an
  error and writes nothing.
---

# The coach's multi-day split fell apart after the app was reopened

Plan and both review rounds: `docs/plans/2026-11-30-coach-parity-l2b-one-template-rule.md` (section 0 has the probe,
sections 7 and 8 the review findings, section 9 where the build differs from the plan).

## What was measured before the fix

A temporary test at `d33fa266` (2026-11-30, 23:03 to 23:14 IST; real `createTemplate`, real planner, real template
restore; deleted after):

| Step | Result |
|---|---|
| `createTemplate(name: 'PPL', days: Push, Pull, Legs)`; list the box | `PPL - Pull, PPL - Push, PPL - Legs` (random UUID order) |
| plan from the Push id, 3 dates, before any restore | `Push, Pull, Legs` |
| one template restore with the cloud's own rows | `group_id` is null on all three rows |
| the same plan after the restore | `PPL - Push` on all three dates |
| `createTemplate(name: 'PPL', ...)` again after the restore | accepted: six templates, three names twice |

The group lived from the APPLY that created it until the next template restore (the next launch).

## Decision

The app's own rule is: one template is one workout, put on a date (Train SCHEDULE, Template Builder,
`assignTemplateToDate`). The fan-out was a second rule that only the coach had, resting on fields nothing carried.
Under the founder's standing rule (coach and app follow one rule; a second copy is a defect) the coach adopts the
app's rule, and one confirm still schedules a whole split because the request names a template for each date.
Keeping sets and showing them in Train as one card was not chosen: it needs new cloud columns, their push and
restore, a set card and a set scheduling sheet. It is recorded in the plan for the founder and nothing here blocks it.

## Found while building: the first template delete on a device never reached the cloud (OI-270)

The new rollback (a failed day deletes the days already written) showed an empty delete queue in its first test
run. `PendingTemplateDeletes.read()` returns the `const []` literal when nothing is queued, and `add` mutated it:
`deleteTemplate` threw `Unsupported operation: Cannot add to an unmodifiable list` after its local delete, returned a
failure nobody reads, and queued nothing. The next restore then brought the template back. Open on the board since
2026-09-29 as OI-270; fixed here because this landing's rollback depends on it.

## Mutations (rule 21)

Each applied once (marker count 1), none a compile error, the file restored after each.

| # | Mutated | Tests red |
|---|---|---|
| b01 | planner: every date gets the first entry's template (the old one-day-everywhere result) | 5 |
| b02 | APPLY: the past re-check removed | 1 |
| b03 | create: the bare name keyed on something other than one input day | 14 |
| b04 | create: the library name check deleted | 3 |
| b05 | create: the in-call name check deleted | 1 |
| b06 | create: an empty day is planned (and so can refuse the call) | 2 |
| b07 | create: one created_at for every day | 1 |
| b08 | create: the rollback delete removed | 1 |
| b09 | create: a blank day name is not Day N | 1 |
| b10 | order: by name only | 3 |
| b11 | order: newest first | 4 |
| b12 | order: an unreadable stamp first | 1 |
| b13 | Train lists in box order | 1 |
| b14 | the snapshot lists in box order | 1 |
| b15 | pairs: a repeated date keeps both | 2 |
| b16 | planner: any Map under the id counts as a template | 1 |
| b17 | planner: the past rule removed | 2 |
| b18 | name rule: an edit that keeps its name is blocked too | 2 |
| b19 | Builder: the guard never fires | 2 |
| b20 | Builder: the edited template is not excepted from the lookup | 1 |
| b21 | preview: every skipped row badged as done | 1 |
| b22 | APPLY: the plan's own reason not read | 1 |
| b24 | name rule: a non-template row holds a name | 1 |
| b25 | name rule: exact text, not the name key | 3 |
| b26 | delete queue: mutates the const list again (OI-270) | 4 |
| b28 | create result: days_count is what was asked | 1 |
| b30 | planner: the title never names the template | 2 |
| b31 | pairs: an impossible day accepted | 1 |
| b32 | pairs: the older payload shape ignored | 3 |
| b33 | create: written as a manual template | 1 |
| b35 | planner: a missing template is scheduled | 2 |
| b36 | planner: a completed day is scheduled | 1 |
| b37 | preview: nothing cached when no date will be written | 1 |
| b38 | preview: the old payload keys read directly | 1 |
| b39 | create: a taken name answered in the old wording | 3 |
| b40 | reason text: past falls to the default | 1 |
| b41 | Builder rule: an edit is checked as a create (added when the guard moved into `TemplateNames.saveRefusal`) | 1 |

b19 first hung the Builder widget test for ten minutes (the save ran on in the fake zone); the two refusal tests now tap with real I/O, and the re-run of b19 and b20 went red in 3 seconds. Numbering skips b23, b27, b29 and b34 (dropped while writing the specs, before any run). After the gate loop, the payload reader moved to its own file (`schedule_template_pairs.dart`) and the Builder guard into `TemplateNames.saveRefusal` (the screen was over its 800-line limit); b15, b18, b19, b20, b31, b32 were re-pointed at the moved code and re-run with b41: all red.

Server (Deno, `scheduleTemplate_test.ts`, `write_claim_prompt_test.ts`, `tool-loop_write_claim_note_test.ts`):

| # | Mutated | Tests red |
|---|---|---|
| s01 | a date listed twice accepted | 1 |
| s02 | the intent payload in the old shape | 1 |
| s03 | 15 entries accepted | 1 |
| s04 | the sentence the write-claim rule rewrites is reworded | 3 (one in each file) |

Mirror-side mutants, not only deletions: b10 / b11 / b12 (three wrong orders), b35 against b36 (a missing template
scheduled; a completed day scheduled), b18 against b19 (the rule too strict; the guard absent), b15 against s01 (the
client keeps both; the server accepts both).

Not covered by a behavioural test, stated plainly: the Builder's SAVE for an edit that keeps its name is asserted
only as "the refusal is not shown" (the full save path needs a router); the absence of the group fields is a source
sweep, presence only.
