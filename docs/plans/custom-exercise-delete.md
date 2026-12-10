# Train: delete a custom exercise (no cascade)

Status: v4, 2026-12-10. Rewritten after the founder dropped the cascade (v3); review
round 1 of v3 (1 P1, 8 P2, folded in, marked R1) and round 2 of v4 (verdict converged: no
P0 / P1, 4 P2, folded in, marked R2) are done. CONVERGED; founder's go 2026-12-10 ("Yes,
build it"). BUILT on branch `custom-exercise-delete`: C0 + C1 `8f2a27851`, C2 + C4
`ea14cb4dd`, C3 + docs `0ddf3572b` (diagnose `e3b9d1`, removal OIs OI-671 / OI-672). v2 (cascade, 2 review rounds, not converged) is superseded: its
PR 3 is gone and its PR 2 corrections are folded in below.

## Founder decisions (2026-12-10)

1. A user can delete an exercise they created.
2. An exercise the community approved cannot be deleted.
3. **No cascade.** Saved templates, planned days and a workout in progress that name the
   exercise are NOT changed: they keep it as a plain named exercise. Past logs keep it.
   The cascade waits for a "changes since" sync design (its own project, after launch).

## Shape

One PR, on its own branch and worktree (`custom-exercise-delete`, cut from `main`), not
on `train-picker-delete` (PR 496, the chips and roadmap label).

Tier: **L** (sync, restore, a new writer). Plan review x2, gate loop, CI (`land_pr.sh
--ci-only`; on Windows `safe_pr_merge.sh` for the merge), B-pass before the merge. No
migration, no Edge Function change, no APK until the founder asks.

Execution: subagent-driven (Sonnet workers, one worktree per unit, at most 4 at once).
The coordinator integrates by cherry-pick, is the single writer of
`docs/sot_registry.yaml`, `docs/naming_conventions.md`, `docs/blast_radius.yaml`,
`sync_flags.dart` and the nested CLAUDE.md files, and re-runs one mutation per unit.

Two opt-out switches (configBox, debug-set, unreadable = ON), each with a removal OI
minted by `scripts/mint_oi.sh` in this PR:

- `disable_custom_exercise_delete` -> `SyncFlags.customExerciseDeleteEnabled`.
  Engaged: no DELETE button, the writer refuses, no drain, no restore skip, no cancel in
  the upsert. The global writer lock (2.2) and `mustExist` are NOT behind it.
