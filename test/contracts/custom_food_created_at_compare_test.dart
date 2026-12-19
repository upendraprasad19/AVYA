// OI-652 (diagnose 9c1e4b): the stamp a custom food / saved meal `created_at` is
// written with, and the ONE comparison of two stored stamps by INSTANT.
//
// Zone honesty: the VPS runs UTC, CI runs TZ=Asia/Kolkata. The stamp tests below
// fail on the old code in EVERY zone (the old stamp had no `Z`). The ORDER
// inversion the old string compare gets wrong needs a zone offset above 10
// minutes, so those cases assert only under a non-zero offset (the CI zone) and
// say so; the equal-instant and fallback cases hold everywhere. Fixtures are
// built from the RUNTIME zone, never hand-written.
//
// Mutants: the stamp back to `now.toIso8601String()`; the comparator back to a
// string compare; the comparator ignoring the instant of a `Z` / `+00:00` pair.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart';

void main() {
  final local = DateTime(2026, 12, 7, 16, 50, 14, 938);

  test('utcInstantStamp: UTC with a Z, the same instant (every zone)', () {
    final s = utcInstantStamp(local);
    expect(s.endsWith('Z'), isTrue);
    expect(DateTime.parse(s).isUtc, isTrue);
    expect(DateTime.parse(s), local.toUtc());
    expect(s, local.toUtc().toIso8601String());
  });

  test('the old stamp had no Z in any zone (what the writers did)', () {
    expect(local.toIso8601String().endsWith('Z'), isFalse);
  });

  test('Z and +00:00 of one instant compare equal (every zone)', () {
    expect(
        compareCustomFoodCreatedAt(
            '2026-12-07T11:20:14.938Z', '2026-12-07T11:20:14.938+00:00'),
        0);
  });

  test('an empty or garbage stamp loses to a parsed one; two unparseable fall '
      'back to the string order (every zone)', () {
    const ok = '2026-12-07T11:20:14.938Z';
    expect(compareCustomFoodCreatedAt(ok, ''), greaterThan(0));
    expect(compareCustomFoodCreatedAt('', ok), lessThan(0));
    expect(compareCustomFoodCreatedAt(ok, 'garbage'), greaterThan(0));
    expect(compareCustomFoodCreatedAt(null, ok), lessThan(0));
    expect(compareCustomFoodCreatedAt('b-bad', 'a-bad'), greaterThan(0));
    expect(compareCustomFoodCreatedAt('', ''), 0);
  });

  test('a later instant wins whatever the strings say (needs a zone offset '
      'above 10 minutes: the CI zone)', () {
    final oldLocal = local.toIso8601String(); // no offset: the phone's clock
    // 10 minutes after the same instant, written in the NEW form.
    final newer = local.toUtc().add(const Duration(minutes: 10));
    final newUtc = newer.toIso8601String();
    // The instant order is the truth in every zone.
    expect(compareCustomFoodCreatedAt(newUtc, oldLocal), greaterThan(0));
    expect(compareCustomFoodCreatedAt(oldLocal, newUtc), lessThan(0));
    if (local.timeZoneOffset.inMinutes > 10) {
      // East of UTC by more than 10 minutes (the CI zone): the string compare
      // puts the 11:30Z stamp BEFORE the 16:50 local one. Pin that this fixture
      // really separates the old rule from the new one.
      expect(newUtc.compareTo(oldLocal) < 0, isTrue,
          reason: 'the fixture must be one the old string compare gets wrong');
    }
  });

  test('a no-offset local string and its own UTC form are the same instant '
      '(every zone)', () {
    expect(
        compareCustomFoodCreatedAt(
            local.toIso8601String(), local.toUtc().toIso8601String()),
        0);
  });
}
