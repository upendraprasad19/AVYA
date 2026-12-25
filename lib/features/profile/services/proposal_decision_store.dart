// AS3b-1: what the user did with each proposal, kept. Plan
// docs/plans/athlete-state-as3b1-decision-log.md, D1 and D2.
//
//   * WRITERS (all here): [ProposalDecisionStore.append] (a tap),
//     [mergeCloudRows] and [countRefusal] (the sync pass).
//   * READERS: `proposalDecisionsProvider` through [ordered], `proposalsProvider`
//     through [pulled], and the sync pass through [owed].
//
// An event is one tap, never edited. In the box it carries the column names of
// `public.user_proposal_decisions` (migration 218) less `user_id`, plus two
// local fields: `server_at` (the server's `created_at`; absent = the cloud has
// not confirmed it, so it is owed) and `tries` (refusals so far).
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException;
import 'package:uuid/uuid.dart';

import 'proposal_catalogue.dart';
import 'proposal_engine.dart';

/// The user's own box, so a sign-out takes the log with it.
const String kProposalDecisionsKey = 'proposal_decisions';

/// The shape of the stored value. A higher one (a later build's) is read as
/// empty and never written over.
const int kProposalDecisionsVersion = 1;

/// A refusal of one event by the server this many times drops it.
const int kProposalDecisionMaxTries = 5;

/// The payload the app may store, in bytes of its JSON. The table takes 4,096
/// bytes of `jsonb` text, which adds spaces.
const int kProposalPayloadMaxBytes = 2000;

const Map<ProposalDecisionKind, String> _wireKind = {
  ProposalDecisionKind.accepted: 'accepted',
  ProposalDecisionKind.notNow: 'not_now',
  ProposalDecisionKind.tooMuch: 'too_much',
  ProposalDecisionKind.stop: 'stop',
  ProposalDecisionKind.resume: 'resume',
};

/// Every kind the table takes. `revert` and `outcome` have no writer before
/// AS4a and are never shown to the engine.
const Set<String> kProposalEventKinds = {
  'accepted', 'not_now', 'too_much', 'stop', 'resume', 'revert', 'outcome', //
};

final RegExp _code = RegExp(r'^[a-z][a-z0-9_]{0,23}$');
final RegExp _uuidShape = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');

/// The checks of migration 218, before the network: null when the table would
/// take [e], else the column it would refuse.
String? proposalEventRefusal(Map<String, dynamic> e) {
  bool id(Object? v) => v is String && _uuidShape.hasMatch(v);
  if (!id(e['id'])) return 'id';
  final code = e['code'];
  if (code is! String || !_code.hasMatch(code) || code == 'fixture') {
    return 'code';
  }
  final key = e['proposal_key'];
  if (key is! String || key.isEmpty || key.length > 200 || _unsendable(key)) {
    return 'proposal_key';
  }
  final kind = e['kind'];
  if (!kProposalEventKinds.contains(kind)) return 'kind';
  final variant = e['variant'];
  if (kind == 'accepted'
      ? variant != 'full' && variant != 'gentle'
      : variant != null) {
    return 'variant';
  }
  final needsAccept = kind == 'outcome' || kind == 'revert';
  if (needsAccept ? !id(e['accept_id']) : e['accept_id'] != null) {
    return 'accept_id';
  }
  final day = e['ist_day'];
  final date = day is String ? parseDayKey(day) : null;
  if (date == null || dayKeyOf(date) != day) return 'ist_day';
  final seq = e['seq'];
  if (seq is! int || seq < 1 || seq > _maxSeq) return 'seq';
  final payload = e['payload'];
  if (payload is! Map || _unsendable(payload)) return 'payload';
  try {
    if (utf8.encode(jsonEncode(payload)).length > kProposalPayloadMaxBytes) {
      return 'payload';
    }
  } catch (_) {
    return 'payload'; // NaN, a key that is no string, a foreign object
  }
  return null;
}

/// The column is a Postgres `integer`.
const int _maxSeq = 0x7fffffff;

