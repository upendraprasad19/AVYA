---
bug_id: a59977
date: 2026-12-03
batch: foodsearch-own-foods
status: fixed
blast_radius: account
symptom: >
  OI-557 and OI-212 (programme step 3). Two faces of one fault. (1) A custom food that
  account A adds on a phone or browser can be found in the FOOD SEARCH (Log Food, Search
  tab) by account B on the same phone or browser: `CustomFoodNotifier.addCustomFood`
  wrote the food into the per-user `customBox` AND, as a second copy, into the
  device-wide `foodBox`, which `FoodRepository.search` reads, which every account on the
  device shares and which sign-out never clears (`UserRepository.clearAllData`: "NEVER
  cleared: exerciseBox / foodBox"). (2) A custom food that comes back from the cloud (a
  new phone, a reinstall, a restore) is NOT searchable: `_restoreCustomFoods` writes only
  the per-user `customBox`, and the search never read it (OI-212: "search never reads
  customBox"). The creating device hid (2) behind the very copy that causes (1).
concept: >
  A reader of a DEVICE-WIDE box must never return a row that belongs to an ACCOUNT, and
  the one reader of an account's own data must read the box that is scoped to the account.
  The shared library (`foodBox`, 1444 bundled rows) and a user's own foods (`customBox`)
  are two sources behind ONE reader; the account-owned marker (`is_custom == true` or a
  `user_id`) is the exact line between them.
sot_registry_entry: >
  food_search_own_foods (new, with its behavioural test path); custom_food_mutations
  (its description claimed "food-search reads customs", false until now: corrected, it
  stays presence_only, its readers gain the repository); every cite of food_repository.dart,
  seed_service.dart, nutrition_provider.dart and search_mode_body.dart recomputed by text.
writers:
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method: "CustomFoodNotifier.addCustomFood — wrote the same map to customBox AND foodBox (the foodBox put is REMOVED; from the first commit ef878afbe)", line: 1299 }
  - { file: lib/core/services/sync/sync_community.dart, method: "_restoreCustomFoods — writes the whole cloud row (user_id, approved, no type, no is_custom) to customBox['custom_food_<id>'] only; UNCHANGED, the OI-212 half is fixed on the READ side", line: 433 }
  - { file: lib/core/services/sync/sync_community.dart, method: "syncCommunityItems food leg — the SECOND writer of an account's row into the shared foodBox (own approved rows only: RLS is own-only); NOT CHANGED here, OI-568 / step 3b", line: 491 }
  - { file: lib/core/services/seed_service.dart, method: "_removeOwnFoodCopies (new, top of seedIfNeeded) — the one-shot delete of the copies already on devices", line: 406 }
readers:
  - { file: lib/shared/repositories/food_repository.dart, method: "search / getById / getAll / getByCategory / getCategories / getIndianFoods / getCustomFoods — the ONE reader: own foods first through the guarded customBox, shared rows through _sharedRows which skips an account-owned row", line: 133 }
  - { file: lib/features/nutrition/widgets/log_food_modes/search_mode_body.dart, method: "_SearchResultsList — the ONLY lib reader of FoodRepository.search; now shows the trailing Yours tag", line: 170 }
  - { file: lib/features/nutrition/screens/diet_plan_screen_swap.dart, method: "swap 'Search any food' — getAll + getCustomFoods (its own is_custom skip stays as defence)", line: 88 }
  - { file: lib/features/nutrition/services/diet_plan_generator.dart, method: "legacy generator getAll (kill-switch path only) — no longer sees the user's custom foods as plan candidates (deliberate; they have no meal_fit)", line: 146 }
  - { file: lib/features/nutrition/widgets/your_foods_section.dart, method: "_collectCustomFoods — reads customBox directly; UNCHANGED (a re-saved food is listed twice until step 4)", line: 110 }
