import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart'
    show compute, debugPrint, visibleForTesting;
import 'package:flutter/services.dart' show rootBundle;
import 'package:hive_flutter/hive_flutter.dart' show Box;

import 'package:icanbefitter/shared/repositories/exercise_repository.dart';
import 'package:icanbefitter/shared/repositories/food_repository.dart';

import 'error_telemetry.dart';
import 'hive_service.dart';
import 'library_retired_ids.dart';
import 'singleton_lifecycle_registry.dart';

// Top-level function required by compute() — runs in a background isolate.
// Parses a JSON array string into a Map keyed by each item's 'id' field.
Map<String, dynamic> _parseJsonToIdMap(String jsonString) {
  final List<dynamic> items = json.decode(jsonString) as List<dynamic>;
  final Map<String, dynamic> result = {};
  for (final item in items) {
    final map = item as Map<String, dynamic>;
    final id = map['id'] as String?;
    if (id != null) result[id] = map;
  }
  return result;
}

/// Seeds bundled JSON assets into Hive on first launch.
///
/// Exercises (200+) and foods (5,000) are shipped inside the APK as JSON
/// and parsed into their respective Hive boxes exactly once.
///
/// JSON parsing runs in a background isolate via [compute] to avoid
/// blocking the main thread during first-launch seeding.
///
/// Uses granular flags (`seeded_exercises`, `seeded_foods`) so that if
/// one asset fails (corrupt file, disk full), the other can still succeed
/// and the failed one retries on next launch.
class SeedService {
  SeedService._() {
    _registerLifecycle();
  }
  static final SeedService _instance = SeedService._();

  /// Tech-debt audit 2026-05-20 / A7 (B5 D9-D10) — prefer
  /// `ref.read(seedServiceProvider)` over `.instance`. SeedService
  /// reads shared boxes (exerciseBox / foodBox), so the reset hook is
  /// a no-op today — the Provider exists for parity + future-proofing
  /// (a seed-version cache would gain a natural reset target here).
  @Deprecated(
      'Use ref.read(seedServiceProvider) — singleton path will be removed after full migration')
  static SeedService get instance => _instance;

  /// Tech-debt audit 2026-05-20 / A7 — register cross-account reset
  /// hook. SeedService reads exerciseBox + foodBox (shared, not
  /// user-scoped) so its operation is genuinely user-agnostic — there
  /// is no leak vector today. The hook is wired anyway for parity:
  /// any future cache (seed-version memo, parsed manifest) gains a
  /// canonical reset target.
  void _registerLifecycle() {
    SingletonLifecycleRegistry.register('SeedService', _onUserChanged);
  }

  /// A7 — invoked from [SingletonLifecycleRegistry.notifyUserChanged].
  /// No-op today (seed state is shared across users).
  void _onUserChanged() {
    // Intentionally empty — seed data is shared across all users.
  }

  static const String _exerciseAssetPath = 'assets/data/exercise_library.json';
  static const String _foodAssetPath = 'assets/data/food_database.json';

  /// Legacy flag — kept for backward compat with existing installs.
  static const String _seededKey = 'seeded';

  /// Granular flags — one per asset, so partial failures are retried.
  static const String _exercisesSeededKey = 'seeded_exercises';
  static const String _foodsSeededKey = 'seeded_foods';

