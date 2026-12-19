// OI-693: the coach's log card shows what it will save. `logSetCardSummary`
// builds the line from the PAYLOAD the dispatcher writes (a walk used to read
// "0kg x 0 x 1 sets" and hid its minutes and distance).
// Mutants: the legacy branch removed; the new branch printing reps only.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/ai_coach/widgets/tool_confirm_card.dart';

void main() {
  test('a payload with no duration and no distance prints the line it always '
      'printed, weighted and bodyweight, raw values and all', () {
    expect(
        logSetCardSummary('Bench Press',
            {'weightKg': 60, 'reps': 8, 'sets': 3}),
        'Bench Press \u2014 60kg \u00d7 8 \u00d7 3 sets');
    expect(
        logSetCardSummary('Bench Press',
            {'weightKg': 60.0, 'reps': 8, 'sets': 3}),
        'Bench Press \u2014 60.0kg \u00d7 8 \u00d7 3 sets',
        reason: 'the sheet sends a double');
    expect(
        logSetCardSummary('Push Up', {'weightKg': 0, 'reps': 10, 'sets': 3}),
        'Push Up \u2014 0kg \u00d7 10 \u00d7 3 sets');
    expect(
        logSetCardSummary('Push Up', {
          'weightKg': 0,
          'reps': 10,
          'sets': 1,
          'durationSeconds': 0,
          'distanceKm': 0,
        }),
        'Push Up \u2014 0kg \u00d7 10 \u00d7 1 sets',
        reason: 'a 0 is "not given"');
  });

  test('a duration or a distance: only the parts above 0', () {
    expect(
        logSetCardSummary('Walking',
            {'weightKg': 0, 'reps': 0, 'sets': 1, 'durationSeconds': 1800}),
        'Walking \u2014 30 min \u00d7 1 set');
    expect(
        logSetCardSummary('Walking', {
          'weightKg': 0,
          'reps': 0,
          'sets': 1,
          'durationSeconds': 1800,
          'distanceKm': 5,
        }),
        'Walking \u2014 30 min \u00b7 5.0 km \u00d7 1 set');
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
        'Farmers Carry \u2014 40kg \u00b7 2 reps \u00b7 90 s \u00b7 0.1 km \u00d7 3 sets');
  });
}
