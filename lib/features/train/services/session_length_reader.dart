// AS5b-3 (plan docs/plans/athlete-state-as5b3-session-length.md, D1, D2): feeds
// session_length.dart from the stored sessions of the current phase.

import 'package:hive_flutter/hive_flutter.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_engine_flags.dart';

import 'session_changes.dart';
import 'session_length.dart';

/// The minutes the current phase was built for. Null when this phone did not
/// build it, or with the switch of that write off (the value is an old one).
int? phaseBuiltFor() {
  if (!PlanEngineFlags.adherenceGateEnabled) return null;
  final minutes = MigratedKey.read<Map>('last_phase_profile')?['session_minutes'];
  return minutes is int ? minutes : null;
}

/// The planned sets of each workout from [planStart] to [todayKey]. A day with
/// two sessions is left out: they may be one workout in two halves.
List<SessionSets> phaseSessions(
  Box<dynamic> workoutBox, {
  required String todayKey,
  required String planStart,
}) {
  final today = parseDayKey(todayKey);
  if (today == null) return const [];
  final out = <SessionSets>[];
  for (var i = 0; i < kLengthWindowDays; i++) {
    final day = dayKeyOf(today.subtract(Duration(days: i)));
    if (day.compareTo(planStart) < 0) break;
    final sessions = readSessions(workoutBox.get(sessionChangesKey(day)));
    if (sessions.length != 1) continue;
    final sets = sessionSetsOf(sessions.single);
    if (sets != null) out.add(sets);
  }
  return out;
}
