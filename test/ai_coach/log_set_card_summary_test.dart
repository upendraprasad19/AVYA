// OI-693: the coach's log card shows what it will save. `logSetCardSummary`
// builds the line from the PAYLOAD the dispatcher writes (a walk used to read
// "0kg x 0 x 1 sets" and hid its minutes and distance).
// OI-697: the Log workout sheet now sends push-ups without a weight, runs in
// decimal minutes and carries of some metres; the line says those too.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/cardio_format.dart';
import 'package:icanbefitter/features/ai_coach/widgets/tool_confirm_card.dart';

void main() {
  test('a weight prints the line it always printed', () {
    expect(
        logSetCardSummary('Bench Press',
            {'weightKg': 60, 'reps': 8, 'sets': 3}),
        'Bench Press \u2014 60kg \u00d7 8 \u00d7 3 sets');
    expect(
        logSetCardSummary('Bench Press',
            {'weightKg': 60.0, 'reps': 8, 'sets': 3}),
        'Bench Press \u2014 60kg \u00d7 8 \u00d7 3 sets',
        reason: 'the sheet sends a double');
    expect(
        logSetCardSummary('Bench Press',
            {'weightKg': 62.5, 'reps': 8, 'sets': 3}),
        'Bench Press \u2014 62.5kg \u00d7 8 \u00d7 3 sets');
    expect(
        logSetCardSummary('Bench Press', {
          'weightKg': 60,
          'reps': 8,
          'sets': 1,
          'durationSeconds': 0,
          'distanceKm': 0,
        }),
        'Bench Press \u2014 60kg \u00d7 8 \u00d7 1 sets',
        reason: 'a 0 is "not given"');
    expect(logSetCardSummary('X', {'weightKg': 0, 'reps': 0, 'sets': 1}),
        'X \u2014 0kg \u00d7 0 \u00d7 1 sets',
        reason: 'nothing to show: never an empty line');
  });

  test('reps without a weight: no 0 kg', () {
    expect(
        logSetCardSummary('Push Up', {'weightKg': 0.0, 'reps': 10, 'sets': 3}),
        'Push Up \u2014 10 reps \u00d7 3 sets');
    expect(
        logSetCardSummary('Push Up', {'weightKg': 0, 'reps': 10, 'sets': 1}),
        'Push Up \u2014 10 reps \u00d7 1 set');
  });

  test('a duration or a distance: only the parts above 0', () {
    expect(
        logSetCardSummary('Walking',
            {'weightKg': 0, 'reps': 0, 'sets': 1, 'durationSeconds': 1800}),
        'Walking \u2014 30 min \u00d7 1 set');
    expect(
        logSetCardSummary('Walking',
            {'weightKg': 0, 'reps': 0, 'sets': 1, 'durationSeconds': 60}),
        'Walking \u2014 1 min \u00d7 1 set');
    expect(
        logSetCardSummary('Walking',
            {'weightKg': 0, 'reps': 0, 'sets': 1, 'durationSeconds': 61}),
        'Walking \u2014 1 min 1 s \u00d7 1 set');
    expect(
        logSetCardSummary('Walking', {
          'weightKg': 0,
          'reps': 0,
          'sets': 1,
          'durationSeconds': 1800,
          'distanceKm': 5,
        }),
        'Walking \u2014 30 min \u00b7 5 km \u00d7 1 set');
    expect(
        logSetCardSummary('Plank',
            {'weightKg': 0.0, 'reps': 0, 'sets': 3, 'durationSeconds': 45}),
        'Plank \u2014 45 s \u00d7 3 sets');
    expect(
        logSetCardSummary('Walking',
            {'weightKg': 0, 'reps': 0, 'sets': 1, 'distanceKm': 2.5}),
        'Walking \u2014 2.5 km \u00d7 1 set');
    expect(
        logSetCardSummary('Farmers Carry', {
          'weightKg': 40,
          'reps': 2,
          'sets': 3,
          'durationSeconds': 90,
          'distanceKm': 0.1,
        }),
        'Farmers Carry \u2014 40kg \u00b7 2 reps \u00b7 1 min 30 s \u00b7 100 m \u00d7 3 sets');
    expect(
        logSetCardSummary('Treadmill Run', {
          'weightKg': 0.0,
          'reps': 0,
          'sets': 1,
          'durationSeconds': 750,
          'distanceKm': 0.04,
        }),
        'Treadmill Run \u2014 12 min 30 s \u00b7 40 m \u00d7 1 set');
  });

  test('a distance is said as it is stored', () {
    expect([for (final km in [0.01, 0.0005, 0.8, 0.9996, 1.0, 2.4, 5.05, 5.125, 12.34, 10.0, 300.0]) formatExactDistance(km)],
        ['10 m', '0.5 m', '800 m', '999.6 m', '1 km', '2.4 km', '5.05 km', '5.125 km', '12.34 km', '10 km', '300 km']);
  });
}
