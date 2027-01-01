// AS6e-3a (plan docs/plans/athlete-state-as6e3-review-opens.md, D3): how long
// the free review keeps the diet plan suggestions open.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/free_review_window.dart';

void main() {
  test('from the day before to the fourteenth day, the day of the review '
      'being the first', () {
    bool open(String today) => reviewStillOpens('2026-12-24', today);
    expect(open('2026-12-22'), isFalse);
    expect(open('2026-12-23'), isTrue, reason: 'a clock a little behind');
    expect(open('2026-12-24'), isTrue);
    expect(open('2027-01-06'), isTrue, reason: 'the fourteenth day');
    expect(open('2027-01-07'), isFalse);
    expect(reviewWindowEnds('2026-12-24'), '2027-01-06');
  });

  test('no day, or one that is none: closed, and no last day', () {
    for (final on in [null, '', 'soon', '2026-02-30', '2026-12-24T10:00:00']) {
      expect(reviewStillOpens(on, '2026-12-24'), isFalse, reason: '$on');
      expect(reviewWindowEnds(on), isNull, reason: '$on');
    }
    expect(reviewStillOpens('2026-12-24', 'today'), isFalse);
  });
}
