---
branch: coach-parity-l2b
plan: docs/plans/2026-11-30-coach-parity-l2b-one-template-rule.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/coach-parity-l2b-bpass.md
---

# Plan Review — Coach/app one rule, Landing 2b: a template is one day, for the coach and for Train (OI-538 item 6)

- **Scope of this merge:** the coach's `scheduleTemplate` names a template for each date (`assignments:
  [{template_id, date}]`; the older `{template_id, dates}` payload is still read), and the hidden "group" a coach
  split carried is removed: its five Hive-local fields were written only by `WorkoutRepository.createTemplate`,
  never pushed, and dropped by the next template restore, after which one day landed on every date and the same
  split could be created twice. `createTemplate` writes each day through `WorkoutWriteService.upsertTemplate`,
  checks every name before the first write and deletes what it wrote if a later day fails. One name once in the
  library for the Template Builder and the coach (`TemplateNames`); one library order for Train and for the coach's
  snapshot (`templatesInLibraryOrder`). The preview shows date -> template with a reason per row that will not be
  written. Server: `scheduleTemplate.ts` (new args and text) and `createCustomTemplate.ts` (text), deployed with
  `ai-proxy` right after the merge.
- **Found at build and fixed here:** OI-270 (the first template delete on a device failed after its local delete
  and queued no cloud tombstone), because this landing's rollback depends on that queue.
- **Not in this merge:** template sets shown as one card in Train (recorded in the plan for the founder; needs a
  schema migration); OI-546 (a Builder save unschedules a template's days put there by SCHEDULE or the coach;
  `assigned_days` is lost at restore; the name rule reads this device only); OI-544; Landings 3 and 4.
- **Recorded decision:** D1 (plan section 1): a template is ONE day everywhere. The founder may prefer sets as one
  card; nothing here blocks adding that later.
- **Founder decisions:** the standing instruction of 2026-11-30 (run the board autonomously; pushes, merges and
  deploys for this work authorised) and ruling (c), coach and app follow one rule.
- **Blast radius:** measured below (Build-time evidence). Tier L: an Edge Function tool schema changes.
- **Execution mode (decided at batch start):** inline, one worktree, one writer.
- **Plan rounds:** 2 context-blind Sonnet rounds on code read at `d33fa266`, round 2 on the post-round-1 plan.
  - Round 1: 0 P0, 0 P1, 6 P2, 9 P3. The P2s: `write_claim_prompt.ts` rewrites one exact sentence of the
    `scheduleTemplate` description (kept verbatim); an existing test REQUIRED the group fields (replaced);
    `WriteSource` has no `aiCoachTool`; a missing-template row would have been badged SKIP (DONE); the Builder
    guard would have blocked editing a template that already has a duplicate; the name pre-check had to use the
    write loop's own skip rule. Each claim was re-read by the author before folding (plan section 7).
  - Round 2: CONVERGED. 0 P0, 0 P1, 2 P2, 9 P3, all on text the first revision had added or left vague (splits
    made before this landing share one `created_at`, so they sort by name; "the bare name" must mean ONE INPUT
    day). It confirmed every round-1 fold present and correct. No finding in either round changes D1 (plan
    section 8), so no third round.
- **Commit type:** `fix`, diagnose `9d4e1b` (`closes-diagnose:`), `closes-oi: OI-270`.

## Ground truth verified (this session)

- A probe on 2026-11-30 between 23:03 and 23:14 IST at `d33fa266` (a temporary test with the real
  `createTemplate`, planner and template restore, deleted after): after one restore with the cloud's own rows
  `group_id` is null on every row, the planner puts ONE day on all three dates, and the same split is accepted a
  second time (plan section 0).
- Live schema, read-only, project `dedsavbjuwgarrhphgnl`, 2026-11-30: `workout_templates` has no group column
  (`id, user_id, name, description, workout_type, estimated_duration_mins, source, is_active, created_at,
  last_used_at, deleted_at`, the same list as `backups/live_schema_columns.json`) and carries
  `UNIQUE (user_id, name)` (`workout_templates_user_id_name_key`).
- `git grep` at the build head: no `group_id` / `group_day_index` / `group_total_days` / `group_name` /
  `day_name` / `template_group_id` under `lib/` or in a non-test file under `supabase/functions/`.
- `zodToGeminiSchema(scheduleTemplateTool.schema)` printed at build: an `assignments` ARRAY of
  `{templateId, date}` OBJECTs with both required and the array's description intact (the `superRefine` wrapper
  is unwrapped by `zodToGemini.ts`).

## Build-time evidence

- `flutter analyze --no-fatal-infos` (whole project): 0 errors, 0 warnings (re-run on the commit's tree).
- Related tests: 3,776 tests in 282 files that reference a touched file, all green, before the last Builder widget
  test was added; that file (`test/train/template_builder_name_guard_test.dart`) is 8/8 green on its own.
- Deno: `scheduleTemplate_test.ts`, `createCustomTemplate_test.ts` and the two write-claim files, 67 passed;
  `deno check` of both tools and `ai-proxy/index.ts` clean.
- New tests: 7 files (`coach_template_one_rule_behavioral`, `template_group_fields_removed`,
  `schedule_template_pairs`, `schedule_template_diff_pairs`, `templates_order`, `template_builder_name_guard`,
  `pending_template_deletes_fresh_box`); three existing files repointed, none loosened (diagnose `9d4e1b`).
- **Mutations (rule 21):** 37 Dart mutants and 4 server mutants, one at a time, each confirmed applied once, none a
  compile error, every one red, no marker left. Table: diagnose `9d4e1b`. One mutant (the Builder guard never
  firing) first hung the widget test for ten minutes; the two refusal tests now tap with real I/O and the mutant
  goes red in 3 seconds.
- Registry: 47 line ranges carried through the real diff, two IST-site lines and one planner range corrected by
  hand; Gate 42, completeness and parity pass.
- Stated limits: the Builder's full save for an edit that keeps its name is asserted only as "the refusal is not
  shown"; the absence of the group fields is a source sweep (presence only).

## Rollout

Client first (it reads both payload shapes), then `ai-proxy` deployed right after the merge. Until the founder
installs a build from the merged main, the installed app cannot preview a schedule request from the new server: it
shows "Could not compute schedule" and writes nothing.

## What the founder checks on a device (after the next APK and the deploy)

Ask the coach for a 3-day split, apply, relaunch, ask it to schedule the split on three days: a different day on
each date, in the preview and in Train. MY TEMPLATES lists the split's days together in the coach's order. Ask for
the same split again: "already exists". Save a template in the Template Builder under a name already in the
library: "already exists".

## B-pass

ACCEPTED (`docs/reviews/coach-parity-l2b-bpass.md`): three fresh context-blind Sonnet seats on the CI-green head
`72ed8add` (the third in its own detached worktree), then one delta seat on the fold commit `e851c1bd`, because the
folds change product code. No P0/P1. Seventeen findings from the three seats (eight P2, nine P3): fourteen fixed,
three closed as verified, one of them a false alarm checked against the live database (the tombstone trigger renames
on insert since migration 146). The real defect among them: a template row whose write landed before it reported a
failure stayed behind and blocked the retry; the rollback now removes it. The delta seat raised four more (two P2,
two P3), all fixed: the server's repeated-day-name check now uses the app's name key (a double space, a curly
apostrophe or a blank day beside a literal "Day 1" were refused only at APPLY), the rollback's own row probe can no
longer throw past `write_failed`, and the rollback telemetry and two tool sentences are pinned. 31 fold mutants in
all, every one red. All 21 are terminal in `docs/audit/coach-parity-l2b-bpass.closure.yaml`.

