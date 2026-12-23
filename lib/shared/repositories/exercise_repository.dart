import 'package:hive/hive.dart' show Box;
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/equipment_vocab.dart';
import 'package:icanbefitter/core/utils/exercise_name_identity.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/equipment_capability.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/same_movement.dart';

/// Queries the exerciseBox (seeded from bundled JSON).
///
/// All reads are local Hive lookups — zero network latency.
class ExerciseRepository {
  ExerciseRepository._();
  static final ExerciseRepository _instance = ExerciseRepository._();
  static ExerciseRepository get instance => _instance;

  final HiveService _hive = HiveService.instance;

  /// True for a row the community pull copied into the device-wide
  /// `exerciseBox` from an ACCOUNT's own cloud row (OI-568, diagnose ac8d4a):
  /// `source == 'community'` AND a `user_id`. Own-only access rules mean the
  /// pull only reads the caller's own approved rows, and it stores the whole
  /// cloud row, so every such row carries the owner's `user_id`. A
  /// `source: 'community'` row with NO `user_id` is shared data (a future
  /// service-role feed) and is NOT account-owned: `SeedService` keeps it, as it
  /// keeps the same shape in `foodBox`. The bundled library has neither key.
  static bool isAccountOwnedExerciseRow(Map row) =>
      row['source'] == 'community' && row['user_id'] != null;

