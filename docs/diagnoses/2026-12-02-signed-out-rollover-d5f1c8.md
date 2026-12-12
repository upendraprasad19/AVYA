---
bug_id: d5f1c8
date: 2026-12-02
batch: oi540-signed-out-rollover
status: fixed
blast_radius: account
symptom: >
  OI-540, seen on web 1.0.0+51 (2026-11-30) after a one-tab sign-out and a tab
  refocus: the console shows `refillIfNewWeek failed (non-fatal)` and `streak
  reckon failed (non-fatal)` (`HiveUserSession not opened - cannot wrap
  user-scoped box`) from the day rollover running while signed out, and
  `[auth/releaseIdentity] Crashlytics clear failed` (a TypeError) from the
  Crashlytics identity clear, which is guarded by `!kDebugMode` only although
  Firebase and Crashlytics are initialised off the web only.
concept: >
  A fix applied at ONE trigger or ONE file of a class, while its siblings stay
  unguarded. Two instances in one OI: (a) the day rollover had no owner guard
  (dc52a4 fixed the splash call site, a2d9f4 the signOut() rebuild window; the
  resume handler, the midnight timer and the post-restore heal stayed open);
  (b) b2e9d3 guarded Crashlytics in main.dart only, five more uses outside it
  were behind `!kDebugMode` alone.
sot_registry_entry: >
  day_rollover_provider_invalidation (new rule and test path, ranges re-pointed);
  device_session_identity_binding (the Crashlytics guard text, stale cites
  :655/:675/:417 re-pointed, the site sweep named).
writers:
  - { file: lib/core/services/day_rollover_service.dart, method: "_doRolloverWithRef — no owner guard; reached by the resume handler, the midnight timer (both through _checkAndRollover) and runRolloverNow", line: 252 }
  - { file: lib/core/services/day_rollover_service.dart, method: "reckonAndNotifyAfterRestore — no owner guard; bumps restoreCompletedTick and starts the ensure and the rank catch-up", line: 160 }
  - { file: lib/features/auth/providers/auth_provider.dart, method: "releaseDeviceSessionIdentity — setUserIdentifier('') behind !kDebugMode alone", line: 68 }
  - { file: lib/features/auth/providers/auth_provider.dart, method: "_ensureLocalUser — the Crashlytics bind behind !kDebugMode alone, unawaited with no async error sink", line: 1520 }
  - { file: lib/core/services/error_telemetry.dart, method: "recordNonFatal — the Crashlytics leg behind !kDebugMode alone (every throw swallowed)", line: 279 }
  - { file: lib/app.dart, method: "ErrorWidget.builder — recordError behind !kDebugMode alone (swallowed)", line: 110 }
readers:
  - { file: lib/core/services/day_rollover_service.dart, method_or_widget: "didChangeAppLifecycleState (resume) and the foreground midnight timer, both through _checkAndRollover", line: 74 }
  - { file: lib/features/auth/screens/restoring_screen.dart, method_or_widget: "runRolloverNow after HiveUserSession.openForUser (cold launch, sign-in)", line: 326 }
  - { file: lib/features/auth/screens/restoring/heal_after_restore.dart, method_or_widget: "reckonAndNotifyAfterRestore after a succeeded restore (no owner check)", line: 84 }
  - { file: lib/core/services/usage_counter_service.dart, method_or_widget: "checkAndResetCounters — not in a try/catch; with the owner null MigratedKey falls to the SHARED configBox", line: 240 }
  - { file: lib/core/services/streak_progress_service.dart, method_or_widget: "refillIfNewWeek — first line reads the user box", line: 309 }
hive_key_prefix: "configBox last_known_date (shared box), usage counters and last_daily_reset (MigratedKey)"
hive_key_formula: "last_known_date — a constant key; the counters go through MigratedKey (owner-scoped box, or the shared configBox when the owner is null)"
sync_methods: none changed.
restore_methods: none changed.
cloud_table: none.
cloud_columns: none.
contract_test_path: test/contracts/day_rollover_no_session_behavioral_test.dart
related_bugs: [b2e9d3, e7b3c5, dc52a4, b7e3f1, a2d9f4, 8c53f1, c4e7a9]
recurrence: >
  Recurrence of two classes, both stated in the plan. (a) Crashlytics has no web
  binding: b2e9d3 (2026-06-13) fixed main() only, with a source-grep of main.dart;
  the five uses outside it were the same defect one file away (debugging bug
  class 2.37; the new entry is 2.179). e7b3c5 (OI-51) added the identity release
  and its own table lists the bind as `!kDebugMode` only while three lines of its
  comments claimed identical guards ("mirror the BIND sites exactly": true for
  OneSignal only). (b) The rollover without a session: dc52a4 (2026-05-22) gave
  the SAME failing reason (`day_rollover_streak_freeze_refill` with
  `HiveUserSession not opened`) and fixed the splash call site only; b7e3f1 added
  the durable-ref rule; a2d9f4 closed the signed-out rebuild window for the
  providers and noted the rollover invalidations reach the same builds. The
  pattern: a fix at ONE trigger site (splash, then signOut()) left the resume and
  the midnight-timer triggers unguarded. This fix guards the convergence point.
