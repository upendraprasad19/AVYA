// One LOG per exercise (flag `enable_log_exercise_button`): the pure decision
// logic behind the LOG button, kept out of the private `part of` widgets so it
// is unit-testable. Plan: docs/plans/active-workout-log-exercise.md §5.
import 'package:icanbefitter/core/copy/set_log_copy.dart';
import 'package:icanbefitter/core/copy/wardroom_copy.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';

import 'package:icanbefitter/shared/repositories/plan_engine/next_load.dart';
import '../providers/train_provider.dart';

/// The input field a set's validation failed on.
enum SetField { weight, reps, duration, distance }

/// `empty`: nothing usable typed (label "Add …"). `outOfRange`: a value is
/// present but rejected, e.g. reps above 60 or more than 360 minutes
/// (label "Fix …").
enum SetFailureKind { empty, outOfRange }

class SetValidation {
  const SetValidation.ok()
      : field = null,
        kind = null,
        message = null;
  const SetValidation.failure(SetField this.field, SetFailureKind this.kind,
      String this.message);

  final SetField? field;
  final SetFailureKind? kind;
  final String? message;

  bool get isOk => field == null;
}

/// OI-389 (D2): cardio minutes as typed ("12.5", "12.", ".5") → whole
/// seconds, `(min × 60).round()`. Null when the text does not parse ("."
/// or "1.2.3"). The ONE parser: the validator, the workout card's capture
/// and the edit sheet all use it, so `SetInputValues.durationSeconds` holds
/// true seconds for every type.
int? cardioMinutesToSeconds(String text) {
  final minutes = double.tryParse(text.trim());
  if (minutes == null || minutes.isNaN || minutes.isInfinite) return null;
  return (minutes * 60).round();
}

/// The box text for [secs] of cardio: decimal minutes with at most 2
/// decimals, trailing zeros trimmed (750 → "12.5", 735 → "12.25",
/// 30 → "0.5", 1800 → "30"). Two decimals round-trip exactly through
/// [cardioMinutesToSeconds].
String secondsToMinutesInput(int secs) {
  var t = (secs / 60).toStringAsFixed(2);
  if (t.contains('.')) {
    t = t.replaceFirst(RegExp(r'0+$'), '');
    if (t.endsWith('.')) t = t.substring(0, t.length - 1);
  }
  return t;
}

/// The set a captured row of boxes stands for (OI-389 U5), for the one
/// logging type the slot shows: [fieldsClearedFor]'s table, a km <= 0 stored
/// as absent. [v]'s duration is already seconds (converted at capture).
ExerciseSet exerciseSetFromInput(
  SetInputValues v,
  String loggingType,
  int loggedAtMs,
) {
  final dur = v.durationSeconds;
  final km = ExerciseSet.canonicalKm(v.distanceKm);
  final cleared = fieldsClearedFor(
    loggingType,
    hasDuration: (dur ?? 0) > 0,
    hasKm: km != null,
  );
  return ExerciseSet(
    weightKg: cleared.weight ? 0 : (v.weight ?? 0),
    reps: cleared.reps ? 0 : (v.reps ?? 0),
    durationSec: cleared.duration ? null : dur,
    distanceKm: cleared.distance ? null : km,
    loggedAtMs: loggedAtMs,
  );
}

/// Same bounds as `exercise_card.dart` `_repsMin`/`_repsMax`. The 1..60 rule is
/// the APP's own (diagnose 2026-05-12-rep-validation-e6a2d4); the cloud
/// accepts up to 10000 since migrations 084/085 (number-field 3c-2a, b8e4d2).
const int kLogRepsMin = 1;
const int kLogRepsMax = 60;

// The four "Enter ..." messages are VERBATIM copies of `_validateSetInputs` /
// `_validateRepsBound` in exercise_card.dart (pinned by a parity test). The
// reps message is ONE constant both paths use (number-field 3c-2a, b8e4d2:
// it used to say the cloud rejects values above 60, which is false).
const String kEnterWeightMessage = 'Enter weight before marking complete';
const String kEnterRepsMessage = 'Enter reps before marking complete';
const String kRepsTooHighMessage = 'Reps must be ≤ $kLogRepsMax per set. Typo?';

/// OI-604 (rule 25, coach and app use one rule): the bounds of ONE logged
/// set, the same for every door into a log (Train, the edit sheet, the coach).
/// The server port is `supabase/functions/_shared/log_set_bounds.ts`; both
/// read `_shared/testdata/log_set_bounds_fixture.json`.
const double kLogWeightMaxKg = 500;
const int kLogSetsMax = 20;
const int kLogSetsMin = 1;
const String kWeightTooHighMessage = 'Weight must be ≤ 500 kg per set. Typo?';
const String kWeightNegativeMessage = 'Weight cannot be negative.';
const String kRepsTooLowMessage = 'Reps must be at least $kLogRepsMin per set.';
const String kSetsTooManyMessage = 'A log holds at most $kLogSetsMax sets.';
const String kSetsTooFewMessage = 'A log needs at least $kLogSetsMin set.';
const String kDurationNegativeMessage = 'Duration cannot be negative.';
const String kDistanceNegativeMessage = 'Distance cannot be negative.';

/// Types whose `weight_kg` the writer keeps: only they carry a weight bound.
const Set<String> _weightBoundTypes = {'weight_reps', 'weighted_bodyweight'};

/// A weight above the app's bound ([kLogWeightMaxKg]) on a weight-carrying
/// type, or on an unknown one (null: the coach doors have no type).
bool weightAboveCeiling(num kg, String? loggingType) =>
    (loggingType == null || _weightBoundTypes.contains(loggingType)) &&
    kg > kLogWeightMaxKg;

/// Whether one more set row may be added to an exercise that has [numSets]
/// (OI-604): `addSet` and both plus buttons ask this, never a number.
bool canAddSet(int numSets) => numSets < kLogSetsMax;

