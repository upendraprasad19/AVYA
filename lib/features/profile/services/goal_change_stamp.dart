// Captain's Log (athlete state), AS1b2 (OI-306, device half; diagnose
// `6d2f9b`): the ONE rule for "the day the goal last changed". Pure: values
// in, values out. Plan docs/plans/athlete-state-as1b2.md; registry
// docs/architecture/athlete-state.md.
//
// The stamp lives on the profile as `goal_changed_at`, an absolute UTC instant
// (`docs/naming_conventions.md`: an `_at` field is one). Its ONE writer is
// `ProfileWriteService`, which applies [withGoalChangeStamp] under its lock to
// every profile write; no caller stamps. Its reader is [goalChangeDayKey].
//
// OFF until the flip: the service, the coach tool and the coach snapshot use
// this file only while `GoalChangeStampFlag.enabled`
// (`goal_change_stamp_flag.dart`).

import 'package:icanbefitter/core/constants/fitness_goals.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart'
    show utcInstantStamp;
import 'package:icanbefitter/core/utils/ist_date.dart';

/// The profile key of the stamp.
const String kGoalChangedAtKey = 'goal_changed_at';

/// The `configBox` key of the flag (read in `goal_change_stamp_flag.dart`).
const String kGoalChangeStampFlag = 'enable_goal_change_stamp';

/// The goal [profile] holds, as one of the three selectable tokens, or null.
///
/// A legacy token reads as the goal it was renamed to (`strength` is Build,
/// `recompose` is Cut: `FitnessGoals.legacyTargets`). Anything that is not a
/// known token (missing, empty, not a string, junk from the cloud) is NO goal:
/// Edit Profile opens such a profile on Maintain and writes it on every Save,
/// and that must not read as the user changing a goal. Never throws.
String? storedGoalOf(Map<dynamic, dynamic>? profile) {
  final raw = profile?['primary_goal'];
  if (raw is! String || !FitnessGoals.isKnown(raw)) return null;
  return FitnessGoals.legacyTargets[raw] ?? raw;
}

/// Whether writing [next] over [stored] changes the user's goal, so that the
/// weight trend must restart.
///
/// Both must hold a goal ([storedGoalOf]) and the two must differ. A FIRST
/// goal is not a change (there is no earlier goal whose weigh-ins could be
/// misread), and neither is the app renaming a retired goal. This is NOT
/// `GoalChange.goalChanged` (`goal_change_patch.dart`), which answers "does
/// this write change the stored goal, so the targets must be recomputed" and
/// is true for both of those.
bool isGoalChange(Map<dynamic, dynamic>? stored, Map<dynamic, dynamic> next) {
  final from = storedGoalOf(stored);
  final to = storedGoalOf(next);
  return from != null && to != null && from != to;
}

/// The map to write in place of [next]: a copy with [kGoalChangedAtKey]
/// decided here and nowhere else.
///
/// 1. A goal change ([isGoalChange]) stamps [now] as a UTC instant; a value
///    the caller sent is replaced.
/// 2. Otherwise a stamp the STORED profile holds (a non-empty string) is kept:
///    the stored profile is read under the writer's lock, so a caller's map
///    built from an older read, or a fresh literal, cannot erase it or roll it
///    back.
/// 3. Otherwise the caller's own value is kept when it is a non-empty string;
///    anything else under the key is removed.
///
/// So the key is always a non-empty string or absent in what is written.
/// Neither input is modified. Never throws.
Map<String, dynamic> withGoalChangeStamp(
  Map<dynamic, dynamic>? stored,
  Map<String, dynamic> next,
  DateTime now,
) {
  final out = Map<String, dynamic>.from(next);
  if (isGoalChange(stored, next)) {
    out[kGoalChangedAtKey] = utcInstantStamp(now);
    return out;
  }
  final kept = _stampOf(stored) ?? _stampOf(next);
  if (kept == null) {
    out.remove(kGoalChangedAtKey);
  } else {
    out[kGoalChangedAtKey] = kept;
  }
  return out;
}

String? _stampOf(Map<dynamic, dynamic>? profile) {
  final raw = profile?[kGoalChangedAtKey];
  return raw is String && raw.isNotEmpty ? raw : null;
}

/// The IST day (`YYYY-MM-DD`) on which the goal last changed, or null.
///
/// Null for a missing, non-string or unreadable stamp, and for a bare date
/// (ten characters or fewer): `2026-12-19` would be read as LOCAL midnight and
/// could land on the day before in IST; no writer produces one, so it is
/// refused rather than guessed. A stamp with no zone (written by the coach's
/// goal switch before this rule, only on the phone that reads it) is read as
/// that phone's local time, which is what it was written as. A day after today
/// is returned as it is; the caller decides (`weightTrend` treats it as "no
/// window").
///
/// Total: an instant outside the years 1 to 9998 (UTC) is unreadable too. A day
/// key is `YYYY-MM-DD`, and the IST shift of a later instant gives a five-digit
/// year or, at the end of what a `DateTime` can hold, throws. No writer
/// produces such a stamp; a corrupted one must not throw into the coach
/// snapshot (B-pass of AS1b2, finding 6).
String? goalChangeDayKey(Map<dynamic, dynamic>? profile) {
  final raw = _stampOf(profile);
  if (raw == null || raw.length <= 10) return null;
  final at = DateTime.tryParse(raw);
  if (at == null) return null;
  final year = at.toUtc().year;
  if (year < 1 || year > 9998) return null;
  return istDateStr(at);
}
