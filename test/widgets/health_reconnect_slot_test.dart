// OI-776: after a new install the app brings up the health sheet by itself,
// once, for an account that had the step sync on.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/home/widgets/health_reconnect_slot.dart';

import '../helpers/hive_test_setup.dart';

const _asks = 'Get your steps back';

class _Tick extends Notifier<int> {
  @override
  int build() => 0;
  void up() => state++;
}

final _tick = NotifierProvider<_Tick, int>(_Tick.new);

void main() {
  late Directory dir;
  setUp(() async => dir = await setUpHiveForTests());
  tearDown(() => tearDownHiveForTests(dir));

  /// The slot writes to the box in a frame. That frame runs in real time: a
  /// write begun in the test's clock holds up the closing of the box for ever.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pumpAndSettle();
  }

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

  Object? asked() => HiveService.instance.configBox.get(kHealthReconnectAskedKey);

  testWidgets('it comes on Home, once for this account', (tester) async {
    await rowsCome(tester);
    await home(tester);
    expect(find.text(_asks), findsOneWidget);
    expect(find.text('CONNECT AGAIN'), findsOneWidget);
    expect(asked(), kTestUserId);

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
    await tester.runAsync(() => HiveService.instance.configBox
        .put(kHealthReconnectAskedKey, 'somebody-else'));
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
    expect(asked(), isNull);
  });

  testWidgets('while something lies over Home it waits, and comes with the next return to the app',
      (tester) async {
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
    expect(asked(), isNull);

    Navigator.of(tester.element(find.text('another window'))).pop();
    await settle(tester);
    await tester.runAsync(() async {
      for (final s in [
      AppLifecycleState.inactive, AppLifecycleState.hidden,
      AppLifecycleState.paused, AppLifecycleState.hidden,
      AppLifecycleState.inactive, AppLifecycleState.resumed,
    ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await settle(tester);
    expect(find.text(_asks), findsOneWidget);
  });
}