/// Text Postgres refuses: U+0000, or half a surrogate pair.
bool _unsendable(Object? v) {
  if (v is Map) {
    return v.entries.any((e) => _unsendable(e.key) || _unsendable(e.value));
  }
  if (v is Iterable) return v.any(_unsendable);
  if (v is! String) return false;
  for (var i = 0; i < v.length; i++) {
    final c = v.codeUnitAt(i);
    if (c == 0) return true;
    if (c & 0xFC00 == 0xDC00) return true; // a low half with no high before it
    if (c & 0xFC00 == 0xD800) {
      if (i + 1 >= v.length || v.codeUnitAt(i + 1) & 0xFC00 != 0xDC00) {
        return true;
      }
      i++;
    }
  }
  return false;
}

/// True when the server refused THIS event (its data: SQLSTATE class 22 or 23,
/// a body PostgREST cannot read, a bare 400). A missing table, a missing right,
/// an outage or no `users` row yet (23503, the only foreign key) says nothing
/// about the event and is false.
bool isDecisionRefusal(PostgrestException e) {
  final code = e.code;
  if (code == null || code == '23503') return false;
  return RegExp(r'^2[23][0-9A-Z]{3}$').hasMatch(code) ||
      code == 'PGRST102' ||
      code == '400';
}

/// The order of the log (plan D1.3): what the server holds, by its time, then
/// `seq`, then id; then what only this device holds, by `seq`, then id. No
/// device clock takes part. On web a server time keeps milliseconds only; two
/// events in one of them fall to `seq` there.
int compareProposalEvents(Map<String, dynamic> a, Map<String, dynamic> b) {
  final at = _serverAt(a), bt = _serverAt(b);
  if ((at == null) != (bt == null)) return at == null ? 1 : -1;
  if (at != null && bt != null) {
    final c = at.compareTo(bt);
    if (c != 0) return c;
  }
  final c = (a['seq'] as int).compareTo(b['seq'] as int);
  return c != 0 ? c : (a['id'] as String).compareTo(b['id'] as String);
}

DateTime? _serverAt(Map<String, dynamic> e) {
  final s = e['server_at'];
  return s is String ? DateTime.tryParse(s) : null;
}

/// The day the return timer counts from: for a confirmed event the EARLIER of
/// its own day and the server's IST day, so a clock set ahead cannot cancel a
/// decline (plan D1.3).
String _effectiveDay(Map<String, dynamic> e) {
  final own = e['ist_day'] as String;
  final server = _serverAt(e);
  if (server == null) return own;
  final serverDay = istDateStr(server);
  return serverDay.compareTo(own) < 0 ? serverDay : own;
}

/// The events as the engine reads them: in order, `seq` = the place. An event
/// of a code or kind this build does not know (or an outcome, a revert) is
/// kept in the log and not shown.
List<ProposalDecision> decisionsOf(Iterable<Map<String, dynamic>> events) {
  final sorted = events.toList()..sort(compareProposalEvents);
  final out = <ProposalDecision>[];
  for (final e in sorted) {
    final code = ProposalCode.values.asNameMap()[e['code']];
    ProposalDecisionKind? kind;
    for (final k in _wireKind.entries) {
      if (k.value == e['kind']) kind = k.key;
    }
    if (code == null || kind == null) continue;
    out.add(ProposalDecision(
      id: e['id'] as String,
      code: code,
      key: e['proposal_key'] as String,
      kind: kind,
      variant: ProposalVariant.values.asNameMap()[e['variant']],
      day: _effectiveDay(e),
      seq: out.length + 1,
      payload: Map<String, dynamic>.from(e['payload'] as Map),
    ));
  }
  return out;
}

/// A cloud row as an event of the log, or null when it cannot be one.
Map<String, dynamic>? _eventOfRow(Map<String, dynamic> row) {
  final at = row['created_at'];
  if (at is! String || DateTime.tryParse(at) == null) return null;
  final e = <String, dynamic>{
    for (final c in _columns) c: row[c],
    'server_at': at,
  };
  return _readable(e) ? e : null;
}

/// The columns the app writes, less `user_id`.
const List<String> _columns = [
  'id', 'code', 'proposal_key', 'kind', 'variant', 'ist_day', 'seq', //
  'accept_id', 'payload',
];

