// The sick days and the days without a gym as Home shows them (first month 3b,
// 3c).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/no_gym/no_gym_rules.dart';
import 'package:icanbefitter/core/services/no_gym/no_gym_service.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_service.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_store.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart'
    show userProfileProvider;
import 'package:icanbefitter/features/profile/services/sore_part.dart';

/// What [read] says while somebody is signed in, again with today's row (a new
/// day and every schedule change refresh it) and with each change of the store.
T? _follow<T>(Ref ref, T? Function() read) {
  if (ref.watch(authUserIdTokenProvider) == '<anon>') return null;
  ref.watch(todayWorkoutProvider);
  final revision = SickDaysStore.instance.revision;
  void onChange() => ref.invalidateSelf();
  revision.addListener(onChange);
  ref.onDispose(() => revision.removeListener(onChange));
  return read();
}

/// The sick days that hold today, null when today is none.
final sickSpanProvider = Provider<SickSpan?>(
    (ref) => _follow(ref, SickDaysService.instance.current));

/// The place that hurts to ask about today (first month 3d).
final sorePartProvider = Provider<String?>((ref) {
  ref.watch(userProfileProvider);
  return _follow(ref, sorePartToAsk);
});

/// The running or coming days without a gym.
final noGymProvider =
    Provider<NoGym?>((ref) => _follow(ref, NoGymService.instance.current));
