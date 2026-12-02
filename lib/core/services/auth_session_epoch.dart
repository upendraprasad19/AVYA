/// The late sign-out teardown gate (OI-526 gap 2, data-safety half, diagnose
/// `docs/diagnoses/2026-12-02-signout-late-teardown-gate-*.md`).
///
/// `AuthNotifier.signOut()` bounds its teardown with `Future.timeout`, which
/// ABANDONS the future and does not cancel it: a teardown that outlives its
/// 20 s ceiling keeps running its destructive steps (clear the boxes, wipe the
/// session, end the Supabase session, unbind the device identity), and by then
/// the user may have signed in again. This file holds what those steps need to
/// tell "the session I was asked to tear down" from "a session that started
/// after me":
///
///  * [AuthSessionEpoch]: a counter of NEW sign-ins, bumped from the Supabase
///    auth stream (`signedIn`, and `passwordRecovery`).
///  * three pure decisions over values captured at the teardown start and
///    values read live at the step: [isWipeSuperseded], [isClearSuperseded],
///    [isAuthOrUnbindSuperseded]. All are total and fail OPEN: a read that
///    throws means "not superseded", because the teardown must still run.
///
/// `HiveUserSession.sessionOpenGeneration` is the second counter (a NEW Hive
/// session was opened). A bare generation change is not a new sign-in: the
/// departing user's own first `openForUser` can still be in flight when the
/// sign-out begins, and it must not make the departing user's wipe skip.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'hive_user_session.dart';
import 'supabase_service.dart';

/// Counts new sign-ins seen on the Supabase auth stream.
class AuthSessionEpoch {
  AuthSessionEpoch._();

  static int _epoch = 0;

  /// Moves on every `signedIn` and `passwordRecovery` event since the attach.
  static int get current => _epoch;

  /// Test-only: resolves the signed-in uid instead of `SupabaseService`
  /// (`currentUser` is null in a VM even with a client override). Production
  /// leaves it null.
  @visibleForTesting
  static String? Function()? debugAuthUidResolver;

  /// The signed-in uid, or null. ONE helper for the start capture and every
  /// live read, so a test that drives it drives both.
  static String? authUid() =>
      debugAuthUidResolver?.call() ?? SupabaseService.instance.currentUser?.id;

  @visibleForTesting
  static void debugBump() => _epoch++;

  @visibleForTesting
  static void debugResetForTests() {
    _epoch = 0;
    debugAuthUidResolver = null;
  }
}

/// Counts `signedIn` and `passwordRecovery` events of [authStates] into
/// [AuthSessionEpoch]. Called once from `SupabaseService._doInitialize`.
///
/// `initialSession`, `tokenRefreshed`, `signedOut` and `userUpdated` are not
/// new sign-ins. A recovery session has no Hive session, so counting it costs
/// nothing and stops a late teardown from ending it. An error on the stream
/// must neither end the subscription nor escape the zone ([onError] receives
/// it).
StreamSubscription<AuthState> attachAuthSessionEpoch(
  Stream<AuthState> authStates, {
  void Function(Object error)? onError,
}) {
  return authStates.listen(
    (state) {
      if (state.event == AuthChangeEvent.signedIn ||
          state.event == AuthChangeEvent.passwordRecovery) {
        AuthSessionEpoch._epoch++;
      }
    },
    onError: (Object e) {
      try {
        onError?.call(e);
      } catch (_) {}
    },
  );
}

/// True = the wipe of the departing user's Hive session must NOT run: a
/// different user's session is open, the departing user signed in again, or a
/// new session was opened after a new sign-in.
bool isWipeSuperseded({
  required int epoch0,
  required int gen0,
  required String? ownerAtStart,
  required String? departingUid,
  required int epochNow,
  required int genNow,
  required String? ownerNow,
  required String? authUidNow,
}) {
  final otherOpen = _otherUserOpen(
      ownerAtStart: ownerAtStart, departingUid: departingUid, ownerNow: ownerNow);
  final epochMoved = epochNow != epoch0;
  // The departing user, under either identity the teardown started with,
  // signed in AGAIN: the open takes the same-owner early return, so no
  // generation moves.
  final sameUserBack = epochMoved &&
      authUidNow != null &&
      (authUidNow == departingUid || authUidNow == ownerAtStart);
  // A new session was opened since a new sign-in.
  final openedAfterSignIn = epochMoved && genNow != gen0;
  return otherOpen || sameUserBack || openedAfterSignIn;
}

