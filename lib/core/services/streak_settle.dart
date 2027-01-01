// lib/core/services/streak_settle.dart
//
// OI-674 (plan docs/plans/streak-freeze-spend-integrity.md 2.3-2.6): the
// server decides every streak-freeze spend, weekly credit, refund, first-PRO
// grant, lapse clamp and gap reset (`settle_streak_freezes`). A device only
// ASKS: it sends the missed days its own read-only streak walk found and
// caches the answer. Nothing here spends, credits or refunds.
//
// Ref-free (rollover, restore heal, completion bookkeeping, subscription
// writes and the resume hook all reach it without a WidgetRef).
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../features/train/repositories/workout_repository.dart';
import '../utils/ist_date.dart';
import 'error_telemetry.dart';
import 'hive_service.dart';
import 'unfinished_workout_store.dart';
import 'hive_user_session.dart';
import 'streak_progress_service.dart';
import 'supabase_service.dart';
import 'sync/sync_skip_index.dart';
import 'sync_flags.dart';
import 'sync_service.dart';

/// One missed day the device asks the server about.
@immutable
class SettleCandidate {
  const SettleCandidate({required this.date, required this.localNewer});

  /// IST `YYYY-MM-DD`.
  final String date;

  /// This device holds a change of the day's row the cloud has not confirmed.
  final bool localNewer;

  Map<String, dynamic> toJson() =>
      <String, dynamic>{'d': date, 'local_newer': localNewer};

  String get token => localNewer ? '$date!' : date;
}

/// How one run ended.
enum SettleOutcome { ok, unknown, clockMismatch, disabled, failed, dropped }

class StreakSettle {
  StreakSettle._();
  static final StreakSettle instance = StreakSettle._();

  /// The function refuses more.
  static const int maxCandidates = 60;

  /// An `ok` answer older than this is asked again at the next trigger even
  /// when nothing changed locally: another device's completion or swap changes
  /// nothing here, and this is what brings its refund.
  static const Duration staleAfter = Duration(minutes: 10);

  /// A visible app asks this often (wired by `DayRolloverObserver`).
  static const Duration tickEvery = Duration(minutes: 15);

  /// Waits after a run that did not end `ok` (the last one repeats).
  static const List<Duration> retryLadder = <Duration>[
    Duration(seconds: 20),
    Duration(minutes: 1),
    Duration(minutes: 5),
    Duration(minutes: 15),
  ];

  /// The wait after an `unknown` verdict (the plan push it fired has to land).
  static const Duration unknownRetry = Duration(minutes: 15);

  static const Duration rpcTimeout = Duration(seconds: 15);

  /// At most this many back-to-back runs for one request (each adopted answer
  /// can reveal older missed days the walk could not reach before).
  static const int maxRunsPerRequest = 5;

  /// userBox key (user-scoped, local only): `{digest, owed, ok_at_ms,
  /// not_workout: {date: row fingerprint}, gap_owed}`.
  static const String stateKey = 'streak_settle_state';

  // ── mode ──

  bool _serverDisabled = false;

  /// True when this device defers to the server: the device switch
  /// `disable_server_freeze_settle` is not set, no dev simulation is running,
  /// and the server has not answered `disabled` in this session.
  static bool get serverMode =>
      SyncFlags.serverFreezeSettleEnabled &&
      !SyncService.pausedForSimulation &&
      !instance._serverDisabled;

  // ── seams (tests) ──

  /// The one network call. Null = the real RPC.
  @visibleForTesting
  Future<Object?> Function(Map<String, dynamic> params)? rpcForTests;

  @visibleForTesting
  int Function() nowMs = _realNowMs;
  static int _realNowMs() => DateTime.now().millisecondsSinceEpoch;

  /// Null = the real plan push.
  @visibleForTesting
  Future<void> Function()? planPushForTests;

  /// Null = the app lifecycle (no binding state yet reads as visible).
  @visibleForTesting
  bool Function()? visibleForTests;

  /// Null = real timers.
  @visibleForTesting
  Timer Function(Duration wait, void Function() fire)? timerForTests;

  /// Null = the real token refresh (only when no [rpcForTests] is set). When
  /// set, it runs INSTEAD of the real refresh, so a test sees the step.
  @visibleForTesting
  Future<void> Function()? freshTokenForTests;

  /// Completes when the run loop that is in flight (if any) has ended.
  @visibleForTesting
  Future<void> get idle => _loopDone ?? Future<void>.value();

