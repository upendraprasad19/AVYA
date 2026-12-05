# OI-526 piece 1: web sign-out must not delete the Hive databases (plan v5)

Branch `oi526-teardown-gap`, base `main` 13bf45fe. Tier: platform. Execution: inline (one unit).

v1 held five changes. Plan review round 1 did not converge (1 P0, 5 P1). Per CLAUDE.md 4.12.1 the unit is split; this plan is the smallest piece that removes the reproduced blocker. Section 8 lists what is NOT in it and where it is tracked.

## 1. Evidence

**Live app, web 1.0.0+51, desktop Chrome, 2026-11-30 (IST), founder's test account.**
- One tab, sign-out 17:42:56: seven `Delete <box> from disk` console lines in 44 ms.
- Two tabs, sign-out 17:53:05: only `Delete userbox_735fedd3`. Then `HiveError: Box not found`, telemetry `auth_signout_teardown_incomplete` (`TimeoutException after 0:00:20`), and tab 1 on `/onboarding` while still authenticated.
- 17:58:07 tab 2 closed: the other six delete lines within 90 ms, then `POST /auth/v1/logout` (auth log 12:28:07.998Z). Tab 1 stayed on `/onboarding`.

**Throwaway harness** (Hive 2.2.3, headless Chromium, a copy of the delete loop; not the app):
- A second tab holding the boxes blocks the first delete until it closes.
- While that delete is pending, `openBox(userBox)` in a reloaded or a third tab does not return (6 of 7 open).
- `clear()` + `close()` per box with the second tab open completes; the reloaded tab reopens 7/7 with 0 rows.
- NOT tested: the second tab writing after the clear; iOS Safari.

**Mechanism.** `Hive.deleteBoxFromDisk` -> IndexedDB `deleteDatabase`, which waits for every other connection to the database. Hive 2.2.3's web backend has no `blocked` or `versionchange` handling.

**Not established:** that the founder's 28 Nov iPhone hang had this trigger. It shows the same `Box not found` family but no timeout event, and `restore_workout_templates` (its own body reads `workoutBox` only) also failed, which the two-tab case does not explain.

## 2. Writers and readers (13bf45fe)
- Writer: `HiveUserSession._deleteAllFilesForCurrentUserLocked` (`hive_user_session.dart:448-473`), per root `close()` then `Hive.deleteBoxFromDisk`; clears owner + listenable only after the loop; runs under `_sessionLock`.
- Callers: `AuthNotifier._teardown` (`auth_provider.dart:1162`, after `clearAllData`, before `auth.signOut` :1167) and the ownership-exception handler (`main.dart:176`, after `clearAllData` :171).
- `closeAll` / `_closeAllLocked` never delete.
- Reader of a half-finished teardown: `wrapUserScopedBox` (`guarded_box.dart:229-343`), `Hive.box(name)` :341 with the owner still set -> `Box not found`.
- Waiter: every `openForUser` queues on `_sessionLock`; a new tab's `openBox` queues behind the pending delete inside the browser.
- Why the user then sees onboarding: the 20 s ceiling in `_performSignOut` clears `signOutInProgress` (b7e4c1 guard) while teardown is still stuck.

## 3. Bug history
b7e4c1 (onboarding after sign-out; its guard ends at the ceiling), a2d9f4 (named OI-526), b8e3f1 / a7f2e1 (owner-null serve-empty), c7d4f6 (`_sessionLock`), e7b3c5 / OI-208 (device identity on sign-out). No earlier diagnose covers a blocked IndexedDB delete: not a recurrence of that cause.

## 4. Design

### 4.1 Wipe instead of delete
In `_deleteAllFilesForCurrentUserLocked`, when the platform is web, per root, replace close + `deleteBoxFromDisk` with up to TWO attempts of:

```
box = Hive.isBoxOpen(name) ? Hive.box(name) : await Hive.openBox(name);
try { await box.clear(); } finally { await box.close(); }
```