/// The one bounds rule of a logged set: the message of the first bound
/// broken, or null. A null argument is not checked. Weight (negative, or above
/// 500 kg) is checked for the weight-carrying types and a null type; reps
/// (outside 1..60) for the rep-counting types and a null type; sets (outside
/// 1..20) whenever a count is given. Any other type string gets no weight or
/// reps check (the writer clears those fields for it). A duration (seconds,
/// negative or above [kMaxSetDurationSec]) and a distance (km, negative or
/// above [kMaxSetDistanceKm]) are checked whenever given, for every type
/// (OI-693: the coach doors hand them over; the writer bounds the raw values
/// the same way). Order: weight, reps, duration, distance, sets.
String? logSetBoundsError({
  double? weightKg,
  int? reps,
  int? durationSec,
  double? distanceKm,
  int? sets,
  String? loggingType,
}) {
  final weightApplies =
      loggingType == null || _weightBoundTypes.contains(loggingType);
  final repsApplies =
      loggingType == null || _repsCeilingTypes.contains(loggingType);
  if (weightKg != null && weightApplies) {
    if (weightKg < 0) return kWeightNegativeMessage;
    if (weightAboveCeiling(weightKg, loggingType)) return kWeightTooHighMessage;
  }
  if (reps != null && repsApplies) {
    if (reps < kLogRepsMin) return kRepsTooLowMessage;
    if (reps > kLogRepsMax) return kRepsTooHighMessage;
  }
  if (durationSec != null) {
    if (durationSec < 0) return kDurationNegativeMessage;
    if (durationSec > kMaxSetDurationSec) return kSetSecondsMaxMessage;
  }
  if (distanceKm != null) {
    if (distanceKm < 0) return kDistanceNegativeMessage;
    if (distanceKm > kMaxSetDistanceKm) return kSetKmMaxMessage;
  }
  if (sets != null) {
    // B-pass dd7ec5413 finding 1: 0 sets passed every door, then the writer
    // refused it in its own words.
    if (sets < kLogSetsMin) return kSetsTooFewMessage;
    if (sets > kLogSetsMax) return kSetsTooManyMessage;
  }
  return null;
}

/// A timed set's SECONDS text above a set's bound (6 hours). The live and the
/// flag-OFF validators both call these three, never a copy (3c-2a).
bool timedSecondsTooLong(String text) =>
    logSetBoundsError(durationSec: int.tryParse(text.trim()) ?? 0) ==
    kSetSecondsMaxMessage;

/// A cardio set's decimal MINUTES text above a set's bound (360 min).
bool cardioMinutesTooLong(String text) =>
    logSetBoundsError(durationSec: cardioMinutesToSeconds(text) ?? 0) ==
    kSetSecondsMaxMessage;

/// A per-set reps text above the app's bound ([kLogRepsMax]) on a rep-counting
/// type ([_repsCeilingTypes]): the upper half of the live path's 1..60 rule,
/// shared with the edit-workout-log sheet (number-field 3c-2c, 5c9e1a). A
/// blank or 0 is not above it (the edit sheet accepts them; the live path
/// keeps its own "empty" failure).
bool repsAboveCeiling(String text, String loggingType) =>
    _repsCeilingTypes.contains(loggingType) &&
    (int.tryParse(text.trim()) ?? 0) > kLogRepsMax;

/// The text of a distance box of [type] above a set's bound (300 km, OI-382).
bool distanceTooFar(String? type, String text) =>
    logSetBoundsError(distanceKm: distanceBoxKm(type, text) ?? 0) ==
    kSetKmMaxMessage;

/// Whether the distance of a set of [type] is asked in whole METRES (OI-760):
/// a carry, a sled or a walk of type `distance` is planned in metres; a
/// `cardio` set keeps its km. The three functions below follow this one answer,
/// and the forms' labels and digits have the same case ('distance'), in Train's card, the edit sheet and
/// the coach's Log workout sheet. Stored is always km.
bool asksMetres(String? type) => type == 'distance';

/// The km a distance box of [type] holds; null when [text] is no number.
double? distanceBoxKm(String? type, String text) {
  final v = double.tryParse(text.trim());
  return v == null || !asksMetres(type) ? v : v / 1000;
}

/// The whole metres shown for a stored [km]. Never 0 for a distance above 0.
String metresBoxText(double km) {
  final m = km * 1000;
  if (!m.isFinite || m <= 0) return '';
  return '${m < 1 ? 1 : m.round()}';
}

/// The sentence for a distance above a set's bound, in the unit of its box.
String distanceMaxMessage(String? type) =>
    asksMetres(type) ? kSetMetresMaxMessage : kSetKmMaxMessage;

/// What the coach planned for one set, as a template's row stores it (OI-759):
/// a time stands in `reps` as a bare number, the only field every reader and
/// the cloud's copy have: seconds of a hold, minutes of a cardio set (rounded
/// up). [type] null (nobody knows the exercise) with [seconds] is a hold.
/// Seconds on any other type say nothing about its set: [reps] stands. The
/// confirm card asks the same, so it shows what will be stored.
({String? type, String reps}) plannedTypeAndReps({
  required String? type,
  required String reps,
  required int? seconds,
}) {
  final s = seconds ?? 0;
  final t = type ?? (s > 0 ? 'timed' : null);
  if (s > 0 && t == 'timed') return (type: t, reps: '$s');
  if (s > 0 && t == 'cardio') return (type: t, reps: '${(s / 60).ceil()}');
  return (type: t, reps: reps);
}

/// "2 km", "1.5-3 km", "2 to 3 km" in a plan's text; not a speed ("5 km/h",
/// "5 km per hour"). A number written in another way ("1,5", "1000") is left
/// as it stands.
final RegExp _plannedKm = RegExp(
    r'(^|[^\d.,])(\d{1,3}(?:\.\d+)?)(?:\s*([-\u2013]|\bto\b)\s*(\d{1,3}(?:\.\d+)?))?\s*km\b(?!\s*(?:/|per\b)\s*(?:h|min))',
    caseSensitive: false);

