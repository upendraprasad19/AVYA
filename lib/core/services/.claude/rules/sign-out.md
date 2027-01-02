---
paths:
  - "hive_service.dart"
  - "hive_user_session.dart"
  - "guarded_box.dart"
  - "hive_session_owner_provider.dart"
  - "auth_session_epoch.dart"
  - "auth_session_bootstrapper.dart"
  - "cross_tab_sign_out.dart"
  - "deleted_account_watch.dart"
  - "reload_url.dart"
  - "page_reload_stub.dart"
  - "page_reload_web.dart"
  - "launch_reload.dart"
  - "migrated_key.dart"
  - "supabase_service.dart"
  - "singleton_lifecycle_registry.dart"
  - "sync_service.dart"
  - "sync/sync_profile.dart"
  - "sync/sync_coach.dart"
---

# Sign-out, wipe and reload

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| Web sign-out stalls while a second tab is open (OI-526, `9d5d5e`) | On web `Hive.deleteBoxFromDisk` is IndexedDB `deleteDatabase`: it waits for EVERY other connection, has no `blocked` handling, and the pending delete also stalls `openBox` in new tabs. A timeout does not help (the delete stays queued). `deleteAllFilesForCurrentUser` therefore clears + closes each box on web and never deletes; a new web sign-out or account path must not call `deleteBoxFromDisk`. A web box is also a per-tab in-memory copy that never re-reads disk, so a tab that loses its sign-in elsewhere RELOADS (`cross_tab_sign_out.dart`), at the bare pathname (`reload_url.dart`): a reload keeps the route, go_router takes it over the splash, and only the splash and `ensureSupabaseReady` start Supabase. Since OI-545 (`a5d3c8`) the router sends a cold load on any other address through the splash first (`AppRouter.coldStartRedirectFor`, `SupabaseService.initStarted`), so a reload lands where a launch does. The Supabase auth stream is an unbounded `ReplaySubject`: a new listener gets EVERY earlier event and error (delivered asynchronously), so seed state from `currentSession` and attach before the first sign-in when counting events. The kill switch was removed by OI-541: the wipe and the reload are unconditional. Tests `hive_web_signout_wipe_behavioral_test.dart` (a VM cannot see the blocking itself). | live two-tab run 2026-11-30 |
| A late sign-out teardown wipes, signs out or unbinds a NEW sign-in (OI-526 gap 2, `a8d3f5`) | `AuthNotifier.signOut()` bounds its teardown with `Future.timeout`, which ABANDONS it: the teardown keeps running its four destructive steps after the 20 s ceiling, possibly after the user signed in again. `_teardown` captures `TeardownGate.capture()` FIRST (`auth_session_epoch.dart`: the sign-in counter `AuthSessionEpoch`, `HiveUserSession.sessionOpenGeneration`, the owner, the departing uid) and asks `_stepMayRun(gate, step)` before `clearAllData`, the wipe, `auth.signOut()` and `unbindSessionIdentity()`; a superseded step is skipped, the others decide for themselves. Three pure decisions (`isWipeSuperseded`, `isClearSuperseded`, `isAuthOrUnbindSuperseded`), all total and fail OPEN. `clearAllData({stillCurrent})` asks before EACH box; `deleteAllFilesForCurrentUser({stillCurrent})` asks INSIDE `_sessionLock` after its owner-null return. `stillCurrent` is TRUE = proceed (the inverse of the decision). A bare generation change is not a new sign-in (the departing user's own first open can be in flight). The counter is attached once in `SupabaseService._doInitialize`, in its own try/catch. A NEW destructive step in the teardown joins `_stepMayRun`; a NEW caller of the wipe that can run late passes `stillCurrent`. `_performSignOut` OWNS the gate (captured before any await, passed as `_teardown(gate)`) and `_stepMayRun` records every skip in `TeardownGate.skippedSteps`, which the sign-out outcome reads (OI-208 piece C2, `d9c4f1`). One switch (`disable_signout_teardown_hardening`) turns B and this gate off (OI-566). Tests `auth_session_epoch_test`, `session_wipe_superseded_behavioral_test`, `clear_all_data_superseded_test`, `signout_late_teardown_gate_behavioral_test`. | diagnose `a8d3f5`, debugging bug class 2.180 |
| A second phone keeps the data of a deleted account (OI-763, `c4a96e`) | A refused renewal (`signedOut`, `SignOutReason.sessionExpired`) says only that the session ended: a password changed elsewhere does it too, and then unsent data must stay. `DeletedAccountWatch` asks the sign-in service with the last token and clears only on `user_not_found`, or on `bad_jwt` (the token ran out, nobody can look) when this phone asked for the deletion itself (`configBox['account_deletion_asked_by']`, written once the session is known to be good, dropped by a renewal or by any answer that the account is there, `stillThere` of `runAccountDeletion` included; a 401 is none, a second try after a deletion that worked gets it too). While the delete screen waits for its answer (`ownDeletionStarted`) the watch stands back: that course asks and clears itself; `ownDeletionEnded` looks at a session refused meanwhile unless the phone is clear. With nobody signed in the boxes refuse `clearAllData`; the deletion of the files clears them, and `HiveUserSession.wipeFailuresOf(uid)` says what it could not wipe: only then does the notice say "cleared". The web page reloads after `DeletedAccountWatch.settled`, at most 40 s, four of them to read the notice. Off: `migrationBox['disable_deleted_account_watch']`. A second phone first opened after the last token ran out cannot know: it shows the sign-in screen and keeps the files (the phone that asked holds the note, so it does know) | `test/contracts/deleted_account_clears_the_other_phone_behavioral_test.dart` |
