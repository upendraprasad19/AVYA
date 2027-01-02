// The day's part of the water target (plan
// docs/plans/athlete-state-as4b1-water-target.md, D2). PURE: no Hive, no clock.

import 'dart:math' show min;

import 'package:icanbefitter/core/services/water_target_service.dart';
import 'package:icanbefitter/core/utils/calendar_day_status.dart';
import 'package:icanbefitter/core/utils/day_key.dart';

/// Whether the plan trains on [day] (an IST day key), by Home's week strip:
/// true for a training day (done, planned or missed), false for a rest day,
/// null when the strip draws neither. [rowFor] is the strip's schedule read.
bool? planTrainsOn(
  String day,
  Map<String, dynamic>? Function(DateTime date) rowFor,
  DateTime now,
) {
  final d = parseDayKey(day);
  if (d == null) return null;
  final status =
      stripDayOf(rowFor, DateTime(d.year, d.month, d.day), now).status;
  if (isStripTrainingDay(status)) return true;
  return status == CalendarDayStatus.rest ? false : null;
}

/// The water target of a day that the plan trains on or not; [moreMl] is what
/// its steps add (`waterStepsMl`).
int waterOn(WaterNumbers numbers, bool? training, {required int moreMl}) =>
    numbers.ownMl ??
    min(
      WaterTargetService.ceilingMl,
      numbers.restMl +
          (training == true ? WaterTargetService.trainingDayMl : 0) +
          moreMl,
    );