/// True = `clearAllData` must NOT run: everything [isWipeSuperseded] says, and
/// a different user is authenticated now (with the owner null while that
/// user's `openForUser` runs, `wrapUserScopedBox` falls back to a REAL box
/// over the new user's already-open boxes, which a late clear would empty).
bool isClearSuperseded({
  required int epoch0,
  required int gen0,
  required String? ownerAtStart,
  required String? departingUid,
  required int epochNow,
  required int genNow,
  required String? ownerNow,
  required String? authUidNow,
}) {
  final differentUserAuthenticated =
      authUidNow != null && authUidNow != departingUid;
  return isWipeSuperseded(
        epoch0: epoch0,
        gen0: gen0,
        ownerAtStart: ownerAtStart,
        departingUid: departingUid,
        epochNow: epochNow,
        genNow: genNow,
        ownerNow: ownerNow,
        authUidNow: authUidNow,
      ) ||
      differentUserAuthenticated;
}

/// True = `auth.signOut()` and `unbindSessionIdentity()` must NOT run: a new
/// sign-in happened, or another user's session is open.
bool isAuthOrUnbindSuperseded({
  required int epoch0,
  required String? ownerAtStart,
  required String? departingUid,
  required int epochNow,
  required String? ownerNow,
}) {
  return epochNow != epoch0 ||
      _otherUserOpen(
          ownerAtStart: ownerAtStart,
          departingUid: departingUid,
          ownerNow: ownerNow);
}

/// An owner that is neither of the two identities the teardown started with.
bool _otherUserOpen({
  required String? ownerAtStart,
  required String? departingUid,
  required String? ownerNow,
}) =>
    ownerNow != null && ownerNow != ownerAtStart && ownerNow != departingUid;

/// What a teardown captured at its start, and the three questions it asks
/// before a destructive step. The live values are read at the moment of the
/// question; every question is total and fails open.
class TeardownGate {
  TeardownGate._({
    required this.epoch0,
    required this.gen0,
    required this.ownerAtStart,
    required this.departingUid,
  });

  /// Captures the start state. Total: a throwing read leaves the value null /
  /// zero, which only makes the gate more permissive.
  factory TeardownGate.capture() {
    int epoch0 = 0;
    int gen0 = 0;
    String? owner;
    String? uid;
    try {
      epoch0 = AuthSessionEpoch.current;
      gen0 = HiveUserSession.sessionOpenGeneration;
      owner = HiveUserSession.currentOwnerFullId;
      uid = AuthSessionEpoch.authUid() ?? owner;
    } catch (_) {}
    return TeardownGate._(
        epoch0: epoch0, gen0: gen0, ownerAtStart: owner, departingUid: uid);
  }

  final int epoch0;
  final int gen0;
  final String? ownerAtStart;
  final String? departingUid;

  bool wipeSuperseded() => _failOpen(() => isWipeSuperseded(
        epoch0: epoch0,
        gen0: gen0,
        ownerAtStart: ownerAtStart,
        departingUid: departingUid,
        epochNow: AuthSessionEpoch.current,
        genNow: HiveUserSession.sessionOpenGeneration,
        ownerNow: HiveUserSession.currentOwnerFullId,
        authUidNow: AuthSessionEpoch.authUid(),
      ));

  bool clearSuperseded() => _failOpen(() => isClearSuperseded(
        epoch0: epoch0,
        gen0: gen0,
        ownerAtStart: ownerAtStart,
        departingUid: departingUid,
        epochNow: AuthSessionEpoch.current,
        genNow: HiveUserSession.sessionOpenGeneration,
        ownerNow: HiveUserSession.currentOwnerFullId,
        authUidNow: AuthSessionEpoch.authUid(),
      ));

  bool authOrUnbindSuperseded() => _failOpen(() => isAuthOrUnbindSuperseded(
        epoch0: epoch0,
        ownerAtStart: ownerAtStart,
        departingUid: departingUid,
        epochNow: AuthSessionEpoch.current,
        ownerNow: HiveUserSession.currentOwnerFullId,
      ));

  /// The callback handed to the wipe: `true` = proceed (inverted from the
  /// decision).
  bool Function() get wipeStillCurrent => () => !wipeSuperseded();

  /// The callback handed to `clearAllData`: `true` = proceed.
  bool Function() get clearStillCurrent => () => !clearSuperseded();

  static bool _failOpen(bool Function() decide) {
    try {
      return decide();
    } catch (_) {
      return false;
    }
  }
}
