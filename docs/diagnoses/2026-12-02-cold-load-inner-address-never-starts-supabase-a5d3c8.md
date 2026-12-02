---
bug_id: a5d3c8
date: 2026-12-02
batch: oi545-web-start
status: fixed
blast_radius: account
symptom: >
  OI-545, measured 2026-11-30 on a local release build of the web app with a
  fabricated saved sign-in: loading /#/home landed on #/sign-in and the splash
  never appeared; the same sign-in loaded at / went on to #/restoring. A
  cross-tab sign-out message caused no reload on the /#/home tab, which showed
  the client had never started. Also read from the code: a cold /#/restoring
  fails the same way (RestoringScreen finds no user and goes to /, which has no
  route). The friend's iOS report (opening the app again and again lands on the
  sign-in page) is most likely this, NOT proven: the founder thinks he opens
  app.icanbefitter.com directly in Safari, which restores a tab or
  autocompletes to the last hash address; the auth log (24 h, aggregate) showed
  no refresh-token failure.
concept: >
  Only the splash and AuthNotifier.ensureSupabaseReady start the Supabase
  client. go_router takes a non-root address over initialLocation '/splash', so
  a web load or refresh on any inner address never visits the splash. Until the
  client starts, SupabaseService.isAuthenticated is false, and _authRedirect
  (which reads it) sends the user to /sign-in although a saved session exists.
sot_registry_entry: web_cold_start_via_splash
writers:
  - { file: lib/core/services/supabase_service.dart, method: "initialize: _initFuture is assigned synchronously, _initialized set after Supabase.initialize", line: 52 }
  - { file: lib/features/auth/screens/splash_screen.dart, method: "_runDeferredInit: the first statement starts the client", line: 181 }
  - { file: lib/features/auth/providers/auth_provider.dart, method: "ensureSupabaseReady (the sign-in and sign-up actions)", line: 164 }
readers:
  - { file: lib/core/router/app_router.dart, method: "_authRedirect: the isAuthenticated read that said signed out; now preceded by the cold-start call", line: 725 }
  - { file: lib/features/auth/screens/splash_screen.dart, method: "_navigateNext via SplashScreen.destinationFor", line: 355 }
  - { file: lib/features/auth/screens/restoring_screen.dart, method: "_kickoffRestore: currentUser null sends to /", line: 107 }
hive_key_prefix: "none (configBox['disable_cold_start_via_splash'] is a kill switch, not data)"
hive_key_formula: "constant"
sync_methods: none.
restore_methods: none.
cloud_table: none.
cloud_columns: none.
contract_test_path: test/router/cold_start_redirect_behavioral_test.dart
related_bugs: [42a98d, b8e3f1, 9d5d5e, 9f5c41, b7d4e2, b3f9a1, a1f9c4, 7ad0c7, dc52a4, d5c1b8, b7e4c1]
recurrence: >
  Recurrence of the class "a screen or redirect is reached before the client
  starts": 42a98d (the /confirm screen, fixed inside the screen with
  ensureSupabaseReady), b8e3f1 (a cold-boot deep link before the Hive session
  opens: shouldGateOnSessionOpen), b3f9a1 (/admin through /restoring), 9d5d5e
  (a reload keeps the route, so go_router takes it over the splash: noted there,
  not fixed, because the cross-tab reload then went to the bare pathname). Each
  fixed ONE route or ONE step; this is the general case, fixed in the router.
  A grep of docs/diagnoses on 2026-12-02 for splash, _authRedirect, cold load
  and inner address found no earlier record of a cold load on an inner address.
ist_handling: not_applicable. No date key is read or written.
cross_account_guard: >
  n/a. The redirect reads no per-user data. It runs before any session opens and
  only decides whether the client has been asked to start.
provider_invalidations: none.
telemetry_op_types: none new.
forbidden_patterns_checked: >
  isInitialized as the "started" test (a failed or hung start would strand the
  user on the splash: _navigateNext's go('/sign-in') is redirected back to
  /splash): initStarted is used and is sticky. Clearing the start's future on
  failure (it would re-arm the redirect on every navigation): pinned by a
  mutant. A second exempt-route list beside the early returns: there is none,
  /splash, /reset and /confirm are exempt by the ORDER of the early returns and
  a pin keeps the call below them. A @visibleForTesting member called across
  libraries: restoringRedirectFor lost its annotation because the splash calls
  it; the getters live in the library that uses them.
