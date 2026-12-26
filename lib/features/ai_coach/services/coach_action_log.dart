/// What the coach's last plan changes really did, kept for the coach
/// (OI-538 Landing 3c, OI-536; plan
/// `docs/plans/2026-12-01-coach-parity-l3c-recent-actions.md`).
///
/// After the user taps APPLY (or dismisses a card), the outcome lived only in
/// the card's state: the model never learned that a reshuffle left a day out,
/// that an apply failed, or that a card was declined. This file is the ONE
/// writer and the ONE reader of the coachBox key [storeKey]; the snapshot
/// sends what [entriesForSnapshot] returns as `recent_actions`.
///
/// Only the six LIST-applying coach tools are recorded ([records]): their
/// result can be partial. Routine cards (a set, a meal, a swap) are not, so
/// they can never push a partial result out of the short list.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:icanbefitter/core/services/coach_chat_clear.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

import '../models/tool_intent.dart';
import 'executed_message.dart';
import 'tool_outcome.dart';

/// The six results an entry can carry (one table with the card, plan 2.2).
abstract final class CoachActionResult {
  /// Every offered change was made (or, with no day written, other state
  /// changed: the goal, an injury saved to the profile).
  static const applied = 'applied';

  /// Some changes were made, some were not ([ToolOutcome.notApplied]).
  static const appliedInPart = 'applied_in_part';

  /// No day was written, some were left out, but something else changed.
  static const changedNotFinished = 'changed_not_finished';

  /// The dispatcher's `nothing_changed` flag: nothing at all changed.
  static const nothingChanged = 'nothing_changed';

  /// The action failed; nothing changed (Landing 2a rule).
  static const failed = 'failed';

  /// The user dismissed or cancelled the card.
  static const declined = 'declined';
}

class CoachActionLog {
  CoachActionLog._();

  /// The coachBox key. Not `coach_`-prefixed (those are chat rows), and the
  /// value is a JSON String, so every `is! Map` loop over coachBox values
  /// skips it.
  static const String storeKey = 'recent_coach_actions';
  static const int maxEntries = 3;

  /// The cap on the STORED entry list (JSON chars). The sent form adds
  /// `at_ist` and `minutes_ago` per entry.
  static const int maxChars = 1200;
  static const Duration window = Duration(hours: 24);

  /// The clock for every time decision here (write, the 24 h window, the
  /// Clear comparison, `minutes_ago`). Tests replace it.
  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  static Future<void> _tail = Future<void>.value();

  /// True for the intent types this log records.
  static bool records(String type) => kToolDoneListKey.containsKey(type);

  /// True when the dispatcher already ran [intentId] (its
  /// [dispatchedMarkerKey] stamp exists). Read before a confirm runs, so a
  /// replay, which the dispatcher answers with a bare success, records
  /// nothing. False when the box cannot be read.
  static bool wasDispatched(String intentId) {
    try {
      return HiveService.instance.coachBoxGuarded
              .get(dispatchedMarkerKey(intentId)) !=
          null;
    } catch (_) {
      return false;
    }
  }

  /// The result of [type]'s action. [declined] and [failed] win; a success is
  /// read from its [data] with the card's own rules.
  static String resultOf(String type, Object? data,
      {bool failed = false, bool declined = false}) {
    if (declined) return CoachActionResult.declined;
    if (failed) return CoachActionResult.failed;
    if (isNothingChanged(data)) return CoachActionResult.nothingChanged;
    final outcome = toolOutcomeOf(type, data);
    if (!outcome.hasGaps) return CoachActionResult.applied;
    return outcome.applied > 0
        ? CoachActionResult.appliedInPart
        : CoachActionResult.changedNotFinished;
  }

  /// One stored entry for [intent]'s outcome.
  static Map<String, dynamic> entryFor(
    ToolIntent intent, {
    required DateTime at,
    bool success = false,
    Object? data,
    String? errorMessage,
    bool declined = false,
  }) {
    final result = resultOf(intent.type, data,
        failed: !success && !declined, declined: declined);
    final outcome = toolOutcomeOf(intent.type, data);
    final showsLine = result == CoachActionResult.applied ||
        result == CoachActionResult.appliedInPart ||
        result == CoachActionResult.changedNotFinished;
    return <String, dynamic>{
      'id': intent.id,
      'type': intent.type,
      'result': result,
      'summary': _cut(intent.previewSummary, 80),
      if (showsLine) 'shown': _cut(executedMessageFor(intent, data), 120),
      if (outcome.hasGaps && result != CoachActionResult.failed)
        'not_applied': _cut(notAppliedList(outcome.notApplied), 240),
      if (result == CoachActionResult.failed)
        'error': _cut(errorMessage ?? 'Failed.', 120),
      'at': at.toUtc().toIso8601String(),
    };
  }

