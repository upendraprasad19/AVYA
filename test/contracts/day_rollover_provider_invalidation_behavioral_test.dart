// BEHAVIORAL contract for day_rollover_provider_invalidation:
//
// DayRolloverObserver.runRolloverNow(ref) is the public unconditional
// entry point (cold-start path from restoring_screen). After it completes:
//
//   1. configBox['last_known_date'] is updated to today's IST date.
//   2. Daily-scoped providers (e.g. waterIntakeProvider) are INVALIDATED,
//      so the next read rebuilds with fresh data for the new IST day.
//
// Design note — WidgetRef + testWidgets + runAsync:
//   runRolloverNow requires a real WidgetRef (it calls ref.invalidate on
//   ~20 providers). WidgetRef is a sealed class in flutter_riverpod — it
//   cannot be instantiated outside a widget tree.
//
//   We obtain a WidgetRef by mounting a ConsumerStatefulWidget inside a
//   ProviderScope, letting it capture `ref` in initState into a Completer,
//   then driving the rollover from the test body via `tester.runAsync()`.
//   `tester.runAsync()` is MANDATORY here: testWidgets runs inside
//   FakeAsync, which intercepts all Future machinery — Hive's async
//   `box.put()` calls would NEVER complete if awaited inside the
//   FakeAsync zone. runAsync escapes that zone to the real event loop.
//
// Observable assertions:
//   A. configBox['last_known_date'] updates from yesterday → today IST.
//   B. waterIntakeProvider rebuilds: after invalidation, reading the
//      provider returns the value in today's Hive key (not yesterday's).
//      Note: WaterIntakeNotifier.build() uses istDateStr(DateTime.now())
//      (raw DateTime.now(), NOT the test-clock seam), so water keys are
//      written with istDateStr(DateTime.now()) in these tests to match.
//
// Run: flutter test test/contracts/day_rollover_provider_invalidation_behavioral_test.dart

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/day_rollover_service.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/streak_progress_service.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/target_history_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/profile/providers/body_measurements_provider.dart';
import 'package:icanbefitter/features/profile/providers/measurement_prompt_provider.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposal_decisions_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/profile/providers/goal_forecast_provider.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/providers/goal_reached_provider.dart';
import 'package:icanbefitter/features/profile/providers/body_fat_prompt_provider.dart';
import 'package:icanbefitter/features/profile/services/body_fat_prompt_rules.dart';
import 'package:icanbefitter/features/profile/providers/photo_check_in_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/measurement_prompt_rules.dart';
import 'package:icanbefitter/features/profile/providers/weekly_report_data_provider.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import '../helpers/captains_log_fixture.dart';
import '../helpers/legacy_freeze_path.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this._tmp);
  final String _tmp;
  @override
  Future<String?> getApplicationDocumentsPath() async => _tmp;
  @override
  Future<String?> getTemporaryPath() async => _tmp;
}