  @visibleForTesting
  SettleOutcome? lastOutcome;

  // ── session state ──

  bool _running = false;

  /// Bumped by [resetForUser]: a run started before it belongs to the previous
  /// user or session, so it may neither adopt an answer nor clear [_running].
  int _gen = 0;
  bool _again = false;
  String _againTrigger = 'again';
  Future<void>? _loopDone;
  Timer? _retry;
  int _failures = 0;
  String? _reportedOutcome;
  String? _planPushedForDigest;

  /// Forgets everything that belongs to the previous user or session. Called
  /// from `SyncService._onUserChanged` and by tests.
  void resetForUser() {
    _retry?.cancel();
    _retry = null;
    _failures = 0;
    // Detach a run that is still out: its answer is dropped (generation), and
    // the next user's first request starts its own run at once instead of
    // being folded into a run that will end without looking at it.
    _gen++;
    _running = false;
    _again = false;
    _serverDisabled = false;
    _reportedOutcome = null;
    _planPushedForDigest = null;
    lastOutcome = null;
  }

  @visibleForTesting
  void resetForTests() {
    resetForUser();
    _running = false;
    _loopDone = null;
    rpcForTests = null;
    planPushForTests = null;
    visibleForTests = null;
    timerForTests = null;
    freshTokenForTests = null;
    nowMs = _realNowMs;
  }

  // ── local state ──

  Map<String, dynamic> _readState() {
    try {
      final raw = HiveService.instance.userBox.get(stateKey);
      if (raw is Map) return Map<String, dynamic>.from(raw);
    } catch (_) {}
    return <String, dynamic>{};
  }

