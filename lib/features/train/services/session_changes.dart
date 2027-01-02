// AS1c session changes (OI-717): the stored shape of what the user changed in
// an Active Workout session, and the one rule that reads and adds to it.
//
// Plan: docs/plans/athlete-state-as1c-session-changes.md (D1). The store holds
// FACTS only (the planned list, the final list, the Red-day drop); each rule
// that reads them lives in its own file. The one count two of them share is
// [doneOfPlanned].
//
// The cloud copy (OI-718, plan docs/plans/athlete-state-as1c-session-changes-sync.md)
// uses the rules at the end: the pushed row, a cloud row read back, and the
// merge of restored sessions into a day.
//
// Pure: no Flutter, no Hive, no clock. The writers
// (`WorkoutWriteService.recordSessionChanges`, `mergeRestoredSessionChanges`)
// and every reader go through it.
import 'dart:convert';

/// The Hive key prefix in the user-scoped `workoutBox`.
const String kSessionChangesPrefix = 'session_changes_';

/// The value's `type` field.
const String kSessionChangesType = 'session_changes';

/// The shape version this code writes and reads.
const int kSessionChangesVersion = 1;

/// At most this many sessions are kept per day; the oldest leaves first.
const int kSessionChangesPerDayCap = 10;

/// The `workoutBox` key of the restore of the cloud copy (OI-718): the shape
/// version it reached once on this phone (`restoreSessionChangesIfOwed`).
const String kSessionChangesRestoredKey = 'cloud_restored_session_changes';

/// Whether [marker], the value of [kSessionChangesRestoredKey], says that the
/// account's stored sessions were read back.
bool sessionChangesRestored(Object? marker) =>
    marker is int && marker >= kSessionChangesVersion;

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

/// How many of the [due] sets of a planned slot were done, from its final
/// [entry]: the checked rows, and the warm-ups that took a planned row (one on
/// a row the user added does not). Null when a count cannot be read.
int? doneOfPlanned(Map entry, int due) {
  final rows = entry['sets'];
  final checked = entry['checked'];
  final warmups = entry['warmups'];
  if (rows is! int || checked is! int || warmups is! int) return null;
  final added = rows > due ? rows - due : 0;
  final done = checked + (warmups > added ? warmups - added : 0);
  return done < due ? done : due;
}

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

// ── The cloud copy (OI-718) ───────────────────────────────────────────────

/// A session whose JSON is longer than this many UTF-8 bytes is not pushed.
/// The server refuses 65,536 bytes of `jsonb::text`, which adds at most one
/// space per separator to this text.
const int kSessionChangesMaxPayloadBytes = 32000;

final RegExp _uuidShape = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
final RegExp _dayShape = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// True for a real calendar day written `yyyy-MM-dd` (year 1 on: a Postgres
/// `date` has no year 0).
bool _isRealDay(Object? s) {
  if (s is! String || !_dayShape.hasMatch(s)) return false;
  final month = int.parse(s.substring(5, 7));
  final day = int.parse(s.substring(8, 10));
  final d = DateTime.utc(int.parse(s.substring(0, 4)), month, day);
  return d.year >= 1 && d.month == month && d.day == day;
}

/// Thrown inside [_jsonbSafe] for a value JSON or `jsonb` cannot carry.
class _NotSendable implements Exception {
  const _NotSendable();
}

/// [s] with U+0000 and every unpaired surrogate replaced by U+FFFD: Postgres
/// `jsonb` refuses them. Works on the code units, never on encoded text.
String _jsonbSafeText(String s) {
  StringBuffer? out;
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    var bad = c == 0;
    if (c >= 0xD800 && c <= 0xDBFF) {
      final next = i + 1 < s.length ? s.codeUnitAt(i + 1) : 0;
      if (next >= 0xDC00 && next <= 0xDFFF) {
        out?.writeCharCode(c);
        out?.writeCharCode(next);
        i++;
        continue;
      }
      bad = true;
    } else if (c >= 0xDC00 && c <= 0xDFFF) {
      bad = true;
    }
    if (bad) out ??= StringBuffer(s.substring(0, i));
    out?.writeCharCode(bad ? 0xFFFD : c);
  }
  return out?.toString() ?? s;
}

