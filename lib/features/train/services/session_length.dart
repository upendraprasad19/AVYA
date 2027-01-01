// AS5b-3 (plan docs/plans/athlete-state-as5b3-session-length.md, D1): whether
// the workouts are planned longer than the user trains. PURE: no clock, no
// Hive. The walk over the stored days is session_length_reader.dart.

import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/readiness.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/session_budget.dart';

import 'session_changes.dart';

/// The current phase, and never more than this many days of it.
const int kLengthWindowDays = 35;

/// Fewer workouts than this say nothing.
const int kLengthMinSessions = 6;

/// Days after an accepted shorter plan in which another rule may still find
/// workouts of the longer one: a phase and [kLengthWindowDays].
const int kLongerPlanDays = 28 + kLengthWindowDays;

/// The payload key of the length an accept replaced, beside the new one under
/// `kProposalValueKey`.
const String kFromMinutesKey = 'from';

/// The planned sets of one workout, those done, and those not done after the
/// last one that was.
typedef SessionSets = ({int planned, int done, int atEnd});

/// The planned and done sets of [sessions] workouts, and the length to offer.
typedef ShorterPlan = ({int sessions, int planned, int done, int offer});

/// What a stored session says about its planned sets; null for one that says
/// nothing about the user's time: a Red day (the app plans less), another
/// workout in its place (an added lift done, a planned one not touched), a lift
/// told to the coach, a failed write, a count that cannot be read, nothing done.
SessionSets? sessionSetsOf(Map<String, dynamic> session) {
  final planned = session['planned'], finals = session['final'];
  if (planned is! List || finals is! List) return null;
  if (session['readiness'] == ReadinessLevel.red.name) return null;

  final bySlot = <int, Map>{};
  var didAnAddedLift = false;
  for (final f in finals) {
    if (f is! Map) return null;
    if (f['chat'] != kChatNone || f['write_failed'] == true) return null;
    final slot = f['slot'], checked = f['checked'];
    if (slot is int) {
      bySlot[slot] = f;
    } else if (checked is int && checked > 0) {
      didAnAddedLift = true;
    }
  }

  // In the order the user had them at the end; a removed one right after the
  // one planned before it.
  final order = [...bySlot.keys];
  final open = <int, ({int due, int done})>{};
  int? before;
  for (final p in planned) {
    if (p is! Map) return null;
    final slot = p['slot'];
    var due = p['sets'];
    if (slot is! int || due is! int) return null;
    final f = bySlot[slot];
    // Another exercise in the slot can have fewer sets by itself: four of a
    // press swapped for one run are not three left open (OI-762).
    final rows = f?['sets'];
    if (f?['name'] != p['name'] && rows is int && rows < due) due = rows;
    final done = f == null ? 0 : doneOfPlanned(f, due);
    if (done == null) return null;
    if (f == null) {
      order.insert(before == null ? 0 : order.indexOf(before) + 1, slot);
    }
    if (done == 0 && due > 0 && didAnAddedLift) return null;
    open[slot] = (due: due, done: done);
    before = slot;
  }

  var due = 0, done = 0, atEnd = 0;
  var reached = false;
  for (final slot in order.reversed) {
    final s = open[slot];
    if (s == null) continue;
    due += s.due;
    done += s.done;
    if (!reached) atEnd += s.due - s.done;
    if (s.done > 0) reached = true;
  }
  return done > 0 ? (planned: due, done: done, atEnd: atEnd) : null;
}

/// The undone share of the planned sets, in percent, from which [offer]
/// minutes are offered: the more sets a step costs, the higher, and high enough
/// that who does the whole plan is not asked (measured, D1 of the plan).
int _shortPercent(int offer) => switch (offer) { 45 => 20, 30 => 30, _ => 25 };

/// The shorter length to offer a user whose plan is made for [minutes], or null.
/// The next one down; two down when half of the sets or more are not done.
ShorterPlan? shorterPlan(List<SessionSets> sessions, {required int minutes}) {
  final shorter = [
    ...SessionBudget.sessionLengths.reversed.where((m) => m < minutes),
  ];
  if (shorter.isEmpty || sessions.length < kLengthMinSessions) return null;
  var planned = 0, done = 0, atEnd = 0;
  for (final s in sessions) {
    planned += s.planned;
    done += s.done;
    atEnd += s.atEnd;
  }
  final undone = planned - done;
  if (undone * 100 < _shortPercent(shorter.first) * planned) return null;
  if (atEnd * 2 <= undone) return null; // skipped here and there
  return (
    sessions: sessions.length,
    planned: planned,
    done: done,
    offer: undone * 2 >= planned && shorter.length > 1
        ? shorter[1]
        : shorter.first,
  );
}

/// How the rule about one muscle's sets reads the days once a shorter plan was
/// accepted on [acceptedOn]: not at all while the longer plan runs ([wait]),
/// then only from [from], the shorter phase's first day, until no workout of
/// the longer one is left to find. Both empty: as always.
({bool wait, String? from}) afterShorterPlan(
  String? acceptedOn, {
  required String? planStart,
  required String todayKey,
}) {
  final accepted = acceptedOn == null ? null : parseDayKey(acceptedOn);
  final today = parseDayKey(todayKey);
  if (accepted == null || today == null) return (wait: false, from: null);
  if (planStart == null || planStart.compareTo(acceptedOn!) <= 0) {
    return (wait: true, from: null);
  }
  final left = today.difference(accepted).inDays < kLongerPlanDays;
  return (wait: false, from: left ? planStart : null);
}
