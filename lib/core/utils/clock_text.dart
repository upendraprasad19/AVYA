// OI-737: a stored time of day as text. The profile holds `HH:MM` (the usual
// training time), `HH:MM:00` (Edit Profile's wake-up time) and `HH:MM:SS` (a
// Postgres `time` after a restore). Pure.

final RegExp _clock = RegExp(r'^ *([01]\d|2[0-3]):([0-5]\d)(?::[0-5]\d)? *$');

/// [stored] as `HH:MM`; null for anything that is no time of day. Only spaces
/// may stand around it, as in the server's own reading (`btrim`).
String? clockOf(Object? stored) {
  if (stored is! String) return null;
  final m = _clock.firstMatch(stored);
  return m == null ? null : '${m[1]}:${m[2]}';
}

/// The minute of the day of a [clock] from [clockOf].
int minuteOfClock(String clock) =>
    int.parse(clock.substring(0, 2)) * 60 + int.parse(clock.substring(3, 5));

/// The [clock] of a minute of the day.
String clockOfMinute(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:'
    '${(minute % 60).toString().padLeft(2, '0')}';

/// A [clock] as the app shows it: `6:45 PM`.
String clockWords(String clock) {
  final hour = int.parse(clock.substring(0, 2));
  return '${hour % 12 == 0 ? 12 : hour % 12}:${clock.substring(3, 5)} '
      '${hour < 12 ? 'AM' : 'PM'}';
}
