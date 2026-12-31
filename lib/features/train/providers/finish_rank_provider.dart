// The finish screen's rank row (first month 1c): the next rank and the streak
// towards it, as the promotion rule sees it.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/rank_service.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show restoreCompletedTickProvider, streakProvider;
import 'package:icanbefitter/features/profile/providers/profile_provider.dart'
    show userProfileProvider;

import '../services/finish_moments.dart';

/// The next rank as the promotion rule sees it; null until the numbers can be
/// trusted.
final nextRankViewProvider = Provider.autoDispose<NextRankView?>((ref) {
  ref.watch(restoreCompletedTickProvider);
  // A promotion invalidates the profile: the row moves to the next rank.
  ref.watch(userProfileProvider);
  final streak = ref.watch(streakProvider);
  // The same gate the after-completion step uses for the streak: a partial
  // schedule gives a wrong number.
  final settled = SyncFlags.streakReckonUserGateEnabled
      ? SyncService.instance.restoreSettledForCurrentUser
      : SyncService.instance.restoreCompletedTick.value > 0;
  if (!settled) return null;
  return RankService.instance.nextRankView(streakDays: streak);
});

final finishRankProvider = Provider.autoDispose<FinishRankRow?>((ref) {
  final view = ref.watch(nextRankViewProvider);
  return view == null ? null : finishRankRow(view);
});
