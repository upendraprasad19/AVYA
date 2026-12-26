import 'dart:math';

import 'hive_service.dart';

/// The two numbers of the user's daily water target: a rest day's by the rule,
/// and their own (null: none), which counts on every day.
typedef WaterNumbers = ({int restMl, int? ownMl});

/// Single source of truth for the user's daily water target (founder,
/// 2026-12-23, plan docs/plans/athlete-state-as4b1-water-target.md):
/// - 40 ml per kg for men, 35 for women, body weight counted up to 90 kg, and
///   at least 2.5 L / 2.0 L;
/// - on top of it 300 ml for a job on your feet, 800 for a physical one;
/// - [trainingDayMl] more on a training day of the plan (`water_day.dart`).
/// Heat, urine colour and steps are not in it.
class WaterTargetService {
  WaterTargetService._();
  static final instance = WaterTargetService._();

  static const _overrideKey = 'water_target_override_ml';

  /// The target while nobody is signed in, and a man's minimum.
  static const int floorMl = 2500;
  static const int _floorWomanMl = 2000;

  /// The range of the user's own target. One range for everyone, so that a
  /// change of gender never drops a number they typed; what the edit sheet
  /// offers starts at [minimumFor]. The rule itself stays under it (4900).
  static const int ownFloorMl = _floorWomanMl;
  static const int ceilingMl = 5000;

  /// What a training day of the plan needs more than a rest day.
  static const int trainingDayMl = 500;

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
    );
  }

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