/// Planned [reps] with the unit a time has: "45 sec" for a hold, "10 min" for
/// a cardio set. The library's words ("30-60 sec", "20-40 min") have theirs
/// already. A distance planned in km ("2 km") is said in metres, the unit its
/// box asks for (OI-760): somebody who reads 2 would type 2; a bare number of
/// a distance is metres. Every other text is given back as it is.
String plannedRepsText(String? type, String reps) {
  if (asksMetres(type) && _plannedKm.hasMatch(reps)) {
    return reps.replaceAllMapped(_plannedKm, (m) {
      String metres(String n) => '${(double.parse(n) * 1000).round()}';
      final to = m[4];
      final between = m[3]?.toLowerCase() == 'to' ? ' to ' : '-';
      return '${m[1]}${metres(m[2]!)}${to == null ? '' : '$between${metres(to)}'} m';
    });
  }
  final unit = switch (type) {
    'timed' => 'sec',
    'cardio' => 'min',
    'distance' => 'm',
    _ => null
  };
  if (unit == null || reps.trim().isEmpty || RegExp('[A-Za-z]').hasMatch(reps)) {
    return reps;
  }
  return '$reps $unit';
}

/// OI-693: a time or rep type must carry its own field, as Train's form
/// demands. [type] is what [name] is logged by
/// (`WorkoutWriteService.knownLoggingTypeOf`: the library's type, else the own
/// exercise's); null (a name nobody knows), `cardio` and `distance` ask nothing: the writer keeps weight and
/// reps for a Farmers Carry or Sled Push sent the old way. `timed` without a
/// duration above 0 would be stored as an EMPTY set (the writer clears its
/// reps and weight), and a rep type without reps as a set of 0 reps, which
/// Train never writes. Used by the coach's three doors (the dispatcher, the
/// Log workout sheet, the tag draft); nothing is written on a refusal.
String? logSetTypeFieldError({
  required String name,
  required String? type,
  int? reps,
  int? durationSec,
}) {
  if (type == null || type == 'cardio' || type == 'distance') return null;
  if (type == 'timed') {
    return (durationSec ?? 0) > 0
        ? null
        : '$name is logged by time. Give a duration.';
  }
  return (reps ?? 0) > 0 ? null : '$name is logged by reps. Give the reps.';
}
const String kEnterDurationMessage = 'Enter duration before marking complete';
const String kEnterDistanceMessage = 'Enter distance before marking complete';

/// Structured twin of `_ExerciseCardState._validateSetInputs`: same field
/// order, same messages, plus WHICH field failed and HOW, so the LOG button
/// can label itself and focus that field.
///
/// The `kind` is new: a value that is present but unusable (an unparseable
/// duration, or one past a set's bound) is `outOfRange`, where the OFF
/// validator reports it as missing.
///
/// OI-389 (D2): cardio minutes take decimals ("12.5" = 750 s) through
/// [cardioMinutesToSeconds]; timed seconds stay whole. Bounds (OI-382): a set
/// holds at most 21600 s (360 min) and 300 km.
SetValidation validateSetInputs({
  required String loggingType,
  String weightText = '',
  String repsText = '',
  String durationText = '',
  String distanceText = '',
}) {
  SetValidation reps() {
    final r = int.tryParse(repsText.trim()) ?? 0;
    if (r < kLogRepsMin) {
      return const SetValidation.failure(
          SetField.reps, SetFailureKind.empty, kEnterRepsMessage);
    }
    if (repsAboveCeiling(repsText, loggingType)) {
      return const SetValidation.failure(
          SetField.reps, SetFailureKind.outOfRange, kRepsTooHighMessage);
    }
    return const SetValidation.ok();
  }

  SetValidation duration() {
    final t = durationText.trim();
    if (loggingType == 'cardio') {
      if (t.isEmpty) {
        return const SetValidation.failure(
            SetField.duration, SetFailureKind.empty, kEnterDurationMessage);
      }
      final minutes = double.tryParse(t);
      final secs = cardioMinutesToSeconds(t);
      if (minutes == null || secs == null) {
        return const SetValidation.failure(
            SetField.duration, SetFailureKind.outOfRange, kEnterDurationMessage);
      }
      if (minutes <= 0) {
        return const SetValidation.failure(
            SetField.duration, SetFailureKind.empty, kEnterDurationMessage);
      }
      if (secs < 1) {
        return const SetValidation.failure(SetField.duration,
            SetFailureKind.outOfRange, kSetMinimumSecondMessage);
      }
      if (cardioMinutesTooLong(t)) {
        return const SetValidation.failure(
            SetField.duration, SetFailureKind.outOfRange, kSetMinutesMaxMessage);
      }
      return const SetValidation.ok();
    }
    final d = int.tryParse(t);
    if (d == null && t.isNotEmpty) {
      return const SetValidation.failure(
          SetField.duration, SetFailureKind.outOfRange, kEnterDurationMessage);
    }
    if ((d ?? 0) <= 0) {
      return const SetValidation.failure(
          SetField.duration, SetFailureKind.empty, kEnterDurationMessage);
    }
    if (timedSecondsTooLong(t)) {
      return const SetValidation.failure(
          SetField.duration, SetFailureKind.outOfRange, kSetSecondsMaxMessage);
    }
    return const SetValidation.ok();
  }

  /// OI-382: a distance above 300 km is refused wherever its box exists.
  SetValidation? kmFailure() {
    return distanceTooFar(loggingType, distanceText)
        ? SetValidation.failure(SetField.distance, SetFailureKind.outOfRange,
            distanceMaxMessage(loggingType))
        : null;
  }

  switch (loggingType) {
    case 'weight_reps':
      final weight = double.tryParse(weightText.trim()) ?? 0;
      if (weight <= 0) {
        return const SetValidation.failure(
            SetField.weight, SetFailureKind.empty, kEnterWeightMessage);
      }
      final weightError =
          logSetBoundsError(weightKg: weight, loggingType: loggingType);
      if (weightError != null) {
        return SetValidation.failure(
            SetField.weight, SetFailureKind.outOfRange, weightError);
      }
      return reps();
    case 'bodyweight_reps':
      return reps();
    case 'weighted_bodyweight':
      // The added load is optional (blank = 0); only its ceiling is checked.
      final addedError = logSetBoundsError(
          weightKg: double.tryParse(weightText.trim()) ?? 0,
          loggingType: loggingType);
      if (addedError != null) {
        return SetValidation.failure(
            SetField.weight, SetFailureKind.outOfRange, addedError);
      }
      return reps();
    case 'timed':
      return duration();
    case 'cardio':
      final d = duration();
      if (!d.isOk) return d;
      return kmFailure() ?? const SetValidation.ok();
    case 'distance':
      final distance = double.tryParse(distanceText.trim()) ?? 0;
      if (distance <= 0) {
        return const SetValidation.failure(
            SetField.distance, SetFailureKind.empty, kEnterDistanceMessage);
      }
      return kmFailure() ?? const SetValidation.ok();
    default:
      return const SetValidation.ok();
  }
}

