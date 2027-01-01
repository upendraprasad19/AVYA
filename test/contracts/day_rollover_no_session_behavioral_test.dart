// BEHAVIORAL contract (OI-540, plan oi540-signed-out-rollover, diagnose
// 2026-12-02-signed-out-rollover-d5f1c8): the day rollover never runs without
// an open Hive session.
//
// Before: DayRolloverObserver._doRolloverWithRef and reckonAndNotifyAfterRestore
// had no owner guard. A sign-out wipes `last_known_date`, so the next app
// resume or midnight tick rolled over while SIGNED OUT: every step then hit a
// user-scoped box with no owner (the console lines `refillIfNewWeek failed`,
// `streak reckon failed`: "HiveUserSession not opened"), and the usage-counter
// reset wrote an ownerless value to the shared configBox.
//
// Design (tests are written from the observable outcome, not the guard):
//   * The ORDER matters (round-2 P2-1): the session is closed first, init(ref)
//     runs (it stores today's date), and only THEN a stale date is put and
//     asserted. Clearing before init would let init store today, the gated path
//     would return early on "same day", and the test would stay green with the
//     guard deleted.
//   * The telemetry assertion has NO reason filter (round-2 P2-2): the skipped
//     rank catch-up and ensure calls report under `rollover_rank_catch_up` and
//     `rollover_ensure_pro_phase`, which a `day_rollover_*` filter would miss.
//     It also watches the rank catch-up seam and the ensure future.
//   * WidgetRef + testWidgets + runAsync, as in
//     day_rollover_provider_invalidation_behavioral_test.dart.
//
// Run: TZ=Asia/Kolkata flutter test test/contracts/day_rollover_no_session_behavioral_test.dart

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/day_rollover_service.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

import '../helpers/hive_test_setup.dart';

typedef _CaptureCallback = void Function(WidgetRef ref);

class _RefCaptureWidget extends ConsumerStatefulWidget {
  const _RefCaptureWidget({required this.onCapture});
  final _CaptureCallback onCapture;

  @override
  ConsumerState<_RefCaptureWidget> createState() => _RefCaptureWidgetState();
}

class _RefCaptureWidgetState extends ConsumerState<_RefCaptureWidget> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onCapture(ref);
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

const _staleDate = '2000-01-01';
const _user = 'rollover-no-session-user-0540-aabbccdd';

