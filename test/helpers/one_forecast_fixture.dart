// AS1b3 (OI-711): the shared states of the ONE forecast sentence tests, and
// the one place a test sets the flag's override.
//
// Each state is a profile, a weigh-in list (one per day, oldest first), a
// `now`, and HAND-WRITTEN expectations: the kind, the sentence and the weight
// the forecast was judged on. `test/profile/goal_forecast_view_test.dart`
// proves every expectation against `goalForecastViewOf`;
// `test/contracts/goal_forecast_provider_behavioral_test.dart` against the
// real provider on real Hive; the site tests compare against the same
// literal, so "one sentence on every site" is one string compared per site.
//
// Every `now` is 21 June 2026 (IST): months from any day the suite runs on, so
// a provider that read the machine clock instead of `nowWall()` prints other
// dates.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/weight_entries.dart';
import 'package:icanbefitter/features/profile/services/goal_forecast_view.dart';
import 'package:icanbefitter/features/profile/services/one_forecast_flag.dart';

/// 12:00 IST on 21 June 2026.
final DateTime kOneForecastNow = DateTime.utc(2026, 6, 21, 6, 30);

/// The IST day key of [kOneForecastNow].
const String kOneForecastToday = '2026-06-21';

class OneForecastState {
  const OneForecastState({
    required this.name,
    required this.goal,
    required this.currentKg,
    required this.targetKg,
    required this.ins,
    required this.kind,
    required this.sentence,
    required this.weightKg,
  });

  final String name;
  final String goal;

  /// The profile's `current_weight_kg`.
  final double currentKg;
  final double targetKg;

  /// One weigh-in per day, oldest first: (day key, kg).
  final List<(String, double)> ins;

  // ── expectations, written by hand ──
  final ForecastKind kind;
  final String sentence;
  final double weightKg;

  /// A profile the real Profile and Nutrition screens can draw (the rest of
  /// the map is the units-row test's profile: it has stored targets, so the
  /// MY TARGETS card exists). No `pace_preference`: the default is balanced.
  Map<String, dynamic> get profile => <String, dynamic>{
        'full_name': 'Test Recruit',
        'primary_goal': goal,
        'current_weight_kg': currentKg,
        'target_weight_kg': targetKg,
        'height_cm': 175.0,
        'gender': 'male',
        'date_of_birth': '1995-06-15',
        'activity_level': 'moderate',
        'days_per_week': 4,
        'fitness_experience': 'intermediate',
        'daily_calories': 2400,
        'protein_grams': 150,
        'units_system': 'metric',
      };

  /// The weigh-ins as `weightHistoryProvider` gives them.
  List<WeightEntryData> get history =>
      [for (final (d, kg) in ins) WeightEntryData(date: d, weight: kg)];

  /// The weigh-ins as health-box rows, keyed `weight_<day>`.
  Map<String, Map<String, dynamic>> get healthRows => {
        for (final (d, kg) in ins)
          'weight_$d': <String, dynamic>{
            'type': 'weight_log',
            'date': d,
            'weight_kg': kg,
          },
      };

  /// The view the rule gives this state (what a site test overrides the
  /// provider with).
  GoalForecastView get view =>
      goalForecastViewOf(profile: profile, ins: ins, now: kOneForecastNow);
}

/// A usable 28-day trend needs four or more weigh-in days in each half, the
/// halves' middle days ten or more apart and a last weigh-in at most seven
/// days old (`weight_trend.dart`). These are the eight days every trend state
/// uses: 26 and 29 May, 2 and 6 June (early half), 9, 13, 17 and 21 June
/// (late half). Middle days: 31 May and 15 June, 15 days apart.
List<(String, double)> _trendDays(List<double> kg) {
  const days = [
    '2026-05-26', '2026-05-29', '2026-06-02', '2026-06-06', //
    '2026-06-09', '2026-06-13', '2026-06-17', '2026-06-21',
  ];
  assert(kg.length == days.length);
  return [for (var i = 0; i < days.length; i++) (days[i], kg[i])];
}

/// A Cut, 80 to 70, whose two weigh-ins (90.0 then 88.0, four weeks apart)
/// give no usable trend: the plan date, counted from the last weigh-in.
/// 88 to 70 at 0.5% of 88 a week (0.44 kg) = 40.9 weeks = 286 days.
/// The legacy screens read this state as 25 weeks (from the profile's 80:
/// 10 kg at 0.4 kg a week) and as 36 weeks (0.5 kg a week over 18 kg).
final kPlanOnlyState = OneForecastState(
  name: 'planOnly',
  goal: 'lose_fat',
  currentKg: 80,
  targetKg: 70,
  ins: const [('2026-05-23', 90.0), ('2026-06-20', 88.0)],
  kind: ForecastKind.planOnly,
  sentence:
      "At your chosen pace you'll reach 70 kg around 3 Apr 2027 (41 weeks)",
  weightKg: 88.0,
);

/// A Cut on its own rate. Early median 83.6, late median 82.05, 15 days
/// between the middles: -0.723 kg a week. The trend line on 21 June is
/// 82.05 - 0.723 x 6/7 = 81.43, NOT the last weigh-in (81.2): 11.43 kg at
/// 0.723 = 15.8 weeks = 111 days (from 81.2 it would be 108).
final kOnTrackState = OneForecastState(
  name: 'onTrack',
  goal: 'lose_fat',
  currentKg: 81.2,
  targetKg: 70,
  ins: _trendDays(const [84.0, 83.8, 83.4, 83.0, 82.6, 82.2, 81.9, 81.2]),
  kind: ForecastKind.onTrack,
  sentence:
      "At your current rate you'll reach 70 kg around 10 Oct 2026 (16 weeks)",
  weightKg: 81.2,
);

