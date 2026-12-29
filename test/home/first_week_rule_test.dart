// The rule of the first week on Home (first month 4): which question is open
// and how long the list stays. Week of Mon 10 March 2031.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/first_week_store.dart';
import 'package:icanbefitter/features/home/services/first_week.dart';

const mon = '2031-03-10', tue = '2031-03-11', wed = '2031-03-12';

void main() {
  FirstWeekAsk? ask(
          {Map<String, String> marks = const {'started': mon},
          String today = mon,
          bool hasTime = false,
          bool trained = false,
          String? first = mon,
          bool canMove = false}) =>
      firstWeekAsk(
          marks: marks, today: today, hasTime: hasTime, trained: trained, firstWorkout: first, canMove: canMove);

  test('the first workout is today: the time', () {
    expect(ask(), FirstWeekAsk.time);
    expect(ask(hasTime: true), isNull);
    expect(ask(marks: {'started': mon, 'time_asked': mon}), isNull);
    expect(ask(trained: true), isNull);
    expect(ask(first: null), isNull);
  });
  test('it can move to today: that first, on the day of the sign-up only', () {
    expect(ask(first: wed, canMove: true), FirstWeekAsk.startToday);
    expect(ask(first: wed, canMove: true, hasTime: true), FirstWeekAsk.startToday);
    expect(ask(first: wed, canMove: true, marks: {'started': mon, 'rest_asked': mon}), FirstWeekAsk.time);
    expect(ask(first: wed, canMove: true, today: tue), FirstWeekAsk.time);
    // The time is answered: Home is not asked about moving after it.
    expect(ask(first: wed, canMove: true, marks: {'started': mon, 'time_asked': mon}), isNull);
  });
  test('seven days, and nobody without a sign-up on this build', () {
    expect(inFirstWeek({'started': mon}, '2031-03-16'), isTrue);
    expect(inFirstWeek({'started': mon}, '2031-03-17'), isFalse);
    expect(ask(today: '2031-03-17'), isNull);
    expect(ask(marks: {}), isNull);
    expect(firstWeekListShown({}, mon), isFalse);
  });
  test('the list goes the day after its last step', () {
    const done = {'started': mon, 'all_done': tue};
    expect(firstWeekListShown(done, tue), isTrue);
    expect(firstWeekListShown(done, wed), isFalse);
    expect(firstWeekListShown({'started': mon}, '2031-03-16'), isTrue);
    expect(firstWeekListShown({'started': mon}, '2031-03-17'), isFalse);
  });
}
