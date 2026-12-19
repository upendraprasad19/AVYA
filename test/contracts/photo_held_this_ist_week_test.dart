// Weight photo timeline, slice 1 (docs/plans/weight-photo-checkin.md, 3.1).
//
// `photoHeldThisIstWeek`: the weekly check-in's "done" rule. The week is the
// server's: Monday 00:00 IST. Every expected value below is written by hand
// (IST = UTC + 5:30, so Monday 00:00 IST is Sunday 18:30 UTC).
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/progress_photo_index.dart';

Map<String, dynamic> _row({String? created, String? taken}) => {
      'id': 'p',
      'created_at': created,
      'taken_at': taken,
    };

void main() {
  // Wednesday 9 Dec 2026, 10:00 IST. Its week began Monday 7 Dec 00:00 IST
  // = Sunday 6 Dec 18:30:00.000 UTC.
  final now = DateTime.utc(2026, 12, 9, 4, 30);

  test('no rows: not held', () {
    expect(photoHeldThisIstWeek(const [], now), isFalse);
  });

  test('a photo created exactly at Monday 00:00:00.000 IST is this week', () {
    expect(
        photoHeldThisIstWeek(
            [_row(created: '2026-12-06T18:30:00.000Z')], now),
        isTrue);
  });

  test('a photo created at Sunday 23:59:59.999 IST is last week', () {
    expect(
        photoHeldThisIstWeek(
            [_row(created: '2026-12-06T18:29:59.999Z')], now),
        isFalse);
  });

  test('a photo later in the week is held', () {
    expect(
        photoHeldThisIstWeek(
            [_row(created: '2026-12-08T02:00:00+00:00')], now),
        isTrue);
  });

  test('one old row and one of this week: held', () {
    expect(
        photoHeldThisIstWeek([
          _row(created: '2026-11-20T02:00:00Z'),
          _row(created: '2026-12-07T02:00:00Z'),
        ], now),
        isTrue);
  });

  test('only taken_at readable: it decides', () {
    expect(photoHeldThisIstWeek([_row(taken: '2026-12-07T02:00:00Z')], now),
        isTrue);
    expect(photoHeldThisIstWeek([_row(taken: '2026-12-01T02:00:00Z')], now),
        isFalse);
    expect(
        photoHeldThisIstWeek(
            [_row(created: 'nonsense', taken: '2026-12-07T02:00:00Z')], now),
        isTrue);
  });

  test('created_at wins over taken_at when both are readable', () {
    // Uploaded this week, but the picture itself is dated last week.
    expect(
        photoHeldThisIstWeek([
          _row(created: '2026-12-07T02:00:00Z', taken: '2026-11-30T02:00:00Z')
        ], now),
        isTrue);
    // And the reverse: an old upload is not this week's photo.
    expect(
        photoHeldThisIstWeek([
          _row(created: '2026-11-30T02:00:00Z', taken: '2026-12-07T02:00:00Z')
        ], now),
        isFalse);
  });

  test('unreadable or missing dates are not counted', () {
    expect(photoHeldThisIstWeek([_row()], now), isFalse);
    expect(photoHeldThisIstWeek([_row(created: '', taken: 'x')], now), isFalse);
    expect(
        photoHeldThisIstWeek([
          {'id': 'p', 'created_at': 20261207, 'taken_at': null}
        ], now),
        isFalse);
  });

  test('a value without an offset is read as UTC', () {
    expect(
        photoHeldThisIstWeek([_row(created: '2026-12-06T18:30:00.000')], now),
        isTrue);
    expect(
        photoHeldThisIstWeek([_row(created: '2026-12-06T18:29:59.000')], now),
        isFalse);
  });

  test('year end: Friday 1 Jan 2027 belongs to the week of Monday 28 Dec 2026',
      () {
    final newYear = DateTime.utc(2027, 1, 1, 6); // Fri 1 Jan 11:30 IST
    // Monday 28 Dec 2026 00:00 IST = Sunday 27 Dec 18:30 UTC.
    expect(
        photoHeldThisIstWeek(
            [_row(created: '2026-12-27T18:30:00.000Z')], newYear),
        isTrue);
    expect(
        photoHeldThisIstWeek(
            [_row(created: '2026-12-27T18:29:59.999Z')], newYear),
        isFalse);
  });
}
