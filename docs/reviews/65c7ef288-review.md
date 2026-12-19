---
reviewed_at: 2026-12-18T06:11:38+05:30
staged_against: 65c7ef288
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, blast_radius_mismatch, secrets_in_tree, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 5
verdict: accepted
verdict_note: accepted by the author session on the founder standing rule of 2026-12-16 (every finding terminal, CI green on the fold commit before the merge)
---

# Code Review - 65c7ef288 (PR 559, coach one-rule Batch 5 PR 3, OI-599)

Scope read: `_shared/diet_filter.ts`, `suggestMeal.ts` defaultHandler, `diet_plan_food_search.dart`, seed bump, asset edit, SQL draft + local rehearsal + pin test, registry rows, OI-599 / OI-699, diagnose doc, `supabase/functions/CLAUDE.md`, `lib/features/nutrition/CLAUDE.md`, `docs/sot_registry.yaml` ranges. Work was done in a private clone at `.../scratchpad/bpass559` (head 65c7ef288); the shared worktree was not touched.

## What held up (verified, no finding)

- Port vs app on real data: I recomputed, for veg / vegan / eggetarian / pescatarian, the set of asset rows the OLD handler path offered (query tag filter + `animalRowAllowed` / `veganRowAllowed`) and the set the NEW path offers (`passesFoodType` + capsule + `veganRowAllowed`). Both sets are identical on all 1,444 rows (veg 1248/1248, vegan 638/638, eggetarian 1283/1283, pescatarian 1339/1339, 0 added, 0 removed). So on the bundled library nobody is newly offered a food outside their type, and nobody loses one. The only changed answers come from the carbs cap (finding 1).
- Old app vs new app family rule over the 1,444 names: exactly one name changes family (`F0775 Sushi Roll (Veg)`: null -> fish). It is `is_veg` true / `is_vegan` true, so no food-type verdict moves.
- Regex semantics: I compared Dart `RegExp(r'\s')` / `RegExp(r'\w')` against JS `/\s/` / `/\w/` for every code point below U+30000: identical sets. `\b`, the global rewrites and `$1` are the same in both. Only `toLowerCase()` differs (finding 3).
- Kill switch: I ran the 76 recorded golden cases against `git show origin/main:.../suggestMeal.ts` (the old file, copied as a scratch module): 76 of 76 equal the golden, 0 diffs. So the golden really is the old code's output, and the switch-on path equals it (mutants M10, M12, M13 redden 9, 4 and 2 tests).
- SQL draft: `bash test/sql/coach_vegan_tags_local.sh` -> ALL PASSED (10 cases): a missing row or an already-false row aborts and changes nothing, happy path moves exactly the five rows, a second run aborts on the guard and changes nothing, the inline rollback restores the start state byte for byte. The loop is one `DO` block, so it is a single statement and atomic even where `SET LOCAL lock_timeout` is a no-op outside a transaction (that only warns).
- Seed bump: `origin/main` is still at `_foodLibraryVersion = 11`, so v12 does not collide. `is_vegan` is read in `lib/` only by `passesDiet` (`diet_plan_generator.dart:1369`) and the search; the tests that count vegan rows (`server_diet_filter_parity_test.dart` 638, the Deno asset test) were updated. Saved plans key on ids, which do not change.
- `docs/sot_registry.yaml` ranges: the `seed_service.dart` ranges shift by +6 (hunk `@@ -273 +273,7`), the `diet_plan_generator.dart` range by +8 (hunk `@@ -23,0 +24 / -234,0 +236,7`), both done correctly; the `suggestMeal.ts` ranges were re-derived to 285-614 / 205-614 and cover `ownNameAllowed` through the end of `defaultHandler`.
- Secrets: no credential-shaped literal in the diff (`grep` for `sk-`, `rzp_live_`, `AKIA`, `-----BEGIN` over the changed files: none). Blast radius of the 29 changed paths computed with `scripts/blast_radius_from_diff.dart`: `platform`, as the brief states.

## Finding 1 - P2 - guard_without_its_mirror