/// What [compareProposalEvents] and [decisionsOf] rely on.
bool _readable(Map<String, dynamic> e) =>
    e['id'] is String &&
    e['code'] is String &&
    e['proposal_key'] is String &&
    e['kind'] is String &&
    e['ist_day'] is String &&
    e['seq'] is int &&
    e['payload'] is Map;

typedef _Log = ({bool pulled, List<Map<String, dynamic>> events, bool newer});

class ProposalDecisionStore {
  ProposalDecisionStore._();

  static const Uuid _uuid = Uuid();

  /// Decisions made in this session that the box does not hold (yet): an
  /// append under way, one that failed, the code of the tests. Of the session
  /// [_session]; a new sign-in (of any user) starts empty.
  static final List<Map<String, dynamic>> _pending = [];
  static int _lastSeq = 0;
  static int _session = -1;

  static void _enterSession() {
    final now = HiveUserSession.sessionOpenGeneration;
    if (now == _session) return;
    _session = now;
    _pending.clear();
    _lastSeq = 0;
  }

  static Box get _box => HiveService.instance.userBox;

  static _Log _read() {
    final raw = _box.get(kProposalDecisionsKey);
    if (raw is! Map) return (pulled: false, events: [], newer: false);
    final v = raw['v'];
    if (v is int && v > kProposalDecisionsVersion) {
      return (pulled: false, events: [], newer: true);
    }
    final list = raw['events'];
    return (
      pulled: raw['pulled'] == true,
      events: [
        if (list is List)
          for (final e in list)
            if (e is Map)
              if (Map<String, dynamic>.from(e) case final m when _readable(m)) m,
      ],
      newer: false,
    );
  }

