// lib/core/services/day_swap/day_swap_allowance.dart
//
// The weekly day-swap allowance (spec §5.3). A phone copy per IST week
// lives in the user-scoped Hive key `day_swap_allowance`; after each swap a
// background call to `consume-day-swap` (the ONE call site of quota key
// `day_swap`) corrects it. The phone enforces offline; the server count
// wins when online; no answer keeps the phone copy (fail open) and nothing
// retries — a retry after an ambiguous failure could double-count, and one
// uncounted swap is the accepted cost.
//
// OI-287 (diagnose 1e852c): the phone copy is per device and a sign-out wipes
// it, so a second device (or the same one after signing in again) showed the
// full allowance. [refreshFromServer] reads the account's counts through the
// function's READ mode (nothing spent) on every launch restore, sign-in
// restore and app resume. The server count wins in both directions.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;

import '../error_telemetry.dart';
import '../hive_service.dart';
import '../hive_user_session.dart';
import '../supabase_service.dart';
import '../sync_flags.dart';
import '../../utils/ist_date.dart';
import 'day_swap_result.dart';
import 'day_swap_rules.dart';

class DaySwapAllowance {
  DaySwapAllowance._();
  static final DaySwapAllowance instance = DaySwapAllowance._();

  /// userBox key: `{ '<IST Monday>': {used, limit?, pro?, server_seen_at_ms?} }`.
  /// `limit` / `pro` / `server_seen_at_ms` come ONLY from a server reply.
  /// `pro` is the tier the limit belongs to: the SERVER's when the reply
  /// carries it (both modes do since OI-287), else the caller's.
  static const String hiveKey = 'day_swap_allowance';
  static const int freeLimit = 1;
  static const int proLimit = 3;

  /// Bumped after every write, so `daySwapAllowanceProvider` refreshes when
  /// a server reply lands in the background.
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// Test seam: replaces the `consume-day-swap` call. Return the decoded
  /// reply, or null for "no answer".
  @visibleForTesting
  static Future<Map<String, dynamic>?> Function(String weekStart)?
      debugConsumeForTests;

  /// The last background consume, so a test can await it.
  @visibleForTesting
  Future<void>? lastConsumeForTests;

  DayAllowance current(String weekStart, {required bool isPro}) {
    final builtIn = isPro ? proLimit : freeLimit;
    final entry = _readAll(HiveService.instance.userBox)[weekStart];
    if (entry is! Map) {
      return DayAllowance(weekStart: weekStart, used: 0, limit: builtIn);
    }
    final used = (entry['used'] as num?)?.toInt() ?? 0;
    final stored = (entry['limit'] as num?)?.toInt();
    // A server limit applies only to the tier it was seen under: after an
    // upgrade or downgrade the built-in limit stands until the next reply.
    final limit = stored != null && stored > 0 && (entry['pro'] == true) == isPro
        ? stored
        : builtIn;
    return DayAllowance(
        weekStart: weekStart, used: used < 0 ? 0 : used, limit: limit);
  }

  /// Counts one SUCCESSFUL swap: +1 on the phone now, then the server call
  /// in the background (spec §5.3 "After a successful write").
  Future<DayAllowance> recordSwap(String weekStart,
      {required bool isPro}) async {
    final box = HiveService.instance.userBox;
    // A read in flight was sent before this swap: its answer is older than
    // the count this swap makes, and must not land (see refreshFromServer).
    _mutationGen++;
    final before = current(weekStart, isPro: isPro);
    await _write(box, weekStart, used: before.used + 1);
    final consume = _consume(box, weekStart, isPro: isPro);
    lastConsumeForTests = consume;
    unawaited(consume);
    return DayAllowance(
        weekStart: weekStart, used: before.used + 1, limit: before.limit);
  }

  // Only the NEWEST in-flight consume per week may write its reply. Two
  // swaps' background calls can finish out of order; an older reply that
  // lands late is dropped. A later reply with a LOWER count still wins
  // (a server-side correction) — "server wins" holds. In memory only: a
  // restart leaves no call in flight, so nothing needs persisting.
  // Plan-review round 1 slice C F1; reworked by round 2 slice C F3.
  int _consumeSeq = 0;
  final Map<String, int> _latestConsumeSeq = <String, int>{};