/// A fast Cut whose last weigh-in (79.0) sits 1.58 kg under the trend line:
/// early median 83.8, late median 81.5, -1.073 kg a week, line 80.58.
/// 10.58 kg at 1.073 = 9.86 weeks = 69 days (from 79.0 it would be 59).
final kFastCutState = OneForecastState(
  name: 'fastCut',
  goal: 'lose_fat',
  currentKg: 79.0,
  targetKg: 70,
  ins: _trendDays(const [84.4, 84.0, 83.6, 83.2, 82.4, 81.8, 81.2, 79.0]),
  kind: ForecastKind.onTrack,
  sentence:
      "At your current rate you'll reach 70 kg around 29 Aug 2026 (10 weeks)",
  weightKg: 79.0,
);

/// A Cut whose weigh-ins are flat: a usable trend with no rate.
final kNotMovingState = OneForecastState(
  name: 'notMoving',
  goal: 'lose_fat',
  currentKg: 80.0,
  targetKg: 70,
  ins: _trendDays(const [80.0, 80.1, 79.9, 80.0, 80.0, 80.1, 79.9, 80.0]),
  kind: ForecastKind.notMoving,
  sentence: 'Your recent weigh-ins show no clear movement toward 70 kg yet',
  weightKg: 80.0,
);

/// A Cut within 0.5 kg of its target.
final kReachedState = OneForecastState(
  name: 'reached',
  goal: 'lose_fat',
  currentKg: 70.3,
  targetKg: 70,
  ins: const [('2026-06-10', 72.0), ('2026-06-20', 70.3)],
  kind: ForecastKind.reached,
  sentence: "You've reached your goal weight!",
  weightKg: 70.3,
);

/// Maintain, 0.4 kg from the target (inside the 3.0 kg window, and inside
/// the Home footer's own 0.5 kg "reached" rule).
final kMaintainOnState = OneForecastState(
  name: 'maintainOn',
  goal: 'general_fitness',
  currentKg: 75.4,
  targetKg: 75,
  ins: const [('2026-06-10', 75.8), ('2026-06-20', 75.4)],
  kind: ForecastKind.maintainOnTarget,
  sentence: 'Holding the line · 0.4 kg from your 75 kg target',
  weightKg: 75.4,
);

/// Maintain, 4.0 kg above the target.
final kMaintainOffState = OneForecastState(
  name: 'maintainOff',
  goal: 'general_fitness',
  currentKg: 79.0,
  targetKg: 75,
  ins: const [('2026-06-10', 79.2), ('2026-06-20', 79.0)],
  kind: ForecastKind.maintainOffTarget,
  sentence: '4.0 kg above your 75 kg target · adjust your nutrition to '
      'hold the line',
  weightKg: 79.0,
);

/// A Cut whose only weigh-ins are older than 27 days and inside the reached
/// window (70.2), while the profile weight is 78: the forecast reads the
/// profile weight (8 kg at 0.39 kg a week = 20.5 weeks = 144 days); the Home
/// chart's own rule reads the old weigh-in and would say "reached".
final kStaleWeighInState = OneForecastState(
  name: 'staleWeighIn',
  goal: 'lose_fat',
  currentKg: 78.0,
  targetKg: 70,
  ins: const [('2026-05-01', 71.0), ('2026-05-10', 70.2)],
  kind: ForecastKind.planOnly,
  sentence:
      "At your chosen pace you'll reach 70 kg around 12 Nov 2026 (21 weeks)",
  weightKg: 78.0,
);

/// Maintain with a weigh-in 42 days old within 0.5 kg of the target and a
/// profile weight 5 kg above it: off target by the forecast (no "as of": the
/// weight is the profile's), "reached" by the Home chart's own rule.
final kMaintainStaleState = OneForecastState(
  name: 'maintainStale',
  goal: 'general_fitness',
  currentKg: 80.0,
  targetKg: 75,
  ins: const [('2026-05-01', 75.6), ('2026-05-10', 75.2)],
  kind: ForecastKind.maintainOffTarget,
  sentence: '5.0 kg above your 75 kg target · adjust your nutrition to '
      'hold the line',
  weightKg: 80.0,
);

/// The longest sentence the rule prints (101 characters): a slow Build,
/// later than its pace, a three-digit target with a decimal, a two-digit day
/// and week count. Early median 90.0, late median 90.425, +0.198 kg a week;
/// the line is held at the late half's highest weigh-in (90.5): 10.0 kg at
/// 0.198 = 50.5 weeks = 354 days.
final kLongestState = OneForecastState(
  name: 'longest',
  goal: 'build_muscle',
  currentKg: 90.5,
  targetKg: 100.5,
  ins: _trendDays(const [89.9, 90.0, 90.0, 90.1, 90.3, 90.4, 90.45, 90.5]),
  kind: ForecastKind.behind,
  sentence: "At your current rate you'll reach 100.5 kg around 10 Jun 2027 "
      '(51 weeks), later than your chosen pace',
  weightKg: 90.5,
);

final List<OneForecastState> kOneForecastStates = [
  kPlanOnlyState,
  kOnTrackState,
  kFastCutState,
  kNotMovingState,
  kReachedState,
  kMaintainOnState,
  kMaintainOffState,
  kStaleWeighInState,
  kMaintainStaleState,
  kLongestState,
];

/// Sets the flag's test override for the running test and resets it to null
/// in a tear-down. The ONLY place a test assigns the override (pinned by
/// `test/contracts/one_forecast_flag_off_identity_test.dart`).
void useOneForecast(bool on) {
  OneForecastFlag.debugOverride = on;
  addTearDown(() => OneForecastFlag.debugOverride = null);
}
