---
reviewed_at: 2026-12-03T19:33:00+05:30
staged_against: e72bbc50d (branch head at review, CI green) plus the fold commit that cites this file
blast_radius: platform
reviewer: three context-blind Sonnet seats (self-initiated, CLAUDE.md 4.3): seat 30 production code (lib/ and supabase/), seat 31 tests and mutants, seat 32 records (registry cites, docs, diagnoses, plan-review record)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 18
verdict: accepted
verdict_note: all three seats returned no P0 and no P1 (6 P2, 12 P3); every finding was folded in the fold commit (tests, the shared comment stripper, registry, docs) or answered with its reason (30-F1); the fold's protections were mutated (G1-G6, all red)
---

# B-pass: OI-538 Landing 4e-i-b3-ii (a + b), branch l4e1b3ii-stored-flag-readers, PR 415

The seats read the code only (no flutter or dart run). Their reports are model output and were treated as data:
before each finding below was folded, the author re-checked it against the code.

## Seat 30 (production code), 2 findings, both P3

1. **30-F1 (P3, writer_reader_drift): the `>=` freshness cut in `DevicePrFlags.ruleFlagOf`.** A row stamped in the
   build's own millisecond reads "not decided" (no PR mark) until the next rebuild. **Answered, kept:** `>=` is the safe
   direction. With `>`, a row EDITED in that millisecond after the rule read the box has a key the rule already knows,
   so it would show the stale answer. Every UI writer's invalidation rebuilds the provider right after its write.
2. **30-F2 (P3): stale comments** in `expanded_exercises.dart`, `home_screen.dart`, `day_detail_sheet.dart` and the
   receipt card still described the stored-flag fallback. **Fixed** (comments only; registry cites re-mapped).

Checked true by seat 30:
- No device reader of the stored flag remains.
- Every server reader of `workout_log_exercises.is_pr` reads the cloud column, which the push fills from the rule.
- The push-loop restructure keeps every ON-path behaviour: owner checks, skip-for-restore reaching the index commit, the
  yield, the tracker exit and the follow-up.
- The restore loop's tracker calls all run in `finally`.
- No Dart or Edge Function consumer breaks on the omitted snapshot keys (the morning-alert `message.ts` refuses a
  missing summary).
- `editLog` / `logExercise` lost only the stored-flag writes.
- `deleteLog` has no lib caller.

## Seat 31 (tests), 5 findings: 2 P2, 3 P3

1. **31-F1 (P2, guard_without_its_mirror): the ban's comment stripper went blind** for the rest of a file after a
   `/*` inside a `//` comment.
   - The stripper looked for `/*` before cutting at `//`, so `// lib/features/*/x` opened a block that never closed.
   - About ten `lib/` files hold such a line (`sync_flags.dart:12`, `induction_service.dart:45`, ...), and
     `exlog_type_field_read_ban_test.dart` had the same copy.
   - **Fixed:** both bans now use the shared string-aware `stripDartComments` (`test/helpers/dart_source_scan.dart`).
     It now keeps a multi-line comment's newlines, so line-keyed guards keep their line numbers.
   - New scanner cases cover a `/*` in a line comment and in a string.
   - Mutants G1/G2: a literal placed in a formerly blind file is now red.
   - Both bans scan the formerly blind files with no offender.
2. **31-F2 (P2): the allowlist matched an allowed line by text only,** so a second `'is_pr': isPr,` (a Hive write
   spelled like the payload key) passed. **Fixed:** the allowlist carries an exact count; the "still exists" check
   compares counts. Mutants G3 and G4 are red.
3. **31-F3 (P3): a vacuous pin** in `exercise_personal_records_writer_to_reader_test.dart`.
   - It was an OR of three substrings over `ai_coach_repository.dart`.
   - **Fixed:** it now pins `'personal_records': _getPersonalRecords(),` and the method signature in
     `ai_snapshot_builder.dart` (where the reader lives), over comment-stripped source. Mutant G6 is red.
   - The write-service `is_pr` absence check now runs on comment-stripped source.
