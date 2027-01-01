// AS6e-3b (plan docs/plans/athlete-state-as6e3b-review-news.md, D1, D2, D4):
// when Home's notice about a Progress Review is due, and for how long.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/review_news.dart';

void main() {
  test('three days, the first one counted; none after, before or once read', () {
    const news = (period: 'free_lifetime', on: '2026-12-31');
    expect([
      for (final day in [
        '2026-12-30', '2026-12-31', '2027-01-01', '2027-01-02', '2027-01-03', //
        'soon',
      ])
        reviewNewsShows(news, day),
    ], [false, true, true, true, false, false]);
    expect(reviewNewsShows(null, '2026-12-31'), isFalse);
    expect(reviewNewsShows((period: 'free_lifetime', on: 'read'), '2026-12-31'),
        isFalse);
  });

  test('the period the phone holds the user for', () {
    bool covers(String period, {bool pro = false}) => reviewNewsCovers(
        (period: period, on: 'read'), pro: pro, todayKey: '2026-12-31');
    expect(covers('free_lifetime'), isTrue);
    expect(covers('free_lifetime', pro: true), isFalse);
    expect(covers('pro_2026-12', pro: true), isTrue);
    expect(covers('pro_2026-12'), isFalse);
    expect(covers('pro_2026-11', pro: true), isFalse);
    expect(reviewNewsCovers(null, pro: false, todayKey: '2026-12-31'), isFalse);
  });
}
