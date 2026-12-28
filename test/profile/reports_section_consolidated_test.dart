import 'package:flutter_test/flutter_test.dart';
import '../helpers/read_screen_source.dart';

void main() {
  late String src;

  setUpAll(() {
    // Comment-stripped: a row commented out instead of deleted must not count.
    src = readScreenSourceStripped('profile');
  });

  test('the list rows of REPORTS share one _buildCard, in order, after the '
      'weekly report', () {
    final at = [
      src.indexOf('WeeklyReportCard('),
      for (final row in [
        "'Progress Comparison'",
        "'Photos'",
        'ProgressReviewCopy.title',
        'CaptainsLogCopy.title',
      ])
        src.indexOf('title: $row'),
    ];
    expect(at, everyElement(isNot(-1)));
    expect(at, [...at]..sort());
    // From the first row's title on: a second `_buildCard` would be a second card.
    expect('_buildCard'.allMatches(src.substring(at[1], at.last)), isEmpty);
  });
}