4. **31-F4 (P3): a dangling citation.** `docs/audit/2026_05_24_drift_fix_closures.yaml` (workout-F1) cited the
   deleted `pr_snapshot_uses_pr_set_reps_test.dart`. **Fixed:** it now cites
   `device_pr_rule_coach_readers_behavioral_test.dart` (group "C: exercisePrRepsAtValue") with a dated note.
   Historical plans and specs are left as written.
5. **31-F5 (P3): no `deleteLog` case.** **Fixed:** `edit_log_pr_rescan_test.dart` now has a deleteLog case: the rule
   moves the PR, and the remaining rows hold no `is_pr`. Mutant G5 writes the key through `String.fromCharCodes`, so
   the literal ban cannot see it; it is red by this case alone.

## Seat 32 (records), 11 findings: 4 P2, 7 P3

1. **32-F1 (P2): `sync_workout.dart` inline cite `line: 2433`** (`_syncScheduledWorkouts payload`). It had been stale
   since b3-ii-a: the inline form was missed by the range shifter, and my check compared the non-specific text
   `date,`. **Fixed:** 2423, the `week_number` line.
2. **32-F2 (P2): four docs still described the rescan as live:** `sync.md:645`, `functionality-flow.md` TRAIN-14 and
   COACH-06, and `ai.md:32`. **Fixed.**
3. **32-F3 (P2): registry text named a removed switch:** `device_pr_rule_readers` "unavailable when off ... = today's
   reads", and "The ON path" in `exlog_push_pr_flag`. **Fixed.**
4. **32-F4 (P2): the b3b2c9 mutation count** said 11 mutants against a 9-row table (P1 and P2 ran twice). **Fixed:**
   "9 mutants in 11 runs", plus the fold's G1-G6 section.
5. **32-F5 (P3): two prose cites:** `workout_write_service.dart:281` is now `:280`, and `_runExlogFollowUp 3176-3210`
   is now `3164-3198`, from its doc comment. **Fixed.**
6. **32-F6 (P3):** the receipt entry's range began inside another method's doc comment. **Fixed:** the method's range,
   as the sibling entry has it.
7. **32-F7 (P3):** six device reader entries plus the snapshot row reader listed `fields_read: [is_pr, ...]`.
   **Fixed:** they now list the rule's inputs. The server entries keep `is_pr`, the cloud column.
8. **32-F8 (P3):** a `reader_allow_files` reason said "during rescan". **Fixed.**
9. **32-F9 (P3): the record.** `bpass: pending` until this file existed; set to `accepted` in the fold commit.
   `review_rounds: 3` counts b3-ii-a's rounds; the body states b3-ii-b's two.
10. **32-F10 (P3):** the b3a2f7 diagnose reads as of its own commit. **Fixed:** a "superseded at this head by b3b2c9"
    note.
11. **32-F11 (P3, hint):** `snapshot_contract.yaml` `writer_line` for `pr_timeline_summary`. **Fixed:** 310.

Checked true by seat 32:
- About 80 re-mapped cites have matching text at base and head.
- The new entries (`logExercise 139-358`, `editLog 1374-1527`) are exact.
- The `ai_snapshot_builder` cites from the sync merge are correct.
- Every registry, doc and plan claim about the removed switches and writers matches the code.
- The record's seats and rounds match the plan headings.

## Founder triage notes
None needed: no P0/P1. Pre-launch (CLAUDE.md 1), every account is a test account; the board runs autonomously
(standing go for pushes and merges).

## Tuning entry
- **2026-12-03** - blast-radius platform - 18 findings; 0 false_alarm; tuning:
  - A line scanner that strips `/*` before `//` goes blind after a path glob in a comment. Reuse the shared
    string-aware stripper for every ban, and give the scanner a `/*`-in-a-line-comment case.
  - An allowlist keyed by line text needs a COUNT.
  - Inline `{ file:, line: }` cites and line numbers inside `method:` prose escape a range shifter. Check each by the
    text it should point at, never by a generic line such as `date,`.
  - A test named after what it proves must assert that thing (the P3 tie).