ist_handling:
  - { file: lib/core/services/day_rollover_service.dart, line: 90, fn: "_checkAndRollover compares last_known_date with istTodayStr(); unchanged" }
cross_account_guard: >
  Strengthened. With the owner null, the usage-counter reset wrote zeroed counters
  and today's last_daily_reset to the SHARED configBox through MigratedKey (the
  designed pre-auth fallback, also used at every signed-out cold boot,
  main.dart:86; UserConfigMigrator.userScopedKeys later copies those keys into the
  next account's userBox). Harmless values, not a leak (configBox is cleared at
  sign-out), but an ownerless write; the guard stops it.
provider_invalidations: >
  None added. A skipped rollover also skips its provider invalidation list: with
  no session there is nothing a signed-in screen could repaint; the next
  sign-in's cold-launch rollover (runRolloverNow after openForUser) invalidates it.
telemetry_op_types: >
  Removed noise only: no new reason. The skipped steps reported
  day_rollover_streak_freeze_refill, day_rollover_streak_reckon,
  day_rollover_rescue_refund, bg_heal_streak_reckon, rollover_rank_catch_up and
  rollover_ensure_pro_phase while signed out. New debugPrint on the bind's async
  rejection.
forbidden_patterns_checked: >
  No ensureOpenedForCurrentSession in the guard (it would OPEN the session
  signed-out). No kill switch (CLAUDE.md 4.6: the old path is "no guard", the new
  code is a pure early return; stated for review). No per-trigger guard (the
  convergence point is the first line of _doRolloverWithRef). No hand-written list
  of Crashlytics sites (the sweep is derived). No site spells its own predicate
  arguments (one zero-argument getter).
proposed_fix: >
  `_doRolloverWithRef` and `reckonAndNotifyAfterRestore` return, before any await,
  when `HiveUserSession.currentOwnerFullId == null`; a skip stores nothing, so the
  next sign-in's cold-launch rollover still runs. A new
  `lib/core/utils/crashlytics_guard.dart`: the pure `crashlyticsEnabled({isWeb,
  isDebug}) => !isWeb && !isDebug` and ONE zero-argument getter
  `crashlyticsAvailable` that every `FirebaseCrashlytics.instance` use outside
  main.dart sits behind (auth_provider.dart unbind and bind, error_telemetry.dart,
  app.dart). The bind gets a `.catchError`. The false "mirror the BIND sites
  exactly" comments are corrected.
regression_test_planned: >
  test/contracts/day_rollover_no_session_behavioral_test.dart (T0 resume wiring,
  T1 gated path with no owner, T2 runRolloverNow with no owner, T3 owner set, T4
  and T5 reckonAndNotifyAfterRestore, T6 a skip stores nothing),
  test/contracts/crashlytics_guard_test.dart (T7 truth table, T7c getter body, T8
  derived sweep, T10 the bind's error sink), and the repointed
  signout_unbinds_sdk_identity_test.dart. RED FIRST: the seam and the predicate
  were stubbed (a predicate that returns true, no guards), then the new tests ran
  against the unchanged behaviour: T1, T2, T4, T6 failed on assertions
  (non-fatals recorded, the tick bumped, the date stored), T7 (both) and T8 (each
  use) and T10 failed on assertions; T3, T5, T0, the site count and the importer
  set describe unchanged behaviour and pass against the old code by design. MUTATION
  PROOF, 17 mutants applied one at a time to one source file (match count 1, the
  original bytes restored), the three test files run, none a load error: owner
  guard dropped in _doRolloverWithRef 3 red, in reckonAndNotifyAfterRestore 1;
  guard inverted in _doRolloverWithRef 5, in reckonAndNotifyAfterRestore 2; the
  skip path stores last_known_date 3; the guard placed after the counter reset 2;
  the reckon guard skipping only the tick bump 1 (this is the mutant the no-filter
  telemetry assertion and the ensure/rank seams exist for); the guard only in
  _checkAndRollover 1 (T2); the predicate without `!isWeb` 1, without `!isDebug`
  2; the auth unbind site on `!kDebugMode` 2 (T8 and the repointed unbind pin), the
  bind site 1, the error_telemetry site 1, the app.dart site 1; the bind's
  catchError removed 1; the getter hard-coding `isWeb: false` 0 on the first run
  (kIsWeb is false in a VM, so no behaviour can tell) and 1 once T7c pinned the
  getter body (a presence pin, said plainly). B-pass fold: the T8 per-use check now needs the
  token as the CONDITION of an `if` (a nearby `final a = crashlyticsAvailable;`
  is not a guard): the mutant "token near the use but not its guard" 1 red, and
  it would have been green under the first `contains` check.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "day_rollover_service.dart, auth_provider.dart, error_telemetry.dart, app.dart, the new crashlytics_guard.dart; flutter analyze --no-fatal-infos on the whole project, counted with the warning/error pattern." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "T1/T2/T4: with no owner nothing is written to configBox (the snapshot of every key and value is equal before and after) and last_known_date stays stale; T3/T6: with a session the date is stored and the rank catch-up runs." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "No database, Edge Function or policy change." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "No request shape changed. Traced the callers of the two guarded methods: runRolloverNow (restoring_screen.dart:326 and :537, both after HiveUserSession.openForUser; the dev panel is post-sign-in) and reckonAndNotifyAfterRestore (heal_after_restore.dart:84, after openForUser); no legitimate caller runs with a null owner, so no rollover is silently skipped. A skipped resume re-checks cheaply (one configBox.get) and a skipped midnight tick re-arms once a day." }
