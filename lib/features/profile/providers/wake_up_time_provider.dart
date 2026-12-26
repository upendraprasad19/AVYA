import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/clock_text.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show restoreCompletedTickProvider;
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import 'profile_provider.dart';

/// The stored wake-up time as `HH:MM`, or null (OI-737): what the server sends
/// the morning message by. Read from the box, and again when the profile is
/// written or a restore ends (a restore writes the box and rebuilds no profile
/// provider).
final wakeUpTimeProvider = Provider.autoDispose<String?>((ref) {
  final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
  // Signed out, boxes closed, or the boxes of another account.
  if (HiveUserSession.currentOwnerFullId != token) return null;
  ref.watch(restoreCompletedTickProvider);
  ref.watch(userProfileProvider.select((p) => p['wake_up_time']));
  return clockOf(UserRepository.instance.getProfile()?['wake_up_time']);
});
