---
reviewed_at: 2026-12-01T08:33:00+05:30
branch: coach-parity-l2b
review_type: b-pass
staged_against: 72ed8add
blast_radius: platform
reviewer: claude-sonnet-via-agent (three fresh context-blind seats on origin/main...72ed8add, CI-green head; one delta seat on the fold commit e851c1bd)
lens_set: [writer_reader_drift, guard_without_its_mirror, asserted_fixture_value, test_passes_for_wrong_reason, ist_date_handling, last_create_or_replace_wins]
findings_count: 21
verdict: accepted
verdict_note: no P0/P1; seventeen findings from the three seats (eight P2, nine P3): fourteen fixed, three closed as verified (one a false alarm checked against the live database); the folds change product code, so a delta seat reviewed them and raised four more (two P2, two P3), all fixed
---

# B-pass review - coach/app one rule, Landing 2b (a coach multi-day template is the app's one-day templates)

Scope: PR #374 at `72ed8add` (CI green), then the fold commit `e851c1bd` (CI green). Plan
`docs/plans/2026-11-30-coach-parity-l2b-one-template-rule.md`; record `docs/plan-reviews/coach-parity-l2b.md`;
closure `docs/audit/coach-parity-l2b.closure.yaml`.

Seats (all fresh, context-blind Sonnet; each brief listed the author's own mutants so the seat aimed elsewhere,
and carried an exhaustive command list: file reads, read-only git, named test files, no scripts, no network, no
database). Seat C ran in its own detached worktree (`l2b-review-c`, removed afterwards), so no two mutating seats
shared a tree.
- **Seat A (the coach's schedule planner and preview).** Title rule, skip order, the payload's pair branches, the
  lookup by id field, the preview header. 11 mutants: 4 killed, 7 survived (findings 1 to 5).
- **Seat B (the app's template writer and the snapshot list).** `WorkoutRepository.createTemplate` and its
  rollback, the cloud tombstone path, the snapshot's `saved_templates`. 14 mutants: 8 killed, 6 survived (one
  equivalent, one judged low; the rest are findings 8 and 10 to 14).
- **Seat C (the two server tools).** `scheduleTemplate` and `createCustomTemplate` schemas, preview summaries and
  description texts. 10 mutants: 6 killed, 4 survived (findings 15 to 17).

Verdict: no P0/P1. Seventeen findings from the three seats: eight P2, nine P3. Fourteen fixed, three closed as
verified with the reason (one of them a false alarm checked against the live database). Every one terminal in
`docs/audit/coach-parity-l2b-bpass.closure.yaml`.

## Findings + disposition

| # | Seat | Sev | Finding | Disposition |
|---|---|---|---|---|
| 1 | A | P2 | Planner title for two named ids with one missing was pinned by no test | FIXED (test); mutant g01 |
| 2 | A | P2 | Skip order past > template_missing > completed half pinned (no row carried two reasons) | FIXED (three-row test with the three counts); mutants g02, g03 |
| 3 | A | P3 | Three payload branches unpinned (empty new list with old keys, non-List new key, the `templateId` spelling) | FIXED (one test per branch, stating the decision); mutants g04, g05 |
| 4 | A | P3 | The lookup by id field took any row in no test | FIXED (test); mutant g06 |
| 5 | A | P3 | The preview header's plural could follow the written count instead of the dates | FIXED (widget test "1 of 3 dates"); mutant g07 |
| 6 | A | P3 | APPLY's result does not repeat the rows the preview already left out | NO CHANGE: by design; the preview showed each with its reason, and a row that becomes unwritable after the preview is in `not_applied` |
| 7 | A | P3 | `ScheduleTemplateDiff` computes in `initState` only | NO CHANGE: one mount site, one sheet per intent; the preview cannot change under the user |
| 8 | B | P2 | `createTemplate`'s rollback left a row whose put landed before its write reported a failure; its name blocked the retry | FIXED: the rollback also deletes this call's failed id when its row exists; seam test, then a clean retry; mutant g09 |
| 9 | B | P2 | A tombstone for a never-pushed row is INSERTED under its original name (rename trigger BEFORE UPDATE only) | FALSE ALARM: migration 146 made the trigger BEFORE INSERT OR UPDATE with an insert branch; checked live (read only, 2026-12-01). The seat read migration 145 only |
| 10 | B | P2 | The rollback test rolled back one row only | FIXED (a day-3 failure removes and queues both earlier days); mutant g08 |
| 11 | B | P3 | `exercise_count` not asserted | FIXED; mutant g10 |
| 12 | B | P3 | Assigned weekdays tested only with sorted input | FIXED (`[5, 1]`); mutant g11 |
| 13 | B | P3 | The snapshot's id fallback to the Hive key was untested | FIXED; mutant g12 |
| 14 | B | P3 | The duplicate-exercise message skipped the Day N rule; the dispatcher's result name was untrimmed; the group-field sweep missed camelCase; a failed rollback delete was ignored | FIXED: `templateDayName` is the one day-name rule (g13), `name.trim()` (g14), whole-word camelCase spellings with a self-test, `create_template_rollback_delete_failed` logged |
| 15 | C | P2 | `scheduleTemplate`'s summary with one template on two dates was untested | FIXED (Deno); server mutant s1 |
| 16 | C | P2 | `scheduleTemplate` accepted trailing text and impossible days; the client then dropped them silently | FIXED: `_shared/tools/iso_date.ts` is the one real-date rule (moved out of `swapWorkoutDays.ts`); server mutants s2, s3. The nine other tools that check a date's shape only are Landing 3d's |
| 17 | C | P2 | Tool texts pinned only by two banned words; the create card said "3 days" for 3 templates; a repeated day name passed the schema; the model was not told a new template's id comes from `saved_templates` on a later turn | FIXED: meaning tests, "Create 3 templates: ...", a `superRefine` refusing a repeated day name (trim, any case), the later-turn sentence; server mutants s4 to s8 |

## My own measurements while folding

- Every seat claim was re-read at the cited line before folding. Finding 9 was checked against the live project
  (`dedsavbjuwgarrhphgnl`, read only): the trigger fires on insert and update and its body holds the insert
  branch; migration 146 is in `backups/applied_migrations.json`.
- Fold mutants: 22 (g01 to g14 client, s1 to s8 server), each applied once (marker count 1), none a compile error
  (s4 was first written as a TypeScript type error and rewritten), the file restored after each, all red.
- Seat mutants: 35 in all; every survivor is now red, equivalent, or its code is gone.
- CI green on `e851c1bd`.

## Delta seat (the folds change product code)

One fresh context-blind Sonnet seat on the fold commit `72ed8add..e851c1bd` (same command list, the 22 fold
mutants listed). No P0/P1. 7 seat mutants: 4 killed, 3 survived (findings 18, 19, 21). Four findings, numbered on:

| # | Sev | Finding | Disposition |
|---|---|---|---|
| 18 | P2 | The server's repeated-day-name key (trim, lowercase) was weaker than the app's (`exerciseDuplicateKey` over the saved name, a blank day saved as "Day N"): `Push  Day`, a curly apostrophe, a blank beside a literal `Day 1` passed the server and were refused only at APPLY | FIXED: the server builds the app's key; four Deno tests (two blanks are accepted as Day 1 and Day 2); mutants s9 to s12 |
| 19 | P2 | `create_template_rollback_delete_failed` was logged in no test (disabling it left 24 tests green) | FIXED (tests): a clean rollback logs nothing; an unreadable box logs one event, `2 of 2 rows`; mutants d1, d4 |
| 20 | P3 | The rollback's probe of this call's row read the box outside any try: an unavailable box threw a raw error past `write_failed` and skipped the deletes | FIXED: the probe is in a try, and unknown counts as landed (the delete is tried and reports its own failure); test with the ownership bypass turned off at the failing write; mutants d2, d3 |
| 21 | P3 | `scheduleTemplate`'s "never guess it" and "has no id until the user APPLIES that card" were unpinned | FIXED (test); mutant s13 |

Delta folds: 9 mutants, each confirmed applied (marker count 1), all red; for the Dart ones the failing test was
read by name (the runner's summary line names the NEXT test). They narrow a key and add a try and tests; no new
writer or reader, so no second delta seat.

## Checked clean (seats)

- The planner's skip reasons and the preview agree with what APPLY writes (seat A).
- The rollback can only delete ids minted in this call (fresh UUIDs); the cloud tombstone path renames on both
  insert and update (seat B, corrected by me against migration 146).
- `zodToGemini` unwraps the new refinements: the declared schema shapes are unchanged (seat C).

## Noted, out of scope

- Date-shape-only checks in nine other tools, and the manual's wording for `saved_templates[].days_count`: Landing
  3d (recorded on the board).

## Tuning entry
- **2026-12-01** - blast-radius platform - 21 findings; 1 false_alarm (a seat cited the trigger from the migration that CREATED it; the next migration replaced it: brief every seat that the LAST `CREATE OR REPLACE` wins and to read every later migration touching the object); tuning: giving the third mutating seat its own detached worktree let three seats run without sharing a tree (no stale-restore risk); one thing to repeat: list the author's mutants in the brief (every survivor was outside that list again); one thing to change: tool description texts were guarded only by "banned phrase absent" tests, which pass for any rewrite that drops the meaning; ask each seat "which text sent to the model is pinned only by what it must NOT say?"
