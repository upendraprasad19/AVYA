import 'dart:math';

import 'hive_service.dart';

/// The numbers of the user's daily water target: a rest day's by the rule, their
/// own (null: none), which counts on every day, and the steps from which a day
/// needs more ([waterStepsMl]).
typedef WaterNumbers = ({int restMl, int? ownMl, int stepsFrom});

/// What a day of [steps] steps needs more, for a user whose first border is
/// [stepsFrom] (AS8a, plan docs/plans/training-and-nutrition-rules.md): 300 ml
/// at the border and 500 from 5,000 steps above it. Whole hundreds, as every part
/// of the target: the screens show litres with one decimal.
int waterStepsMl(int steps, int stepsFrom) => steps < stepsFrom
    ? 0
    : steps < stepsFrom + WaterTargetService.stepsBand
        ? WaterTargetService.stepsMl
        : WaterTargetService.manyStepsMl;

/// Single source of truth for the user's daily water target (founder,
/// 2026-12-23, plan docs/plans/athlete-state-as4b1-water-target.md):
/// - 40 ml per kg for men, 35 for women, body weight counted up to 90 kg, and
///   at least 2.5 L / 2.0 L;
/// - on top of it 300 ml for a job on your feet, 800 for a physical one;
/// - [trainingDayMl] more on a training day of the plan, and [waterStepsMl] on a
///   day of many steps (`water_day.dart`); never over [ceilingMl].
/// Heat and urine colour are not in it.
class WaterTargetService {
  WaterTargetService._();
  static final instance = WaterTargetService._();

  static const _overrideKey = 'water_target_override_ml';

  /// The target while nobody is signed in, and a man's minimum.
  static const int floorMl = 2500;
  static const int _floorWomanMl = 2000;

  /// The range of the user's own target. One range for everyone, so that a
  /// change of gender never drops a number they typed; what the edit sheet
  /// offers starts at [minimumFor]. The rule never goes above it either.
  static const int ownFloorMl = _floorWomanMl;
  static const int ceilingMl = 5000;

  /// What a training day of the plan needs more than a rest day.
  static const int trainingDayMl = 500;

  /// What [stepsBand] steps more than an ordinary day need, about 50 minutes of
  /// walking: half of what a training day gets, and as much as that for twice
  /// the steps.
  static const int stepsMl = 300;
  static const int manyStepsMl = 500;
  static const int stepsBand = 5000;

  /// Up to here an ordinary day, which the ml per kg cover. A job on your feet
  /// and a physical one have their steps in [_jobMl] already.
  static const int _stepsFrom = 10000;
  static const Map<String, int> _jobStepsFrom = {
    'lightly_active': 15000,
    'very_active_job': 20000,
  };

  /// The words the profile stores for daily life outside training
  /// (`BmrCalculator.lifestyleFromActivityLevel`, Edit Profile); any other
  /// word adds nothing.
  static const Map<String, int> _jobMl = {
    'lightly_active': 300,
    'very_active_job': 800,
  };

  /// As `calculateBmr`: every word but `male` takes the women's numbers. No
  /// word is a man, the default of onboarding and Edit Profile.
  static bool _isMan(String? gender) =>
      (gender ?? 'male').toLowerCase() == 'male';

  static int minimumFor(String? gender) =>
      _isMan(gender) ? floorMl : _floorWomanMl;

  /// Both numbers of the user on this phone.
  WaterNumbers numbers() {
    final profile = HiveService.instance.userBox.get('profile') as Map?;
    return (
      restMl: profile == null ? floorMl : computeFromProfile(profile),
      ownMl: _ownTarget(),
      stepsFrom: stepsFromFor(profile?['lifestyle_activity']?.toString()),
    );
  }

  /// The first border of [waterStepsMl] for a stored word of daily life.
  static int stepsFromFor(String? job) => _jobStepsFrom[job] ?? _stepsFrom;

  /// The target of a rest day, pure. The part from the weight is taken to the
  /// nearest 100 ml: the screens show litres with one decimal, so the number
  /// read is the number needed.
  static int computeFromProfile(Map profile) {
    final weightKg =
        (profile['current_weight_kg'] as num?)?.toDouble() ?? 70.0;
    final gender = profile['gender']?.toString();
    final perKg = _isMan(gender) ? 40 : 35;
    final byWeight = (min(weightKg, 90) * perKg / 100).round() * 100;
    return max(byWeight, minimumFor(gender)) +
        (_jobMl[profile['lifestyle_activity']?.toString()] ?? 0);
  }

  /// A stored value outside the range counts as none.
  int? _ownTarget() {
    final own = HiveService.instance.userBox.get(_overrideKey) as int?;
    return own != null && own >= ownFloorMl && own <= ceilingMl ? own : null;
  }

  /// Persists the user's own target to Hive userBox. Device-local by design:
  /// not synced, gone when Hive is wiped (sign-out, reinstall). `null` clears
  /// it. Values are held to [ownFloorMl]..[ceilingMl].
  Future<void> setUserOverride(int? targetMl) async {
    final userBox = HiveService.instance.userBox;
    if (targetMl == null) {
      await userBox.delete(_overrideKey);
    } else {
      await userBox.put(_overrideKey, targetMl.clamp(ownFloorMl, ceilingMl));
    }
  }
}
