import 'package:icanbefitter/core/utils/pg_text.dart';
import 'package:uuid/uuid.dart';

/// Pure rules of custom foods (the user's own, and the anonymised row another
/// user sees in the community review list): the id a food gets, the keys of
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
/// applied to foods): trimmed and lower-cased, of the text that is stored
/// ([pgSafeText], OI-751). The cloud's unique index is on
/// `(user_id, lower(name))`.
String customFoodNameKey(Object? name) =>
    pgSafeText(name is String ? name : '').trim().toLowerCase();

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

/// The number a stored value holds, or null when it holds none (a null, an
/// empty or unparseable String): the UNKNOWN of programme step 6a (plan
/// `docs/plans/custom-food-values.md`).
double? _numOrNull(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim());
  return null;
}

/// What a number field of the sheet holds: a blank (empty, or a lone `.`) is
/// UNKNOWN (null); `0` and `0.0` are a KNOWN zero; `5.` is 5.
double? parseCustomFoodNumber(String text) {
  final t = text.trim();
  if (t.isEmpty || t == '.') return null;
  return double.tryParse(t);
}

/// Largest number a field may hold before it is converted (a pasted 310-digit
/// number parses to Infinity; `(x * 1000).round()` of it throws).
const double kCustomFoodTypedMax = 100000;

/// Bounds of the serving weight, in the sheet's unit (grams; ml joins in 6b).
const double kCustomFoodServingMin = 1;
const double kCustomFoodServingMax = 10000;

/// The per-100 limits the sheet's Save validator enforces, in ONE place so
/// everything that FILLS a field (the AI estimate, programme step 6c) is
/// saveable by construction: a value inside them can never fail Save with an
/// error about a number the user did not type.
const double kCustomFoodCaloriesPer100Min = 0.1;
const double kCustomFoodCaloriesPer100Max = 2000;
const double kCustomFoodMacroPer100Max = 100;
const double kCustomFoodFiberPer100Max = 50;

double _roundTo(double v, int decimals) {
  var m = 1.0;
  for (var i = 0; i < decimals; i++) {
    m *= 10;
  }
  return (v * m).roundToDouble() / m;
}

/// The per-100 g value of [typed], a number typed FOR ONE SERVING of
/// [servingAmount]: `typed * 100 / servingAmount`, rounded to 4 decimals; null
/// (unknown) stays null. Throws [ArgumentError] for a weight that is not finite
/// within [kCustomFoodServingMin] to [kCustomFoodServingMax] or a typed value
/// that is negative, not finite or above [kCustomFoodTypedMax]: the sheet
/// validates both BEFORE calling, so a blank or 0 weight never reaches the
/// division (NaN would pass every range guard and `jsonEncode` of it throws).
double? perHundredFromServing(double? typed, double servingAmount) {
  if (!servingAmount.isFinite ||
      servingAmount < kCustomFoodServingMin ||
      servingAmount > kCustomFoodServingMax) {
    throw ArgumentError.value(servingAmount, 'servingAmount');
  }
  if (typed == null) return null;
  if (!typed.isFinite || typed < 0 || typed > kCustomFoodTypedMax) {
    throw ArgumentError.value(typed, 'typed');
  }
  return _roundTo(typed * 100 / servingAmount, 4);
}

/// The text a sheet field shows for [per100] at [servingAmount]: the value for
/// one serving, ONE decimal (the input formatter cuts longer text on every
/// edit, so a longer seed could never be retyped), a trailing `.0` dropped.
/// Null (unknown), or a weight outside the bounds, shows ''.
String servingTextFor(double? per100, double servingAmount) {
  if (per100 == null ||
      !per100.isFinite ||
      !servingAmount.isFinite ||
      servingAmount < kCustomFoodServingMin ||
      servingAmount > kCustomFoodServingMax) {
    return '';
  }
  final r = _roundTo(per100 * servingAmount / 100, 1);
  return r == r.roundToDouble() ? r.toInt().toString() : r.toString();
}

/// The five values a custom food carries, by the name of the field.
const List<String> kCustomFoodValueFields = [
  'calories',
  'protein',
  'carbs',
  'fat',
  'fiber',
];

/// True when [row] holds the value [field] (one of [kCustomFoodValueFields]):
/// the per-100 g value is a number, or the serving value `<field>_std` is
/// (exactly `freePickItem.macro()`'s test in `diet_plan_free_item.dart`: a
/// `num`, so a numeric String is NOT known, the B-pass of step 6a).
bool customFoodValueKnown(Map row, String field) {
  if (row['${field}_per_100g'] is num) return true;
  return field != 'fiber' && row['${field}_std'] is num;
}