/// A copy of [v] that `jsonb` accepts; throws [_NotSendable] otherwise. A
/// number that prints with an exponent is refused: `jsonb` stores it as
/// hundreds of digits, which breaks the size bound. (NaN and the infinities
/// are refused by `jsonEncode` right after.)
Object? _jsonbSafe(Object? v) {
  if (v == null || v is bool) return v;
  if (v is String) return _jsonbSafeText(v);
  if (v is num) {
    if (v.toString().contains('e')) throw const _NotSendable();
    return v;
  }
  if (v is List) return <Object?>[for (final e in v) _jsonbSafe(e)];
  if (v is Map) {
    final out = <String, dynamic>{};
    for (final e in v.entries) {
      final key = e.key;
      if (key is! String) throw const _NotSendable();
      out[_jsonbSafeText(key)] = _jsonbSafe(e.value);
    }
    return out;
  }
  throw const _NotSendable();
}

/// The `user_session_changes` row of [session] on the day [istDate], or why it
/// cannot be sent: `id` (not a lower-case uuid), `date` (not a real day),
/// `encode` (a value JSON or `jsonb` cannot carry), `size`. The session given
/// is never changed; `created_at` is the server's and never sent.
({Map<String, dynamic>? row, String? refusal}) sessionChangesRow({
  required String userId,
  required String istDate,
  required Map<String, dynamic> session,
}) {
  final id = session['id'];
  if (id is! String || !_uuidShape.hasMatch(id)) {
    return (row: null, refusal: 'id');
  }
  if (!_isRealDay(istDate)) return (row: null, refusal: 'date');
  final Object? payload;
  final int bytes;
  try {
    payload = _jsonbSafe(session);
    bytes = utf8.encode(jsonEncode(payload)).length;
  } catch (_) {
    return (row: null, refusal: 'encode');
  }
  if (bytes > kSessionChangesMaxPayloadBytes) {
    return (row: null, refusal: 'size');
  }
  return (
    row: <String, dynamic>{
      'user_id': userId,
      'id': id,
      'session_date': istDate,
      'shape_version': kSessionChangesVersion,
      'payload': payload,
    },
    refusal: null,
  );
}

/// The day and session of a cloud [row], or null when this build cannot use it
/// (another shape version, not a real day, a payload that is not a readable
/// session, or one whose `id` is not the row's). The day stays the STRING: a
/// parsed date is the day before on a device ahead of IST.
({String istDate, Map<String, dynamic> session})? restoredSessionOf(
    Object? row) {
  if (row is! Map) return null;
  if (row['shape_version'] != kSessionChangesVersion) return null;
  final day = row['session_date'];
  if (!_isRealDay(day)) return null;
  final payload = row['payload'];
  if (payload is! Map || !isReadableSession(payload)) return null;
  if (payload['id'] != row['id']) return null;
  return (
    istDate: day as String,
    session: Map<String, dynamic>.from(payload),
  );
}

/// The value to store after merging the restored [incoming] sessions into
/// [stored], and the ids added. The caller refuses a [isNewerVersion] value.
///
/// A held session is left exactly as it is, and none is ever removed: absent
/// ones are added newest first, only while the day holds fewer than [cap].
/// With nothing to add the value is [stored] itself (null when it is no Map).
({Map<dynamic, dynamic>? value, List<String> addedIds}) withRestoredSessions(
  Object? stored,
  List<Map<String, dynamic>> incoming, {
  int cap = kSessionChangesPerDayCap,
}) {
  final old = stored is Map && stored['sessions'] is List
      ? List<Object?>.from(stored['sessions'] as List)
      : const <Object?>[];
  final readable = <Map<dynamic, dynamic>>[
    for (final e in old)
      if (e is Map && isReadableSession(e)) e,
  ];
  final ids = {for (final e in readable) e['id'] as String};
  final added = <String>[];
  for (final s in incoming.where(isReadableSession).toList()
    ..sort((a, b) => compareSessions(b, a))) {
    if (readable.length >= cap) break;
    final id = s['id'] as String;
    if (!ids.add(id)) continue;
    readable.add(Map<String, dynamic>.from(s));
    added.add(id);
  }
  if (added.isEmpty) {
    return (value: stored is Map ? stored : null, addedIds: const []);
  }
  readable.sort(compareSessions);
  return (
    value: <String, dynamic>{
      if (stored is Map)
        for (final e in stored.entries)
          if (e.key is String) e.key as String: e.value,
      'type': kSessionChangesType,
      'v': kSessionChangesVersion,
      'sessions': <Object?>[
        for (final e in old)
          if (e is! Map || !isReadableSession(e)) e,
        ...readable,
      ],
    },
    addedIds: added,
  );
}
