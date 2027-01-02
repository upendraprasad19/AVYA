---
branch: oi652-custom-food-created-at-utc
plan: docs/plan-reviews/oi652-custom-food-created-at-utc.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/oi652-custom-food-created-at-utc-bpass.md
---

# Plan: OI-652 — custom food (and saved meal) `created_at` is stamped in UTC

- **Execution mode (decided at start, §4.12.7):** INLINE in this worktree; reviews and the B-pass are context-blind subagents.
- **Tier:** M by the diff (`lib/core/services`, sync-adjacent), blast radius `account` (`scripts/blast_radius_from_diff.dart`): plan review x2, B-pass, record.

## 1. Ground truth (writers and readers by file:line)

**Writers that stamp the phone's local clock with no offset** (`DateTime.now().toIso8601String()` gives `2026-12-07T16:50:14.938217`, no `Z`):

- `lib/core/services/nutrition_write_service.dart:1217` `final now = DateTime.now();` then `:1291` `'created_at': now.toIso8601String()` (custom food, CREATE branch of `upsertCustomFood`).
- `:1381-1383` the EDIT branch: `created_at` is the winning row's value, else `now.toIso8601String()` (a row that had none: the same shape).
- `:955` `final now = DateTime.now();` then `:978` `'created_at': now.toIso8601String()` (`saveMealPreset`, a saved meal; pushed by `sync/sync_nutrition.dart:612-629` into `user_saved_meals.created_at`).
- NOT changed: `:1384` `'updated_at'` (a local-only edit stamp, never in the push projection `sync_community.dart:_projectCustomFood`; its only reader `custom_food_rules.dart:413 customFoodEditStamp` compares for equality of the joined strings, so a format change would only matter for a stamp read before and after; left alone to keep OI-579's adoption rule untouched), `:641` `deleted_at` (a local list entry, not pushed), `:154`, `:899`, `:2139` (already `.toUtc()`).

**Push:** `sync/sync_community.dart:505` `if (src['created_at'] != null) 'created_at': src['created_at']` sends the string verbatim. PostgREST reads a `timestamptz` with no offset as UTC, so 16:50 IST is stored as 16:50 UTC, 5.5 h in the future (measured in the founder's check: stored 16:50:14.938+00 at a server clock of 11:20 UTC).

**Readers that order or collapse by `created_at`, all by STRING compare** (the trap: a UTC `Z` string and an old local-time string no longer sort by instant, so a fix to the writers alone would mis-order every food created before it on the same phone for 5.5 h):

- `lib/shared/repositories/food_repository.dart:71` collapse of rows sharing an id, `:79` the newest-first sort, helper `_createdAt` at `:107-108`.
- `lib/core/services/nutrition_write_service.dart:1335-1337` winner choice in the edit path (`a.compareTo(b) >= 0`).
- `lib/features/nutrition/services/diet_plan_food_search.dart:109-112` `_newestOwnById`.
- Server reader: `supabase/functions/_shared/saved_foods.ts:314` `.order("created_at", { ascending: false })` with a limit of 200 over a real `timestamptz`: correct by instant; wrong only for the existing future-dated rows.
- Readers that already parse: `saved_meal_key_migrator.dart:71-74`, `search_mode_body.dart:359` (that one is `nlog_` rows).
- `custom_food_rules.dart:389` already documents that the cloud returns `+00:00` where the writer stored local time.

**Siblings, same class, out of scope here (filed as ONE new OI, findings go to the next step):** `lib/features/train/repositories/workout_repository.dart:1384` custom exercise `created_at`, `:1703` template `created_at`, `lib/features/nutrition/screens/diet_plan_screen.dart:406`, `lib/core/services/auth_session_bootstrapper.dart:1122` (`users` stub `created_at`), `lib/features/dev/simulation_service.dart:457` (dev only). Not the founder-approved OI-652 and different tables.

## 2. The fix

1. New pure helpers in `lib/core/services/custom_food_rules.dart` (no Flutter import):
   - `String utcInstantStamp(DateTime now)` -> `now.toUtc().toIso8601String()` (named so it cannot be mistaken for `CompletionPromptStore.utcStamp(String)`, `completion_prompt_store.dart:67`, the fix of the same class in diagnose `f3d704`): the one place that says "UTC" for a stored instant (`docs/naming_conventions.md:165`: an `_at` field is an absolute UTC instant). Used for custom foods and saved meals.
   - `int compareCustomFoodCreatedAt(Object? a, Object? b)`: parse both with `DateTime.tryParse`; both parse -> `DateTime.compareTo` (microseconds on the VM; milliseconds on the web, where a same-millisecond tie then falls to the existing later-key / name rule); one parses -> the parsed one is newer than an unparseable or empty one (the string rule for an empty string); neither -> string compare (the old rule). A no-offset string parses as the READING phone's local time: right for the phone that wrote it, the only phone that holds a no-offset string (a cloud row always carries an offset).
2. The three readers use `compareCustomFoodCreatedAt` (`food_repository.dart:71,79`, `nutrition_write_service.dart:1335-1337`, `diet_plan_food_search.dart:109-112`). The `>= 0` and `> 0` operators and the later-key-wins tie rule stay exactly as they are.
3. The writers (`:1291`, `:1381-1383`, `:978`) stamp `utcInstantStamp(now)`.
4. NO push heal (round 2, findings 1 and 2, the idea this plan carried for one revision): normalising a legacy no-offset `created_at` in the projections would change the payload fingerprint of every legacy row, which (a) makes the row look like an unpushed local edit to `shouldAdoptCloudFood` (`localFp == storedFp` fails), so another device's newer edit is never adopted, and (b) re-pushes the FULL stale row over it (`onConflict: 'id'`, saved meal `'user_id,name'`); and it is not sticky (the local string is never rewritten, so a phone that changed zone computes another instant and re-pushes a still wrong value). Rejected. Existing cloud rows are left as they are: future-dated by their phone's offset, which only matters to the coach's newest-200 read for a user with more than 200 saved foods (`saved_foods.ts:314`); a cloud backfill is a live write with no safe single offset, is not part of this unit and is not applied without the founder's own go; parked `upstream_blocked`, `reopen_when: store launch` (root CLAUDE.md section 1: every account is a testing account until then). A heal that touches only `created_at` and cannot race, if ever wanted, is its own design (filed in the sibling OI).
5. No kill switch: a stamp format and a comparator; the old stamp is one reverted line.
6. Stale text corrected in the same commit: `food_repository.dart:107` ("ISO stamps compare as strings"), `custom_food_rules.dart:388-390` (the comment on the `+00:00` form), `docs/architecture/services-detail.md:308`, the `custom_food_mutations` row of `lib/core/services/CLAUDE.md` and the nutrition CLAUDE.md. The `custom_food_mutations` registry line ranges are recomputed from anchors after the edit.

## 3. Tests (fail without the fix)

There is no clock seam (`nutrition_write_service.dart:955` and `:1217` call `DateTime.now()`); the only way to put a "non-UTC clock" under the test is the process zone, and the suite already runs `TZ=Asia/Kolkata` on CI (`.github/workflows/test.yml:28`, `scripts/run_full_suite.sh:44`) while the VPS is UTC. Each test below says which zones it can fail in.

1. `test/contracts/custom_food_created_at_utc_behavioral_test.dart` (real Hive, as `custom_food_edit_behavioral_test.dart`): create a custom food, `saveMealPreset`, and edit a row that had no `created_at`; read the stored `created_at`. UNCONDITIONAL (fails pre-fix in EVERY zone, UTC included, because the old stamp has no `Z`): `DateTime.parse(s).isUtc` and `s.endsWith('Z')`. ZONE-GATED (asserted only when `DateTime.now().timeZoneOffset != Duration.zero`, so a UTC runner does not pass or fail vacuously): the stored instant is within 5 s of `DateTime.now().toUtc()`. An edit of a row WITH a created_at keeps it byte for byte.
2. `test/contracts/custom_food_created_at_compare_test.dart` (pure): `utcInstantStamp(DateTime(2026, 12, 7, 16, 50))` ends in `Z` and equals the `toUtc()` stamp (fails pre-fix in every zone). The comparator: fixtures are built from the RUNTIME zone, not hand-written (`local = DateTime(2026,12,7,16,50)`; old = `local.toIso8601String()`; new = `local.toUtc().add(10 min).toIso8601String()`; the later instant must win), `Z` equals `+00:00`, an empty or garbage stamp loses to a parsed one, both unparseable fall back to the string rule. The inversion the old string compare gets wrong needs an offset above 10 minutes: those cases assert only under a non-zero offset (the CI zone) and say so; the equal-instant and fallback cases hold everywhere.
3. Reader tests (CI-zone dependent for the same reason, fixtures built from the runtime zone): `FoodRepository._ownFoods` with two rows of one id returns the later by INSTANT; the edit path picks the same winner; `_newestOwnById` the same. Each fails when its reader is put back on the string compare, under the CI zone.
4. Push shape through `SyncHarness` (`test/sync/custom_food_values_sync_test.dart`; the saved-meal domain through `saved_meal_skip_test.dart`'s `writesTo('user_saved_meals')`): a row stamped by the writer is sent with a UTC value (fails pre-fix in every zone: no `Z`); a LEGACY no-offset row is sent VERBATIM, unchanged, and its fingerprint is unchanged (pins that the heal is NOT done); a row carrying an offset is sent verbatim. The reader tests (3) add an EQUAL-instant case (`Z` against `+00:00`) across all three readers, because `food_repository` keeps the later key (`>= 0`) while `_newestOwnById` keeps the first (`> 0`): a mutant that changes only one of them must redden.

**Mutations (rule 21):** (a) revert `:1291` to `now.toIso8601String()` -> test 1 reddens in any zone; (b) put `food_repository` back on `compareTo` -> test 3 reddens under IST; (c) make the comparator ignore the instant -> tests 2 and 3 redden under IST; (d) flip `>= 0` to `> 0` in `food_repository` only -> the equal-instant case reddens. Each is run under `TZ=Asia/Kolkata`.

## 4. Out of scope and decisions

- No migration, no cloud write, no Edge Function. Client only; reaches users with the next APK / web deploy.
- SoT registry: extend `custom_food_mutations` (created_at is UTC; the comparator is the one reader rule; the projection normalises); nested `lib/core/services/CLAUDE.md` row text updated; naming (section 4.7): `utcInstantStamp` (and how it differs from `CompletionPromptStore.utcStamp`), `compareCustomFoodCreatedAt` appended to `docs/naming_conventions.md`.
- `updated_at` (`:1384`) is left alone: local only, never pushed, and its only reader (`customFoodEditStamp`, `custom_food_rules.dart:413`) compares for equality.
- Findings go to the next step: the sibling writers above, now also `health_write_service.dart:93,141,185,515` and `lib/features/profile/models/app_notification.dart:67`, are filed as ONE new OI (`scripts/mint_oi.sh`), together with the old-cloud-rows residue; not folded in.
- Recurrence (root CLAUDE.md 4.1.5, rule 22): the same class as diagnose `f3d704` (the completion tile's `created_at` in local time); the diagnose doc is the FULL template with `related_bugs: [f3d704, 0addc4]` and `recurrence:` stating it. There is no gate for a local `toIso8601String()` into a `_at` field; the sibling OI is the evidence for one.
- Registry: the line ranges of EVERY concept that cites `nutrition_write_service.dart`, `sync_community.dart`, `food_repository.dart` or `sync_nutrition.dart` (`custom_food_mutations`, `custom_food_delete`, `custom_food_lock`, `custom_food_values`, `custom_food_unit`, the saved-meal hash index) are recomputed from anchors after the edit.
- Restore order (stated): `restore-user-snapshot/paged_reads.ts:~109-114` reads custom foods by `created_at` ascending and the client keeps the first row per lower-cased name; the writers' change moves only NEW rows, so which of two same-name rows survives a restore is unchanged for rows already stored.
- Round 1 disposition: M1 and M2 folded (tests rewritten with zone-honest fixtures); m1 (compareTo), m2 (sibling list), m3 (park with `reopen_when: store launch`), m4 (the projection heal, chosen), m5 (docs and names) folded.
