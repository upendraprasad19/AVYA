---
reviewed_at: 2026-12-03T08:10:00+05:30
staged_against: aaeda09ff (PR 405 head, CI green) plus the fold commit that cites this file
blast_radius: account
reviewer: two context-blind Sonnet seats (self-initiated, CLAUDE.md 4.3): seat 1 read side + tests, seat 2 one-shot delete + records + claims
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 18
verdict: accepted
verdict_note: both seats returned no P0 and no P1; every P2 and P3 was fixed in the fold commit and the new tests were mutated (9 new mutants, all red)
---

# B-pass: programme step 3 (OI-557 + OI-212), PR 405

Two seats, each told not to trust the diff's own tests. Every finding was re-checked by me against the code before
a fix. Neither seat found a P0 or P1. Lenses run: all six above plus the record-consistency lens; secrets_in_tree
came back clean (no keys, tokens or URLs in the diff), blast_radius_mismatch clean (every edited path measures
`account` or `feature`, nothing touches `hive_service.dart`, `guarded_box.dart` or `sync/**`).

## Seat 1 (read side and tests)

### Finding 1 - P2 - guard_without_its_mirror
- **file:line:** `test/contracts/food_search_own_foods_writer_to_reader_test.dart`
- **claim:** no test put a `custom_exercise_` row in `customBox`; widening the own-read prefix to `custom_` stayed green.
- **status:** fixed: test "the own-food read takes the custom_food_ prefix ALONE"; mutant M24 red.

### Finding 2 - P2 - guard_without_its_mirror
- **file:line:** `lib/shared/repositories/food_repository.dart:31`
- **claim:** `isAccountOwnedRow` shapes beyond the two fixtures were unpinned (`user_id: null` / `''`, `is_custom: false` / `'true'`).
- **status:** fixed: shape-table test; the decided answers are `user_id: null` shared, `user_id: ''` owned (any non-null marks it), a string `is_custom` is not the bool. Mutants M25, M26 red.

### Finding 3 to 6 - P3 - test gaps and comments
- an id-less row (id from the key suffix), a blank or missing name, the `created_at` tie rule (later key), the name tiebreak: fixed in one test, with the fixture made so key order and name order DISAGREE (the first draft would not have caught a removed tiebreak, found by running it: M30). Mutants M28, M29, M30, M31 red.
- the header comment said one public static (there are two): fixed. `docs/reference/food-database.md` said `foodBox` holds ONLY bundled rows and gave the mirror count without a caveat: reworded, mirror stated as of migration 041.
- the sentence about a future service-role community food was a claim with no test: reworded and pinned (finding 9 of seat 2).
- own-first crowding (a user with `limit` or more matching own foods sees no library rows): stated in the `search` doc comment; accepted (the user's own foods are what they asked for first).

## Seat 2 (delete, records, claims)

Tried and clean: the one-shot delete cannot remove a non-account row (bundled asset 1444 rows, 0 `user_id`, 0 `is_custom`), cannot throw out of `seedIfNeeded`, does not run on every launch, runs before the fast path at all six call sites, races harmlessly with the pull and with an overlapping run, loses nothing beyond the stated loss.

1. **P2** nested `lib/features/nutrition/CLAUDE.md` said the pull's food AND exercise are ignored by every reader (false for exercises): fixed, the exercise leg now says NOT filtered.
2. **P2** "the bunched device-check list" existed nowhere in the repo: fixed, `docs/plans/2026-12-01-signout-foodlog-followups.md` now has step 3b and a "Device checks" section naming the step 3 checks.
3. **P2** no debugging-skill bug-class entry (CLAUDE.md 5.1): fixed, class 2.182 in `bug-classes.md` plus its index row.
4. **P3** `sot_registry.yaml` `SeedService._()` cite 38 should be 41: fixed.
5. **P3** `diet_plan_free_pick` cited `food_repository.dart` `40-100` for `getCustomFoods`: now `51-104`.
6. **P3** plan and diagnose cited `user_repository.dart:1280` / `:1279`; the `configBox` clear is 1279 and the `customBox` clear 1275: fixed.
7. **P3** food-database.md attributed 1431 to 1444 to "swap-only entries": reworded (V2 expansion, then diet-food-quality v4).
8. **P3** mutant bookkeeping (M6 skipped, "equivalent" true only today): plan section 4 now says own-vs-own de-dup is covered by M17 and test (d), and own-vs-shared is equivalent today (an admin promotion into a global library would make it load-bearing).
9. **P3** no test for a shared row with neither key but `source: 'community'`: added to the reader test and the removal test; mutants M27, M32 red.
10. **P3** registry `custom_food_mutations` listed `customFoodProvider` (a void notifier) as a reader: replaced by `your_foods_section.dart` `_collectCustomFoods` (110-126).
11. **P3** plan promised a context-budget re-record, a CLAUDE.md pitfall, the review file and `bpass: accepted`: the review file and record fields are in this commit; the budget is within band (CI Audit Gates green) and the plan text now says so; no pitfall row was added, the registry row carries the rule.
12. **P3** diagnose front matter `line: 127` pointed into a doc comment: now 133.

Could not verify (seats had no dart or network): the 580-test and mutant counts (rerun by me, 34 of 34 red) and live RLS (checked by me against `pg_policies`).

## Founder triage notes
Not applicable: no finding needed a founder decision.

## Tuning entry
- **2026-12-03** - blast-radius account - 18 findings; 0 false_alarm; tuning: a fixture whose key order and sort order agree cannot see a removed tiebreak (run the mutant before believing the pin); a registry reader that names a void provider reads as coverage (check what the cited symbol actually reads).
