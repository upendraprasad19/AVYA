// The numbers a DONE workout day shows (diagnose 60e11c): what was done.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/done_day_numbers.dart';

void main() {
  test('exercises: the logged count; the plan count only when nothing was logged', () {
    expect(doneDayExerciseCount(plannedCount: 6, loggedCount: 3), 3);
    expect(doneDayExerciseCount(plannedCount: 3, loggedCount: 5), 5);
    expect(doneDayExerciseCount(plannedCount: 6, loggedCount: 0), 6);
    expect(doneDayExerciseCount(plannedCount: 0, loggedCount: 0), 0);
    expect(doneDayExerciseCount(plannedCount: -2, loggedCount: 0), 0);
  });

  test('minutes: the recorded time rounded, at least 1; none recorded is null', () {
    expect(doneDayMinutes(2727), 45, reason: "the founder's 8 Dec workout");
    expect(doneDayMinutes(2730), 46);
    expect(doneDayMinutes(20), 1, reason: 'a recorded time never prints 0 MIN');
    expect(doneDayMinutes(60), 1);
    expect(doneDayMinutes(0), isNull);
    expect(doneDayMinutes(-5), isNull);
    expect(doneDayMinutes(null), isNull);
  });

  test('the pair', () {
    final n = doneDayNumbers(plannedCount: 6, loggedCount: 3, durationSeconds: 2727);
    expect(n.exerciseCount, 3);
    expect(n.minutes, 45);
    final tap = doneDayNumbers(plannedCount: 6, loggedCount: 0, durationSeconds: null);
    expect(tap.exerciseCount, 6);
    expect(tap.minutes, isNull);
  });
}
