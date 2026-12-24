// AS1b3 (OI-711), T1: `goalForecastViewOf` and the kind predicates, as a
// table. No pump, no Hive. Plan docs/plans/athlete-state-as1b3.md.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/utils/weight_trend.dart';
import 'package:icanbefitter/features/profile/services/goal_change_stamp.dart';
import 'package:icanbefitter/features/profile/services/goal_forecast_view.dart';
import 'package:icanbefitter/features/profile/widgets/one_forecast_line.dart';

import '../helpers/one_forecast_fixture.dart';

GoalForecastView _view(
  Map<dynamic, dynamic> profile,
  List<(String, double)> ins, {
  DateTime? now,
}) =>
    goalForecastViewOf(
        profile: profile, ins: ins, now: now ?? kOneForecastNow);

Map<String, dynamic> _cut({Object? goal = 'lose_fat', Object? current = 80.0, Object? target = 70.0, Object? pace}) =>
    <String, dynamic>{
      'primary_goal': ?goal,
      'current_weight_kg': ?current,
      'target_weight_kg': ?target,
      'pace_preference': ?pace,
    };

void main() {
  group('the fixture states (every hand-written expectation)', () {
    for (final s in kOneForecastStates) {
      test('${s.name}: kind, sentence and weight', () {
        final v = s.view;
        expect(v.forecast.kind, s.kind);
        expect(v.sentence, s.sentence);
        expect(v.weightKg, s.weightKg);
      });
    }

    test('the longest sentence is 101 characters', () {
      expect(kLongestState.sentence.length, 101);
      for (final s in kOneForecastStates) {
        expect(s.sentence.length, lessThanOrEqualTo(101), reason: s.name);
      }
    });

    test('every state is dated 21 June 2026 or before, never the build day',
        () {
      for (final s in kOneForecastStates) {
        for (final (day, _) in s.ins) {
          expect(day.compareTo(kOneForecastToday), lessThanOrEqualTo(0),
              reason: '${s.name} $day');
        }
      }
    });
  });

  group('the weight the forecast is judged on, and the date it counts from',
      () {
    test('onTrack: the weight is the last weigh-in, the date counts from the '
        'trend line', () {
      final v = kOnTrackState.view;
      expect(v.weightKg, 81.2);
      // From the line (81.43): 111 days. From the last weigh-in: 108.
      expect(v.forecast.days, 111);
      expect(v.forecast.dateKey, '2026-10-10');
    });

    test('fastCut: the line is 1.5 kg or more from the last weigh-in', () {
      final v = kFastCutState.view;
      expect(v.weightKg, 79.0);
      // From the line (80.58): 69 days. From 79.0 at the same rate: 59.
      expect(v.forecast.days, 69);
      expect(v.forecast.dateKey, '2026-08-29');
    });

    test('the last weigh-in inside 27 days, else the profile, else an older '
        'weigh-in, else null', () {
      // 27 days before 21 June is 25 May.
      expect(_view(_cut(), [('2026-05-25', 86.0)]).weightKg, 86.0);
      expect(_view(_cut(), [('2026-05-24', 86.0)]).weightKg, 80.0);
      expect(_view(_cut(current: null), [('2026-05-24', 86.0)]).weightKg, 86.0);
      expect(_view(_cut(current: null), const []).weightKg, isNull);
      // A weigh-in dated after today is not "now".
      expect(_view(_cut(), [('2026-06-22', 86.0)]).weightKg, 80.0);
    });

    test('planOnly counts from the judged weight (the profile here)', () {
      final v = _view(_cut(), const []);
      expect(v.forecast.kind, ForecastKind.planOnly);
      // 80 to 70 at 0.4 kg a week: 25 weeks, 175 days after 21 June 2026.
      expect(v.sentence,
          "At your chosen pace you'll reach 70 kg around 13 Dec 2026 (25 weeks)");
    });
  });

  group('stored profile values are type-checked, never cast', () {
    final ins = kPlanOnlyState.ins;

    test('the goal: missing, Not set, a list, a legacy token', () {
      for (final goal in <Object?>[null, 'Not set', ['lose_fat'], 7, 'strength', 'recompose', '']) {
        final v = _view(_cut(goal: goal), ins);
        expect(v.forecast.kind, ForecastKind.none, reason: '$goal');
        expect(v.sentence, isNull, reason: '$goal');
      }
    });

    test('the target: missing, a String number, a list, 0, negative', () {
      for (final target in <Object?>[null, '70', [70], 0, 0.0, -5, -5.0, double.nan]) {
        final v = _view(_cut(target: target), ins);
        expect(v.forecast.kind, ForecastKind.none, reason: '$target');
        expect(v.sentence, isNull, reason: '$target');
      }
      // An int target is a number.
      expect(_view(_cut(target: 70), ins).sentence, kPlanOnlyState.sentence);
    });

    test('the current weight: a String or a list is "no profile weight"', () {
      for (final current in <Object?>[null, '80', [80.0]]) {
        final v = _view(_cut(current: current), const []);
        expect(v.weightKg, isNull, reason: '$current');
        expect(v.forecast.kind, ForecastKind.none, reason: '$current');
      }
      expect(_view(_cut(current: 80), const []).weightKg, 80.0);
    });

    test('the pace: absent and wrongly typed are balanced; the stored tokens '
        'move the date', () {
      String? s(Object? pace) => _view(_cut(pace: pace), const []).sentence;
      final balanced = s('balanced');
      expect(balanced, contains('(25 weeks)'));
      expect(s(null), balanced);
      expect(s(3), balanced);
      expect(s(['slow']), balanced);
      // An unknown token falls back to balanced inside the pace rule.
      expect(s('warp'), balanced);
      expect(s('slow'), isNot(balanced));
      expect(s('aggressive'), isNot(balanced));
      expect(s('slow'), isNot(s('aggressive')));
    });

    test('an empty map and a map of junk do not throw', () {
      expect(_view(const {}, const []).forecast.kind, ForecastKind.none);
      final junk = <dynamic, dynamic>{
        'primary_goal': 1,
        'target_weight_kg': 'x',
        'current_weight_kg': const [],
        'pace_preference': 2.5,
        kGoalChangedAtKey: 12,
        3: 'three',
      };
      final v = _view(junk, [('nonsense', 80.0), ('2026-06-20', double.nan)]);
      expect(v.forecast.kind, ForecastKind.none);
      expect(v.sentence, isNull);
      expect(v.weightKg, isNull);
    });
  });

  group('"today" is the IST day of `now`, taken once', () {
    test('18:29:59Z is still the 20th in IST; 18:30:00Z is the 21st', () {
      final before = _view(_cut(), const [],
          now: DateTime.utc(2026, 6, 20, 18, 29, 59));
      final after =
          _view(_cut(), const [], now: DateTime.utc(2026, 6, 20, 18, 30));
      expect(before.sentence, contains('12 Dec 2026'));
      expect(after.sentence, contains('13 Dec 2026'));
      expect(before.forecast.dateKey, '2026-12-12');
      expect(after.forecast.dateKey, '2026-12-13');
    });

    test('a non-UTC `now` of the same instant gives the same view', () {
      final utc = DateTime.utc(2026, 6, 21, 6, 30);
      final local = utc.toLocal();
      expect(_view(_cut(), kOnTrackState.ins, now: local),
          _view(_cut(), kOnTrackState.ins, now: utc));
    });
  });

  group('the goal-change day restarts the trend window', () {
    final ins = kOnTrackState.ins;
    Map<String, dynamic> withStamp(String? stamp) => <String, dynamic>{
          ..._cut(current: 81.2),
          kGoalChangedAtKey: ?stamp,
        };

    test('no stamp: the trend is usable', () {
      expect(_view(withStamp(null), ins).forecast.kind, ForecastKind.onTrack);
    });

    test('a stamp five days ago: under 14 days of window, the plan date', () {
      final v = _view(withStamp('2026-06-16T06:30:00.000Z'), ins);
      expect(v.forecast.kind, ForecastKind.planOnly);
      expect(v.sentence, startsWith('At your chosen pace'));
    });

    test('a UTC stamp is read as its IST day', () {
      // 19:00Z on 6 June is 00:30 IST on 7 June: the window is 7 to 21 June,
      // 15 days, enough for a trend (thin: low confidence, so the plan date).
      // 18:00Z on 7 June is 23:30 IST on 7 June: the same window.
      // 19:00Z on 7 June is 8 June in IST: 14 days.
      // The day itself is what the view hands to the rule:
      expect(goalChangeDayKey(withStamp('2026-06-06T19:00:00.000Z')),
          '2026-06-07');
      expect(goalChangeDayKey(withStamp('2026-06-07T18:00:00.000Z')),
          '2026-06-07');
      // A stamp on 9 June IST leaves 13 days: no window at all.
      final none = _view(withStamp('2026-06-08T19:00:00.000Z'), ins);
      expect(none.forecast.kind, ForecastKind.planOnly);
    });

    test('a zone-less stamp is read as this machine\'s local time', () {
      // Hand rule (AS1b2's reader test): local wall time minus the machine's
      // offset is the instant; plus 5:30 is the IST wall time.
      const wall = '2026-06-08T23:45:00.000';
      final offset = DateTime(2026, 6, 8, 23, 45).timeZoneOffset;
      final ist = DateTime.utc(2026, 6, 8, 23, 45)
          .subtract(offset)
          .add(const Duration(hours: 5, minutes: 30));
      final day = '${ist.year.toString().padLeft(4, '0')}-'
          '${ist.month.toString().padLeft(2, '0')}-'
          '${ist.day.toString().padLeft(2, '0')}';
      expect(goalChangeDayKey(withStamp(wall)), day);
      // Whatever the zone, the day is 8, 9 or 10 June: 12 to 14 days of
      // window at most, so never a usable two-week trend.
      expect(_view(withStamp(wall), ins).forecast.kind, ForecastKind.planOnly);
    });

    test('an unreadable stamp, and one after today, is "no restart"', () {
      // The last one is 00:00 IST of tomorrow; a minute before it is today.
      expect(_view(withStamp('2026-06-21T18:29:00.000Z'), ins).forecast.kind,
          ForecastKind.planOnly);
      for (final stamp in [
        '2026-06-16', 'yesterday', '', '2031-01-01T06:30:00.000Z', //
        '2026-06-21T18:30:00.000Z',
      ]) {
        expect(_view(withStamp(stamp), ins).forecast.kind, ForecastKind.onTrack,
            reason: stamp);
      }
    });
  });

  group('the Maintain "as of" suffix', () {
    Map<String, dynamic> maintain({Object? current = 79.0}) =>
        _cut(goal: 'general_fitness', current: current, target: 75.0);

    test('a weigh-in at most 7 days old: no suffix', () {
      final v = _view(maintain(), [('2026-06-14', 79.0)]);
      expect(v.sentence, kMaintainOffState.sentence);
    });

    test('a weigh-in more than 7 days old: "as of" its day', () {
      final v = _view(maintain(), [('2026-06-13', 79.0)]);
      expect(v.sentence, '${kMaintainOffState.sentence} · as of 13 Jun');
    });

    test('the profile weight never carries a suffix', () {
      final v = _view(maintain(), const []);
      expect(v.forecast.asOfDayKey, isNull);
      expect(v.sentence, kMaintainOffState.sentence);
      expect(kMaintainStaleState.view.forecast.asOfDayKey, isNull);
    });

    test('a Cut never carries it', () {
      final v = _view(_cut(current: null), [('2026-05-30', 86.0)]);
      expect(v.sentence, isNot(contains('as of')));
    });
  });

  group('the kind predicates, every kind written out', () {
    test('there are eight kinds', () {
      expect(ForecastKind.values, hasLength(8));
    });

    test('forecastOpensPaceSheet', () {
      const want = {
        ForecastKind.none: false,
        ForecastKind.planOnly: true,
        ForecastKind.onTrack: true,
        ForecastKind.behind: true,
        ForecastKind.notMoving: true,
        ForecastKind.reached: false,
        ForecastKind.maintainOnTarget: false,
        ForecastKind.maintainOffTarget: false,
      };
      for (final k in ForecastKind.values) {
        expect(forecastOpensPaceSheet(k), want[k], reason: k.name);
      }
    });

    test('forecastShowsPaceBasis', () {
      for (final k in ForecastKind.values) {
        expect(forecastShowsPaceBasis(k), k == ForecastKind.planOnly,
            reason: k.name);
      }
    });

    test('forecastReachedOverride', () {
      const want = <ForecastKind, bool?>{
        ForecastKind.none: null,
        ForecastKind.planOnly: false,
        ForecastKind.onTrack: false,
        ForecastKind.behind: false,
        ForecastKind.notMoving: false,
        ForecastKind.reached: true,
        ForecastKind.maintainOnTarget: null,
        ForecastKind.maintainOffTarget: false,
      };
      for (final k in ForecastKind.values) {
        expect(forecastReachedOverride(k), want[k], reason: k.name);
      }
      expect(forecastReachedOverride(kMaintainOffState.view.forecast.kind),
          isFalse);
    });

    test('forecastLineLook: icon, icon colour, text colour, weight', () {
      const green = (
        icon: Icons.check_circle,
        iconColor: AppColors.green,
        textColor: AppColors.ok,
      );
      const date = (
        icon: Icons.trending_down,
        iconColor: AppColors.green,
        textColor: AppColors.ok,
      );
      const neutral = (
        icon: Icons.trending_flat,
        iconColor: AppColors.textDim,
        textColor: AppColors.textDim,
      );
      const orange = (
        icon: Icons.warning_amber,
        iconColor: AppColors.orange,
        textColor: AppColors.warn,
      );
      final want = {
        ForecastKind.planOnly: (date, FontWeight.w500),
        ForecastKind.onTrack: (date, FontWeight.w500),
        ForecastKind.behind: (neutral, FontWeight.w500),
        ForecastKind.notMoving: (neutral, FontWeight.w500),
        ForecastKind.reached: (green, FontWeight.w600),
        ForecastKind.maintainOnTarget: (green, FontWeight.w500),
        ForecastKind.maintainOffTarget: (orange, FontWeight.w500),
      };
      expect(forecastLineLook(ForecastKind.none), isNull);
      for (final k in ForecastKind.values) {
        if (k == ForecastKind.none) continue;
        final look = forecastLineLook(k)!;
        final (colours, weight) = want[k]!;
        expect(look.icon, colours.icon, reason: k.name);
        expect(look.iconColor, colours.iconColor, reason: k.name);
        expect(look.textColor, colours.textColor, reason: k.name);
        expect(look.weight, weight, reason: k.name);
      }
    });
  });

  test('the view carries the trend it was made from, restarted by a goal '
      'stamp (AS2b2)', () {
    for (final s in kOneForecastStates) {
      expect(s.view.trend, weightTrend(s.ins, todayKey: kOneForecastToday),
          reason: s.name);
    }
    final whole = kOnTrackState.view.trend;
    expect((whole.fromKey, whole.toKey), ('2026-05-25', kOneForecastToday));
    expect(whole.kgPerWeek, -0.723);
    final restarted = _view(
        {...kOnTrackState.profile, kGoalChangedAtKey: '2026-06-04T06:00:00Z'},
        kOnTrackState.ins);
    expect(restarted.trend.fromKey, '2026-06-04');
    expect(restarted.trend.kgPerWeek, isNot(whole.kgPerWeek));
  });

  group('for a kind that opens the pace sheet nothing the sheet needs is null',
      () {
    test('over every fixture state and a grid of profiles', () {
      final views = <GoalForecastView>[
        for (final s in kOneForecastStates) s.view,
        for (final goal in ['lose_fat', 'build_muscle', 'general_fitness', ''])
          for (final current in <double?>[null, 60, 70.2, 80, 95])
            for (final target in <double?>[null, 0, 70, 90])
              for (final ins in [
                const <(String, double)>[],
                kPlanOnlyState.ins,
                kOnTrackState.ins,
                kNotMovingState.ins,
                kLongestState.ins,
              ])
                _view(_cut(goal: goal, current: current, target: target), ins),
      ];
      var opening = 0;
      for (final v in views) {
        if (!forecastOpensPaceSheet(v.forecast.kind)) continue;
        opening++;
        expect(v.weightKg, isNotNull);
        expect(v.sentence, isNotNull);
      }
      // Both sides of the check are populated.
      expect(opening, greaterThan(20));
      expect(views.length - opening, greaterThan(20));
      // `sentence` is null exactly for `none`.
      for (final v in views) {
        expect(v.sentence == null, v.forecast.kind == ForecastKind.none);
      }
    });
  });
}
