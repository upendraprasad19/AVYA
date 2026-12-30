// The pure rule behind the Home body fat card (plan docs/plans/body-fat-reminder.md).
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/body_fat_prompt_rules.dart';

const _today = '2026-12-30';

String _ago(int days) => DateTime.utc(2026, 12, 30)
    .subtract(Duration(days: days))
    .toIso8601String()
    .substring(0, 10);

BodyFatPrompt _prompt({
  bool isPro = false,
  FreeBodyFatState free = FreeBodyFatState.available,
  bool adult = true,
  bool measurementsOn = true,
  bool banner = false,
  int? tenure = 60,
  int? figure,
  bool assessed = true,
  int? dismissed,
  int? measurementDismissed,
  int? measurementSkipped,
}) =>
    bodyFatPromptFor(
      isPro: isPro,
      free: free,
      adult: adult,
      todayIst: _today,
      measurementsOn: measurementsOn,
      measurementPromptShowing: banner,
      onboardedIst: tenure == null ? null : _ago(tenure),
      figureIst: figure == null ? null : _ago(figure),
      figureFromAssessment: figure != null && assessed,
      dismissedIst: dismissed == null ? null : _ago(dismissed),
      measurementDismissedIst:
          measurementDismissed == null ? null : _ago(measurementDismissed),
      measurementSkippedIst:
          measurementSkipped == null ? null : _ago(measurementSkipped),
    );

void main() {
  test('the free photo is offered from day 25', () {
    expect(_prompt(tenure: 24), BodyFatPrompt.none);
    expect(_prompt(tenure: 25), BodyFatPrompt.freePhoto);
    expect(_prompt(tenure: null), BodyFatPrompt.none);
    expect(_prompt(tenure: -1), BodyFatPrompt.none);
  });

  test('a minor is not offered the photo', () {
    expect(_prompt(adult: false), BodyFatPrompt.none);
  });

  test('a recent photo or tape figure holds the photo back; a typed one does not', () {
    expect(_prompt(figure: 29), BodyFatPrompt.none);
    expect(_prompt(figure: 30), BodyFatPrompt.freePhoto);
    expect(_prompt(figure: 0, assessed: false), BodyFatPrompt.freePhoto);
  });

  test('once the estimate is gone the tape is asked from day 28', () {
    for (final free in [FreeBodyFatState.used, FreeBodyFatState.noneLeft]) {
      expect(_prompt(free: free, tenure: 27), BodyFatPrompt.none);
      expect(_prompt(free: free, tenure: 28), BodyFatPrompt.freeTape);
      expect(_prompt(free: free, figure: 29, assessed: false), BodyFatPrompt.none);
      expect(_prompt(free: free, figure: 30), BodyFatPrompt.freeTape);
      expect(_prompt(free: free, measurementsOn: false), BodyFatPrompt.none);
    }
  });

  test('the tape card never repeats a measurements ask', () {
    BodyFatPrompt p({bool banner = false, int? dismissed, int? skipped}) => _prompt(
        free: FreeBodyFatState.used,
        banner: banner,
        measurementDismissed: dismissed,
        measurementSkipped: skipped);
    expect(p(banner: true), BodyFatPrompt.none);
    expect(p(dismissed: 29), BodyFatPrompt.none);
    expect(p(dismissed: 30), BodyFatPrompt.freeTape);
    expect(p(skipped: 29), BodyFatPrompt.none);
    expect(p(skipped: 30), BodyFatPrompt.freeTape);
  });

  test('the tape is asked only of someone the formula can answer, once', () {
    BodyFatPrompt p({bool possible = true, int? done}) => bodyFatPromptFor(
          isPro: false,
          free: FreeBodyFatState.used,
          adult: true,
          todayIst: _today,
          measurementsOn: true,
          measurementPromptShowing: false,
          onboardedIst: _ago(60),
          tapePossible: possible,
          tapeDoneIst: done == null ? null : _ago(done),
        );
    expect(p(), BodyFatPrompt.freeTape);
    expect(p(possible: false), BodyFatPrompt.none);
    expect(p(done: 29), BodyFatPrompt.none);
    expect(p(done: 30), BodyFatPrompt.freeTape);
  });

  test('the day\'s tries used up: nothing', () {
    expect(_prompt(free: FreeBodyFatState.blockedToday), BodyFatPrompt.none);
  });

  test('while the server has not answered, a free account is not asked', () {
    expect(_prompt(free: FreeBodyFatState.unknown), BodyFatPrompt.none);
  });

  test('PRO is asked monthly from day 7, whatever the free estimate', () {
    for (final free in FreeBodyFatState.values) {
      expect(_prompt(isPro: true, free: free, tenure: 6), BodyFatPrompt.none);
      expect(_prompt(isPro: true, free: free, tenure: 7), BodyFatPrompt.proPhoto);
    }
    expect(_prompt(isPro: true, figure: 29, assessed: false), BodyFatPrompt.none);
    expect(_prompt(isPro: true, figure: 30), BodyFatPrompt.proPhoto);
    expect(_prompt(isPro: true, adult: false), BodyFatPrompt.proPhoto);
  });

  test('a closed card stays away for 30 days, in every form', () {
    expect(_prompt(dismissed: 29), BodyFatPrompt.none);
    expect(_prompt(dismissed: 30), BodyFatPrompt.freePhoto);
    expect(_prompt(isPro: true, dismissed: 0), BodyFatPrompt.none);
    expect(_prompt(free: FreeBodyFatState.used, dismissed: 0), BodyFatPrompt.none);
  });

  test('a date in the future counts as none', () {
    expect(_prompt(figure: -1), BodyFatPrompt.freePhoto);
    expect(_prompt(dismissed: -1), BodyFatPrompt.freePhoto);
  });
}
