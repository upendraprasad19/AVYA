// OI-776: an account that had the step sync on gets it back on this phone: without
// a word where the phone still allows it, else with the health sheet, once.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/health_sync_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/home/widgets/health_reconnect_slot.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/widgets/health_sync_sheet.dart';

import '../helpers/fake_health_phone.dart';
import '../helpers/hive_test_setup.dart';
import '../helpers/pump_until.dart';

const _asks = 'Get your steps back';

class _Tick extends Notifier<int> {
  @override
  int build() => 0;
  void up() => state++;
}

final _tick = NotifierProvider<_Tick, int>(_Tick.new);

void main() {
  late Directory dir;
  final phone = FakeHealthPhone();
  setUp(() async {
    dir = await setUpHiveForTests();
    phone
      ..install()
      ..granted = false
      ..calls.clear();
    HealthSyncService.instance.debugLastReadForTests();
  });
  tearDown(() async {
    phone.remove();
    await tearDownHiveForTests(dir);
  });

  /// The slot writes to the box in a frame. That frame runs in real time: a
  /// write begun in the test's clock holds up the closing of the box for ever.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 40));
    });
    await tester.pumpAndSettle();
  }

  /// This account turned the sync on on this phone.
  Future<void> choseOn(WidgetTester tester) => tester.runAsync(() => HiveService
      .instance.migrationBox.put(BiometricNotifier.choiceKey(kTestUserId), true));

  /// Rows of an earlier install, as the restore brings them.
  Future<void> rowsCome(WidgetTester tester, {int daysAgo = 11}) =>
      tester.runAsync(() async {
        final day = dayKeyOf(parseDayKey(istTodayStr())!.subtract(Duration(days: daysAgo)));
        await HiveService.instance.healthBox.put('step_$day', {
          'type': 'step_log', 'date': day, 'steps': 86, 'source': 'health_connect',
        });
      });

  Future<ProviderContainer> home(WidgetTester tester,
      {bool native = true, String owner = kTestUserId}) async {
    await tester.runAsync(() => tester.pumpWidget(ProviderScope(
      overrides: [
        authUserIdTokenProvider.overrideWithValue(owner),
        restoreCompletedTickProvider.overrideWith((ref) => ref.watch(_tick)),
      ],
      child: MaterialApp(
        home: Scaffold(body: HealthReconnectSlot(native: native)),
      ),
    )));
    await settle(tester);
    return ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
  }

  bool asked() => HiveService.instance.migrationBox
      .containsKey(BiometricNotifier.reconnectAskedKey(kTestUserId));

  testWidgets('it comes on Home, once for this account', (tester) async {
    await rowsCome(tester);
    await home(tester);
    expect(find.text(_asks), findsOneWidget);
    expect(find.text('CONNECT AGAIN'), findsOneWidget);
    expect(asked(), isTrue);

    Navigator.of(tester.element(find.text(_asks))).pop();
    await settle(tester);
    await tester.pumpWidget(const SizedBox());
    await home(tester);
    expect(find.text(_asks), findsNothing);
  });

  testWidgets('it waits for the restore that brings the rows', (tester) async {
    final container = await home(tester);
    expect(find.text(_asks), findsNothing);
    await rowsCome(tester);
    container.read(_tick.notifier).up();
    await settle(tester);
    expect(find.text(_asks), findsOneWidget);
  });

  testWidgets('another account on this phone is asked on its own', (tester) async {
    await tester.runAsync(() => HiveService.instance.migrationBox
        .put(BiometricNotifier.reconnectAskedKey('somebody-else'), true));
    await rowsCome(tester);
    await home(tester);
    expect(find.text(_asks), findsOneWidget);
  });

  testWidgets('not in a browser, not signed out, not with a switch set here, not for old counts',
      (tester) async {
    await rowsCome(tester);
    await home(tester, native: false);
    expect(find.text(_asks), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await home(tester, owner: '<anon>');
    expect(find.text(_asks), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(
        () => HiveService.instance.configBox.put('health_sync_enabled', false));
    await home(tester);
    expect(find.text(_asks), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await HiveService.instance.configBox.delete('health_sync_enabled');
      await HiveService.instance.healthBox.clear();
    });
    await rowsCome(tester, daysAgo: 40);
    await home(tester);
    expect(find.text(_asks), findsNothing);
    expect(asked(), isFalse);
  });

  Future<void> comeBack(WidgetTester tester) => tester.runAsync(() async {
        for (final s in [
          AppLifecycleState.inactive, AppLifecycleState.hidden, //
          AppLifecycleState.paused, AppLifecycleState.hidden,
          AppLifecycleState.inactive, AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(s);
        }
        await Future<void>.delayed(const Duration(milliseconds: 40));
      });

  /// What a sign-out and a sign-in do to this phone.
  Future<void> signOutAndIn(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await HiveService.instance.configBox.clear();
      await HiveService.instance.healthBox.clear();
    });
    await rowsCome(tester);
  }

  testWidgets('after a sign-out and a sign-in: not the sheet a second time', (tester) async {
    await rowsCome(tester);
    await home(tester);
    Navigator.of(tester.element(find.text(_asks))).pop();
    await settle(tester);
    await signOutAndIn(tester);
    await home(tester);
    expect(find.text(_asks), findsNothing);
  });

  testWidgets("the phone's yes was given to another account: this one is asked", (tester) async {
    phone.granted = true;
    await rowsCome(tester);
    await home(tester);
    await settle(tester);
    expect(find.text(_asks), findsOneWidget);
    expect(HiveService.instance.configBox.get('health_sync_enabled'), isNull);
    expect(HiveService.instance.healthBox.get('step_${istTodayStr()}'), isNull);
  });

  testWidgets('where the phone still allows it, the sync is on again without a word', (tester) async {
    phone.granted = true;
    await choseOn(tester);
    final c = await home(tester);
    expect(c.read(todayStepsProvider), 0);
    await rowsCome(tester);
    c.read(_tick.notifier).up();
    await settle(tester);
    await settle(tester);
    expect(c.read(todayStepsProvider), 4321, reason: 'Home shows it');
    expect(find.text(_asks), findsNothing);
    expect(HiveService.instance.configBox.get('health_sync_enabled'), true);
    expect((HiveService.instance.healthBox.get('step_${istTodayStr()}') as Map)['steps'], 4321);
    expect(phone.calls, isNot(contains('requestAuthorization')));
    expect(asked(), isFalse);
  });

  testWidgets('turned off by the user: it stays off after a sign-in too', (tester) async {
    phone.granted = true;
    final c = await home(tester);
    await tester.runAsync(() => c.read(biometricProvider.notifier).toggleSync(false));
    await signOutAndIn(tester);
    await home(tester);
    await settle(tester);
    expect(HiveService.instance.configBox.get('health_sync_enabled'), isNull);
    expect(find.text(_asks), findsNothing);
  });

  testWidgets('while a window lies over Home it waits, and comes when that is gone', (tester) async {
    final container = await home(tester);
    unawaited(showDialog<void>(
      context: tester.element(find.byType(HealthReconnectSlot)),
      builder: (_) => const Text('another window'),
    ));
    await settle(tester);
    await rowsCome(tester);
    container.read(_tick.notifier).up();
    await settle(tester);
    expect(find.text(_asks), findsNothing);
    expect(asked(), isFalse);

    Navigator.of(tester.element(find.text('another window'))).pop();
    await settle(tester);
    await settle(tester);
    expect(find.text(_asks), findsOneWidget);
  });

  testWidgets("a window over the whole app, and Home's tab behind another one, hold it back too",
      (tester) async {
    await rowsCome(tester);
    final front = ValueNotifier(false);
    final app = GlobalKey<NavigatorState>();
    await tester.runAsync(() => tester.pumpWidget(ProviderScope(
      overrides: [
        authUserIdTokenProvider.overrideWithValue(kTestUserId),
        restoreCompletedTickProvider.overrideWith((ref) => ref.watch(_tick)),
      ],
      child: MaterialApp(
        navigatorKey: app,
        home: ValueListenableBuilder(
          valueListenable: front,
          builder: (_, on, _) => TickerMode(
            enabled: on,
            child: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => const Scaffold(body: HealthReconnectSlot(native: true)),
              ),
            ),
          ),
        ),
      ),
    )));
    await settle(tester);
    expect(find.text(_asks, skipOffstage: false), findsNothing, reason: 'another tab');
    unawaited(showDialog<void>(
        context: app.currentState!.overlay!.context, builder: (_) => const Text('a window of the app')));
    await settle(tester);
    front.value = true;
    await settle(tester);
    expect(find.text(_asks, skipOffstage: false), findsNothing, reason: 'a window over the app');
    expect(asked(), isFalse);
    app.currentState!.pop();
    await settle(tester);
    await comeBack(tester);
    await settle(tester);
    expect(find.text(_asks), findsOneWidget);
  });

  testWidgets('a page that comes while the phone is being asked keeps the sheet away', (tester) async {
    await rowsCome(tester);
    await choseOn(tester);
    final wait = Completer<void>();
    phone.waitFor = wait.future;
    addTearDown(() => phone.waitFor = null);
    await home(tester);
    expect(phone.calls, contains('hasPermissions'));
    unawaited(showDialog<void>(
      context: tester.element(find.byType(HealthReconnectSlot)),
      builder: (_) => const Text('another window'),
    ));
    await settle(tester);
    wait.complete();
    await settle(tester);
    await settle(tester);
    expect(find.text(_asks), findsNothing);
    expect(asked(), isFalse, reason: 'it was not shown');
  });

  testWidgets('an error on the way ends here, with no sheet', (tester) async {
    phone.granted = true;
    await rowsCome(tester);
    await choseOn(tester);
    final wait = Completer<void>();
    phone.waitFor = wait.future;
    addTearDown(() => phone.waitFor = null);
    await home(tester);
    await tester.runAsync(() => HiveService.instance.configBox.close());
    wait.complete();
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text(_asks), findsNothing);
  });

  testWidgets('a return to the app, and opening the sheet, read the phone; Home shows the count',
      (tester) async {
    phone.granted = true;
    await tester.runAsync(
        () => HiveService.instance.configBox.put('health_sync_enabled', true));
    final c = await home(tester);
    expect(phone.calls, isEmpty);
    expect(c.read(todayStepsProvider), 0);
    await comeBack(tester);
    await pumpUntil(tester, () => c.read(todayStepsProvider) == 4321,
        what: 'the read after the return');
    expect(phone.calls, contains('getTotalStepsInInterval'));

    phone
      ..steps = 5000
      ..calls.clear();
    HealthSyncService.instance.debugLastReadForTests();
    await tester.runAsync(() async {
      showHealthSyncSheet(tester.element(find.byType(HealthReconnectSlot)));
      await Future<void>.delayed(const Duration(milliseconds: 40));
    });
    await pumpUntil(tester, () => find.text('5,000').evaluate().isNotEmpty,
        what: 'the read of the open sheet');
    expect(phone.calls, contains('getTotalStepsInInterval'));
    expect(find.text('5,000'), findsOneWidget);
  });
}
