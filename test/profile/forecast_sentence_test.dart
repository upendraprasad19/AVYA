// AS1b (OI-703): the ONE forecast sentence. Plan
// docs/plans/athlete-state-as1b.md §4, T3.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/weight_callout_copy.dart';
import 'package:icanbefitter/features/profile/services/goal_forecast.dart';

GoalForecast _f(
  ForecastKind kind, {
  int? days,
  int? weeks,
  String? dateKey,
  bool beyondHorizon = false,
  int? gapTenths,
  String? asOfDayKey,
}) =>
    (
      kind: kind,
      days: days,
      weeks: weeks,
      dateKey: dateKey,
      beyondHorizon: beyondHorizon,
      gapTenths: gapTenths,
      asOfDayKey: asOfDayKey,
    );

void main() {
  test('the sentence of every kind (golden)', () {
    final dated12 = (days: 84, weeks: 12, dateKey: '2027-03-13');
    final got = <String, String?>{
      'none': forecastSentence(_f(ForecastKind.none), targetKg: 72),
      'planOnly': forecastSentence(
          _f(ForecastKind.planOnly,
              days: dated12.days, weeks: dated12.weeks, dateKey: dated12.dateKey),
          targetKg: 72),
      'planOnly beyond': forecastSentence(
          _f(ForecastKind.planOnly,
              days: 900, weeks: 129, dateKey: '2029-06-06', beyondHorizon: true),
          targetKg: 72),
      'onTrack': forecastSentence(
          _f(ForecastKind.onTrack,
              days: dated12.days, weeks: dated12.weeks, dateKey: dated12.dateKey),
          targetKg: 72),
      'onTrack beyond': forecastSentence(
          _f(ForecastKind.onTrack,
              days: 400, weeks: 57, dateKey: '2028-01-23', beyondHorizon: true),
          targetKg: 72),
      'behind': forecastSentence(
          _f(ForecastKind.behind, days: 140, weeks: 20, dateKey: '2027-05-08'),
          targetKg: 72),
      'behind beyond': forecastSentence(
          _f(ForecastKind.behind,
              days: 400, weeks: 57, dateKey: '2028-01-23', beyondHorizon: true),
          targetKg: 72),
      'notMoving': forecastSentence(_f(ForecastKind.notMoving), targetKg: 72),
      'reached': forecastSentence(_f(ForecastKind.reached), targetKg: 72),
    };
    expect(got, {
      'none': null,
      'planOnly':
          "At your chosen pace you'll reach 72 kg around 13 Mar 2027 (12 weeks)",
      'planOnly beyond':
          "At your chosen pace you'll reach 72 kg in more than 2 years",
      'onTrack':
          "At your current rate you'll reach 72 kg around 13 Mar 2027 (12 weeks)",
      'onTrack beyond':
          "At your current rate you'll reach 72 kg in more than a year",
      'behind': "At your current rate you'll reach 72 kg around 8 May 2027 "
          '(20 weeks), later than your chosen pace',
      'behind beyond': "At your current rate you'll reach 72 kg in more than "
          'a year, later than your chosen pace',
      'notMoving':
          'Your recent weigh-ins show no clear movement toward 72 kg yet',
      'reached': "You've reached your goal weight!",
    });
  });

  test('one week is "1 week"; a single-digit day has no leading zero', () {
    expect(
      forecastSentence(
          _f(ForecastKind.onTrack, days: 7, weeks: 1, dateKey: '2027-01-02'),
          targetKg: 72),
      "At your current rate you'll reach 72 kg around 2 Jan 2027 (1 week)",
    );
    expect(
      forecastSentence(
          _f(ForecastKind.planOnly, days: 14, weeks: 2, dateKey: '2027-01-02'),
          targetKg: 72),
      "At your chosen pace you'll reach 72 kg around 2 Jan 2027 (2 weeks)",
    );
  });

  test('a fractional target keeps its decimal, a whole one has none', () {
    expect(forecastSentence(_f(ForecastKind.notMoving), targetKg: 71.5),
        'Your recent weigh-ins show no clear movement toward 71.5 kg yet');
    expect(forecastSentence(_f(ForecastKind.notMoving), targetKg: 72.0),
        'Your recent weigh-ins show no clear movement toward 72 kg yet');
  });

  test('the Maintain lines are the app\'s existing copy, for the same tenths',
      () {
    for (final tenths in [0, -12, 12, 30]) {
      expect(
        forecastSentence(
            _f(ForecastKind.maintainOnTarget, gapTenths: tenths),
            targetKg: 75),
        WeightCalloutCopy.onTargetLine(gapTenths: tenths, target: 75),
      );
    }
    for (final tenths in [-34, 31]) {
      expect(
        forecastSentence(
            _f(ForecastKind.maintainOffTarget, gapTenths: tenths),
            targetKg: 75),
        WeightCalloutCopy.offTargetLine(gapTenths: tenths, target: 75),
      );
    }
    expect(
      forecastSentence(_f(ForecastKind.maintainOnTarget, gapTenths: -12),
          targetKg: 75),
      'Holding the line · 1.2 kg from your 75 kg target',
    );
  });

  test('the "as of" suffix is appended to the Maintain lines only', () {
    final suffix = WeightCalloutCopy.asOfSuffix(
      lastDay: DateTime.utc(2026, 11, 3),
      today: DateTime.utc(2026, 12, 19),
    );
    expect(
      forecastSentence(_f(ForecastKind.maintainOnTarget, gapTenths: -12),
          targetKg: 75, asOfSuffix: suffix),
      'Holding the line · 1.2 kg from your 75 kg target · as of 3 Nov',
    );
    expect(
      forecastSentence(_f(ForecastKind.maintainOffTarget, gapTenths: -34),
          targetKg: 75, asOfSuffix: suffix),
      '${WeightCalloutCopy.offTargetLine(gapTenths: -34, target: 75)}$suffix',
    );
    // Every other kind ignores it.
    expect(
        forecastSentence(_f(ForecastKind.reached),
            targetKg: 75, asOfSuffix: suffix),
        kGoalReachedSentence);
    expect(
        forecastSentence(_f(ForecastKind.notMoving),
            targetKg: 75, asOfSuffix: suffix),
        'Your recent weigh-ins show no clear movement toward 75 kg yet');
  });

  test('dayMonthYear: day, short month, year', () {
    expect(WeightCalloutCopy.dayMonthYear(DateTime.utc(2027, 3, 14)),
        '14 Mar 2027');
    expect(WeightCalloutCopy.dayMonthYear(DateTime.utc(2026, 12, 1)),
        '1 Dec 2026');
  });

  // Presence only (rule 21): the three "reached" strings agree until the flip
  // of enable_one_forecast (OI-711) deletes the callout's literal and points
  // the chart footer at the one constant.
  test('the reached sentence equals the two strings the app prints today', () {
    final callout = File(
            'lib/features/profile/widgets/weight_projection_callout.dart')
        .readAsStringSync();
    final footer =
        File('lib/shared/widgets/weight_trend_chart.dart').readAsStringSync();
    // The callout writes it single-quoted with an escaped apostrophe.
    final escaped = kGoalReachedSentence.replaceAll("'", r"\'");
    expect(callout.contains("'$escaped'"), isTrue,
        reason: 'the Reports callout no longer prints the reached sentence');
    expect(footer.contains('"$kGoalReachedSentence"'), isTrue,
        reason: 'the Home chart footer no longer prints the reached sentence');
  });
}
