// The one list of short month names and the one of weekday names (UI reuse,
// docs/plans/ui-reuse.md PR 3). 48 places used to write their own copy; they
// now read these, so a wrong word or order here is wrong on every screen.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_copy.dart';
import 'package:icanbefitter/core/utils/date_utils.dart';
import 'package:icanbefitter/core/utils/measurement_units.dart';

void main() {
  test('months: twelve, January first, as date.month counts them', () {
    expect([for (var m = 1; m <= 12; m++) kMonthsShort[DateTime(2026, m).month - 1]], [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ]);
    expect(kMonthsShort, hasLength(12));
  });

  test('weekdays: seven, Monday first, as date.weekday counts them', () {
    // 2026-06-01 is a Monday.
    expect([for (var d = 1; d <= 7; d++) kWeekdaysShort[DateTime(2026, 6, d).weekday - 1]],
        ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']);
    expect(kWeekdaysShort, hasLength(7));
  });

  test('a chat day label names every month and weekday', () {
    final now = DateTime(2027, 6, 1);
    expect(chatDayLabel(DateTime(2026, 1, 5), now: now), 'Mon 5 Jan 2026');
    expect(chatDayLabel(DateTime(2026, 12, 27), now: now), 'Sun 27 Dec 2026');
  });

  test('the screens around the list keep their own order and words', () {
    expect(formatShortIstDate('2026-01-05', todayIst: '2026-06-01'), '5 Jan');
    expect(formatShortIstDate('2025-12-05', todayIst: '2026-06-01'), '5 Dec 2025');
    expect(DaySwapCopy.weekRange('2026-09-28'), 'Sep 28 – Oct 4');
    expect(DaySwapCopy.dayUpper('2026-09-25'), 'FRI 25');
  });
}
