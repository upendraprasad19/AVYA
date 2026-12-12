// OI-542 (diagnose in docs/diagnoses/): `advanceProPhaseIfExpiredIn` is the
// splash's late-init path to the PRO phase advance. It must run with a plain
// ProviderContainer (no WidgetRef: the splash's own `ref` is dead by then),
// behind the same lock and session bootstrap as the WidgetRef entry.
//
// Run: flutter test test/contracts/advance_pro_phase_in_container_behavioral_test.dart
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/shared/services/pro_phase_advance.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/splash_boot_harness.dart';

void main() {
  late SplashBootHarness h;
  late ProviderContainer container;

  setUp(() async {
    h = SplashBootHarness();
    await h.setUp();
    container = ProviderContainer(overrides: h.overrides);
  });

  tearDown(() async {
    container.dispose();
    await h.tearDown();
  });

  test('with a session it reaches the advance body through the container, '
      'and releases the lock', () async {
    final generated = await advanceProPhaseIfExpiredIn(container);

    expect(generated, isFalse, reason: 'a non-PRO user generates nothing');
    expect(h.log.lines, ['advance:isPro'],
        reason: 'the body read the subscription service through the container '
            'and stopped at its first line');
    expect(phaseAdvanceInFlight, isNull, reason: 'the lock is released');
  });

  test('with no uid it returns false and never reads a provider', () async {
    HiveUserSession.debugCurrentUidResolverForTests = () => null;
    // The harness opened a session for kTestUserId; closing it makes the
    // bootstrap's "already open for this uid" shortcut unavailable.
    await HiveUserSession.closeAll();

    final generated = await advanceProPhaseIfExpiredIn(container);

    expect(generated, isFalse);
    expect(h.log.lines, isEmpty, reason: 'the bootstrap refused before any read');
    expect(phaseAdvanceInFlight, isNull);
    // Re-open so the shared tearDown can close a session it expects.
    await HiveUserSession.openForUser(kTestUserId);
  });

  test('a second call while the first holds the lock is refused (ifBusy)',
      () async {
    final first = advanceProPhaseIfExpiredIn(container);
    final second = await advanceProPhaseIfExpiredIn(container);
    await first;

    expect(second, isFalse);
    expect(h.log.lines, ['advance:isPro'],
        reason: 'only the call that held the lock ran the body');
  });

  // B-pass (OI-542): the reset seam completes the lock's completer; an advance
  // still in flight then reaches its own `finally`, which must not complete it
  // a second time (a StateError there replaced the advance's result).
  test('resetting the lock while an advance is in flight does not turn its '
      'end into a StateError', () async {
    final gate = Completer<void>();
    final running = withPhaseAdvanceLock<int>(() async {
      await gate.future;
      return 7;
    }, ifBusy: -1);
    debugResetAdvanceLockForTests();
    gate.complete();

    expect(await running, 7);
  });
}