/// The blocked LOG button's label: the single field-to-label table.
String blockedLogLabel(SetValidation v) {
  final fix = v.kind == SetFailureKind.outOfRange;
  switch (v.field) {
    case SetField.weight:
      return fix
          ? WardroomCopy.activeBlockedFixWeight
          : WardroomCopy.activeBlockedAddWeight;
    case SetField.reps:
      return fix
          ? WardroomCopy.activeBlockedFixReps
          : WardroomCopy.activeBlockedAddReps;
    case SetField.duration:
      return fix
          ? WardroomCopy.activeBlockedFixTime
          : WardroomCopy.activeBlockedAddTime;
    case SetField.distance:
      return fix
          ? WardroomCopy.activeBlockedFixDistance
          : WardroomCopy.activeBlockedAddDistance;
    case null:
      return '';
  }
}

/// Every UNCHECKED set of the exercise, warm-ups included: LOG checks them
/// all, otherwise `isExerciseDone` (which requires every set) never flips.
Set<int> setsToLog({
  required int exerciseIndex,
  required int numSets,
  required Map<String, bool> checkedSets,
}) {
  return {
    for (var i = 0; i < numSets; i++)
      if (!checkedSets.containsKey('$exerciseIndex-$i')) i,
  };
}

/// The `{n}` on the LOG button: unchecked WORKING sets (warm-ups excluded, as
/// in `completedSets`).
int workingSetsToLog({
  required int exerciseIndex,
  required int numSets,
  required Map<String, bool> checkedSets,
  required Map<String, bool> warmUpSets,
}) {
  var n = 0;
  for (var i = 0; i < numSets; i++) {
    final key = '$exerciseIndex-$i';
    if (!checkedSets.containsKey(key) && !warmUpSets.containsKey(key)) n++;
  }
  return n;
}

/// `LOG {n} SETS ✓`, `LOG 1 SET ✓`, or `LOG ✓` when only warm-ups remain.
String logButtonLabel(int workingSets) {
  if (workingSets <= 0) return WardroomCopy.activeLogCta;
  if (workingSets == 1) return WardroomCopy.activeLogOneSetCta;
  return WardroomCopy.activeLogSetsCtaTemplate
      .replaceAll('{n}', '$workingSets');
}

/// Projected volume of the sets about to be logged: `sum(weight × reps)`, the
/// `liveVolumeKg` formula. 0 for a logging type that carries no load.
double loggedVolumeKg({
  required String loggingType,
  required List<String> weightTexts,
  required List<String> repsTexts,
}) {
  if (loggingType != 'weight_reps' && loggingType != 'weighted_bodyweight') {
    return 0;
  }
  var vol = 0.0;
  for (var i = 0; i < weightTexts.length && i < repsTexts.length; i++) {
    final w = double.tryParse(weightTexts[i].trim()) ?? 0;
    final r = int.tryParse(repsTexts[i].trim()) ?? 0;
    if (w > 0 && r > 0) vol += w * r;
  }
  return vol;
}

/// `{kg} KG LIFTED`, or null (subline hidden) when there is no volume.
String? liftedSubline(double volumeKg) {
  if (volumeKg <= 0) return null;
  return WardroomCopy.activeLiftedSublineTemplate
      .replaceAll('{kg}', formatKg(volumeKg));
}

/// `{kg} KG · PREFILLED`: the subline while the mirror source's weight is still
/// app-filled (docs/plans/log-exercise-flip.md §2). Null without volume.
String? prefilledSubline(double volumeKg) {
  if (volumeKg <= 0) return null;
  return WardroomCopy.activePrefilledSublineTemplate
      .replaceAll('{kg}', formatKg(volumeKg));
}

// ── Reps prefill ceiling (diagnose 7c3e91) ─────────────────────────────────

/// Logging types whose reps are a count the plan prescribes (so a ceiling is
/// meaningful). Timed / cardio / distance rows carry other units in `reps`.
const Set<String> _repsCeilingTypes = {
  'weight_reps',
  'bodyweight_reps',
  'weighted_bodyweight',
};

/// The top of a plan reps string (`"8-12"` -> 12, `"8"` -> 8); null when it is
/// not a number (`"AMRAP"`, `""`).
int? planTopReps(String planReps) =>
    int.tryParse(planReps.split('-').last.trim());

/// The reps a plan's reps text prefills (number-field 3c-0; was the Train
/// card's private `_parseRepsMidpoint`): a range is its midpoint (`"8-12"` ->
/// 10; an unreadable end takes 8 / 12 as before, so `"6-AMRAP"` -> 9), a plain
/// number is itself (`"10"` -> 10), and text that is no number and no range
/// (`"AMRAP"`, `"30s"`) is null: the Train card falls back to 8 as it always
/// did, the coach's Log workout sheet leaves the box blank (a plank is never
/// pre-logged as 8 reps).
int? planRepsPrefill(String repsStr) {
  if (repsStr.contains('-')) {
    final parts = repsStr.split('-');
    final low = int.tryParse(parts[0].trim()) ?? 8;
    final high = int.tryParse(parts[1].trim()) ?? 12;
    return ((low + high) / 2).round();
  }
  return int.tryParse(repsStr);
}

