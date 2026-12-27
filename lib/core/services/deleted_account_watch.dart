/// A phone that still holds the sign-in of an account that was deleted: on
/// another phone, or on this one by an app that was closed before it could
/// clear itself (OI-763, diagnose c4a96e).
///
/// The sign-in library drops a session whose renewal is refused and says
/// `signedOut`. That alone proves nothing: a password changed elsewhere ends a
/// session too, and then what is on the phone and not sent yet must stay. So
/// the phone is cleared only when the sign-in service says that the user does
/// not exist, or cannot look because the last token has run out and this phone
/// asked for the deletion itself.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/profile/services/account_deletion.dart';
import 'error_telemetry.dart';
import 'hive_service.dart';

/// Who asked on this phone for the deletion of their account, until an answer
/// says that the account is still there.
class DeletionAsked {
  const DeletionAsked._();

  static const String key = 'account_deletion_asked_by';

  static String? get uid {
    try {
      return HiveService.instance.configBox.get(key) as String?;
    } catch (_) {
      return null;
    }
  }

  static Future<void> remember(String uid) => _write((box) => box.put(key, uid));

  static Future<void> forget() => _write((box) => box.delete(key));

  /// A note that cannot be written never stops a deletion.
  static Future<void> _write(Future<void> Function(Box<dynamic>) op) async {
    try {
      await op(HiveService.instance.configBox);
    } catch (e, st) {
      debugPrint('[DeletionAsked] not written: $e');
      unawaited(
          ErrorTelemetry.recordNonFatal(e, st, reason: 'deletion_asked_write'));
    }
  }
}

class DeletedAccountWatch {
  const DeletedAccountWatch._();

  /// Clears the phone and shows the sign-in screen. Set by `app.dart`.
  static Future<void> Function(String uid)? onGone;

  /// While the delete screen of this phone waits for its answer: it asks who is
  /// there itself, and clears the phone itself.
  static bool _ownDeletionRunning = false;

  /// The look at a session that was refused meanwhile.
  static Future<void> Function()? _heldBack;

  static void ownDeletionStarted() => _ownDeletionRunning = true;

  static bool get ownDeletionRunning => _ownDeletionRunning;

  /// [accountGone]: the screen has cleared the phone. Otherwise a session that
  /// was refused meanwhile is looked at now: nothing else would come back to it.
  static void ownDeletionEnded({required bool accountGone}) {
    _ownDeletionRunning = false;
    final look = _heldBack;
    _heldBack = null;
    if (look != null && !accountGone) _start(look);
  }

  static void _start(Future<void> Function() look) {
    _settled = Future.wait([_settled, look()])
        .timeout(settledAtMost, onTimeout: () => const []);
  }

  /// Ends when every refused session has been looked at, and the phone cleared
  /// if it had to be, or after [settledAtMost]. The web build reloads its page
  /// only after it.
  static Future<void> get settled => _settled;
  static Future<void> _settled = Future.value();

  /// The question (10 s) and the sign-out with its recovery (23 s).
  static const Duration settledAtMost = Duration(seconds: 40);

  static const String disableKey = 'disable_deleted_account_watch';

  /// Read from `migrationBox`: a sign-out empties `configBox`.
  static bool get enabled {
    try {
      return HiveService.instance.migrationBox.get(disableKey) != true;
    } catch (_) {
      return true;
    }
  }

  /// [askWhoIAm] asks the sign-in service whose token this is.
  static StreamSubscription<AuthState> attach(
    Stream<AuthState> authStates, {
    required Session? initial,
    required bool Function() ownSignOutRunning,
    required Future<void> Function(String token) askWhoIAm,
  }) {
    var last = initial;
    return authStates.listen(
      (state) {
        final session = state.session;
        if (session != null) {
          last = session;
          // A renewed session: the account is there.
          if (state.event == AuthChangeEvent.tokenRefreshed &&
              DeletionAsked.uid == session.user.id) {
            unawaited(DeletionAsked.forget());
          }
          return;
        }
        final ended = last;
        if (state.event != AuthChangeEvent.signedOut || ended == null) return;
        last = null;
        if (state.signOutReason != SignOutReason.sessionExpired ||
            ownSignOutRunning() ||
            !enabled) {
          return;
        }
        Future<void> look() => _look(ended, askWhoIAm);
        if (_ownDeletionRunning) {
          _heldBack = look;
        } else {
          _start(look);
        }
      },
      // A renewal that found no network is not a sign-out.
      onError: (Object _) {},
    );
  }

  static Future<void> _look(
      Session ended, Future<void> Function(String token) askWhoIAm) async {
    try {
      final uid = ended.user.id;
      final askedHere = DeletionAsked.uid == uid;
      final answer = await askForAccount(() => askWhoIAm(ended.accessToken));
      if (answer == AccountAnswer.there && askedHere) {
        await DeletionAsked.forget();
      }
      final gone = answer == AccountAnswer.gone ||
          (answer == AccountAnswer.tokenRanOut && askedHere);
      if (gone && enabled) await onGone?.call(uid);
    } catch (e, st) {
      debugPrint('[DeletedAccountWatch] clearing failed: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'deleted_account_watch'));
    }
  }
}