  /// Bump this integer whenever the bundled exercise_library.json changes
  /// (new exercises added, existing exercises modified). On app launch, if the
  /// stored version is less than this, exercises are re-seeded. putAll() is
  /// idempotent — existing entries are overwritten with the same data while
  /// new entries are added.
  // v7 (⑥ slice A): equipment_needed normalized to EquipmentVocab.canonicalTokens.
  // v8 (Batch 13-A): gains-only equipment_tier deepening (90 rows) + 9 stubs E252-E260
  //   normalized to the 38-key schema (incl. injury tags — closes the E252 knee hole) +
  //   E261 Bodyweight Rear Delt Raise added. Re-seed heals the malformed stub rows in Hive.
  // v9 (Batch 13-B): comprehensive injury_contraindications tagging — 26 under-tagged rows
  //   gained tags + 2 existing rows deepened (GHD Sit Up, Good Morning). Closes the empty-[]
  //   safety holes (hinges/rows/overhead served to injured users). injury_contraindications
  //   is NOT a cloud column → no migration 074 re-apply.
  // v10 (OI-89): the equipment restore. 31 rows recovered the distinctions the
  //   2026-08 normalizer destroyed (87 tokens -> 11), 9 corrected by name evidence,
  //   12 new rows added, and equipment_tier RE-DERIVED from equipment_needed for
  //   every row -- the drop-side pass the 13-A entry said would come later. Without
  //   this bump the retag is inert for every existing install, which is the whole
  //   point: Chin Up keeps shipping to bodyweight users off the stale box.
  // v11 (exercise plates): demo_slug + demo_pair on 165 rows; the three dead
  // image URL fields removed. Re-seed rewrites every row in place via putAll.
  // v12 (Batch A library data repair, docs/plans/2026-10-22-library-data-repair.md):
  //   136 coaching-text rows un-shifted (OI-149) and every cue list split into
  //   one cue per item; 7 duplicate rows retired into their twins (name_aliases
  //   + merged_ids, and the prune below deletes them from existing installs);
  //   E172/E163 label typos; 19 start/end plate swaps; 2 wrong drawings removed.
  // v13 (Batch B1, docs/plans/2026-10-22-library-core-list-pool.md): core-list
  //   selection fields added to every row (core_levels, discipline,
  //   gym_availability, requires_coaching, high_impact; optional variant_family,
  //   slot_focus, slot_pattern (copied into target_focus / movement_pattern and removed
  //   by v27), skill ladder keys); five safety-direction injury
  //   tags (Task 1b). New keys only, read by CoreListSelector (behind
  //   enable_core_list_pool until Unit 1B-F made it the only picker); no cloud
  //   column (plan Ruling 2).
  // v14 (injury re-check, docs/plans/2026-10-23-library-injury-recheck.md, d30de7):
  //   the founder rejected the 13-B "kept safe for variety" carve-out, so 104 rows
  //   gained 148 injury_contraindications tokens (additions only; Push Up is now
  //   wrist + shoulder, Chin Up elbow only). injury_contraindications is NOT a
  //   cloud column -> no migration. Without this bump the tags are inert for every
  //   existing install (library_seed_v14_upgrade_behavioral_test.dart).
  // v15 (Batch C1, docs/plans/2026-10-25-library-batch-c-new-rows.md): the library
  //   gains 629 rows (ids G####, N##) built from scripts/data/library_batch_c_source.json
  //   by scripts/add_library_batch_c_v15.js, each with injury tags from
  //   library_injury_additions_v15.json; E274 target_focus Upper Back -> Mid Back.
  //   Nothing is removed (Batch C2). Without this bump the new rows never reach an
  //   existing install (library_seed_v15_upgrade_behavioral_test.dart).
  // v16 (Batch M1, docs/plans/2026-10-27-library-batch-m1-media-data.md): the 617
  //   rows that have a Wardroom animation gain media_slug, media_version and
  //   media_source (scripts/data/library_media_v16.json, written by the media stage
  //   of scripts/add_library_batch_c_v15.js). Nothing reads them until Batch M2.
  //   A later media_version change reaches an installed copy only if this constant
  //   is bumped again (library_seed_v16_upgrade_behavioral_test.dart).
  // v17 (OI-443 data step, docs/plans/2026-11-01-library-old-rows-media.md): 137 of
  //   the 285 original rows gain the same three keys from the founder's picks
  //   (docs/audit/library-old-rows-media-input.json; held pairs, removal-slated rows
  //   and E230 are not applied). Without this bump the keys never reach an installed
  //   copy (library_seed_v16_upgrade_behavioral_test.dart).
  //   v18 (Batch C2a, OI-460, docs/plans/2026-11-04-library-batch-c2a-removals.md): 50 sheet-drop
  //   rows leave the bundle (kRetiredLibraryIdsNoTwin, library_retired_ids.dart) and are pruned
  //   from every install's exerciseBox; 4 removed names become aliases on their replacement.
  //   Without this bump the removed rows live on in every existing install
  //   (library_seed_v18_upgrade_behavioral_test.dart).
  //   v19 (Batch C2b, OI-462, docs/plans/2026-11-05-library-batch-c2b-twins.md): the four twin rows
  //   (G1368 G1489 G2567 G0474) join the bundle and the six rows C2a kept as twin_pending (E084 E111
  //   E162 E169 E179 E211) leave it (kRetiredLibraryIdsNoTwin) and are pruned from every install;
  //   E162 and E211 become aliases on their twin. History that names a retired id is not remapped.
  //   Without this bump an existing install keeps the six rows and never gets the twins
  //   (library_seed_v19_upgrade_behavioral_test.dart).
  //   v20 (Batch C2c, OI-474, docs/plans/2026-11-06-library-batch-c2c-e230.md): E230 Standing Single
  //   Leg Curl becomes a bodyweight row (equipment, tier, logging_type, cues; scripts/data/
  //   library_e230_retag.json) and gains its animation 0795 (the three media keys). putAll rewrites
  //   the row by id. Without this bump an existing install keeps the cable row and never gets the
  //   picture (library_seed_v20_upgrade_behavioral_test.dart).
  //   v21 (Library Batch S1a, docs/plans/2026-11-08-library-batch-s1-core-data.md): core_levels change on
  //   34 rows (the founder-approved core-list levels, R1 / R7 / advanced Hip and Glutes, and level
  //   agreement; scripts/data/library_s1_core_levels.json for kept rows, the Batch C source for the
  //   others). Read only by the core-list pool (the only picker since Unit 1B-F). putAll rewrites the rows by
  //   id. Without this bump an existing install keeps the old levels
  //   (library_seed_v21_upgrade_behavioral_test.dart).
  //   v22 (Library Batch S1b-1, founder 2026-11-09): core_levels on 4 rows: E038 Goblet Squat back to
  //   [beginner, intermediate]; E107 Hip Abduction Machine, E109 Glute Kickback (Cable) and G0168
  //   Cable Hip Adduction at every level (gym kit in the gym Hip and Glutes slots). Core-list pool
  //   only (library_seed_v22_upgrade_behavioral_test.dart).
  //   v23 (Library Batch S1b-2, docs/plans/2026-11-09-library-batch-s1b2-loaded-versions.md): 9 new
  //   rows N14 to N22, the dumbbell / kettlebell versions of 9 rows (OI-148, founder 2026-11-08), each
  //   carrying `same_movement_as` (a version and its original never share a day: SameMovement); E010
  //   Pike Push Up and E045 Romanian Deadlift suitable_for at every level (founder 2026-11-09). Both
  //   reached the then-live OFF path (queryV4). putAll writes the new rows and rewrites the two by id
  //   (library_seed_v23_upgrade_behavioral_test.dart).
  //   v24 (Library Batch S1b-3, OI-147, docs/plans/2026-11-10-library-batch-s1b3-retire-donkey-calf-raise.md):
  //   E053 Donkey Calf Raise leaves the bundle, merged into G1373 Bodyweight Standing Calf Raise, which gains
  //   `merged_ids: [E053]` (the prune below deletes E053 from every install) and `name_aliases: [Donkey Calf
  //   Raise]` (a plan row or template holding the old name resolves to G1373 and its cues). History keyed by
  //   E053 keeps its name text. Without this bump an existing install keeps E053
  //   (library_seed_v24_upgrade_behavioral_test.dart).
  //   v25 (Unit 1B-F, Ruling 12, founder d19, docs/plans/2026-11-10-generator-1bf-flip.md): the 14 lower-body jump
  //   rows (E063, E065, E066, E193, E202 through the importer's injury-tag record; G1473, G1472, G0053, G0371, G3219,
  //   G3361, G3222, G1201 through the injury table, G3656 set by hand in it) gain `hip` in injury_contraindications, so a hip-injured
  //   user is never handed a row that lands from flight. Bundle-only (no cloud column); putAll rewrites the 14 by id.
  //   Without this bump an existing install keeps them untagged (library_seed_v25_upgrade_behavioral_test.dart).
  //   v26 (Unit 1B-R, Ruling 1, founder d24, docs/plans/2026-11-12-generator-1br-loaded-wins.md): G0355 Dumbbell Single
  //   Arm Lateral Raise gains `beginner` in core_levels (through scripts/data/library_batch_c_source.json), so a beginner
  //   day with two lateral-raise slots gets a second loaded raise instead of Towel Lateral Raise (OI-387). Bundle-only
  //   (no cloud column); putAll rewrites the row by id. Without this bump an existing install keeps the old levels
  //   (library_seed_v26_upgrade_behavioral_test.dart).
  //   v27 (Generator Unit 1B-F2, OI-495, docs/plans/2026-11-12-generator-1bf2-overlay-copy.md): the core-list overlays
  //   are copied into the rows' own fields (slot_pattern -> movement_pattern on 13 rows, slot_focus -> target_focus on
  //   19; 27 rows) and both overlay keys are removed, so the picker, queryV4 (the thin-day top-up) and the muscle label
  //   read one set of labels. The cloud movement_pattern of 12 rows changes in its reseed migration. Without this bump
  //   an existing install keeps the overlays (library_seed_v27_upgrade_behavioral_test.dart).
  //   v28 (OI-523, docs/plans/2026-11-23-oi523-lunge-alias-v28.md): G3470 Forward Lunge loses its name_aliases entry
  //   "Reverse Lunge" (a forward lunge is not a reverse lunge; the coach tool getFormCues reads name_aliases). The cloud
  //   name_aliases of the row is NULL in its reseed migration. putAll rewrites the row by id. Without this bump an existing
  //   install keeps the alias (library_seed_v28_upgrade_behavioral_test.dart).
  //   v29 (docs/plans/2026-11-26-media-three-adds.md): E051 Standing Calf Raise, E109 Glute Kickback (Cable) and E264
  //   Table Row gain their animation keys. No cloud reseed (the cloud tuples do not carry media keys). Without this bump
  //   an existing install never gets the three animations (library_seed_v29_upgrade_behavioral_test.dart).
  //   v30 (docs/plans/2026-11-28-media-two-new-two-retag.md): two new rows (G0592 Machine Preacher Curl, G0979 Band
  //   Pallof Press); E027 T-Bar Row moves to machines (new cues) and E120 Svend Press to dumbbells, both with their
  //   animation. The cloud reseed carries equipment, E027's cues and the two new rows. Without this bump an existing
  //   install keeps the old rows (library_seed_v30_upgrade_behavioral_test.dart).
  //   v31 (docs/plans/2026-12-02-media-codex-95.md): 95 rows (76 E, 19 N) gain their animation keys, the Codex set the
  //   founder reviewed. No cloud reseed (the cloud tuples do not carry media keys). Without this bump an existing install
  //   never gets the 95 animations (library_seed_v31_upgrade_behavioral_test.dart).
  //   v32 (docs/plans/2026-12-05-media-codex-v32.md): 9 more Codex animations (7 E, 2 N rows); E282 Doorway Isometric Curl
  //   and E283 Table Curl take the retired shape (E282 off the core list, both lose variant_family) and E254
  //   Doorframe Curl takes E282's core-list place. No cloud reseed (none of these keys is a cloud column). Without this
  //   bump an existing install keeps the old rows (library_seed_v32_upgrade_behavioral_test.dart).
  //   v33 (docs/plans/seven-exercise-texts.md, OI-766): `default_reps` of seven rows says what the row is counted in (six holds
  //   had a text in reps or metres, read as seconds; Mountain Climber, counted in reps, had one in seconds). Without this bump
  //   an existing install keeps the old texts (library_seed_v33_upgrade_behavioral_test.dart).
  static const int _exerciseLibraryVersion = 33;
  static const String _exerciseVersionKey = 'exercise_library_version';

