// Which missed workout Home asks about, and when (first month 3a). Pure.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/missed_question_copy.dart';
import 'package:icanbefitter/features/home/services/missed_question.dart';

// Monday 10 March 2031.
const mon = '2031-03-10', tue = '2031-03-11', sat = '2031-03-15', sun = '2031-03-16';

void main() {
  ({String day, bool evening})? ask(String today,
          {int minute = 9 * 60,
          bool? morning = false,
          String? asked,
          Set<String> missed = const {}}) =>
      missedQuestionDay(
          today: today,
          minute: minute,
          morningPerson: morning,
          asked: asked,
          missed: missed.contains);

  test('the day after, all day, whoever it is', () {
    for (final morning in [true, false, null]) {
      expect(ask(tue, morning: morning, minute: 0, missed: {mon}), (day: mon, evening: false));
      expect(ask(tue, morning: morning, minute: 1439, missed: {mon}), (day: mon, evening: false));
    }
    expect(ask(tue), isNull);
  });

  test('the same evening from 8 PM, for a morning person only', () {
    expect(ask(mon, morning: true, minute: 1199, missed: {mon}), isNull);
    expect(ask(mon, morning: true, minute: 1200, missed: {mon}), (day: mon, evening: true));
    expect(ask(mon, morning: false, minute: 1300, missed: {mon}), isNull);
    expect(ask(mon, morning: null, minute: 1300, missed: {mon}), isNull);
    expect(ask(mon, morning: true, minute: 1300), isNull);
  });

  test('a Sunday is never asked about, Saturday is', () {
    expect(ask(sun, morning: true, minute: 1300, missed: {sun}), isNull);
    expect(ask('2031-03-17', missed: {sun}), isNull, reason: 'the week is over');
    expect(ask(sun, missed: {sat}), (day: sat, evening: false));
    expect(ask(sat, morning: true, minute: 1200, missed: {sat}), (day: sat, evening: true));
  });

  test('one day a week: the first one asked takes it', () {
    expect(ask('2031-03-13', asked: mon, missed: {mon, tue, '2031-03-12'}), isNull);
    expect(ask(tue, asked: mon, missed: {mon}), (day: mon, evening: false));
    expect(ask(tue, asked: tue, morning: true, minute: 1200, missed: {mon, tue}),
        (day: tue, evening: true),
        reason: 'the other day keeps quiet, the asked one stands');
    expect(ask(tue, morning: true, minute: 1200, missed: {mon, tue}), (day: mon, evening: false));
  });

  test('once asked it stands when the usual time changes', () {
    expect(ask(mon, asked: mon, morning: false, minute: 1205, missed: {mon}), (day: mon, evening: true));
  });

  test('before noon is a morning person', () {
    expect(isMorningPerson(usualMinute: 719, partOfDay: 'evening'), isTrue);
    expect(isMorningPerson(usualMinute: 720, partOfDay: 'morning'), isFalse);
    expect(isMorningPerson(usualMinute: null, partOfDay: 'morning'), isTrue);
    expect(isMorningPerson(usualMinute: null, partOfDay: 'evening'), isFalse);
    expect(isMorningPerson(usualMinute: null, partOfDay: null), isNull);
  });

  test('the minute is an IST one', () {
    expect(istMinuteOf(DateTime.utc(2031, 3, 10, 14, 30)), 1200);
    expect(istMinuteOf(DateTime.utc(2031, 3, 10, 18, 30)), 0);
  });

  test('the words', () {
    final on = DateTime(2031, 3, 13);
    expect(MissedQuestionCopy.lifeHappens('Asha', 0, on), "It's okay, life happens, Asha. Let's get back to it today.");
    expect(MissedQuestionCopy.lifeHappens('Asha', 1, on), "It's okay, life happens, Asha. Let's get back to it tomorrow.");
    expect(MissedQuestionCopy.lifeHappens('', 2, on), "It's okay, life happens. Let's get back to it on Thursday.");
    expect(MissedQuestionCopy.lifeHappens('Asha', null, null), "It's okay, life happens, Asha.");
    expect(MissedQuestionCopy.stayStrong('Asha', 0, on), 'Stay strong, Asha. Come back today stronger.');
    expect(MissedQuestionCopy.stayStrong('Asha', 1, on), 'Stay strong, Asha. Come back tomorrow stronger.');
    expect(MissedQuestionCopy.stayStrong('', 3, on), 'Stay strong. Come back stronger on Thursday.');
    expect(MissedQuestionCopy.stayStrong('Asha', null, null), 'Stay strong, Asha.');
  });
}
