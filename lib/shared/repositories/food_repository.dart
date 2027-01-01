import 'package:icanbefitter/core/services/custom_food_rules.dart'
    show compareCustomFoodCreatedAt;
import 'package:icanbefitter/core/services/hive_service.dart';

/// Queries the foods: the bundled library in the device-wide `foodBox`
/// (1444 rows seeded from `assets/data/food_database.json`) and the
/// SIGNED-IN user's own foods in the per-user `customBox`.
///
/// All reads are local Hive lookups — zero network latency.
///
/// ONE rule (OI-557 + OI-212, diagnose a59977): `foodBox` is shared by every
/// account on the device and sign-out never clears it, so a row that belongs to
/// an ACCOUNT is never read from it ([isAccountOwnedRow]). A user's own food
/// lives in `customBox` (per user) and is read from there; it is searched
/// first. Every new member is private (eight test fakes
/// `implements FoodRepository`) except the two statics that name the markers.
class FoodRepository {
  FoodRepository._();
  static final FoodRepository _instance = FoodRepository._();
  static FoodRepository get instance => _instance;

  final HiveService _hive = HiveService.instance;

  static const String _ownPrefix = 'custom_food_';

  /// True for a row that belongs to an ACCOUNT and so must never be served
  /// from the device-wide `foodBox`: the copy `addCustomFood` used to write
  /// (`is_custom: true`) or a row projected from `user_custom_foods` by the
  /// community pull (it carries `user_id`; RLS is own-only, so every row that
  /// pull can read is the signed-in user's own). The bundled asset has neither
  /// key (guard test), so the marker is exact. A row with neither key is shared
  /// library data and stays visible (a test pins it, `source: 'community'` too).
  static bool isAccountOwnedRow(Map row) =>
      row['is_custom'] == true || row['user_id'] != null;

  /// True for a [search] result that is the signed-in user's OWN food: `search`
  /// returns the own foods as copies tagged `is_custom: true` and returns a shared
  /// row only when it is NOT account-owned, so the tag is exact. The Search tab
  /// asks this instead of reading the raw key.
  static bool isOwnFoodResult(Map row) => row['is_custom'] == true;

  /// Every `foodBox` row that is shared library data, as fresh maps.
  Iterable<Map<String, dynamic>> _sharedRows() sync* {
    for (final raw in _hive.foodBox.values) {
      if (raw is! Map || isAccountOwnedRow(raw)) continue;
      yield Map<String, dynamic>.from(raw);
    }
  }

  /// Returns all (shared) food items as a list of maps.
  List<Map<String, dynamic>> getAll() => _sharedRows().toList();

  /// The user's OWN foods (`custom_food_*` keys of the customBox): the Search
  /// tab, the Diet chart's swap search (diet chart v3) and [getById].
  ///
  /// Selected by the key PREFIX alone: a row restored from the cloud
  /// (`sync_community.dart`) carries no `type` and no `is_custom`, and
  /// requiring either hid every restored food (APK Test #15.4, the same bug in
  /// `exercise_repository.dart`). Custom exercises use `custom_exercise_`. The
  /// key's suffix is injected as `id` when a row has none. Rows that share an
  /// `id` collapse to the NEWEST `created_at` (a re-save mints a new key but the
  /// id is the v5 of user and name), newest first.
  ///
  /// TOTAL and LOSSLESS: reads through the GUARDED box (its `keys` / `get`
  /// serve EMPTY during a wipe, an auth/Hive disagreement and the owner-null
  /// window); a state that THROWS (signed out with no owner, a closed box)
  /// returns an empty list, and one bad row is skipped, never the list. A bundled
  /// lookup therefore never throws because of the user-scoped box.
  List<Map<String, dynamic>> getCustomFoods() => _ownFoods();

  List<Map<String, dynamic>> _ownFoods() {
    final byId = <String, Map<String, dynamic>>{};
    try {
      final box = _hive.customBoxGuarded;
      for (final key in box.keys.toList()) {
        try {
          if (key is! String || !key.startsWith(_ownPrefix)) continue;
          final raw = box.get(key);
          if (raw is! Map) continue;
          final row = Map<String, dynamic>.from(raw);
          if ((row['name'] as String?)?.trim().isNotEmpty != true) continue;
          row['id'] ??= key.substring(_ownPrefix.length);
          final id = row['id'].toString();
          final prev = byId[id];
          if (prev == null ||
              compareCustomFoodCreatedAt(row['created_at'], prev['created_at']) >=
                  0) {
            byId[id] = row;
          }
        } catch (_) {
          continue; // one bad row hides no other food
        }
      }
    } catch (_) {
      // Signed out with no owner, or the box is closed: no own foods, and the
      // caller still answers from the shared library. wrapUserScopedBox logs
      // its own windows; a log here would flood on every keystroke.
      return const [];
    }
    final out = byId.values.toList()
      ..sort((a, b) {
        final byTime = compareCustomFoodCreatedAt(b['created_at'], a['created_at']);
        return byTime != 0
            ? byTime
            : (a['name'] as String).compareTo(b['name'] as String);
      });
    return out;
  }

  /// Returns a single food item by its [id], or null: the shared library row,
  /// else the user's OWN food with that id (so a restored food answers too).
  ///
  /// gate16-exempt: seed-data read. The food JSON already carries its
  /// `id` field (stable seed identifier); the Hive key equals the id.
  /// No re-injection needed.
  Map<String, dynamic>? getById(String id) {
    final raw = _hive.foodBox.get(id);
    if (raw is Map && !isAccountOwnedRow(raw)) {
      return Map<String, dynamic>.from(raw);
    }
    for (final own in _ownFoods()) {
      if (own['id'].toString() == id) return own;
    }
    return null;
  }

  /// Full-text search across food name.
  ///
  /// Case-insensitive substring match. Returns up to [limit] results
  /// (default 50): the user's OWN foods first (each a COPY tagged `is_custom:
  /// true`), then the shared library, de-duplicated by `id`. Own-first means
  /// a user with `limit` or more matching own foods sees no library rows.
  List<Map<String, dynamic>> search(String query, {int limit = 50}) {
    final q = query.toLowerCase();
    bool matches(Map<String, dynamic> food) =>
        q.isEmpty ||
        ((food['name'] as String?)?.toLowerCase() ?? '').contains(q);

    final results = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final own in _ownFoods()) {
      if (!matches(own)) continue;
      seen.add(own['id'].toString());
      results.add({...own, 'is_custom': true});
      if (results.length >= limit) return results;
    }
    for (final food in _sharedRows()) {
      if (!matches(food)) continue;
      if (seen.contains(food['id']?.toString())) continue;
      results.add(food);
      if (results.length >= limit) break;
    }
    return results;
  }

  /// Returns food items filtered by [category].
  List<Map<String, dynamic>> getByCategory(String category) {
    return getAll()
        .where((f) =>
            (f['category'] as String?)?.toLowerCase() ==
            category.toLowerCase())
        .toList();
  }

  /// Returns all distinct categories present in the food database.
  List<String> getCategories() {
    final categories = <String>{};
    for (final f in getAll()) {
      final cat = f['category'] as String?;
      if (cat != null) categories.add(cat);
    }
    return categories.toList()..sort();
  }

  /// Returns Indian foods only (is_indian == true).
  List<Map<String, dynamic>> getIndianFoods({int limit = 50}) {
    final results = <Map<String, dynamic>>[];
    for (final food in _sharedRows()) {
      if (food['is_indian'] == true) {
        results.add(food);
        if (results.length >= limit) break;
      }
    }
    return results;
  }
}
