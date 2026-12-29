// A place that hurts, said on Home (first month 3d, plan
// docs/plans/2026-12-29-first-month-3d-something-hurts.md): an injury of the
// profile like any other, which Home asks about again every week.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_store.dart';
import 'package:icanbefitter/core/utils/injury_vocab.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import 'plan_change.dart';

const int kSoreAskDays = 7;

List<String> _injuriesOf(Map<String, dynamic>? profile) =>
    InjuryVocab.normalize(InjuryVocab.fromProfile(profile?['injuries']));

/// The injuries with or without [part], null when the profile says so already.
Map<String, dynamic>? _with(Map<String, dynamic> profile, String part,
    {required bool hurts}) {
  final injuries = _injuriesOf(profile);
  return injuries.contains(part) == hurts
      ? null
      : {'injuries': InjuryVocab.toggleChip(injuries, part)};
}

/// Adds [part] and builds the plan again from [from] on. False when it could
/// not be saved.
Future<bool> workAroundSorePart(ProviderContainer providers, String part,
    {required DateTime from}) async {
  final saved = await changePlanProfile(
    providers,
    (profile) => _with(profile, part, hurts: true),
    from: from,
    locks: const ['injuries'],
  );
  if (!saved) return false;
  final store = SickDaysStore.instance;
  store.changeSore({...store.sore, part: istTodayStr()});
  return true;
}

/// The place to ask about today, null when there is none. One that was taken
/// out in Edit Profile is not asked about.
String? sorePartToAsk() {
  if (!SickDaysStore.enabled) return null;
  final today = istTodayStr();
  final injuries = _injuriesOf(UserRepository.instance.getProfile());
  final due = [
    for (final e in SickDaysStore.instance.sore.entries)
      if (injuries.contains(e.key) &&
          DaySwapRules.addDays(e.value, kSoreAskDays).compareTo(today) <= 0)
        e.key,
  ]..sort();
  return due.isEmpty ? null : due.first;
}

/// "Still sore": asked again in a week.
void stillSore(String part) {
  final store = SickDaysStore.instance;
  store.changeSore({...store.sore, part: istTodayStr()});
}

/// "It's fine now": out of the profile, and the plan built again from tomorrow
/// (today's workout may have begun).
Future<bool> sorePartIsFine(ProviderContainer providers, String part) async {
  final saved = await changePlanProfile(
    providers,
    (profile) => _with(profile, part, hurts: false),
    from: istMidnight(nowWall()).add(const Duration(days: 1)),
    locks: const ['injuries'],
  );
  if (!saved) return false;
  final store = SickDaysStore.instance;
  store.changeSore({...store.sore}..remove(part));
  return true;
}