- **file:line:** `supabase/functions/_shared/tools/nutrition/suggestMeal.ts:446-451` (the `LOW_CARB_PLAN_NOTE` branch) with the ranking at `:565-581`; text of the note at `:255`.
- **claim:** Removing the per-food cap for Low carb (and a vegan on Keto) and replacing it by a note that says "prefer the lower-carb ones and say the carbs" does not deliver what the note promises. The tool returns only the top five by protein density (`candidates.sort` has no carbs term, `topPicks = candidates.slice(0, 5)`), so the model has no lower-carb option to prefer: all five picks can be high-carb, and protein powders (excluded under any cap before) are back at the top. The old code (25 g cap, supplements excluded) was strictly safer for the mirror case "a PRO Low carb user asks what to eat": the new code is WORSE than what it replaced there. The founder chose "follow the app" (choice 1b), but the app's Low carb is enforced by the day's carbs target in the plan generator, which the coach tool does not have; the note is the only mitigation and it cannot act on five fixed picks.
- **verification:** Ran the real handler (`suggestMealTool.handler`) over the 1,444 asset rows through the repo's `fakeSb`, PRO caller, `remainingKcal: 800, remainingProteinG: 40`:
  `veg low_carb -> Protein Shake (Whey + Milk) c36 | Protein Pudding c20 | Munch Chocolat en poudre c50 | Protein Smoothie (Whey + Banana + Milk) c63 | Mass Gainer Shake (with Milk) c140`.
  Before the change the same request was capped at 25 g per serving with `category != supplements`. `non_veg low_carb` likewise returns c36 / c20 / c50 / c63. The diff's own test asserts the powder IS offered (`suggestMeal_test.ts` "OI-599: PRO low carb ... NO per-food cap": `names(res).includes("Soy Protein Isolate")`), so this is the intended outcome, not an accident; what is not pinned is that the model can do anything useful with the note.
- **suggested-fix:** Keep the founder's "no hard cap" but make the note true: for `low_carb` (and vegan Keto) sort ties and near-ties by carbs ascending, or keep `category != supplements` for any strategy other than Balanced, or drop the "prefer the lower-carb ones" sentence and have the tool put each pick's carbs first in the note so the model tells the user plainly. Whichever is chosen, add a handler test on a fixture where five protein-dense high-carb rows outrank a low-carb row and assert what the answer holds.
- **status:** fixed. Verified by reading the ranking and re-running the handler: the five picks came from protein alone. Folded: a Low carb plan (Low carb, or a vegan on Keto) lists the picks KNOWN to hold at most 25 g carbs per serving first (a preference, never a filter: no food is dropped for its carbs, so the answer cannot empty), protein powders stay out as they did under the cap, and the note says exactly that (`LOW_CARB_PREFER_CARBS_G`, `LOW_CARB_PLAN_NOTE`). Tests `B-pass 1` (two) in `suggestMeal_app_diet_filter_test.ts`; mutants f1-f5, f8-f10 red. The preference is the coach's own ranking (the app has no suggestion list): registry `own:` row.

## Finding 2 - P3 - asserted_fixture_value (test gap, mutant survives)