  /// Bump this integer whenever the bundled food_database.json changes
  /// (new foods added, existing foods modified, schema extended). On app
  /// launch, if the stored version is less than this, foods are re-seeded.
  /// putAll() is idempotent — existing entries are overwritten with the
  /// same data while new entries are added.
  ///
  /// v3 (2026-09 meal-quality batch): every row gained `meal_fit` +
  /// `is_ultra_processed`. WITHOUT the bump, existing installs keep
  /// untagged v2 rows and the generator's quality filters silently no-op
  /// (missing field ⇒ UPF=false / matches-all) — plan-review round 1,
  /// finding 1.
  ///
  /// v4 (2026-11-14 diet plan Unit 1): every row gains `is_everyday` (true
  /// exactly for the curated diet-plan catalog), 66 processed rows go
  /// `is_ultra_processed` false -> true (colas incl. Thums Up, jams,
  /// packaged juices…), 3 plain rows go true -> false (F0708 roasted chana,
  /// F0709 roasted makhana, F0710 plain makhana; 69 changes in all), and
  /// seven everyday rows are appended (F1442-F1448). Without the bump the
  /// catalog's new ids are skipped and the swap sheet's retire flag is absent.
  ///
  /// v5 (2026-11-14 diet plan Unit 3b, docs/plans/diet-strategy-3b.md §3.2):
  /// 14 rows join the catalog as Low carb / Keto only foods (ghee, butter,
  /// coconut, coconut milk, fried egg, cheese omelette, paneer, cheddar,
  /// full-fat paneer, chicken thigh, cauliflower, spinach, bhindi,
  /// capsicum), so their `is_everyday` flips false -> true.
  /// Without the bump the swap sheet would treat them as retired.
  ///
  /// v6 (2026-11-15 diet plan observations, vegan Low carb): 5 rows join the
  /// catalog as Low carb PLAN only foods (tempeh F1017, edamame F1018,
  /// avocado F0455, almond butter F0480, chia seeds F0082), so their
  /// `is_everyday` flips false -> true (same reason as v5).
  ///
  /// v7 (2026-11-17 diet chart v3, docs/plans/diet-chart-v3.md §4.4): 10 rows
  /// join the catalog as SWAP-ONLY foods (5 vegan-friendly breakfast proteins,
  /// 5 sides: F1433 F0477 F0471 F1015 F1019 F1061 F0269 F0295 F0043 F1028), so
  /// their `is_everyday` flips false -> true (same reason as v5).
  ///
  /// v8 (2026-11-18 diet protein rules, docs/plans/diet-protein-rules.md §A3):
  /// F0362 (Surmai) leaves the catalog, so its `is_everyday` flips true ->
  /// false (the only runtime reader of the flag is the swap sheet, which lists
  /// catalog entries, so nothing visible changes; the bump keeps the asset
  /// and every install in step, as v5, v6 and v7 did for their flips).
  ///
  /// v9 (2026-11-18 diet chart Portions / Grams view, docs/plans/
  /// diet-grams-toggle.md section 3, OI-517): 145 liquid rows gain
  /// `weight_unit: "ml"` (absent = grams). Without the bump an installed
  /// food box never gains the field and every liquid shows grams in the
  /// Grams view.
  ///
  /// v10 (2026-12-07 library calories and macros repair,
  /// docs/plans/food-library-calories-macros-repair.md, OI-626): four rows
  /// of the `openfoodfacts_india_v2` import carried one wrong column each
  /// (F1211 calories, F1346 carbs, F1388 fat, F1219 protein). `putAll` keyed
  /// by id overwrites them; without the bump an installed box keeps them.
  ///
  /// v11 (2026-12-13 ghee and cooking oils in ml, OI-685): 16 rows (ghee
  /// F0402 / F1345 and the liquid oils F0717-F0722, F0945-F0947, F1172-F1175,
  /// F1354) gain `weight_unit: "ml"`, so the Grams view reads ml for them.
  /// `standard_serving_g` and every nutrient value are unchanged. Without the
  /// bump an installed food box never gains the field.
  ///
  /// v12 (2026-12-18 the coach and the app judge a food's type by one rule,
  /// OI-599): five rows tagged vegan hold dairy or honey (Vada Pav F0055,
  /// Pav Bhaji F0056, Cold Coffee F0068, Honey Chilli Potato F0262, Honey
  /// F0723) and become `is_vegan: false`; `is_veg` stays true. Without the
  /// bump an installed food box keeps offering them to a vegan.
  ///
  /// v13 (2026-12-18, OI-701, founder decision in chat): eight rows tagged
  /// vegan whose usual recipe or label holds an animal product become
  /// `is_vegan: false` (Imarti F0591, ghee; Thai Green / Red / Yellow Curry
  /// F0779 / F0780 / F0781, fish sauce or shrimp paste; Kimchi F1063, fish
  /// sauce or salted shrimp; Worcestershire Sauce F1189, anchovy; Ferrero
  /// Rocher F1222, milk; Winkies Fruit Cake F1364, egg and milk solids);
  /// `is_veg` stays true. Without the bump an installed food box keeps
  /// offering them to a vegan.
  static const int _foodLibraryVersion = 13;
  static const String _foodVersionKey = 'food_library_version';