/// The Train card's reps for a plan row: [planRepsPrefill], else 8 (AMRAP,
/// timed or empty reps). The card's three readers call this, so the 8 is
/// pinned in one place (PR 523 B-pass P2).
int trainPlanReps(String repsStr) => planRepsPrefill(repsStr) ?? 8;

/// The reps a set row is prefilled with: last session's FIRST-set reps, unless
/// that is above twice the plan's top reps, which one stray log (a typo or a
/// test entry) would otherwise carry into every later session; then the plan's
/// own value ([fallback], the midpoint the card already uses). The LAST line
/// on the card still shows the real history. No ceiling for a row whose plan
/// reps are not a number or whose type does not count reps.
int prefillReps({
  required int? lastReps,
  required String planReps,
  required String loggingType,
  required int fallback,
}) {
  if (lastReps == null || lastReps <= 0) return fallback;
  if (!_repsCeilingTypes.contains(loggingType)) return lastReps;
  final top = planTopReps(planReps);
  if (top == null || top <= 0) return lastReps;
  return lastReps > 2 * top ? fallback : lastReps;
}

/// AS5a-1b: the reps on the TRY line (`TRY: 52.5KG × 10`). Hold: one more than the last top
/// set, the way to the next weight (never past the range's top, where the rule
/// progresses instead, but for an assisted machine at its last help step: more
/// reps are the only way on there). A new weight (progress, back-off) and a
/// set stored without reps: the reps the card prescribes ([planRepsPrefill]), or
/// its text when that is no number.
String tryRepsOf(NextTry next, String planReps) {
  if (next.step == NextLoadStep.hold && next.topReps > 0) {
    return '${next.topReps + 1}';
  }
  return planRepsPrefill(planReps)?.toString() ?? planReps;
}

// ── Faded prefill (flip batch, docs/plans/log-exercise-flip.md §2) ─────────

/// The `ActiveWorkoutData.suggestedInputs` key of one field. The provider
/// stores plain strings (`SetField.name`): this file imports the provider.
String suggestedKey(int exerciseIndex, int setIndex, SetField field) =>
    '$exerciseIndex-$setIndex-${field.name}';

/// A field renders faded (app-filled, not yet touched) only in LOG mode, never
/// in review mode, never on a logged set.
bool isFaded({
  required bool logMode,
  required ActiveWorkoutData data,
  required int exerciseIndex,
  required int setIndex,
  required SetField field,
}) {
  if (!logMode || data.isSaved) return false;
  if (data.isSetChecked(exerciseIndex, setIndex)) return false;
  return data.suggestedInputs
      .contains(suggestedKey(exerciseIndex, setIndex, field));
}

/// A volume rounded to one decimal, with a whole number shown without `.0`
/// (`1200`, `142.5`). Shared by the LOG subline and the UNDO toast.
String formatKg(double volumeKg) {
  final rounded = double.parse(volumeKg.toStringAsFixed(1));
  return rounded == rounded.roundToDouble()
      ? rounded.toInt().toString()
      : rounded.toString();
}

/// The four input texts of one set.
class SetTexts {
  const SetTexts({
    this.weight = '',
    this.reps = '',
    this.duration = '',
    this.distance = '',
  });
  final String weight;
  final String reps;
  final String duration;
  final String distance;
}

/// Prefill for a set added with `+`: copied FIELD-FOR-FIELD from the last
/// non-warm-up set (never one field from another — bug e8f95e), else from the
/// last set, else blank.
SetTexts seedForAddedSet(List<SetTexts> existing, List<bool> isWarmUp) {
  final i = seedIndexForAddedSet(isWarmUp, existing.length);
  if (i != null) return existing[i];
  return existing.isEmpty ? const SetTexts() : existing.last;
}

/// The set a `+` copies: the last non-warm-up of the first [count] sets, or
/// null when there is none (then [seedForAddedSet] falls back to the last set).
int? seedIndexForAddedSet(List<bool> isWarmUp, int count) {
  for (var i = count - 1; i >= 0; i--) {
    final warm = i < isWarmUp.length && isWarmUp[i];
    if (!warm) return i;
  }
  return null;
}

// ── Mirror (batch 2, docs/plans/log-exercise-batch2.md §5.2) ─────────────
// Set 1's typed value copies into blank, untouched fields of the same
// exercise. Card-local: these helpers decide, the card writes controller text.

/// The fields that mirror for a logging type: what `SetInputRow` renders,
/// minus reps (always prefilled).
Set<SetField> mirrorFieldsFor(String loggingType) {
  switch (loggingType) {
    case 'bodyweight_reps':
      return const {};
    case 'timed':
      return const {SetField.duration};
    case 'cardio':
      return const {SetField.duration, SetField.distance};
    case 'distance':
      return const {SetField.distance, SetField.weight};
    default: // weight_reps, weighted_bodyweight
      return const {SetField.weight};
  }
}

/// The set that mirrors: the first non-warm-up set, or null when every set is
/// a warm-up.
int? mirrorSourceIndex(List<bool> isWarmUp) {
  for (var i = 0; i < isWarmUp.length; i++) {
    if (!isWarmUp[i]) return i;
  }
  return null;
}

/// The sets one field of the source copies into: after the source, not a
/// warm-up, not logged, and still a FOLLOWER (blank, or holding exactly the
/// value the mirror last wrote there). A field the user changed is never
/// written again.
List<int> mirrorTargets({
  required int source,
  required List<String> texts,
  required Map<int, String> lastMirrored,
  required List<bool> isWarmUp,
  required List<bool> isLogged,
}) {
  return [
    for (var t = source + 1; t < texts.length; t++)
      if (!(t < isWarmUp.length && isWarmUp[t]) &&
          !(t < isLogged.length && isLogged[t]) &&
          (texts[t].trim().isEmpty || texts[t] == lastMirrored[t]))
        t,
  ];
}

/// After LOG advances the screen to the next exercise, that exercise's LOG
/// button lands under the same thumb. Taps on LOG inside this window are
/// ignored.
const Duration kLogInputGuard = Duration(milliseconds: 400);

