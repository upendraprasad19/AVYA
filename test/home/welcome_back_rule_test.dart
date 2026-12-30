// When Home greets somebody who missed two or more workouts in a row (plan
// docs/plans/2026-12-30-welcome-back.md). Pure. Mon 9 June 2031 starts the week.
import 'package:icanbefitter/features/home/services/welcome_back.dart';
import 'package:test/test.dart';

const sat7 = '2031-06-07', sun8 = '2031-06-08', mon = '2031-06-09';
const tue = '2031-06-10', wed = '2031-06-11', thu = '2031-06-12', fri = '2031-06-13';

void main() {
  test('from two missed on, once per break', () {
    bool stands(List<String> run, [String? doneOn]) =>
        welcomeBackStands(run, doneOn: doneOn);
    expect(stands([]), isFalse);
    expect(stands([thu]), isFalse);
    expect(stands([thu, wed]), isTrue);
    expect(stands([thu, wed, tue], fri), isFalse, reason: 'put away today');
    expect(stands([thu, wed, tue], tue), isFalse, reason: 'on its first day');
    expect(stands([thu, wed, tue], mon), isTrue, reason: 'an earlier break');
  });

  test('only a missed workout of this week may be done today, the first one', () {
    expect(firstMissedThisWeek([thu, wed, tue], fri), tue);
    expect(firstMissedThisWeek([tue, mon, sat7], wed), mon);
    expect(firstMissedThisWeek([sun8, sat7], mon), isNull);
  });

  test('the question is about the last one, never a Sunday, never twice a week', () {
    String? ask(List<String> run, [Set<String> answered = const {}]) =>
        missedDayToAsk(run, answered: answered.contains);
    expect(ask([thu, wed]), thu);
    expect(ask([sun8, sat7]), sat7);
    expect(ask([thu, wed], {thu}), isNull);
    expect(ask([sun8]), isNull);
  });
}
