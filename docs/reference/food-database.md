---
source: CLAUDE.md §18
migrated: 2026-05-18
status: scaffold
---

# Food Database Reference

**1444 Indian-first foods** (1431 at the V2 expansion, 1444 after diet-food-quality v4) bundled in `assets/data/food_database.json`; `foodBox` holds these bundled and shared library rows (a row with `is_custom` or a `user_id` may still sit there until `SeedService._removeOwnFoodCopies` has run, and no reader returns it). A user's own custom food lives in the per-user `customBox` and is searched from there (OI-557 + OI-212, `FoodRepository.isAccountOwnedRow`): a `foodBox` row with `is_custom` or a `user_id` belongs to an account and no reader returns it. The Postgres `food_database` table mirrors the library (030 seeded 93, 041 expanded to 1431, 213 added the 13 rows the cloud lacked, 212 and 214 corrected vegan tags) so server-side tools like AI coach `suggestMeal` can query them. **Asset = cloud is pinned (OI-700, 2026-12-18):** `test/contracts/food_database_asset_cloud_parity_test.dart` compares the asset's ids (by the v5 rule) and each row's `is_veg` / `is_vegan` with `backups/food_database_cloud_fingerprint.json`, a LIVE read of the table (1444 rows, 630 vegan, 1248 veg after migration 214). Any asset change that adds, removes or re-tags a row fails it until a reviewed migration makes the cloud equal and the fingerprint is re-recorded from the file's own `query` run live after the apply; a migration file naming `food_database` that is not in the file's `migrations_naming_food_database` list fails it too (compared by name: three migrations are date-named). Never compute the fingerprint from the asset. Other columns (macros, names) are not compared.

**Swap-only entries (2026-11-17, diet chart v3, library v7):** 10 rows are catalog entries with `swapOnly: true` (sattu, hemp seeds, peanut, tofu, soy yogurt, garden salad, carrot, cherry tomato, tomato, green beans): the Diet Plan swap sheet offers them, the generator never does, so generated plans are unchanged. Their `is_everyday` flipped to true (the food count is 1444 rows; the 1431 below is the V2 figure).

**V2 expansion (2026-04-26, APK Test #3 batch):** Database expanded from 93 → 1431 items via `assets/data/food_database.json`. Sources: 93 original seed (preserved as F0001-F0093) + 699 manual Indian staples + 228 Western staples + 225 OpenFoodFacts India + 186 fitness supplements. New schema fields: `is_veg`, `is_vegan` (booleans). Build script: `.claude/build_food_db_v2.js`. Re-seeding triggered on app launch via `SeedService._foodLibraryVersion = 2`.

Categories cover staples, street food, restaurant dishes, dairy, pulses, protein, fruits/veg, beverages, sweets, supplements.

Community growth: User adds custom food → Hive (the per-user `customBox`) + Supabase. Admin approves → promoted to global DB. Other users get it via periodic sync + app updates. (The client's community pull no longer runs, OI-568: under own-only RLS it could only read the user's OWN approved rows and copied them into the device-wide `foodBox`. Delivery of other users' approved items to the app is OI-96's product decision.)

**Re-seeding:** if the bundled JSON is updated, regenerate migration via `node .claude/gen_migration_041.js` (V2 generator) or `node scripts/seed_food_database.js` (legacy 93-item generator), then apply. Idempotent (deterministic v5 UUID per docs/architecture/database.md namespace). Neither script names the cloud column `food_database.weight_unit` (migration 202), so a re-run neither sets nor clears it: a library row added to the asset later as `weight_unit: "ml"` needs its own migration that marks the id (`test/contracts/food_database_weight_unit_migration_pin_test.dart` fails until it does).
