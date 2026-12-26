// AS5b-2, moved here with AS6e-1b: one guard for everything that judges the
// user's own logs.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show restoreCompletedTickProvider, restoreGaveUpTickProvider;
import 'package:icanbefitter/features/train/services/session_changes.dart';

/// The token and the open boxes are of one user, and that user's own history is
/// on this phone, so nothing speaks of half a history: this start's restore is
/// over, and every part came back within the last days, now or at an earlier
/// start (OI-744). So an offline start closes the page only until the restore
/// has given up; a new phone does until each part is there.
bool ownLogsAreBack(Ref ref) {
  final token = ref.watch(authUserIdTokenProvider);
  ref.watch(restoreCompletedTickProvider);
  ref.watch(restoreGaveUpTickProvider);
  if (token == '<anon>' || HiveUserSession.currentOwnerFullId != token) {
    return false;
  }
  try {
    return SyncService.instance.ownLogsBackForCurrentUser;
  } catch (_) {
    return false; // no sync service
  }
}

/// [ownLogsAreBack], and what the user did inside their workouts (swaps, sets
/// left out, when they began) is on this phone too. That comes back by a read of
/// its own, beside the restore and once per phone, so on a new phone a card that
/// counts from it would speak of a part of it. False with that restore switched
/// off on a phone it never reached. For rules that read `workoutBox` right after
/// this, in their own `try`: a closed box answers true here, and they report it.
bool ownSessionsAreBack(Ref ref) {
  if (!ownLogsAreBack(ref)) return false;
  final Box<dynamic> box;
  try {
    box = HiveService.instance.workoutBox;
    if (sessionChangesRestored(box.get(kSessionChangesRestoredKey))) return true;
  } catch (_) {
    return true;
  }
  final sub = box
      .watch(key: kSessionChangesRestoredKey)
      .listen((_) => ref.invalidateSelf());
  ref.onDispose(sub.cancel);
  return false;
}

/// [ownLogsAreBack] for a widget.
final ownLogsBackProvider = Provider.autoDispose<bool>(ownLogsAreBack);