- The second attempt runs only when the first threw. It reopens, so it gets a new IndexedDB connection (a dropped connection is the realistic failure). When both fail: report `hive_user_session_web_wipe_box` once, leave the box closed, continue the loop, clear the owner as today. THAT box's data then stays in the browser.
- Never `deleteBoxFromDisk` on this path, also after a failure (a delete is what blocks).
- A box that is not open is opened first, so it is emptied too.
- Web `clear()` completes on request success, not transaction commit; a later abort is not reported.
- Platform test: `debugIsWebForTests ?? kIsWeb`.
- Android and iOS: unchanged, files are deleted.
- Signature, lock, owner-clearing order and registry notification: unchanged.

### 4.2 A web tab that loses its user to someone else reloads the page
Why anything is needed (review 2, P1): a Hive web box keeps a full in-memory copy and never re-reads the database. Today the first tab cannot finish signing out, let alone back in, while a second tab is open. With 4.1 it can; gotrue then broadcasts SIGNED_IN to the second tab, whose Hive owner is still the same uid, so `openForUser` is a no-op (:158) and it serves, writes back and syncs whole rows from BEFORE the sign-out.

v3 closed the boxes with `closeAll()`. Review 3 found three ways stale state survives that (this tab's own teardown cancelled; a captured-uid `openForUser` after the close; this tab's own session expiry) plus stale shared boxes. A page reload drops every in-memory box, singleton and pending future at once, so v4 reloads instead. `closeAll` is not touched.