/// The macros (protein, carbs, fat) of [row] that are UNKNOWN, in that order.
/// Fiber is optional and never listed: the ONE source of the Search row's
/// "some values unknown", the diet chart's exclusion and the log-tap notice.
List<String> customFoodUnknownFields(Map row) => [
      for (final f in const ['protein', 'carbs', 'fat'])
        if (!customFoodValueKnown(row, f)) f,
    ];

/// The sentence the log tap shows for a food whose [unknown] macros (the names
/// from [customFoodUnknownFields]) count as 0 in the entry: "Protein and fat are
/// unknown for X and count as 0." (programme step 6a).
String customFoodUnknownNotice(String name, List<String> unknown) {
  String cap(String s) => s[0].toUpperCase() + s.substring(1);
  final list = unknown.length <= 1
      ? unknown.join()
      : '${unknown.sublist(0, unknown.length - 1).join(', ')} and ${unknown.last}';
  final verb = unknown.length == 1 ? 'is' : 'are';
  return '${cap(list)} $verb unknown for $name and count as 0.';
}

/// A food may be offered for community review only when calories, protein,
/// carbs and fat are known (fiber is optional): a library copy must not carry
/// an unknown a reviewer cannot see.
///
/// A food or drink measured in ml may be shared (programme step 6e, OI-590),
/// but only when the unit REACHES the cloud: with [unitSent] false (the writer
/// passes the engaged `disable_custom_food_unit` switch, whose writer stores
/// no unit and whose push omits `weight_unit`) an ml row would reach a reviewer
/// as grams, so it is not shareable. Both writer calls pass it: the edit judges
/// the merged row, the create the unit the user CHOSE.
bool customFoodShareable(Map row, {bool unitSent = true}) =>
    customFoodValueKnown(row, 'calories') &&
    customFoodUnknownFields(row).isEmpty &&
    (unitSent || customFoodServingUnit(row) != 'ml');

/// The line a reviewer reads under a food in the community review list: the
/// calories per 100 g or per 100 ml, then the protein. The unit is the one rule
/// the sheet and the diet chart use ([customFoodServingUnit]); an item with NO
/// `weight_unit` key (an Edge Function that has not been redeployed sends none)
/// states no unit rather than inventing grams.
String customFoodReviewSubtitle(Map item) {
  final kcal = '${item['calories_per_100g'] ?? '?'}';
  final protein = '${item['protein_per_100g'] ?? '?'}';
  final unit = !item.keys.contains('weight_unit')
      ? ' per 100 g or ml'
      : customFoodServingUnit(item) == 'ml'
          ? '/100ml'
          : '/100g';
  return '$kcal kcal$unit \u00B7 ${protein}g protein';
}

/// The two units a custom food's serving can be measured in (programme step 6b,
/// plan `docs/plans/custom-food-unit.md`).
const List<String> kCustomFoodUnits = ['g', 'ml'];

/// The unit of [row]'s serving: `'ml'` only for the stored value `'ml'`, else
/// `'g'` (an absent key, null, `'g'` or anything else is grams). The field is
/// `weight_unit`, the same name and meaning the library rows already carry
/// (OI-517, `isLiquidFood`).
String customFoodServingUnit(Map row) =>
    row['weight_unit'] == 'ml' ? 'ml' : 'g';

/// [unit] as the writer stores it: `'ml'` or `'g'` (anything else is grams).
String normalizeCustomFoodUnit(String? unit) => unit == 'ml' ? 'ml' : 'g';

/// The one copy of the serving-size error, in the food's unit (the sheet's
/// inline check and [customFoodValidationError] both use it).
String customFoodServingError(String unit) => unit == 'ml'
    ? 'Serving volume must be 1–10,000 ml'
    : 'Serving weight must be 1–10,000 g';

/// The serving-size values derived from the per-100 g numbers: the same rule
/// `addCustomFood` has always used (rounded to a whole number). An unknown
/// (null) macro has a null serving value; all four keys are always present so
/// the push can clear a cloud column.
Map<String, num?> customFoodStdFields({
  required double? caloriesPer100g,
  required double? proteinPer100g,
  required double? carbsPer100g,
  required double? fatPer100g,
  double? servingG,
}) {
  final factor = (servingG ?? 100) / 100.0;
  num? std(double? v) => v == null ? null : (v * factor).round();
  return {
    'calories_std': std(caloriesPer100g),
    'protein_std': std(proteinPer100g),
    'carbs_std': std(carbsPer100g),
    'fat_std': std(fatPer100g),
  };
}