hive_key_prefix: custom_food_ (customBox) — unchanged.
hive_key_formula: "'custom_food_' + DateTime.now().millisecondsSinceEpoch (local) / 'custom_food_' + <cloud id> (restore) — unchanged."
sync_methods: none changed.
restore_methods: none changed.
cloud_table: user_custom_foods
cloud_columns: "id, user_id, name, calories_per_100g, protein_per_100g, carbs_per_100g, fat_per_100g, fiber_per_100g, standard_serving_desc, standard_serving_g, calories_std, protein_std, carbs_std, fat_std, times_logged, submitted_to_db, approved, created_at (no is_custom, no type)"
contract_test_path: test/contracts/food_search_own_foods_writer_to_reader_test.dart
related_bugs: [a5d29c]
recurrence: >
  Class 2.1 (writer/reader field drift), second face: a reader written for the shape the
  LOCAL writer produces (a foodBox copy with `is_custom`) is blind to the shape the
  RESTORE produces (a customBox row with `user_id`, no `is_custom`): APK Test #15.4 /
  `a5d29c` fixed it for the exercise picker, diet chart v3 for the diet-chart search, and
  this is the main food search, the third instance. The mirror class
  (`feedback_mirror_probe_on_a_back_path_and_stale_spread`): fixing the one writer the
  author hit left a SECOND writer of the same shared copy, the community pull, found only
  by the plan review (round 1) and the exercise leg of the same pull by the mirror probe.
ist_handling: not_applicable — no date key; `created_at` ISO stamps are compared as strings only to pick the newest of two rows with one id (the rule `diet_plan_food_search.dart` uses).
cross_account_guard: >
  This IS the cross-account fix. After it, no reader of `foodBox` returns an account's
  row, whoever wrote it, and the user's own foods are read from the per-user `customBox`
  through the GUARDED box (which serves empty during a sign-out wipe, an auth/Hive
  disagreement and the owner-null window). Stated residual, tracked: the community pull
  (`sync_community.dart`, food leg into `foodBox`, exercise leg into `exerciseBox`) still
  writes the signed-in user's OWN approved row into a shared box, because RLS on
  `user_custom_foods` and `user_custom_exercises` is own-only (live `pg_policies`
  2026-12-03). For foods that row is invisible to every reader (`user_id`); for
  EXERCISES it is NOT filtered at all and another account can see it. Both legs are
  OI-568, programme step "3b", a platform-tier sync unit. This batch does NOT claim "no
  cross-account copy remains".
provider_invalidations: none added.
telemetry_op_types: >
  recordNonFatal reason seed_service_remove_own_food_copies (the one-shot delete threw; the
  flag stays unset so the next launch retries). The own-food read swallows silently on
  purpose (it runs on every keystroke; wrapUserScopedBox already logs its own windows).
forbidden_patterns_checked: >
  No raw `Hive.box` from a widget (the Search tab goes through FoodRepository). No new public
  INSTANCE member on FoodRepository (eight test fakes `implements` it; the one public
  addition is a static). No `foodBox.clear()` (cross_account_isolation_test pins its
  absence; the delete is `deleteAll(keys)` of account-owned rows only). No `debugPrint` swallow
  without telemetry in the two files `no_silent_debugprint_in_services_test` covers. The
  one-shot flag is in `migrationBox` (device-lifetime), not `configBox` (cleared at every
  sign-out). No edit of `sync_community.dart`, `hive_service.dart` or `guarded_box.dart`
  (each would lift the batch to platform tier: a kill switch, the sync-engine import test).
proposed_fix: >
  ONE rule: the food search shows the bundled foods (device-wide `foodBox`) and the
  SIGNED-IN user's own foods (`customBox`); a `foodBox` row that belongs to an account
  (`FoodRepository.isAccountOwnedRow`: `is_custom == true` or a `user_id`) is never read.
  `FoodRepository._sharedRows` skips such rows for every read; `_ownFoods` reads the guarded
  `customBox` (key prefix `custom_food_` alone, newest `created_at` per id, one `try` per row
  and one outer `try` for the states that throw); `search` lists own foods first as COPIES
  tagged `is_custom: true`, then the shared rows, de-duplicated by id, `limit` in total;
  `getById` falls back to the own food. `addCustomFood` stops writing `foodBox` (and its now
  pointless `DietPlanGenerator.clearCache()` and import go). `SeedService._removeOwnFoodCopies`
  runs at the top of `seedIfNeeded` (before the fast path, every caller) and deletes the
  account-owned rows already in `foodBox`, once per device behind
  `migrationBox['food_box_own_copies_removed_v1_done']`, never throwing. The Search tab shows
  a trailing accent "Yours" tag on an own row (asked of `FoodRepository.isOwnFoodResult`, the
  word the diet-chart sheet already uses).
  No kill switch (account tier needs none: `docs/blast_radius.yaml:20-25`; rollback is a
  revert; the filter, not the delete, is the safety).
