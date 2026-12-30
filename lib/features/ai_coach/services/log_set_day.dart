// What stands on the day a coach log goes to (web check O6): a set is still
// saved on a day that is done, but the user is told, before the tap and after.

import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/utils/count_label.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

/// Keys of a `log_set` result.
const String kDayAlreadyDoneKey = 'day_already_done';
const String kSetsBeforeKey = 'sets_before';
const String kSetsNowKey = 'sets_now';

/// [date] is UTC midnight of the IST day, as the log is written under.
bool isDayDone(DateTime date) =>
    WorkoutScheduleReadService.instance.rawScheduleRow(date)?['status'] ==
    'completed';

/// Under a log card that waits for its tap: null when the day has nothing to
/// say. [name] is the name the log is stored under.
String? logSetDayNote(String name, Map<String, dynamic> payload) {
  final said = payload['date'];
  final day = said is String && said.isNotEmpty ? said : istTodayStr();
  final date = DateTime.tryParse('${day}T00:00:00Z');
  if (date == null) return null;
  try {
    final row = HiveService.instance.workoutBox
        .get(WorkoutWriteService.exlogKey(date, name));
    final sets = row is Map ? row['sets'] : null;
    final had = sets is List ? sets.length : 0;
    final lines = [
      if (isDayDone(date)) 'This day is already complete.',
      if (had > 0)
        '$name already has ${countLabel(had, 'set')} on this day. '
            'A new set is added to it.',
    ];
    return lines.isEmpty ? null : lines.join(' ');
  } catch (_) {
    return null; // no box: the card says what it always said
  }
}

/// The line of a log that was saved. The writer takes an identical set within a
/// minute for the same one (a double tap), so a log can add nothing.
String logSetDoneLine(Object? resultData) {
  if (resultData is! Map) return 'Logged';
  final name = resultData['exercise_name'];
  final had = resultData[kSetsBeforeKey], now = resultData[kSetsNowKey];
  final lines = ['Logged.'];
  if (name is String && had is int && had > 0 && now is int) {
    if (now <= had) return 'Already logged a moment ago. Nothing was added.';
    lines.add('$name had ${countLabel(had, 'set')} on this day, now $now.');
  }
  if (resultData[kDayAlreadyDoneKey] == true) {
    lines.add('This day was already complete.');
  }
  return lines.length == 1 ? 'Logged' : lines.join(' ');
}
