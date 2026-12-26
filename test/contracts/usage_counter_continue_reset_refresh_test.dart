// Diagnose a4d71c, round-1 review P2-a.
//
// The CONTINUE escape resets the daily usage counters through
// `DayRolloverObserver.resetUsageCountersInSession`. The three "N remaining"
// providers read Hive once per build, so one that was already built keeps
// yesterday's number unless the reset invalidates it (as `_doRolloverWithRef`
// does). This drives the real method with a real long-lived ref.

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/day_rollover_service.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';

class _RefCaptureWidget extends ConsumerStatefulWidget {
  const _RefCaptureWidget({required this.onCapture});
  final void Function(WidgetRef ref) onCapture;
  @override
  ConsumerState<_RefCaptureWidget> createState() => _State();
}

class _State extends ConsumerState<_RefCaptureWidget> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onCapture(ref);
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

void main() {
  // No Hive and no session on purpose: with no owner `checkAndResetCounters`
  // returns at once and the invalidation after it still runs, so this isolates
  // exactly the piece under test. The reset's own effect is pinned in
  // usage_counter_daily_reset_behavioral_test.dart (R1..R12).
  late Directory tempDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = Directory.systemTemp.createTempSync('usage_counter_refresh_');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveService.configBoxName); // init() stamps the date here
    HiveService.debugMarkInitializedForTests();
  });

  tearDownAll(() {
    // No Hive.close(): DayRolloverObserver.init() fires an un-awaited
    // configBox.put inside the test's fake-async zone, and close() would wait
    // on it forever. This file runs in its own isolate, so the open box dies
    // with it; only the temp dir is removed.
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  tearDown(() => DayRolloverObserver.instance.dispose());

  testWidgets(
      'the CONTINUE reset invalidates the three remaining-count providers',
      (tester) async {
    // Counting stand-ins for the three real providers: the question is only
    // whether the reset invalidates them (a rebuild on the next read). The real
    // providers read Hive and auth state, which a fake-zone test cannot close.
    var ai = 0, scan = 0, cart = 0;
    final completer = Completer<WidgetRef>();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        aiTextLogRemainingProvider.overrideWith((ref) => ++ai),
        scanMealRemainingProvider.overrideWith((ref) => ++scan),
        cartAuditorRemainingProvider.overrideWith((ref) => ++cart),
      ],
      child: _RefCaptureWidget(onCapture: completer.complete),
    ));
    await tester.pump();
    final ref = (await tester.runAsync(() => completer.future))!;

    DayRolloverObserver.instance.init(ref); // the app-root ref, as app.dart does
    try {
      // All three built BEFORE the reset (a tab that already watched them).
      ref.read(aiTextLogRemainingProvider);
      ref.read(scanMealRemainingProvider);
      ref.read(cartAuditorRemainingProvider);
      expect([ai, scan, cart], [1, 1, 1]);

      await tester.runAsync(
          () => DayRolloverObserver.instance.resetUsageCountersInSession());

      ref.read(aiTextLogRemainingProvider);
      ref.read(scanMealRemainingProvider);
      ref.read(cartAuditorRemainingProvider);
      expect([ai, scan, cart], [2, 2, 2],
          reason: 'each provider must be rebuilt after the reset, or a built '
              'one keeps yesterday\'s number');
    } finally {
      // init() starts the midnight timer; the binding checks for a pending
      // timer BEFORE tearDown runs, so dispose inside the test body.
      DayRolloverObserver.instance.dispose();
    }
  });
}
