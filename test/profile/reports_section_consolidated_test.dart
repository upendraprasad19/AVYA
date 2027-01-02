import 'package:flutter_test/flutter_test.dart';
import '../helpers/read_screen_source.dart';

void main() {
  late String src;

  setUpAll(() {
    // Comment-stripped: a row commented out instead of deleted must not count.
    src = readScreenSourceStripped('profile');
  });

  test('the rows of REPORTS share one _buildCard, the log first', () {
    final at = [
      src.indexOf("SectionHeader('REPORTS')"),
      src.indexOf('title: CaptainsLogCopy.title'),
      src.indexOf('WeeklyReportCard('),
      src.indexOf("title: 'Progress Comparison'"),
      src.indexOf("title: 'Photos'"),
    ];
    expect(at, everyElement(isNot(-1)));
    expect(at, [...at]..sort());
    // From the first row's title on: a second `_buildCard` would be a second card.
    expect('_buildCard'.allMatches(src.substring(at[1], at.last)), isEmpty);
  });
}
