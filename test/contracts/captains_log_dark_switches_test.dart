// The switches that still keep a part of the Captain's Log dark are ON only for
// a stored bool `true`. Since the log itself is on, the stored value is the only
// thing in front of each of them. `enable_proposals` has the same case in
// proposals_flag_off_identity_test.dart. A switch that is turned on for
// everybody leaves this list with its file.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/profile/services/coach_athlete_state_flag.dart';
import 'package:icanbefitter/features/profile/services/progress_review_flag.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  final switches = {
    'enable_coach_athlete_state': (
      () => CoachAthleteStateFlag.enabled,
      CoachAthleteStateFlag.debugSet
    ),
    'enable_progress_review': (
      () => ProgressReviewFlag.enabled,
      ProgressReviewFlag.debugSet
    ),
  };

  for (final MapEntry(key: name, value: (enabled, _)) in switches.entries) {
    test('$name without Hive reads OFF', () => expect(enabled(), isFalse));
  }

  group('on real Hive', () {
    late Directory tmp;
    setUp(() async => tmp = await setUpHiveForTests());
    tearDown(() => tearDownHiveForTests(tmp));

    for (final MapEntry(key: name, value: (enabled, set)) in switches.entries) {
      test('$name is ON only for a stored true', () async {
        final box = HiveService.instance.configBox;
        expect(enabled(), isFalse, reason: 'absent');
        for (final v in [false, 'true', 1, null]) {
          await box.put(name, v);
          expect(enabled(), isFalse, reason: '$v');
        }
        await set(true);
        expect(box.get(name), true);
        expect(enabled(), isTrue);
        await set(false);
        expect(box.containsKey(name), isFalse);
        expect(enabled(), isFalse);
      });
    }
  });
}
