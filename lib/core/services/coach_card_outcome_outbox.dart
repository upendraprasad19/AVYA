// OI-663 (diagnose 6c3d9e; plan `docs/plan-reviews/oi663-coach-card-outcome.md`):
// the outcome of a coach card (applied, applied in part, nothing changed,
// dismissed) reaches the cloud, so a sign-out and sign-in can read it back.
//
// Before this unit the outcome lived only in the coach box (the markers and
// the action log), which a sign-out wipes; the cloud row kept the tool call as
// `queued` for ever, and a restored "Queued. Tap APPLY" bubble could only read
// "That card is no longer open." (OI-654 residue).
//
//   * WRITER: [CoachCardOutcomeOutbox.record] (called by
//     `PendingToolIntentsNotifier.confirm` / `reject`) keeps the outcome in
//     `coachBox['card_outcome_outbox']` first (Hive-first), then fires
//     `SyncService.pushCoachCardOutcomes`, which sends each entry through the
//     RPC `set_coach_card_outcome` (first write wins on the server).
//   * READER: [coachRestoredCardLink] turns a cloud row's `tool_calls` into the
//     row's local link (`tool_intents`, with each card's recorded outcome or
//     [CoachCardOutcome.unrecorded]); `settledReplyText` words the bubble.
//
// The cloud can say "this card was applied / dismissed". It can NOT say "this
// card was never applied" (a lost push looks the same as no tap), so a card
// with no recorded outcome is `unrecorded` and its bubble keeps the neutral
// line, never "Not applied.".
//
// Kill switch `configBox['disable_card_outcome_sync']` (read silently,
// unreadable = fix ON, cleared with the box at sign-out like every
// `disable_*`): nothing is recorded, nothing is pushed, the restore builds no
// link (the restored row is byte for byte the one before this unit).
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../utils/ist_date.dart';
import 'error_telemetry.dart';
import 'hive_service.dart';
import 'hive_user_session.dart';
import 'sync_service.dart';

const String kDisableCardOutcomeSyncKey = 'disable_card_outcome_sync';

/// True unless `configBox['disable_card_outcome_sync']` is `true`.
bool get cardOutcomeSyncEnabled {
  try {
    return HiveService.instance.configBox.get(kDisableCardOutcomeSyncKey) !=
        true;
  } catch (_) {
    return true;
  }
}

/// The outcome words. The four of [recorded] are the ones the server accepts
/// (`set_coach_card_outcome`; one list, pinned by
/// `coach_card_outcome_writer_to_reader_test.dart` against the SQL file).
abstract final class CoachCardOutcome {
  static const String applied = 'applied';
  static const String appliedInPart = 'applied_in_part';
  static const String nothingChanged = 'nothing_changed';
  static const String dismissed = 'dismissed';

  /// A restored card whose outcome the cloud does not hold. Never sent.
  static const String unrecorded = 'unrecorded';

  static const List<String> recorded = [
    applied,
    appliedInPart,
    nothingChanged,
    dismissed,
  ];

  /// The outcome for a `CoachActionResult` string (the card's own result
  /// rule, `CoachActionLog.resultOf`), or null when there is nothing to
  /// record: a FAILED apply changed nothing and keeps its retry button. Core
  /// does not import the feature file, so the strings are literals here and a
  /// test checks every `CoachActionResult` constant is answered.
  static String? fromActionResult(String result) {
    switch (result) {
      case 'applied':
        return applied;
      case 'applied_in_part':
      case 'changed_not_finished':
        return appliedInPart;
      case 'nothing_changed':
        return nothingChanged;
      case 'declined':
        return dismissed;
      default:
        return null;
    }
  }
}

/// The id shape `crypto.randomUUID()` gives a server card. A card made on the
/// device (`sheet_log_<ms>_<i>`, `sheet_swap_<ms>`) has no cloud record, and
/// the RPC's parameter is a `uuid`.
final RegExp _serverCardId = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');

