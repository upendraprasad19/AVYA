/// Copy for a set's duration / distance limits (OI-389 / OI-382): the active
/// workout's blocked-LOG messages and the edit sheet's failure lines.
/// Constants and pure functions only, so every string is testable.
///
/// Voice: plain Wardroom. Short, no blame, the unit of the box the user typed
/// in (minutes for cardio, the 6-hour line for timed seconds, metres for a
/// `distance` exercise). Never shows a
/// raw error code in a release build.
library;

import 'package:flutter/foundation.dart';

// ── Active workout: blocked LOG ─────────────────────────────────────────
const String kSetMinutesMaxMessage = 'Up to 360 min per set.';
const String kSetSecondsMaxMessage = 'Up to 6 hours per set.';
const String kSetKmMaxMessage = 'Up to 300 km per set.';

/// The same bound where the box asks for metres (OI-760).
const String kSetMetresMaxMessage = 'Up to 300000 m per set.';

/// A typed minutes value that rounds to 0 seconds, e.g. "0.001".
const String kSetMinimumSecondMessage = 'At least 1 second per set.';

// ── Edit sheet: failure lines ───────────────────────────────────────────
const String kNotSavedDurationCardio = 'Not saved: a set can be up to 360 min.';
const String kNotSavedDurationTimed = 'Not saved: a set can be up to 6 hours.';
const String kNotSavedDistance = 'Not saved: a set can be up to 300 km.';
const String kNotSavedDistanceMetres =
    'Not saved: a set can be up to 300000 m.';
const String kNotSavedMinutesFormat =
    'Not saved: enter the minutes as a number, like 12.5.';
const String kNotSavedGeneric = 'Not saved. Try again.';

/// Edit-sheet code for a minutes field that does not parse, or rounds to 0 s.
const String kMinutesFormatCode = 'minutes_format';

/// Edit-sheet code for a changed box whose text is not a number (3c-2c).
const String kNumberUnreadableCode = 'number_unreadable';

/// Edit-sheet code for a changed per-set reps box above the app's bound
/// (3c-2c). Its sentence is passed in as `repsTooHighMessage`: the bound lives
/// in a features file this core file cannot import.
const String kRepsAboveMaxCode = 'reps_above_max';

/// Edit-sheet code for a changed per-set weight box above the app's bound
/// (OI-604). Its sentence is passed in as `weightTooHighMessage`, like reps.
const String kWeightAboveMaxCode = 'weight_above_max';

/// Edit-sheet code for a changed aggregate Sets box above the app's bound
/// (OI-604, B-pass 337815f99). Its sentence is passed in as
/// `setsTooManyMessage`.
const String kSetsAboveMaxCode = 'sets_above_max';

/// A changed number box whose text is not a number (a lone `.`, a `-5.` left
/// by a deletion): the coach draft edit sheet (3c-1) and the edit-workout-log
/// sheet (3c-2c) refuse the save with this line.
const String kNumberUnreadableMessage =
    'Check the numbers: one box is not a number.';

/// The one sentence a refusal [code] shows (OI-389 U7). [loggingType] picks
/// the unit for a duration or distance refusal. Any other code, or none, is the generic
/// line; the raw [raw] error is appended only when [debug] (never in release).
/// [repsTooHighMessage] is the sentence for [kRepsAboveMaxCode] (null: the
/// generic line).
String toFailureCopy(
  String? code, {
  String loggingType = 'cardio',
  String? raw,
  bool debug = kDebugMode,
  String? repsTooHighMessage,
  String? weightTooHighMessage,
  String? setsTooManyMessage,
}) {
  switch (code) {
    case 'duration_out_of_range':
      return loggingType == 'timed'
          ? kNotSavedDurationTimed
          : kNotSavedDurationCardio;
    case 'distance_out_of_range':
      return loggingType == 'distance'
          ? kNotSavedDistanceMetres
          : kNotSavedDistance;
    case kMinutesFormatCode:
      return kNotSavedMinutesFormat;
    case kNumberUnreadableCode:
      return 'Not saved. $kNumberUnreadableMessage';
    case kRepsAboveMaxCode when repsTooHighMessage != null:
      return 'Not saved. $repsTooHighMessage';
    case kWeightAboveMaxCode when weightTooHighMessage != null:
      return 'Not saved. $weightTooHighMessage';
    case kSetsAboveMaxCode when setsTooManyMessage != null:
      return 'Not saved. $setsTooManyMessage';
    case 'sets_changed':
      return 'Not saved. $kSetsChangedMessage';
    default:
      return (debug && raw != null && raw.isNotEmpty)
          ? '$kNotSavedGeneric ($raw)'
          : kNotSavedGeneric;
  }
}

/// The edit sheet was open while more sets came into the log (from another
/// device, or the chat): saving its list would delete them.
const String kSetsChangedMessage =
    'More sets came in for this exercise. Close this and open it again.';

/// The multi-row sheet line when some rows saved and some did not, in the
/// shape of `WardroomCopy.coachWorkoutLogPartialTemplate`. Names only the
/// failed exercises and gives no counts (the sheet re-saves every row of the
/// day, so a count would include rows the user never touched). [firstCode]
/// picks the reason sentence.
String partialSaveCopy(
  List<String> failedNames, {
  String? firstCode,
  String loggingType = 'cardio',
  String? repsTooHighMessage,
  String? weightTooHighMessage,
  String? setsTooManyMessage,
}) {
  final reason = switch (firstCode) {
    'duration_out_of_range' => loggingType == 'timed'
        ? 'A set can be up to 6 hours.'
        : 'A set can be up to 360 min.',
    'distance_out_of_range' => loggingType == 'distance'
        ? 'A set can be up to 300000 m.'
        : 'A set can be up to 300 km.',
    kMinutesFormatCode => 'Enter the minutes as a number, like 12.5.',
    kNumberUnreadableCode => kNumberUnreadableMessage,
    kRepsAboveMaxCode when repsTooHighMessage != null => repsTooHighMessage,
    kWeightAboveMaxCode when weightTooHighMessage != null =>
      weightTooHighMessage,
    kSetsAboveMaxCode when setsTooManyMessage != null => setsTooManyMessage,
    'sets_changed' => kSetsChangedMessage,
    _ => 'Try again.',
  };
  return 'Partly saved. Not saved: ${failedNames.join(', ')}. $reason';
}

/// The FINISH dialog's line while its MIN : SEC boxes hold no duration (an
/// empty box, or seconds above 59): COMPLETE is disabled and this says why,
/// so the cue is not colour alone (number-field 3c-2b, d6c2f4).
const String kFinishDurationInvalidMessage =
    'Enter whole minutes and 0–59 seconds.';