void main() {
  late Directory tempDir;
  final reports = <String>[];
  var rankCalls = 0;

  setUpAll(() async {
    tempDir = await setUpHiveForTests();
  });

  tearDownAll(() async {
    DayRolloverObserver.instance.dispose();
    await tearDownHiveForTests(tempDir);
  });

  setUp(() async {
    await HiveUserSession.closeAll();
    await HiveService.instance.configBox.clear();
    DayRolloverObserver.instance.dispose();
    reports.clear();
    rankCalls = 0;
    DayRolloverObserver.debugRankCatchUp = () async {
      rankCalls++;
    };
    DayRolloverObserver.debugLastRankCatchUp = null;
    DayRolloverObserver.debugLastEnsure = null;
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (error, stack, {required reason, extra}) => reports.add(reason);
  });

  tearDown(() {
    DayRolloverObserver.instance.dispose();
    DayRolloverObserver.debugRankCatchUp = null;
    DayRolloverObserver.debugLastRankCatchUp = null;
    DayRolloverObserver.debugLastEnsure = null;
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    resetTestClock();
  });

  Future<WidgetRef> captureRef(WidgetTester tester) async {
    final completer = Completer<WidgetRef>();
    await tester.pumpWidget(
      ProviderScope(child: _RefCaptureWidget(onCapture: completer.complete)),
    );
    await tester.pump();
    return (await tester.runAsync(() => completer.future))!;
  }

  /// Snapshot of the shared configBox (every key and value).
  Map<dynamic, dynamic> configSnapshot() =>
      Map<dynamic, dynamic>.of(HiveService.instance.configBox.toMap());

  /// Lets the unawaited telemetry / rank / ensure legs settle.
  Future<void> settle() async {
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final ensure = DayRolloverObserver.debugLastEnsure;
    if (ensure != null) await ensure;
    final rank = DayRolloverObserver.debugLastRankCatchUp;
    if (rank != null) await rank;
  }

  void expectNothingRan(Map<dynamic, dynamic> before, {required String why}) {
    expect(reports, isEmpty,
        reason: '$why: no non-fatal of ANY reason (round-2 P2-2: the rank '
            'and ensure legs report under their own reasons)');
    expect(rankCalls, 0, reason: '$why: the rank catch-up must not run');
    expect(DayRolloverObserver.debugLastRankCatchUp, isNull,
        reason: '$why: no rank catch-up was started');
    expect(DayRolloverObserver.debugLastEnsure, isNull,
        reason: '$why: no PRO-phase ensure was started');
    expect(configSnapshot(), before,
        reason: '$why: configBox untouched (no usage-counter reset, no '
            'last_daily_reset, no last_known_date)');
  }

  group('day rollover needs a session (OI-540)', () {
    testWidgets('T1 gated path (resume / midnight tick), no owner: nothing runs',
        (tester) async {
      final ref = await captureRef(tester);
      await tester.runAsync(() async {
        await HiveUserSession.closeAll();
        expect(HiveUserSession.currentOwnerFullId, isNull,
            reason: 'precondition: signed out');
        DayRolloverObserver.instance.init(ref); // stores today
        await HiveService.instance.configBox.put('last_known_date', _staleDate);
        expect(HiveService.instance.configBox.get('last_known_date'),
            isNot(istTodayStr()),
            reason: 'precondition: the date is stale AFTER init, so the '
                'gated path is not the same-day early return');
        final before = configSnapshot();

        await DayRolloverObserver.instance.debugCheckAndRolloverForTests();
        await settle();

        expectNothingRan(before, why: 'signed-out gated rollover');
        expect(HiveService.instance.configBox.get('last_known_date'),
            _staleDate,
            reason: 'the skip must not store the date: the next sign-in '
                'still has to roll over');
      });
    });

    testWidgets('T2 runRolloverNow (cold launch / sign-in entry), no owner: '
        'nothing runs', (tester) async {
      final ref = await captureRef(tester);
      await tester.runAsync(() async {
        await HiveUserSession.closeAll();
        await HiveService.instance.configBox.put('last_known_date', _staleDate);
        final before = configSnapshot();

        await DayRolloverObserver.instance.runRolloverNow(ref);
        await settle();

        expectNothingRan(before, why: 'signed-out runRolloverNow');
      });
    });

    testWidgets('T3 owner set: the gated path rolls over and stores the date',
        (tester) async {
      final ref = await captureRef(tester);
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(_user);
        DayRolloverObserver.instance.init(ref);
        await HiveService.instance.configBox.put('last_known_date', _staleDate);

        await DayRolloverObserver.instance.debugCheckAndRolloverForTests();
        await settle();

        expect(HiveService.instance.configBox.get('last_known_date'),
            istTodayStr(),
            reason: 'with a session the rollover must run (guard not '
                'inverted, not over-broad)');
        expect(rankCalls, 1,
            reason: 'the rank catch-up at the end of the rollover ran once');
      });
    });

    testWidgets('T8 at midnight the date turns at once, the server work a random moment later, for the same account only',
        (tester) async {
      final ref = await captureRef(tester);
      final roll = DayRolloverObserver.spreadRoll;
      addTearDown(() => DayRolloverObserver.spreadRoll = roll);
      DayRolloverObserver.spreadRoll = () => 0.0005; // 0.3 s
      await tester.runAsync(() async {
        Future<void> midnight() async {
          await HiveService.instance.configBox.put('last_known_date', _staleDate);
          await DayRolloverObserver.instance.debugCheckAndRolloverForTests(spread: true);
          expect(HiveService.instance.configBox.get('last_known_date'), istTodayStr());
        }

        await HiveUserSession.openForUser(_user);
        DayRolloverObserver.instance.init(ref);
        await midnight();
        expect(rankCalls, 0);
        expect(DayRolloverObserver.debugLastEnsure, isNotNull, reason: "Train's repair must find it started");
        await Future<void>.delayed(const Duration(milliseconds: 600));
        expect(rankCalls, 1);
        await settle();

        // Later than the first: closing the boxes takes 0.3 s on a busy machine.
        DayRolloverObserver.spreadRoll = () => 0.005; // 3 s
        await midnight();
        await HiveUserSession.closeAll();
        await Future<void>.delayed(const Duration(milliseconds: 3300));
        expect(rankCalls, 1, reason: 'signed out in between');
      });
    });

    testWidgets('T4 reckonAndNotifyAfterRestore, no owner: no tick, nothing runs',
        (tester) async {
      await tester.runAsync(() async {
        await HiveUserSession.closeAll();
        final tickBefore = SyncService.instance.restoreCompletedTick.value;
        final before = configSnapshot();

        DayRolloverObserver.instance.reckonAndNotifyAfterRestore();
        await settle();

        expect(SyncService.instance.restoreCompletedTick.value, tickBefore,
            reason: 'a restore tick with no session would repaint surfaces '
                'against closed boxes');
        expectNothingRan(before, why: 'signed-out post-restore heal');
      });
    });

    testWidgets('T5 reckonAndNotifyAfterRestore, owner set: the tick and the '
        'rank catch-up run', (tester) async {
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(_user);
        final tickBefore = SyncService.instance.restoreCompletedTick.value;

        DayRolloverObserver.instance.reckonAndNotifyAfterRestore();
        await settle();

        expect(SyncService.instance.restoreCompletedTick.value, tickBefore + 1,
            reason: 'existing behaviour with a session');
        expect(rankCalls, 1, reason: 'rank catch-up after the tick');
      });
    });

    testWidgets('T6 a signed-out skip stores nothing: after sign-in the gated '
        'path still rolls over', (tester) async {
      final ref = await captureRef(tester);
      await tester.runAsync(() async {
        await HiveUserSession.closeAll();
        DayRolloverObserver.instance.init(ref);
        await HiveService.instance.configBox.put('last_known_date', _staleDate);

        await DayRolloverObserver.instance.debugCheckAndRolloverForTests();
        expect(HiveService.instance.configBox.get('last_known_date'),
            _staleDate,
            reason: 'precondition: the signed-out skip left the date stale');

        await HiveUserSession.openForUser(_user);
        await DayRolloverObserver.instance.debugCheckAndRolloverForTests();
        await settle();

        expect(HiveService.instance.configBox.get('last_known_date'),
            istTodayStr(),
            reason: 'the skip path wrote the date: the next sign-in would '
                'never roll over (round 1: runRolloverNow never reads the '
                'date, so only the GATED path can show this)');
      });
    });

    testWidgets('T0 wiring: an app resume reaches the rollover (positive, '
        'end to end)', (tester) async {
      final ref = await captureRef(tester);
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(_user);
        DayRolloverObserver.instance.init(ref);
        await HiveService.instance.configBox.put('last_known_date', _staleDate);
        DayRolloverObserver.debugLastEnsure = null;

        DayRolloverObserver.instance
            .didChangeAppLifecycleState(AppLifecycleState.resumed);

        // The resume handler does not await the rollover: poll for the
        // ensure the end of _doRolloverWithRef starts.
        final deadline = DateTime.now().add(const Duration(seconds: 15));
        while (DayRolloverObserver.debugLastEnsure == null &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        await settle();

        expect(HiveService.instance.configBox.get('last_known_date'),
            istTodayStr(),
            reason: 'didChangeAppLifecycleState(resumed) must drive the '
                'gated rollover');
      });
    });
  });
}
