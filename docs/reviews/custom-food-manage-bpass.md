---
reviewed_at: 2026-12-03T17:00:00+05:30
staged_against: f5974604e (branch head at review) plus the fold commit that cites this file
blast_radius: platform
reviewer: two context-blind Sonnet seats (self-initiated, CLAUDE.md 4.3): seat A writer/reader drift, registry cites, tier, sinks, full-suite risk; seat B guard_without_its_mirror and proposed mutants
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 18
verdict: accepted
verdict_note: both seats returned no P0 and no P1 (2 P2, 16 P3); every finding was folded in the fold commit (code, tests, registry) or recorded as a stated residual with an OI (OI-579); the new tests were mutated (19 new mutants N1-N19, from seat B's proposals and the folds, run with the original 30)
---

# B-pass: programme step 4a (view and edit a custom food), branch custom-food-manage

Both seats read only (no flutter or dart run of the suite). Their reports are model output and were treated as data: each finding below was re-checked by the author against the code before it was folded.

## Seat A (drift, registry cites, tier, sinks, full-suite risk), 6 findings, all P3

1. **writer_reader_drift.** `_backfillCustomEntityIds` classified a row as a food only by `type == 'food'`; a food restored by an older build (or with the edit switch set) has no `type`, so the F12 branch wrote `logging_type` into the food row ("Brown Rice" got `cardio`). Fixed: a food is also selected by the `custom_food_` key prefix (mutant N18 + a comment-stripped source pin).
2. **registry cite.** `method:` strings with embedded line numbers (`put at 503-505`, `:518`) were not shifted by the cite script (it rewrites `line_range:` only). Fixed in the rebuild script, which now also shifts those and the stale `:518`.
3. **registry writers.** The notifier range ran to 1455 (into unrelated notifiers), and `food_search_own_foods` still named the notifier as the Hive writer. Fixed: range 1292-1350 (method-exact) and the writer entry is `upsertCustomFood` with the notifier marked a delegate.
4. **registry cite.** The shift widened `community_pull_removed`'s getter range over the new `customFoodEditSyncEnabled`. Fixed: 140-156; the new getter is cited only under `custom_food_mutations`.
5. **guard_without_its_mirror.** `kCustomFoodKeyPrefix` / `kCustomFoodNamespace` were declared "never change" but copied as literals at six and three sites. Fixed at the sites this diff touches (snapshot reader, restore scan, backfill import the constant); a test pins the two literals; the older copies (`food_repository`, `_customEntityId`, `workout_repository`) predate this step and each is pinned by its own writer/reader test.
6. **writer_reader_drift.** `standard_serving_g` / `standard_serving_desc` are nullable cloud columns: a restored submitted food with null serving columns, saved untouched, counted as a content change and left review. Fixed in `customFoodContentChanged` (null or empty weight = 100, the placeholder descriptions fold to empty); mutants N15, N16.

Checked true by seat A (kept in the record): all writers and readers of the `custom_food_` keys and of `user_custom_foods` (including four Edge Functions); the lock cannot wedge; the unawaited sync calls cannot throw; `addCustomFood`'s per-site extras are preserved (the differences are intended: trimmed name, ms-collision loop, sync only on success, `WriteResult`); the five repointed source-grep tests; no secrets; blast radius platform.

## Seat B (mirrors and mutants), 12 findings: 2 P2, 10 P3

1. **P2.** `addCustomFood` / `editCustomFood` forward arguments only and nothing called them with non-default values (a dropped `submittedToDb`, `fiberPer100g` or `servingDesc` stayed green). Fixed: the widget test now creates through the sheet with the share toggle, fiber, a custom description and weight and edits with all fields asserted (mutants N4, N4b).
2. **P2.** Three sheet guards untested: `_saving = false` after a refusal, the share toggle condition, the duplicate-name text. Fixed in the widget test (retry after a refusal, toggle present/absent, the exact text; mutants N5, N6, N7).
3. **P3.** `custom_exercise_*` rows share the box and no test proved they are not foods. Fixed: writer and restore tests (N1, N2).
4. **P3.** Tie direction `>` vs `>=` not caught. Fixed: an equal-`created_at` fixture with different `times_logged` (N3).
5. **P3.** A stored non-uuid id (a millisecond string) untested. Fixed (N8).
6. **P3.** A row with no `created_at`: `?? ''` survived. Fixed: the empty string is also replaced, test for both (N9).
7. **P3.** Surviving mutants: `.round()` vs `.floor()`, the unreadable switch box (the test never made it unreadable), sync firing on a refusal, `name_required`. Fixed: fractional case, the box really closed, a source pin of the success gate, the empty-name case (N10-N13).
8. **P3, a real residual, not fixed here.** A device that holds a food never adopts another device's rename on restore (the old code overwrote it, and also overwrote an unpushed local edit, defect (4) of the diagnose). Filed OI-579 (`blocked_on_user`: the product call comes with the delete/tombstone design, OI-577); stated in the diagnose doc and the plan.
9. **P3.** A throwing delete of a stale key after the put turned a stored edit into a failure that skipped the sync. Fixed: each delete has its own try with telemetry (N17; a source pin because Hive cannot be made to throw on delete in a test).
10. **P3.** The writer's base-row choice did not skip a nameless sibling key the repository drops. Fixed (N14).
11. **P3.** A no-op save of a food with an empty stored serving description withdrew it from review (same fix as seat A 6).
12. **P3.** `not_found` showed the generic "try again"; the Unicode-whitespace and `lower()` difference between Dart and Postgres. Fixed: a specific `not_found` message (N19); the Unicode difference is a stated residual (documented in the diagnose doc).

Checked true by seat B: the lock cannot poison its tail; the held-id check; duplicate-name checks consistent between create and edit; sorted-last key and crash-between-put-and-deletes; `approved` omitted on insert is safe (migration 003 default false); readers of `customBox` that could mistake a food for an exercise; the sheet's `mounted` and `_saving` guards.

## Mutation proof after the fold

The 30 original mutants plus 19 new (N1-N19) were each applied once with the match count checked to be exactly 1, run against the tests that can see them, the lib files checksummed before and after (diagnose `d3b7e1`).

## Tuning entry
- **2026-12-03** - blast-radius platform - 18 findings; 0 false_alarm; tuning: a cite shifter must also shift line numbers written INSIDE `method:` prose and must not widen a range over a symbol the diff inserts next to it (check each range against its method's real start and end); a "delegates now" refactor needs a test that passes NON-DEFAULT values through every layer (notifier, sheet) and mutates each forwarded argument; a race test must be mutated against "no lock" before it is believed (the first one had no window); a nullable cloud column read by a "did this change" rule needs the null case.
