// lib/core/utils/age_years.dart
//
// OI-692 (root CLAUDE.md rule 25): the app computes an age ONE way.
//
// [ageYearsOn] was written for the Supplements age gate
// (diet_supplements_rule.dart, which still re-exports it). Before OI-692 the
// coach snapshot (`ai_snapshot_builder.dart` `_calculateAge`: 0 for a missing
// date, no plausibility check), the stat snapshot
// (`stat_snapshot_service.dart` `_ageFromDob`) and six BMR / target sites each
// repeated the year arithmetic with their own parsing, so one date of birth
// could read as three different ages. Every one of them now calls this
// function and keeps only its own rule for "no usable age" (a fallback of 25
// or 30, or skipping the recompute).
//
// test/contracts/age_years_one_rule_test.dart holds the rule: no other file
// under lib/ subtracts a birth year, and the snapshot's `profile.age` is this
// function's answer (absent when it is null). Pure: no Hive, no Riverpod.
//
// The DAY each caller passes is its own (B-pass 297678e87, finding 5): the
// coach snapshot passes the IST calendar day (root CLAUDE.md §4.5; pinned by
// "the day is IST" in the test above), the other callers the device's clock.
// The two differ only on a device not set to IST, within hours of a birthday.
library;

/// An age at or above this is treated as unreadable, not as a very old user.
const int kImplausibleAgeYears = 120;

final RegExp _dobPrefix = RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:$|[T ])');

/// Whole years of age on [now], or null when [dob] is missing, blank, not a
/// string, not a real calendar date, in the future, or older than
/// [kImplausibleAgeYears]. Null is NOT adult (fail safe for a minor). The
/// birthday comparison is by month and day, so a 29 February birthday counts
/// as 1 March in a year without one (the conservative choice for "under
/// 18"). A time part after the date is ignored (the app stores both
/// `YYYY-MM-DD` and `toIso8601String()`); no time zone conversion.
int? ageYearsOn(Object? dob, DateTime now) {
  if (dob is! String) return null;
  final m = _dobPrefix.firstMatch(dob.trim());
  if (m == null) return null;
  final y = int.parse(m.group(1)!);
  final mo = int.parse(m.group(2)!);
  final d = int.parse(m.group(3)!);
  final real = DateTime(y, mo, d);
  if (real.year != y || real.month != mo || real.day != d) return null;
  var age = now.year - y;
  if (now.month < mo || (now.month == mo && now.day < d)) age--;
  if (age < 0 || age >= kImplausibleAgeYears) return null;
  return age;
}