proposed_fix: >
  SupabaseService.initStarted (true once anyone asked: started, failed or
  starting; sticky). AppRouter.coldStartRedirectFor (pure): while nothing has
  started the client, any location goes to /splash, and /admin to
  /splash?next=%2Fadmin. _authRedirect calls it after the /dev and native /admin
  returns and the splash / reset / confirm returns, and before the /restoring
  return (the early returns were reordered, behaviour-neutral: their conditions
  are disjoint). SplashScreen takes next from the route and routes by the pure
  SplashScreen.destinationFor (recovery first; next never overrides it; only
  /admin is kept). Kill switch configBox['disable_cold_start_via_splash']
  (AppRouter.coldStartViaSplashEnabled, unreadable = enabled; debug build only,
  OI-95); removal OI-561. A cold /#/reset is left alone on purpose (OI-562).
  Costs accepted: a signed-out user who cold-loads /#/sign-in sees the 3 s
  splash first; a cold inner address other than /admin lands on /home after the
  restore, as a launch does; a cold /restoring?next=%2Fadmin reload drops next.
regression_test_planned: >
  test/router/cold_start_redirect_behavioral_test.dart (the real redirect and
  the real SplashScreen in a private GoRouter, Supabase start replaced by a
  seam; cold /home /train /restoring /sign-in /onboarding/goal each go through
  the splash and end on /sign-in after a failed start, no loop; a hung start ends
  on /sign-in after the 12 s ceiling; /reset and /confirm stay put; kill switch
  engaged gives today's behaviour; web /admin keeps its destination, native
  /admin chain is /admin, /home, /splash; the recovery chain reaches /reset),
  test/router/cold_start_redirect_test.dart (the pure function, the switch
  getters, two call-site source pins), test/auth/splash_destination_test.dart
  (destinationFor table, the /splash route hop, a presence pin on _navigateNext).
  RED BEFORE THE FIX: with only the seams in place (no behaviour change) the
  behavioural file had 9 failures of 12 (the 3 guards were green by design: the
  first failing assertion was that the splash was never mounted, or the seam was
  never asked to start, or the first location was /sign-in); the /splash route
  hop and the presence pin failed in splash_destination_test. MUTATIONS: 42 runs
  (38 red, 3 that did not compile and were redone, 1 survivor) of 36 distinct
  mutants over app_router.dart, supabase_service.dart and splash_screen.dart, one edit each (the match count checked), the original
  restored in a finally; the failing TEST NAME read for every one; all red.
  Examples (tests reddened): the cold-start call removed 9, isInitialized for
  initStarted 6, the call below the /restoring return 1, above /splash 4, above
  /reset 3, above /confirm 2, enabled dropped 1, matchedLocation passed empty 1
  (the web /admin case), a sign-in or onboarding early return before the call 1
  each, the switch getter inverted 11, its catch returning false 1, the pure
  function ignoring initStarted 12, initStarted non-sticky 5, initStarted =
  _initialized only 6, the /splash pageBuilder dropping next 1, destinationFor
  dropping next 1 and recovery after authentication 2, the call site dropping
  next 1. One survived the first time: hiveReady forced to true (a
  VM cannot un-mark Hive), so the call site is pinned by source and that mutant
  is now red. Three first attempts did not compile (a duplicated declaration) and
  were redone correctly. NOT shown on a device: a saved sign-in opened at
  /#/home and /#/restoring on iPhone Safari, Android Chrome and desktop (the
  founder's final device list).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "app_router.dart, supabase_service.dart, splash_screen.dart; flutter analyze --no-fatal-infos on the whole project before commit." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "Only a configBox read for the kill switch (try/catch, unreadable = enabled); no user-scoped box is read before the splash." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "Traced one cold load end to end in the behavioural test: redirect, splash, start seam, _navigateNext, redirect again with initStarted true, final location." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No server, schema, Edge Function or migration change." }
impact_analysis: >
  Web and any cold deep link: a load on an inner address now shows the splash
  (about 3 s) and then lands where a launch does (/restoring then /home), instead
  of the sign-in screen for a signed-in user. A signed-out user on a cold
  /#/sign-in sees the splash first (+3 s, up to 12 s on a hung start). The
  password-recovery implicit fragment, which is not a route, now goes through
  the splash and reaches /reset (before: /sign-in with the flag set). Native
  Android is unaffected in practice: it always starts at /splash. A cold /reset
  and /confirm are not redirected (a /confirm redirect would drop its
  token_hash); the cold /reset throws in the reset screen as before (OI-562). The
  switch is device-local, no field lever: a field rollback is a revert.
---

# A cold load on an inner address never started Supabase

## Not established

Whether this is the friend's iPhone report. It fits (Safari restoring or
autocompleting a hash address) and the auth log shows no refresh-token failure,
but nobody has seen it on his phone. The check is on the founder's final device
list.

## Plan and reviews

`docs/plans/oi545-web-start.md` (shared with OI-542, diagnose `e2f6b9`): five
plan-review rounds, the production design unchanged since round 2.
