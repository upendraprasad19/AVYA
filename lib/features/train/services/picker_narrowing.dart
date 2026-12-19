import 'package:icanbefitter/core/utils/exercise_name_identity.dart';
import 'package:icanbefitter/shared/repositories/picker_rows.dart';

/// True when [typed] is a search: its `exerciseDuplicateKey` is not empty.
/// A query of only spaces is no search.
bool isPickerSearch(String typed) => exerciseDuplicateKey(typed).isNotEmpty;

/// Rows of [rows] that match [query] (empty = all) and the [category] chip
/// ('All' = every category), and how many matched the query but not the chip.
///
/// The one rule of the two Train sheets that have category chips (swap sheet,
/// add sheet). With no search the chip is a plain filter and `hiddenByChip`
/// is 0.
({List<PickerRow> shown, int hiddenByChip}) narrowPickerRows(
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
  var hidden = 0;
  for (final e in rows) {
    if (!matchesQuery(e)) continue;
    if (inChip(e)) {
      shown.add(e);
    } else if (q.isNotEmpty) {
      hidden++;
    }
  }
  return (shown: shown, hiddenByChip: hidden);
}
