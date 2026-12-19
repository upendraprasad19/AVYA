// lib/core/utils/diet_supplements_rule.dart
//
// Diet plan Unit 4a (2026-11-15, docs/plans/diet-supplements.md section 2):
// the ONE rule for "Supplements are active for this user", plus the age read
// it needs and the profile-push entry.
//
//   active = flag on  AND  PRO  AND  profile['diet_supplements'] == true
//            AND  an adult (18 or more) with a readable date of birth.
//
// Every reader (the Diet Plan screen, the plan provider, the snapshot
// builder) calls [dietSupplementsActive] or [dietSupplementsEligible]; the
// only raw reads of the key and the date are the inputs provider (it reads
// Hive) and the section's hint choice (unreadable date vs a minor). Pure: no
// Hive, no Riverpod.
//
// The age gate is SELF-ATTESTED: onboarding stores whatever date the user
// picked. The live stepped flow (identity_screen.dart) seeds its picker at
// 25 years ago and the legacy chat flow at 1 Jan 1998, so a minor who
// accepts the shown date reads as an adult (an existing hole in every age
// reader, OI-513; parked on the OI board for the store launch). The age is
// counted on the device's calendar day, not IST's: a one-day edge.
library;

import 'age_years.dart';

// OI-692: the age rule lives in age_years.dart (the app's ONE age
// computation); re-exported so this file's importers keep working.
export 'age_years.dart' show ageYearsOn, kImplausibleAgeYears;

/// The age from which Supplements are offered.
const int kSupplementsMinAgeYears = 18;

/// True when the Supplements section may be SHOWN: the flag is on and the
/// user is an adult with a readable date of birth. No PRO, no toggle.
bool dietSupplementsEligible({
  required Map<dynamic, dynamic>? profile,
  required bool enabled,
  required DateTime now,
}) {
  if (!enabled || profile == null) return false;
  final age = ageYearsOn(profile['date_of_birth'], now);
  return age != null && age >= kSupplementsMinAgeYears;
}

/// True when the user's Supplements are ON and effective: eligible, PRO, and
/// the stored switch is exactly `true`.
bool dietSupplementsActive({
  required Map<dynamic, dynamic>? profile,
  required bool pro,
  required bool enabled,
  required DateTime now,
}) {
  if (!pro) return false;
  if (!dietSupplementsEligible(profile: profile, enabled: enabled, now: now)) {
    return false;
  }
  return profile!['diet_supplements'] == true;
}

/// The `diet_supplements` entry of the profile push (`_syncUserProfile`). A
/// stored bool is pushed, `false` too (a restore merge ignores a cloud NULL,
/// so dropping the `false` would let a stale cloud `true` switch the feature
/// back on). Absent (never set), a non-bool, or the flag off: no entry, so a
/// user who never touched the switch pushes exactly what they pushed before.
Map<String, bool> dietSupplementsPushEntry(
  Map<dynamic, dynamic> profile, {
  required bool enabled,
}) {
  if (!enabled) return const {};
  final raw = profile['diet_supplements'];
  return raw is bool ? {'diet_supplements': raw} : const {};
}
