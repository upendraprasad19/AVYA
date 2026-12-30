/// Body fat from tape measurements, and the label that says where the stored
/// body fat figure came from (body fat step B,
/// `docs/plans/body-fat-tape.md`). Pure.
library;

import 'dart:math' as math;

import 'ist_date.dart';

/// The US Navy circumference estimate, all lengths in centimetres, rounded to a
/// whole percent (the method's own error is several points).
///
/// Null when [gender] is not `male` or `female`, a needed value is missing or
/// not finite, a logarithm would take a non-positive number, or the result is
/// outside 3 to 60 %. A man's estimate does not use [hipsCm].
double? tapeBodyFatPercent({
  required Object? gender,
  required double? heightCm,
  required double? waistCm,
  required double? neckCm,
  double? hipsCm,
}) {
  final female = gender == 'female';
  if (!female && gender != 'male') return null;
  if (heightCm == null || waistCm == null || neckCm == null) return null;
  if (female && hipsCm == null) return null;
  final girth = female ? waistCm + hipsCm! - neckCm : waistCm - neckCm;
  // Written so that NaN fails too.
  if (!(girth > 0 && heightCm > 0)) return null;
  double log10(double v) => math.log(v) / math.ln10;
  final density = female
      ? 1.29579 - 0.35004 * log10(girth) + 0.22100 * log10(heightCm)
      : 1.0324 - 0.19077 * log10(girth) + 0.15456 * log10(heightCm);
  final percent = 495 / density - 450;
  if (!(percent >= 3 && percent <= 60)) return null;
  return percent.roundToDouble();
}

/// Where a stored body fat figure came from.
enum BodyFatSourceKind { photo, tape, typed }

/// The profile key (and `user_profile` column) holding the label.
const String kBodyFatSourceKey = 'body_fat_source';

/// `kind|percent|yyyy-mm-dd`, written in the same write as the figure.
String bodyFatSourceLabel(BodyFatSourceKind kind, num percent, DateTime now) =>
    '${kind.name}|${percent.toDouble().toStringAsFixed(1)}|${istDateStr(now)}';

/// The source of [profile]'s current body fat, or null when it is unknown.
///
/// The label is believed only while it describes the figure that is stored: any
/// writer that changes the number alone (an older app, a restore) makes it
/// unknown rather than wrong. A photo or tape label must also agree with the
/// day of `body_fat_assessed_at`.
({BodyFatSourceKind kind, String date})? bodyFatSourceOf(
    Map<dynamic, dynamic> profile) {
  final label = profile[kBodyFatSourceKey];
  final percent = profile['body_fat_percent'];
  if (label is! String || percent is! num) return null;
  final parts = label.split('|');
  if (parts.length != 3) return null;
  final kind = BodyFatSourceKind.values.asNameMap()[parts[0]];
  if (kind == null || DateTime.tryParse(parts[2]) == null) return null;
  if (parts[1] != percent.toDouble().toStringAsFixed(1)) return null;
  if (kind != BodyFatSourceKind.typed) {
    final assessed =
        DateTime.tryParse('${profile['body_fat_assessed_at'] ?? ''}');
    if (assessed == null || istDateStr(assessed) != parts[2]) return null;
  }
  return (kind: kind, date: parts[2]);
}
