---
bug_id: 9d5d5e
date: 2026-11-30
batch: oi526-teardown-gap
status: fixed
blast_radius: platform
symptom: >
  Web 1.0.0+51, desktop Chrome, founder's test account, two tabs open,
  2026-11-30 17:53:05 IST: sign-out in tab 1 printed only
  "Delete userbox_735fedd3", then "HiveError: Box not found", telemetry
  auth_signout_teardown_incomplete (TimeoutException after 0:00:20), and tab 1
  showed onboarding while still signed in. Closing tab 2 at 17:58:07 printed the
  other six delete lines within 90 ms and the auth server then logged the
  logout (12:28:07.998Z). Tab 1 stayed on onboarding. The same sign-out with one
  tab (17:42:56) ran all seven deletes in 44 ms.
concept: >
  On web a Hive delete is IndexedDB deleteDatabase. It waits until every other
  connection to that database closes. Hive 2.2.3's web backend handles neither
  "blocked" nor "versionchange", so the future does not complete while another
  tab holds the box, and the queued delete also stalls openBox of the same name
  in reloaded and new tabs. Everything after the first delete (clearing the
  session owner, auth.signOut) waited with it, and the 20 s sign-out ceiling
  then cleared the sign-out guard while the user was still signed in.
sot_registry_entry: >
  hive_deletion_and_session_helpers (writer note and line range updated).
writers:
  - { file: lib/core/services/hive_user_session.dart, method: "_deleteAllFilesForCurrentUserLocked — per box close() then Hive.deleteBoxFromDisk; nulls the owner only after the loop; runs under _sessionLock", line: 481 }
  - { file: lib/features/auth/providers/auth_provider.dart, method: "AuthNotifier._teardown — caller, after clearAllData and before auth.signOut", line: 1162 }
  - { file: lib/main.dart, method: "ownership-exception handler — the second caller", line: 176 }
readers:
  - { file: lib/core/services/guarded_box.dart, method: "wrapUserScopedBox — owner still set while the box is closed, so Hive.box(name) throws 'Box not found'", line: 341 }
  - { file: lib/core/services/hive_user_session.dart, method: "openForUser — queues on _sessionLock behind the stuck delete", line: 181 }
hive_key_prefix: "<root>_<8 hex of the user id>, the seven per-user boxes"
hive_key_formula: "HiveUserSession.namespacedBoxName(root, userId)"
sync_methods: none changed.
restore_methods: none changed.
cloud_table: none.
cloud_columns: none.
contract_test_path: test/contracts/hive_web_signout_wipe_behavioral_test.dart
related_bugs: [b7e4c1, a2d9f4, b8e3f1, a7f2e1, c7d4f6, e7b3c5]
recurrence: >
  Not a recurrence of this cause: a search of the diagnose index on 2026-11-30
  for deleteDatabase, deleteBoxFromDisk, second tab, two tabs and cross-tab
  found no earlier record of a blocked database delete. The visible symptom
  (onboarding after sign-out) is b7e4c1: its guard holds only until the 20 s
  ceiling, and a teardown that never finishes outlives it. a2d9f4 named the
  owner-cleared-last gap (OI-526), which is NOT what this record fixes.
ist_handling: not_applicable — no date key is read or written.
cross_account_guard: >
  Unchanged in shape: the owner is still nulled after the box loop, under
  _sessionLock, and the singleton registry is still notified. On web a user's
  empty databases now stay in the browser under that user's own name; no other
  user opens them. If both wipe attempts on a box throw, that box keeps its rows
  and is reported (hive_user_session_web_wipe_box).
provider_invalidations: none added.
telemetry_op_types: >
  New recordNonFatal reasons: hive_user_session_web_wipe_box,
  hive_user_session_web_wipe_switch_unreadable, cross_tab_sign_out_reload,
  cross_tab_sign_out_attach.
forbidden_patterns_checked: >
  No timeout around the delete (the pending delete would stay queued and the next
  open would wait behind it). No deleteBoxFromDisk on the web path, also after a
  failed wipe. closeAll is not used for the second tab: three ways stale state
  survives it were found in plan review 3.
proposed_fix: >
  On web, deleteAllFilesForCurrentUser opens (if needed), clears and closes each
  per-user box, with one retry on a new connection, and never deletes. Android
  and iOS are unchanged. Because the first tab can now sign out and back in while
  a second tab is open, and that tab's Hive boxes are in-memory copies that never
  re-read disk, a web tab that held a session and loses it to another tab's
  sign-out or to its own expired session reloads itself once, 500 ms later
  (lib/core/services/cross_tab_sign_out.dart, wired after Supabase.initialize
  with initiallyHeld from currentSession, because the auth stream replays only
  its latest event or error). Kill switch
  migrationBox['disable_web_wipe_without_delete'] restores both old behaviours
  (OI-541 removes it).