  final HiveService _hive = HiveService.instance;

  /// Checks if seed data has already been loaded; if not, seeds both
  /// exercise and food databases into Hive.
  ///
  /// On subsequent launches this returns immediately (fast path).
  /// Partial failures are handled: if exercises succeed but foods fail,
  /// exercises won't be re-seeded on the next launch.
  Future<void> seedIfNeeded() async {
    // Before the fast path below, so every caller (splash, onboarding, train,
    // the schedule readers) runs it; one flag read once it has finished.
    await _removeOwnFoodCopies();
    await _removePulledCommunityCopies();
    final configBox = _hive.configBox;

    // Fast path: both already seeded (or legacy flag from previous version).
    final alreadySeeded = configBox.get(_seededKey, defaultValue: false) as bool;
    final exercisesSeeded =
        configBox.get(_exercisesSeededKey, defaultValue: false) as bool;
    final foodsSeeded =
        configBox.get(_foodsSeededKey, defaultValue: false) as bool;

    // Check if exercise library needs a version upgrade (new exercises added).
    final storedExVersion =
        configBox.get(_exerciseVersionKey, defaultValue: 0) as int;
    final needExerciseUpgrade =
        exercisesSeeded && storedExVersion < _exerciseLibraryVersion;

    // Check if food library needs a version upgrade (new foods added).
    final storedFdVersion =
        configBox.get(_foodVersionKey, defaultValue: 0) as int;
    final needFoodUpgrade =
        foodsSeeded && storedFdVersion < _foodLibraryVersion;

    if (alreadySeeded &&
        exercisesSeeded &&
        foodsSeeded &&
        !needExerciseUpgrade &&
        !needFoodUpgrade) {
      return;
    }

    // If legacy flag is set but granular flags aren't, migrate.
    if (alreadySeeded && !exercisesSeeded) {
      await configBox.put(_exercisesSeededKey, true);
    }
    if (alreadySeeded && !foodsSeeded) {
      await configBox.put(_foodsSeededKey, true);
    }
    // Don't early-return here if a version upgrade is needed — legacy installs
    // may have alreadySeeded=true but stale library versions.
    if (alreadySeeded && !needExerciseUpgrade && !needFoodUpgrade) return;

    // Seed each asset independently — partial failures don't block the other.
    final needExercises = !exercisesSeeded || needExerciseUpgrade;
    final needFoods = !foodsSeeded || needFoodUpgrade;

    await Future.wait(
      [
        if (needExercises) _seedExercises(),
        if (needFoods) _seedFoods(),
      ],
      eagerError: false, // Let both complete even if one fails
    );

    // Mark individual success flags. The results list maps 1:1 with the
    // futures we passed in, but since we used conditional list entries,
    // we track success via try/catch inside each seed method instead.
    // (The actual success tracking is done by the methods themselves.)

    // If both granular flags are now set, mark legacy flag too.
    final exDone =
        configBox.get(_exercisesSeededKey, defaultValue: false) as bool;
    final fdDone =
        configBox.get(_foodsSeededKey, defaultValue: false) as bool;

    if (exDone && fdDone) {
      await configBox.put(_seededKey, true);
    }
  }

