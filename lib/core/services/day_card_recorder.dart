/// Tells the server what Home shows for the coming workout days: the name, the
/// minutes and the first exercise (`public.user_day_cards`, first month 2a-1,
/// plan docs/plans/2026-12-29-first-month-2a1-day-cards.md). The early workout
/// message says them, and only a phone that sends them gets that message.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_rules.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/providers/auth_provider.dart' show AuthNotifier;
import '../../shared/repositories/plan_engine/finisher_safety.dart';
import '../../shared/repositories/plan_engine/finisher_show_context.dart';
import '../../shared/repositories/plan_engine/session_estimate.dart';
import '../../shared/services/pro_phase_advance.dart' show phaseBuildRunningFor;
import '../utils/calendar_day_status.dart';
import '../utils/day_key.dart';
import '../utils/ist_date.dart';
import '../utils/pg_text.dart';
import 'deleted_account_watch.dart';
import 'error_telemetry.dart';
import 'hive_user_session.dart';
import 'supabase_service.dart';
import 'sync_flags.dart';
import 'sync_service.dart';
import 'workout_schedule_read_service.dart';

/// Today and the days after it that are sent.
const int kDayCardDays = 14;

/// The longest name sent. A cut workout name matches no stored day, so the
/// message then leaves its sentence out.
const int kDayCardNameLength = 80;

/// The days from [today] (an IST midnight) on that Home draws as a workout to
/// do: `{date: {w: name, m: minutes, x: first exercise}}`. [rowFor] is
/// `WorkoutScheduleReadService.getScheduleForDate`.
Map<String, dynamic> dayCardsOf(
  Map<String, dynamic>? Function(DateTime date) rowFor,
  DateTime today,
  FinisherShowContext context,
) {
  final out = <String, dynamic>{};
  for (var i = 0; i < kDayCardDays; i++) {
    final date = DateTime(today.year, today.month, today.day + i);
    final row = rowFor(date);
    if (row == null ||
        isSickRow(row) ||
        calendarDayStatusOf(row, isPast: false, isToday: i == 0) !=
            CalendarDayStatus.planned) {
      continue;
    }
    final name = _text(row['workout_name']);
    if (name == null) continue;
    final minutes = homeShownMinutes(row, context);
    final first = _firstExercise(row['exercises']);
    out[dayKeyOf(date)] = {
      'w': name,
      if (minutes >= 1 && minutes <= 300) 'm': minutes,
      'x': ?first,
    };
  }
  return out;
}

String? _firstExercise(Object? exercises) {
  if (exercises is! List) return null;
  for (final e in exercises) {
    if (e is Map) return _text(e['exercise_name'] ?? e['name']);
  }
  return null;
}

/// Control characters go too: the table counts each as six bytes.
String? _text(Object? raw) {
  if (raw is! String) return null;
  final clean = pgSafeText(raw).replaceAll(RegExp(r'[\x00-\x1f]'), ' ');
  return clean.trim().isEmpty ? null : cutText(clean, kDayCardNameLength);
}

class DayCardRecorder {
  DayCardRecorder._();
  static final DayCardRecorder instance = DayCardRecorder._();

  /// After a failed send, that account is not tried again for this long.
  static const Duration retryGap = Duration(seconds: 60);
  static const Duration _sendTimeout = Duration(seconds: 20);

  Future<void>? _running;
  bool _again = false;
  bool _reported = false;
  bool _serverHasNoFunction = false;
  final Map<String, DateTime> _failedAt = {};

  /// What the server confirmed, and in which opening of the account's boxes
  /// (`HiveUserSession.sessionOpenGeneration`). Not stored: every start and
  /// every sign-in sends once, so what another phone sent is replaced.
  ({int session, String text})? _sent;

  /// The opening of the boxes in which onboarding made the plan.
  int? _planMadeIn;

  @visibleForTesting
  void debugReset() {
    _running = null;
    _again = false;
    _reported = false;
    _serverHasNoFunction = false;
    _failedAt.clear();
    _sent = null;
    _planMadeIn = null;
    debugIsWeb = kIsWeb;
  }

  @visibleForTesting
  bool debugIsWeb = kIsWeb;

  /// Something may have changed. Never throws; nobody waits for it in the app
  /// (the future is for tests). A call during a run makes it go round again.
  Future<void> refresh() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = _run();
  }

  /// Onboarding just made this account's plan on this phone. Its restore was
  /// cancelled, so nothing else says before the next start that the plan here
  /// is whole.
  void planMadeHere() => _planMadeIn = HiveUserSession.sessionOpenGeneration;

  /// The plan on this phone is this account's and whole: this run's restore
  /// came back, or onboarding made it here. While the session and the open
  /// boxes are of two accounts the boxes answer nothing, and no profile means
  /// nothing is sent.
  bool get _planIsWhole =>
      SyncService.instance.restoreSettledForCurrentUser ||
      _planMadeIn == HiveUserSession.sessionOpenGeneration;

  Future<void> _run() async {
    await null; // `_running` is set before the end below can clear it
    try {
      do {
        _again = false;
        String? uid;
        try {
          uid = _liveUid();
          if (uid != null) await _once(uid);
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
      // In one step with the last look at `_again`: no call falls in between.
      _running = null;
    }
  }

  /// One report per run of the app: a phone with no signal fails often.
  void _failed(String? uid, Object e, StackTrace st) {
    debugPrint('[DayCardRecorder] $e');
    if (uid != null) _failedAt[uid] = nowWall();
    if (_reported) return;
    _reported = true;
    unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'day_cards_send'));
  }

  /// The account this may speak for, or null. Sign-out and account deletion
  /// wipe the boxes BEFORE they end the session, so the session alone does not
  /// say.
  String? _liveUid() {
    if (AuthNotifier.signOutInProgress ||
        DeletedAccountWatch.ownDeletionRunning) {
      return null;
    }
    return SupabaseService.instance.currentUser?.id;
  }

  Future<void> _once(String uid) async {
    if (debugIsWeb || _serverHasNoFunction || !SyncFlags.dayCardsEnabled) {
      return;
    }
    // An old copy of the plan is not sent over what another phone sent, nor a
    // phase that is half written.
    if (!_planIsWhole || phaseBuildRunningFor(uid)) return;
    final failed = _failedAt[uid];
    if (failed != null && nowWall().difference(failed).abs() < retryGap) {
      return;
    }
    // Not `read()`: an unread profile counts as every injury there, which
    // would shorten the days.
    final context = FinisherShowContextReader.tryRead();
    if (context == null) return;
    final days = dayCardsOf(WorkoutScheduleReadService.instance.getScheduleForDate,
        istMidnight(nowWall()), context);
    final text = jsonEncode(days);
    final now = (session: HiveUserSession.sessionOpenGeneration, text: text);
    if (_sent == now) return;

    // Bound to this account: null once the session is somebody else's, and the
    // header keeps a later switch from giving them these days.
    final bearer =
        await SyncService.instance.ownerBearerFor(uid).timeout(_sendTimeout);
    if (bearer == null || _liveUid() != uid) return;
    final reply = await SupabaseService.instance.client
        .rpc('record_day_cards', params: {'p_days': days})
        .setHeader('Authorization', bearer)
        .timeout(_sendTimeout);
    if (reply != true) throw StateError('record_day_cards said $reply');
    _sent = now;
  }
}