regression_test_planned: >
  test/contracts/food_search_own_foods_writer_to_reader_test.dart (real Hive, 17 tests (13 at build time, 4 added by the B-pass): a
  cloud-shaped own food found first, tagged, the stored row untouched; two accounts on one
  device, B never finds A's food whatever the old writer left in the shared box, A finds it
  again; every reader of `foodBox` ignoring a legacy copy and a pulled row, with the
  copies' own `category`/`is_indian` so each reader is exercised; the real pulled shape
  with the same id as an own row: one hit, the own macros; newest `created_at` wins under
  the LOWER key; `limit` and own-first with a library food of the same name; `getById` of
  an own food and not another account's; TOTAL in four classes of box state (auth/Hive
  disagreement, signed out with no owner, a closed box, a corrupt row beside a good one);
  the REAL `addCustomFood` leaves no `foodBox` key and one `customBox` row and the food is
  found; a guard that the bundled asset has no `is_custom`/`user_id`),
  test/contracts/food_box_own_copies_removal_behavioral_test.dart (6: account-owned rows
  only, flag in migrationBox surviving a configBox clear, once, a failing delete leaves the
  flag unset and retries, an unopened migrationBox, the FAST path of the real
  `seedIfNeeded`, two overlapping calls), test/widgets/food_search_own_food_mark_test.dart
  (the Search tab: own row first with the tag, library row of the same name untagged, a tap
  logs the OWN row's macros). The code was written before the tests, so there was no
  red-first run: the protection is the mutation proof.
  MUTATION PROOF: 25 mutants at build time and 9 more after the B-pass (M24 to M32, 34 in all; the 25 are listed below, the 9 are in plan section 4), each applied once to one source file with the match count
  checked to be exactly 1 (`scripts` harness in the session scratchpad), run against the test
  files that can see it, the original bytes restored (diffed against a backup copy
  afterwards: no difference). Result: 34 red (25 + 9), 0 survivors, every failure a real assertion,
  no load or compile error. Killed by: M1 search ignores own foods (8 red, incl. the widget);
  M2 getAll unfiltered (2); M3 getIndianFoods unfiltered (1); M3b getById serving a shared
  account-owned row (3); M4 `addCustomFood` writing foodBox again (1, ONLY the real-writer
  test sees it: the filter hides a re-introduced put); M5 own after shared (2); M7 limit not
  applied in the own loop (1); M8 getById without the own fallback (3); M12 own rows
  untagged (3); M13 predicate without the user_id term (4, incl. the removal tests); M14
  without is_custom (8); M15 the predicate also hiding the user's own rows (9); M16 outer
  catch rethrowing (2: the signed-out and closed-box states); M16r rawBox read + rethrow (3,
  adds the disagreement state); M16b no per-row guard (1); M17 oldest created_at wins (1);
  M20 the tag on every row (1); M21 the stored map tagged in place (2); M22 the own-result
  helper `isOwnFoodResult` always true (1) and M23 always false (1) (added when Gate 19
  flagged the raw `is_custom` read in the Search tab file: the tag is asked of the
  repository, not read from the key; M12 / M20 re-run on the final code); M9 the removal
  deleting every source-tagged row (6); M10 the flag set before the work (1); M11 the flag in
  configBox (5); M18 the call below the fast-path return (2); M19 no flag (1).
  EQUIVALENT, stated, not run: own-vs-shared id de-dup in `search` (an own id is a UUID or a
  cloud id and a bundled id is `F####`, they never collide; the case is forced only by the
  pulled-row test, where the row is hidden by the filter first). Test (i), the asset guard,
  passes with or without the fix by design: it protects the permanent filter.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "food_repository.dart, seed_service.dart, nutrition_provider.dart, search_mode_body.dart; flutter analyze --no-fatal-infos on the whole project: 0 warnings, 0 errors." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "foodBox no longer receives an account's food; the copies already there are deleted once per device (migrationBox flag); customBox is read through the guarded box; real-Hive tests including a two-account switch and four box states." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "backups/live_schema_columns.json user_custom_foods: no is_custom, no type, user_id present; no schema change." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "Live 2026-12-03 (read-only): user_custom_foods holds 2 rows, 0 approved, so no device holds a pulled copy from the live project yet." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "Live pg_policies 2026-12-03: user_custom_foods_select_own and user_custom_exercises_select_own, (SELECT auth.uid()) = user_id, no other SELECT policy: the client community pull can read only the caller's own rows (the root of OI-568). No policy change." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "No request shape changed; the sync of a new custom food (syncCustomItemsNow, pushSnapshot) is untouched and still fired by addCustomFood (the `sync_gap_test` and `nutrition_redesign_sync_test` source pins pass)." }
