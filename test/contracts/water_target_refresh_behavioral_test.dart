// c8e4f1: the water target follows the profile it is worked out from, and the
// urine colour is today's. The REAL providers, listened to as a mounted screen
// does, on real Hive.
//
// Run: TZ=Asia/Kolkata flutter test test/contracts/water_target_refresh_behavioral_test.dart
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/water_target_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/services/conversational_log_handler.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/profile_target_recompute.dart';

import '../helpers/hive_test_setup.dart';

/// The week strip of a day the test chooses: what the midnight rollover does to
/// the real one.
class _Week extends CalendarWeekNotifier {
  _Week(this.today);
  DateTime today;
  int builds = 0;
  @override
  List<CalendarDayData> build() {
    builds++;
    return [
      CalendarDayData(
          date: today,
          dayName: 'M',
          status: CalendarDayStatus.rest,
          isToday: true),
    ];
  }
}

void main() {
  late Directory dir;

  setUp(() async {
    dir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
  });

  tearDown(() async {
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(dir);
  });

  /// 80 kg, 3 days a week, moderate: 80 x 35 = 2800 ml.
  Map<String, dynamic> profile({bool complete = false}) {
    final p = <String, dynamic>{
      'current_weight_kg': 80.0,
      'lifestyle_activity': 'moderately_active',
      'days_per_week': 3,
    };
    if (!complete) return p;
    p.addAll({
      'height_cm': 178.0,
      'date_of_birth': '1995-06-15',
      'gender': 'male',
      'primary_goal': 'lose_fat',
      'pace_preference': 'balanced',
      'target_weight_kg': 70.0,
    });
    p.addAll(recomputeDerivedTargets(p, now: DateTime.now())!);
    return p;
  }

  Future<void> store(Map<String, dynamic> p) =>
      HiveService.instance.userBox.put('profile', p);

  group('the water target', () {
    ProviderContainer container({List<dynamic> extra = const []}) {
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue(kTestUserId),
        ...extra.cast(),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    /// What a mounted screen shows.
    int Function() shown(ProviderContainer c) {
      final sub = c.listen(waterTargetProvider, (_, _) {});
      return sub.read;
    }

    test('a weigh-in moves it at once (no target of the diet moves)', () async {
      await store(profile());
      final c = container();
      final target = shown(c);
      final profileShown = c.listen(userProfileProvider, (_, _) {});
      expect(target(), 2800);
      expect(profileShown.read()['current_weight_kg'], 80.0);
      final r = await c.read(weightLogNotifierProvider.notifier).logWeight(90);
      expect((r.wrote, r.targetsMoved), (true, false));
      expect(target(), 3150, reason: '90 kg x 35');
      expect(profileShown.read()['current_weight_kg'], 90.0);
    });

    test('a weigh-in that also recomputes the diet targets moves it',
        () async {
      await store(profile(complete: true));
      final c = container();
      final target = shown(c);
      expect(target(), 2800);
      await c.read(weightLogNotifierProvider.notifier).logWeight(90);
      expect(target(), 3150);
    });

    test('training days and the lifestyle, saved in the profile, move it',
        () async {
      await store(profile());
      final c = container();
      final target = shown(c);
      final notifier = c.read(userProfileProvider.notifier);
      await notifier.updateProfile({'days_per_week': 4});
      expect(target(), 3300);
      await notifier.updateProfile({'lifestyle_activity': 'active'});
      expect(target(), 3600);
    });

    test('a finished restore moves it, though the profile provider stays as it '
        'was', () async {
      await store(profile());
      final tick = _newTick();
      final c = container(extra: [
        restoreCompletedTickProvider.overrideWith((ref) => ref.watch(tick)),
      ]);
      final target = shown(c);
      expect(target(), 2800);
      await store({...profile(), 'current_weight_kg': 100.0});
      expect(target(), 2800, reason: 'a write behind the providers');
      c.read(tick.notifier).bump();
      expect(target(), 3500);
    });

    test("the user's own target stays through all of it", () async {
      await store(profile());
      await WaterTargetService.instance.setUserOverride(3000);
      final c = container();
      final target = shown(c);
      await c.read(weightLogNotifierProvider.notifier).logWeight(90);
      expect(target(), 3000);
    });
  });

  testWidgets('a weight told to the coach moves the target on screen',
      (tester) async {
    await tester.runAsync(() => store(profile()));
    late WidgetRef ref;
    await tester.pumpWidget(ProviderScope(
      overrides: [authUserIdTokenProvider.overrideWithValue(kTestUserId)],
      child: MaterialApp(home: Consumer(builder: (_, r, _) {
        ref = r;
        return Text('${r.watch(waterTargetProvider)} ml');
      })),
    ));
    expect(find.text('2800 ml'), findsOneWidget);
    final ok = await tester.runAsync(
        () => ConversationalLogHandler(ref).executeAction(PendingLogAction(
              id: 'w',
              type: LogActionType.weight,
              data: const {'weight_kg': 90},
              displayText: '90 kg',
            )));
    expect(ok, isTrue);
    await tester.pump();
    expect(find.text('3150 ml'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  group('the urine colour', () {
    final day = DateTime(2026, 12, 21);
    String key() => 'urine_color_${istDateStr(DateTime.now())}';
    Future<void> storeColour(int i) =>
        HiveService.instance.healthBox.put(key(), {'index': i});

    ({ProviderContainer c, _Week week, NotifierProvider<_Tick, int> tick, int Function() shown})
        open() {
      final week = _Week(day);
      final tick = _newTick();
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue(kTestUserId),
        calendarWeekProvider.overrideWith(() => week),
        restoreCompletedTickProvider.overrideWith((ref) => ref.watch(tick)),
      ]);
      addTearDown(c.dispose);
      return (
        c: c,
        week: week,
        tick: tick,
        shown: c.listen(urineColorProvider, (_, _) {}).read,
      );
    }

    test('a new day starts without one', () async {
      await storeColour(3);
      final o = open();
      expect(o.shown(), 3);
      // The stored row carries its day in the key: on the new day there is none.
      await HiveService.instance.healthBox.delete(key());
      expect(o.shown(), 3, reason: 'nothing has asked again yet');
      o.week.today = day.add(const Duration(days: 1));
      o.c.invalidate(calendarWeekProvider);
      expect(o.shown(), -1);
    });

    test('a week that changed within the day leaves a tap alone', () async {
      final o = open();
      expect(o.shown(), -1);
      o.c.read(urineColorProvider.notifier).state = 4; // tapped, not stored yet
      final builds = o.week.builds;
      o.c.invalidate(calendarWeekProvider); // a workout was saved
      expect(o.shown(), 4);
      expect(o.week.builds, builds + 1, reason: 'the week was built again');
    });

    test('a finished restore brings it back', () async {
      final o = open();
      expect(o.shown(), -1);
      await storeColour(2);
      o.c.read(o.tick.notifier).bump();
      expect(o.shown(), 2);
    });
  });
}

class _Tick extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

NotifierProvider<_Tick, int> _newTick() =>
    NotifierProvider<_Tick, int>(_Tick.new);
