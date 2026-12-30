/// Which missed workout Home asked about, per IST week, and what the person
/// answered (first month 3a, plan
/// docs/plans/2026-12-29-first-month-3a-missed-card.md). On the phone first; the
/// cloud copy (`public.missed_workout_questions`) keeps a second phone or a
/// reinstall from asking twice.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/providers/auth_provider.dart' show AuthNotifier;
import '../utils/ist_date.dart';
import '../utils/pg_text.dart';
import 'day_swap/day_swap_rules.dart';
import 'deleted_account_watch.dart';
import 'error_telemetry.dart';
import 'hive_service.dart';
import 'hive_user_session.dart';
import 'supabase_service.dart';
import 'sync_service.dart';

/// The answers and outcomes the table takes.
abstract final class MissedAnswer {
  static const noTime = 'no_time';
  static const tooTired = 'too_tired';
  static const forgot = 'forgot';
  static const other = 'other';
  static const noGym = 'no_gym';
  static const sick = 'sick';
  static const hurt = 'hurt';
  static const closed = 'closed';
}

abstract final class MissedOutcome {
  static const moved = 'moved';
  static const tonight = 'tonight';
  static const notNow = 'not_now';
  static const done = 'done';
}

/// Code points, as the server counts them (a Hindi letter with its vowel sign
/// is two).
const int kMissedNoteLength = 200;

/// [text] as the server takes it: a row it refuses would lose the answer too.
String? missedNote(String? text) {
  if (text == null) return null;
  final clean = pgSafeText(text).trim();
  final cut = String.fromCharCodes(clean.runes.take(kMissedNoteLength)).trim();
  return cut.isEmpty ? null : cut;
}

@immutable
class MissedQuestionRecord {
  const MissedQuestionRecord({
    required this.missedOn,
    this.partOfDay,
    this.answer,
    this.note,
    this.outcome,
    this.sent = false,
  });

  /// The one missed day this week asks about (`YYYY-MM-DD`, IST).
  final String missedOn;

  /// `morning` or `evening`, asked only of a person without a usual time.
  final String? partOfDay;
  final String? answer;
  final String? note;

  /// Set once nothing more is to be shown.
  final String? outcome;

  /// The server holds exactly this.
  final bool sent;

  static String? _s(Object? v) => v is String && v.isNotEmpty ? v : null;

  static MissedQuestionRecord? parse(Object? raw) {
    if (raw is! Map) return null;
    final day = _s(raw['missed_on']);
    if (day == null || DateTime.tryParse(day) == null) return null;
    return MissedQuestionRecord(
      missedOn: day,
      partOfDay: _s(raw['part_of_day']),
      answer: _s(raw['answer']),
      note: _s(raw['note']),
      outcome: _s(raw['outcome']),
      sent: raw['sent'] == true,
    );
  }

  Map<String, dynamic> toMap() => {
        'missed_on': missedOn,
        'part_of_day': ?partOfDay,
        'answer': ?answer,
        'note': ?note,
        'outcome': ?outcome,
        if (sent) 'sent': true,
      };

  /// What the server [reply] makes of this record, by the rule of
  /// `record_missed_question`: its values stand, what it has not seen yet stays
  /// and is still to be sent.
  MissedQuestionRecord mergedWith(MissedQuestionRecord reply) {
    if (reply.missedOn != missedOn) {
      // The server only asked about its day: this one's answer takes the week.
      // Asked here and not answered, there is nothing to send yet.
      if (reply.answer == null && reply.outcome == null) {
        return _as(
            sent: answer == null && outcome == null,
            partOfDay: reply.partOfDay);
      }
      return reply._as(sent: true);
    }
    final sameAnswer = reply.answer == null || reply.answer == answer;
    final out = MissedQuestionRecord(
      missedOn: missedOn,
      partOfDay: reply.partOfDay ?? partOfDay,
      answer: reply.answer ?? answer,
      note: reply.answer == null ? note : reply.note,
      outcome: reply.outcome ?? (sameAnswer ? outcome : null),
    );
    return out._as(
        sent: out.answer == reply.answer &&
            out.outcome == reply.outcome &&
            out.partOfDay == reply.partOfDay);
  }

