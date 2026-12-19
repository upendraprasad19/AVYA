---
reviewed_at: 2026-12-03T16:05:00+05:30
staged_against: 025660bc4 (three-dot diff origin/main...HEAD) plus the uncommitted fold round
blast_radius: platform
reviewer: claude-sonnet-via-skill (three fresh seats, context-blind: seat A the code and reader lenses, seat B mutation in its own detached worktree of 025660bc4, seat C the records)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 10
verdict: accepted
verdict_note: no P0, P1 or P2 from any seat; every P3 folded or answered (diagnose docs/diagnoses/2026-12-03-exlog-canonical-name-b2b6c1.md, section "B-pass (PR 411) and its fold"); founder standing authorisation for the coach-parity board (pushes, merges, deploys)
---

# Code Review (B-pass) - OI-538 Landing 4e-i-b2b, PR #411

CI on PR #411 was green on `025660bc4` (full suite, sweeps ran) before the seats were dispatched. No seat found a P0,
P1 or P2. Seat A walked every reader of an exercise-log `exercise_name` in `lib/` and `supabase/functions/` (91 sites)
and found each one normalised, improved or not an exercise-log row. Seat B ran 7 mutants of its own (3 red, 2 green
and equivalent, 2 green and real). Seat C re-opened every structured registry cite of the three changed files and
found 11 that were wrong on `origin/main` already and that this diff had shifted without checking.

## Seat A (code and readers)

### Finding A1 - P3 - guard_without_its_mirror (doc attachment)
- **file:line:** `lib/core/services/workout_write_service.dart` (the new helper sat inside `_resolveLoggingType`'s doc block)
- **claim:** dartdoc attached the resolver's text to `storedExerciseNameFor`; the resolver had no doc.
- **status:** accepted, folded: the resolver's doc block sits above `_resolveLoggingType` again (the helper is now at :373).

### Finding A2 - P3 - writer_reader_drift (test reach)
- **file:line:** `test/contracts/exlog_canonical_name_behavioral_test.dart`
- **claim:** the header named the push as a tested reader; no test calls it; the coach-then-Train case asserted only the end state.
- **status:** accepted, folded: the stored name is asserted after each log; the header says the push half (a private builder that copies the stored name) is read from source.

### Finding A3 - P3 - guard_without_its_mirror (community predicate)
- **file:line:** `workout_write_service.dart` `storedExerciseNameFor` (`v['source'] == 'community'`)
- **claim:** stricter than `ExerciseRepository.isAccountOwnedExerciseRow` (community AND `user_id`): a shared community row with no `user_id` never names.
- **status:** answered, kept on purpose: no such row exists (the pull is removed, OI-568) and a rollback of the pull re-adds rows WITH a `user_id`; another account's spelling must never become this user's. Stated in the diagnose.

### Finding A4 - P3 - unawaited_no_error_sink (ownership exception)
- **file:line:** `workout_write_service.dart` `storedExerciseNameFor` customBox `catch`
- **claim:** `GuardedBox.rawBox` throws `HiveOwnershipException` on a foreign session; swallowed silently, untested shape.
- **status:** answered: `logExercise` reads `workoutBox` (the same guard) first, so a real mismatch fails there through the existing catch; in the helper any throw means "no custom names" (the library still matches). The closed-box case stands in for the shape; stated in the diagnose.

## Seat C (records)

### Finding C1 - P3 - writer_reader_drift (registry cites)
- **file:line:** `docs/sot_registry.yaml`, 11 structured cites of `workout_write_service.dart` wrong on `origin/main`, shifted by this diff without checking; 5 more borderline; 5 stale free-text cites.
- **status:** accepted, folded: every one re-cited against the current file (whole-method ranges where the parity gate checks the method; deleteLog 1591-1674, moveExerciseLogs 1112-1344, logExercise 140-360, markCompleted 637-767 and its no-prior-schedule branch 700-709, newTemplateKey/upsertTemplate 1686-1746, deleteTemplate 1756-1795, `_rescanPrFor` 530-551, upsertScheduled 769-858, coach_logged OR 1286-1296; free text :281, :913, :948-953, :829, :769, :863-873). `check_sot_registry_parity.dart` PASS.

### Finding C2 - P3 - doc comment splice
- **status:** same as A1, folded.

### Finding C3 - P3 - diagnose test count
- **claim:** "24 new tests" was 23 (7 + 16).
- **status:** accepted, folded: 25 after the fold (7 + 18), stated with the per-file split.

### Finding C4 - P3 - plan-review record
- **claim:** `bpass: pending` and the review file absent.
- **status:** expected before the B-pass; folded (`bpass: accepted`, this file).

## Seat B (mutation, 7 mutants)
N1 getter `!= true` -> `== null`: red (1). N2 customs read `exercise_name`: red (3). N3 ambiguity compares lower-cased:
red (2). N6 `_rescanPrFor` with the caller's name and N7 `exlogKey` with the stored name: green, equivalent (both
normalise; the author's note agrees).

### Finding B1 - P3 - guard_without_its_mirror (raw fallback)
- **claim:** `?? exerciseName.trim()` survived: no test pinned the caller-name fallback as raw.
- **status:** accepted, folded: two cases (an unknown name with outer spaces, an ambiguous one) store the caller's text raw; the mutant (author's M15) now reddens 2.

### Finding B2 - P3 - guard_without_its_mirror (half-read box)
- **claim:** adding to the shared list inside the loop (a half-read customBox leaks a partial list) survived.
- **status:** answered, stated: a real Hive box cannot be made to throw mid-iteration from a test; the temp-list rule stays and is recorded as intended, not pinned (diagnose).

## Founder triage notes
Not required (founder standing authorisation, 2026-12-03).

## Tuning entry
- **2026-12-03** - blast-radius platform - 10 findings; 0 false_alarm; tuning: none to the lens set. Instance for writer_reader_drift (inserted-lines sub-check): a cite shifter that maps every cite through the hunks faithfully carries cites that were ALREADY wrong (11 here, some inside the wrong method entirely); a shift is not a check, so re-open each shifted cite's method on the new file, and prefer whole-method ranges where the parity gate checks the method name. Instance for guard_without_its_mirror: a fixture set that pins the RAW return of a matched name can still miss the raw return of the fallback branch; mutate every return of a "keep it raw" function, not only the main one.
