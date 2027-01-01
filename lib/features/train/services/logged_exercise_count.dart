// How many exercises a day's workout card lists (diagnose 60e11c): the count a
// DONE row shows on Train, and the same list Home's done card and the View
// Card sheet draw. It IS the receipt's own list, never a second walk of the
// logs, so the three cannot disagree (the receipt merges rows by name and has
// no list for a date whose index is dangling).

import 'package:icanbefitter/core/services/error_telemetry.dart';

import '../widgets/workout_receipt_card.dart';
import 'past_week_days.dart';

final Set<String> _reported = <String>{};

/// [ymd] is a stored IST date (`yyyy-MM-dd`). The date handed to the receipt
/// is UTC noon ([pastWeekDateTime]): `DateTime.parse(ymd)` is LOCAL midnight,
/// which reads as the previous IST day on a device east of IST.
///
/// Never throws: this runs inside `currentPlanProvider`, which builds the
/// whole Train tab, and the receipt casts row fields (a malformed row
/// throws). A failure counts 0, so the row shows its plan count, and is
/// reported once per date per process.
int loggedExerciseCountForYmd(String ymd) {
  try {
    return WorkoutReceiptData.fromExerciseLogs(pastWeekDateTime(ymd))
            ?.exercises
            .length ??
        0;
  } catch (e) {
    if (_reported.add(ymd)) {
      ErrorTelemetry.logEvent('logged_count_failed',
          message: 'date=$ymd error=${e.runtimeType}');
    }
    return 0;
  }
}