  /// Records [intent]'s outcome for the coach. [expectedOwner] is
  /// `HiveUserSession.currentOwnerFullId` captured BEFORE the action ran:
  /// with no session now the call is a silent no-op; with another owner it
  /// is refused (telemetry `coach_action_log_owner_changed`), so one
  /// account's action never lands in another account's box. Never throws.
  /// Calls are serialised (one read-modify-write at a time).
  static Future<void> record(
    ToolIntent intent, {
    required String? expectedOwner,
    bool success = false,
    Object? data,
    String? errorMessage,
    bool declined = false,
  }) {
    if (!records(intent.type)) return Future<void>.value();
    final run = _tail.then((_) => _record(intent,
        expectedOwner: expectedOwner,
        success: success,
        data: data,
        errorMessage: errorMessage,
        declined: declined));
    _tail = run.catchError((Object _) {});
    return run;
  }

  static Future<void> _record(
    ToolIntent intent, {
    required String? expectedOwner,
    required bool success,
    required Object? data,
    required String? errorMessage,
    required bool declined,
  }) async {
    try {
      final owner = HiveUserSession.currentOwnerFullId;
      if (owner == null) return;
      if (owner != expectedOwner) {
        unawaited(ErrorTelemetry.logEvent('coach_action_log_owner_changed',
            message: intent.type));
        return;
      }
      final at = now();
      final entry = entryFor(intent,
          at: at,
          success: success,
          data: data,
          errorMessage: errorMessage,
          declined: declined);
      // Fetched at record time, never cached: the guarded box asserts the
      // owner on every call.
      final box = HiveService.instance.coachBoxGuarded;
      final entries = <Map<String, dynamic>>[
        entry,
        for (final e in _decode(box.get(storeKey)))
          if (e['id'] != intent.id && _withinWindow(e, at)) e,
      ];
      while (entries.length > maxEntries) {
        entries.removeLast();
      }
      while (entries.length > 1 && jsonEncode(entries).length > maxChars) {
        entries.removeLast();
      }
      await box.put(storeKey, jsonEncode({'v': 1, 'entries': entries}));
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'coach_action_log_record'));
    }
  }

  /// OI-654: the stored `result` of the action of [intentId], or null (no
  /// entry, older than [window], or the box cannot be read). The standing record
  /// of a partly applied or no-change action once the card has left provider
  /// state (the settled chat line reads it). Only the six list-applying types are
  /// recorded, the last [maxEntries] of them.
  static String? storedResultOf(String intentId) {
    try {
      final t = now();
      for (final e in _decode(HiveService.instance.coachBoxGuarded
          .get(storeKey))) {
        if (e['id'] == intentId && _withinWindow(e, t)) {
          final r = e['result'];
          return r is String ? r : null;
        }
      }
    } catch (_) {}
    return null;
  }

  /// The entries the coach is told about: newest first, none older than
  /// [window], none at or before the user's last Clear conversation. Each
  /// carries `result`, `summary`, `at_ist`, `minutes_ago` and, when present,
  /// `shown`, `not_applied` and `error`. Empty when there are none or the box
  /// cannot be read.
  static List<Map<String, dynamic>> entriesForSnapshot() {
    try {
      final t = now();
      final cleared = CoachChatClear.clearedAt();
      final out = <Map<String, dynamic>>[];
      for (final e in _decode(HiveService.instance.coachBoxGuarded
          .get(storeKey))) {
        final at = DateTime.tryParse(e['at'] as String? ?? '');
        if (at == null || !_withinWindow(e, t)) continue;
        if (cleared != null && !at.isAfter(cleared)) continue;
        final minutes = t.difference(at).inMinutes;
        out.add(<String, dynamic>{
          'result': e['result'],
          'summary': e['summary'],
          if (e['shown'] != null) 'shown': e['shown'],
          if (e['not_applied'] != null) 'not_applied': e['not_applied'],
          if (e['error'] != null) 'error': e['error'],
          'at_ist': istDateTimeStr(at),
          'minutes_ago': minutes < 0 ? 0 : minutes,
        });
      }
      return out;
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  static bool _withinWindow(Map<String, dynamic> e, DateTime t) {
    final at = DateTime.tryParse(e['at'] as String? ?? '');
    if (at == null) return false;
    return t.difference(at) < window;
  }

  static List<Map<String, dynamic>> _decode(Object? raw) {
    if (raw is! String) return const <Map<String, dynamic>>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const <Map<String, dynamic>>[];
      final list = decoded['entries'];
      if (list is! List) return const <Map<String, dynamic>>[];
      return <Map<String, dynamic>>[
        for (final e in list)
          if (e is Map) Map<String, dynamic>.from(e),
      ];
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  static String _cut(String text, int maxRunes) {
    final runes = text.runes;
    if (runes.length <= maxRunes) return text;
    return String.fromCharCodes(runes.take(maxRunes));
  }

  @visibleForTesting
  static void resetForTests() {
    now = DateTime.now;
    _tail = Future<void>.value();
  }
}
