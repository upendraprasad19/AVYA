// AS6e-1d (OI-300): the sentences of a Progress Review with their places
// filled, in the words and units of the Captain's Log. Pure. The places and
// their values: supabase/functions/progress-review/contract.ts, fixture
// supabase/functions/_shared/testdata/progress_review_contract.json.

import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/copy/progress_review_copy.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/weight_units.dart' show kLbsPerKg;

import 'captains_log.dart';
import 'captains_log_text.dart';
import 'progress_review_answer.dart';
import 'progress_review_findings.dart' show ReviewPart;

final _place = RegExp(r'\{\{(\w+)\}\}');

/// Null when a place cannot be filled: half a sentence is none.
String? reviewSentence(ReviewLine line, {required bool metric}) {
  var whole = true;
  final text = line.text.replaceAllMapped(_place, (m) {
    final value = _valueOf(m[1]!, line.values[m[1]], metric);
    whole = whole && value != null;
    return value ?? '';
  });
  // A place in another form is one nobody filled.
  return whole && !text.contains('{{') ? text : null;
}

String? _valueOf(String name, Object? v, bool metric) => switch ((name, v)) {
      ('lift' || 'slot', final String s) when s.isNotEmpty => s,
      ('date', final String key) when parseDayKey(key) != null =>
        CaptainsLogCopy.dayMonthYear(key),
      (
        'from' || 'to' || 'before' || 'now',
        {'kg': final num kg, 'reps': final int reps}
      ) =>
        CaptainsLogCopy.liftSet(kg.toDouble(), reps),
      ('days', final List<Object?> days)
          when days.isNotEmpty &&
              days.every((d) => d is int && d >= 1 && d <= 7) =>
        CaptainsLogCopy.trainingDays(days.cast<int>()),
      ('gap' || 'per_week', final num kg) =>
        CaptainsLogCopy.weightOf(kg * (metric ? 1 : kLbsPerKg), metric),
      ('minutes', final int n) => CaptainsLogCopy.duration(n),
      ('steps', final int n) => CaptainsLogCopy.grouped(n),
      (
        'good_days' || 'before_days' || 'window_days' || 'nights' || 'days',
        final int n
      ) =>
        '$n',
      _ => null,
    };

/// The day a review was written, in IST; [todayKey] for one that is not stored.
String reviewDayOf(ReviewDoc doc, String todayKey) {
  final at = doc.createdAt;
  return CaptainsLogCopy.dayMonthYear(at == null ? todayKey : istDateStr(at));
}

/// What is different, and from which review.
String reviewSinceTitle(ReviewSince since) =>
    ProgressReviewCopy.since(CaptainsLogCopy.dayMonthYear(since.day));

/// The first day of the month after `pro_YYYY-MM`.
String reviewNextFrom(String period) {
  final year = int.parse(period.substring(4, 8));
  final month = int.parse(period.substring(9, 11));
  return CaptainsLogCopy.dayMonthYear(dayKeyOf(DateTime.utc(year, month + 1)));
}

String reviewPartName(ReviewPart part) => switch (part) {
      ReviewPart.goal => ProgressReviewCopy.goal,
      ReviewPart.lifts => ProgressReviewCopy.lifts,
      ReviewPart.trainingDays => ProgressReviewCopy.trainingDays,
      ReviewPart.foodLog => ProgressReviewCopy.foodLog,
      ReviewPart.protein => ProgressReviewCopy.protein,
    };

/// What is missing for a part that is not ready: the line its entry has in the
/// Captain's Log, unless that entry has something to say already.
String? reviewPartNeeds(ReviewPart part, CaptainsLog? log) {
  final kind = switch (part) {
    ReviewPart.goal => CaptainsLogKind.weightDirection,
    ReviewPart.lifts => CaptainsLogKind.liftProgress,
    ReviewPart.trainingDays => CaptainsLogKind.trainingDays,
    ReviewPart.foodLog => CaptainsLogKind.loggingDays,
    ReviewPart.protein => CaptainsLogKind.proteinMeal,
  };
  final entry = log?.entries.where((e) => e.kind == kind).firstOrNull;
  if (entry == null) return null;
  if (part == ReviewPart.goal && entry.state != CaptainsLogState.needsMore) {
    return ProgressReviewCopy.goalNeeds;
  }
  if (part == ReviewPart.lifts && entry.state == CaptainsLogState.known) {
    return ProgressReviewCopy.liftsNotMoved;
  }
  // The log speaks of a few meals already; a review needs a real week of them.
  if ((part == ReviewPart.foodLog || part == ReviewPart.protein) &&
      entry.state != CaptainsLogState.needsMore) {
    return ProgressReviewCopy.foodNeeds;
  }
  return captainsLogTextOf(entry).lines.firstOrNull;
}
