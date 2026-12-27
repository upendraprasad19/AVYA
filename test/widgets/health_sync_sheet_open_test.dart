// The health-sync sheet, now opened from two doors (Profile's row and Home's
// STEPS row) through ONE function, `showHealthSyncSheet(context)`.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/widgets/biometric_sync_card.dart';
import 'package:icanbefitter/features/profile/widgets/health_sync_sheet.dart';

class _FakeBiometric extends BiometricNotifier {
  @override
  BiometricData build() =>
      const BiometricData(stepsToday: 4321, isSyncEnabled: true);
}

/// A biometric notifier whose toggle the test holds open and records.
class _HeldToggle extends BiometricNotifier {
  _HeldToggle(this.enabledAtStart, this.calls, this.gate);
  final bool enabledAtStart;
  final List<bool> calls;
  final Completer<void> gate;

  @override
  BiometricData build() => BiometricData(isSyncEnabled: enabledAtStart);

  @override
  Future<HealthToggle> toggleSync(bool enabled) async {
    calls.add(enabled);
    await gate.future;
    return enabled ? HealthToggle.on : HealthToggle.off;
  }
}

int _stepsBuilds = 0;

class _CountingSteps extends TodayStepsNotifier {
  @override
  int build() {
    _stepsBuilds++;
    return 0;
  }
}

Future<ProviderContainer> _openSheet(
  WidgetTester tester, {
  required bool enabledAtStart,
  required List<bool> calls,
  required Completer<void> gate,
}) async {
  _stepsBuilds = 0;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        biometricProvider
            .overrideWith(() => _HeldToggle(enabledAtStart, calls, gate)),
        todayStepsProvider.overrideWith(_CountingSteps.new),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showHealthSyncSheet(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  );
  container.read(todayStepsProvider); // listened once: build #1
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets(
      'CONNECT awaits toggleSync(true), THEN refreshes the Home steps provider',
      (tester) async {
    final calls = <bool>[];
    final gate = Completer<void>();
    final container = await _openSheet(
      tester,
      enabledAtStart: false,
      calls: calls,
      gate: gate,
    );
    expect(_stepsBuilds, 1);
    await tester.tap(find.text('CONNECT'));
    await tester.pump();
    expect(calls, [true], reason: 'the sheet asked to enable');
    container.read(todayStepsProvider);
    expect(_stepsBuilds, 1,
        reason: 'not refreshed while the permission flow is still pending');
    gate.complete();
    await tester.pumpAndSettle();
    container.read(todayStepsProvider);
    expect(_stepsBuilds, 2,
        reason: 'enabling refreshes the Home steps provider once it settled');
  });

  testWidgets('SYNCED (turning off) calls toggleSync(false) and does not refresh steps',
      (tester) async {
    final calls = <bool>[];
    final gate = Completer<void>()..complete();
    final container = await _openSheet(
      tester,
      enabledAtStart: true,
      calls: calls,
      gate: gate,
    );
    // A tap on SYNCED asks first (OI-776): a stray one stopped the steps.
    await tester.tap(find.text('SYNCED'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    await tester.tap(find.text('KEEP IT ON'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    await tester.tap(find.text('SYNCED'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('TURN OFF'));
    await tester.pumpAndSettle();
    container.read(todayStepsProvider);
    expect(calls, [false]);
    expect(_stepsBuilds, 1, reason: 'only an enable refreshes the steps');
  });

  testWidgets('opens the full sync card from a plain button, with no ref held',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [biometricProvider.overrideWith(_FakeBiometric.new)],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showHealthSyncSheet(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(BiometricSyncCard), findsNothing);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final card = tester.widget<BiometricSyncCard>(find.byType(BiometricSyncCard));
    expect(card.isSyncEnabled, isTrue);
    expect(card.stepsToday, 4321);
  });

  testWidgets('the sheet follows the provider (watched, not a snapshot)',
      (tester) async {
    late WidgetRef captured;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [biometricProvider.overrideWith(_FakeBiometric.new)],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                captured = ref;
                return TextButton(
                  onPressed: () => showHealthSyncSheet(context),
                  child: const Text('open'),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    captured.invalidate(biometricProvider);
    await tester.pumpAndSettle();
    expect(find.byType(BiometricSyncCard), findsOneWidget);
  });
}