- `disable_custom_exercise_approved_sync` ->
  `SyncFlags.customExerciseApprovedSyncEnabled`. Engaged: the push sends
  `approved_for_library` as stored (today's body, verbatim) and the restore adopts
  nothing.

## Ground truth (coordinator-read 2026-12-10, worktree at `main` `edfec6a2a` + PR 496)

| Fact | Where |
|---|---|
| Only writer of a custom exercise; lock is PER KEY (`custom_exercise::<key>`); puts whatever map it is given | `workout_write_service.dart:1729-1769` |
| Create: key `custom_exercise_<ms>` (ms bumped while taken), stored `id` = v5 of `<user or 'anon'>|exercise|<lower(name)>`, `approved_for_library: false`; serialised by a static tail in the repository | `workout_repository.dart:1283-1286, 1293-1312, 1357-1361, 1383` |
| Create refuses a name the library or any own exercise holds, and an id any row holds | `workout_repository.dart:1336-1353` |
| Edit: the sheet calls `upsertCustomExercise(key: existing['_key'], source: editSheet)` directly; name locked | `create_custom_exercise_sheet.dart:242-290` |
| The sheet is a `StatefulWidget` (no `ref`); edit mode is opened only from the chips | `create_custom_exercise_sheet.dart:35`, `your_exercises_section.dart:144-155` |
| The chip row rebuilds from `customBox.listenable()`; `_key` is injected there, prefix keys only | `your_exercises_section.dart:44-47, 99-113` |
| Readers show a row's id as the stored `id`, else the WHOLE Hive key | `exercise_repository.dart:541-562` |
| Push: reads the stored `id`, a row without one is never pushed; sends `approved_for_library` whenever non-null (an edit after approval sends the stale `false`) | `sync_community.dart:210-213, 441-442` |
| Restore: writes any cloud row whose lower-cased NAME no local `custom_exercise_*` key holds, at `custom_exercise_<cloud id>`, whole row (so `id` and `approved_for_library` are stored); never refreshes a held row | `sync_community.dart:526-588` |
| `_syncCustomItems` single flight and the request bound are gated on the FOOD delete switch | `sync_community.dart:112, 164` |
| Cloud: owner DELETE allowed; `approved_for_library` default `false`, nullable; nothing references the table by FK; votes are purged by a BEFORE INSERT trigger, not on delete | live query 2026-12-10 (`pg_policies`, `information_schema.columns`, `pg_constraint`, `pg_trigger`) |
| Approval copies the row into `exercise_library` under the same id | `promote-community-item/index.ts:238-260` |
| A template or day row carries its own `logging_type`; a session parses it from the row | `template_builder_screen.dart:299`, `sync_workout.dart:1956, 2224`, `train_provider.dart:448` |
| The badge reads only "any custom exercise exists" to UNLOCK | `badge_service.dart:120-127` |
| The shipped model to copy | food delete `nutrition_write_service.dart:1120-1127, 1415-1419, 1439-1628`; queue `pending_custom_food_deletes.dart`; drain `sync_community.dart:298-400`; restore skip and adopt `:655-684, 719-736`; rules `custom_food_rules.dart:17-41, 333` |

## 1. Rules: `lib/core/services/custom_exercise_rules.dart` (new, pure)

- `kCustomExerciseKeyPrefix = 'custom_exercise_'`.
- `shownCustomExerciseId(String key, Map row)`: the stored `id` as a String when it is a
  non-empty String, else the WHOLE key (the repository's rule above; NOT the food rule,
  which returns the key suffix). R1: `getCustomExercises` shows the key only for a NULL
  id, so the two differ for an empty-string id, which no writer produces; the delete is
  by key, so nothing reads the difference.
- `customExerciseLocked(Map row)`: `row['approved_for_library'] == true`.
- `storedUuidOf` / `isUuidShape` are reused from `custom_food_rules.dart` (imported, not
  copied).

## 2. Writer (`workout_write_service.dart`)

### 2.1 Queue: `lib/core/services/pending_custom_exercise_deletes.dart` (new)

`PendingCustomExerciseDeletes`: the food class member for member. userBox key
`pending_custom_exercise_deletes`, entries `{id, name, deleted_at_ms}`, `read`,
`isQueuedId`, `isQueued(id, at)`, `add` (no-op when the id is queued), `remove(id, at)`,
`cancelFor(id)` (does NOT swallow an error), the growable-copy rule (OI-270), the static
`drained` set, `resetForUser()` called from `SyncService._onUserChanged` beside the food
reset (`sync_service.dart:250`), the `debugOnRemoveForTests` seam.

### 2.2 One lock

`_withCustomExerciseLock<T>` (a promise tail, the food shape) replaces the per-key lock
inside `upsertCustomExercise` and wraps the delete, the settle and the adoption. Reason:
the delete acts on every key of an id and the settle on any key; a per-key lock cannot
order them against an upsert of another key holding the same id. The repository's create
tail stays and nests OUTSIDE it (create tail -> writer lock; nothing takes them in the
other order). Before the change the worker greps `test/` and `docs/` for
`custom_exercise::` and repoints, never loosens.

### 2.3 `upsertCustomExercise` (changed)

Order inside the lock: (a) `mustExist`, (b) the stored-flag rule, (c) the cancel, (d) the
put.

- (a) New optional `bool mustExist = false`. True and no row at `key` (read inside the
  lock): `WriteResult.fail('not_found')`, no put and NO cancel (a queued delete of that
  id stays queued). The sheet's EDIT passes `true`, so an edit that waited behind a
  delete cannot write the exercise back.
- (b) R1 P1: `approved_for_library` is server-owned. When a row already exists at `key`,
  the put carries the STORED row's `approved_for_library` (present or absent), whatever
  the caller's map says: the sheet's payload is built from a snapshot taken when it
  opened and would otherwise write a stale `false` over a flag the restore adopted
  meanwhile. Only 2.6 changes the flag of a held row. Behind the approved-sync switch.
  R2: with that switch ENGAGED the delete lock (2.4 step 2) still runs but (b) and 2.6
  do not, so a stale edit can lower a local `true` and the row becomes deletable on
  this device; the drain's third filter keeps the cloud row and the next launch writes
  it back. Stated limit of the engaged state (a debug-only setting).
- With the delete switch live, when `exercise['id']` is a uuid: `cancelFor(id)` then
  `drained.remove(id)` BEFORE the put (a throw from the cancel fails the write: the
  existing catch returns `fail`).
- Everything else as today (stamps, sync fire, invalidation).

### 2.4 `deleteCustomExercise(String hiveKey)` (new)

Switch engaged: `WriteResult.fail('custom_exercise_delete_disabled')` before the lock.
Under the lock, the food body (`_deleteCustomFoodLocked`) with these terms:

1. Row at `hiveKey` absent or not a Map: `fail('not_found')`.
2. `id = shownCustomExerciseId(hiveKey, row)`. Collect every `custom_exercise_*` key
   whose row shows that id (always includes `hiveKey`). Any collected row
   `customExerciseLocked`: `WriteResult.invalid('exercise_locked', <copy>)`, before the
   queue step.
3. `cloudId` = the first `storedUuidOf` among the collected rows. Non-null: queue FIRST
   (`add(id: cloudId, name:, deletedAtMs: now)`). Null: nothing queued (the row never
   reached the cloud: the push skips an id-less row).
4. Remove every collected key. A failed removal cancels the entry by id (its own
   try/catch, as foods) and returns `fail`.
5. `WriteResult.ok(hiveKey)`.

After the lock, on success: `syncCustomItemsNow()` + `pushSnapshot()` (unawaited).
Test seams as foods: after-queue hook, per-key removal hook.

### 2.5 `settleQueuedCustomExerciseDelete(String id)` (new)

The food settle, under the lock, returning the same three strings: for each
`custom_exercise_*` key whose row shows `id`, a key `custom_exercise_<digits>` (the whole
suffix parses as an int) with digits `>= deleted_at_ms` is a re-create (entry cancelled,
`recreated`); any other key (a restored `custom_exercise_<uuid>`, a smaller ms) is a
remainder and is removed. Total: never throws.

### 2.6 `adoptCloudApprovedExercises(userId, Map<String, bool> cloudApproved)` (new)

`adoptCloudApprovedFoods` term for term: under the lock; returns at once with the
approved-sync switch engaged; `ownerChangedSince(userId)` and the Hive owner checked
inside the lock; keys re-read inside it; an id that is queued or in `drained` is skipped
(only while the delete switch is live); ONLY `approved_for_library` changes, on every
key showing a flagged id, in both directions (cloud true raises, cloud false or null
lowers); no `updated_at`, no sync fire. Total.

### 2.7 Door

`WorkoutRepository.deleteCustomExercise(String hiveKey)` returns the writer's result.

## 3. Sync (`sync/sync_community.dart`, `sync_flags.dart`, `sync_retry_controller.dart`)

- `SyncFlags.customItemsSerialised` = food delete live OR exercise delete live. It
  replaces the food-switch read at `_syncCustomItems` (`:112`) and
  `_boundCustomItemRequest` (`:164`) only. The food drain's own gate (`:183`) and every
  other food-switch read are untouched. Both switches engaged = today's unserialised body.
- `_drainPendingCustomExerciseDeletes(userId)`: called in `_syncCustomItemsPass` right
  after the food drain, when the exercise delete is live. The food drain line for line:
  owner checks at every sink, a non-uuid entry leaves the queue, settle under the
  writer's lock with the same timeout rule (first timeout ends the pass's drain),
  `isQueued` and a synchronous `_anyLocalCustomExerciseKeyHolds(id)` before the send and
  again after it, `drained.add(id)` BEFORE `remove(id, at)`, one failure report per
  pass, op type `delete_custom_exercise` (added to `kNotSweptOpTypes`), event
  `custom_exercise_delete_no_row` on an empty answer, telemetry reasons
  `sync_service_drain_custom_exercise_delete` / `..._outer`.
  The request: `from('user_custom_exercises').delete().eq('id', id).eq('user_id',
  userId).or('approved_for_library.is.null,approved_for_library.eq.false').select('id')`.
  The third filter keeps a row the cloud approved while this device still held the stale
  `false` (2.6 runs only on a restore). Such a row answers empty, the entry leaves, and
  the next launch's restore writes the exercise back, approved and locked: stated
  behaviour, pinned by a test.