  /// The ids every bundled row lists in `merged_ids`: library rows retired into
  /// a kept twin, which must no longer exist in exerciseBox. An id the bundle
  /// still ships is never returned, so a bad edit cannot make the prune delete
  /// a row putAll has just written.
  @visibleForTesting
  static Set<String> retiredLibraryIds(Iterable<Object?> rows) {
    final merged = <String>{};
    final shipped = <String>{};
    for (final row in rows) {
      if (row is! Map) continue;
      final id = row['id'];
      if (id != null) shipped.add(id.toString());
      final ids = row['merged_ids'];
      if (ids is List) merged.addAll(ids.map((e) => e.toString()));
    }
    return merged.difference(shipped);
  }

  /// Deletes exactly [ids] from [box]. Only E-ids listed in `merged_ids` are
  /// ever passed, so community rows (UUID keys) are never touched.
  @visibleForTesting
  static Future<void> pruneRetired(Box<dynamic> box, Set<String> ids) =>
      box.deleteAll(ids.where(box.containsKey).toList());

  /// Reads [_exerciseAssetPath] from the asset bundle, parses it in a
  /// background isolate, then writes every exercise into exerciseBox keyed
  /// by its `id`, and prunes the retired ids.
  Future<void> _seedExercises() async {
    try {
      final jsonString = await rootBundle.loadString(_exerciseAssetPath);
      final entries = await compute(_parseJsonToIdMap, jsonString);
      await _hive.exerciseBox.putAll(entries);
      // putAll never deletes: a row retired into its twin would otherwise live
      // on in every existing install and keep being offered.
      await pruneRetired(_hive.exerciseBox, retiredLibraryIds(entries.values));
      // v18: rows removed with no merged_ids twin. `.difference(shippedIds)` keeps a row the bundle still ships.
      await pruneRetired(
        _hive.exerciseBox,
        kRetiredLibraryIdsNoTwin.difference(entries.keys.toSet()),
      );
      await _hive.configBox.put(_exercisesSeededKey, true);
      await _hive.configBox.put(_exerciseVersionKey, _exerciseLibraryVersion);
      debugPrint('[SeedService] Exercises seeded: ${entries.length} items (v$_exerciseLibraryVersion)');
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[SeedService._seedExercises] FAILED: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'seed_service_seed_exercises'));
      // Will retry on next launch since _exercisesSeededKey stays false.
    }
  }

  /// `migrationBox` flag (device-lifetime: it survives sign-out, `configBox`
  /// does not) that says [_removeOwnFoodCopies] has finished.
  static const String _ownCopiesFlag = 'food_box_own_copies_removed_v1_done';

  /// OI-557 (diagnose a59977): deletes every account-owned row
  /// (`FoodRepository.isAccountOwnedRow`) from the device-wide `foodBox`, once
  /// per device. `addCustomFood` used to write a copy of the user's own food
  /// there, which the next account on the device could search; nothing reads
  /// such a row any more (the repository ignores it), so this is hygiene on top
  /// of a permanent read filter. The food is NOT lost: the owner's `customBox`
  /// and `user_custom_foods` hold it (the one exception, a food never pushed
  /// whose owner's `customBox` was cleared at sign-out, is named in the diagnose
  /// doc). The flag is set only after the delete finished; any throw (an
  /// unopened `migrationBox` included) is reported and leaves it unset, so the
  /// next launch retries, and nothing escapes. Idempotent, so no single-flight.
  Future<void> _removeOwnFoodCopies() async {
    try {
      final migration = _hive.migrationBox;
      if (migration.get(_ownCopiesFlag) == true) return;
      final foodBox = _hive.foodBox;
      final keys = <dynamic>[
        for (final key in foodBox.keys.toList())
          if (foodBox.get(key) case final Map row
              when FoodRepository.isAccountOwnedRow(row))
            key,
      ];
      if (keys.isNotEmpty) await foodBox.deleteAll(keys);
      await migration.put(_ownCopiesFlag, true);
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'seed_service_remove_own_food_copies'));
    }
  }

  /// Test entry for [_removeOwnFoodCopies] (the private name stays the one
  /// `seedIfNeeded` calls).
  @visibleForTesting
  Future<void> removeOwnFoodCopiesForTests() => _removeOwnFoodCopies();

  /// `migrationBox` flag that says [_removePulledCommunityCopies] has finished.
  /// Its own key: step 3's [_ownCopiesFlag] is already set on devices that ran
  /// that build, and the pull kept writing after it.
  static const String _pulledCopiesFlag =
      'community_pulled_copies_removed_v1_done';

  /// OI-568 (diagnose ac8d4a): deletes what the community pull copied into the
  /// device-wide boxes, once per device: every account-owned `foodBox` row
  /// ([FoodRepository.isAccountOwnedRow], the rows pulled after step 3's
  /// delete) and every account-owned `exerciseBox` row
  /// ([ExerciseRepository.isAccountOwnedExerciseRow]: `source == 'community'`
  /// with a `user_id`). A `source: 'community'` row with no `user_id` is shared
  /// data and stays, and so does any bundled row (the delete keys on the row's
  /// shape, never its name). The owner's own copy lives in `customBox` and
  /// `user_custom_*` and is untouched. NOT gated by the pull's kill switch: a
  /// rollback re-enables the pull, not these copies. One try/catch around the
  /// flag read, both deletes and the flag write: the flag is set only after
  /// both deletes finished; a throw is reported and leaves it unset (the next
  /// launch retries) and nothing escapes. Idempotent, so no single-flight. An
  /// old-build tab that pulls AFTER this ran is not cleaned (plan section
  /// 3.3 (i)).
  Future<void> _removePulledCommunityCopies() async {
    try {
      final migration = _hive.migrationBox;
      if (migration.get(_pulledCopiesFlag) == true) return;
      final foodBox = _hive.foodBox;
      final foodKeys = <dynamic>[
        for (final key in foodBox.keys.toList())
          if (foodBox.get(key) case final Map row
              when FoodRepository.isAccountOwnedRow(row))
            key,
      ];
      if (foodKeys.isNotEmpty) await foodBox.deleteAll(foodKeys);
      final exerciseBox = _hive.exerciseBox;
      final exerciseKeys = <dynamic>[
        for (final key in exerciseBox.keys.toList())
          if (exerciseBox.get(key) case final Map row
              when ExerciseRepository.isAccountOwnedExerciseRow(row))
            key,
      ];
      if (exerciseKeys.isNotEmpty) await exerciseBox.deleteAll(exerciseKeys);
      await migration.put(_pulledCopiesFlag, true);
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'seed_service_remove_pulled_community_copies'));
    }
  }

  /// Test entry for [_removePulledCommunityCopies].
  @visibleForTesting
  Future<void> removePulledCommunityCopiesForTests() =>
      _removePulledCommunityCopies();

  /// Reads [_foodAssetPath] from the asset bundle, parses it in a
  /// background isolate, then writes every food item into foodBox keyed
  /// by its `id`.
  Future<void> _seedFoods() async {
    try {
      final jsonString = await rootBundle.loadString(_foodAssetPath);
      final entries = await compute(_parseJsonToIdMap, jsonString);
      await _hive.foodBox.putAll(entries);
      await _hive.configBox.put(_foodsSeededKey, true);
      await _hive.configBox.put(_foodVersionKey, _foodLibraryVersion);
      debugPrint(
        '[SeedService] Foods seeded: ${entries.length} items (v$_foodLibraryVersion)',
      );
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[SeedService._seedFoods] FAILED: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'seed_service_seed_foods'));
      // Will retry on next launch since _foodsSeededKey stays false.
    }
  }
}