  /// Returns all exercises as a list of maps.
  List<Map<String, dynamic>> getAll() {
    final box = _hive.exerciseBox;
    return box.values
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  /// Returns a single exercise by its [id], or null.
  ///
  /// gate16-exempt: seed-data read. The exercise JSON already carries
  /// its `id` field (stable seed identifier); the Hive key equals the
  /// id. No re-injection needed.
  Map<String, dynamic>? getById(String id) {
    final raw = _hive.exerciseBox.get(id);
    if (raw == null) return null;
    return Map<String, dynamic>.from(raw as Map);
  }

  /// True when a row is the loaded version of the row [id]
  /// (`same_movement_as`).
  bool hasLoadedVersion(String id) => _hive.exerciseBox.values
      .any((raw) => raw is Map && raw['same_movement_as'] == id);

  /// Returns the library exercise whose `name` matches [name] EXACTLY
  /// (case-insensitive), or null if none.
  ///
  /// Unlike [search] (pure substring — "Push Up" would resolve to
  /// "Pike Push Up"), this is an exact-equality lookup, so callers that hold
  /// only a display name (e.g. the Active Workout `ExerciseData`, which carries
  /// no id) can safely fetch the full library map — coaching cues, common
  /// mistakes, breathing/warm-up, etc. Returns null for swapped/custom
  /// exercises absent from the library (caller renders nothing).
  ///
  /// A name no row carries falls back to a row listing it in `name_aliases`:
  /// the old name of a duplicate retired into that row (Batch A, seed v12), which
  /// a plan or log written before the merge can still hold. An exact name
  /// always wins over an alias.
  Map<String, dynamic>? getByExactName(String name) {
    final target = name.trim().toLowerCase();
    if (target.isEmpty) return null;
    for (final raw in _hive.exerciseBox.values) {
      if (raw is! Map) continue;
      final n = (raw['name'] as String?)?.trim().toLowerCase();
      if (n == target) return Map<String, dynamic>.from(raw);
    }
    for (final raw in _hive.exerciseBox.values) {
      if (raw is Map && _hasAlias(raw, target)) {
        return Map<String, dynamic>.from(raw);
      }
    }
    return null;
  }

  /// True when some exerciseBox row named [name] (matched like
  /// [getByExactName]) passes [test]. Unlike [getByExactName] it looks at
  /// every row of that name, not the first: a community row and a bundled row
  /// can share one (c3e9a4). Rows that list [name] in `name_aliases` are
  /// checked after the named rows.
  bool hasExactNameWhere(String name, bool Function(Map row) test) {
    final target = name.trim().toLowerCase();
    if (target.isEmpty) return false;
    for (final raw in _hive.exerciseBox.values) {
      if (raw is! Map) continue;
      final n = (raw['name'] as String?)?.trim().toLowerCase();
      if (n == target && test(raw)) return true;
    }
    for (final raw in _hive.exerciseBox.values) {
      if (raw is Map && _hasAlias(raw, target) && test(raw)) return true;
    }
    return false;
  }

  /// Whether the custom-box row stored under [key] is one of the user's own
  /// exercises: the rows [getCustomExercises] returns, which the pickers and
  /// the coach snapshot show. The coach's name lookup
  /// (`SwapService.coachExerciseByName`) walks the same rows (OI-538 3d-ii).
  static bool isCustomExerciseRow(Object? key, Map row) =>
      row['type'] == 'exercise' ||
      (key is String && key.startsWith('custom_exercise_'));

  /// The first row of [box] named [typedKey] that passes [test], else the
  /// first that lists it in `name_aliases`, or null. TWO passes, as
  /// [getByExactName] orders them: an earlier row's alias never beats a later
  /// row's name. Names and aliases are compared through
  /// [exerciseDuplicateKey] (as [search] and `PickerRows` do), [typedKey]
  /// already being one; an empty [typedKey] finds nothing. Every row is
  /// walked, not just the first of a name: a community row and a bundled row
  /// can share one (c3e9a4). A row with no `id` gets its box key as the id.
  /// [keyOf] caches the keys for a caller that looks up many names
  /// (`createTemplate`); it must return [exerciseDuplicateKey] of its input.
  ///
  /// A static over the box it is given, so a test can hand it a second box.
  /// The coach's library and community name steps (OI-538 3d-ii).
  static Map<String, dynamic>? firstExactNameWhere(
    Box box,
    String typedKey,
    bool Function(Map row) test, {
    String Function(String)? keyOf,
  }) {
    if (typedKey.isEmpty) return null;
    final key = keyOf ?? exerciseDuplicateKey;
    Map<String, dynamic>? found(Object? boxKey, Map raw) {
      final row = Map<String, dynamic>.from(raw);
      final id = row['id']?.toString() ?? '';
      if (id.isEmpty) row['id'] = boxKey.toString();
      return row;
    }

    for (final boxKey in box.keys) {
      final raw = box.get(boxKey);
      if (raw is! Map || !test(raw)) continue;
      if (key(raw['name']?.toString() ?? '') == typedKey) {
        return found(boxKey, raw);
      }
    }
    for (final boxKey in box.keys) {
      final raw = box.get(boxKey);
      if (raw is! Map || !test(raw)) continue;
      final aliases = raw['name_aliases'];
      if (aliases is List &&
          aliases.any((a) => key(a.toString()) == typedKey)) {
        return found(boxKey, raw);
      }
    }
    return null;
  }

  /// [target] is already trimmed and lower-cased.
  static bool _hasAlias(Map row, String target) {
    final aliases = row['name_aliases'];
    if (aliases is! List) return false;
    return aliases.any((a) => a.toString().trim().toLowerCase() == target);
  }

  /// Returns exercises filtered by [category].
  ///
  /// Categories: Push, Pull, Legs, Core, Cardio, Flexibility,
  /// Calisthenics, Indian Traditional.
  List<Map<String, dynamic>> getByCategory(String category) {
    return getAll()
        .where((e) =>
            (e['category'] as String?)?.toLowerCase() ==
            category.toLowerCase())
        .toList();
  }

  /// Full-text search across exercise name and name_aliases.
  ///
  /// Substring match on [exerciseDuplicateKey] (case, extra spaces and curly
  /// apostrophes ignored).
  List<Map<String, dynamic>> search(String query) {
    if (query.isEmpty) return getAll();

    final q = exerciseDuplicateKey(query);
    return getAll().where((e) {
      final name = exerciseDuplicateKey(e['name'] as String? ?? '');
      if (name.contains(q)) return true;

      final aliases = e['name_aliases'];
      if (aliases is List) {
        for (final alias in aliases) {
          if (exerciseDuplicateKey(alias.toString()).contains(q)) return true;
        }
      }
      return false;
    }).toList();
  }

  /// Returns exercises matching the given filters.
  ///
  /// Used by [PlanGenerator] to select exercises for workout plans.
  ///
  /// - [category] — exercise category (Push, Pull, Legs, etc.)
  /// - [equipment] — user's available equipment
  /// - [difficulty] — max difficulty level
  /// - [suitableFor] — experience level the exercise is suitable for
  /// - [limit] — max results to return
  List<Map<String, dynamic>> query({
    String? category,
    List<String>? equipment,
    String? difficulty,
    String? suitableFor,
    int? limit,
    bool foundationalOnly = false,
    List<String>? targetMuscles,
    List<String>? excludeMuscles,
  }) {
    // Precompute normalized values for filter predicates
    final equipLower = equipment != null && equipment.isNotEmpty
        ? equipment.map((e) => e.toLowerCase()).toSet()
        : null;
    final suitableLower = suitableFor?.toLowerCase();
    final targetLower =
        targetMuscles != null && targetMuscles.isNotEmpty
            ? targetMuscles.map((m) => m.toLowerCase()).toList()
            : null;
    final excludeLower =
        excludeMuscles != null && excludeMuscles.isNotEmpty
            ? excludeMuscles.map((m) => m.toLowerCase()).toList()
            : null;
    final categoryLower = category?.toLowerCase();

    // Single fused filter predicate
    var results = getAll().where((e) {
      // 1. Category filter
      if (categoryLower != null) {
        final eCat = (e['category'] as String?)?.toLowerCase();
        if (eCat != categoryLower) return false;
      }

      // 2. Equipment filter
      if (equipLower != null) {
        final needed = e['equipment_needed'];
        if (needed != null && needed is List) {
          // Exercise is usable if ALL its required equipment is in user's set.
          final hasAllEquip = needed.every((item) {
            final lower = item.toString().toLowerCase();
            return equipLower.contains(lower) ||
                lower == 'none' ||
                lower == 'bodyweight';
          });
          if (!hasAllEquip) return false;
        }
      }

      // 3. Suitable for filter
      if (suitableLower != null) {
        final suitable = e['suitable_for'];
        if (suitable is List) {
          final hasSuitable = suitable.any(
            (s) => s.toString().toLowerCase() == suitableLower,
          );
          if (!hasSuitable) return false;
        } else if (suitable != null) {
          return false;
        }
      }

      // 4. Foundational only filter
      if (foundationalOnly && e['is_foundational'] != true) {
        return false;
      }

      // 5. Target muscles filter
      if (targetLower != null) {
        final muscles = e['primary_muscles'];
        if (muscles is! List || muscles.isEmpty) return false;
        final hasTarget = muscles.any((m) {
          final ml = m.toString().toLowerCase();
          return targetLower.any((t) => ml.contains(t));
        });
        if (!hasTarget) return false;
      }

      // 6. Exclude muscles filter
      if (excludeLower != null) {
        final muscles = e['primary_muscles'];
        if (muscles is List && muscles.isNotEmpty) {
          final hasExcluded = muscles.any((m) {
            final ml = m.toString().toLowerCase();
            return excludeLower.any((ex) => ml.contains(ex));
          });
          if (hasExcluded) return false;
        }
      }

      return true;
    }).toList();

    // Sort compounds first.
    results.sort((a, b) {
      final aType = a['exercise_type']?.toString().toLowerCase() ?? '';
      final bType = b['exercise_type']?.toString().toLowerCase() ?? '';
      if (aType == 'compound' && bType != 'compound') return -1;
      if (aType != 'compound' && bType == 'compound') return 1;
      return 0;
    });

    if (limit != null && results.length > limit) {
      results = results.sublist(0, limit);
    }

    return results;
  }

  /// Returns true if [field] (String or List of String) contains [value] (exact, case-insensitive).
  static bool _fieldContains(dynamic field, String value) {
    final v = value.toLowerCase();
    if (field is List) return field.any((e) => e.toString().toLowerCase() == v);
    return (field as String?)?.toLowerCase() == v;
  }

  /// True iff [name] resolves (exact-name) to a library exercise whose
  /// `exercise_type` is EXACTLY 'compound'. The shared "main lift" predicate for
  /// the e1RM scans — DeloadE1rmScan (W2.4) + PlateauScan (W3.5) — extracted so
  /// they don't each hand-roll it (the #1 writer/reader-drift class). Custom /
  /// swapped names absent from the library → false (not a main lift).
  bool isCompoundByExactName(String name) {
    final row = getByExactName(name);
    if (row == null) return false;
    return _fieldContains(row['exercise_type'], 'compound');
  }

  /// The library `rep_range` of [name] (exact-name), as the plan's resolver is
  /// handed it; null when the library has no such row (AS5a-1b).
  String? repRangeByExactName(String name) =>
      getByExactName(name)?['rep_range'] as String?;

  /// Returns true if any element in [field] (String or List of String) contains [substring] (case-insensitive).
  static bool _fieldSubstringMatch(dynamic field, String substring) {
    final s = substring.toLowerCase();
    if (field is List) return field.any((e) => e.toString().toLowerCase().contains(s));
    return ((field as String?)?.toLowerCase() ?? '').contains(s);
  }

  /// V4: Query exercises by movement pattern, target focus, and equipment tier.
  ///
  /// Used by the cascading exercise selector. Filters are applied in order:
  /// movement_pattern (required) → target_focus (optional) → equipment_tier
  /// (optional) → exercise_type (optional) → suitable_for (optional).
  List<Map<String, dynamic>> queryV4({
    required String movementPattern,
    String? targetFocus,
    String? targetMuscle,
    String? equipmentTier,
    String? exerciseType,
    String? suitableFor,
    bool foundationalOnly = false,
    Set<String>? excludeNames,
    List<String>? injuryExclusions,
    // ⑥ slice B1: user-excluded equipment (canonical, floor-sanitized tokens).
    // REQUIRED (not optional) so a missed call site fails to COMPILE
    // rather than silently skip the drop — equipment exclusion is a HARD
    // constraint that must reach every pick path. Empty set → inert.
    required Set<String> exclusions,
    // ⑦ OI-89: the user's real capability set, or NULL for "do not enforce".
    // REQUIRED (not defaulted) so a missed call site fails to COMPILE rather
    // than silently skip the drop — same contract as `exclusions` above.
    required Set<String>? capability,
    int? limit,
  }) {
    // Precompute normalized values for filter predicates
    final tierLower = equipmentTier?.isNotEmpty == true
        ? equipmentTier!.toLowerCase()
        : null;
    final suitableLower = suitableFor?.toLowerCase();
    final injuryLower = injuryExclusions != null && injuryExclusions.isNotEmpty
        ? injuryExclusions.map((i) => i.toLowerCase()).toList()
        : null;

    // Library Batch S1b-2: a loaded version and its original never share a day, so an excluded name also excludes its
    // same-movement partner. Expanded ONCE per call from the full library (never the filtered view); no map is built
    // when nothing is excluded.
    final all = getAll();
    final excluded = excludeNames == null || excludeNames.isEmpty
        ? excludeNames
        : SameMovement.fromRows(all).expand(excludeNames);

    // Single fused filter predicate
    var results = all.where((e) {
      // 1. Movement pattern (ALWAYS applied — never dropped)
      if (!_fieldContains(e['movement_pattern'], movementPattern)) return false;

      // 2. Target focus (substring match on target_focus field)
      if (targetFocus != null && targetFocus.isNotEmpty) {
        if (!_fieldSubstringMatch(e['target_focus'], targetFocus)) return false;
      }

      // 2b. Target muscle (broader — matches if target_focus contains the muscle name)
      if (targetMuscle != null && targetMuscle.isNotEmpty) {
        if (!_fieldSubstringMatch(e['target_focus'], targetMuscle)) {
          final muscles = e['primary_muscles'];
          if (muscles is List) {
            final tm = targetMuscle.toLowerCase();
            final hasTarget = muscles.any(
              (m) => m.toString().toLowerCase().contains(tm),
            );
            if (!hasTarget) return false;
          } else {
            return false;
          }
        }
      }

      // 2c. Equipment EXCLUSIONS (⑥ slice B1 — pure-exclusion filter). A HARD
      // constraint: drop the exercise iff any item it REQUIRES is one the user
      // excluded. Placed BEFORE the tier block so a no-tier community row (which
      // the tier block passes at the `return true` below) is also subject.
      // Reads crash-safe + normalizing via EquipmentVocab.fromProfile (a
      // bare-String / community / mixed-case equipment_needed can't crash [the
      // e9d1c7 class] and is compared as canonical). Empty set → inert →
      // byte-identical to pre-B1.
      if (exclusions.isNotEmpty) {
        final needed = EquipmentVocab.fromProfile(e['equipment_needed']);
        if (needed.any(exclusions.contains)) return false;
      }

      // 2d. ⑦ OI-89 capability floor. NULL = enforcement OFF (a genuine SKIP).
      // A "universal set" would NOT be inert: canPerform fails CLOSED on an
      // unreadable requirement regardless of what the set contains. Placed here
      // for the same reason as 2c — before the tier block, so a no-tier
      // community row is subject to it too.
      if (capability != null &&
          !EquipmentCapability.canPerform(e['equipment_needed'], capability)) {
        return false;
      }

      // 3. Equipment tier — the LEGACY path, and it now runs only when capability
      // is absent.
      //
      // ⑧ OI-144: capability SUBSUMES this filter rather than running alongside
      // it. Running both would keep the tier block as the binding constraint and
      // the widening could never happen: Chin Up is `[basic_gym, full_gym]`, so a
      // home_dumbbells user who OWNS a pull-up bar would still never see it.
      //
      // Safe only because OI-89 flipped the tier invariant to EQUALITY
      // (`equipment_tier == derive(equipment_needed)`, asserted both ways by
      // equipment_tier_consistency_test). The field used to be an ADD-only
      // curation hint with "over-tags tolerated" — discarding THAT would have
      // thrown away real information. It is now a pure function of
      // `equipment_needed`, so the two filters compute the same thing from the
      // same data and capability is strictly the more precise of the two.
      // ⚠ If the equality invariant is ever relaxed, revisit this.
      //
      // Filter 2c (exclusions) is deliberately NOT folded in even though
      // effectiveItems already subtracts exclusions: it is separately flagged
      // (`disable_equipment_exclusions`) and collapsing two independently-
      // killable filters into one would remove a kill switch.
      if (capability == null && tierLower != null) {
        final tiers = e['equipment_tier'];
        // ⑦ OI-89 seam 5: this was `return true` — an early return from the
        // WHOLE fused predicate, so a row with a missing/empty equipment_tier
        // also skipped filters 4-8 below, INCLUDING the injury exclusion. The
        // tier is genuinely unknown for such a row (community sync writes them),
        // but that is no reason to hand an injured user a contraindicated
        // exercise. Fall through instead of returning.
        if (tiers is List && tiers.isNotEmpty) {
          final hasTier =
              tiers.any((t) => t.toString().toLowerCase() == tierLower);
          if (!hasTier) return false;
        }
      }

      // 4. Exercise type (compound / isolation)
      if (exerciseType != null && exerciseType.isNotEmpty) {
        if (!_fieldContains(e['exercise_type'], exerciseType)) return false;
      }

      // 5. Suitable for (experience level)
      if (suitableLower != null) {
        final suitable = e['suitable_for'];
        if (suitable is List) {
          final hasSuitable = suitable.any(
            (s) => s.toString().toLowerCase() == suitableLower,
          );
          if (!hasSuitable) return false;
        } else if (suitable != null) {
          return false;
        }
      }

      // 6. Foundational only (Phase 1)
      if (foundationalOnly && e['is_foundational'] != true) return false;

      // 7. Exclude already-selected names
      if (excluded != null && excluded.isNotEmpty) {
        if (excluded.contains(e['name'] as String? ?? '')) return false;
      }

      // 8. Injury exclusion
      if (injuryLower != null) {
        final contra = e['injury_contraindications'];
        if (contra is List && contra.isNotEmpty) {
          for (final injury in injuryLower) {
            if (contra.any((c) => c.toString().toLowerCase() == injury)) {
              return false;
            }
          }
        }
      }

      return true;
    }).toList();

    // Sort: compounds first, then by priority_tier, then foundational first
    results.sort((a, b) {
      final aCompound = _fieldContains(a['exercise_type'], 'compound');
      final bCompound = _fieldContains(b['exercise_type'], 'compound');
      if (aCompound && !bCompound) return -1;
      if (!aCompound && bCompound) return 1;
      final aPri = a['priority_tier'] as int? ?? 3;
      final bPri = b['priority_tier'] as int? ?? 3;
      if (aPri != bPri) return aPri.compareTo(bPri);
      final aFound = a['is_foundational'] == true ? 0 : 1;
      final bFound = b['is_foundational'] == true ? 0 : 1;
      return aFound.compareTo(bFound);
    });

    if (limit != null && results.length > limit) {
      results = results.sublist(0, limit);
    }

    return results;
  }

  /// Returns all user-created custom exercises from the customBox.
  ///
  /// Identifies custom exercises by EITHER the legacy `type: 'exercise'`
  /// value field (entries written by `CreateCustomExerciseSheet` /
  /// `WorkoutRepository.createCustomExercise`) OR the canonical Hive
  /// key prefix `custom_exercise_*` (entries restored from cloud via
  /// `SyncService._restoreCustomExercises`, which writes raw
  /// `user_custom_exercises` rows that do NOT carry the `type` field).
  ///
  /// Without the key-prefix fallback, restored custom exercises were
  /// silently invisible to every reader (swap sheet, train screen,
  /// active workout add-exercise picker, template builder) on fresh
  /// installs — bug discovered in APK Test #15.4 post-install when
  /// founder's `Single Leg Front Lever` (created 2026-05-02, present
  /// in cloud row `29aeaa20-...`) returned "No matching exercises
  /// found" in the swap picker after reinstall.
  List<Map<String, dynamic>> getCustomExercises() {
    final customBox = _hive.customBox;
    final results = <Map<String, dynamic>>[];
    for (final key in customBox.keys) {
      final raw = customBox.get(key);
      if (raw is! Map) continue;
      final ex = Map<String, dynamic>.from(raw);
      if (isCustomExerciseRow(key, ex)) {
        // Inject Hive key as `id` per Gate 16 / feedback_id_must_be_injected_on_get.md.
        // Restored entries from sync_community._restoreCustomExercises do not
        // carry an `id` value field — the deterministic v5 UUID lives in the
        // Hive key (custom_exercise_<uuid>). Without this injection,
        // downstream consumers (swap picker, template builder) see id=null
        // and cannot diff or delete the entry.
        if (ex['id'] == null) {
          ex['id'] = key;
        }
        results.add(ex);
      }
    }
    return results;
  }

  /// Whether the exercise list (a name, or an older name in `name_aliases`) or
  /// one of the user's own exercises already holds [name]
  /// ([exerciseDuplicateKey]). The custom-exercise create guard (f2a6c8).
  ///
  /// No row is skipped: every hand-pick list shows every exercise, so a taken
  /// name can always be found by search (founder 2026-11-28).
  bool isNameTaken(String name) {
    final target = exerciseDuplicateKey(name);
    if (target.isEmpty) return false;
    for (final raw in _hive.exerciseBox.values) {
      if (raw is! Map) continue;
      final n = raw['name'];
      if (n is String && exerciseDuplicateKey(n) == target) return true;
      final aliases = raw['name_aliases'];
      if (aliases is List &&
          aliases.any((a) => a is String && exerciseDuplicateKey(a) == target)) {
        return true;
      }
    }
    return customNamesLower().any((n) => exerciseDuplicateKey(n) == target);
  }

  /// The user's custom exercise names, trimmed and lower-cased. Names only:
  /// the L2 repair (d4b8e1, Batch 0b) uses it to REMOVE customs the generator
  /// added on its own, and [isNameTaken] uses it to refuse a taken name. Never
  /// used to offer an exercise.
  Set<String> customNamesLower() {
    final names = <String>{};
    for (final c in getCustomExercises()) {
      final n = (c['name'] as String?)?.trim().toLowerCase() ?? '';
      if (n.isNotEmpty) names.add(n);
    }
    return names;
  }

  /// Returns all distinct categories present in the exercise library.
  List<String> getCategories() {
    final categories = <String>{};
    for (final e in getAll()) {
      final cat = e['category'] as String?;
      if (cat != null) categories.add(cat);
    }
    return categories.toList()..sort();
  }
}
