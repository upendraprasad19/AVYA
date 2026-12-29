// The sick days as Home shows them (first month 3b).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_service.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_store.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';

/// The sick days that hold today, null when today is none. Follows today's row,
/// which a new day and every schedule change refresh.
final sickSpanProvider = Provider<SickSpan?>((ref) {
  if (ref.watch(authUserIdTokenProvider) == '<anon>') return null;
  ref.watch(todayWorkoutProvider);
  final revision = SickDaysStore.instance.revision;
  void onChange() => ref.invalidateSelf();
  revision.addListener(onChange);
  ref.onDispose(() => revision.removeListener(onChange));
  return SickDaysService.instance.current();
});