- **file:line:** `supabase/functions/_shared/tools/nutrition/suggestMeal.ts:501` (`if (appFilter) rows = rows.filter((r) => passesFoodType(r, type));`) and its tests in `suggestMeal_app_diet_filter_test.ts`.
- **claim:** Nothing pins that the non-egg branch judges rows by the NARROWED `type` (the model's `isVeg` turns an eggetarian / pescatarian into `veg`) and not by `userType`. A regression that passes `userType` there stays green in all 107 Deno tests of the four suggestMeal / diet_filter files.
- **verification:** Mutant M22, `passesFoodType(r, type)` -> `passesFoodType(r, userType)` at `:501`: `deno test` over `_shared/diet_filter_test.ts`, `suggestMeal_app_diet_filter_test.ts`, `suggestMeal_test.ts`, `suggestMeal_own_foods_test.ts` printed `ok | 107 passed | 0 failed`. Real impact today is nil: on the asset only two `is_veg = true` rows hold an egg or fish word (`F0229 Paneer Bhurji`, `F0775 Sushi Roll (Veg)`) and both pass either way, which is why the mutant is nearly equivalent; but the next row tagged `is_veg: true` with a fish word that the old name rule would hide from a vegetarian would flip.
- **suggested-fix:** Add one handler case: a pescatarian caller with `isVeg: true` and an `is_veg: true` row whose name is in `EXACT_NON_VEG_NAMES` (or a row the veg rule rejects but the pescatarian rule admits via the family exception, e.g. an `is_veg: true` row named "Egg Bhurji"); assert it is not offered.
- **status:** fixed. Test `B-pass 2` in `suggestMeal_app_diet_filter_test.ts` (a row tagged vegetarian named as a non-veg list entry, eggetarian / pescatarian / non-vegetarian with `isVeg`); the reviewer's M22 is red with it (f6). The same mutant on the two-query path (f7) is equivalent: that branch runs only when `type` equals `userType`.

## Finding 3 - P3 - writer_reader_drift (Dart vs JS runtime semantics)

- **file:line:** `lib/features/nutrition/services/diet_plan_food_search.dart:100-110` (`searchNameFamily`: `rawName.toLowerCase()`) vs `supabase/functions/_shared/diet_filter.ts:107-109` (`rawName.toLowerCase()`).
- **claim:** The port's "gives the app's verdict" claim assumes `toLowerCase()` is the same function on both sides. It is not: Dart's table differs from V8's. The documented fixture (library rows, 107 hand rows) is ASCII-dominated so no test can see it. A name with a capital dotted I (U+0130) lower-cases to `i` in Dart and to `i` + U+0307 in JS, so "FISH" typed with U+0130 matches `fish` in the app and not in the coach (and 437 more code points differ, mostly Cherokee, Georgian, Armenian). The asset has four non-ASCII names, none affected; a community or user-typed name could be.
- **verification:** `dart run cc.dart` vs `deno run cc.ts` over every code point < U+30000: the `\s` and `\w` class lists are byte-identical; the `toLowerCase` maps differ (Dart-only `304>105`; JS-only 438 entries incl. `304>105+775`, `895>1011`, `4295>11559`, `5024>43888`). Files in the scratchpad (`cc_dart.txt`, `cc_ts.txt`). Not reachable for any current library row (checked all 1,444 names for non-ASCII). Library rows only: saved foods go through the coach's own lists.
- **suggested-fix:** Either lower-case both sides with an ASCII-only fold (map A-Z only) and say so in both comments and the fixture header, or add hand rows with U+0130 and one Georgian letter to the fixture so a divergence is recorded as a known `own:` difference.
- **status:** stated. Verified as written (no library name is affected). A stated limit in the header of `_shared/diet_filter.ts` and in the diagnose doc: the two runtimes lower-case a few hundred non-ASCII letters differently; every pattern word is ASCII. Not changed: an ASCII-only fold would change the app's existing behaviour for accented names, which no measurement asked for.

## Finding 4 - P3 - writer_reader_drift (stale count in a comment this diff makes false)

- **file:line:** `supabase/functions/_shared/tools/nutrition/suggestMeal.ts:454-455` ("1,241 veg, 637 vegan in the asset").
- **claim:** The bounded-read comment states library counts that were already stale (veg is 1,248 in the asset, `server_diet_filter_parity_test.dart` pins 1248) and that this diff moves again for vegan (643 before, 638 after the five tags; the comment says 637). The comment justifies the literal `limit(500)`; a reader trusting it believes the vegan pool is under the limit by a different margin than it is. Also `suggestMeal_test.ts:367` says "643 ... 637 before" without saying 638 now.
- **verification:** `python3` count over `assets/data/food_database.json` printed `(True, True): 638, (True, False): 610, (False, False): 196`, so veg rows 1,248 and vegan 638; `grep -n "1,241\|637 vegan" suggestMeal.ts` -> `:454`, `:455`.
- **suggested-fix:** Reword to "about 1,250 veg and 640 vegan rows in the asset" (round, no pinned figure), or cite the parity test's pinned counts.
- **status:** fixed. The comment now says about 1,250 veg and 640 vegan rows; the test comment names 638.

## Finding 5 - P3 - blast_radius_mismatch (process record absent from the branch)

- **file:line:** `docs/plan-reviews/` (no `coach-one-rule-b5c.md`); `docs/reviews/` (no B-pass file for this head).
- **claim:** The diff is platform tier (28 code, test, doc paths; `assets/`, `supabase/functions/_shared/`, `seed_service.dart`), and CLAUDE.md section 4.12.3 makes the merge-to-main commit require `docs/plan-reviews/<branch>.md` with `bpass: accepted` at platform. The branch has none yet (the diagnose doc says the plan "converged at plan review 5"). Batch 5 PR 2 added its record in a separate follow-up commit (`9159e3f9d docs(plan-review): record ...`), so this is probably the same order, but a merge before the record is added fails CI's `check_plan_review_record_exists.dart` on `main`.
- **verification:** `git diff --name-only origin/main...HEAD | grep -E "plan-reviews|reviews/"` printed nothing; `ls docs/plan-reviews | grep b5` lists only `coach-one-rule-b5.md` and `coach-one-rule-b5b.md`;
  the 29 paths given as positional arguments to `scripts/blast_radius_from_diff.dart` printed `Blast-radius: platform`.
- **suggested-fix:** Add `docs/plan-reviews/coach-one-rule-b5c.md` (review_rounds >= 2, `ground_truth_verified: true`, `verdict: converged`, `bpass: accepted` citing this file once its verdict line is the bare `verdict: accepted`) in the PR before `land_pr.sh`.
- **status:** fixed. `docs/plan-reviews/coach-one-rule-b5c.md` is added in its own commit before the merge, citing this file.

## Mutants run (own copy, head 65c7ef288; results from `deno test` over `diet_filter_test.ts`, `suggestMeal_app_diet_filter_test.ts`, `suggestMeal_test.ts`, `suggestMeal_own_foods_test.ts`, and for the Dart side `server_diet_filter_parity_test.dart` + `diet_plan_food_search_test.dart`)

Mutants the author did not list, or lists only in general terms; red = at least one real assertion failure, not a load error (each apply confirmed by an exact-once match count):

| id | mutant | result |
|---|---|---|
| M1 | port: drop the vegan `is_vegan == null` missing-tag clause | red (2) |
| M2 | port: rewrites not global (`new RegExp(p)` without `g`) | red (2) |
| M3 | port: eggetarian egg exception removed | red (3 tests) |
| M4 | port: pescatarian egg exception removed | red |
| M5 | `itemCarbCapFor`: Keto cap for vegan too | red |
| M6 | `itemCarbCapFor`: Low carb also capped at 6 | red (2) |
| M7 | handler: non-egg branch skips `passesFoodType` | red (2) |
| M8 | handler: egg-branch veg rows unfiltered | red (1) |
| M9 | handler: capsule check dropped | red (2) |
| M10 | handler: kill-switch polarity inverted | red (9) |
| M11 | handler: `stored ?? "non_veg"` in the cap lookup | SURVIVES, equivalent (a failed read forces `strategy = balanced`, cap is null either way) |
| M12 | handler: off path takes the new cap function | red (4) |
| M13 | handler: off path uses `passesFoodType` for the is_veg=false rows | red (2) |
| M14 | handler: `veganRowAllowed` removed | red (4) |
| M15 | Low carb note dropped | red (2) |
| M16 | Low carb note only for Keto | red (2) |
| M17 | port: `row.is_veg === undefined` instead of `== null` | red (3) |
| M18 | port: `!row.is_vegan` instead of `=== false` | SURVIVES, equivalent (a null `is_vegan` already returned false two lines above) |
| M19 | port: exact non-veg names not applied to veg | red (2) |
| M20 | port: name not lower-cased | red (6) |
| M21 | port: meat check after fish check | red (2) |
| M22 | handler: non-egg branch judged by `userType` not `type` | SURVIVES (107 passed): finding 2 |
| M23 / M24 / M25 / M26 | handler selects no tags / tags on the off path too / only `is_vegan` / only `is_veg` | red (1 each: the select-string test) |
| N4 | cap 6 -> 7 | red (10) |
| N5 | capsule rule only for eggetarian | red (2) |
| N7 | veg-narrowed skips the port | red (1) |
| N8 | `EXACT_NON_VEG_NAMES` truncated to 8 | red (1, fixture test) |
| N9 | vegan: tag check removed, name list only | red (1, fixture test) |
| D1 | app: veg user also needs `is_vegan` | red (3) |
| D2 | app: no `$1` substitution in rewrite | red (8) |
| D3 | app: `family: null` | red (31) |
| D4 | app: only the first rewrite | red (10) |
| D5 | app: missing-tag guard removed | red (4) |
| D6 | app: catalog-id family dropped | SURVIVES, expected (the diff documents that the name rule alone gives every verdict on the bundled rows; any divergence would redden the fixture compare) |

SQL: `bash test/sql/coach_vegan_tags_local.sh` ALL PASSED. Golden: 76 of 76 cases equal the old code's output (scratch copy of `origin/main`'s `suggestMeal.ts`). Dart parity + pin + search tests: `All tests passed!` (131 tests).