/// The window after an advance that SCROLLS: a superset reveal (200 ms delay +
/// 400 ms `ensureVisible`, screen.dart) or a RE-OPEN's focus scroll (60 + 400
/// ms). A LOG tap inside it would land on moving content.
const Duration kRevealGuard = Duration(milliseconds: 700);

/// A RE-OPEN tap this soon after an advancing LOG is ignored: the "did it
/// register?" second tap on the button that just turned into LOGGED.
const Duration kReopenGuard = Duration(milliseconds: 1200);

/// [now] and [lastAdvanceAt] come from a MONOTONIC clock (never `nowWall()`,
/// which is frozen under the dev clock override and would swallow every LOG).
bool shouldIgnoreLog({
  required Duration now,
  required Duration? lastAdvanceAt,
  Duration window = kLogInputGuard,
}) {
  if (lastAdvanceAt == null) return false;
  return now - lastAdvanceAt < window;
}

/// The first not-yet-done superset partner of [exerciseIndex], to scroll to.
int? supersetPartnerToReveal(ActiveWorkoutData data, int exerciseIndex) {
  if (exerciseIndex < 0 || exerciseIndex >= data.exercises.length) return null;
  for (final p in data.getSupersetPartners(exerciseIndex)) {
    if (!data.isExerciseDone(p)) return p;
  }
  return null;
}

enum LogOutcomeKind { ignored, logged, reopened, noop }

class LogOutcome {
  const LogOutcome(this.kind, {this.clearFocus = false, this.revealPartner});
  final LogOutcomeKind kind;

  /// The exercise is now done: clear the manual focus so the screen's
  /// first-non-done fallback expands the next exercise.
  final bool clearFocus;

  /// A superset partner to scroll to, if any.
  final int? revealPartner;
}

/// The screen's LOG decision: input guard, `logSets`, and the advance. Owned by
/// `_ActiveWorkoutScreenState` (cards are separate States, so a card-level
/// guard could not protect the NEXT card's button).
class LogExerciseController {
  LogExerciseController({required Duration Function() clock}) : _clock = clock;

  final Duration Function() _clock;
  Duration? _lastAdvanceAt;

  /// The LOG guard window after the last advance: [kRevealGuard] when that
  /// advance scrolled (a superset reveal, a RE-OPEN), else [kLogInputGuard].
  Duration _lastAdvanceWindow = kLogInputGuard;

  LogOutcome log({
    required int exerciseIndex,
    required Set<int> setIndexes,
    required void Function(int exerciseIndex, Set<int> setIndexes) logSets,
    required ActiveWorkoutData Function() readState,
  }) {
    if (shouldIgnoreLog(
        now: _clock(),
        lastAdvanceAt: _lastAdvanceAt,
        window: _lastAdvanceWindow)) {
      return const LogOutcome(LogOutcomeKind.ignored);
    }
    final before = readState();
    if (setIndexes.isEmpty ||
        before.isSaved ||
        exerciseIndex < 0 ||
        exerciseIndex >= before.exercises.length) {
      return const LogOutcome(LogOutcomeKind.noop);
    }
    logSets(exerciseIndex, setIndexes);
    final after = readState();
    // `logSets` leaves state untouched when it adds nothing.
    if (identical(after, before)) return const LogOutcome(LogOutcomeKind.noop);
    // It ran out and ended instead (`dropIfOver`).
    if (exerciseIndex >= after.exercises.length) {
      return const LogOutcome(LogOutcomeKind.noop);
    }
    if (!after.isExerciseDone(exerciseIndex)) {
      return const LogOutcome(LogOutcomeKind.logged);
    }
    _lastAdvanceAt = _clock();
    final partner = supersetPartnerToReveal(after, exerciseIndex);
    _lastAdvanceWindow = partner != null ? kRevealGuard : kLogInputGuard;
    return LogOutcome(
      LogOutcomeKind.logged,
      clearFocus: true,
      revealPartner: partner,
    );
  }

  /// RE-OPEN of a LOGGED exercise (flip batch §1): unchecks every checked set
  /// of [exerciseIndex] through `unlogSets(reopened: true)`. Ignored within
  /// [kReopenGuard] of an advancing LOG; `noop` unless the exercise is done
  /// and `unlogSets` accepts. A successful re-open stamps the guard with the
  /// [kRevealGuard] window (the screen scrolls to the card).
  LogOutcome reopen({
    required int exerciseIndex,
    required ActiveWorkoutData Function() readState,
    required bool Function(int exerciseIndex, Set<int> setIndexes,
            {required String exerciseName, bool reopened})
        unlogSets,
    // Coach workout parity 1c (C5): the route for an exercise the coach
    // logged in chat (`ActiveWorkoutNotifier.reopenChatLogged`). Optional, so
    // existing callers are unchanged.
    bool Function(int index, String name)? reopenChatLogged,
  }) {
    if (shouldIgnoreLog(
        now: _clock(), lastAdvanceAt: _lastAdvanceAt, window: kReopenGuard)) {
      return const LogOutcome(LogOutcomeKind.ignored);
    }
    final data = readState();
    if (data.isSaved ||
        exerciseIndex < 0 ||
        exerciseIndex >= data.exercises.length ||
        !data.isExerciseDone(exerciseIndex)) {
      return const LogOutcome(LogOutcomeKind.noop);
    }
    if (reopenChatLogged != null && data.isChatLoggedDone(exerciseIndex)) {
      final ok = reopenChatLogged(
          exerciseIndex, data.exercises[exerciseIndex].name);
      if (!ok) return const LogOutcome(LogOutcomeKind.noop);
      // Stamped exactly as the ordinary re-open below (R6B-F5).
      _lastAdvanceAt = _clock();
      _lastAdvanceWindow = kRevealGuard;
      return const LogOutcome(LogOutcomeKind.reopened);
    }
    final numSets = int.tryParse(data.exercises[exerciseIndex].sets) ?? 3;
    final checked = {
      for (var i = 0; i < numSets; i++)
        if (data.isSetChecked(exerciseIndex, i)) i,
    };
    final ok = unlogSets(exerciseIndex, checked,
        exerciseName: data.exercises[exerciseIndex].name, reopened: true);
    if (!ok) return const LogOutcome(LogOutcomeKind.noop);
    _lastAdvanceAt = _clock();
    _lastAdvanceWindow = kRevealGuard;
    return const LogOutcome(LogOutcomeKind.reopened);
  }
}