void main() {
  // OI-674: this file pins the on-device freeze bodies (the old path).
  setUp(useLegacyFreezePath);
  late Directory tempDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = Directory.systemTemp.createTempSync('day_rollover_behavioral_');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    Hive.init(tempDir.path);
    await Hive.openBox(HiveService.exerciseBoxName);
    await Hive.openBox(HiveService.foodBoxName);
    await Hive.openBox(HiveService.syncBoxName);
    await Hive.openBox(HiveService.configBoxName);
    await Hive.openBox(HiveService.migrationBoxName);
    HiveService.debugMarkInitializedForTests();
    GuardedBox.testBypassOwnership = true;
    // a2d9f4: a signed-in app has a live auth uid; the providers that serve an
    // empty value on the '<anon>' token read it through this seam. It follows
    // the open session's owner, so there is never an auth/Hive disagreement.
    debugAuthUidResolverForTests = () => HiveUserSession.currentOwnerFullId;
  });

  tearDownAll(() async {
    GuardedBox.testBypassOwnership = false;
    debugAuthUidResolverForTests = null;
    await HiveUserSession.closeAll();
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  setUp(() async {
    // Close user sessions and clear shared boxes between tests.
    await HiveUserSession.closeAll();
    await HiveService.instance.configBox.clear();
    // Reset the DayRolloverObserver singleton: clears _ref + _attached so each
    // testWidgets body gets a clean singleton (no stale ref from prior test).
    DayRolloverObserver.instance.dispose();
  });

  tearDown(resetTestClock);

  const testUser = 'test-day-rollover-behav-0055-aabbccdd';

  // ── 'last_known_date' string literal (field _hiveKey is private) ───────────

  group('day_rollover_provider_invalidation', () {
    // ── Target history (plan nutrition-history T2) ──
    testWidgets('runRolloverNow records the targets in force in the target history',
        (tester) async {
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(testUser);
        await HiveService.instance.userBox.put('profile', {
          'daily_calories': 2540,
          'protein_grams': 140,
          'carb_grams': 300,
          'fat_grams': 70,
        });
        await HiveService.instance.userBox.delete(TargetHistoryService.boxKey);
      });
      expect(TargetHistoryService.read(), isEmpty,
          reason: 'a direct profile put has no trigger');

      final refCompleter =
          Completer<({WidgetRef ref, ProviderContainer container})>();
      await tester.pumpWidget(
        ProviderScope(
          child: _RefCaptureWidget(onCapture: refCompleter.complete),
        ),
      );
      await tester.pump();
      final captured = await tester.runAsync(() => refCompleter.future);
      await tester.runAsync(() async {
        await DayRolloverObserver.instance.runRolloverNow(captured!.ref);
      });

      expect(TargetHistoryService.read().single.calories, 2540);
    });

    // ── OI-348 P3: the rollover heals a rescue refund a crash dropped ──
    testWidgets(
        'runRolloverNow gives back the freeze of a rescued day with no marker',
        (tester) async {
      setTestClockTo(DateTime.utc(2026, 9, 25, 4, 30)); // Fri 25, 10:00 IST
      const wed = '2026-09-23';
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(testUser);
        await HiveService.instance.workoutBox.put('schedule_$wed', {
          'date': wed,
          'type': 'rest',
          'status': 'rest',
          'workout_name': 'Rest Day',
          'exercises': <Map<String, dynamic>>[],
          DaySwapRules.rescuedIntoKey: '2026-09-25',
        });
        await HiveService.instance.userBox.put('progress', {
          'streak_freezes_available': 0,
          'streak_freeze_used_dates': [wed],
          'streak_freezes_last_refill': '2026-09-21',
        });
      });

      final refCompleter =
          Completer<({WidgetRef ref, ProviderContainer container})>();
      await tester.pumpWidget(
        ProviderScope(
          child: _RefCaptureWidget(onCapture: refCompleter.complete),
        ),
      );
      await tester.pump();
      final captured = await tester.runAsync(() => refCompleter.future);
      await tester.runAsync(() async {
        await DayRolloverObserver.instance.runRolloverNow(captured!.ref);
      });

      final progress =
          UserRepository.instance.getProgress() ?? const <String, dynamic>{};
      expect(progress['streak_freeze_used_dates'],
          contains(FreezeLedger.marker(wed)),
          reason: 'the rollover runs settleRescueRefunds (B-pass seat B M39)');
      expect(progress['streak_freezes_available'], 1);
    });

    // ── Test A: configBox['last_known_date'] updates from yesterday → today ──

    testWidgets(
        'runRolloverNow updates last_known_date in configBox from yesterday to today',
        (tester) async {
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(testUser);
      });

      final configBox = HiveService.instance.configBox;

      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      final yesterdayStr = istDateStr(yesterday);
      final todayStr = istTodayStr();
      expect(yesterdayStr, isNot(equals(todayStr)),
          reason: 'precondition: yesterday IST ≠ today IST');

      // Seed configBox with yesterday as the last known date.
      await tester.runAsync(() async {
        await configBox.put('last_known_date', yesterdayStr);
      });
      expect(configBox.get('last_known_date'), yesterdayStr,
          reason: 'precondition: yesterday stored');

      // Capture the WidgetRef from the widget tree.
      final refCompleter =
          Completer<({WidgetRef ref, ProviderContainer container})>();

      await tester.pumpWidget(
        ProviderScope(
          child: _RefCaptureWidget(onCapture: refCompleter.complete),
        ),
      );
      await tester.pump(); // process initState + postFrameCallback
      final captured = await tester.runAsync(() => refCompleter.future);

      // Drive rollover on the real event loop (escapes FakeAsync so Hive IO
      // futures complete normally).
      await tester.runAsync(() async {
        await DayRolloverObserver.instance.runRolloverNow(captured!.ref);
      });

      final storedDateA = configBox.get('last_known_date') as String?;

      expect(storedDateA, todayStr,
          reason:
              'runRolloverNow must update configBox["last_known_date"] '
              'to today\'s IST date string');
      // Also verify directly from the box:
      expect(configBox.get('last_known_date'), todayStr,
          reason: 'configBox must persist the new date');
    });

    // ── Test B: waterIntakeProvider returns 0 when only yesterday has water ──

    testWidgets(
        'waterIntakeProvider rebuilds to 0 after rollover when only '
        "yesterday's water was written", (tester) async {
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(testUser);
      });

      final configBox = HiveService.instance.configBox;
      final healthBox = HiveService.instance.healthBox;

      await tester.runAsync(() async {
        await healthBox.clear();
      });

      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      final yesterdayStr = istDateStr(yesterday);
      // WaterIntakeNotifier.build() uses istDateStr(DateTime.now()) — no seam.
      final todayStr = istDateStr(DateTime.now());

      // Write 2000ml for YESTERDAY only.
      await tester.runAsync(() async {
        await healthBox.put('water_ml_$yesterdayStr', 2000);
        await configBox.put('last_known_date', yesterdayStr);
      });
      expect(healthBox.get('water_ml_$todayStr'), isNull,
          reason: "precondition: today's water key absent");

      // Capture the WidgetRef and ProviderContainer.
      final refCompleter = Completer<({WidgetRef ref, ProviderContainer container})>();

      await tester.pumpWidget(
        ProviderScope(
          child: _RefCaptureWidget(
            onCapture: refCompleter.complete,
          ),
        ),
      );
      await tester.pump();
      final captured = await tester.runAsync(() => refCompleter.future);

      // Pre-rollover: waterIntakeProvider returns 0 for today.
      final waterBefore = captured!.container.read(waterIntakeProvider);
      expect(waterBefore, 0,
          reason:
              "today's water key absent → waterIntakeProvider = 0 before rollover");

      // Rollover — invalidates waterIntakeProvider.
      await tester.runAsync(() async {
        await DayRolloverObserver.instance.runRolloverNow(captured.ref);
      });

      final storedDate = configBox.get('last_known_date') as String?;
      // After invalidation, re-read provider (rebuilds from Hive).
      final waterAfter = captured.container.read(waterIntakeProvider);

      expect(storedDate, todayStr,
          reason: 'last_known_date must be today after rollover');
      expect(waterAfter, 0,
          reason:
              "waterIntakeProvider must rebuild to 0 after rollover when "
              "today's water_ml key has no data");
    });

    // ── Test C: waterIntakeProvider returns today's value when it was pre-written ──

    testWidgets(
        "waterIntakeProvider rebuilds with today's 750ml after rollover "
        'when the key was pre-written to healthBox', (tester) async {
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(testUser);
      });

      final configBox = HiveService.instance.configBox;
      final healthBox = HiveService.instance.healthBox;

      await tester.runAsync(() async {
        await healthBox.clear();
      });

      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      final yesterdayStr = istDateStr(yesterday);
      // WaterIntakeNotifier.build() uses istDateStr(DateTime.now()) — no seam.
      final todayStr = istDateStr(DateTime.now());

      // Write water for both days.
      await tester.runAsync(() async {
        await healthBox.put('water_ml_$yesterdayStr', 1500);
        await healthBox.put('water_ml_$todayStr', 750);
        // Seed configBox with yesterday (simulates stale state).
        await configBox.put('last_known_date', yesterdayStr);
      });

      // Capture the WidgetRef and ProviderContainer.
      final refCompleter = Completer<({WidgetRef ref, ProviderContainer container})>();

      await tester.pumpWidget(
        ProviderScope(
          child: _RefCaptureWidget(
            onCapture: refCompleter.complete,
          ),
        ),
      );
      await tester.pump();
      final captured = await tester.runAsync(() => refCompleter.future);

      // Rollover — invalidates waterIntakeProvider.
      await tester.runAsync(() async {
        await DayRolloverObserver.instance.runRolloverNow(captured!.ref);
      });

      final storedDate = configBox.get('last_known_date') as String?;
      final waterAfter = captured!.container.read(waterIntakeProvider);

      expect(storedDate, todayStr,
          reason: 'last_known_date must be today after rollover');
      expect(waterAfter, 750,
          reason:
              "waterIntakeProvider must rebuild with today's 750ml after "
              'runRolloverNow invalidates the provider');
    });

    // ── Test D: streakFreezeProvider (bug 9c8958) ──────────────────────
    //
    // Regression test for the missing ref.invalidate(streakFreezeProvider)
    // in _doRolloverWithRef. Isolates the invalidation gap from
    // StreakProgressService.refillIfNewWeek (which already runs correctly
    // inside runRolloverNow and is NOT what was broken) by comparing the
    // provider's post-rollover value against a fresh ground-truth read of
    // UserRepository.getProgress() taken at the same point, rather than
    // hard-coding an expected count — robust to whatever refillIfNewWeek
    // itself does on the day the suite happens to run.

    testWidgets(
        'streakFreezeProvider rebuilds from Hive after rollover, not the '
        'value cached before a freeze count changed', (tester) async {
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(testUser);
      });

      // Baseline: 0 freezes available (distinct from whatever value
      // follows, so staleness is observable).
      await tester.runAsync(() async {
        await UserRepository.instance
            .updateProgress({'streak_freezes_available': 0});
      });

      final refCompleter =
          Completer<({WidgetRef ref, ProviderContainer container})>();
      await tester.pumpWidget(
        ProviderScope(
          child: _RefCaptureWidget(onCapture: refCompleter.complete),
        ),
      );
      await tester.pump();
      final captured = await tester.runAsync(() => refCompleter.future);

      final before = captured!.container.read(streakFreezeProvider);
      expect(before, 0,
          reason: 'precondition: streak_freezes_available=0 (clamped)');

      // Simulate a refill landing directly in Hive while the provider is
      // already cached from the read above (mirrors what
      // refillIfNewWeek/reckonStreakDecayAndPersist do for real, without
      // depending on today being a Monday).
      await tester.runAsync(() async {
        await UserRepository.instance
            .updateProgress({'streak_freezes_available': 1});
      });

      final stillCached = captured.container.read(streakFreezeProvider);
      expect(stillCached, 0,
          reason:
              'Riverpod serves the CACHED value until invalidated — this is '
              'the staleness the founder observed (had to restart the app)');

      await tester.runAsync(() async {
        await DayRolloverObserver.instance.runRolloverNow(captured.ref);
      });

      // B-pass finding 2 (docs/reviews/b6f1837bf486-review.md): derive the
      // clamp ceiling the SAME way StreakFreezeNotifier.build() does
      // (isPro ? 3 : 1), rather than hardcoding 1 — safe today only because
      // this test never grants PRO, but a hardcoded cap would silently
      // diverge from the real provider's contract the moment it did.
      final capForGroundTruth =
          captured.container.read(subscriptionInfoProvider).isPro ? 3 : 1;
      final groundTruth = ((UserRepository.instance.getProgress()
                  ?['streak_freezes_available']) as int? ??
              1)
          .clamp(0, capForGroundTruth);
      final afterValue = captured.container.read(streakFreezeProvider);

      expect(afterValue, groundTruth,
          reason:
              'runRolloverNow must invalidate streakFreezeProvider so it '
              'rebuilds from the CURRENT Hive progress value');
      expect(afterValue, isNot(0),
          reason:
              'must have actually moved off the stale cached 0 — a '
              'ground-truth comparison that trivially stayed at 0 would '
              'prove nothing (StreakFreezeNotifier never lowers this value '
              'on its own)');
    });

    // ── Test E: weeklyNutritionProvider (bug bae4dd) ────────────────────
    //
    // Regression test for the missing ref.invalidate(weeklyNutritionProvider)
    // in _doRolloverWithRef. WeeklyNutritionNotifier.build() always computes
    // weekStart fresh from DateTime.now() — the bug is not stale week-math,
    // it's that nothing tells the cached NotifierProvider to rebuild at all,
    // so a raw Hive write is invisible to it until something invalidates it.

    testWidgets(
        'weeklyNutritionProvider rebuilds to reflect a new nutritionBox '
        'entry after rollover', (tester) async {
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(testUser);
      });

      final nutritionBox = HiveService.instance.nutritionBox;
      await tester.runAsync(() async {
        await nutritionBox.clear();
      });

      final refCompleter =
          Completer<({WidgetRef ref, ProviderContainer container})>();
      await tester.pumpWidget(
        ProviderScope(
          child: _RefCaptureWidget(onCapture: refCompleter.complete),
        ),
      );
      await tester.pump();
      final captured = await tester.runAsync(() => refCompleter.future);

      final before = captured!.container.read(weeklyNutritionProvider);
      expect(before.avgCalories, 0,
          reason: 'precondition: empty nutritionBox → avgCalories 0');

      // Write a log entry for "today" using the SAME clock
      // (DateTime.now()) WeeklyNutritionNotifier.build() uses for its
      // weekStart math — avoids any device-timezone-vs-IST skew, which is
      // orthogonal to the invalidation gap this test targets.
      await tester.runAsync(() async {
        await nutritionBox.put('nlog_test_today', {
          // The shape every writer stores: an IST day key (a full timestamp
          // is not a day key and is counted nowhere since nutrition-history).
          'date': istDateStr(DateTime.now()),
          'total_calories': 850,
          'total_protein': 40,
        });
      });

      final stillCached = captured.container.read(weeklyNutritionProvider);
      expect(stillCached.avgCalories, 0,
          reason:
              'Riverpod serves the CACHED WeeklyNutritionData until '
              'invalidated, even though nutritionBox now has a row build() '
              'would pick up on a fresh build');

      await tester.runAsync(() async {
        await DayRolloverObserver.instance.runRolloverNow(captured.ref);
      });

      final afterValue = captured.container.read(weeklyNutritionProvider);
      expect(afterValue.avgCalories, 850,
          reason:
              'runRolloverNow must invalidate weeklyNutritionProvider so it '
              'rebuilds and picks up the 850-calorie entry written while '
              'the old build was cached');
    });

    // ── Test F: weeklyReportDataProvider (bug b1bfea) ───────────────────
    //
    // Its 7-day window hangs on the clock alone. A log reaches the provider by
    // itself (it listens to its boxes, OI-267, ed1410); a new day writes
    // nothing, so only the rollover can move the window. Nothing is written
    // here: a new series object is the proof that it was built again.

    testWidgets('weeklyReportDataProvider is built again by a rollover, without '
        'any log', (tester) async {
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(testUser);
        await HiveService.instance.healthBox.clear();
      });

      final refCompleter =
          Completer<({WidgetRef ref, ProviderContainer container})>();
      await tester.pumpWidget(
        ProviderScope(
          child: _RefCaptureWidget(onCapture: refCompleter.complete),
        ),
      );
      await tester.pump();
      final captured = await tester.runAsync(() => refCompleter.future);

      final before = captured!.container.read(weeklyReportDataProvider);
      await tester.runAsync(pumpEventQueue);
      expect(captured.container.read(weeklyReportDataProvider), same(before),
          reason: 'precondition: kept while nothing is written');

      await tester.runAsync(() async {
        await DayRolloverObserver.instance.runRolloverNow(captured.ref);
      });

      expect(captured.container.read(weeklyReportDataProvider),
          isNot(same(before)),
          reason: 'runRolloverNow must invalidate weeklyReportDataProvider');
    });

    // ── Test H: photoCheckInProvider (weight photo timeline, slice 1) ────
    //
    // "Done this week" is judged against Monday 00:00 IST with no write in
    // between: a photo taken on Sunday is this week's check-in until midnight
    // and last week's after it. Only the rollover tells the cached provider
    // that the week moved.

    testWidgets(
        'a rollover from Sunday into Monday IST reopens the weekly photo '
        'check-in', (tester) async {
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(testUser);
        // Sunday 6 Dec 2026, 20:00 IST = 14:30 UTC.
        await HiveService.instance.userBox.put('progress_photo_index', [
          {
            'id': 'p1',
            'storage_path': '$testUser/p1.jpg',
            'body_area': 'checkin',
            'taken_at': '2026-12-06T14:30:00.000Z',
            'weight_kg_at_time': null,
            'created_at': '2026-12-06T14:30:00.000Z',
          }
        ]);
        await HiveService.instance.configBox
            .put('last_known_date', '2026-12-06');
      });
      setTestClockTo(DateTime.utc(2026, 12, 6, 17)); // Sunday 22:30 IST

      final refCompleter =
          Completer<({WidgetRef ref, ProviderContainer container})>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authUserIdTokenProvider.overrideWithValue(testUser)],
          child: _RefCaptureWidget(onCapture: refCompleter.complete),
        ),
      );
      await tester.pump();
      final captured = await tester.runAsync(() => refCompleter.future);
      final c = captured!.container;
      final sub = c.listen(photoCheckInProvider, (_, _) {});
      addTearDown(sub.close);

      expect(c.read(photoCheckInProvider).doneThisWeek, isTrue,
          reason: "precondition: Sunday's photo is this week's check-in");

      setTestClockTo(DateTime.utc(2026, 12, 6, 19)); // Monday 00:30 IST
      expect(c.read(photoCheckInProvider).doneThisWeek, isTrue,
          reason: 'cached: nothing has told the provider the week moved');

      await tester.runAsync(() async {
        await DayRolloverObserver.instance.runRolloverNow(captured.ref);
      });

      expect(c.read(photoCheckInProvider).doneThisWeek, isFalse,
          reason: 'runRolloverNow must invalidate photoCheckInProvider: the '
              'new IST week has no photo yet');
    });

    // ── Test I: goalReachedProvider (weight photo timeline, slice 3b) ────
    //
    // The "target reached" card may show for 6 days after the day the target
    // was reached, with no write in between: only the rollover tells the
    // cached provider that the seventh day has begun.

    testWidgets(
        'a rollover into the seventh day after the target was reached '
        'removes the "target reached" card', (tester) async {
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(testUser);
        await HiveService.instance.userBox.put('profile', {
          'primary_goal': 'lose_fat',
          'target_weight_kg': 78.0,
        });
        await HiveService.instance.healthBox.put('weight_2026-12-05', {
          'date': '2026-12-05',
          'type': 'weight_log',
          'weight_kg': 80.0,
        });
        await HiveService.instance.healthBox.put('weight_2026-12-06', {
          'date': '2026-12-06',
          'type': 'weight_log',
          'weight_kg': 77.5,
        });
        await HiveService.instance.configBox
            .put('last_known_date', '2026-12-12');
      });
      setTestClockTo(DateTime.utc(2026, 12, 12, 17)); // 12 Dec 22:30 IST

      final refCompleter =
          Completer<({WidgetRef ref, ProviderContainer container})>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authUserIdTokenProvider.overrideWithValue(testUser)],
          child: _RefCaptureWidget(onCapture: refCompleter.complete),
        ),
      );
      await tester.pump();
      final captured = await tester.runAsync(() => refCompleter.future);
      final c = captured!.container;
      final sub = c.listen(goalReachedProvider, (_, _) {});
      addTearDown(sub.close);

      expect(c.read(goalReachedProvider), isNotNull,
          reason: 'precondition: reached on 6 Dec, today is 12 Dec (day 6)');

      setTestClockTo(DateTime.utc(2026, 12, 12, 19)); // 13 Dec 00:30 IST
      expect(c.read(goalReachedProvider), isNotNull,
          reason: 'cached: nothing has told the provider the day moved');

      await tester.runAsync(() async {
        await DayRolloverObserver.instance.runRolloverNow(captured.ref);
      });

      expect(c.read(goalReachedProvider), isNull,
          reason: 'runRolloverNow must invalidate goalReachedProvider: the '
              'seventh day is outside the window');
    });

    // ── Test I2: bodyFatPromptProvider (the Home body fat card) ──────────
    testWidgets('a rollover into day 25 brings the free photo card',
        (tester) async {
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(testUser);
        await HiveService.instance.userBox.delete('free_body_fat_used');
        await HiveService.instance.userBox.put('profile', {
          'onboarding_completed_at': '2026-11-18T04:00:00.000Z',
          'date_of_birth': '1995-06-15',
        });
        await HiveService.instance.configBox
            .put('last_known_date', '2026-12-12');
      });
      setTestClockTo(DateTime.utc(2026, 12, 12, 17)); // 12 Dec 22:30 IST

      final refCompleter =
          Completer<({WidgetRef ref, ProviderContainer container})>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authUserIdTokenProvider.overrideWithValue(testUser),
            freeBodyFatReaderProvider.overrideWithValue(
                (_) async => (used: false, attempts: 0, todayAttempts: 0)),
          ],
          child: _RefCaptureWidget(onCapture: refCompleter.complete),
        ),
      );
      await tester.pump();
      final captured = await tester.runAsync(() => refCompleter.future);
      final c = captured!.container;
      final sub = c.listen(bodyFatPromptProvider, (_, _) {});
      addTearDown(sub.close);
      Future<void> answered() async {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }

      await answered();
      expect(c.read(bodyFatPromptProvider), BodyFatPrompt.none,
          reason: 'precondition: day 24');

      setTestClockTo(DateTime.utc(2026, 12, 12, 19)); // 13 Dec, day 25
      await tester.runAsync(() async {
        await DayRolloverObserver.instance.runRolloverNow(captured.ref);
      });
      await answered();

      expect(c.read(bodyFatPromptProvider), BodyFatPrompt.freePhoto);
    });

    // ── Test J: goalForecastProvider (AS1b3, the one forecast sentence) ──
    //
    // The forecast reads "today" in its build: the printed date and the week
    // count move with the day, with no write in between. Neither source
    // provider is invalidated at midnight, so only the rollover tells it.

    testWidgets(
        'a rollover moves the forecast sentence\'s date by the day that '
        'passed', (tester) async {
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(testUser);
        await HiveService.instance.userBox.put('profile', {
          'primary_goal': 'lose_fat',
          'current_weight_kg': 80.0,
          'target_weight_kg': 70.0,
        });
        await HiveService.instance.configBox
            .put('last_known_date', '2026-06-20');
      });
      setTestClockTo(DateTime.utc(2026, 6, 20, 17)); // 20 Jun 22:30 IST

      final refCompleter =
          Completer<({WidgetRef ref, ProviderContainer container})>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authUserIdTokenProvider.overrideWithValue(testUser)],
          child: _RefCaptureWidget(onCapture: refCompleter.complete),
        ),
      );
      await tester.pump();
      final captured = await tester.runAsync(() => refCompleter.future);
      final c = captured!.container;
      final sub = c.listen(goalForecastProvider, (_, _) {});
      addTearDown(sub.close);

      // 80 to 70 at 0.4 kg a week: 175 days. From 20 June: 12 December.
      const before =
          "At your chosen pace you'll reach 70 kg around 12 Dec 2026 (25 weeks)";
      const after =
          "At your chosen pace you'll reach 70 kg around 13 Dec 2026 (25 weeks)";
      expect(c.read(goalForecastProvider)?.sentence, before,
          reason: 'precondition: today is 20 June');

      setTestClockTo(DateTime.utc(2026, 6, 20, 19)); // 21 Jun 00:30 IST
      expect(c.read(goalForecastProvider)?.sentence, before,
          reason: 'cached: nothing has told the provider the day moved');

      await tester.runAsync(() async {
        await DayRolloverObserver.instance.runRolloverNow(captured.ref);
      });

      expect(c.read(goalForecastProvider)?.sentence, after,
          reason: 'runRolloverNow must invalidate goalForecastProvider: the '
              'date is counted from the new day');
    });

    testWidgets(
        'with no reader the rollover\'s invalidate does not create the '
        'forecast provider', (tester) async {
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(testUser);
        await HiveService.instance.configBox
            .put('last_known_date', '2026-06-20');
      });
      setTestClockTo(DateTime.utc(2026, 6, 20, 19)); // 21 Jun 00:30 IST

      final refCompleter =
          Completer<({WidgetRef ref, ProviderContainer container})>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authUserIdTokenProvider.overrideWithValue(testUser)],
          child: _RefCaptureWidget(onCapture: refCompleter.complete),
        ),
      );
      await tester.pump();
      final captured = await tester.runAsync(() => refCompleter.future);
      final c = captured!.container;
      expect(c.exists(goalForecastProvider), isFalse);

      await tester.runAsync(() async {
        await DayRolloverObserver.instance.runRolloverNow(captured.ref);
      });

      expect(c.exists(goalForecastProvider), isFalse,
          reason: 'the switch is off: nobody reads the forecast, and the '
              'rollover must not build it');
      // Control: a read does create it.
      c.read(goalForecastProvider);
      expect(c.exists(goalForecastProvider), isTrue);
    });

    // ── Test K: captainsLogProvider (AS2b1) ──
    //
    // It is not in the rollover's list: it follows two providers that are.
    testWidgets('the rollover rebuilds a watched Captain\'s Log from the boxes',
        (tester) async {
      final rows = eightWeeks();
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(testUser);
        await HiveService.instance.nutritionBox.putAll(rows.food);
        await HiveService.instance.workoutBox.putAll(rows.workouts);
      });
      final refCompleter =
          Completer<({WidgetRef ref, ProviderContainer container})>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authUserIdTokenProvider.overrideWithValue(testUser)],
          child: _RefCaptureWidget(onCapture: refCompleter.complete),
        ),
      );
      await tester.pump();
      final captured = await tester.runAsync(() => refCompleter.future);
      final c = captured!.container;
      final sub = c.listen(captainsLogProvider, (_, _) {});
      addTearDown(sub.close);
      int goodDays() => (sub
              .read()!
              .entries
              .singleWhere((e) => e.kind == CaptainsLogKind.loggingDays)
              .reading! as LoggingDaysReading)
          .goodDays;
      expect(goodDays(), 11);
      await tester.runAsync(() async {
        await HiveService.instance.nutritionBox
            .put('nlog_late', mealRow(daysAgo(12), 'dinner', ['Dal']));
      });
      expect(goodDays(), 11, reason: 'nothing has told it yet');
      await tester.runAsync(() async {
        await DayRolloverObserver.instance.runRolloverNow(captured.ref);
      });
      expect(goodDays(), 12);
    });

    // ── Test L: proposalsProvider (AS3a) ──
    //
    // Not in the rollover's list either: it follows `calendarWeekProvider`.
    // A "not now" made today is back after 14 IST days, with no write between.
    testWidgets('the rollover brings a declined proposal back on its day',
        (tester) async {
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(testUser);
      });
      setTestClockTo(DateTime.utc(2026, 12, 21, 6, 30)); // noon IST
      addTearDown(resetTestClock);
      final refCompleter =
          Completer<({WidgetRef ref, ProviderContainer container})>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authUserIdTokenProvider.overrideWithValue(testUser),
            proposalCandidatesProvider.overrideWith((_) => const [
                  Proposal(
                      code: ProposalCode.fixture,
                      key: 'fixture',
                      reason: 'r',
                      fullChange: 'f'),
                ]),
          ],
          child: _RefCaptureWidget(onCapture: refCompleter.complete),
        ),
      );
      await tester.pump();
      final captured = await tester.runAsync(() => refCompleter.future);
      final c = captured!.container;
      final sub = c.listen(proposalsProvider, (_, _) {});
      addTearDown(sub.close);
      expect(sub.read().map((p) => p.code), [ProposalCode.fixture]);
      c.read(proposalDecisionsProvider.notifier).decide(
          ProposalCode.fixture, 'fixture', ProposalDecisionKind.notNow);
      expect(sub.read(), isEmpty);
      setTestClockTo(DateTime.utc(2027, 1, 4, 6, 30)); // 14 IST days later
      expect(sub.read(), isEmpty, reason: 'nothing has told it yet');
      await tester.runAsync(() async {
        await DayRolloverObserver.instance.runRolloverNow(captured.ref);
      });
      expect(sub.read().map((p) => p.code), [ProposalCode.fixture]);
    });

    // ── Test G: bodyMeasurementsProvider (L2b Landing B) ────────────────
    //
    // "Due" depends on the clock: an entry 27 days old is not due today and is
    // due tomorrow, with no write in between. Only the rollover can tell the
    // cached history (and, through its watch, the prompt) that the day moved.
    // The history state deliberately has no value equality: with one, the
    // rebuilt (equal) state would not notify the prompt and it would stay
    // `none` until something else rebuilt it.

    testWidgets(
        'with the measurements flag ON a rollover that moves the clock one '
        'day turns a 27-day-old entry from none into due', (tester) async {
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(testUser);
        await HiveService.instance.configBox
            .put('enable_body_measurements', true);
        await HiveService.instance.userBox.put(
            'profile', {'onboarding_completed_at': '2026-07-01T00:00:00Z'});
        await HiveService.instance.healthBox.put('measurement_2026-09-15', {
          'id': 'meas_1',
          'date': '2026-09-15',
          'waist': 80.0,
          'updated_at_ms': 1,
        });
        await HiveService.instance.configBox
            .put('last_known_date', '2026-10-11');
      });
      setTestClockTo(DateTime.utc(2026, 10, 12, 6)); // IST 2026-10-12: 27 days

      final refCompleter =
          Completer<({WidgetRef ref, ProviderContainer container})>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authUserIdTokenProvider.overrideWithValue(testUser)],
          child: _RefCaptureWidget(onCapture: refCompleter.complete),
        ),
      );
      await tester.pump();
      final captured = await tester.runAsync(() => refCompleter.future);
      final c = captured!.container;
      final sub = c.listen(measurementPromptProvider, (_, _) {});
      addTearDown(sub.close);

      expect(c.read(measurementPromptProvider), MeasurementPrompt.none,
          reason: 'precondition: 27 days is not due');

      setTestClockTo(DateTime.utc(2026, 10, 13, 6)); // IST 2026-10-13: 28 days
      expect(c.read(measurementPromptProvider), MeasurementPrompt.none,
          reason: 'cached: nothing has told the prompt the day moved');

      await tester.runAsync(() async {
        await DayRolloverObserver.instance.runRolloverNow(captured.ref);
      });

      expect(c.read(measurementPromptProvider), MeasurementPrompt.due,
          reason: 'runRolloverNow must invalidate bodyMeasurementsProvider; '
              'the prompt follows through its watch');
    });

    testWidgets(
        'with the measurements flag OFF a rollover creates neither '
        'measurements provider', (tester) async {
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(testUser);
        await HiveService.instance.configBox
            .put('last_known_date', '2026-10-11');
        // The flag defaults ON since 2026-10-16: this row is about the OFF path.
        // Today the rollover only invalidates, so the row cannot observe the
        // flag; storing false states its premise and keeps it honest if the
        // rollover ever reads the flag.
        await HiveService.instance.configBox
            .put('enable_body_measurements', false);
      });
      setTestClockTo(DateTime.utc(2026, 10, 13, 6));

      final created = _Created();
      final refCompleter =
          Completer<({WidgetRef ref, ProviderContainer container})>();
      await tester.pumpWidget(
        ProviderScope(
          observers: [created],
          overrides: [authUserIdTokenProvider.overrideWithValue(testUser)],
          child: _RefCaptureWidget(onCapture: refCompleter.complete),
        ),
      );
      await tester.pump();
      final captured = await tester.runAsync(() => refCompleter.future);
      // Control: the observer sees a provider this container creates.
      captured!.container.read(waterIntakeProvider);
      expect(created.saw(waterIntakeProvider), isTrue);

      await tester.runAsync(() async {
        await DayRolloverObserver.instance.runRolloverNow(captured.ref);
      });

      expect(created.saw(bodyMeasurementsProvider), isFalse);
      expect(created.saw(measurementPromptProvider), isFalse);
    });
  });
}

