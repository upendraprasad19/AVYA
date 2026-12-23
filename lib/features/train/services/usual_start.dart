// R1 (plan docs/plans/athlete-state-r1-usual-start.md, D1): at what time of day
// the user usually STARTS a workout. PURE. The walk over the stored sessions is
// usual_start_reader.dart.
//
// Not `usualTrainingHour` (training_hour.dart): that is the whole hour in which
// a workout is logged as finished. A reminder has to come before the start.

/// The newest starts a habit is judged on, and under how many there is none.
const int kUsualStartSessions = 10;
const int kUsualStartMinSessions = 5;

/// Starts this many minutes apart are one habit, and it needs this share of all
/// of them.
const int _nearMinutes = 60;
const double _habitShare = 0.7;

/// Under this many minutes between them the time in the profile and the usual
/// start are the same.
const int kUsualTimeApartMinutes = 45;

/// The payload key of the time an accept of R1 replaced (`HH:MM`, null for
/// none), beside the new one under `kProposalValueKey`.
const String kWasTimeKey = 'was';

const int _day = 24 * 60;

/// The minutes from [from] to [to], the shorter way round the clock: from 23:50
/// to 00:10 it is 20, back it is -20.
int clockMinutesBetween(int from, int to) {
  final ahead = (to - from) % _day;
  return ahead > _day ~/ 2 ? ahead - _day : ahead;
}

/// The usual start as a minute of the day, to the quarter hour, or null.
/// [starts] are minutes of the IST day, the newest first.
int? usualStartMinute(List<int> starts) {
  final recent = starts.take(kUsualStartSessions).toList();
  if (recent.length < kUsualStartMinSessions) return null;
  // The start with the most others around it; of a tie the newer one.
  var anchor = recent.first;
  var around = const <int>[];
  for (final a in recent) {
    final near = [
      for (final s in recent)
        if (clockMinutesBetween(a, s) case final d when d.abs() <= _nearMinutes)
          d,
    ];
    if (near.length > around.length) (anchor, around) = (a, near);
  }
  if (around.length < _habitShare * recent.length) return null;
  around.sort();
  final mid = around.length ~/ 2;
  final median =
      around.length.isOdd ? around[mid] : (around[mid - 1] + around[mid]) / 2;
  return ((anchor + median) / 15 + 0.5).floor() * 15 % _day;
}
