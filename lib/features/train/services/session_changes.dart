// AS1c session changes (OI-717): the stored shape of what the user changed in
// an Active Workout session, and the one rule that reads and adds to it.
//
// Plan: docs/plans/athlete-state-as1c-session-changes.md (D1). The store holds
// FACTS only (the planned list, the final list, the Red-day drop); no derived
// "removed / cut / added" rule lives here: the first step that reads the facts
// writes that rule against them.
//
// Pure: no Flutter, no Hive, no clock. The writer
// (`WorkoutWriteService.recordSessionChanges`) and every reader go through it.

/// The Hive key prefix in the user-scoped `workoutBox`.
const String kSessionChangesPrefix = 'session_changes_';

/// The value's `type` field.
const String kSessionChangesType = 'session_changes';

/// The shape version this code writes and reads.
const int kSessionChangesVersion = 1;

/// At most this many sessions are kept per day; the oldest leaves first.
const int kSessionChangesPerDayCap = 10;

/// The key of the day [istDate] (`yyyy-MM-dd`, the session date).
String sessionChangesKey(String istDate) => '$kSessionChangesPrefix$istDate';

/// `chat` values of a final entry.
const String kChatNone = 'none';
const String kChatDone = 'done';
const String kChatReopened = 'reopened';

/// The stored set count of a `sets` text: `int.tryParse`, null when it does
/// not parse (never a default).
int? storedSetCount(String setsText) => int.tryParse(setsText);

/// One entry of `planned`.
Map<String, dynamic> plannedEntry({
  required int slot,
  required String name,
  required String? exerciseId,
  required String setsText,
}) =>
    <String, dynamic>{
      'slot': slot,
      'name': name,
      'exercise_id': exerciseId,
      'sets': storedSetCount(setsText),
    };

/// The row counts of exercise [exIdx] in a session's row maps (keys
/// `'<exIdx>-<setIdx>'`): `checked` = checked rows that are not warm-ups,
/// `warmups` = checked warm-up rows, `warmupRows` = every row marked warm-up,
/// checked or not.
({int checked, int warmups, int warmupRows}) rowCountsOf(
  int exIdx,
  Map<String, bool> checkedSets,
  Map<String, bool> warmUpSets,
) {
  final prefix = '$exIdx-';
  var checked = 0;
  var warmups = 0;
  for (final key in checkedSets.keys) {
    if (!key.startsWith(prefix)) continue;
    if (warmUpSets.containsKey(key)) {
      warmups++;
    } else {
      checked++;
    }
  }
  final warmupRows = warmUpSets.keys.where((k) => k.startsWith(prefix)).length;
  return (checked: checked, warmups: warmups, warmupRows: warmupRows);
}

/// One entry of `final`. [slot] is null for an exercise the user added.
Map<String, dynamic> finalEntry({
  required int? slot,
  required String name,
  required String? exerciseId,
  required String setsText,
  required int checked,
  required int warmups,
  required int warmupRows,
  required int sent,
  required bool writeFailed,
  required String chat,
  required int? chatSets,
  required int? chatPlanned,
}) =>
    <String, dynamic>{
      'slot': slot,
      'name': name,
      'exercise_id': exerciseId,
      'sets': storedSetCount(setsText),
      'checked': checked,
      'warmups': warmups,
      'warmup_rows': warmupRows,
      'sent': sent,
      'write_failed': writeFailed,
      'chat': chat,
      'chat_sets': chatSets,
      'chat_planned': chatPlanned,
    };

/// [entry] (a [finalEntry]) with `write_failed` set: its `logExercise`
/// returned a failure.
Map<String, dynamic> finalEntryWithWriteFailed(Map<String, dynamic> entry) =>
    <String, dynamic>{...entry, 'write_failed': true};

/// The Red-day drop of `startWorkout`: the slot it cut and the counts.
Map<String, dynamic> readinessDropEntry({
  required int slot,
  required int from,
  required int to,
}) =>
    <String, dynamic>{'slot': slot, 'from': from, 'to': to};

/// One session. [startedAt] and [completedAt] are `utcInstantStamp` strings.
Map<String, dynamic> buildSession({
  required String id,
  required String startedAt,
  required String completedAt,
  required String? readiness,
  required List<Map<String, dynamic>> planned,
  required Map<String, dynamic>? readinessDrop,
  required List<Map<String, dynamic>> finals,
}) =>
    <String, dynamic>{
      'id': id,
      'started_at': startedAt,
      'completed_at': completedAt,
      'readiness': readiness,
      'planned': planned,
      'readiness_drop': readinessDrop,
      'final': finals,
    };

