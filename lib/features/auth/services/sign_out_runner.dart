import 'dart:async';

import '../models/sign_out_outcome.dart';

/// What the classifier decides before the (async) recovery runs.
enum SignOutVerdict { completed, superseded, notSignedOut, needsRecovery }

/// OI-208 piece C2: the pure, total decision behind `signOut()`'s outcome.
///
/// First match wins (plan section 2.3):
///  1. [hardeningOff]: the old path, `completed`, nothing new.
///  2. the departing user is still the authenticated user: `notSignedOut`.
///     Reachable survivors are a ceiling or throw BEFORE the teardown's
///     `auth.signOut()` (gotrue removes the session only inside it), and the
///     spurious same-user `signedIn` that makes the OI-526 gate skip every
///     step. A wedged or failed `auth.signOut()` is NOT one: the session is
///     already gone.
///  3. [skippedAny]: another user signed in, `superseded`.
///  4. no ceiling and no throw: `completed`.
///  5. web (nothing is bound to release): `superseded` when [supersededNow],
///     else `completed`.
///  6. otherwise the recovery: `superseded` when [supersededNow] (a new
///     sign-in began; releasing would unbind the NEW user), else
///     `needsRecovery`.
///
/// A caller with no session ([departingUid] null) can never reach rule 2.
SignOutVerdict classifySignOut({
  required bool hardeningOff,
  required bool ceilingHitOrThrew,
  required bool skippedAny,
  required String? departingUid,
  required String? authUidNow,
  required bool supersededNow,
  required bool deviceHoldsIdentity,
}) {
  if (hardeningOff) return SignOutVerdict.completed;
  if (departingUid != null && authUidNow == departingUid) {
    return SignOutVerdict.notSignedOut;
  }
  if (skippedAny) return SignOutVerdict.superseded;
  if (!ceilingHitOrThrew) return SignOutVerdict.completed;
  if (!deviceHoldsIdentity) {
    return supersededNow
        ? SignOutVerdict.superseded
        : SignOutVerdict.completed;
  }
  return supersededNow
      ? SignOutVerdict.superseded
      : SignOutVerdict.needsRecovery;
}

/// Runs a teardown under a ceiling and maps what happened to a
/// [SignOutOutcome]. `Future.timeout` is used (not a hand-rolled race) so a
/// LATER error of the abandoned teardown is still observed by the timeout's
/// listener and never reaches the zone handler.
///
/// Every input that touches live state is a callback so the function is
/// testable under fakeAsync with no Hive and no Supabase:
///  - [onCeiling] runs at the ceiling or on a throw, BEFORE the recovery (it
///    lowers the sign-out flag and clears the join slot, both guarded by the
///    caller's run token).
///  - [report] sends a LOW telemetry event; it never carries a uid.
///  - [onIncomplete] is today's logging of a ceiling or throw.
Future<SignOutOutcome> runSignOutBounded({
  required Future<void> Function() teardown,
  required Duration ceiling,
  required Duration recoveryCeiling,
  required bool hardeningOff,
  required Set<String> Function() skippedSteps,
  required String? departingUid,
  required String? Function() authUidNow,
  required bool Function() supersededNow,
  required bool deviceHoldsIdentity,
  required Future<void> Function() releaseIdentity,
  required void Function() onCeiling,
  required void Function(String event, String message) report,
  required void Function(Object error, StackTrace stack) onIncomplete,
}) async {
  var ceilingHitOrThrew = false;
  var reason = 'ceiling';
  try {
    await teardown().timeout(ceiling);
  } on TimeoutException catch (e, st) {
    ceilingHitOrThrew = true;
    onIncomplete(e, st);
  } catch (e, st) {
    ceilingHitOrThrew = true;
    reason = 'throw';
    onIncomplete(e, st);
  }
  if (ceilingHitOrThrew) onCeiling();
  if (hardeningOff) return SignOutOutcome.completed;
  if (ceilingHitOrThrew) report('auth_signout_ceiling_hit', 'reason=$reason');

  final skipped = _safe(() => skippedSteps().isNotEmpty, false);
  final verdict = classifySignOut(
    hardeningOff: false,
    ceilingHitOrThrew: ceilingHitOrThrew,
    skippedAny: skipped,
    departingUid: departingUid,
    authUidNow: _safe<String?>(authUidNow, null),
    supersededNow: _safe(supersededNow, false),
    deviceHoldsIdentity: deviceHoldsIdentity,
  );
  switch (verdict) {
    case SignOutVerdict.completed:
      return SignOutOutcome.completed;
    case SignOutVerdict.superseded:
      return SignOutOutcome.superseded;
    case SignOutVerdict.notSignedOut:
      report('auth_signout_not_signed_out',
          'reason=${skipped ? 'spurious_signed_in' : 'survivor'}');
      return SignOutOutcome.notSignedOut;
    case SignOutVerdict.needsRecovery:
      try {
        await releaseIdentity().timeout(recoveryCeiling);
        report('auth_signout_recovered', 'attempted');
        return SignOutOutcome.recovered;
      } on TimeoutException {
        report('auth_signout_unrecovered', 'reason=bound');
        return SignOutOutcome.unrecovered;
      } catch (_) {
        report('auth_signout_unrecovered', 'reason=throw');
        return SignOutOutcome.unrecovered;
      }
  }
}

/// A throwing live read counts as its fail-open default (the function stays
/// total).
T _safe<T>(T Function() read, T fallback) {
  try {
    return read();
  } catch (_) {
    return fallback;
  }
}
