// AS5b-2, moved here with AS6e-1b: one guard for everything that judges the
// user's own logs.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show restoreCompletedTickProvider;

/// The token and the open boxes are of one user, and the restore of this run has
/// settled, so nothing speaks of half a history. A restore that does not settle
/// (an offline start) means false for this run.
bool ownLogsAreBack(Ref ref) {
  final token = ref.watch(authUserIdTokenProvider);
  ref.watch(restoreCompletedTickProvider);
  if (token == '<anon>' || HiveUserSession.currentOwnerFullId != token) {
    return false;
  }
  try {
    return SyncService.instance.restoreSettledForCurrentUser;
  } catch (_) {
    return false; // no sync service
  }
}

/// [ownLogsAreBack] for a widget.
final ownLogsBackProvider = Provider.autoDispose<bool>(ownLogsAreBack);
