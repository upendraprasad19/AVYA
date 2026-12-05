// B-pass B3 (Landing 2a, diagnose 7c2e91): `utcDateOfIstDateStr` is the instant
// every coach writer that holds an IST date string hands to an IST-keyed
// write, and the parser `dayLabel` reads. It had no test of its own.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

void main() {
  test('a real day is UTC midnight of that day, and keys back to itself', () {
    final d = utcDateOfIstDateStr('2026-07-15')!;
    expect(d.isUtc, isTrue);
    expect([d.year, d.month, d.day, d.hour, d.minute], [2026, 7, 15, 0, 0]);
    expect(istDateStr(d), '2026-07-15');
  });

  test('a leap day is a day; 29 Feb of a common year is not', () {
    expect(utcDateOfIstDateStr('2028-02-29'), DateTime.utc(2028, 2, 29));
    expect(utcDateOfIstDateStr('2026-02-29'), isNull);
  });

  test('anything that is not three integer parts is null', () {
    for (final bad in ['', '2026-07', '2026-07-15-01', '2026-xx-15', 'today']) {
      expect(utcDateOfIstDateStr(bad), isNull, reason: bad);
    }
  });

  test('a day that does not exist is null, not a DIFFERENT day', () {
    // DateTime.utc rolls these over (2026-13-45 -> 14 Feb 2027): a write
    // keyed from that instant would land on a day nobody asked for.
    // '2026-00-10' and '2026-13-15' keep their day number (only the month
    // moves); '2026-01-366' keeps its month number (1 Jan of the next year).
    for (final bad in ['2026-13-45', '2026-02-30', '2026-00-10', '2026-13-15',
        '2026-04-31', '2026-06-00', '2026-01-366']) {
      expect(utcDateOfIstDateStr(bad), isNull, reason: bad);
    }
  });
}