  Future<void> _consume(Box<dynamic> box, String weekStart,
      {required bool isPro}) async {
    final seq = ++_consumeSeq;
    _latestConsumeSeq[weekStart] = seq;
    _consumesInFlight++;
    try {
      final hook = debugConsumeForTests;
      final reply =
          hook != null ? await hook(weekStart) : await _callServer(weekStart);
      if (reply == null) return; // no answer: keep the phone copy
      final used = (reply['used'] as num?)?.toInt();
      final limit = (reply['limit'] as num?)?.toInt();
      if (used == null || limit == null || limit < 1) return;
      // Signed out or switched account while the call was in flight: the
      // captured box is closed, and nobody's allowance is written.
      if (!box.isOpen) return;
      // A newer consume for this week was issued after this one: its reply
      // (or the phone copy it will keep) is the current truth.
      if (_latestConsumeSeq[weekStart] != seq) return;
      // The tier the limit belongs to: the server's own answer when the
      // reply carries it, so this stamp and a read's stamp are one truth; a
      // function deployed before OI-287 sends none, and the caller's stands.
      final replyPro = reply['pro'];
      await _write(box, weekStart,
          used: used,
          serverLimit: limit,
          serverPro: replyPro is bool ? replyPro : isPro,
          serverSeenAtMs: nowWall().millisecondsSinceEpoch);
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'day_swap_allowance_consume'));
    } finally {
      _consumesInFlight--;
    }
  }

  // ── Read from the server (OI-287) ───────────────────────────────

  /// Test seam: replaces the read-mode call. Return the decoded reply, or
  /// null for "no answer".
  @visibleForTesting
  static Future<Map<String, dynamic>?> Function()? debugReadForTests;

  /// The last refresh that sent a request, so a test can await it.
  @visibleForTesting
  Future<void>? lastRefreshForTests;

  /// A resume-triggered read is skipped inside this window. A launch or
  /// sign-in restore passes `force`.
  static const Duration refreshEvery = Duration(minutes: 2);

  int _mutationGen = 0;
  int _consumesInFlight = 0;
  bool _refreshInFlight = false;
  DateTime? _lastRefreshAttempt;

  @visibleForTesting
  void resetRefreshStateForTests() {
    _mutationGen = 0;
    _consumesInFlight = 0;
    _refreshInFlight = false;
    _lastRefreshAttempt = null;
    lastRefreshForTests = null;
  }

  /// Fetches the account's swap counts (current IST week onward) and makes
  /// them the phone copy. Never throws, spends nothing.
  ///
  /// No call when: the kill switch is set; no user session is open; a read
  /// is already in flight ([force] does not override that: two calls that
  /// meet make one request); a swap's own consume is in flight (its reply is
  /// newer truth); or, without [force], the last attempt was under
  /// [refreshEvery] ago.
  ///
  /// No write when: there is no usable answer; the session this read began
  /// under is gone (box closed, or another owner); or a swap was recorded
  /// while the read was in flight (that swap's consume reply is the truth).
  ///
  /// The server wins in BOTH directions: a week the reply does not list is
  /// 0 used, so a swap whose consume call never reached the server is given
  /// back here (the under-count direction the design accepts; before this
  /// read existed the next swap's reply did the same).
  Future<void> refreshFromServer({bool force = false}) {
    final run = _refresh(force: force);
    return run;
  }

  Future<void> _refresh({required bool force}) async {
    try {
      if (!SyncFlags.daySwapAllowanceReadEnabled) return;
      if (_refreshInFlight || _consumesInFlight > 0) return;
      final owner = HiveUserSession.currentOwnerFullId;
      if (owner == null) return;
      final now = nowWall();
      final last = _lastRefreshAttempt;
      if (!force && last != null) {
        final since = now.difference(last);
        // A clock stepped backwards gives a negative gap: treat it as
        // expired, never as "still inside the window" (class 2.140).
        if (!since.isNegative && since < refreshEvery) return;
      }
      final Box<dynamic> box;
      try {
        box = HiveService.instance.userBox;
      } catch (_) {
        return; // no session to write into
      }
      _lastRefreshAttempt = now;
      _refreshInFlight = true;
      final gen = _mutationGen;
      final call = _readAndApply(box, owner, gen);
      lastRefreshForTests = call;
      await call;
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'day_swap_allowance_refresh'));
    }
  }

  Future<void> _readAndApply(Box<dynamic> box, String owner, int gen) async {
    try {
      final hook = debugReadForTests;
      final reply = hook != null ? await hook() : await _callServerRead();
      if (reply == null) return;
      final limit = reply['limit'];
      final pro = reply['pro'];
      final weeks = reply['weeks'];
      if (limit is! int || limit < 1 || pro is! bool || weeks is! Map) return;
      if (!box.isOpen || HiveUserSession.currentOwnerFullId != owner) return;
      // `_consumesInFlight` is belt and braces: `recordSwap` bumps
      // `_mutationGen` before it starts a consume, so the gen check alone
      // already drops this reply (B-pass PR 487, mutant B10).
      if (gen != _mutationGen || _consumesInFlight > 0) return;

      final currentMonday = DaySwapRules.mondayOf(istTodayStr());
      final stored = _readAll(box);
      final merged = <String, dynamic>{
        for (final e in stored.entries)
          if (e.key.compareTo(currentMonday) >= 0) e.key: e.value,
      };
      final seenAt = nowWall().millisecondsSinceEpoch;
      Map<String, dynamic> stamped(Object? old, int used) => {
            if (old is Map) ...Map<String, dynamic>.from(old),
            'used': used,
            'limit': limit,
            'pro': pro,
            'server_seen_at_ms': seenAt,
          };
      bool same(Object? old, int used) =>
          old is Map &&
          old['used'] == used &&
          old['limit'] == limit &&
          old['pro'] == pro;

      var changed = merged.length != stored.length;
      final listed = <String>{};
      for (final e in weeks.entries) {
        final week = e.key.toString();
        final used = e.value;
        if (used is! int || used < 0) continue;
        if (week.compareTo(currentMonday) < 0) continue;
        listed.add(week);
        if (!same(merged[week], used)) changed = true;
        merged[week] = stamped(merged[week], used);
      }
      // A stored week the server does not list has no row there: 0 used.
      for (final week in merged.keys.toList()) {
        if (listed.contains(week)) continue;
        if (!same(merged[week], 0)) changed = true;
        merged[week] = stamped(merged[week], 0);
      }
      // A read that learned nothing writes nothing and rebuilds no provider.
      if (!changed) return;
      await box.put(hiveKey, merged);
      revision.value++;
    } on FunctionException catch (e, st) {
      // 400 = a function without the read mode (deployed before OI-287)
      // answering `missing_week_start`: expected until the deploy, silent.
      if (e.status == 400) return;
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'day_swap_allowance_refresh'));
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'day_swap_allowance_refresh'));
    } finally {
      _refreshInFlight = false;
    }
  }

  static Future<Map<String, dynamic>?> _callServerRead() async {
    // One attempt (`spendsQuotaPerCall`: a gateway 502/503/504 is thrown on
    // the first answer, never sent again). A read spends nothing, but every
    // call to this function is sent once; the next launch or resume reads
    // again.
    final res = await SupabaseService.instance.callFunction('consume-day-swap',
        body: {'mode': 'read'}, spendsQuotaPerCall: true);
    if (res.status != 200) return null;
    final data = res.data;
    return data is Map ? Map<String, dynamic>.from(data) : null;
  }

  static Future<Map<String, dynamic>?> _callServer(String weekStart) async {
    // OI-414: each call spends a swap unit (until the week's limit) and the
    // phone copy already counts this swap, so a gateway error is not sent
    // again (a missing answer keeps the phone copy, see [_consume]).
    final res = await SupabaseService.instance.callFunction(
        'consume-day-swap',
        body: {'week_start': weekStart},
        spendsQuotaPerCall: true);
    if (res.status != 200) return null;
    final data = res.data;
    return data is Map ? Map<String, dynamic>.from(data) : null;
  }

  static Map<String, dynamic> _readAll(Box<dynamic> box) {
    final raw = box.get(hiveKey);
    if (raw is! Map) return <String, dynamic>{};
    return {
      for (final e in raw.entries)
        e.key.toString():
            e.value is Map ? Map<String, dynamic>.from(e.value as Map) : e.value,
    };
  }

  Future<void> _write(
    Box<dynamic> box,
    String weekStart, {
    required int used,
    int? serverLimit,
    bool? serverPro,
    int? serverSeenAtMs,
  }) async {
    final all = _readAll(box);
    final entry = all[weekStart] is Map
        ? Map<String, dynamic>.from(all[weekStart] as Map)
        : <String, dynamic>{};
    entry['used'] = used;
    if (serverLimit != null) {
      entry['limit'] = serverLimit;
      entry['pro'] = serverPro == true;
      entry['server_seen_at_ms'] = serverSeenAtMs;
    }
    all[weekStart] = entry;
    // Prune by TODAY's week. If a reply for last week lands just after IST
    // Monday 00:00, its own entry is pruned in the same write — harmless:
    // that week is over and nothing reads it (round-2 review C F2).
    final currentMonday = DaySwapRules.mondayOf(istTodayStr());
    all.removeWhere((week, _) => week.compareTo(currentMonday) < 0);
    await box.put(hiveKey, all);
    revision.value++;
  }
}
