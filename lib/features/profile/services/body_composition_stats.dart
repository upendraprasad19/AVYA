// The stats the AI body-composition estimate is prompted with (OI-614, rule 25:
// coach and app use one rule).
//
// The request used to send `DateTime.now().year - dob.year` (one year too old
// until the birthday) and invented 70 kg / 170 cm / male / 25 for a profile
// that lacked them. A stat is now sent only when the profile holds it, and the
// age is the app's one age rule (`ageYearsOn`: birthday-aware, none for an
// unreadable or implausible date of birth). The server prints an absent stat as
// unknown (`supabase/functions/_shared/body_stats_line.ts`).
//
// Fixture shared with the server's test:
// `supabase/functions/_shared/testdata/body_composition_stats_fixture.json`.

import 'package:icanbefitter/core/utils/diet_supplements_rule.dart';

/// The request fields `weight_kg`, `height_cm`, `gender` and `age` for
/// [profile], each present only when the profile holds a usable value: a
/// positive finite number for weight (kg) and height (cm), a non-blank string
/// for gender (trimmed), and [ageYearsOn] for the age on [now]'s date.
/// Pure; never throws on a malformed profile.
Map<String, Object> bodyCompositionStatsOf(
  Map<dynamic, dynamic> profile,
  DateTime now,
) {
  final out = <String, Object>{};
  double? positive(Object? v) {
    if (v is! num) return null;
    final d = v.toDouble();
    return d.isFinite && d > 0 ? d : null;
  }

  final weight = positive(profile['current_weight_kg']);
  if (weight != null) out['weight_kg'] = weight;
  final height = positive(profile['height_cm']);
  if (height != null) out['height_cm'] = height;
  final gender = profile['gender'];
  if (gender is String && gender.trim().isNotEmpty) {
    out['gender'] = gender.trim();
  }
  final age = ageYearsOn(profile['date_of_birth'], now);
  if (age != null) out['age'] = age;
  return out;
}