  void _writeState(Map<String, dynamic> state) {
    try {
      unawaited(HiveService.instance.userBox
          .put(stateKey, state)
          .catchError((Object e, StackTrace st) {
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'streak_settle_state_write'));
      }));
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'streak_settle_state_write'));
    }
  }

  /// The days the server answered `not_workout` for: date -> the fingerprint
  /// the LOCAL row had at the answer. The streak walk hides such a day only
  /// while its row still has that fingerprint. Never throws.
  Map<String, String> notWorkoutDates() {
    final raw = _readState()['not_workout'];
    if (raw is! Map) return const <String, String>{};
    return <String, String>{
      for (final e in raw.entries)
        if (e.key is String && e.value is String)
          e.key as String: e.value as String,
    };
  }

  /// The fingerprint of one local schedule row (key order ignored).
  static String rowFingerprint(Object? row) => SyncFingerprint.of(row);

  /// Remembers that the freezes must be zeroed for the gap decided on
  /// [istDate], until an answer acknowledges it. A later date replaces an
  /// earlier one. Then asks.
  void noteGapReset(String istDate) {
    try {
      final state = _readState();
      final held = state['gap_owed'];
      if (held is! String || held.compareTo(istDate) < 0) {
        state['gap_owed'] = istDate;
        _writeState(state);
      }
    } catch (e, st) {
      unawaited(
          ErrorTelemetry.recordNonFatal(e, st, reason: 'streak_settle_gap'));
    }
    request('gap_reset');
  }

  /// The gap date still to be acknowledged, or null.
  String? get gapOwed {
    final v = _readState()['gap_owed'];
    return v is String ? v : null;
  }

  // ── digest ──

  /// What a run would send, as one comparable string: IST today, the
  /// candidates with their flags, whether the cached stamp is before this IST
  /// Monday (a credit is due), and the gap date owed.
  @visibleForTesting
  String digestOf(List<SettleCandidate> candidates) {
    final today = istTodayStr();
    final stamp = _cachedStamp();
    final creditDue =
        stamp == null || stamp.compareTo(istMondayKey(nowWall())) < 0;
    return '$today|${candidates.map((c) => c.token).join(',')}'
        '|${creditDue ? 'due' : 'credited'}|${gapOwed ?? ''}'
        '|${_rescueOwed().join(',')}'
        '|${historyReady ? '' : 'unready'}';
  }

  /// Spent days this device rescued and the server has not refunded yet.
  List<String> _rescueOwed() {
    try {
      final p = HiveService.instance.userBox.get('progress');
      final used = p is Map ? p['streak_freeze_used_dates'] : null;
      if (used is! List) return const <String>[];
      return StreakProgressService.rescueRefundsOwed(
          [for (final e in used) e.toString()]);
    } catch (_) {
      return const <String>[];
    }
  }

  String? _cachedStamp() {
    try {
      final p = HiveService.instance.userBox.get('progress');
      final v = p is Map ? p['streak_freezes_last_refill'] : null;
      return v is String ? v : null;
    } catch (_) {
      return null;
    }
  }

  /// What a run may send: the walk's fresh misses, or nothing while the
  /// device's history is not ready (see [historyReady]).
  List<SettleCandidate> _candidates() => historyReady
      ? WorkoutRepository.instance.settleCandidates()
      : const <SettleCandidate>[];

  // ── request ──

  bool _guardsPass(String owner, int gen) =>
      gen == _gen &&
      serverMode &&
      HiveUserSession.currentOwnerFullId == owner &&
      !SyncService.instance.ownerChangedSince(owner);

  /// The restore for this account has settled (the gate of the streak reckon,
  /// `reckonStreakDecayAndPersist`). Before it, this device may hold none of
  /// last week's rows, so it sends NO candidates and says so
  /// (`p_history_ready: false`): the server then judges no day and gives no
  /// weekly credit (a credit stamped now would put a miss of last week, sent
  /// after the restore, beyond the stamp for good: settle, THEN credit,
  /// a7d2e6), and still does what needs no device history: the first-PRO
  /// grant, the lapse clamp, the refunds, the gap reset. The flag is part of
  /// the digest, so the first request after the marker is set runs in full.
  ///
  /// Not ready either while a workout of an earlier day can still be finished
  /// ([UnfinishedWorkoutStore.heldDay]): that day is not judged, and Monday's
  /// credit waits with it (a Sunday judged after the credit is unfundable).
  @visibleForTesting
  static bool get historyReady =>
      (SyncFlags.streakReckonUserGateEnabled
          ? SyncService.instance.restoreSettledForCurrentUser
          : SyncService.instance.restoreCompletedTick.value > 0) &&
      UnfinishedWorkoutStore.heldDay() == null;

  /// Asks the server when something is owed or the last answer is stale.
  /// Fire-and-forget; never throws. One run at a time: a request during a run
  /// makes ONE more check follow it.
  void request(String trigger) {
    try {
      if (!serverMode) return;
      final owner = HiveUserSession.currentOwnerFullId;
      if (owner == null) return;
      if (SyncService.instance.ownerChangedSince(owner)) return;
      if (_running) {
        // An always-run trigger waiting for the run to end is not replaced
        // by a later ordinary one (which may not be due on the fresh answer).
        if (!(_again && _alwaysRun.contains(_againTrigger))) {
          _againTrigger = trigger;
        }
        _again = true;
        return;
      }
      if (!_due(trigger)) return;
      _running = true;
      final done = _loop(owner, trigger, _gen);
      _loopDone = done;
      unawaited(done);
    } catch (e, st) {
      _running = false;
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'streak_settle_request'));
    }
  }

  /// A restore merged the cloud's progress row into the cache: when that
  /// changed a freeze key, the cache now holds the row as it was FETCHED (a
  /// newer answer adopted during the fetch is overwritten), so ask again.
  /// Only the freeze keys count; any other progress key changing asks nothing.
  void requestIfRestoreReplaced(
      Map<String, dynamic> before, Map<String, dynamic> after) {
    final freeze = <String, dynamic>{
      for (final k in StreakProgressService.freezeCacheKeys)
        if (after.containsKey(k)) k: after[k],
    };
    if (StreakProgressService.freezeKeysDiffer(before, freeze)) {
      request('restore');
    }
  }

  /// A visible app's periodic ask.
  void tick() {
    final visible = visibleForTests?.call() ?? _appVisible();
    if (!visible) return;
    request('tick');
  }

  static bool _appVisible() {
    try {
      final s = WidgetsBinding.instance.lifecycleState;
      return s == null || s == AppLifecycleState.resumed;
    } catch (_) {
      return true;
    }
  }

  bool _forced(String trigger) => trigger == 'retry' || trigger == 'resume';

  /// Triggers whose cause lives on the SERVER (a subscription row, a lapse),
  /// so nothing local changes: they run even on a fresh answer.
  /// `restore`: a restore may have written an OLDER cloud row over a newer
  /// answer (its fetch is an await), and a call sent before the restore
  /// settled judged no day and gave no credit; only a new answer repairs both.
  static const Set<String> _alwaysRun = <String>{
    'retry',
    'pro_grant',
    'lapse',
    'restore',
  };

  /// Run when what would be sent changed; or when the last run did not end
  /// `ok` and no retry is already waiting (a forced trigger does not wait);
  /// or when the last `ok` answer is stale.
  bool _due(String trigger) {
    if (_alwaysRun.contains(trigger)) return true;
    final state = _readState();
    final digest = digestOf(_candidates());
    if (state['digest'] != digest) return true;
    if (state['owed'] == true) {
      return _forced(trigger) || !(_retry?.isActive ?? false);
    }
    final okAt = state['ok_at_ms'];
    if (okAt is! num) return true;
    final age = nowMs() - okAt.toInt();
    return age < 0 || age >= staleAfter.inMilliseconds;
  }

  Future<void> _loop(String owner, String trigger, int gen) async {
    try {
      var t = trigger;
      var unfinished = false;
      for (var n = 0; n < maxRunsPerRequest; n++) {
        _again = false;
        final more = await _runOnce(owner, t, gen);
        if (!_guardsPass(owner, gen)) return;
        unfinished = more || _again;
        if (!unfinished) break;
        t = _again ? _againTrigger : 'follow';
        if (!more && !_due(t)) {
          unfinished = false;
          break;
        }
      }
      if (unfinished) {
        // The run limit ended the chain with something still to ask (dates the
        // last answer revealed, or a request that arrived during it). The
        // stored digest already covers them, so nothing else would ask before
        // the stale bound: stay owed and ask again on the ladder's first step.
        final state = _readState();
        state['owed'] = true;
        _writeState(state);
        _armRetry(retryLadder.first);
      }
    } catch (e, st) {
      unawaited(
          ErrorTelemetry.recordNonFatal(e, st, reason: 'streak_settle_run'));
    } finally {
      // A run detached by [resetForUser] leaves the new session's flags alone.
      if (gen == _gen) {
        _running = false;
        _again = false;
      }
    }
  }

  // ── one run ──

  /// Returns true when the adopted answer revealed something the server has
  /// not judged yet (another run should follow at once).
  Future<bool> _runOnce(String owner, String trigger, int gen) async {
    if (!_guardsPass(owner, gen)) return false;

    try {
      final freshToken = freshTokenForTests;
      if (freshToken != null) {
        await freshToken();
      } else if (rpcForTests == null) {
        await SupabaseService.instance.ensureFreshToken();
      }
    } catch (_) {
      // The call below fails on its own if there is no usable token.
    }
    if (!_guardsPass(owner, gen)) return false;

    // Everything sent is read in one synchronous step.
    final ready = historyReady;
    final sent = _candidates();
    final sentDigest = digestOf(sent);
    final gap = gapOwed;
    final params = <String, dynamic>{
      'p_client_ist_date': istTodayStr(),
      'p_candidates': [for (final c in sent) c.toJson()],
      'p_gap_start': gap,
      'p_history_ready': ready,
    };

    Object? answer;
    try {
      final call = rpcForTests ?? _realRpc;
      answer = await call(params).timeout(rpcTimeout);
    } catch (e) {
      if (!_guardsPass(owner, gen)) return false;
      // The server may have applied this call although its answer never
      // arrived (a timeout): the dates are remembered so the notice of a spend
      // made by THIS call still shows when a later row carries it.
      _notOk(SettleOutcome.failed, trigger, sentDigest,
          unanswered: [for (final c in sent) c.date],
          detail: e is PostgrestException
              ? 'PostgrestException code=${e.code}'
              : e.runtimeType.toString());
      return false;
    }

    // After the answer: the owner and the session must be the ones that
    // asked, and the server must still be the one that decides (a switch
    // flipped or a simulation started while the call was out: the old bodies
    // own the cache now, the answer is not written over it).
    if (!_guardsPass(owner, gen)) {
      if (gen == _gen) lastOutcome = SettleOutcome.dropped;
      return false;
    }
    if (answer is! Map) {
      _notOk(SettleOutcome.failed, trigger, sentDigest, detail: 'shape');
      return false;
    }
    final status = answer['status'];
    if (status == 'disabled') {
      _serverDisabled = true;
      _retry?.cancel();
      _retry = null;
      _report(SettleOutcome.disabled, trigger);
      // The old bodies own the freezes for the rest of this session; run the
      // rollover's two steps once so this trigger is not lost.
      scheduleMicrotask(_runOldBodiesOnce);
      return false;
    }
    if (status == 'clock_mismatch') {
      _notOk(SettleOutcome.clockMismatch, trigger, sentDigest,
          detail: 'server=${answer['server_ist_date']}');
      return false;
    }
    if (status != 'ok' || answer['row'] is! Map) {
      _notOk(SettleOutcome.failed, trigger, sentDigest, detail: 'status');
      return false;
    }

    return _adopt(owner, gen, trigger, answer, sent, sentDigest, gap);
  }

  Future<Object?> _realRpc(Map<String, dynamic> params) =>
      SupabaseService.instance.client
          .rpc('settle_streak_freezes', params: params)
          .retry(enabled: false);

  void _runOldBodiesOnce() {
    try {
      StreakProgressService.instance.refillIfNewWeek();
      WorkoutRepository.instance.reckonStreakDecayAndPersist();
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'streak_settle_old_bodies'));
    }
  }

  static List<String> _strings(Object? raw) =>
      raw is List ? [for (final e in raw) e.toString()] : const <String>[];

  Future<bool> _adopt(
    String owner,
    int gen,
    String trigger,
    Map<dynamic, dynamic> answer,
    List<SettleCandidate> sent,
    String sentDigest,
    String? gapSent,
  ) async {
    final row = answer['row'] as Map;
    final spent = _strings(answer['spent_now']);
    final refunded = _strings(answer['refunded_now']);

    // 1. The cache (synchronous). The notice counts this call's spends, plus
    //    a spend of an earlier call of THIS device whose answer was lost: a
    //    date that call sent, that the ledger now holds and the cache did not.
    //    (Never a bare ledger difference: that would announce another
    //    device's spends here.)
    final lost = lostSpends(
      unanswered: _readState()['unanswered'],
      cachedLedger: _cachedLedger(),
      answerLedger: row['used_dates'],
      spentNow: spent,
    );
    StreakProgressService.instance.adoptServerRow(
      StreakProgressService.cloudRowOfSettleAnswer(row),
      spentNow: spent.length + lost,
      refundedNow: refunded.length,
    );

    // 2. Verdicts.
    final verdicts = <String, String>{};
    final rawVerdicts = answer['verdicts'];
    if (rawVerdicts is List) {
      for (final v in rawVerdicts) {
        if (v is Map && v['d'] is String && v['verdict'] is String) {
          verdicts[v['d'] as String] = v['verdict'] as String;
        }
      }
    }
    final state = _readState();
    final notWorkoutBefore = notWorkoutDates();
    final notWorkout = Map<String, String>.from(notWorkoutBefore);
    final horizon =
        istDateStr(nowWall().subtract(const Duration(days: 365)));
    notWorkout.removeWhere((d, _) => d.compareTo(horizon) < 0);
    var hasUnknown = false;
    for (final e in verdicts.entries) {
      if (e.value == 'not_workout') {
        final local = HiveService.instance.workoutBox.get('schedule_${e.key}');
        if (local != null) notWorkout[e.key] = rowFingerprint(local);
      } else {
        notWorkout.remove(e.key);
        if (e.value == 'unknown' || e.value == 'after_unknown') {
          hasUnknown = true;
        }
      }
    }
    state['not_workout'] = notWorkout;

    // 3. The gap date, once the server holds it.
    final ackGap = row['last_gap_reset'];
    final heldGap = state['gap_owed'];
    if (heldGap is String &&
        ackGap is String &&
        ackGap.compareTo(heldGap) >= 0) {
      state.remove('gap_owed');
    }
    state.remove('unanswered');
    _writeState(state);

    // 4. Completions the cloud holds and this device did not: through the
    //    restore's own writer (owner checked before each put).
    final completions = answer['completions'];
    var wroteCompletions = false;
    if (completions is List && completions.isNotEmpty) {
      wroteCompletions = await SyncService.instance
          .applySettledCompletions(owner, completions);
      if (!_guardsPass(owner, gen)) return false;
    }

    // 5. What would be sent NOW. A date or flag the server has not seen yet
    //    (the adopted stock let the walk reach further back) asks again.
    final nowCandidates = _candidates();
    final nowDigest = digestOf(nowCandidates);
    final sentTokens = {for (final c in sent) c.token};
    final gapNow = gapOwed;
    final revealed = nowCandidates.any((c) => !sentTokens.contains(c.token)) ||
        // A gap decided while the call was out was not in it.
        (gapNow != null && gapNow != gapSent);

    final fresh = _readState();
    if (hasUnknown) {
      // The cloud lacks this device's newer copy of a week: push the plan
      // once per digest and stay owed; nothing was spent for those days.
      fresh['digest'] = nowDigest;
      fresh['owed'] = true;
      _writeState(fresh);
      if (_planPushedForDigest != sentDigest) {
        _planPushedForDigest = sentDigest;
        final push = planPushForTests ??
            SyncService.instance.pushWorkoutPlanForSyncDomain;
        unawaited(push().catchError((Object e, StackTrace st) {
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'streak_settle_plan_push'));
        }));
      }
      _armRetry(unknownRetry);
      _report(SettleOutcome.unknown, trigger);
    } else if (_rescueOwed().isNotEmpty) {
      // A rescued day's refund has not come yet: the cloud does not hold the
      // rescued row (its plan push is still on the way) or the count is at the
      // cap. Ask again on the ladder; nothing is lost meanwhile.
      fresh['digest'] = nowDigest;
      fresh['owed'] = true;
      fresh['ok_at_ms'] = nowMs();
      _writeState(fresh);
      final wait = retryLadder[_failures < retryLadder.length
          ? _failures
          : retryLadder.length - 1];
      _failures++;
      _armRetry(wait);
      _report(SettleOutcome.ok, trigger);
    } else {
      fresh['digest'] = nowDigest;
      fresh['owed'] = false;
      fresh['ok_at_ms'] = nowMs();
      _writeState(fresh);
      _failures = 0;
      _retry?.cancel();
      _retry = null;
      _report(SettleOutcome.ok, trigger);
    }

    // The freeze keys bump the tick inside adoptServerRow; here only what
    // else the walk reads (the not-workout memory, a completion written).
    if (wroteCompletions || !_sameMap(notWorkoutBefore, notWorkout)) {
      StreakProgressService.instance.freezeCacheTick.value++;
    }
    if (wroteCompletions) SyncService.instance.bumpRestoreCompleted();
    return revealed && !hasUnknown;
  }

  List<String> _cachedLedger() {
    try {
      final p = HiveService.instance.userBox.get('progress');
      final used = p is Map ? p['streak_freeze_used_dates'] : null;
      return used is List ? [for (final e in used) e.toString()] : const [];
    } catch (_) {
      return const <String>[];
    }
  }

  /// How many dates of [unanswered] (sent by a call of this device that got no
  /// answer) the answer's ledger holds as a plain spend that the cache did not
  /// hold and this answer's own `spent_now` does not name. An estimate: when
  /// ANOTHER device spent the same date between the lost call and this answer,
  /// the notice counts it as this device's (the user sees one notice for a
  /// freeze that was really used; never a wrong count of stock).
  @visibleForTesting
  static int lostSpends({
    required Object? unanswered,
    required List<String> cachedLedger,
    required Object? answerLedger,
    required List<String> spentNow,
  }) {
    if (unanswered is! List || answerLedger is! List) return 0;
    final now = {for (final e in answerLedger) e.toString()};
    final had = cachedLedger.toSet();
    final named = spentNow.toSet();
    return {for (final e in unanswered) e.toString()}
        .where((d) => now.contains(d) && !had.contains(d) && !named.contains(d))
        .length;
  }

  static bool _sameMap(Map<String, String> a, Map<String, String> b) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (b[e.key] != e.value) return false;
    }
    return true;
  }

  // ── not ok ──

  void _notOk(SettleOutcome outcome, String trigger, String sentDigest,
      {String? detail, List<String> unanswered = const <String>[]}) {
    final state = _readState();
    state['digest'] = sentDigest;
    state['owed'] = true;
    if (unanswered.isNotEmpty) {
      final held = state['unanswered'];
      state['unanswered'] = <String>{
        if (held is List)
          for (final e in held) e.toString(),
        ...unanswered,
      }.toList();
    }
    _writeState(state);
    final wait = retryLadder[
        _failures < retryLadder.length ? _failures : retryLadder.length - 1];
    _failures++;
    _armRetry(wait);
    _report(outcome, trigger, detail: detail);
  }

  void _armRetry(Duration wait) {
    _retry?.cancel();
    void fire() => request('retry');
    _retry = timerForTests?.call(wait, fire) ?? Timer(wait, fire);
  }

  /// One LOW event per outcome CHANGE.
  void _report(SettleOutcome outcome, String trigger, {String? detail}) {
    lastOutcome = outcome;
    final name = outcome.name;
    if (_reportedOutcome == name) return;
    _reportedOutcome = name;
    unawaited(ErrorTelemetry.logEvent(
      'streak_settle',
      message: 'outcome=$name trigger=$trigger'
          '${detail == null ? '' : ' detail=$detail'}',
    ));
  }
}