- `_projectCustomExercise`: with the approved-sync switch live `approved_for_library` is
  never SENT (server-owned; the column default covers an insert). Engaged: today's line.
  R1: the row's FINGERPRINT stays today's content (the projection WITH the flag, the
  `measurementFingerprintContent` precedent: `pushIfChanged` takes the fingerprint and
  the send as separate closures), so shipping this re-pushes nothing; a mass re-push
  would put back an exercise another device had deleted. An adoption changes one row's
  fingerprint, so that row is pushed once more, without the flag (the cloud row exists
  and keeps its flag).
- `_restoreCustomExercises`:
  a. before the name loop, from EVERY cloud row in hand with a String `id` and the key
     `approved_for_library`: `adoptCloudApprovedExercises(userId, map)` under
     `.timeout(SyncService.customItemRequestTimeout, onTimeout: () {})`;
  b. the queue is read once after the rows are in hand; a row whose id is queued or in
     `drained` is not written (delete switch live).
  Nothing else in the function changes (name rule, key, `type` stamp).

## 4. UI (`create_custom_exercise_sheet.dart`, `wardroom_copy.dart`)

Edit mode only, below SAVE:

- Not approved and the delete switch live: a `DELETE EXERCISE` danger button (the food
  sheet's button and confirm dialog, `custom_food_sheet.dart:522, 849-901`, are the
  model). Confirm copy: title `Delete <name>?`, body `Templates and planned days that
  use it keep it. Past workouts are unchanged. You can create it again later.`, actions
  `CANCEL` / `DELETE`.
