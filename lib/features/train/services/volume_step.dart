// AS5c-2 (plan docs/plans/athlete-state-as5c2-volume-step.md, D1): the muscle
// whose planned sets the user keeps not doing. PURE: no clock, no Hive. The
// walk over the stored days is volume_step_reader.dart.

/// Today and the 34 days before it: about one phase, the stretch the app looks
/// back over when it changes sets by itself (`VolumeTitration`).
const int kStepWindowDays = 35;

/// Fewer training days of the muscle than this say nothing.
const int kStepMinDays = 4;

/// The muscle's undone share of its planned sets, in percent.
const int kStepShortPercent = 30;

/// ... and at least this many times the share of all other muscles together:
/// who runs out of time, or was ill, does fewer sets of everything.
const int kStepShortLead = 2;

/// The planned and done sets of one lift in one session.
typedef LiftSets = ({
  String? id,
  String name,
  Set<String> groups,
  int planned,
  int done,
});

/// The planned and done sets of one group in the window, over [days] days.
typedef GroupSets = ({String group, int planned, int done, int days});

/// An exercise of a session: its library id and name, as stored.
typedef SessionLift = ({String? id, String name});

/// What one stored session says about its planned lifts. [groupsOf] answers
/// the muscle groups a lift counts for, empty for one that is not counted.
/// [same] tells whether the planned and the final entry are one lift.
///
/// Counted per planned slot that ends with its own lift and has at least one
/// row done. A warm-up on a planned row does that row; one on a row the user
/// added does not. The Red-day drop is no longer planned.
List<LiftSets> liftSetsOf(
  Map<String, dynamic> session, {
  required Set<String> Function(SessionLift) groupsOf,
  required bool Function(SessionLift, SessionLift) same,
  required String noChat,
}) {
  final planned = session['planned'], finals = session['final'];
  if (planned is! List || finals is! List) return const [];
  final bySlot = <int, Map>{
    for (final f in finals)
      if (f is Map && f['slot'] is int) f['slot'] as int: f,
  };
  final drop = session['readiness_drop'];
  final out = <LiftSets>[];
  for (final p in planned) {
    if (p is! Map) continue;
    final slot = p['slot'], sets = p['sets'];
    final lift = _liftOf(p);
    if (slot is! int || sets is! int || lift == null) continue;
    final f = bySlot[slot];
    final end = f == null ? null : _liftOf(f);
    if (f == null || end == null || !same(lift, end)) continue;
    if (f['write_failed'] == true || f['chat'] != noChat) continue;
    final rows = f['sets'], checked = f['checked'], warmups = f['warmups'];
    if (rows is! int || checked is! int || warmups is! int) continue;
    final due = _afterDrop(sets, slot, drop);
    // The final sets are the dropped ones already.
    final added = rows > due ? rows - due : 0;
    final warmedUp = warmups > added ? warmups - added : 0;
    final done = checked + warmedUp;
    if (done <= 0 || due <= 0) continue;
    final groups = groupsOf(lift);
    if (groups.isEmpty) continue;
    out.add((
      id: lift.id,
      name: lift.name,
      groups: groups,
      planned: due,
      done: done < due ? done : due,
    ));
  }
  return out;
}

SessionLift? _liftOf(Map entry) {
  final name = entry['name'], id = entry['exercise_id'];
  if (name is! String || name.trim().isEmpty) return null;
  return (id: id is String && id.isNotEmpty ? id : null, name: name);
}

int _afterDrop(int sets, int slot, Object? drop) {
  if (drop is! Map || drop['slot'] != slot) return sets;
  final from = drop['from'], to = drop['to'];
  return from is int && to is int && from > to ? sets - (from - to) : sets;
}

/// The groups over the bar, from the lifts of each day of the window, in the
/// order they are asked about: never answered first, then the one answered
/// longest ago ([answeredOn], a day by group), then the largest undone share,
/// then the name.
List<GroupSets> groupsDoneShort(
  Map<String, List<LiftSets>> byDay,
  Map<String, String> answeredOn,
) {
  final planned = <String, int>{}, done = <String, int>{};
  final days = <String, Set<String>>{};
  for (final MapEntry(key: day, value: lifts) in byDay.entries) {
    for (final l in lifts) {
      for (final g in l.groups) {
        planned[g] = (planned[g] ?? 0) + l.planned;
        done[g] = (done[g] ?? 0) + l.done;
        (days[g] ??= {}).add(day);
      }
    }
  }
  final out = <GroupSets>[];
  for (final g in planned.keys) {
    final p = planned[g]!, short = p - done[g]!;
    var otherPlanned = 0, otherShort = 0;
    for (final l in byDay.values.expand((l) => l)) {
      if (l.groups.contains(g)) continue;
      otherPlanned += l.planned;
      otherShort += l.planned - l.done;
    }
    if (days[g]!.length < kStepMinDays) continue;
    if (short * 100 < kStepShortPercent * p) continue;
    if (short * otherPlanned < kStepShortLead * otherShort * p) continue;
    out.add((group: g, planned: p, done: done[g]!, days: days[g]!.length));
  }
  return out..sort((a, b) {
    final byAnswer = (answeredOn[a.group] ?? '').compareTo(
      answeredOn[b.group] ?? '',
    );
    if (byAnswer != 0) return byAnswer;
    final byShare = ((b.planned - b.done) * a.planned).compareTo(
      (a.planned - a.done) * b.planned,
    );
    return byShare != 0 ? byShare : a.group.compareTo(b.group);
  });
}