  MissedQuestionRecord _as({required bool sent, String? partOfDay}) =>
      MissedQuestionRecord(
        missedOn: missedOn,
        partOfDay: partOfDay ?? this.partOfDay,
        answer: answer,
        note: note,
        outcome: outcome,
        sent: sent,
      );
}

class MissedQuestionStore {
  MissedQuestionStore._();
  static final MissedQuestionStore instance = MissedQuestionStore._();

  /// In `workoutBox`, so it goes with the account's boxes. One JSON string: the
  /// walks that take every Map of the box do not see it.
  static const String key = 'missed_question';
  static const String killSwitch = 'disable_missed_question';

  /// The oldest week the server takes.
  static const int _keepDays = 35;
  static const Duration retryGap = Duration(seconds: 60);
  static const Duration _sendTimeout = Duration(seconds: 20);

  /// Goes up with every change, a server's reply included.
  final ValueNotifier<int> revision = ValueNotifier(0);

  Future<void>? _running;
  bool _again = false;
  bool _reported = false;
  bool _serverHasNoFunction = false;
  final Map<String, DateTime> _failedAt = {};

  @visibleForTesting
  void debugReset() {
    _running = null;
    _again = false;
    _reported = false;
    _serverHasNoFunction = false;
    _failedAt.clear();
  }

  static bool get enabled {
    try {
      return HiveService.instance.configBox.get(killSwitch) != true;
    } catch (_) {
      return true;
    }
  }

  // ── The phone ──────────────────────────────────────────────────

  Map<String, dynamic> _read() {
    try {
      final raw = HiveService.instance.workoutBox.get(key);
      final map = raw is String ? jsonDecode(raw) : null;
      if (map is Map<String, dynamic>) return map;
    } catch (_) {/* no session, or not readable: as if never asked */}
    return {};
  }

  Map<String, dynamic> _weeks(Map<String, dynamic> all) {
    final w = all['weeks'];
    return w is Map<String, dynamic> ? w : {};
  }

  /// The record of the week that starts on [monday], or null.
  MissedQuestionRecord? week(String monday) =>
      MissedQuestionRecord.parse(_weeks(_read())[monday]);

  /// `morning` or `evening`, as the person last answered in any week.
  String? get partOfDay => MissedQuestionRecord._s(_read()['part_of_day']);

