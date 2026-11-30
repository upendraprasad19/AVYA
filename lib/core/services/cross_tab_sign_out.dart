/// Web: a tab that loses its sign-in to another tab (or to its own expired
/// session) reloads itself (OI-526).
///
/// A Hive web box keeps a full in-memory copy and never re-reads the database.
/// Now that web sign-out empties the databases instead of deleting them, the
/// first tab can sign out and back in while a second tab is open. gotrue then
/// broadcasts SIGNED_IN to that second tab, whose Hive owner is still the same
/// user, so `openForUser` does nothing and the tab would serve, write back and
/// sync rows from before the sign-out. A reload drops every in-memory box,
/// singleton and pending future at once.
library;

import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'error_telemetry.dart';
import 'page_reload_stub.dart'
    if (dart.library.js_interop) 'page_reload_web.dart';

/// Reloads the browser page; does nothing outside the web build. (An import is
/// not re-exported, so the wiring passes this.)
void reloadCurrentPage() => reloadPage();

/// Time left for the Supabase client's own `signedOut` listener to remove the
/// saved session before the page is reloaded.
const Duration kSignOutReloadDelay = Duration(milliseconds: 500);

/// True when this page must reload. All of these:
///  1. it is the web build;
///  2. the kill switch is off;
///  3. this page has held a session ([heldSession]); a page that never had one
///     has nothing stale to drop;
///  4. the event is a sign-out;
///  5. this tab did not ask for it: it came from another tab, or this tab's
///     own session could not be refreshed. Every `signOut()` called in this
///     tab is `userInitiated` and not broadcast, so those never reload;
///  6. this tab is not inside its own sign-out: a reload would cut its wipe.
bool shouldReloadForSignOut({
  required bool isWeb,
  required bool disabled,
  required bool heldSession,
  required AuthState state,
  required bool ownSignOutRunning,
}) {
  if (!isWeb || disabled || !heldSession) return false;
  if (state.event != AuthChangeEvent.signedOut) return false;
  final notOurRequest = state.fromBroadcast ||
      state.signOutReason == SignOutReason.sessionExpired;
  return notOurRequest && !ownSignOutRunning;
}

/// Calls [reload] once, [delay] after the first auth event that
/// [shouldReloadForSignOut] accepts. [disabled] and [ownSignOutRunning] are
/// read when the event arrives.
///
/// [initiallyHeld] must be true when a session already exists at the moment of
/// this call: the Supabase auth stream replays only its LATEST event or error
/// to a new listener, so the events alone cannot show that.
StreamSubscription<AuthState> attachCrossTabSignOutReload(
  Stream<AuthState> authStates, {
  required bool initiallyHeld,
  required bool isWeb,
  required bool Function() disabled,
  required bool Function() ownSignOutRunning,
  required void Function() reload,
  Duration delay = kSignOutReloadDelay,
}) {
  var heldSession = initiallyHeld;
  var scheduled = false;
  return authStates.listen(
    (state) {
      // Only ever turned on: a later event with no session must not forget it.
      if (state.session != null) heldSession = true;
      if (scheduled) return;
      if (!shouldReloadForSignOut(
        isWeb: isWeb,
        disabled: disabled(),
        heldSession: heldSession,
        state: state,
        ownSignOutRunning: ownSignOutRunning(),
      )) {
        return;
      }
      scheduled = true;
      Timer(delay, () {
        try {
          reload();
        } catch (e, st) {
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'cross_tab_sign_out_reload'));
        }
      });
    },
    // The stream also carries errors (a failed token refresh). They are not a
    // sign-out, and must neither end this listener nor escape the zone.
    onError: (Object _) {},
  );
}