/// The local link of a cloud-restored reply row, read from the row's
/// `tool_calls`: `{'tool_intents': [{id, type, outcome}, ...]}`, or the empty
/// map when the row names no card (NULL, the object another function writes
/// there, the legacy tag marker, a tile record, a row from before OI-663) or
/// the kill switch is set. Spread into the restored row by `coachRowFromCloud`.
///
/// One entry per array element that is a map with a String `intent_id` and
/// `status == 'queued'`. `outcome` is the recorded one when it is one of
/// [CoachCardOutcome.recorded], else [CoachCardOutcome.unrecorded].
Map<String, dynamic> coachRestoredCardLink(Object? toolCalls) {
  if (toolCalls is! List) return const <String, dynamic>{};
  if (!cardOutcomeSyncEnabled) return const <String, dynamic>{};
  final refs = <Map<String, String>>[];
  for (final e in toolCalls) {
    if (e is! Map) continue;
    final id = e['intent_id'];
    if (id is! String || id.isEmpty) continue;
    if (e['status'] != 'queued') continue;
    final type = e['intent_type'];
    final outcome = e['outcome'];
    refs.add(<String, String>{
      'id': id,
      'type': type is String ? type : '',
      'outcome': CoachCardOutcome.recorded.contains(outcome)
          ? outcome as String
          : CoachCardOutcome.unrecorded,
    });
  }
  if (refs.isEmpty) return const <String, dynamic>{};
  return <String, dynamic>{'tool_intents': refs};
}

/// True when a `PostgrestException` code says the SERVER REFUSED the call (a
/// retry cannot help: the function is missing, it raised, a value was
/// rejected, no permission), false when it is outage-shaped (a 5xx or a
/// gateway page, PGRST000-003, a 401 / 429, no code at all), where the entry
/// must wait for the next pass and never be dropped (B-pass F1: a short
/// backend outage is five passes long in no time).
///
/// postgrest-dart puts the Postgres / PostgREST code there for a JSON error
/// and the HTTP status for anything else.
bool isCardOutcomeRefusal(String? code) {
  if (code == null || code.isEmpty) return false;
  // PostgREST: schema cache lookups (PGRST200-204: function or column not
  // found) and request errors (PGRST1xx). PGRST0xx is connection, PGRST3xx
  // is JWT: both outage-shaped here.
  if (RegExp(r'^PGRST[12]\d\d$').hasMatch(code)) return true;
  // SQLSTATE classes: 22 data exception (a bad uuid), 23 integrity, 42 syntax
  // / access rule (undefined function, insufficient privilege), P0 a raise.
  if (RegExp(r'^(22|23|42|P0)[0-9A-Z]{3}$').hasMatch(code)) return true;
  // A non-JSON answer: the HTTP status. Only the request-refused ones.
  return const {'400', '404', '406', '422'}.contains(code);
}

/// One outcome waiting for the cloud.
class PendingCardOutcome {
  final String id;
  final String outcome;
  const PendingCardOutcome(this.id, this.outcome);
}

class CoachCardOutcomeOutbox {
  CoachCardOutcomeOutbox._();

  /// The coachBox key. Not `coach_`-prefixed (those are chat rows), and the
  /// value is a JSON String, so every `is! Map` loop over coachBox values
  /// skips it (as `recent_coach_actions`).
  static const String storeKey = 'card_outcome_outbox';
  static const int maxEntries = 50;
  static const Duration maxAge = Duration(days: 7);

  /// A push the SERVER refused this many times is dropped (the function is
  /// missing, or it refuses the value: a retry cannot help).
  static const int maxTries = 5;

  /// The clock for every time decision here. Tests replace it.
  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  /// Tests replace the push `record` fires.
  @visibleForTesting
  static Future<void> Function(String userId)? debugPushOverride;

  /// ONE queue for every mutation of [storeKey]: each step re-reads the box
  /// inside the step and writes once, so a removal after a network call can
  /// never write back a list it read before the call.
  static Future<void> _tail = Future<void>.value();

