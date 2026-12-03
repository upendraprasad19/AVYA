---
source: CLAUDE.md §18
migrated: 2026-05-18
status: scaffold
---

# Food Database Reference

**1444 Indian-first foods** (1431 until the diet chart v3 swap-only entries) bundled in `assets/data/food_database.json`; `foodBox` holds ONLY these bundled and shared library rows. A user's own custom food lives in the per-user `customBox` and is searched from there (OI-557 + OI-212, `FoodRepository.isAccountOwnedRow`): a `foodBox` row with `is_custom` or a `user_id` belongs to an account and no reader returns it. Same rows are mirrored to Postgres `food_database` table (migration 030 seeded 93; migration 041 expanded to 1431) so server-side tools like AI coach `suggestMeal` can query them.

**Swap-only entries (2026-11-17, diet chart v3, library v7):** 10 rows are catalog entries with `swapOnly: true` (sattu, hemp seeds, peanut, tofu, soy yogurt, garden salad, carrot, cherry tomato, tomato, green beans): the Diet Plan swap sheet offers them, the generator never does, so generated plans are unchanged. Their `is_everyday` flipped to true (the food count is 1444 rows; the 1431 below is the V2 figure).

**V2 expansion (2026-04-26, APK Test #3 batch):** Database expanded from 93 → 1431 items via `assets/data/food_database.json`. Sources: 93 original seed (preserved as F0001-F0093) + 699 manual Indian staples + 228 Western staples + 225 OpenFoodFacts India + 186 fitness supplements. New schema fields: `is_veg`, `is_vegan` (booleans). Build script: `.claude/build_food_db_v2.js`. Re-seeding triggered on app launch via `SeedService._foodLibraryVersion = 2`.

Categories cover staples, street food, restaurant dishes, dairy, pulses, protein, fruits/veg, beverages, sweets, supplements.

Community growth: User adds custom food → Hive (the per-user `customBox`) + Supabase. Admin approves → promoted to global DB. Other users get it via periodic sync + app updates. (Until OI-568 lands the client's community pull can still write the user's OWN approved food into `foodBox`: under own-only RLS that is all it can read; every reader ignores such a row.)

**Re-seeding:** if the bundled JSON is updated, regenerate migration via `node .claude/gen_migration_041.js` (V2 generator) or `node scripts/seed_food_database.js` (legacy 93-item generator), then apply. Idempotent (deterministic v5 UUID per docs/architecture/database.md namespace).