## Not verifiable from here (PLAUSIBLE only, not findings)

- The diagnose doc's tier-4 claim of a read-only live SELECT (1,431 cloud rows, none with a missing tag, the five ids present with `is_vegan` true): no database access here. If one live `is_veg` or `is_vegan` were NULL, `passesFoodType` would hide that row from everyone but a non-vegetarian (and the `.eq("is_vegan", true)` query would not return it for a vegan anyway); the migrations (`041_food_database_seed_v2.sql:15-16`) give the columns `DEFAULT TRUE` / `DEFAULT FALSE`, nullable, so an explicit NULL is possible but nothing in `supabase/migrations/` writes one.
- Cloud has 1,431 rows against the asset's 1,444 per the diagnose doc; the draft's per-row guard would abort (changing nothing) if one of the five ids were among the missing 13.

## Founder triage notes

All five findings are terminal: four fixed in the fold commit on this branch, one stated (finding 3). Fold mutants: f1-f10 in the diagnose doc, 9 red, 1 equivalent.

## Tuning entry
- **2026-12-18** - blast-radius platform - 5 findings; 0 false_alarm; tuning: lens 6 gains the shape below (a recurring shape worth a line in the guard_without_its_mirror lens: when a hard filter is replaced by a note to the model, check the model can act on it from the rows the tool still returns).