- Approved: no button; one line `Approved for the community. It cannot be deleted.`
  The sheet reads the flag only through `customExerciseLocked(existing)`; the literal
  `'approved_for_library'` must not appear in the sheet source
  (`custom_picker_capability_wiring_test.dart:91` pins 0 occurrences).
- One in-flight flag covers SAVE and DELETE (extends `_saving`), so neither starts while
  the other runs.
- Success: the sheet pops (the chip row rebuilds from the box). `exercise_locked`,
  `not_found` or any failure: a snackbar with its sentence, the sheet stays open.
- The edit's `upsertCustomExercise` call passes `mustExist: true`; `not_found` shows
  `This exercise was deleted.` and keeps the sheet open.
- Copy constants in `WardroomCopy`, Wardroom tone (`wardroom/CLAUDE.md`).

## 5. Registrations (each is a pin that goes red without it)

- `scripts/sync_hash_skip_atomicity_lib.dart`: the new drain joins the list that names
  `_drainPendingCustomFoodDeletes` (line 36).
- `test/sync/sync_telemetry_test.dart`: the pinned telemetry-pair count.
- `docs/blast_radius.yaml` + `test/contracts/blast_radius_sync_engine_platform_test.dart`
  (line 108 lists the food queue): `pending_custom_exercise_deletes.dart` and
  `custom_exercise_rules.dart`.
- `sync_retry_controller.dart` `kNotSweptOpTypes`: `delete_custom_exercise`; the
  forcing-function test that enumerates `_reportSyncFailure` literals.
- `docs/naming_conventions.md`: both switches, queue, rules file, writer, settle, drain.
- `docs/sot_registry.yaml`: `custom_exercise_delete`, `custom_exercise_approved_flag`,
  each with a `behavioral_test_path`; the existing `custom_exercises_mutations` entry's
  writer line.
- `lib/core/services/CLAUDE.md` rows (two) and the `custom_exercises_mutations` row of
  `lib/features/train/CLAUDE.md`; then the context-artifact budget check.
- Diagnose doc (full template, writer/reader class) for the approved-flag demotion, with
  the mutation record; `closes-diagnose:` in the commit.
- `docs/plan-reviews/custom-exercise-delete.md` (the record), and, with 4 units,
  `docs/audit/custom-exercise-delete.closure.yaml` (every unit terminal).

## 6. Tests

The fake's complete contract table is written before any case. Behavioural unless marked.

- `test/contracts/custom_exercise_delete_behavioral_test.dart`: delete then a restore
  holding the cloud row: stays gone (red without the restore skip). Mirror: an exercise
  never deleted is restored. First delete on a fresh userBox. Two keys of one id both
  go. Approved is refused and nothing is queued. A row with no stored uuid is removed
  and queues nothing. A failed key removal cancels the entry and the row stays.
  Re-create after delete cancels the entry and clears `drained`. An edit with
  `mustExist` after the delete returns `not_found` and writes nothing (mirror: an edit
  of a held row saves). R1: that refused edit leaves a queued entry of the same id in
  place. R1 P1: after an adoption raised the flag, an edit built from a snapshot that
  still says `false` saves its other fields and the stored flag stays `true` (mirror: an
  edit of a never-approved row keeps `false`; switch engaged: the caller's value is
  written). A delete and an upsert started together run in order.
  A day row and a template naming the deleted exercise are byte-identical afterwards,
  and a session built from that day row keeps the row's `logging_type`.
- `test/sync/custom_exercise_delete_sync_test.dart`: exactly one DELETE carrying all
  three filters; the entry leaves only on an answer; a timeout keeps it; never under
  another owner; settle re-create and remainder cases; nothing is sent while a local key
  shows the id; `drained` holds the id at the moment the entry leaves; an empty answer
  (approved in the cloud) removes the entry and logs the event; with the food switch
  engaged and the exercise switch live the pass is still single flight and bounded;
  both engaged: the old body. R1: every case of the food suites
  (`custom_food_delete_sync_test.dart`, `custom_food_delete_behavioral_test.dart`) has
  an exercise twin by name, including the `_onUserChanged` order pin (the drained reset
  before `ExlogPushState.replaceTracker`, food test lines 388-402), `resetForUser`, the
  account-change cases and the drain-before-push-loop pin.
