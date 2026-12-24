// OI-191, OI-711: the date a goal is reached is worked out in ONE place,
// `goal_forecast.dart`, which asks the one rule of `target_weight_check.dart` (a
// Cut needs a target below, a Build above). No screen projects a date or keeps a
// `(current - target).abs()` gate of its own.
//
// Source-grep pin: PRESENCE only. The behaviour of the rule is pinned in
// test/onboarding/target_weight_check_test.dart (every goal x direction x edge),
// that no other file names the two date functions in athlete_state_registry_test.
// Mutation record: docs/diagnoses/2026-11-18-goal-target-weight-agreement-b5d2e8.md
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _src(String path) {
  final f = File(path);
  expect(f.existsSync(), isTrue, reason: '$path moved: repoint this pin');
  // Comments out: a doc comment must not satisfy or break a pin.
  return f
      .readAsLinesSync()
      .map((l) => l.replaceFirst(RegExp(r'//.*$'), ''))
      .join('\n');
}

void main() {
  const reads = <String, String>{
    'lib/features/profile/services/goal_forecast.dart': 'canProjectGoalDate(',
    // The sentence, from the provider alone.
    'lib/features/nutrition/screens/nutrition_screen.dart': 'goalForecastProvider',
    'lib/features/profile/screens/profile/nutrition_targets.dart': 'goalForecastProvider',
    'lib/features/profile/screens/profile/subscription_section.dart': 'goalForecastProvider',
    'lib/features/profile/widgets/one_forecast_line.dart': 'goalForecastProvider',
    'lib/features/profile/screens/photo_timeline_viewer.dart': 'goalForecastProvider',
    'lib/features/home/widgets/home_weight_trend_card.dart': 'goalForecastProvider',
    // The change so far; nothing about the future.
    'lib/features/profile/screens/profile/journey_timeline.dart': 'journeyChangeSoFar(',
    // OI-638: the one rule of "target reached".
    'lib/shared/widgets/weight_trend_chart.dart': 'targetReached(',
    'lib/features/profile/services/goal_reached.dart': 'targetReached(',
  };

  reads.forEach((path, call) {
    test('$path asks $call', () {
      expect(_src(path), contains(call));
    });
  });

  test('no reader keeps its own inline gap gate between the weights', () {
    final inline = RegExp(
        r'\(\s*(currentKg|current|firstW|lastW|first\.\$2|last\.\$2|last\.value|latestKg|fromKg)\s*-\s*(targetKg|target|targetWeight)\s*\)\s*\.abs\(\)');
    for (final path in reads.keys) {
      expect(inline.hasMatch(_src(path)), isFalse,
          reason: '$path re-derived the gap gate; use the shared rule');
    }
  });

  test('the shared rule is the only home of the direction check', () {
    final rule = _src('lib/features/onboarding/target_weight_check.dart');
    for (final fn in [
      'bool canProjectGoalDate(',
      'bool goalTargetAgree(',
    ]) {
      expect(rule, contains(fn));
    }
  });
}