New `lib/core/services/cross_tab_sign_out.dart`:
- Pure `shouldReloadForSignOut(...)`, true only when ALL hold:
  1. web;
  2. kill switch not set;
  3. this page has HELD a session earlier: `initiallyHeld` (true when `auth.currentSession != null` at attach) OR any later event carried a non-null session;
  4. the event is `signedOut`;
  5. it is not this tab's own doing: `fromBroadcast == true` (another tab) OR `signOutReason == SignOutReason.sessionExpired` (this tab's refresh failed). Every explicit `signOut()` in this tab is `userInitiated` and not broadcast, so `_teardown`, account deletion, `/reset`, the forced cross-account sign-outs and `main.dart`'s handler never reload;
  6. `AuthNotifier.signOutInProgress` is false (a foreign event during this tab's own teardown must not abort its wipe).
- `attachCrossTabSignOutReload(Stream<AuthState>, {initiallyHeld, isWeb, disabled(), ownSignOutRunning(), reload(), delay})`: listens with an `onError` that ignores stream errors, starts (3) from `initiallyHeld` and only ever turns it ON (never reset by a null-session event), and on the first match schedules ONE `reload()` after 500 ms. `disabled()` and `ownSignOutRunning()` are read when the event arrives, not at attach. The delay lets supabase_flutter's own `signedOut` listener finish removing the persisted session. A throwing reload is caught and reported (`cross_tab_sign_out_reload`).
- No endless loop: after a reload caused by `signedOut`, the persisted session is gone (the other tab removed it, or supabase_flutter's own earlier `signedOut` listener did, synchronously in web localStorage), so the new page normally has `initiallyHeld` false and sees no session until a user signs in (a sign-in saved by another tab within the 500 ms is picked up, because of the fresh start below). One exception, once only: a fresh page whose saved session is expired and cannot be refreshed starts with a held session, gets `signedOut` / `sessionExpired` and reloads one time; the reloaded page finds nothing saved. A refresh that fails offline is retryable and signs nobody out.
- A tab that signed ITSELF out does not reload for that event. It still counts as having held a session, so a LATER sign-out broadcast from another tab (every `signOut` broadcasts, also with no session) reloads it. That costs one reload of a signed-out page; (3) is deliberately not reset.
- **The reload is a fresh start** (code review finding 1, reproduced on the built app: a tab reloaded at `#/restoring` was redirected to `#/sign-in` with the splash never run, so Supabase was never started and "Reset password" would fail every time). A reload keeps the address and go_router takes a non-root address over `initialLocation: /splash`. So before `location.reload()` the web file sets the address to the bare pathname with `history.replaceState`, from the pure `reloadUrlFor` (`reload_url.dart`). Exception: a confirmation link that still carries its token (route `#/confirm` and `ConfirmLinkDetector` finds one): its screen starts Supabase itself and the token must survive. The reload runs in a `finally`, so a failed address change cannot cancel it (second review). A plain refresh on an inner screen skips the splash too; that predates this change and is OI-545.
- `page_reload_stub.dart` (does nothing) + `page_reload_web.dart`, both exposing `void reloadPage()`, selected in `cross_tab_sign_out.dart` by exactly `import 'page_reload_stub.dart' if (dart.library.js_interop) 'page_reload_web.dart';` (pattern: `razorpay_web_checkout.dart`). The web file uses `dart:js_interop` only (`package:web` is not a direct dependency). Dart does not re-export an import, so `cross_tab_sign_out.dart` declares `void reloadCurrentPage() => reloadPage();` and `_doInitialize` passes that.
- Wired once in `SupabaseService._doInitialize`, AFTER `Supabase.initialize` returns, on `Supabase.instance.client.auth.onAuthStateChange`, with `initiallyHeld: Supabase.instance.client.auth.currentSession != null`. That stream replays only the LATEST event or error (`supabase_common` `ReplaySubject`), so the events alone cannot show that a session was held. A saved session is already set when `initialize` returns (`setInitialSession` is awaited inside it). The whole attach is in try/catch (report `cross_tab_sign_out_attach`): it must never fail Supabase init.

### 4.3 Kill switch
(CLAUDE.md 4.6, sync/auth) `migrationBox['disable_web_wipe_without_delete'] == true` restores the old loop AND disables 4.2 (read at event time). It cannot live in `configBox`: `clearAllData()` clears `configBox` during sign-out before this step reads it. Read inside try/catch; unreadable -> fix ON. Like every flag in this app it has no remote writer. An OI row tracks removing it with the old branch.

**Why not the alternatives.** A timeout around the delete does not help: the pending delete stays queued in the browser and the next open waits behind it (harness case 3). Closing other tabs' connections needs `versionchange` handling Hive does not expose.

**Is anything else in sign-out able to block on another tab?** `UserRepository.clearAllData` only calls `clear()`. `clear()` is an ordinary readwrite transaction; an idle second connection does not delay it (harness case 5). Other `deleteBoxFromDisk` sites: `openOne` corrupt-box recovery (:191) and `HiveService._safeOpenBox`, reached only when `openBox` throws; the legacy shared-box migration (:360, :373), where every tab closes its own connection before asking for the delete. A fourth is the media-cache repair (`HiveService.openMediaBlobBox`, `hive_service.dart:111`), reached only on an open error. None is on the sign-out path; none is changed.

## 5. What gets worse or stays imperfect (stated)
1. Empty IndexedDB databases named `<box>_<8hex>` stay in the browser after sign-out.
2. Writes by a second tab before it reloads (during the first tab's wipe, up to the broadcast, and in the 500 ms delay), and any write that lands while a `clear()` is in flight (`BoxBaseImpl.clear` awaits the backend before emptying memory), can survive on disk. Today the delete removes them.
3. If the broadcast does not arrive (the channel failed to start; gotrue swallows that), the second tab keeps its stale copy and the review 2 P1 case applies to it. Not observed.
4. A box whose two wipe attempts fail keeps ALL its data (today: `close` + `deleteDatabase` needs no working transaction).
5. Surviving rows (2, 4) are the same user's, in that user's own namespaced database; no other user opens them. On that user's next sign-in in this browser they are read as local data: restore is local-wins for several domains while profile and progress merge; local rows can be pushed to the cloud; a surviving `profile` / `onboarding_completed` counts as onboarded evidence (`restoring_screen.dart:271`), which can override a cloud-side account reset (the reset-test-user flow).
6. The second tab loses anything typed and not saved when it reloads. It has no session at that moment, so it could not save it.
7. A session that expires in a single tab now reloads that tab (it shows sign-in). Today the screen stays and its reads fail. Local data is not wiped by the reload.
8. EXISTS TODAY, not changed here: when one tab's session expires, an uncaught guarded read (`HiveOwnershipException`) reaches `main.dart:160-195`, which clears the SHARED `syncBox` / `configBox` and calls `deleteAllFilesForCurrentUser`, removing that user's boxes including rows not yet synced (on web with this piece: it wipes them). The same can happen in the 500 ms before a second tab reloads; when the other tab ran a wiping sign-out it has already cleared the same data; when the other session only expired, or signed out from `/reset` (no wipe), this tab's handler can be what removes unsynced rows. The reload can cut that handler part-way.
9. Clause 6 protects only a teardown inside `AuthNotifier.signOut` and only until its 20 s ceiling clears the flag. A foreign sign-out, or this tab's own `sessionExpired`, can reload the page during a wipe that runs after the ceiling, during account deletion, or during the `main.dart` handler; the wipe then stops part-way: that user's rows stay, and so can `syncBox` / `configBox` rows (`clearAllData` clears those last).
10. A tab still running the OLD code can queue a delete. A new tab that does not already hold that database then waits in `openBox` under `_sessionLock` with no timeout (also in the new open-then-wipe branch). Only during rollout.

11. Not reproduced: an old link-style password reset opened in a browser that still holds an expired saved sign-in could be reloaded before it finishes, and the fresh start drops the link's tokens (the user asks again). The app's own reset asks for the emailed code.

## 6. Tests: `test/contracts/hive_web_signout_wipe_behavioral_test.dart` (real Hive, VM)
A `@visibleForTesting` fault hook `debugBeforeWebWipeClear(root)` makes one clear fail.
- T1 web: seed all 7; after `deleteAllFilesForCurrentUser`: every box closed, owner and listenable null; FIRST assert every box file is still on disk (reopening would recreate it), THEN reopen each: 0 rows.
- T2 web: one box closed from outside before the call is still emptied.
- T3a web: the first attempt fails for one root, the second succeeds: that box is emptied, nothing reported. T3b both fail (the fault hook sits inside the try whose `finally` closes; report captured via `ErrorTelemetry.debugOnRecordNonFatalForTests`): reported with the reason, that box still closed and not deleted, the other six emptied, owner cleared.
- T4 not web: the 7 files are deleted (today's behaviour). Hive LOWERCASES names (`hive_impl.dart:75`): the file is `userbox_<hash>.hive`; every file assertion uses the lowercased name and asserts the file EXISTS before the call.
- T5 kill switch true + web: files deleted.
- T6 set the switch, run `clearAllData()`, then the delete path on web: the files are deleted.
- T9 an unreadable `migrationBox` leaves the fix ON.
- T10 `shouldReloadForSignOut` truth table: each of the six clauses alone flips the result; both arms of clause 5; a local (not broadcast) event with reason `sessionMissing` or with no reason is false.
- T11 `attachCrossTabSignOutReload` with a real `StreamController<AuthState>` and fake time: no reload before 500 ms; exactly one reload for two matching events; none when `initiallyHeld` is false and no event carried a session; `initiallyHeld` true with NO session-carrying event on the stream and a foreign `signedOut` reloads (the replay gap); session event, then another null-session event, then `signedOut` still reloads; `disabled()` / `ownSignOutRunning()` flipped between attach, event and the 500 ms mark (read at event time); a stream error raises no uncaught zone error and does not cancel the subscription (a later match still reloads); a throwing reload is reported once.
- T11 also: attached with `isWeb: false`, a foreign `signedOut` never reloads (review finding 4). T13: `reloadUrlFor` gives the bare pathname for every address except a confirmation link that still carries its token. T12 pins the whole web file, because CI never compiles it.
- T12 presence pins: `_doInitialize` attaches AFTER `Supabase.initialize`, inside try/catch, and passes `initiallyHeld` from `currentSession`, `isWeb: kIsWeb`, `AuthNotifier.signOutInProgress`, the switch with its polarity (`== true` disables) and `reloadCurrentPage`; the conditional import line is exact; the web file calls `location.reload`; one `_isWeb` getter serves the wipe.
- T3a also asserts the second attempt ran on a NEW box instance; T3b asserts exactly one report.
Reset both debug statics in `tearDown`. Each behaviour is mutation-proven (remove the clear; call delete in the web branch; drop the second attempt; drop the per-root catch; invert the switch; stop opening a closed box; drop each of the six reload clauses; ignore `initiallyHeld`; reset the held flag on a null-session event; schedule a second reload; drop the delay; drop `onError`). A VM cannot see IndexedDB blocking, per-tab memory, BroadcastChannel or a real reload: that evidence is the harness and the live run. Also attempt `flutter test --platform chrome` for the blocked-second-connection case; if this arm64 host cannot run it, say so in the diagnose-doc. A successful `flutter build web` is REQUIRED before merge (CI never compiles the web file); `page_reload_web.dart` is also compiled and run once in headless Chromium to see a real reload.

## 7. Docs in the same commit
Diagnose-doc; `docs/sot_registry.yaml` (`auth_hive_owner_agreement` / `hive_deletion_and_session_helpers`, whichever names the delete); `docs/naming_conventions.md` (the new key); `lib/core/services/CLAUDE.md` pitfall row; debugging bug class (web `deleteDatabase` blocks across tabs); OI-526 board entry corrected and re-scoped; the now-false comments (`perform_sign_out.dart` header says sign-out DELETES the files; the method doc on `deleteAllFilesForCurrentUser`); OI row to remove the kill switch.

## 8. NOT in this piece (OI-526 stays OPEN for them)
1. The original gap: both teardown methods clear the owner only after the close loop. With this piece the loop no longer waits on other tabs, so the gap is back to milliseconds (it is still a gap: a read inside it gets `Box not found` or `HiveOwnershipException`). v1's fix was wrong: production getters use `GuardedBox.rawBox`, which THROWS on the empty stub, so "serve empty" does not hold for them; clearing the owner early also lets the router's session gate (`app_router.dart:729`, before the sign-out guard :753) and `openForUser` callers reopen the session mid-sign-out.
2. A sign-out that hits the 20 s ceiling for any other reason still clears the guard while authenticated (OI-208 stays open). v1's hold + abandon design could stick the hold, and skipping steps could leave a half-open session.
3. `openForUser`'s same-owner no-op does not check the boxes are open.

## 9. Verification after merge (not part of this PR's gates)
First close or reload EVERY tab that runs the old build (5.10). Founder then repeats the two-tab test: `/sign-in` at once, no `Delete userbox_... from disk` line, tab 1 signs in again with tab 2 open, and confirm tab 2 reloaded by itself to sign-in when tab 1 signed out, then shows current data after signing in. Then iPhone Safari.

## 10. Review round 1 disposition
| Finding | Disposition |
|---|---|
| P0 wipe marker can erase new data (per-tab box memory) | Confirmed; marker removed, cost in 5.2-5.5 |
| P1 timeout / hold can stick; skipped steps leave half state | Out of this piece (8.2) |
| P1 silent no-op from `openForUser` unsafe | Out (hold removed) |
| P1 `rawBox` throws on the empty stub | Confirmed (`guarded_box.dart` rawBox); out (8.1) |
| P1 tests miss the wiring | v1 tests removed; section 6 covers this piece's branches |
| P2 cross-tab sign-out reaches `main.dart` handler | Recorded in 5.8 |
| P2 kill switch has no remote writer | Stated in section 4 |
| P2 split the unit | Done. `cancelInflightRestore` (also proposed) is NOT added: an in-flight restore writing during sign-out exists today, writes after a close throw, and the new exposure is 5.2 only |
| P3 line refs; legacy migrator delete sites | Fixed; section 4 last paragraph |

## 11. Review round 2 disposition
| Finding | Disposition |
|---|---|
| P1 surviving second tab becomes a stale live session | Fixed: 4.2 |
| P2-1 the `main.dart` chain was overstated | Rewritten: 5.8 |
| P2-2 a failed wipe keeps the box | Second attempt (4.1) + 5.4 |
| P2-3 test traps | Section 6 (lowercase paths, order, T6, T3, registry callback, unreadable switch; old T7 dropped) |
| P2-4 retention consequences incomplete | 5.5 |
| P2-5 old-code tabs during rollout | 5.10, section 9 |
| P3 comments, line refs | Section 7. Line refs: method ends :475; `guarded_box.dart` has 343 lines |

## 12. Review round 3 disposition (delta on 4.2; no P0 / P1)
| Finding | Disposition |
|---|---|
| P2-1 close cancels this tab's own wipe | `closeAll` approach dropped; reload clause 6 |
| P2-2 captured-uid reopen after the close | Reload drops pending futures |
| P2-3 own session expiry leaves stale boxes | Reload clause 5 second arm |
| P2-4 vacuous tests | T10-T12 rewritten around the new design; T3a/T3b tightened |
| P3-1 `closeAll` has no per-box catch | No longer called |
| P3-2 stale shared boxes | Reload |
| P3-3 wrong statements | 4.2 and 5 rewritten |

## 13. Review round 4 disposition (delta on the reload design)
| Finding | Disposition |
|---|---|
| P1 the auth stream replays only the latest event, so a held session can be missed | Confirmed in `replay_subject.dart`. 4.2: `initiallyHeld` from `currentSession`; T11 replay-gap case; T12 pins the seed |
| P2-1 "never reload" holds only for the tab's own event | Stated in 4.2 |
| P2-2 clause 6 does not cover every wipe | 5.9 |
| P2-3 CI never compiles the web file | Section 6: `flutter build web` required; exact import line; `dart:js_interop` |
| P2-4 untested toggles, sequences, wiring values | T10-T12 extended; two mutations added |
| P3 cross-references, loop wording, existing expiry data loss, attach must not fail init | Fixed: sections 9-11; 4.2 loop paragraph; 5.8; try/catch |

Round 4 confirmation of v5: **converged**, no P0 / P1 / P2. Its four P3 notes (reload wrapper not importable as written; 5.9 also own `sessionExpired` and shared boxes; 5.8 too broad; loop wording) are applied above.

## 14. Code review (B-pass) disposition
| Finding | Disposition |
|---|---|
| P2 the reloaded tab kept its route and never started Supabase | Reproduced on the built app, fixed (4.2 fresh start, T13); re-run: signed out it goes through the splash to sign-in, and a sign-in saved before the reload is read (`#/restoring`) |
| P2 records said account deletion uses the wipe | Confirmed in `delete_account_screen.dart`; corrected in the board, bug record, registry, naming guide and code comments. The second review found places this missed (the registry's delete-account reader note and the `_closeAllLocked` note, two comments in `subscription_service.dart`), corrected then |
| P3 stale line numbers, a fourth delete site, an overstated evidence sentence | Corrected |
| P3 nothing proved the listener forwards `isWeb` | T11 case added and mutation-checked |

## 15. Second code review (the reload-address change only; no P0 / P1)
| Finding | Disposition |
|---|---|
| P2 the account-deletion correction was incomplete | Confirmed with a caller search; the remaining registry notes and two comments corrected |
| P3 a failed `replaceState` would cancel the reload | `try` / `finally` |
| P3 the tests could not see the web bindings, which CI never compiles | T12 pins the whole web file; T13 gains the missed address shapes; nine mutations red |
| P3 the `reload_url.dart` comment claimed more than was shown | Rewritten (`#/restoring`, "would fail", the query sentence) |
| P3 `#/confirm` with no token kept its address although nothing there starts Supabase | Kept only when `ConfirmLinkDetector` finds a token on that route; shown on the rebuilt app |
| Suspected: a plain refresh on an inner screen skips the splash | Reproduced on the built app; predates this change; filed as OI-545 |

The fixes in this table were checked by tests, mutations and the rebuilt app, not by a further independent review.

