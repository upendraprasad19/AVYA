// The workout times the app offers (first month 1d, 2c): one list for every
// picker, in quarter hours because the server's reminder runs every 15
// minutes. Pure.

import 'package:icanbefitter/core/utils/clock_text.dart';

const _firstChoice = 4 * 60;
const _lastChoice = 22 * 60 + 45;

/// `HH:MM`, 4:00 AM to 10:45 PM every 15 minutes.
final List<String> workoutTimeChoices = [
  for (var m = _firstChoice; m <= _lastChoice; m += 15) clockOfMinute(m),
];

/// The choice nearest [clock] (a stored 6:40 reads as 6:45). The stored value
/// is not changed.
String nearestTimeChoice(String clock) {
  final quarter = ((minuteOfClock(clock) + 7) ~/ 15) * 15;
  return clockOfMinute(quarter.clamp(_firstChoice, _lastChoice));
}