impact_analysis: >
  Web and phone: a sign-out no longer leaves the rollover console lines and the
  Crashlytics clear no longer throws on web. Phone and VM behaviour is identical
  (`kIsWeb` is false). Stated imperfections: (1) a rollover already past the guard
  when a sign-out starts runs two local awaits (the counter reset, the date put,
  the deload evaluation) into the wipe: since OI-526 piece B (#393) the boxes serve
  empty and MigratedKey.write returns while the wipe flag is up, so at worst one
  non-fatal line after it; an owner-at-entry re-check after each await was weighed
  and not taken (a second guard whose mirror, an account swap inside the window,
  needs its own test for a window no user can reach). (2) An in-flight date put
  can store last_known_date after clearAllData wiped it: harmless, runRolloverNow
  never reads it, and the gated path never rolls over for a signed-out user
  because the guard is first. (3) The exact type and sync/async nature of the web
  Crashlytics throw stay unestablished; the predicate removes the call, so it no
  longer matters. (4) Which trigger produced the founder's two lines is not
  established (no log of it); the code path is. (5) The 2026-12-01 re-sent
  `HiveUserSession not opened` rows (8c53f1) could be this rollover: NOT
  established. (6) `DayRolloverObserver.init` stores today's date on every start with
  no owner check (B-pass seat 1, P2): a signed-in cold launch whose
  `runRolloverNow` is skipped because a sign-out or swap lands between
  `openForUser` and the call keeps `last_known_date == today`, so the gated path
  does not retry that day. Reached only in that narrow window; the new session's
  own sign-in runs `runRolloverNow` and Layer B rebuilds the providers when the
  owner changes; the old code ran a broken rollover in the same state. Accepted,
  no second guard.
---

# The day rollover ran without a session, and Crashlytics was touched where it does not exist

## Writer / reader map

See the front matter. The rollover has one convergence point,
`_doRolloverWithRef` (`day_rollover_service.dart:252`), reached by the resume
handler (`:74`) and the foreground midnight timer (both through
`_checkAndRollover`, `:90`) and by `runRolloverNow` (`:130`). A sign-out wipes
`last_known_date` (`UserRepository.clearAllData`), so the next resume or tick sees
a changed date and rolls over with the owner null. The steps that then fail:
`checkAndResetCounters` (not in a try/catch; it writes an ownerless value to the
shared `configBox`), `refillIfNewWeek`, `settleRescueRefunds` and
`reckonStreakDecayAndPersist` (each caught and reported). The post-restore heal
`reckonAndNotifyAfterRestore` (`:160`) has no owner check either.

The Crashlytics sites: Firebase and Crashlytics are initialised only under
`!kIsWeb` (`main.dart:40-56`), so on web `FirebaseCrashlytics.instance` throws.
`auth_provider.dart:54-73` guards OneSignal and RevenueCat with `!kIsWeb` and
Crashlytics with `!kDebugMode` alone (its try/catch printed `Crashlytics clear
failed`); `error_telemetry.dart` and `app.dart` have the same missing guard but
swallow every throw.

## Why a hand-listed pin was not enough

b2e9d3's test pins `main.dart`. The five sites outside it were found by a grep
for the symbol, and a list written from that grep would be wrong the day a sixth
is added. The sweep is derived from the tree (every `FirebaseCrashlytics.instance`
use outside `main.dart` needs `crashlyticsAvailable` within 600 comment-stripped
characters; the widest real distance, `error_telemetry.dart`'s guard to its second
use, is about 430; the count of sites is five; and only the four known files may
import `package:firebase_crashlytics`, so an alias cannot hide a use).

## Not established

Which trigger (resume, midnight timer, or the post-restore heal) produced the
founder's two console lines: there is no log of it. Whether the web Crashlytics
throw is synchronous or asynchronous: the predicate removes the call, and the
bind's `unawaited(...)` now has a `.catchError` regardless. Whether the two
`HiveUserSession not opened` rows of 2026-12-01 (8c53f1) were this rollover.

## Left open

OI-540 stays OPEN until the programme's bunched device check (a web sign-out
leaves neither console line). Plan and two review rounds:
`docs/plans/oi540-signed-out-rollover.md`.