// ── UNDO toast (batch 2, docs/plans/log-exercise-batch2.md §5.1) ─────────
// An in-tree toast, not a SnackBar: SnackBars queue and a queued one cannot be
// closed, and a toast that outlives its context is the b4e7f1 / s1n4c0 class.

/// How long the toast after a LOG stays.
const Duration kLogUndoWindow = Duration(seconds: 5);

/// One LOG that can still be undone. Session-only screen state, never stored
/// (and never an `undo_<logKey>` Hive key).
class LogUndoRecord {
  const LogUndoRecord({
    required this.exerciseIndex,
    required this.exerciseName,
    required this.setIndexes,
    required this.shownAt,
    required this.generation,
  });
  final int exerciseIndex;
  final String exerciseName;

  /// Exactly the sets this LOG checked.
  final Set<int> setIndexes;

  /// On the screen's monotonic clock (the LOG guard's Stopwatch).
  final Duration shownAt;

  /// Bumped on every LOG, so a late Timer cannot clear a newer record.
  final int generation;
}

/// The record for a LOG: the sets of [exerciseIndex] checked in [after] and not
/// in [before]. Null when nothing was added, or while a save is running
/// ([completing]): its UNDO would do nothing.
LogUndoRecord? undoRecordFor({
  required ActiveWorkoutData before,
  required ActiveWorkoutData after,
  required int exerciseIndex,
  required Duration shownAt,
  required int generation,
  required bool completing,
}) {
  if (completing) return null;
  if (exerciseIndex < 0 || exerciseIndex >= after.exercises.length) return null;
  final numSets = int.tryParse(after.exercises[exerciseIndex].sets) ?? 3;
  final added = {
    for (var i = 0; i < numSets; i++)
      if (after.isSetChecked(exerciseIndex, i) &&
          !before.isSetChecked(exerciseIndex, i))
        i,
  };
  if (added.isEmpty) return null;
  return LogUndoRecord(
    exerciseIndex: exerciseIndex,
    exerciseName: after.exercises[exerciseIndex].name,
    setIndexes: added,
    shownAt: shownAt,
    generation: generation,
  );
}

/// The record to show now, or null: past the window, saved, the index out of
/// range (an exercise was removed), another exercise at that index (swap or
/// removal), or any of its sets no longer checked (`-`, a swap back, a
/// remove-and-re-add). Never throws in `build`.
LogUndoRecord? visibleUndoRecord(
    LogUndoRecord? record, Duration now, ActiveWorkoutData data) {
  if (record == null) return null;
  if (now - record.shownAt >= kLogUndoWindow) return null;
  if (data.isSaved) return null;
  final i = record.exerciseIndex;
  if (i < 0 || i >= data.exercises.length) return null;
  if (data.exercises[i].name != record.exerciseName) return null;
  for (final s in record.setIndexes) {
    if (!data.isSetChecked(i, s)) return null;
  }
  return record;
}

/// UNDO sits where the next exercise's controls can be: a tap inside the LOG
/// guard window after the toast appears is ignored.
bool shouldIgnoreUndo({required Duration now, required Duration shownAt}) =>
    now - shownAt < kLogInputGuard;

/// `{Exercise} logged · {n} sets · {kg} KG`, computed at render from the
/// current state. `n` counts working sets (warm-ups excluded, as in
/// `completedSets`); `kg` only for loaded types, from the stored values.
/// Empty when the record's index is out of range.
String logToastText(LogUndoRecord record, ActiveWorkoutData data) {
  final i = record.exerciseIndex;
  if (i < 0 || i >= data.exercises.length) return '';
  final exercise = data.exercises[i];
  final parts = <String>[
    WardroomCopy.activeLogToastLoggedTemplate
        .replaceAll('{exercise}', exercise.name),
  ];
  final working = [
    for (final s in record.setIndexes)
      if (!data.isSetWarmUp(i, s)) s,
  ];
  if (working.length == 1) {
    parts.add(WardroomCopy.activeLogToastOneSet);
  } else if (working.length > 1) {
    parts.add(WardroomCopy.activeLogToastSetsTemplate
        .replaceAll('{n}', '${working.length}'));
  }
  final loaded = exercise.loggingType == 'weight_reps' ||
      exercise.loggingType == 'weighted_bodyweight';
  if (loaded) {
    var kg = 0.0;
    for (final s in working) {
      final v = data.setInputValues['$i-$s'];
      if (v == null) continue;
      kg += (v.weight ?? 0) * (v.reps ?? 0);
    }
    if (kg > 0) {
      parts.add(WardroomCopy.activeLogToastKgTemplate
          .replaceAll('{kg}', formatKg(kg)));
    }
  }
  return parts.join(WardroomCopy.activeLogToastSeparator);
}

/// Every exercise logged and the session not saved: FINISH turns gold with
/// `All exercises logged.` above it (LOG mode only, decided by the caller).
bool allExercisesLogged(ActiveWorkoutData data) {
  if (data.isSaved || data.exercises.isEmpty) return false;
  for (var i = 0; i < data.exercises.length; i++) {
    if (!data.isExerciseDone(i)) return false;
  }
  return true;
}

/// Everything is logged AND the save would write something: the finish panel
/// may open. A day logged only in chat (or only as warm-ups) is never ready;
/// the FINISH dialog explains it.
bool finishReady(ActiveWorkoutData data) =>
    allExercisesLogged(data) && data.hasSaveableSet;

/// The key of [ActiveWorkoutData.logSeconds]: by exercise NAME, so a move
/// needs no remap.
String logSecondsKey(String exerciseName, int setIndex) =>
    '$exerciseName#$setIndex';