regression_test_planned: >
  test/contracts/hive_web_signout_wipe_behavioral_test.dart (new, 24 tests, real
  Hive in the VM, fake time for the reload). MUTATIONS: 26, each applied to one source file (the match count was checked
  to be exactly 1), the file run, then the original bytes restored. All 26
  reddened at least one test and none was a compile error. Wipe path: no
  clear 5 red, a delete added on the web path 5, one attempt 2, no per-box
  catch 2, switch inverted 7, closed box not opened 3, switch read from
  configBox 2, unreadable switch counted as on 1. Reload rule: web clause
  dropped 1, switch clause 2, held-session clause 2, event clause 1,
  from-another-tab arm 7, own-expiry arm 1, the two arms joined by "and" 8,
  any request accepted 1, own-sign-out clause 2. Listener: initiallyHeld
  ignored 4, held flag reset by a later event 6, second reload allowed 1, no
  delay 1, no onError 1, a throwing reload not caught 1. Wiring (source pins
  only): seed forced false 1, not attached 1, own sign-out flag ignored 1.
  AFTER FIRST PUSH: the pre-push contract sweep failed
  no_silent_debugprint_in_services_test.dart (H-42): two new catch blocks only
  called debugPrint. Both now report. Four mutations were then run against the
  new code, each reddening at least one test: per-box catch removed 2,
  unreadable switch counted as on 1, unreadable switch not reported 1, failed
  wipe not reported 1.
  A VM cannot show IndexedDB blocking, a second tab's in-memory boxes, the
  BroadcastChannel or a real reload. Evidence for those, all 2026-11-30:
  (1) the live two-tab run in the symptom above (the old build);
  (2) a Hive 2.2.3 harness in headless Chromium (a second tab holding the boxes
  blocked the first delete until it closed; openBox in a reloaded or third tab
  did not return while the delete was pending; clear() + close() with the second
  tab open completed and the reloaded tab reopened 7 of 7 boxes with 0 rows);
  (3) a throwaway test under flutter test --platform chrome (headless Chromium,
  real IndexedDB, the real HiveUserSession), not committed because CI does not
  run browser tests: with a second open connection on all 7 databases the new
  web path finished in 11 ms and all 7 reopened with 0 rows; with the kill
  switch on and one connection held, the old path printed only
  "Delete userbox_00000000", had not finished after 5 s with the owner still
  set, and finished once the connection was closed;
  (4) the release web build of this branch run in headless Chromium with every
  host unresolvable except the local server and Google's static files, a
  fabricated saved sign-in, and a second page posting the library's SIGNED_OUT
  message: the app page reloaded once, 0.6 s later, and not again in 25 s; the
  same message to a page with no saved sign-in caused no reload.
  (5) CODE REVIEW, same day: the first version reloaded the tab at its own
  address. On the built app a tab at #/restoring then landed on #/sign-in with
  no splash, so Supabase was never started (a reload keeps the address and
  go_router takes it over the splash). Fixed by reloading the bare pathname
  (reload_url.dart; at that point any #/confirm address was kept). Re-run:
  signed out, the splash ran and ended on sign-in; with a sign-in saved again
  150 ms after the message, the reloaded tab read it and went to #/restoring; a
  tab on the confirmation link kept its address. Tests added: the listener with
  isWeb false, and T13 for the address rule (24 tests in the file now). Four
  mutations on it, each reddening one test: the listener ignoring isWeb, the
  address never changed, the confirm exception dropped, the web file skipping
  the address change.
  (6) SECOND REVIEW, same day, of that address fix only (no P0/P1). Fixed: a
  failed replaceState would have cancelled the reload (now try/finally); the
  test pinned only part of the web file, which CI never compiles (now all of
  it); #/confirm with no token kept its address although its screen then starts
  no client (the address is now kept only when ConfirmLinkDetector finds a
  token on that route). Nine mutations on the final code, each reddening one of
  the 24 tests, none by compile error. Rebuilt app, screens recorded after the
  other tab's message: inner screen -> #/splash -> #/sign-in; sign-in saved
  again 150 ms later -> #/splash -> #/restoring; confirmation link with a token
  kept its address; a running tab moved to #/confirm with no token -> #/splash
  -> #/sign-in. The review also suspected that a plain refresh on an inner
  screen has the same fault without this change: reproduced, filed as OI-545.
  NOT yet shown: a real sign-out between two really signed-in tabs on the
  deployed fix, and iOS Safari.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "hive_user_session.dart, supabase_service.dart, cross_tab_sign_out.dart, page_reload_stub.dart, page_reload_web.dart; flutter analyze lib/ had 0 warnings and 0 errors." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "After the web path T1 and T3b assert all seven box files still exist with their row counts, T2 and T3a the one box each is about; T4 and T5 assert the files are deleted off web and with the switch on." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "No database, Edge Function or policy change." }
  - { tier: 11, name: external_services, status: verified, evidence: "Auth server log 2026-11-30 12:28:07.998Z: the logout request arrived only after tab 2 was closed." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "No request shape changed; auth.signOut is now reached without waiting for other tabs." }
impact_analysis: >
  Sign-out and the ownership-exception handler on web (account deletion calls
  neither: it runs clearAllData and a global signOut, unchanged). Android
  and iOS take the old branch. What gets worse or stays imperfect is listed in
  section 5 of docs/plans/oi526-teardown-gap.md: empty databases stay; writes by
  a second tab before it reloads can survive; a box whose two wipes fail keeps
  its rows; a second tab loses unsaved input when it reloads; a session that
  expires in a single tab now reloads that tab.
---

# Web sign-out waited for every other tab

## Not established

That the founder's 28 November iPhone hang had this trigger. It shows the same
`Box not found` family but no timeout event, and `restore_workout_templates`,
whose own body reads only `workoutBox`, also failed, which the two-tab case does
not explain.

## Left open

OI-526 stays open: both teardown methods still null the owner only after the box
loop; a sign-out that reaches its 20 s ceiling for any other reason still drops
the guard while signed in (OI-208); `openForUser`'s same-owner no-op does not
check that the boxes are open. Plan and four review rounds:
`docs/plans/oi526-teardown-gap.md`.

## Update 2026-12-02 (OI-541)

The kill switch `migrationBox['disable_web_wipe_without_delete']` was removed after the live two-tab checks of 2026-12-01
passed: the web wipe and the cross-tab reload are unconditional, and the telemetry reason
`hive_user_session_web_wipe_switch_unreadable` is gone. Plan `docs/plans/oi541-web-switch-removal.md`.
