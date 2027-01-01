// OI-538 Landing 3b (N2): the one freeze rule shown by Home's badge, the
// Profile service record and the coach snapshot. Hand-written expectations.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/streak_freezes.dart';

void main() {
  test('the cap is 3 for PRO and 1 for free', () {
    expect(streakFreezeCap(isPro: true), 3);
    expect(streakFreezeCap(isPro: false), 1);
  });

  final cases = <(String, Map<String, dynamic>?, bool, int)>[
    ('no progress at all, free: a fresh install shows one', null, false, 1),
    ('no key, PRO', <String, dynamic>{}, true, 1),
    ('stored 2, PRO', {'streak_freezes_available': 2}, true, 2),
    ('stored 2, free: clamped to the free cap', {'streak_freezes_available': 2}, false, 1),
    ('a lapsed PRO stock of 3, now free', {'streak_freezes_available': 3}, false, 1),
    ('a restored 8, PRO', {'streak_freezes_available': 8}, true, 3),
    ('stored 0', {'streak_freezes_available': 0}, true, 0),
    ('a negative value', {'streak_freezes_available': -2}, true, 0),
  ];
  for (final (label, progress, isPro, expected) in cases) {
    test(label, () {
      expect(shownStreakFreezes(progress, isPro: isPro), expected);
    });
  }
}