  /// One read-change-write for [expectedOwner]. [change] returns false when
  /// there is nothing to write. False when nothing was written.
  ///
  /// There is NO await between the read and the put, and Hive shows a put at
  /// once: two calls cannot lose each other's change, and the owner checked is
  /// the owner written. Keep it so.
  static Future<bool> _change(String reason, String expectedOwner,
      bool Function(List<Map<String, dynamic>> events) change,
      {bool pulled = false}) async {
    try {
      if (HiveUserSession.currentOwnerFullId != expectedOwner) return false;
      final log = _read();
      if (log.newer) return false;
      final events = List<Map<String, dynamic>>.of(log.events);
      if (!change(events) && (log.pulled || !pulled)) return false;
      await _box.put(kProposalDecisionsKey, <String, dynamic>{
        'v': kProposalDecisionsVersion,
        'pulled': log.pulled || pulled,
        'events': events,
      });
      return true;
    } catch (e, st) {
      debugPrint('[ProposalDecisionStore.$reason] ${e.runtimeType}');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'proposal_decision_store_$reason', skipServerPost: true));
      return false;
    }
  }

  /// The decisions of the signed-in user, in the order of the log, with those
  /// the box does not hold yet. Empty when no user's box is open.
  static List<ProposalDecision> ordered() {
    if (HiveUserSession.currentOwnerFullId == null) return const [];
    _enterSession();
    var stored = const <Map<String, dynamic>>[];
    try {
      stored = _read().events;
    } catch (_) {
      // No box to read: the decisions of this session still count.
    }
    final ids = {for (final e in stored) e['id']};
    return decisionsOf([
      ...stored,
      for (final e in _pending)
        if (!ids.contains(e['id'])) e,
    ]);
  }

  /// True once a completed read of the user's cloud rows reached this box.
  static bool get pulled {
    try {
      return HiveUserSession.currentOwnerFullId != null && _read().pulled;
    } catch (_) {
      return false;
    }
  }

  /// Every change of the log in the box; null when it cannot be watched.
  static Stream<void>? changes() {
    try {
      return _box.watch(key: kProposalDecisionsKey);
    } catch (_) {
      return null;
    }
  }

  /// A new decision of the signed-in user, counted at once ([ordered] shows
  /// it), and the event [append] stores.
  static Map<String, dynamic> add(
    ProposalCode code,
    String key,
    ProposalDecisionKind kind, {
    ProposalVariant? variant,
    Map<String, dynamic> payload = const {},
  }) {
    _enterSession();
    var last = _lastSeq;
    try {
      for (final e in _read().events) {
        if ((e['seq'] as int) > last) last = e['seq'] as int;
      }
    } catch (_) {
      // No box: this session's own count goes on.
    }
    _lastSeq = last < _maxSeq ? last + 1 : _maxSeq;
    final event = <String, dynamic>{
      'id': _uuid.v4(),
      'code': code.name,
      'proposal_key': key,
      'kind': _wireKind[kind],
      'variant': kind == ProposalDecisionKind.accepted ? variant?.name : null,
      'ist_day': istTodayStr(),
      'seq': _lastSeq,
      'accept_id': null,
      'payload': payload,
    };
    _pending.add(event);
    return event;
  }

  /// Stores [event] (from [add]). False when it was not stored: the code
  /// of the tests, an event the table would refuse, another owner, a failed write.
  /// It then counts for this session only. Never throws.
  static Future<bool> append(Map<String, dynamic> event,
      {required String expectedOwner}) async {
    if (event['code'] == ProposalCode.fixture.name) return false;
    final refusal = proposalEventRefusal(event);
    if (refusal != null) {
      unawaited(ErrorTelemetry.logEvent('proposal_decision_dropped',
          message: 'not stored: $refusal'));
      return false;
    }
    final wrote = await _change('append', expectedOwner, (events) {
      if (events.any((e) => e['id'] == event['id'])) return false;
      events.add(event);
      return true;
    });
    if (wrote) _pending.removeWhere((e) => e['id'] == event['id']);
    return wrote;
  }

  /// The events the cloud has not confirmed, in the order they were made.
  static List<Map<String, dynamic>> owed() {
    try {
      return _read().events.where((e) => _serverAt(e) == null).toList()
        ..sort(compareProposalEvents);
    } catch (_) {
      return const [];
    }
  }

  /// [event] as the row the app sends: no server time, no local field.
  static Map<String, dynamic> rowOf(
          Map<String, dynamic> event, String userId) =>
      {'user_id': userId, for (final c in _columns) c: event[c]};

  /// Takes in ALL of [expectedOwner]'s cloud rows: an unknown one is added, a
  /// known one becomes the cloud's content, a deleted one leaves. An event the
  /// rows do not name stays as it is. Never throws.
  static Future<bool> mergeCloudRows(List<Map<String, dynamic>> rows,
          {required String expectedOwner}) =>
      _change('merge', expectedOwner, (events) {
        final byId = {for (final e in events) e['id'] as String: e};
        final before = jsonEncode(events);
        for (final row in rows) {
          if (row['user_id'] != expectedOwner) continue;
          if (row['deleted_at'] != null) {
            byId.remove(row['id']);
            continue;
          }
          final e = _eventOfRow(row);
          if (e != null) byId[e['id'] as String] = e;
        }
        final after = byId.values.toList();
        if (jsonEncode(after) == before) return false;
        events
          ..clear()
          ..addAll(after);
        return true;
      }, pulled: true);

  /// The server refused the event [id] once more; at [kProposalDecisionMaxTries]
  /// it leaves the log (it must not decide on one device for good). Never throws.
  static Future<void> countRefusal(String id,
      {required String expectedOwner}) async {
    var dropped = false;
    final wrote = await _change('refusal', expectedOwner, (events) {
      final i = events.indexWhere((e) => e['id'] == id);
      if (i < 0) return false;
      final tries = (events[i]['tries'] is int ? events[i]['tries'] as int : 0) + 1;
      if (tries >= kProposalDecisionMaxTries) {
        events.removeAt(i);
        dropped = true;
      } else {
        events[i] = {...events[i], 'tries': tries};
      }
      return true;
    });
    if (wrote && dropped) {
      unawaited(ErrorTelemetry.logEvent('proposal_decision_dropped',
          message: 'refused by the server'));
    }
  }

  @visibleForTesting
  static void resetForTests() {
    _pending.clear();
    _lastSeq = 0;
    _session = -1;
  }
}
