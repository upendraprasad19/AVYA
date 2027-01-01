// AS2c, T1: which entries are news, and the notice's sentence. Pure.
// Plan docs/plans/athlete-state-as2c-home-news.md, D1, D3.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_news_provider.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/services/captains_log_announced.dart';
import 'package:icanbefitter/features/profile/services/captains_log_text.dart';

const _today = '2026-12-21';
const _training = CaptainsLogKind.trainingDays;
const _weight = CaptainsLogKind.weightDirection;
const _foods = CaptainsLogKind.favouriteFoods;

void main() {
  test('the stored names: a rename would announce an old entry again', () {
    expect([for (final k in CaptainsLogKind.values) k.name], [
      'trainingDays',
      'liftProgress',
      'weightDirection',
      'dailyBurn',
      'loggingDays',
      'proteinMeal',
      'favouriteFoods',
      'usualSleep',
      'usualSteps',
    ]);
    expect(CaptainsLogAnnounced.key, 'captains_log_announced');
  });

  test('the first look is the baseline: all read, or the introduction',
      () {
    expect(captainsLogAfterLook(null, {}, _today), {'intro': _today});
    expect(captainsLogAfterLook(null, {_training, _foods}, _today),
        {'trainingDays': 'read', 'favouriteFoods': 'read'});
  });

  test('later looks announce what has no entry, whatever the entry says', () {
    expect(captainsLogAfterLook({}, {_training, _weight}, _today),
        {'trainingDays': _today, 'weightDirection': _today});
    for (final old in ['read', '2026-12-01', _today, 7, null]) {
      expect(captainsLogAfterLook({'trainingDays': old}, {_training}, _today),
          isNull,
          reason: '$old');
    }
    expect(
        captainsLogAfterLook(
            {'aNewerBuildsEntry': 'read'}, {_training}, _today),
        {'trainingDays': _today});
  });

  test('the introduction: while nothing was ever written, once', () {
    expect(captainsLogAfterLook({}, {}, _today), {'intro': _today});
    expect(captainsLogAfterLook({'aNewerBuildsEntry': 'read'}, {}, _today),
        {'intro': _today});
    for (final old in ['read', '2026-12-01', _today, 7, null]) {
      expect(captainsLogAfterLook({'intro': old}, {}, _today), isNull);
      expect(captainsLogAfterLook({'trainingDays': old}, {}, _today), isNull,
          reason: 'the log had something to show once');
    }
    expect(kCaptainsLogIntro, 'intro');
    expect([for (final k in CaptainsLogKind.values) k.name],
        isNot(contains(kCaptainsLogIntro)));
  });

  test('news wins: an entry known on the day of the introduction ends it', () {
    final stored = {'intro': _today};
    final add = captainsLogAfterLook(stored, {_training}, _today)!;
    expect(add, {'trainingDays': _today, 'intro': 'read'});
    final map = {...stored, ...add};
    expect(captainsLogAnnouncedOn(map, _today), [_training]);
    expect(captainsLogIntroOn(map, _today), isFalse);
    // On any other day it has gone by itself.
    for (final old in ['read', '2026-12-20']) {
      expect(captainsLogAfterLook({'intro': old}, {_training}, _today),
          {'trainingDays': _today});
    }
  });

  test('introduced on its day only', () {
    expect(captainsLogIntroOn({'intro': _today}, _today), isTrue);
    expect(captainsLogIntroOn({'intro': '2026-12-20'}, _today), isFalse);
    expect(captainsLogIntroOn({'intro': 'read'}, _today), isFalse);
    expect(captainsLogIntroOn({}, _today), isFalse);
    expect(captainsLogIntroOn(null, _today), isFalse);
  });

  test('the card holds what was announced today, in the order of the log', () {
    expect(
        captainsLogAnnouncedOn({
          'favouriteFoods': _today,
          'trainingDays': _today,
          'weightDirection': '2026-12-20',
          'loggingDays': 'read',
          'proteinMeal': 7,
          'aNewerBuildsEntry': _today,
        }, _today),
        [_training, _foods]);
    expect(captainsLogAnnouncedOn(null, _today), isEmpty);
    expect(captainsLogAnnouncedOn({}, _today), isEmpty);
  });

  test('only a known entry can be news', () {
    CaptainsLogEntry e(CaptainsLogKind k, CaptainsLogState s) =>
        CaptainsLogEntry(kind: k, state: s);
    expect(
        knownKindsOf(CaptainsLog([
          e(_training, CaptainsLogState.known),
          e(_weight, CaptainsLogState.noPattern),
          e(CaptainsLogKind.loggingDays, CaptainsLogState.needsMore),
          e(CaptainsLogKind.proteinMeal, CaptainsLogState.failed),
        ])),
        {_training});
  });

  test('the sentence for one, two, three and all entries', () {
    String line(Iterable<CaptainsLogKind> kinds) => CaptainsLogCopy.newsLine(
        [for (final k in kinds) captainsLogTitleOf(k)]);
    expect(line([_weight]), 'Your logs now show: weight direction.');
    expect(line([_training, _weight]),
        'Your logs now show: training days and weight direction.');
    expect(line([_training, _weight, _foods]),
        'Your logs now show: training days, weight direction and usual foods.');
    expect(
        line(CaptainsLogKind.values),
        'Your logs now show: training days, lift progress, weight direction, '
        'daily burn, food logging, protein by meal, usual foods, usual sleep '
        'and usual steps.');
  });
}