  static Future<T> _queued<T>(Future<T> Function() step) {
    final run = _tail.then((_) => step());
    _tail = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  static Future<void>? _flight;
  static final Set<String> _owed = <String>{};

  /// How long one push pass may hold the single flight (a call that never
  /// answers must not stop every later push).
  static const Duration flightLimit = Duration(seconds: 60);

  /// ONE push pass at a time. A call that arrives while a pass runs asks for
  /// one more pass after it (so an outcome recorded mid-pass is sent, and no
  /// entry is sent twice by two overlapping passes) and gets the running
  /// future. [run] must never throw.
  static Future<void> singleFlight(
      String userId, Future<void> Function(String userId) run) {
    final live = _flight;
    if (live != null) {
      // A set, not one slot: a call for the next account must not be
      // overwritten by a late call for the previous one (B-pass F2).
      _owed.add(userId);
      return live;
    }
    final flight = () async {
      try {
        String? next = userId;
        while (next != null) {
          _owed.remove(next);
          await run(next).timeout(flightLimit, onTimeout: () {});
          next = _owed.isEmpty ? null : _owed.first;
        }
      } catch (_) {
        // [run] never throws; nothing to do if it ever does.
      } finally {
        _flight = null;
        _owed.clear();
      }
    }();
    _flight = flight;
    return flight;
  }

  /// Keeps [outcome] for the card [intentId] and fires the push. Returns true
  /// when the entry was written. Nothing is written (and nothing pushed) when
  /// the kill switch is set, the id is not a server card's, the outcome is not
  /// one of [CoachCardOutcome.recorded], no user owns the Hive session, or the
  /// owner is not [expectedOwner] (captured by the caller BEFORE the action
  /// ran, so one account's outcome never lands in another account's box).
  /// Never throws.
  static Future<bool> record(
    String intentId,
    String outcome, {
    required String? expectedOwner,
  }) async {
    if (!cardOutcomeSyncEnabled) return false;
    if (!_serverCardId.hasMatch(intentId)) return false;
    if (!CoachCardOutcome.recorded.contains(outcome)) return false;
    final wrote = await _queued<bool>(() async {
      try {
        final owner = HiveUserSession.currentOwnerFullId;
        if (owner == null || owner != expectedOwner) return false;
        final at = now();
        final box = HiveService.instance.coachBoxGuarded;
        final state = _decode(box.get(storeKey));
        final entries = <Map<String, dynamic>>[
          <String, dynamic>{
            'id': intentId,
            'outcome': outcome,
            'at': at.toUtc().toIso8601String(),
          },
          for (final e in state.entries)
            if (e['id'] != intentId && _fresh(e, at)) e,
        ];
        while (entries.length > maxEntries) {
          entries.removeLast();
        }
        await box.put(storeKey, _encode(entries, state.failDay));
        return true;
      } catch (e, st) {
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'coach_card_outcome_record', skipServerPost: true));
        return false;
      }
    });
    if (wrote && expectedOwner != null) {
      unawaited((debugPushOverride ??
              SyncService.instance.pushCoachCardOutcomes)(expectedOwner)
          .catchError((Object _) {}));
    }
    return wrote;
  }

  /// The entries to send, oldest first, none older than [maxAge]. A plain
  /// read (no write): the sign-out push uses only this. Empty when the box
  /// cannot be read.
  static List<PendingCardOutcome> pending() {
    try {
      final t = now();
      final out = <PendingCardOutcome>[];
      final entries =
          _decode(HiveService.instance.coachBoxGuarded.get(storeKey)).entries;
      for (final e in entries.reversed) {
        final id = e['id'];
        final outcome = e['outcome'];
        if (id is! String || outcome is! String || !_fresh(e, t)) continue;
        out.add(PendingCardOutcome(id, outcome));
      }
      return out;
    } catch (_) {
      return const <PendingCardOutcome>[];
    }
  }

  /// The server answered for ([intentId], [outcome]): the entry goes. Only an
  /// entry that still has that id AND that outcome is removed, read inside the
  /// queued step. Never throws.
  static Future<void> remove(
    String intentId,
    String outcome, {
    required String expectedOwner,
  }) =>
      _mutate(expectedOwner, (entries) {
        final before = entries.length;
        entries.removeWhere(
            (e) => e['id'] == intentId && e['outcome'] == outcome);
        return entries.length != before;
      });

  /// The server REFUSED ([intentId], [outcome]): one more try is counted and
  /// the entry is dropped at [maxTries]. Never throws.
  static Future<void> countTry(
    String intentId,
    String outcome, {
    required String expectedOwner,
  }) =>
      _mutate(expectedOwner, (entries) {
        for (var i = 0; i < entries.length; i++) {
          final e = entries[i];
          if (e['id'] != intentId || e['outcome'] != outcome) continue;
          final tries = (e['tries'] is int ? e['tries'] as int : 0) + 1;
          if (tries >= maxTries) {
            entries.removeAt(i);
          } else {
            entries[i] = <String, dynamic>{...e, 'tries': tries};
          }
          return true;
        }
        return false;
      });

  /// True ONCE per IST day (and remembers the day): the caller may send its
  /// one failure event. False when the box cannot be written.
  static Future<bool> claimFailureReport({required String expectedOwner}) =>
      _queued<bool>(() async {
        try {
          final owner = HiveUserSession.currentOwnerFullId;
          if (owner == null || owner != expectedOwner) return false;
          final today = istDateStr(now());
          final box = HiveService.instance.coachBoxGuarded;
          final state = _decode(box.get(storeKey));
          if (state.failDay == today) return false;
          await box.put(storeKey, _encode(state.entries, today));
          return true;
        } catch (_) {
          return false;
        }
      });

  static Future<void> _mutate(
    String expectedOwner,
    bool Function(List<Map<String, dynamic>> entries) change,
  ) =>
      _queued<void>(() async {
        try {
          final owner = HiveUserSession.currentOwnerFullId;
          if (owner == null || owner != expectedOwner) return;
          final box = HiveService.instance.coachBoxGuarded;
          final state = _decode(box.get(storeKey));
          final entries = List<Map<String, dynamic>>.of(state.entries);
          if (!change(entries)) return;
          await box.put(storeKey, _encode(entries, state.failDay));
        } catch (e, st) {
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'coach_card_outcome_outbox', skipServerPost: true));
        }
      });

  static bool _fresh(Map<String, dynamic> e, DateTime t) {
    final at = DateTime.tryParse(e['at'] as String? ?? '');
    if (at == null) return false;
    return t.difference(at) < maxAge;
  }

  static String _encode(List<Map<String, dynamic>> entries, String? failDay) =>
      jsonEncode(<String, dynamic>{
        'v': 1,
        'entries': entries,
        'fail_day': ?failDay,
      });

  static ({List<Map<String, dynamic>> entries, String? failDay}) _decode(
      Object? raw) {
    const empty = (entries: <Map<String, dynamic>>[], failDay: null);
    if (raw is! String) return empty;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return empty;
      final list = decoded['entries'];
      final day = decoded['fail_day'];
      return (
        entries: <Map<String, dynamic>>[
          if (list is List)
            for (final e in list)
              if (e is Map) Map<String, dynamic>.from(e),
        ],
        failDay: day is String ? day : null,
      );
    } catch (_) {
      return empty;
    }
  }

  @visibleForTesting
  static void resetForTests() {
    now = DateTime.now;
    debugPushOverride = null;
    _tail = Future<void>.value();
    _flight = null;
    _owed.clear();
  }

  /// Completes once no outbox step is queued and no push pass is running
  /// (checked twice in a row, a turn of the event loop apart). Tests wait on
  /// this instead of a wall-clock delay.
  @visibleForTesting
  static Future<void> debugIdle() async {
    var calm = 0;
    while (calm < 2) {
      final tail = _tail;
      final flight = _flight;
      await tail;
      if (flight != null) await flight;
      await Future<void>.delayed(Duration.zero);
      calm = identical(tail, _tail) && _flight == null ? calm + 1 : 0;
    }
  }
}
