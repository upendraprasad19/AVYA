// Whether a phase advance is generating for the signed-in user right now
// (OI-646, diagnose a7c3d1, plan docs/plans/web-obs-home-preparing-phase.md).
//
// The signal lives in `pro_phase_advance.dart` (a per-user count plus a
// tick); this is its bridge into Riverpod, the same shape as
// `restoreCompletedTickProvider`. Imports neither provider file of Home or
// Train, so both may watch it.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/shared/services/pro_phase_advance.dart';

/// True from the moment a phase advance's guards passed until its commit (or
/// its failure) is over, for the CURRENT user only. In that stretch the plan
/// window, the day rows and `current_phase` disagree, so a reader must not draw
/// a day from them. False with `disable_pro_phase_ensure` set (the one switch
/// of the post-restore ensure returns every reader to its old behaviour).
final phaseBuildRunningProvider = Provider<bool>((ref) {
  final token = ref.watch(authUserIdTokenProvider);
  void onTick() => ref.invalidateSelf();
  phaseBuildTick.addListener(onTick);
  ref.onDispose(() => phaseBuildTick.removeListener(onTick));
  if (token == '<anon>') return false;
  return SyncFlags.proPhaseEnsureEnabled &&
      phaseBuildRunningFor(HiveUserSession.currentOwnerFullId);
});
