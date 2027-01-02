// Programme step 6d-i (OI-587, plan `docs/plans/custom-food-logged-unknown.md`):
// the pure rules for the "unknown" marker of a LOGGED meal entry. No Hive, no
// Flutter.
//
// A custom food's blank protein, carbs or fat is UNKNOWN (6a); a logged entry
// still counts it as 0 in its totals (the day total is by design) but REMEMBERS
// it: the entry row carries `unknown_fields` and each item carries `unknown`,
// both lists of [kLoggedUnknownFields] in this canonical order, present ONLY
// when non-empty (every other row stays byte-identical).
import '../utils/number_input.dart' show parseNumberInput;
import 'custom_food_rules.dart' show customFoodUnknownFields;

/// The values a logged entry can remember as unknown: exactly the macros 6a
/// already calls unknown on the food's own surfaces (`customFoodUnknownFields`,
/// the ONE rule; fiber is optional and never listed). Canonical order.
const List<String> kLoggedUnknownFields = ['protein', 'carbs', 'fat'];

/// The entry-row key and the item key.
const String kEntryUnknownKey = 'unknown_fields';
const String kItemUnknownKey = 'unknown';

/// Step 6d-ii (docs/plans/custom-food-slot-carry.md): the two optional keys the
/// slot sync stores on a cloud ENTRY (`nutrition_logs.entries`, kept verbatim by
/// `nutrition_slot_put`). `u` is the entry's marker, `ui` the markers of its
/// items by position within the entry (a list of lists). The sender
/// (`NslotEngine.buildPayload`) and the receiver (`NslotCloudRow.toLocalEntries`)
/// both use these constants, so a one-sided rename cannot compile. Old rows in
/// the cloud hold the literals `u` and `ui`: never change them.
const String kEntryCloudUnknownKey = 'u';
const String kEntryCloudItemUnknownKey = 'ui';

/// [v] as a clean marker list: a non-list is `[]`, a member that is not a
/// string in [kLoggedUnknownFields] is dropped, duplicates collapse, the order is
/// canonical. Never throws.
List<String> normalizeUnknownFields(Object? v) {
  if (v is! List) return const [];
  final seen = <String>{};
  for (final m in v) {
    if (m is String && kLoggedUnknownFields.contains(m)) seen.add(m);
  }
  return [
    for (final f in kLoggedUnknownFields)
      if (seen.contains(f)) f,
  ];
}

/// The union of several marker values (each normalised).
List<String> unionUnknown(Iterable<Object?> lists) {
  final seen = <String>{};
  for (final l in lists) {
    seen.addAll(normalizeUnknownFields(l));
  }
  return [
    for (final f in kLoggedUnknownFields)
      if (seen.contains(f)) f,
  ];
}

/// THE function that sets an entry's marker from its items: the union of each
/// item map's `unknown`. A non-map item counts as nothing.
List<String> entryUnknownOf(Iterable<Object?> items) => unionUnknown([
  for (final it in items)
    if (it is Map) it[kItemUnknownKey],
]);

/// The unknown macros of an own custom food row (protein, carbs, fat that the
/// row does not know), in canonical order. Delegates to 6a's rule, so an absent
/// key counts as unknown and `<f>_std` is honoured.
List<String> unknownOfCustomFoodRow(Map row) =>
    normalizeUnknownFields(customFoodUnknownFields(row));

/// [row] with its entry marker set to [fields]: the key is REMOVED when
/// [fields] is empty (never left stale), written otherwise. Returns [row].
Map<String, dynamic> withEntryUnknown(
  Map<String, dynamic> row,
  Iterable<Object?> fields,
) {
  final n = normalizeUnknownFields(fields.toList());
  if (n.isEmpty) {
    row.remove(kEntryUnknownKey);
  } else {
    row[kEntryUnknownKey] = n;
  }
  return row;
}

/// Which of [fields] the user TYPED in the Edit Macros sheet: a field counts only
/// when its current text is non-empty, parses as a number, and differs from the
/// text it was prefilled with ([initial]). An unchanged field (a stored 20.4
/// shown as `20`) is never a statement, and neither is garbage.
Set<String> typedFields({
  required Map<String, String> initial,
  required Map<String, String> current,
}) {
  final out = <String>{};
  for (final e in current.entries) {
    final text = e.value.trim();
    if (text.isEmpty) continue;
    // The shared parse (number-field 3b): a sign, an exponent, NaN or
    // Infinity is no statement.
    if (parseNumberInput(text) == null) continue;
    if (text == (initial[e.key] ?? '').trim()) continue;
    out.add(e.key);
  }
  return out;
}

/// Programme step 7: the short line under an AI-parsed item that was resolved
/// against a saved food with blank values: "Protein and fat unknown, count as 0".
/// Empty for no unknown macro.
String loggedUnknownItemCaption(List<String> unknown) {
  final u = normalizeUnknownFields(unknown);
  if (u.isEmpty) return '';
  String cap(String s) => s[0].toUpperCase() + s.substring(1);
  final list = u.length == 1
      ? u.first
      : '${u.sublist(0, u.length - 1).join(', ')} and ${u.last}';
  return '${cap(list)} unknown, ${u.length == 1 ? 'counts' : 'count'} as 0';
}

/// The whole number an AI-card edit field stores: [parseNumberInput] (trims,
/// a comma is a dot, no sign, no exponent, finite), rounded; null = nothing
/// readable. The card's Save and [statedByWholeNumber] both use it, so a
/// statement is exactly a field Save stores a typed number for (number-field
/// 3b B-pass P2-2).
int? wholeNumberOf(String text) => parseNumberInput(text)?.round();

/// The macros of [initial] (the texts an edit sheet was prefilled with) that the
/// user STATED in [current]: a field counts only when [wholeNumberOf] reads its
/// text and the text differs from its prefill. The parse is EXACTLY the one
/// the sheet's Save makes (" 5" is a statement and Save stores 5; "3.5" is a
/// statement and Save stores 4; "abc" or "-5" is none and Save keeps 0), so a
/// statement never clears the marker while Save stores 0 for it. Built on
/// [typedFields].
Set<String> statedByWholeNumber({
  required Map<String, String> initial,
  required Map<String, String> current,
}) =>
    typedFields(
      initial: initial,
      current: {
        for (final e in current.entries)
          e.key: wholeNumberOf(e.value) != null ? e.value : '',
      },
    );

/// [unknown] without the macros the user [stated] (canonical order kept).
List<String> unknownAfterStated(List<String> unknown, Iterable<String> stated) {
  final gone = stated.toSet();
  return [
    for (final f in normalizeUnknownFields(unknown))
      if (!gone.contains(f)) f,
  ];
}