/// True when [next] changes what a reviewer would be judging: the name, any
/// per-100 g value, the serving weight or the serving description. A value
/// that is unknown on one side and a number on the other IS a change (0 to
/// unknown and back); with [nullIsZero] (the writer passes the engaged switch
/// `disable_custom_food_unknown_values`) an unknown reads as 0, the old rule.
bool customFoodContentChanged(Map old, Map next, {bool nullIsZero = false}) {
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
    final a = _numOrNull(old[k]);
    final b = _numOrNull(next[k]);
    if (nullIsZero) {
      if (((a ?? 0) - (b ?? 0)).abs() > 1e-9) return true;
    } else if ((a == null) != (b == null)) {
      return true;
    } else if (a != null && (a - b!).abs() > 1e-9) {
      return true;
    }
  }
  // A stored row with no serving weight or description (a restored or legacy
  // row; both cloud columns are nullable) is shown by the sheet as the
  // defaults, so saving it untouched is not a change a reviewer must judge. A
  // weight of 0 or less is shown as 100 too.
  double servingG(Map m) {
    final n = _numOrNull(m['standard_serving_g']);
    return n == null || n <= 0 ? 100 : n;
  }

  if ((servingG(old) - servingG(next)).abs() > 1e-9) return true;
  // The unit changes what the weight means (250 g is not 250 ml); an absent
  // key equals `'g'` on both sides.
  if (customFoodServingUnit(old) != customFoodServingUnit(next)) return true;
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

/// Programme step 4c (OI-588): a community-approved food is LOCKED (founder
/// decision 4: it is the same `user_custom_foods` row other users read). Pure:
/// [enabled] is the lock switch, read by the caller (`SyncFlags
/// .customFoodLockEnabled`), never here. The local `approved` is true only when
/// the cloud said so (`adoptCloudApprovedFoods`, or a restored row).
const String kCustomFoodLockedMessage =
    'This food is approved by the community and cannot be changed or deleted.';

bool customFoodLocked(Map row, {required bool enabled}) =>
    enabled && row['approved'] == true;

/// The chip's review notice applies to a food that is submitted and not approved.
bool customFoodEditWithdrawsReview(Map row) =>
    row['submitted_to_db'] == true && row['approved'] != true;

// ── OI-579: a device that holds a food adopts another device's newer edit ──
// Plan `docs/plans/custom-food-adopt-cloud-edit.md` (v3). Pure: the restore
// (`SyncService._restoreCustomFoods`) and `NutritionWriteService
// .adoptCloudFoodEdits` apply them; the tests pin each on its own.

/// The nine value columns of `user_custom_foods` a food may hold as UNKNOWN
/// (null): five per-100 g and four serving values (no `fiber_std`). The push
/// projection (`_projectCustomFood`) iterates this same list.
const List<String> kCustomFoodValueKeys = [
  'calories_per_100g',
  'protein_per_100g',
  'carbs_per_100g',
  'fat_per_100g',
  'fiber_per_100g',
  'calories_std',
  'protein_std',
  'carbs_std',
  'fat_std',
];

/// The columns an adoption writes besides the nine values: the food's name,
/// its serving description and weight, its unit, its counters. `created_at`
/// (the writer's tie-break key, a different text on each side), `approved`
/// (step 4c's own adoption), `id`, `user_id`, `updated_at`, `type` and any
/// local-only key are never compared and never written.
const List<String> kCustomFoodAdoptExtraKeys = [
  'name',
  'standard_serving_desc',
  'standard_serving_g',
  'weight_unit',
  'times_logged',
  'submitted_to_db',
];

/// One comparable value: an absent key and a null are equal (null); a number or
/// a numeric String is its `double` (120 and 120.0 and '120' are equal); the
/// unit is `'ml'` or else `'g'` (the column is nullable, null = grams).
Object? _adoptComparable(String key, Object? v) {
  if (key == 'weight_unit') {
    return normalizeCustomFoodUnit(v is String ? v : null);
  }
  if (v == null) return null;
  if (key == 'name') return v is String ? v : v.toString();
  if (key == 'standard_serving_desc' || key == 'submitted_to_db') return v;
  return _numOrNull(v);
}

/// The comparable content of a food, the same keys for a LOCAL row and a CLOUD
/// row (OI-579 decision 1). Why not a fingerprint: the cloud returns
/// `created_at` as `+00:00` where a pre-OI-652 writer stored local time with no offset,
/// a null for every unknown column where a legacy local row has no key, and
/// doubles for whole numbers, so two fingerprints of one unchanged food differ.
Map<String, Object?> normalizedCustomFoodContent(Map row) => {
      for (final k in kCustomFoodValueKeys) k: _adoptComparable(k, row[k]),
      for (final k in kCustomFoodAdoptExtraKeys)
        k: _adoptComparable(k, row[k]),
    };

/// True when the cloud row's content differs from the local row's.
bool customFoodContentDiffers(Map local, Map cloud) {
  final a = normalizedCustomFoodContent(local);
  final b = normalizedCustomFoodContent(cloud);
  for (final k in a.keys) {
    if (a[k] != b[k]) return true;
  }
  return false;
}