final class _Created extends ProviderObserver {
  final List<ProviderBase<Object?>> providers = [];

  @override
  void didAddProvider(ProviderObserverContext context, Object? value) {
    providers.add(context.provider);
  }

  bool saw(ProviderBase<Object?> p) => providers.contains(p);
}

// ── Widget bridge to obtain a real WidgetRef + ProviderContainer ──────────
//
// runRolloverNow(WidgetRef ref) calls ref.invalidate(...) on ~20 Riverpod
// providers. WidgetRef is a sealed class in flutter_riverpod — it is NOT
// implementable outside a widget tree and ProviderContainer does NOT
// implement it.
//
// Strategy: mount a minimal ConsumerStatefulWidget inside ProviderScope.
// In initState, schedule a postFrameCallback that fires after the first
// build (ensuring ProviderScope.containerOf(context) is valid), then
// completes the Completer with both the WidgetRef and ProviderContainer.
// The test body awaits the Completer via tester.runAsync() to escape
// FakeAsync, then drives the rollover with tester.runAsync() to ensure
// Hive IO futures complete normally.

typedef _CaptureCallback = void Function(
    ({WidgetRef ref, ProviderContainer container}) captured);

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
      final container = ProviderScope.containerOf(context);
      widget.onCapture((ref: ref, container: container));
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
