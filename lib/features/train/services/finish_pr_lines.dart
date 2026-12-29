// The FINISH banner's lines (OI-538 Landing 4e-i-b3-i, plan
// docs/plans/2026-12-01-coach-parity-l4.md "4e-i-b3-i" v1, v1.1, v1.2):
// the records THIS session raised, by the app's one PR rule.
//
// Both inputs come from the same walk (`prFlagDetailsOf`), read before the
// session's saves and after them. A line is printed for a (name, day) whose
// flagged row is `beaten` after the session and was not already that day's
// record at the same or a higher value before it (P4: a second same-day
// session, or a coach log earlier today, never re-announces a record).
//
// Pure: no Hive, no Riverpod, never throws on the maps it is given.

import 'exercise_pr_flags.dart';

/// One exercise this session saved: the Hive key `logExercise` returned and
/// the name the session showed.
typedef FinishSavedRow = ({String key, String name});

/// One record this session raised: the exercise, the new value and the one it
/// beat, printed as the PR list prints them ([earlierText] is '' when the
/// older value cannot be printed).
typedef FinishPrRecord = ({
  String name,
  String text,
  String earlierText,
  bool isReps,
});

/// The line a record prints as.
String finishPrLineOf(FinishPrRecord r) => r.earlierText.isEmpty
    ? '${r.name}: ${r.text}'
    : '${r.name}: ${r.text} (was ${r.earlierText})';

/// The banner lines: [finishPrRecords] printed.
///
/// [before] / [after] are `prFlagDetailsOf` over the exercise-log rows read
/// before the first save and after the last write of the completion.
List<String> finishPrLines({
  required Map<String, PrFlag> before,
  required Map<String, PrFlag> after,
  required Iterable<FinishSavedRow> saved,
}) =>
    finishPrRecords(before: before, after: after, saved: saved)
        .map(finishPrLineOf)
        .toList();

/// The records this session raised, in session order, at most one per
/// (name key, day).
List<FinishPrRecord> finishPrRecords({
  required Map<String, PrFlag> before,
  required Map<String, PrFlag> after,
  required Iterable<FinishSavedRow> saved,
}) {
  // (name key, day, unit) -> the flagged row of that day, in each map. The
  // rule flags at most one row per name, day and unit (OI-761).
  Map<String, PrFlag> flaggedByNameDay(Map<String, PrFlag> flags) {
    final out = <String, PrFlag>{};
    for (final f in flags.values) {
      final nameKey = f.nameKey;
      final day = f.day;
      if (!f.isPr || nameKey == null || day == null) continue;
      out['$nameKey|$day|${f.value?.unit}'] = f;
    }
    return out;
  }

  final afterFlagged = flaggedByNameDay(after);
  final beforeFlagged = flaggedByNameDay(before);
  final handled = <String>{};
  final records = <FinishPrRecord>[];
  for (final row in saved) {
    final savedFlag = after[row.key];
    final nameKey = savedFlag?.nameKey;
    final day = savedFlag?.day;
    if (nameKey == null || day == null) continue;
    final dk = '$nameKey|$day|${savedFlag?.value?.unit}';
    if (!handled.add(dk)) continue;
    final a = afterFlagged[dk];
    final av = a?.value;
    if (a == null || av == null || !a.beaten) continue;
    final b = beforeFlagged[dk];
    final bv = b?.value;
    // P4: the day's record in this unit was already there, at the same
    // or a higher value: this session did not raise it.
    if (bv != null && av.value <= bv.value) continue;
    // A value the PR list cannot print (a non-finite coach value) gives no
    // line rather than a broken one.
    final text = a.text;
    if (text.isEmpty) continue;
    final earlier = a.earlierBest;
    // The rule compares within one unit (OI-761), so the "was" is in it.
    records.add((
      name: row.name.trim(),
      text: text,
      earlierText: earlier == null ? '' : a.earlierBestText,
      isReps: av.unit == 'reps',
    ));
  }
  return records;
}