  void _put(String monday, MissedQuestionRecord record) {
    final all = _read();
    final weeks = {..._weeks(all), monday: record.toMap()};
    final today = istTodayStr();
    final thisMonday = DaySwapRules.mondayOf(today);
    final oldest = DaySwapRules.addDays(today, -_keepDays);
    weeks.removeWhere((week, raw) =>
        week != thisMonday &&
        week != monday &&
        (raw is! Map || raw['sent'] == true || week.compareTo(oldest) < 0));
    final part = record.partOfDay ?? all['part_of_day'];
    // Readable at once: Hive fills the box before it writes the file.
    unawaited(HiveService.instance.workoutBox
        .put(key, jsonEncode({'part_of_day': ?part, 'weeks': weeks}))
        .catchError((Object e, StackTrace st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'missed_question_write'));
    }));
    revision.value++;
  }

  /// The question about [day] is on screen: it takes the week.
  void asked(String day) => _change(day, (r) => r);

  /// The question about [day] was opened from the welcome-back card: it takes
  /// its week from a day that was only asked about, as the server's
  /// `record_missed_question` does.
  void takeWeek(String day) {
    if (HiveUserSession.currentOwnerFullId == null) return;
    final monday = DaySwapRules.mondayOf(day);
    final had = week(monday);
    if (had != null &&
        (had.missedOn == day || had.answer != null || had.outcome != null)) {
      return;
    }
    _put(monday, MissedQuestionRecord(missedOn: day, partOfDay: had?.partOfDay));
    unawaited(sync());
  }

  void answerPartOfDay(String day, String part) => _change(
      day,
      (r) => MissedQuestionRecord(
          missedOn: day,
          partOfDay: part,
          answer: r.answer,
          note: r.note,
          outcome: r.outcome));

  /// The first answer stands.
  void answer(String day, String answer, {String? note, String? outcome}) =>
      _change(
          day,
          (r) => r.answer != null
              ? r
              : MissedQuestionRecord(
                  missedOn: day,
                  partOfDay: r.partOfDay,
                  answer: answer,
                  note: missedNote(note),
                  outcome: outcome));

  void finish(String day, String outcome) => _change(
      day,
      (r) => r.outcome != null
          ? r
          : MissedQuestionRecord(
              missedOn: day,
              partOfDay: r.partOfDay,
              answer: r.answer,
              note: r.note,
              outcome: outcome));

  void _change(
      String day, MissedQuestionRecord Function(MissedQuestionRecord) edit) {
    if (HiveUserSession.currentOwnerFullId == null) return;
    final monday = DaySwapRules.mondayOf(day);
    final had = week(monday);
    if (had != null && had.missedOn != day) return;
    final before = had ?? MissedQuestionRecord(missedOn: day);
    final after = edit(before);
    if (had != null && identical(after, before)) return;
    _put(monday, after);
    unawaited(sync());
  }

  // ── The cloud ──────────────────────────────────────────────────

  /// Sends what the server does not have. Never throws; nobody waits for it in
  /// the app (the future is for tests). A call during a run makes it go round
  /// again.
  Future<void> sync() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = _run();
  }

  Future<void> _run() async {
    await null; // `_running` is set before the end below can clear it
    try {
      do {
        _again = false;
        String? uid;
        try {
          uid = _liveUid();
          if (uid != null) await _sendAll(uid);
        } on PostgrestException catch (e, st) {
          if (e.code == 'PGRST202' || e.code == '404') {
            // Not on this server yet: quiet for the rest of this run.
            _serverHasNoFunction = true;
            continue;
          }
          _failed(uid, e, st);
        } catch (e, st) {
          _failed(uid, e, st);
        }
      } while (_again);
    } finally {
      _running = null;
    }
  }

  void _failed(String? uid, Object e, StackTrace st) {
    debugPrint('[MissedQuestionStore] $e');
    if (uid != null) _failedAt[uid] = nowWall();
    if (_reported) return;
    _reported = true;
    unawaited(
        ErrorTelemetry.recordNonFatal(e, st, reason: 'missed_question_send'));
  }

  /// Sign-out and account deletion wipe the boxes BEFORE they end the session,
  /// so the session alone does not say whose boxes are open.
  String? _liveUid() {
    if (AuthNotifier.signOutInProgress ||
        DeletedAccountWatch.ownDeletionRunning) {
      return null;
    }
    final uid = SupabaseService.instance.currentUser?.id;
    return uid != null && uid == HiveUserSession.currentOwnerFullId
        ? uid
        : null;
  }

  Future<void> _sendAll(String uid) async {
    if (_serverHasNoFunction || !enabled) return;
    final failed = _failedAt[uid];
    if (failed != null && nowWall().difference(failed).abs() < retryGap) {
      return;
    }
    final session = HiveUserSession.sessionOpenGeneration;
    for (final monday in _weeks(_read()).keys.toList()..sort()) {
      final record = week(monday);
      if (record == null || record.sent) continue;
      final bearer =
          await SyncService.instance.ownerBearerFor(uid).timeout(_sendTimeout);
      if (bearer == null) return;
      MissedQuestionRecord? reply;
      try {
        reply = MissedQuestionRecord.parse(await SupabaseService.instance.client
            .rpc('record_missed_question', params: {
              'p_week_start': monday,
              'p_missed_on': record.missedOn,
              'p_part_of_day': record.partOfDay,
              'p_answer': record.answer,
              'p_note': record.note,
              'p_outcome': record.outcome,
            })
            .setHeader('Authorization', bearer)
            .timeout(_sendTimeout));
        if (reply == null) throw StateError('record_missed_question: no row');
      } on PostgrestException catch (e) {
        // A row the server will never take (a wrong phone clock): stop sending.
        if (e.code != '22023' && e.code != '23514') rethrow;
      }
      // The boxes may be another account's by now.
      if (_liveUid() != uid ||
          HiveUserSession.sessionOpenGeneration != session) {
        return;
      }
      // Read again: the person may have answered during the send.
      final now = week(monday);
      if (now == null) continue;
      final merged = reply == null
          ? now._as(sent: true)
          : now.mergedWith(reply);
      // An answer given meanwhile asked for a round of its own.
      _put(monday, merged);
    }
  }
}