/// The duration the finish panel starts from: while everything is logged, the
/// time of the latest LOG among the sets that are here and still logged (an
/// undone or removed set, or a removed exercise, does not count). Otherwise,
/// or with no such time recorded, the timer.
int finishSeconds(ActiveWorkoutData data) {
  if (!finishReady(data)) return data.elapsedSeconds;
  int? last;
  for (var i = 0; i < data.exercises.length; i++) {
    final numSets = int.tryParse(data.exercises[i].sets) ?? 3;
    for (var s = 0; s < numSets; s++) {
      if (!data.isSetChecked(i, s)) continue;
      final at = data.logSeconds[logSecondsKey(data.exercises[i].name, s)];
      if (at != null && (last == null || at > last)) last = at;
    }
  }
  return last ?? data.elapsedSeconds;
}

// ── FINISH guard + working counts (flip batch §3, OI-361 §3b) ─────────────

/// `(saved, total)` working sets for the day: `saved` is what is logged for
/// the day, i.e. what `completeWorkout` writes (`saveableSetIndexes`) PLUS the
/// sets the coach already logged in chat (coach workout parity 1c, C6);
/// `total` is the template sets minus warm-ups, with a chat exercise counting
/// its `coachCount` on BOTH sides (a re-opened one adds its new rows to
/// `total`). The save predicates do not read this, so the zero-set block
/// (OI-361) is unaffected.
({int saved, int total}) workingSetCounts(ActiveWorkoutData data) {
  var saved = 0;
  var total = 0;
  for (var i = 0; i < data.exercises.length; i++) {
    final chat = data.chatEntry(i);
    if (chat != null) {
      saved += chat.coachCount;
      total += chat.coachCount;
      if (data.isChatLoggedDone(i)) continue;
    }
    saved += data.saveableSetIndexes(i).length;
    final numSets = int.tryParse(data.exercises[i].sets) ?? 3;
    for (var s = 0; s < numSets; s++) {
      if (!data.isSetWarmUp(i, s)) total++;
    }
  }
  return (saved: saved, total: total);
}

/// The progress fraction for the header bar: 0 with no working sets (every
/// set a warm-up; `NaN.round()` throws), clamped to 1 (a checked set beyond
/// the template count).
double workingProgress(({int saved, int total}) counts) {
  if (counts.total == 0) return 0.0;
  return (counts.saved / counts.total).clamp(0.0, 1.0);
}

/// What the FINISH dialog names (LOG mode), over the exercises present now.
class FinishGuard {
  const FinishGuard({
    this.reopenedUnsaved = const [],
    this.typedUnsaved = const [],
    this.skipped = const [],
    this.partial = const [],
  });

  /// Logged, re-opened, never logged again: nothing will be saved.
  final List<String> reopenedUnsaved;

  /// The user typed a value on an unlogged set and never logged it.
  final List<String> typedUnsaved;

  /// Nothing to save, any other reason (skipped, untouched, all warm-ups).
  final List<String> skipped;

  /// Some working sets will be saved, not all (`+` after LOG).
  final List<({String name, int saved, int working})> partial;
}

FinishGuard finishGuard(ActiveWorkoutData data) {
  final reopened = <String>[];
  final typed = <String>[];
  final skipped = <String>[];
  final partial = <({String name, int saved, int working})>[];
  for (var i = 0; i < data.exercises.length; i++) {
    // Coach workout parity 1c (C6): a chat-done exercise has nothing to save
    // and nothing to warn about.
    if (data.isChatLoggedDone(i)) continue;
    final exercise = data.exercises[i];
    final saved = data.saveableSetIndexes(i).length;
    final numSets = int.tryParse(exercise.sets) ?? 3;
    if (saved == 0) {
      // A re-opened CHAT exercise with no new set keeps the coach's sets:
      // not "Not saved". Only the typed check still lists it.
      if (data.reopenedExercises.contains(exercise.name) &&
          !data.isChatLogged(i)) {
        reopened.add(exercise.name);
      } else if (data.isChatLogged(i)) {
        if (_hasTypedUnloggedValue(data, i, exercise.loggingType)) {
          typed.add(exercise.name);
        }
      } else if (_hasTypedUnloggedValue(data, i, exercise.loggingType)) {
        typed.add(exercise.name);
      } else {
        skipped.add(exercise.name);
      }
      continue;
    }
    var working = 0;
    for (var s = 0; s < numSets; s++) {
      if (!data.isSetWarmUp(i, s)) working++;
    }
    if (saved < working) {
      partial.add((name: exercise.name, saved: saved, working: working));
    }
  }
  return FinishGuard(
    reopenedUnsaved: reopened,
    typedUnsaved: typed,
    skipped: skipped,
    partial: partial,
  );
}

/// An UNCHECKED set with a rendered (`mirrorFieldsFor`) value the user typed:
/// captured non-null and not app-filled (no suggested key). Reps are never
/// marked, so they cannot tell typed from prefilled and are not read.
bool _hasTypedUnloggedValue(
    ActiveWorkoutData data, int exerciseIndex, String loggingType) {
  final fields = mirrorFieldsFor(loggingType);
  final numSets = int.tryParse(data.exercises[exerciseIndex].sets) ?? 3;
  for (var s = 0; s < numSets; s++) {
    if (data.isSetChecked(exerciseIndex, s)) continue;
    final v = data.setInputValues['$exerciseIndex-$s'];
    if (v == null) continue;
    for (final f in fields) {
      final present = switch (f) {
        SetField.weight => v.weight != null,
        SetField.duration => v.durationSeconds != null,
        SetField.distance => v.distanceKm != null,
        SetField.reps => false,
      };
      if (present &&
          !data.suggestedInputs.contains(suggestedKey(exerciseIndex, s, f))) {
        return true;
      }
    }
  }
  return false;
}

/// At most [max] names joined with `, `, then ` +N more`.
String capNames(List<String> names, {int max = 5}) {
  if (names.length <= max) return names.join(', ');
  return '${names.take(max).join(', ')}'
      '${WardroomCopy.activeFinishMoreTemplate.replaceAll('{n}', '${names.length - max}')}';
}