- `test/sync/custom_exercise_approved_flag_test.dart`: an edit of a locally-false,
  cloud-approved exercise pushes no `approved_for_library` key (red on today's body);
  a restore raises the held flag and the delete is then refused; a cloud false lowers a
  local true; a queued id is not adopted; switch engaged: sent as stored, no adoption.
  R1: shipping re-pushes nothing (a row confirmed under today's fingerprint is skipped
  on the first pass of the new body); an adopted row is pushed exactly once more.
- `test/widgets/custom_exercise_delete_sheet_test.dart`: button present, absent when
  approved (line shown), absent with the switch engaged, absent in create mode; confirm
  then gone from the box; cancel keeps it; a refusal keeps the sheet open with its copy.
- `test/contracts/custom_exercise_switch_reads_test.dart` (source, presence only): each
  switch is read only at the places this plan names.
- Mutation proof, one per protection, counts recorded in the diagnose doc: the restore
  skip, queue-before-removal, the settle's key rule, the drain's approved filter, the
  never-send line, `mustExist`, the stored-flag rule (2.3 b).

## Stated limits (not changed by this plan)

- **A second signed-in device keeps its copy**, as custom foods do. It does not push it
  back while its row is unchanged; an edit there re-creates the cloud row. Closing this
  needs a cloud-side delete marker (the "changes since" project).
- **Templates, planned days and a live session keep the name.** It logs and reads as
  before (the rows carry their own logging type; history is keyed by name). The pickers
  no longer offer it. Creating the name again gives the same id and reconnects it.
- **A second cloud row of the same name under another id** (a row made before the v5 id,
  or while signed out as `anon`) comes back on the next launch's restore under that id.
  Deleting it again removes it for good.
- **Sign-out before the delete reached the cloud** (R1): the queue lives in `userBox`,
  which sign-out clears, so the exercise is restored at the next sign-in. Same as custom
  foods and templates (OI-253).
- **A later plan build drops it** (R1): a repeat phase re-uses the previous phase's
  exercises by name and drops a name that is neither in the library nor one of the
  user's exercises (`exercise_selector.dart:427`). Rows already stored are not changed.
- **Muscle statistics** (R1): the history analyzer reads a custom exercise's muscles from
  the exercise itself (`training_history_analyzer.dart:480-484`), so past logs of a
  deleted exercise no longer count toward a muscle group there.
- **A row found only by `type == 'exercise'` under another key** (R1) is shown by the
  pickers but has no chip and cannot be deleted; no writer in `lib/` produces one.
- **A coach card made before the delete** (R2): a swap or template card that names the
  deleted exercise by id finds no row. The lookups return null
  (`tool_dispatcher.dart:2197-2219`, `tool_confirm_card.dart:401-415`,
  `swap_service.dart:125-138`) and the card says the exercise is not in the library
  before APPLY. No write.
- **Later logs of the name** (R2) are stored with the spelling the caller gives
  (`storedExerciseNameFor` has no own row to take it from). The exercise has no
  animation or cues either way (a custom exercise never had them).
- **Creating the name again** (R2) inserts a new cloud row with the same id,
  `approved_for_library` false, and the insert trigger purges its old votes.
- **Community votes** on a pending exercise stay until the name is created again (the
  insert trigger purges them).

## Units

| Unit | Content | Runs |
|---|---|---|
| C0 (coordinator) | the three getters in `sync_flags.dart` (`customExerciseDeleteEnabled`, `customExerciseApprovedSyncEnabled`, `customItemsSerialised`), first commit on the branch | first |
| C1 | section 1 and 2.1-2.5, 2.7 (rules, queue, lock, `mustExist`, cancel, delete, settle, door) + the contracts test, minus the stored-flag cases | after C0 |
| C2 | section 3 delete half: the two serialised-flag reads, the drain, restore edit (b), section 5's sync registrations + the sync test | after C1 is integrated |
| C4 | section 4 + the widget test + the switch-reads test | after C1, in parallel with C2 (no shared file) |
| C3 | approved flag: 2.3 (b), 2.6, the projection and fingerprint lines, restore edit (a), its test (the stored-flag cases and mutation included), the diagnose doc | after C2 is integrated (R2: both edit `_restoreCustomExercises` and `workout_write_service.dart`, so never in parallel with C1 or C2) |