/// The stored `v` of [raw] when it is a number, else null.
num? storedVersionOf(Object? raw) {
  if (raw is! Map) return null;
  final v = raw['v'];
  return v is num ? v : null;
}

/// True when [raw] was written by a newer shape: the writer never rewrites it.
bool isNewerVersion(Object? raw) {
  final v = storedVersionOf(raw);
  return v != null && v > kSessionChangesVersion;
}

int? _instantMicros(Object? stamp) => stamp is String
    ? DateTime.tryParse(stamp)?.toUtc().microsecondsSinceEpoch
    : null;

/// A session entry a reader can use: a Map with String keys only, a non-empty
/// String `id`, a `completed_at` that parses to an instant, and `planned` and
/// `final` lists. (A non-String key would make the copy to a
/// `Map<String, dynamic>` throw and hide every other session of the day.)
bool isReadableSession(Object? entry) {
  if (entry is! Map) return false;
  if (entry.keys.any((k) => k is! String)) return false;
  final id = entry['id'];
  if (id is! String || id.isEmpty) return false;
  if (_instantMicros(entry['completed_at']) == null) return false;
  return entry['planned'] is List && entry['final'] is List;
}

/// Order of two readable sessions: `completed_at` as an instant, then `id`.
/// Never a string compare of the stamps (`Z` and `+05:30` forms of one day
/// sort wrongly as strings).
int compareSessions(Map a, Map b) {
  final ia = _instantMicros(a['completed_at'])!;
  final ib = _instantMicros(b['completed_at'])!;
  final byTime = ia.compareTo(ib);
  if (byTime != 0) return byTime;
  return (a['id'] as String).compareTo(b['id'] as String);
}

/// The readable sessions of a stored value, in order. A value that is not a
/// Map, is not of this type, is of another version or has no `sessions` list
/// reads as no sessions; an entry that is not readable is skipped. Never
/// throws.
List<Map<String, dynamic>> readSessions(Object? raw) {
  try {
    if (raw is! Map) return const [];
    if (raw['type'] != kSessionChangesType) return const [];
    if (raw['v'] != kSessionChangesVersion) return const [];
    final sessions = raw['sessions'];
    if (sessions is! List) return const [];
    final out = <Map<String, dynamic>>[
      for (final e in sessions)
        if (e is Map && isReadableSession(e)) Map<String, dynamic>.from(e),
    ];
    out.sort(compareSessions);
    return out;
  } catch (_) {
    return const [];
  }
}

/// The value to store after adding [session] (a readable session) to
/// [stored]. The caller refuses a [isNewerVersion] value before calling.
///
/// - A session with the same `id` is replaced (its keys this code does not
///   write are kept; a second stored copy of that `id` is dropped); a new
///   `id` is added.
/// - Readable sessions are ordered ([compareSessions]) and the newest
///   [cap] are kept.
/// - Entries that are not readable are carried through unchanged, ahead of
///   the readable ones, and are not counted by the cap.
/// - Top-level String keys this code does not write are kept.
Map<String, dynamic> withSession(
  Object? stored,
  Map<String, dynamic> session, {
  int cap = kSessionChangesPerDayCap,
}) {
  final base = <String, dynamic>{
    if (stored is Map)
      for (final e in stored.entries)
        if (e.key is String) e.key as String: e.value,
  };
  final oldSessions = base['sessions'] is List
      ? List<Object?>.from(base['sessions'] as List)
      : <Object?>[];
  final unreadable = <Object?>[];
  final readable = <Map<String, dynamic>>[];
  var replaced = false;
  for (final e in oldSessions) {
    if (e is! Map || !isReadableSession(e)) {
      unreadable.add(e);
      continue;
    }
    final m = Map<String, dynamic>.from(e);
    if (m['id'] == session['id']) {
      if (replaced) continue;
      readable.add(<String, dynamic>{...m, ...session});
      replaced = true;
    } else {
      readable.add(m);
    }
  }
  if (!replaced) readable.add(Map<String, dynamic>.from(session));
  readable.sort(compareSessions);
  final kept =
      readable.length > cap ? readable.sublist(readable.length - cap) : readable;
  base['type'] = kSessionChangesType;
  base['v'] = kSessionChangesVersion;
  base['sessions'] = <Object?>[...unreadable, ...kept];
  return base;
}
