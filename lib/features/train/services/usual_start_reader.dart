// R1 (plan docs/plans/athlete-state-r1-usual-start.md, D1): feeds
// usual_start.dart from the stored sessions.

import 'package:hive_flutter/hive_flutter.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

import 'session_changes.dart';
import 'usual_start.dart';

/// How many days back a start still speaks of today's habit.
const int kUsualStartDays = 42;

/// When the workouts of the last [kUsualStartDays] days began, as minutes of
/// the IST day, the newest first, the first one of each day. A day is the one
/// the workout was finished on: a start at 23:40 stands under the next.
List<int> recentStarts(Box<dynamic> workoutBox, {required String todayKey}) {
  final today = parseDayKey(todayKey);
  if (today == null) return const [];
  final out = <int>[];
  for (var i = 0; i < kUsualStartDays; i++) {
    if (out.length == kUsualStartSessions) break;
    final day = dayKeyOf(today.subtract(Duration(days: i)));
    DateTime? first;
    for (final s in readSessions(workoutBox.get(sessionChangesKey(day)))) {
      final at = s['started_at'];
      final start = at is String ? DateTime.tryParse(at) : null;
      if (start != null && (first == null || start.isBefore(first))) {
        first = start;
      }
    }
    if (first == null) continue;
    final ist = istDateOf(first);
    out.add(ist.hour * 60 + ist.minute);
  }
  return out;
}
