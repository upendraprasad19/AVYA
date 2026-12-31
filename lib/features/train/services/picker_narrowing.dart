import 'package:icanbefitter/core/utils/exercise_name_identity.dart';
import 'package:icanbefitter/shared/repositories/picker_rows.dart';

/// True when [typed] is a search: its `exerciseDuplicateKey` is not empty.
/// A query of only spaces is no search.
bool isPickerSearch(String typed) => exerciseDuplicateKey(typed).isNotEmpty;

/// The [rows] a sheet lists for [query] (empty = all) under the [category] chip
/// ('All' = every category): `shown` first, then `others`, the matches of other
/// categories. Both in the order of [rows].
///
/// The one rule of the two Train sheets that have category chips (swap sheet,
/// add sheet). With no search the chip is a plain filter and `others` is empty.
/// With one the chip only decides what comes first: a name typed is always
/// found (O16; the swap sheet picks the chip itself).
({List<PickerRow> shown, List<PickerRow> others}) narrowPickerRows(
  List<PickerRow> rows, {
  required String query,
  required String category,
}) {
  final q = exerciseDuplicateKey(query);
  final allCategories = category.toLowerCase() == 'all';
  bool inChip(PickerRow e) =>
      allCategories || PickerRows.inCategory(e, category);

  bool hit(Object? name) =>
      exerciseDuplicateKey(name?.toString() ?? '').contains(q);
  bool matchesQuery(PickerRow e) {
    if (q.isEmpty) return true;
    final aliases = e['name_aliases'];
    return hit(e['name']) || (aliases is List && aliases.any(hit));
  }

  final shown = <PickerRow>[];
  final others = <PickerRow>[];
  for (final e in rows) {
    if (!matchesQuery(e)) continue;
    if (inChip(e)) {
      shown.add(e);
    } else if (q.isNotEmpty) {
      others.add(e);
    }
  }
  return (shown: shown, others: others);
}
