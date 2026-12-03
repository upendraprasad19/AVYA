import 'package:uuid/uuid.dart';

/// Pure rules of the user's own (custom) foods: the id a food gets, the keys of
/// one food, the values derived from the per-100 g numbers, the share rule of
/// an edit. No Hive, no network: `NutritionWriteService.upsertCustomFood` is
/// the one writer that applies them (programme step 4a, OI-558 item 1, plan
/// `docs/plans/custom-food-manage.md`), and the tests pin each on its own.

/// Namespace of the v5 id of a custom food. NEVER change it: the cloud rows and
/// every device's rows hold ids minted under it.
const String kCustomFoodNamespace = '5a1f0b0c-9dad-11d1-80b4-00c04fd430c8';

/// Prefix of a custom food's `customBox` key (`custom_food_<ms>` for a food made
/// on this device, `custom_food_<cloud id>` for one restored). The prefix ALONE
/// selects a food: a restored row carries no `type` and no `is_custom`.
const String kCustomFoodKeyPrefix = 'custom_food_';

final RegExp _uuidShape = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');

const Uuid _uuid = Uuid();

bool isUuidShape(Object? v) => v is String && _uuidShape.hasMatch(v);

/// The key two foods are "the same name" by (CLAUDE.md f2a6c8 for exercises,
/// applied to foods): trimmed and lower-cased. The cloud's unique index is on
/// `(user_id, lower(name))`.
String customFoodNameKey(Object? name) =>
    (name is String ? name : '').trim().toLowerCase();

/// The id the repository SHOWS for a custom-food row: the stored `id`, else the
/// key suffix it injects (`FoodRepository._ownFoods`). The writer's edit and
/// delete, the settle and the drain's key checks all use THIS one rule (programme
/// step 4b: four copies had drifted into existence).
String shownCustomFoodId(String key, Map row) =>
    (row['id'] ?? key.substring(kCustomFoodKeyPrefix.length)).toString();

/// The `id` a STORED row carries when it is a uuid, else null. Never the key
/// suffix the repository injects for an id-less row.
String? storedUuidOf(Map row) {
  final id = row['id'];
  return isUuidShape(id) ? id as String : null;
}

/// The v5 id of (user, food, lower(name)). [name] is trimmed by the caller.
String customFoodV5Id(String userId, String name) =>
    _uuid.v5(kCustomFoodNamespace, '$userId|food|${name.toLowerCase()}');

/// The id a NEW (or id-less) food gets: its v5, unless another own food already
/// holds that id under a DIFFERENT name (a food renamed away from that name
/// keeps its id), in which case a random v4. A second food is never written
/// with a held id. [rows] are the user's own food rows.
String mintCustomFoodId({
  required String userId,
  required String name,
  required Iterable<Map> rows,
  String Function()? randomId,
}) {
  final candidate = customFoodV5Id(userId, name);
  final mine = customFoodNameKey(name);
  for (final r in rows) {
    if (storedUuidOf(r) == candidate && customFoodNameKey(r['name']) != mine) {
      return (randomId ?? _uuid.v4)();
    }
  }
  return candidate;
}

double _n(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? 0;
  return 0;
}

/// The serving-size values derived from the per-100 g numbers: the same rule
/// `addCustomFood` has always used (rounded to a whole number).
Map<String, num> customFoodStdFields({
  required double caloriesPer100g,
  required double proteinPer100g,
  required double carbsPer100g,
  required double fatPer100g,
  double? servingG,
}) {
  final factor = (servingG ?? 100) / 100.0;
  return {
    'calories_std': (caloriesPer100g * factor).round(),
    'protein_std': (proteinPer100g * factor).round(),
    'carbs_std': (carbsPer100g * factor).round(),
    'fat_std': (fatPer100g * factor).round(),
  };
}

/// True when [next] changes what a reviewer would be judging: the name, any
/// per-100 g value, the serving weight or the serving description.
bool customFoodContentChanged(Map old, Map next) {
  if (customFoodNameKey(old['name']) != customFoodNameKey(next['name'])) {
    return true;
  }
  for (final k in const [
    'calories_per_100g',
    'protein_per_100g',
    'carbs_per_100g',
    'fat_per_100g',
    'fiber_per_100g',
  ]) {
    if ((_n(old[k]) - _n(next[k])).abs() > 1e-9) return true;
  }
  // A stored row with no serving weight or description (a restored or legacy
  // row; both cloud columns are nullable) is shown by the sheet as the
  // defaults, so saving it untouched is not a change a reviewer must judge.
  double servingG(Map m) {
    final v = m['standard_serving_g'];
    return v == null || (v is String && v.trim().isEmpty) ? 100 : _n(v);
  }

  if ((servingG(old) - servingG(next)).abs() > 1e-9) return true;
  return _servingDesc(old['standard_serving_desc']) !=
      _servingDesc(next['standard_serving_desc']);
}

/// The serving description with the two placeholder defaults (the sheet's
/// '1 serving', the writer's '100g') and empty folded to one value.
String _servingDesc(Object? v) {
  final s = (v ?? '').toString().trim();
  return (s.isEmpty || s == '1 serving' || s == '100g') ? '' : s;
}

/// `submitted_to_db` after an edit. A food that is not yet submitted takes the
/// toggle. A submitted food keeps it, EXCEPT that a content edit of a food that
/// is not (locally) approved withdraws it from the review queue, so reviewers
/// do not vote on a changed food. The local `approved` can be stale-false
/// against a cloud `true` (nothing writes it back); then the reset is harmless:
/// the cloud keeps `approved`, only `submitted_to_db` goes false.
bool submittedAfterEdit({
  required bool wasSubmitted,
  required bool approved,
  required bool contentChanged,
  required bool requestedShare,
}) {
  if (!wasSubmitted) return requestedShare;
  if (approved) return true;
  return !contentChanged;
}

/// The chip's review notice applies to a food that is submitted and not approved.
bool customFoodEditWithdrawsReview(Map row) =>
    row['submitted_to_db'] == true && row['approved'] != true;