/// The stamp of one food id: the sorted `updated_at` strings of every local key
/// that holds it. Every edit goes through `upsertCustomFood`, which sets
/// `updated_at`, so the stamp moves with every edit and never moves back (an
/// edit and its revert return the pushed fingerprint to its old value, the
/// stamp does not: the ABA hole of plan review round 2).
String customFoodEditStamp(Iterable<Map> rowsOfOneId) {
  final s = [for (final r in rowsOfOneId) (r['updated_at'] ?? '').toString()]
    ..sort();
  return s.join('|');
}

/// OI-579 decision 1: adopt the cloud row's content into a HELD food only when
/// ALL hold. [baselineFp] and [baselineStamp] were read BEFORE the cloud rows
/// were fetched; [storedFp], [stampNow] and [localFp] are read inside the writer
/// lock. `baselineFp` must be a non-empty string (the device had a confirmed
/// state for this id); `storedFp == baselineFp` (no push of the user's own edit
/// was confirmed between fetch and lock); `stampNow == baselineStamp` (no edit
/// at all in between, a revert included); `localFp == storedFp` (the local row
/// has no unpushed edit); and the content really differs. Anything missing
/// means "cannot tell" and adopts nothing.
bool shouldAdoptCloudFood({
  required String? baselineFp,
  required String? baselineStamp,
  required String? storedFp,
  required String? stampNow,
  required String? localFp,
  required bool contentDiffers,
}) {
  if (baselineFp == null || baselineFp.isEmpty) return false;
  if (baselineStamp == null || stampNow == null) return false;
  if (storedFp != baselineFp) return false;
  if (stampNow != baselineStamp) return false;
  if (localFp != storedFp) return false;
  return contentDiffers;
}

/// What one food id looked like BEFORE the cloud rows were fetched: the stored
/// (last confirmed) fingerprint of its push and the stamp of its keys.
class CustomFoodBaselineEntry {
  const CustomFoodBaselineEntry(this.fp, this.stamp);
  final String fp;
  final String stamp;
}

/// The row an adoption writes for one key: [local] with the cloud row's
/// content. A cloud null is written as a present null (the step 6a unknown
/// rule); the unit is `'ml'` or else `'g'`. `id`, `type`, `updated_at`,
/// `created_at`, `approved` and every local-only key stay as they are.
Map<String, dynamic> adoptedCustomFoodRow(Map local, Map cloud) {
  final out = Map<String, dynamic>.from(local);
  for (final k in kCustomFoodValueKeys) {
    out[k] = cloud[k];
  }
  out['name'] = cloud['name'];
  for (final k in const [
    'standard_serving_desc',
    'standard_serving_g',
    'times_logged',
    'submitted_to_db',
  ]) {
    out[k] = cloud[k];
  }
  final unit = cloud['weight_unit'];
  out['weight_unit'] = normalizeCustomFoodUnit(unit is String ? unit : null);
  return out;
}

/// OI-652 (diagnose `9c1e4b`): the stamp a stored instant (`created_at`) is
/// written with: ALWAYS UTC with a `Z` (`docs/naming_conventions.md`: an `_at`
/// field is an absolute UTC instant). `DateTime.now().toIso8601String()` has NO
/// offset, and PostgREST reads a `timestamptz` with no offset as UTC, so a phone
/// at 16:50 IST stored 16:50 UTC, hours in the future. Named apart from
/// `CompletionPromptStore.utcStamp(String)` (the same fix for the completion tile).
String utcInstantStamp(DateTime now) => now.toUtc().toIso8601String();

/// OI-652: the ONE comparison of two custom foods' (or saved meals') stored
/// `created_at`, by INSTANT. Rows stamped before this fix hold the phone's local
/// time with no offset (`DateTime.tryParse` reads such a string as the READING
/// phone's local time: right for the phone that wrote it, the only phone that
/// holds one, because a cloud row always carries an offset); rows stamped now
/// hold a `Z`; a cloud-restored row `+00:00`. Compared as strings those no
/// longer sort by instant. Both parse: instant order (`Z` and `+00:00` of one
/// instant are equal); one parses: it is newer than an unparseable or empty
/// stamp; neither parses: the old string order.
int compareCustomFoodCreatedAt(Object? a, Object? b) {
  final sa = (a ?? '').toString();
  final sb = (b ?? '').toString();
  final da = DateTime.tryParse(sa);
  final db = DateTime.tryParse(sb);
  if (da != null && db != null) return da.compareTo(db);
  if (da != null) return 1;
  if (db != null) return -1;
  return sa.compareTo(sb);
}
