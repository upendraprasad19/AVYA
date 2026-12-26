// AS5c-1 (plan docs/plans/athlete-state-as5c1-swap-card.md, D1 and D3's
// order): which lifts the user keeps swapping out of their workouts. PURE: no
// clock, no Hive. The walk over the stored days is swapped_away_reader.dart.

import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/exercise_name_identity.dart';

/// Today and the 83 days before it: the window a coach swap counts for too
/// (`TrainingHistoryAnalyzer.demotedExercises`).
const int kSwapWindowDays = 84;

/// Fewer swap days than this are no habit.
const int kSwapMinDays = 3;

/// An exercise as a session or a log names it.
typedef NamedLift = ({String? id, String name});

/// A lift over the bar, by its library id, with the counts the card says.
typedef SwappedLift = ({String id, int swaps, int done});

NamedLift? _entry(Object? raw) {
  if (raw is! Map) return null;
  final name = raw['name'], id = raw['exercise_id'];
  if (name is! String || name.trim().isEmpty) return null;
  return (id: id is String && id.isNotEmpty ? id : null, name: name);
}

bool _same(NamedLift a, NamedLift b) =>
    exerciseNameKey(a.name) == exerciseNameKey(b.name) ||
    a.id != null && a.id == b.id;

/// What was swapped out on one day, from its readable [sessions]
/// (`readSessions`): a planned lift whose slot ends with another one, unless a
/// session of the day ends with it in some place. A removed exercise leaves its
/// slot empty and an added one has no slot: neither is a swap.
List<({NamedLift out, NamedLift to})> sessionSwaps(
  List<Map<String, dynamic>> sessions,
) {
  final kept = <NamedLift>[];
  final swaps = <({NamedLift out, NamedLift to})>[];
  for (final s in sessions) {
    final planned = s['planned'], finals = s['final'];
    if (planned is! List || finals is! List) continue;
    final bySlot = <int, NamedLift>{};
    for (final raw in finals) {
      final e = _entry(raw);
      if (e == null) continue;
      kept.add(e);
      final slot = (raw as Map)['slot'];
      if (slot is int) bySlot[slot] = e;
    }
    for (final raw in planned) {
      final e = _entry(raw);
      if (e == null) continue;
      final slot = (raw as Map)['slot'];
      final to = slot is int ? bySlot[slot] : null;
      if (to != null && !_same(e, to)) swaps.add((out: e, to: to));
    }
  }
  return [
    for (final s in swaps)
      if (!kept.any((k) => _same(k, s.out))) s,
  ];
}

/// The lifts with at least [kSwapMinDays] swap days, and more than twice as
/// many swap days as days they were done, in the window that ends on
/// [todayKey]. A day with a log of the lift is a done day, never a swap day.
/// Day keys by library id; a key that is no day, or outside the window, does
/// not count.
List<SwappedLift> keptSwappingAway({
  required Map<String, Set<String>> swapDays,
  required Map<String, Set<String>> doneDays,
  required String todayKey,
}) {
  final today = parseDayKey(todayKey);
  if (today == null) return const [];
  Set<String> inWindow(Set<String>? days) => {
    for (final d in days ?? const <String>{})
      if (parseDayKey(d) case final day?)
        if (!day.isAfter(today) &&
            today.difference(day).inDays < kSwapWindowDays)
          d,
  };
  final out = <SwappedLift>[];
  for (final MapEntry(key: id, value: days) in swapDays.entries) {
    final done = inWindow(doneDays[id]);
    final swaps = inWindow(days).difference(done).length;
    if (swaps >= kSwapMinDays && swaps > 2 * done.length) {
      out.add((id: id, swaps: swaps, done: done.length));
    }
  }
  return out;
}

/// The one lift the card asks about: never answered before answered, then the
/// one answered longest ago ([answeredOn]: the day of the latest answer of any
/// kind, by id), then the most swap days, then the id. So a "not now" brings
/// the next lift first.
SwappedLift? nextToAsk(
  List<SwappedLift> lifts,
  Map<String, String> answeredOn,
) {
  if (lifts.isEmpty) return null;
  int compare(SwappedLift a, SwappedLift b) {
    final byAnswer = (answeredOn[a.id] ?? '').compareTo(answeredOn[b.id] ?? '');
    if (byAnswer != 0) return byAnswer;
    final bySwaps = b.swaps.compareTo(a.swaps);
    return bySwaps != 0 ? bySwaps : a.id.compareTo(b.id);
  }

  return ([...lifts]..sort(compare)).first;
}
