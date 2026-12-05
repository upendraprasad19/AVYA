---
reviewed_at: 2026-12-03T07:24:46+05:30
staged_against: 9ab2b5d1 (three-dot diff origin/main...HEAD) plus the uncommitted fold round
blast_radius: platform
reviewer: claude-sonnet-via-skill (three fresh seats, context-blind, each in its own detached worktree of 9ab2b5d1: seat A the code lenses, seat B mutation and tests, seat C records, docs, tier and secrets)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 19
verdict: accepted
verdict_note: no P0/P1 from any seat; every finding folded into one fix round or answered in the diagnose doc (docs/diagnoses/2026-12-03-exlog-push-pr-flag-one-rule-4e1b1a.md, section B-pass); founder standing authorisation for the coach-parity board (pushes, merges, deploys)
---

# Code Review (B-pass) - OI-538 Landing 4e-i-b1, PR #404

CI on PR #404 was green on `9ab2b5d1` (full suite, sweeps ran) before the seats were dispatched. No seat found a P0
or P1: no wrong flag pushed, no lost push, no broken reader. The fold round re-ran the touched test files, mutated
every fold (19 fold mutants, all red by the case written for each), ran whole-project analyze (0 warnings, 0 errors)
and the gate loop.

## Seat A (code)

### Finding A1 - P2 - unawaited_no_error_sink / guard_without_its_mirror
- **file:line:** `lib/core/services/sync/sync_workout.dart` `_runExlogFollowUp` catch
- **claim:** `takeFollowUp` clears the contested keys and `dirty`; a throw before the follow-up's pass starts (the session open) reached a catch that only logged, so the debt was lost (a contested key with a current fingerprint is then never force-pushed).
- **status:** fixed. The catch hands back `contested` and `markDirty()` when `passStarted` is false. Row 14c; mutants A1, A1b, A1c red.

### Finding A2 - P2 - guard_without_its_mirror
- **file:line:** `_restoreExerciseLogs` `processed++`
- **claim:** a local row that won (no box write) was counted, so every restore that saw a cloud row fired an extra full-history follow-up.
- **status:** fixed. Counted at the put and the re-key, before the await. Rows 7c, 22, 22b; mutants A2, A2b, A2c red. The plan's round-9 text is marked superseded.

### Finding A3 - P3 - source-grep window loosened
- **file:line:** `test/contracts/sync_natural_key_guard_test.dart` (windows 8000 / 6200)
- **status:** fixed. Repointed to structure (the guards inside `_buildExlogPushBundle`'s body, the push site skips a null bundle and sends `bundle.sets`); three mutants red.

### Finding A4 - P3 - decline wording
- **file:line:** `test/contracts/blast_radius_sync_engine_platform_test.dart` `_declined['lib/core/services/workout_read_service.dart']`
- **status:** fixed. The reason now says the `exlog_` predicate defines the snapshot's membership, names it as a disclosed borderline call and the test that pins it.

## Seat B (mutation and tests)

### Finding B1 - P2 - a follow-up that stops between rows (Z5; Z11)
- **status:** fixed for Z5 (row 13b); Z11 argued equivalent (an abort means the owner changed and the tracker was replaced).

### Finding B2 - P2 - old-tracker follow-up (Z6, Q5, QZ)
- **status:** fixed for Z6 and QZ (row 11b, with the new `debugFollowUpStartHook` seam); Q5 argued equivalent (the tracker is passed synchronously after the `identical` check).

### Finding B3 - P2 - fire-time guards (Z7, Z8)
- **status:** fixed. Rows 12b (simulation pause) and 12c (kill switch).

### Finding B4 - P2 - unconditional restore markDirty (Y10a) and the null-session recontest (Z15)
- **status:** fixed. Y10a red by 7c and 22b; Z15 red by row 21b.

### Finding B5 - P2 - row 24c is a source-grep pin
- **status:** answered. Kept as a presence pin: a behavioral pin needs a seam inside the OFF loop, whose contract is today's loop byte for byte; the ON cadence is behavioral (row 24).

### Finding B6 - P3 - unpinned helper guards (Y15b, Y15c, Y15e, Y16a-c, Z2)
- **status:** Y15b/c/e fixed (stub self-test 2); Z2 fixed (row 23f); Y16a-c answered (teardown hygiene: they protect the next test from a leak, which a passing suite cannot show).

### Finding B7 - P3 - stale cite
- **file:line:** `docs/sot_registry.yaml` `_runExlogFollowUp` prose cite
- **status:** fixed (3176-3210).

## Seat C (records)

### Finding C1 - P2 - blast_radius_mismatch
- **file:line:** the diagnose doc said `blast_radius: account`.
- **status:** fixed (`platform`, impact text names why).

### Finding C2 - P2 - stale registry range
- **file:line:** `docs/sot_registry.yaml` `docs/blast_radius.yaml` paths list `39-681`
- **status:** fixed (`39-720`, the last rule of the list).

### Finding C3 - P3 - three cites on touched files already stale on main
- **status:** fixed (`compileDailySnapshot` 1221, the constructor's `_registerLifecycle()` 170, `week_number` 2434).

### Finding C4 - P3 - `_syncExerciseLogs` / `_restoreExerciseLogs` ranges starting mid-body
- **status:** fixed (551-757 and 1078-1379, doc comment to closing brace).

### Finding C5 - P3 - stale counts and a cite in the diagnose doc
- **status:** fixed (47 cases; `prFlagsOf` line 22).

### Finding C6 - P3 - natural-key window margins thinner than stated
- **status:** fixed with A3 (no window any more).

### Finding C7 - P3 - plan prose cites of the pre-change files
- **status:** fixed (labelled "on main at the time").

## Found while folding

### Finding F1 - P2 - row 17 raced
- **claim:** releasing the held push and the held restore back to back let the restore exit before the push noted Bench (2 red of 4 runs).
- **status:** fixed. The push finishes while the restore is held; 4 of 4 green.

## Tuning entry
- **2026-12-03** - blast-radius platform - 19 findings; 0 false_alarm; tuning: none to the lens set. Instance for guard_without_its_mirror: of two guards on the same debt hand-back (a null session, a user change), the third exit of the same function (a throw before the pass) had none; when a claim clears state, list every exit between the claim and the work and require each to hand it back. Seat B's mutation sweep found 9 unpinned guards on a design that had passed ten plan rounds; a mutation seat with its own detached worktree stays worth its cost on a convergence design.
