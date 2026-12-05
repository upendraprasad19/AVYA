// Bug f8c1a5 regression test (APK Test #16.2) — Layer 1.
//
// Pins the contract that StreakFreezeNotifier.build clamps the
// `streak_freezes_available` value read from userBox['progress']
// against the current-tier cap (1 for free, 3 for PRO).
//
// Pre-fix, the build returned the stored value verbatim, so a
// corrupted Hive map with available=8 rendered "8/3" on the streak
// badge until the next Monday refill ran. The refill itself was
// idempotency-gated by a stale streak_freezes_last_refill, so the
// display stayed broken across launches.
//
// Source-grep contract (strips comments per
// feedback_source_grep_strip_comments_first.md).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
      'f8c1a5 — StreakFreezeNotifier.build clamps streak_freezes_available against tier cap',
      () {
    final src =
        File('lib/features/home/providers/home_provider.dart')
            .readAsStringSync();

    // Scope to the class body so this assertion is robust against
    // other clamp() usages elsewhere in the file.
    final classIdx = src.indexOf('class StreakFreezeNotifier');
    expect(classIdx, isNonNegative,
        reason:
            'StreakFreezeNotifier class moved or renamed — re-baseline this test.');
    // Bumped 1500 → 2500 because B5 audit / A7 + f8c1a5 closure dropped
    // an extra ~700 chars of explanatory comment block inside the build()
    // body (documenting the provider-vs-singleton migration). The
    // `stored.clamp(0, cap)` line lives at offset ~1700 — beyond the
    // old window. Stripping comments before scoping would be more
    // robust but inverts the assertion semantic (we want to assert the
    // clamp is in the actual class body, not in a comment elsewhere).
    final scoped = src.substring(classIdx, classIdx + 2500);

    // Strip comments inside scoped block.
    final stripped = scoped
        .replaceAll(RegExp(r'/\*[\s\S]*?\*/', multiLine: true), '')
        .split('\n')
        .map((l) => l.replaceFirst(RegExp(r'//.*$'), ''))
        .join('\n');

    // OI-538 Landing 3b (N2): the clamp and the cap moved into the ONE freeze
    // rule (lib/core/utils/streak_freezes.dart), shared with the Profile
    // record and the coach snapshot. Pinned in two halves: the notifier
    // calls the rule with the live tier, and the rule clamps against the
    // tier cap. Behaviour: test/core/streak_freezes_test.dart.
    expect(
      RegExp(r'shownStreakFreezes\(\s*progress\s*,\s*isPro:\s*ref\.watch\(\s*subscriptionInfoProvider\s*\)\.isPro\s*\)')
          .hasMatch(stripped),
      isTrue,
      reason: 'StreakFreezeNotifier.build must return shownStreakFreezes(progress, '
          'isPro: ref.watch(subscriptionInfoProvider).isPro): the live tier '
          '(the cap flips 1 to 3 on a mid-session PRO grant) through the one rule.',
    );
    final rule = File('lib/core/utils/streak_freezes.dart')
        .readAsStringSync()
        .split('\n')
        .map((l) => l.replaceFirst(RegExp(r'//.*$'), ''))
        .join('\n');
    expect(
      RegExp(r'\.clamp\s*\(\s*0\s*,\s*streakFreezeCap\(').hasMatch(rule),
      isTrue,
      reason: 'the rule must clamp the stored value against [0, cap]; without it '
          'a corrupted Hive value (a legacy unclamped 8) renders as "8/3".',
    );
    expect(RegExp(r'isPro\s*\?\s*3\s*:\s*1').hasMatch(rule), isTrue,
        reason: 'the cap is 3 for PRO, 1 for free');
  });
}
