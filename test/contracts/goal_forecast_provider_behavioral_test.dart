// AS1b3 (OI-711), T2: `goalForecastProvider` over real Hive, with the REAL
// profile and weigh-in providers (only the auth token and, where a case needs
// it, the restore tick are overridden). The day rollover is Test J of
// day_rollover_provider_invalidation_behavioral_test.dart (it needs a
// WidgetRef); the sign-out windows are a case in
// signed_out_provider_rebuild_behavioral_test.dart.
// Plan docs/plans/athlete-state-as1b3.md.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/goal_forecast_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/one_forecast_fixture.dart';

Future<void> _seed(OneForecastState s) async {
  final hive = HiveService.instance;
  await hive.healthBox.clear();
  await hive.healthBox.putAll(s.healthRows);
  await hive.userBox.put('profile', s.profile);
}

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await setUpHiveForTests();
    setTestClockTo(kOneForecastNow);
    SyncService.pausedForSimulation = true;
  });

  tearDown(() async {
    SyncService.pausedForSimulation = false;
    resetTestClock();
    await tearDownHiveForTests(tmp);
  });

  ProviderContainer container({
    String token = kTestUserId,
    int Function()? tick,
  }) {
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue(token),
      if (tick != null)
        restoreCompletedTickProvider.overrideWith((ref) => tick()),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  group('the guards', () {
    test('anonymous: null, and neither source provider is created', () async {
      await _seed(kPlanOnlyState);
      final c = container(token: '<anon>');
      expect(c.read(goalForecastProvider), isNull);
      expect(c.exists(userProfileProvider), isFalse);
      expect(c.exists(weightHistoryProvider), isFalse);
      // Control: signed in, the same boxes give the view and both exist.
      final d = container();
      expect(d.read(goalForecastProvider)?.sentence, kPlanOnlyState.sentence);
      expect(d.exists(userProfileProvider), isTrue);
      expect(d.exists(weightHistoryProvider), isTrue);
    });

    test('a token with no open Hive session: null, and neither source is '
        'created', () async {
      await _seed(kPlanOnlyState);
      await HiveUserSession.closeAll();
      expect(HiveUserSession.currentOwnerFullId, isNull);
      final c = container();
      expect(c.read(goalForecastProvider), isNull);
      expect(c.exists(userProfileProvider), isFalse);
      expect(c.exists(weightHistoryProvider), isFalse);
    });
  });

  group('the view from the stored profile and weigh-ins', () {
    for (final s in kOneForecastStates) {
      test('${s.name}: the fixture sentence', () async {
        await _seed(s);
        final v = container().read(goalForecastProvider)!;
        expect(v.forecast.kind, s.kind);
        expect(v.sentence, s.sentence);
        expect(v.weightKg, s.weightKg);
      });
    }

    test('an empty profile and no weigh-in: a view with no sentence', () async {
      final v = container().read(goalForecastProvider)!;
      expect(v.forecast.kind, ForecastKind.none);
      expect(v.sentence, isNull);
      expect(v.weightKg, isNull);
    });

    test('two rows on one day count once, the one written later', () async {
      await _seed(kPlanOnlyState);
      await HiveService.instance.healthBox.putAll({
        'weight_2026-06-20': {
          'type': 'weight_log',
          'date': '2026-06-20',
          'weight_kg': 88.0,
          'updated_at_ms': 1000,
        },
        'weight_2026-06-20_b': {
          'type': 'weight_log',
          'date': '2026-06-20',
          'weight_kg': 86.0,
          'updated_at_ms': 2000,
        },
      });
      final v = container().read(goalForecastProvider)!;
      expect(v.weightKg, 86.0);
      // 86 to 70 at 0.43 kg a week: 37.2 weeks = 260 days after 21 June.
      expect(v.sentence,
          "At your chosen pace you'll reach 70 kg around 8 Mar 2027 (37 weeks)");
    });

    test('a stored date with a time of day is that day\'s weigh-in', () async {
      await _seed(kPlanOnlyState);
      await HiveService.instance.healthBox.clear();
      await HiveService.instance.healthBox.put('weight_x', {
        'type': 'weight_log',
        'date': '2026-06-20T07:30:00.000',
        'weight_kg': 88.0,
      });
      final v = container().read(goalForecastProvider)!;
      expect(v.weightKg, 88.0, reason: 'not the profile\'s 80');
      expect(v.sentence, kPlanOnlyState.sentence);
    });
  });

  group('what makes it rebuild', () {
    test('a weigh-in, once the weigh-in provider is refreshed', () async {
      await _seed(kMaintainOnState);
      final c = container();
      expect(c.read(goalForecastProvider)!.sentence, kMaintainOnState.sentence);
      await HiveService.instance.healthBox.put('weight_2026-06-21', {
        'type': 'weight_log',
        'date': '2026-06-21',
        'weight_kg': 79.0,
      });
      expect(c.read(goalForecastProvider)!.sentence, kMaintainOnState.sentence,
          reason: 'nothing has told the weigh-in provider yet');
      c.invalidate(weightHistoryProvider);
      expect(c.read(goalForecastProvider)!.sentence, kMaintainOffState.sentence);
    });

    test('a profile change through the notifier', () async {
      await _seed(kPlanOnlyState);
      final c = container();
      expect(c.read(goalForecastProvider)!.sentence, kPlanOnlyState.sentence);
      await c
          .read(userProfileProvider.notifier)
          .updateProfile({'target_weight_kg': 75.0});
      // 88 to 75 at 0.44 kg a week: 29.5 weeks = 207 days after 21 June.
      expect(c.read(goalForecastProvider)!.sentence,
          "At your chosen pace you'll reach 75 kg around 14 Jan 2027 (30 weeks)");
    });

    test('a completed restore: the tick re-runs it, and it follows the '
        'profile provider as Home refreshes it', () async {
      await _seed(kPlanOnlyState);
      var tick = 0;
      final c = container(tick: () => tick);
      expect(c.read(goalForecastProvider)!.sentence, kPlanOnlyState.sentence);

      // The tick alone re-runs the provider: it reads "today" again.
      setTestClockTo(kOneForecastNow.add(const Duration(days: 1)));
      expect(c.read(goalForecastProvider)!.sentence, kPlanOnlyState.sentence,
          reason: 'cached: nothing has changed that it watches');
      tick = 1;
      c.invalidate(restoreCompletedTickProvider);
      expect(c.read(goalForecastProvider)!.sentence,
          "At your chosen pace you'll reach 70 kg around 4 Apr 2027 (41 weeks)");

      // A restore wrote another profile AND other weigh-ins behind the two
      // source providers; Home's refresh (`invalidateOnRetry`) invalidates
      // them. Each invalidate is needed: with the profile alone the forecast
      // is the new goal on the old weigh-ins, with the weigh-ins alone the old
      // goal on the new ones.
      setTestClockTo(kOneForecastNow);
      await _seed(kMaintainOnState);
      c.invalidate(userProfileProvider);
      expect(c.read(goalForecastProvider)!.forecast.kind,
          ForecastKind.maintainOffTarget,
          reason: 'Maintain 75 judged on the old 88.0 kg weigh-in');
      expect(c.read(goalForecastProvider)!.sentence,
          isNot(kMaintainOnState.sentence));
      c.invalidate(weightHistoryProvider);
      expect(c.read(goalForecastProvider)!.sentence, kMaintainOnState.sentence);

      // The other order: the weigh-ins first.
      await _seed(kPlanOnlyState);
      c.invalidate(weightHistoryProvider);
      expect(c.read(goalForecastProvider)!.forecast.kind,
          ForecastKind.maintainOffTarget,
          reason: 'still Maintain 75, now judged on the 88.0 kg weigh-in');
      c.invalidate(userProfileProvider);
      expect(c.read(goalForecastProvider)!.sentence, kPlanOnlyState.sentence);
    });
  });
}
