// AS5b-2, moved here with AS6e-1b: one guard for everything that judges the
// user's own logs.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show restoreCompletedTickProvider, restoreGaveUpTickProvider;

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

/// [ownLogsAreBack] for a widget.
final ownLogsBackProvider = Provider.autoDispose<bool>(ownLogsAreBack);
