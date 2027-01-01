---
reviewed_at: 2026-12-03T12:10:00+05:30
staged_against: 45fa281e3 (PR 408 head, CI green) plus the fold commit that cites this file
blast_radius: platform
reviewer: two context-blind Sonnet seats (self-initiated, CLAUDE.md 4.3): seat A writer/reader drift, cites, blast-radius, unawaited sinks and full-suite risk; seat B guard_without_its_mirror and proposed mutants
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 13
verdict: accepted
verdict_note: both seats returned no P0 and no P1; every P2 and P3 was fixed in the fold commit, the new tests were mutated (8 new mutants N18-N25 proposed by seat B, run with the original 17)
---

# B-pass: programme step 3b (OI-568), PR 408

Both seats read only (no flutter or dart run). Their reports are model output and were treated as data: each finding below was re-checked by the author against the code before it was folded.

## Seat A (drift, cites, tier, sinks, full-suite risk)

1. **P2 writer_reader_drift.** `docs/sot_registry.yaml` concept `exercise_media_fields` cited `exercise_media_resolver.dart` 19-32; the diff inserts a line at line 6 of that file (a comment edit), so the range was stale. The cite shifter had been run only over the four files the author knew he edited (the "every file type / every file the diff touches" sub-check). Fixed: 18-33 (starts at the doc comment). Method note: map the cites of EVERY file in `git diff --stat`, including comment-only edits.
2. **P3 stale prose.** Seven places still described the pull as live or cited the already-stale `sync_community.dart:502`: the registry (`:16190` and the paging concept), `plate_resolver.dart`, `exercise_media_resolver_test.dart`, `exercise_plate_resolver_test.dart`, `docs/architecture/sync.md:102` (the "Periodically" row), the file header of `sync_community.dart`, the call-site comment in `sync_service.dart`, `sync_retry_controller.dart:103`, and a historical closure ledger cite (`coach-measurement-entry.closure.yaml`, `sync_flags.dart:255-256`, already stale on main). Fixed. `exercise_monogram.dart:4` names "community exercises synced from user_custom_exercises" meaning restored customs, not the pull: left, on purpose.
3. **P3 tests overstate account switching.** The test named "another account ... never sees" does not switch accounts (the stub harness has no real sign-out). Renamed, and the closure text of OI-568 gains the third amendment (the done-when's account-switch test became "the shared pool holds no row of the account after the pull", asserted on raw keys).
4. **P2 process.** No `docs/plan-reviews/community-pull-own-rows.md` in the diff. Added in the fold commit (`review_rounds: 2`, `verdict: converged`, `bpass: accepted`, `bpass_review` this file).
5. **P3 UNVERIFIED by the seat: an older build projecting columns.** Checked by the author: the pull's first version (`a83b9a862`) already used `.select()` with no column list, so every pulled row carries `user_id`; no older shape exists.
6. Scope note: OI-569 rides in this diff (minted, stated in the commit message). No change.
Checked true by seat A: the new function matches step 3's `_removeOwnFoodCopies` line for line plus one leg; no secret-shaped literal; the kill switch is met in substance (opt-out polarity, old body verbatim, tests pin default, `false`, unreadable box, switch-on, OI-570 tracks removal); live own-only RLS and 0 approved rows; the only writers into the two boxes; no test other than the new and repointed ones calls `syncCommunityItems`; the repointed setUp key changes no other group; the four seed upgrade tests are green for the right reason.

## Seat B (mirrors and mutants)

7. **P2 test gap: the "nothing to delete" path** (the common production state, 0 approved rows live) was never asserted: a mutant setting the flag only when something was deleted stayed green. Fixed: a test that deletes nothing and still sets the flag (N18).
8. **P2 test gap: the failure telemetry** was unpinned (an emptied catch stayed green). Fixed: the failing-delete test installs `debugOnRecordNonFatalForTests` and asserts exactly one report with this function's reason (N19).
9. **P3 awaits and order unobservable at runtime** (Hive applies `deleteAll` in memory before its first await; the flag is in another box). Fixed: a comment-stripped source pin of the order (food delete, exercise delete, flag; the call awaited right after step 3's and before the fast path) (N20, N21, N22).
10. **P3 the food leg was not independent of step 3's twin predicate.** Fixed: the fixture gains a legacy `is_custom` food with no `user_id` and no `source`, deleted only by the food predicate (N23).
11. **P3 the getter's catch direction** is unpinned in a release build (tests run in debug). Fixed: a source pin of `catch (_) { return true; }` and the opt-out polarity (N24).
12. **P3 stale header cite** `sync_community.dart:499-506` in `community_equipment_normalize_behavioral_test.dart`. Fixed.
13. **P3 id-keyed readers** (`tool_confirm_card.dart:403`, `tool_dispatcher.dart:2187`, `swap_exercise_diff.dart:105`): UNVERIFIED by the seat. Checked by the author: each reads `exerciseBox.get(id)` and then falls back to `customBox` by id or by scan, so a plan row that held the pulled copy's cloud id still resolves to the owner's own custom. Written into the plan (3.3) and the diagnose.
Also taken: the slow path of the real `seedIfNeeded` (informational finding) gets a test; the shape table gains a non-String `user_id` (N25).

## Founder triage notes
None needed: no P0 or P1.

## Tuning entry
- **2026-12-03** - blast-radius platform - 13 findings; 0 false_alarm; tuning: a cite shifter must map the cites of EVERY file in `git diff --stat` (a comment-only edit shifts a cite too), not the files the author remembers editing; a flag set after a delete needs a test of the delete-nothing path (the common state) and a pin of the failure report, not only the throwing path; a test that reads through a filtering reader cannot see a leak the filter hides (assert raw box keys).