impact_analysis: >
  Stated imperfections. (1) THE LOSS, plainly: a legacy foodBox copy is ownerless (no
  user_id; the id is a v5 of user and name and cannot be inverted), so after this change it is
  invisible to everyone whether or not it is deleted. It was the ONLY surviving copy of that
  food only if the food was never pushed AND its owner's customBox was cleared at sign-out
  (`user_repository.dart:1275`). Rare, every account is a testing account (CLAUDE.md section
  1), and the price of "never another account's food"; accepted. (2) The pull leak stays OPEN
  under OI-568 (cross_account_guard above): invisible for foods, VISIBLE for exercises. (3) A
  re-saved custom food is still listed twice in YOUR FOODS (`your_foods_section.dart` reads
  customBox directly) until step 4; the search shows one row, the newest. (4) The swallow in
  the own-food read means an ownership exception no longer trips the main.dart force-sign-out
  handler the old rawBox read could: acceptable for a read-only search. (5) The legacy diet
  generator (the `disable_curated_diet_plan` kill-switch path only) no longer sees the user's
  custom foods through `getAll`; they carry no `meal_fit`, so it never picked them. (6) The
  search list is a plain synchronous read: a food restored or added while the tab is open
  shows on the next keystroke, as before. (7) `created_at` is compared as a string: a local
  naive ISO stamp against a cloud offset stamp is rare (a restore skips a name it already
  holds) and `diet_plan_food_search.dart` uses the same rule. (8) A second web tab keeps an
  in-memory foodBox until reload, and an old-build tab can put a copy after the flag is set:
  the permanent filter hides both; only the delete is one-shot. Device check added to the
  bunched list: restore on a second device finds the food; a second account on one device
  does not.
---

# The food search reads your own foods, and no other account's

## Writer / reader map

See the front matter. The fault is two writers of one account-owned row into the
device-wide `foodBox` (`addCustomFood`, removed here; the community pull, OI-568) and one
reader (`FoodRepository`) that read `foodBox` only. The own food lives in the per-user
`customBox` and is now read there.

## The rule and the marker

`FoodRepository.isAccountOwnedRow(row) = row['is_custom'] == true || row['user_id'] != null`.
It is exact for every writer: the bundled asset (1444 rows, 22 keys, no `is_custom`, no
`user_id`: a guard test), the legacy copy (`is_custom: true`, no `user_id`), a pulled row
(`user_id`, no `is_custom`). A future service-role community food with neither key stays
visible, which is the intent. The filter is permanent; the one-shot delete is hygiene.

## What was cut or split, and why

The plan reviews (three rounds, `docs/plan-reviews/foodsearch-own-foods.md`) first put the
community pull in this unit; round 2 showed that edit alone made the batch platform tier (a
kill switch, a new sync-engine import that fails `blast_radius_sync_engine_platform_test`, a
repointed paging test, the exercise readers). CLAUDE.md 4.12.1 (reviews keep surfacing new
issues: the unit is too large) split it: the read side, the writer stop and the delete are
account tier and ship here; the pull, both legs, one sync-tier unit, is OI-568 before step 4.
