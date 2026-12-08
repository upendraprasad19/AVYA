// BEHAVIORAL CONTRACT TEST — day_swap_allowance
//
// Writer: DaySwapAllowance.recordSwap / the server-reply write in _consume
//         (lib/core/services/day_swap/day_swap_allowance.dart)
// Reader: DaySwapAllowance.current — Hive userBox key `day_swap_allowance`
// Spec 2026-09-26-day-swapper-design §5.3.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_allowance.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;
import 'package:icanbefitter/core/utils/ist_date.dart';

import '../helpers/hive_test_setup.dart';

const week = '2026-09-21';
const nextWeek = '2026-09-28';
const lastWeek = '2026-09-14';

void main() {
  late Directory dir;
  final nonFatals = <String>[];
  final allowance = DaySwapAllowance.instance;

  setUp(() async {
    dir = await setUpHiveForTests();
    // `hive_test_setup.dart`'s shared-box list omits `migrationBox`
    // (HiveService.migrationBoxName), so the FIRST `openForUser` inside
    // `setUpHiveForTests` already hits HiveUserSession's "migrationBox
    // unavailable" / "failed to set legacy migration flag" catches — silent
    // here only because the test hook below isn't installed yet. Opening it
    // now (before any explicit second `openForUser` inside a test body)
    // lets `_migrateLegacySharedBoxes` complete cleanly for every user this
    // suite switches to, so `nonFatals` reflects DaySwapAllowance only —
    // never HiveUserSession's own unrelated migration bookkeeping.
    await Hive.openBox(HiveService.migrationBoxName);
    setTestClockTo(DateTime.utc(2026, 9, 24, 4, 30)); // Thu 24 Sep, 10:00 IST
    nonFatals.clear();
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (e, st, {required reason, extra}) => nonFatals.add(reason);
    DaySwapAllowance.debugConsumeForTests = (_) async => null;
    DaySwapAllowance.debugReadForTests = null;
    allowance.resetRefreshStateForTests();
  });

  tearDown(() async {
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    DaySwapAllowance.debugConsumeForTests = null;
    DaySwapAllowance.debugReadForTests = null;
    HiveUserSession.debugTeardownStepHookForTests = null;
    resetTestClock();
    await tearDownHiveForTests(dir);
  });

  test('a fresh week reads 0 used with the built-in limit', () {
    expect(allowance.current(week, isPro: false),
        const DayAllowance(weekStart: week, used: 0, limit: 1));
    expect(allowance.current(week, isPro: true),
        const DayAllowance(weekStart: week, used: 0, limit: 3));
  });

  test('recordSwap counts on the phone and the reader sees it', () async {
    final after = await allowance.recordSwap(week, isPro: true);
    await allowance.lastConsumeForTests;
    expect(after, const DayAllowance(weekStart: week, used: 1, limit: 3));
    expect(allowance.current(week, isPro: true).used, 1);
    final raw = HiveService.instance.userBox.get(DaySwapAllowance.hiveKey);
    expect(((raw as Map)[week] as Map)['used'], 1);
  });

  test('weeks are independent', () async {
    await allowance.recordSwap(week, isPro: true);
    await allowance.lastConsumeForTests;
    expect(allowance.current(nextWeek, isPro: true).used, 0);
  });

  test('the server reply overwrites the phone copy (server wins)', () async {
    DaySwapAllowance.debugConsumeForTests =
        (_) async => {'allowed': true, 'used': 3, 'limit': 3};
    await allowance.recordSwap(week, isPro: true);
    await allowance.lastConsumeForTests;
    expect(allowance.current(week, isPro: true),
        const DayAllowance(weekStart: week, used: 3, limit: 3));
  });

  test('server_seen_at_ms is stamped from the test clock seam, not the '
      'real wall clock', () async {
    // A fixed instant far from "real now" — if the write ever regressed to
    // a raw DateTime.now(), this would fail because the stamped value would
    // be the actual system time, not this fixture's.
    final fixed = DateTime.utc(2026, 9, 24, 9, 15);
    setTestClockTo(fixed);
    DaySwapAllowance.debugConsumeForTests =
        (_) async => {'allowed': true, 'used': 1, 'limit': 3};
    await allowance.recordSwap(week, isPro: true);
    await allowance.lastConsumeForTests;
    final raw =
        HiveService.instance.userBox.get(DaySwapAllowance.hiveKey) as Map;
    expect((raw[week] as Map)['server_seen_at_ms'], fixed.millisecondsSinceEpoch);
  });

  test('a late, lower server reply never lowers the count (out-of-order replies)',
      () async {
    final replies = <Completer<Map<String, dynamic>?>>[];
    DaySwapAllowance.debugConsumeForTests = (_) {
      final c = Completer<Map<String, dynamic>?>();
      replies.add(c);
      return c.future;
    };
    await allowance.recordSwap(week, isPro: true);
    final firstCall = allowance.lastConsumeForTests;
    await allowance.recordSwap(week, isPro: true);
    final secondCall = allowance.lastConsumeForTests;
    // The second swap's reply lands first, then the first swap's.
    replies[1].complete({'allowed': true, 'used': 2, 'limit': 3});
    await secondCall;
    replies[0].complete({'allowed': true, 'used': 1, 'limit': 3});
    await firstCall;
    expect(allowance.current(week, isPro: true).used, 2);
  });

  test('a LOWER count from the newest reply still wins (server correction)',
      () async {
    DaySwapAllowance.debugConsumeForTests =
        (_) async => {'allowed': true, 'used': 2, 'limit': 3};
    await allowance.recordSwap(week, isPro: true);
    await allowance.lastConsumeForTests;
    expect(allowance.current(week, isPro: true).used, 2);
    // Support refunded a swap on the server; the next reply says 1.
    DaySwapAllowance.debugConsumeForTests =
        (_) async => {'allowed': true, 'used': 1, 'limit': 3};
    await allowance.recordSwap(week, isPro: true);
    await allowance.lastConsumeForTests;
    expect(allowance.current(week, isPro: true).used, 1,
        reason: 'a high-water guard would pin this at 2 for the rest of the week');
  });

  test('allowed:false (the EF sends used = limit) marks the week spent',
      () async {
    DaySwapAllowance.debugConsumeForTests =
        (_) async => {'allowed': false, 'used': 1, 'limit': 1};
    await allowance.recordSwap(week, isPro: false);
    await allowance.lastConsumeForTests;
    expect(allowance.current(week, isPro: false).spent, isTrue);
  });

  test('no answer keeps the phone copy (fail open)', () async {
    await allowance.recordSwap(week, isPro: true);
    await allowance.lastConsumeForTests;
    expect(allowance.current(week, isPro: true).used, 1);
    expect(nonFatals, isEmpty);
  });

  test('a throwing call keeps the phone copy and records one non-fatal',
      () async {
    DaySwapAllowance.debugConsumeForTests = (_) async => throw Exception('500');
    await allowance.recordSwap(week, isPro: true);
    await allowance.lastConsumeForTests;
    expect(allowance.current(week, isPro: true).used, 1);
    expect(nonFatals, ['day_swap_allowance_consume']);
  });

  test('a server limit applies only to the tier it was seen under', () async {
    DaySwapAllowance.debugConsumeForTests =
        (_) async => {'allowed': true, 'used': 1, 'limit': 1};
    await allowance.recordSwap(week, isPro: false);
    await allowance.lastConsumeForTests;
    expect(allowance.current(week, isPro: false).limit, 1);
    // Upgraded since: the built-in PRO limit applies until the next reply.
    expect(allowance.current(week, isPro: true).limit, 3);
    expect(allowance.current(week, isPro: true).used, 1);
  });

  test('past weeks are pruned on the next write', () async {
    await HiveService.instance.userBox.put(DaySwapAllowance.hiveKey, {
      lastWeek: {'used': 1},
    });
    await allowance.recordSwap(week, isPro: true);
    await allowance.lastConsumeForTests;
    final raw =
        HiveService.instance.userBox.get(DaySwapAllowance.hiveKey) as Map;
    expect(raw.containsKey(lastWeek), isFalse);
    expect(raw.containsKey(week), isTrue);
  });

  test('a reply that lands after an account switch writes nothing', () async {
    final gate = Completer<Map<String, dynamic>?>();
    DaySwapAllowance.debugConsumeForTests = (_) => gate.future;
    await allowance.recordSwap(week, isPro: true);
    await HiveUserSession.closeAll();
    await HiveUserSession.openForUser('99999999-aaaa-bbbb-cccc-000000000000');
    gate.complete({'allowed': true, 'used': 3, 'limit': 3});
    await allowance.lastConsumeForTests;
    expect(HiveService.instance.userBox.get(DaySwapAllowance.hiveKey), isNull);
    expect(nonFatals, isEmpty, reason: 'a closed box is skipped, not thrown');
  });

  test('every write bumps revision (the allowance provider listens)',
      () async {
    final before = allowance.revision.value;
    await allowance.recordSwap(week, isPro: true);
    await allowance.lastConsumeForTests;
    expect(allowance.revision.value, greaterThan(before));
  });

  // ── OI-287 (diagnose 1e852c): the account's count reaches every device ──
  //
  // The phone copy was corrected only by the device's OWN swap replies, so a
  // second device, or the same one after a sign-out wiped the copy, showed the
  // full allowance (founder 2026-12-08: 2 used on the server, "3 swaps left").
  group('refreshFromServer', () {
    Map<String, dynamic> reply(Map<String, int> weeks,
            {int limit = 3, bool pro = true}) =>
        {'limit': limit, 'pro': pro, 'weeks': weeks};
    Map<String, dynamic> stored() => Map<String, dynamic>.from(
        (HiveService.instance.userBox.get(DaySwapAllowance.hiveKey) as Map?) ??
            const {});

    late int reads;
    void answer(Map<String, dynamic>? Function() r) {
      DaySwapAllowance.debugReadForTests = () async {
        reads++;
        return r();
      };
    }

    setUp(() => reads = 0);

    test("the founder's case: nothing on this device, 2 used on the server, "
        'a PRO user reads 1 left', () async {
      expect(allowance.current(week, isPro: true).left, 3);
      answer(() => reply({week: 2}));
      await allowance.refreshFromServer(force: true);
      final a = allowance.current(week, isPro: true);
      expect(a.used, 2);
      expect(a.limit, 3);
      expect(a.left, 1);
      expect(reads, 1);
    });

    test('the server wins downwards too', () async {
      await allowance.recordSwap(week, isPro: true);
      await allowance.recordSwap(week, isPro: true);
      await allowance.lastConsumeForTests;
      expect(allowance.current(week, isPro: true).used, 2);
      answer(() => reply({week: 1}));
      await allowance.refreshFromServer(force: true);
      expect(allowance.current(week, isPro: true).used, 1);
    });

    test('a stored week the server does not list reads 0; a listed future '
        'week is written; a past week in the reply is ignored', () async {
      await allowance.recordSwap(nextWeek, isPro: true);
      await allowance.lastConsumeForTests;
      expect(allowance.current(nextWeek, isPro: true).used, 1);
      const later = '2026-10-05';
      answer(() => reply({week: 1, later: 2, lastWeek: 3}));
      await allowance.refreshFromServer(force: true);
      expect(allowance.current(week, isPro: true).used, 1);
      expect(allowance.current(nextWeek, isPro: true).used, 0,
          reason: 'no server row for that week = nothing used there');
      expect(allowance.current(later, isPro: true).used, 2);
      expect(stored().containsKey(lastWeek), isFalse);
      expect((stored()[nextWeek] as Map)['limit'], 3,
          reason: 'the zeroed week carries the server stamp too');
    });

    test('a count above the limit is stored as sent and reads 0 left', () async {
      answer(() => reply({week: 3}, limit: 1, pro: false));
      await allowance.refreshFromServer(force: true);
      final a = allowance.current(week, isPro: false);
      expect(a.used, 3);
      expect(a.limit, 1);
      expect(a.left, 0);
      expect(a.spent, isTrue);      expect((stored()[week] as Map)['pro'], false,
          reason: "the reply's tier is the stamp, never a constant");
    });

    test('a swap recorded while the read is in flight: the read is dropped '
        '(its consume still in flight)', () async {
      final read = Completer<Map<String, dynamic>?>();
      DaySwapAllowance.debugReadForTests = () => read.future;
      final consume = Completer<Map<String, dynamic>?>();
      DaySwapAllowance.debugConsumeForTests = (_) => consume.future;
      unawaited(allowance.refreshFromServer(force: true));
      await Future<void>.delayed(Duration.zero);
      await allowance.recordSwap(week, isPro: true);
      read.complete(reply({})); // sent before the swap: says 0
      await allowance.lastRefreshForTests;
      expect(allowance.current(week, isPro: true).used, 1,
          reason: 'the older read must not erase the swap just made');
      consume.complete({'allowed': true, 'used': 1, 'limit': 3, 'pro': true});
      await allowance.lastConsumeForTests;
      expect(allowance.current(week, isPro: true).used, 1);
    });

    test('a swap recorded while the read is in flight: the read is dropped '
        '(its consume already answered)', () async {
      final read = Completer<Map<String, dynamic>?>();
      DaySwapAllowance.debugReadForTests = () => read.future;
      DaySwapAllowance.debugConsumeForTests = (_) async =>
          {'allowed': true, 'used': 2, 'limit': 3, 'pro': true};
      unawaited(allowance.refreshFromServer(force: true));
      await Future<void>.delayed(Duration.zero);
      await allowance.recordSwap(week, isPro: true);
      await allowance.lastConsumeForTests;
      expect(allowance.current(week, isPro: true).used, 2);
      read.complete(reply({week: 1})); // read before that consume landed
      await allowance.lastRefreshForTests;
      expect(allowance.current(week, isPro: true).used, 2);
    });

    test('no read is sent while a consume is in flight', () async {
      final consume = Completer<Map<String, dynamic>?>();
      DaySwapAllowance.debugConsumeForTests = (_) => consume.future;
      await allowance.recordSwap(week, isPro: true);
      answer(() => reply({}));
      await allowance.refreshFromServer(force: true);
      expect(reads, 0);
      consume.complete(null);
      await allowance.lastConsumeForTests;
      await allowance.refreshFromServer(force: true);
      expect(reads, 1, reason: 'the consume ended: the next read goes out');
    });

    test('two forced calls that meet make one request', () async {
      final read = Completer<Map<String, dynamic>?>();
      DaySwapAllowance.debugReadForTests = () {
        reads++;
        return read.future;
      };
      final a = allowance.refreshFromServer(force: true);
      final b = allowance.refreshFromServer(force: true);
      read.complete(reply({week: 1}));
      await Future.wait([a, b]);
      await allowance.lastRefreshForTests;
      expect(reads, 1);
      expect(allowance.current(week, isPro: true).used, 1);
    });

    test('unforced: one read per two minutes; force and a clock stepped back '
        'both read again', () async {
      answer(() => reply({week: 1}));
      final t0 = DateTime.utc(2026, 9, 24, 4, 30);
      await allowance.refreshFromServer();
      expect(reads, 1);
      setTestClockTo(t0.add(const Duration(seconds: 119)));
      await allowance.refreshFromServer();
      expect(reads, 1, reason: 'inside the window');
      await allowance.refreshFromServer(force: true);
      expect(reads, 2, reason: 'a restore forces');
      setTestClockTo(t0.add(const Duration(seconds: 119 + 121)));
      await allowance.refreshFromServer();
      expect(reads, 3, reason: 'the window passed');
      setTestClockTo(t0.subtract(const Duration(hours: 1)));
      await allowance.refreshFromServer();
      expect(reads, 4, reason: 'a clock stepped back must not freeze the read');
    });

    test('an identical answer writes nothing and bumps no revision', () async {
      answer(() => reply({week: 2}));
      await allowance.refreshFromServer(force: true);
      final rev = allowance.revision.value;
      final seen = (stored()[week] as Map)['server_seen_at_ms'];
      setTestClockTo(DateTime.utc(2026, 9, 24, 6));
      await allowance.refreshFromServer(force: true);
      expect(reads, 2);
      expect(allowance.revision.value, rev);
      expect((stored()[week] as Map)['server_seen_at_ms'], seen);
      // A changed count does write, once.
      answer(() => reply({week: 3}));
      await allowance.refreshFromServer(force: true);
      expect(allowance.revision.value, rev + 1);
    });

    test('an empty answer on an empty device writes nothing', () async {
      final rev = allowance.revision.value;
      answer(() => reply({}));
      await allowance.refreshFromServer(force: true);
      expect(HiveService.instance.userBox.get(DaySwapAllowance.hiveKey), isNull);
      expect(allowance.revision.value, rev);
    });

    // B-pass (PR 487) mutation survivors A7, B12b, B17, B16a, B16b, B29.
    test('the resume window ends at exactly two minutes', () async {
      answer(() => reply({week: 1}));
      final t0 = DateTime.utc(2026, 9, 24, 4, 30);
      await allowance.refreshFromServer();
      expect(reads, 1);
      setTestClockTo(t0.add(DaySwapAllowance.refreshEvery -
          const Duration(seconds: 1)));
      await allowance.refreshFromServer();
      expect(reads, 1, reason: 'one second inside the window');
      setTestClockTo(t0.add(DaySwapAllowance.refreshEvery));
      await allowance.refreshFromServer();
      expect(reads, 2, reason: 'the window is two minutes, not more');
    });

    test('a past stored week is dropped by a read, also when nothing else '
        'changed', () async {
      await HiveService.instance.userBox.put(DaySwapAllowance.hiveKey, {
        lastWeek: {'used': 1, 'limit': 3, 'pro': true, 'server_seen_at_ms': 1},
        week: {'used': 2, 'limit': 3, 'pro': true, 'server_seen_at_ms': 1},
      });
      final rev = allowance.revision.value;
      answer(() => reply({week: 2}));
      await allowance.refreshFromServer(force: true);
      expect(stored().containsKey(lastWeek), isFalse);
      expect(stored().keys.toSet(), {week});
      expect(allowance.revision.value, rev + 1,
          reason: 'dropping the past week is a change');
    });

    test('a tier-only change writes (same count, same limit, other tier)',
        () async {
      await HiveService.instance.userBox.put(DaySwapAllowance.hiveKey, {
        week: {'used': 1, 'limit': 3, 'pro': true, 'server_seen_at_ms': 1},
      });
      final rev = allowance.revision.value;
      answer(() => reply({week: 1}, limit: 3, pro: false));
      await allowance.refreshFromServer(force: true);
      expect((stored()[week] as Map)['pro'], false);
      expect(allowance.revision.value, rev + 1);
    });

    test('a limit-only change writes (same count, same tier, other limit)',
        () async {
      await HiveService.instance.userBox.put(DaySwapAllowance.hiveKey, {
        week: {'used': 1, 'limit': 1, 'pro': true, 'server_seen_at_ms': 1},
      });
      final rev = allowance.revision.value;
      answer(() => reply({week: 1}, limit: 3, pro: true));
      await allowance.refreshFromServer(force: true);
      expect((stored()[week] as Map)['limit'], 3);
      expect(allowance.revision.value, rev + 1);
    });

    test('a consume reply with a limit below 1 writes nothing', () async {
      DaySwapAllowance.debugConsumeForTests = (_) async =>
          {'allowed': true, 'used': 2, 'limit': 0, 'pro': true};
      await allowance.recordSwap(week, isPro: true);
      await allowance.lastConsumeForTests;
      final w = stored()[week] as Map;
      expect(w['used'], 1, reason: 'the phone copy stands');
      expect(w['limit'], isNot(0));
      expect(w['server_seen_at_ms'], isNull);
    });

    group('the tier stamp is the server\'s, for both writers', () {
      for (final clientPro in [false, true]) {
        for (final serverPro in [false, true]) {
          final serverLimit = serverPro ? 3 : 1;
          final builtIn = clientPro ? 3 : 1;
          // The stored limit applies only when the client's tier is the tier
          // the limit belongs to; else the client's built-in limit stands.
          final want = clientPro == serverPro ? serverLimit : builtIn;
          test('client ${clientPro ? 'PRO' : 'free'}, server '
              '${serverPro ? 'PRO' : 'free'}: limit $want in either order',
              () async {
            Map<String, dynamic> consumeReply() => {
                  'allowed': true,
                  'used': 1,
                  'limit': serverLimit,
                  'pro': serverPro
                };
            answer(() => reply({week: 1}, limit: serverLimit, pro: serverPro));

            // consume, then read
            DaySwapAllowance.debugConsumeForTests = (_) async => consumeReply();
            await allowance.recordSwap(week, isPro: clientPro);
            await allowance.lastConsumeForTests;
            expect(allowance.current(week, isPro: clientPro).limit, want);
            expect((stored()[week] as Map)['pro'], serverPro);
            await allowance.refreshFromServer(force: true);
            expect(allowance.current(week, isPro: clientPro).limit, want,
                reason: 'a read after a consume must not flip the limit');

            // read, then consume
            await allowance.recordSwap(week, isPro: clientPro);
            await allowance.lastConsumeForTests;
            expect(allowance.current(week, isPro: clientPro).limit, want,
                reason: 'a consume after a read must not flip the limit');
            expect((stored()[week] as Map)['pro'], serverPro);
          });
        }
      }

      test('a consume reply with no `pro` (a function deployed before the '
          'read mode) stamps the caller\'s tier, as before', () async {
        DaySwapAllowance.debugConsumeForTests =
            (_) async => {'allowed': true, 'used': 1, 'limit': 3};
        await allowance.recordSwap(week, isPro: true);
        await allowance.lastConsumeForTests;
        expect((stored()[week] as Map)['pro'], true);
      });
    });

    test('answers it cannot use write nothing', () async {
      for (final bad in <Map<String, dynamic>?>[
        null,
        {},
        {'limit': 0, 'pro': true, 'weeks': {week: 1}},
        {'limit': '3', 'pro': true, 'weeks': {week: 1}},
        {'limit': 3, 'pro': 'yes', 'weeks': {week: 1}},
        {'limit': 3, 'weeks': {week: 1}},
        {'limit': 3, 'pro': true, 'weeks': [1]},
        {'limit': 3, 'pro': true},
      ]) {
        answer(() => bad);
        await allowance.refreshFromServer(force: true);
        expect(HiveService.instance.userBox.get(DaySwapAllowance.hiveKey), isNull,
            reason: '$bad');
      }
      // A week whose count is not a non-negative int is skipped, the others land.
      answer(() => {
            'limit': 3,
            'pro': true,
            'weeks': {week: -1, nextWeek: 2, '2026-10-05': 1.5}
          });
      await allowance.refreshFromServer(force: true);
      expect(stored().keys.toSet(), {nextWeek});
      expect(nonFatals, isEmpty);
    });

    test('an answer that lands after an account switch writes nothing', () async {
      final read = Completer<Map<String, dynamic>?>();
      DaySwapAllowance.debugReadForTests = () => read.future;
      unawaited(allowance.refreshFromServer(force: true));
      await Future<void>.delayed(Duration.zero);
      await HiveUserSession.closeAll();
      await HiveUserSession.openForUser('99999999-aaaa-bbbb-cccc-000000000000');
      read.complete(reply({week: 3}));
      await allowance.lastRefreshForTests;
      expect(HiveService.instance.userBox.get(DaySwapAllowance.hiveKey), isNull);
      expect(nonFatals, isEmpty);
    });

    test('an answer that lands in the sign-out window (owner cleared, the box '
        'still open) writes nothing', () async {
      final read = Completer<Map<String, dynamic>?>();
      DaySwapAllowance.debugReadForTests = () => read.future;
      unawaited(allowance.refreshFromServer(force: true));
      await Future<void>.delayed(Duration.zero);
      final box = HiveService.instance.userBox;
      final owner = HiveUserSession.currentOwnerFullId!;
      var landed = false;
      var boxOpenWhenLanded = false;
      String? ownerWhenLanded = 'unset';
      Object? writtenInWindow = 'unset';
      HiveUserSession.debugTeardownStepHookForTests = (_) async {
        if (landed) return;
        landed = true;
        ownerWhenLanded = HiveUserSession.currentOwnerFullId;
        boxOpenWhenLanded = box.isOpen;
        read.complete(reply({week: 3}));
        await allowance.lastRefreshForTests;
        writtenInWindow = box.get(DaySwapAllowance.hiveKey);
      };
      // The sign-out WIPE clears the owner first and closes the boxes after
      // (OI-526), which is the window; a plain closeAll clears it last.
      await HiveUserSession.deleteAllFilesForCurrentUser();
      expect(landed, isTrue);
      expect(boxOpenWhenLanded, isTrue,
          reason: 'the fixture must land the answer while the box is open, or '
              'the box guard alone would pass this test');
      expect(ownerWhenLanded, isNot(owner));
      expect(writtenInWindow, isNull,
          reason: 'read while the box was still open: nobody\'s allowance is written');
      HiveUserSession.debugTeardownStepHookForTests = null;
      expect(nonFatals, isEmpty);
    });

    test('an answer that lands after the box closed but before the owner is '
        'cleared (closeAll order) writes nothing and throws nothing', () async {
      final read = Completer<Map<String, dynamic>?>();
      DaySwapAllowance.debugReadForTests = () => read.future;
      unawaited(allowance.refreshFromServer(force: true));
      await Future<void>.delayed(Duration.zero);
      final box = HiveService.instance.userBox;
      final owner = HiveUserSession.currentOwnerFullId;
      var landed = false;
      HiveUserSession.debugTeardownStepHookForTests = (_) async {
        if (landed || box.isOpen) return;
        landed = true;
        expect(HiveUserSession.currentOwnerFullId, owner,
            reason: 'the fixture must land the answer while the owner is still '
                'set, or the owner guard alone would pass this test');
        read.complete(reply({week: 3}));
        await allowance.lastRefreshForTests;
      };
      await HiveUserSession.closeAll();
      expect(landed, isTrue);
      expect(nonFatals, isEmpty, reason: 'a closed box is skipped, not written');
    });

    test('the kill switch: no request, nothing changes', () async {
      await HiveService.instance.configBox
          .put('disable_day_swap_allowance_read', true);
      answer(() => reply({week: 2}));
      await allowance.refreshFromServer(force: true);
      expect(reads, 0);
      expect(allowance.current(week, isPro: true).used, 0);
      await HiveService.instance.configBox
          .delete('disable_day_swap_allowance_read');
      await allowance.refreshFromServer(force: true);
      expect(reads, 1);
      expect(allowance.current(week, isPro: true).used, 2);
    });

    test('no session: no request', () async {
      await HiveUserSession.closeAll();
      answer(() => reply({week: 2}));
      await allowance.refreshFromServer(force: true);
      expect(reads, 0);
      expect(nonFatals, isEmpty);
    });

    test('a throwing read keeps the copy and records one non-fatal; the next '
        'read goes out', () async {
      await allowance.recordSwap(week, isPro: true);
      await allowance.lastConsumeForTests;
      DaySwapAllowance.debugReadForTests = () async => throw StateError('boom');
      await allowance.refreshFromServer(force: true);
      expect(allowance.current(week, isPro: true).used, 1);
      expect(nonFatals, ['day_swap_allowance_refresh']);
      answer(() => reply({week: 2}));
      await allowance.refreshFromServer(force: true);
      expect(reads, 1, reason: 'the in-flight flag was released');
      expect(allowance.current(week, isPro: true).used, 2);
    });

    test('a 400 (a function without the read mode) is silent', () async {
      DaySwapAllowance.debugReadForTests = () async =>
          throw const FunctionException(status: 400, details: {
            'error': 'missing_week_start'
          });
      await allowance.refreshFromServer(force: true);
      expect(nonFatals, isEmpty);
      DaySwapAllowance.debugReadForTests = () async =>
          throw const FunctionException(status: 500);
      await allowance.refreshFromServer(force: true);
      expect(nonFatals, ['day_swap_allowance_refresh']);
    });
  });
}
