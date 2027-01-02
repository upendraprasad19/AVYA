---
bug_id: c4e7a9
date: 2026-12-02
batch: oi526-teardown-gaps
status: fixed
blast_radius: platform
symptom: >
  OI-526, seen live on web (iPhone Safari, 1.0.0+51, 2026-11-28): a sign-out then
  a Google sign-in produced about 30 `HiveError: Box not found` rows from restore
  writers and providers (`restore_workout_templates`, `restore_user_profile`,
  `restore_user_progress`, `migrated_key_read_user_box`,
  `profile_screen_build_failed`). (The two `HiveUserSession not opened` rows
  belong to the 2026-12-01 session, not to that run: OI-540.) The
  mechanism of THAT run is not established (see "Not established"). The code
  window it points at is real and reproduced here by test: the sign-out wipe
  closes or deletes the 7 user boxes in a loop and clears the Hive owner and
  `currentOwnerListenable` only AFTER it, so every reader keyed on the owner sees
  "session open, box gone" for the whole loop.
concept: >
  A teardown that closes a resource first and clears the "who owns it" state
  last. Readers keyed on the owner state (the 35 token-guarded providers, the
  fast path of `ensureOpenedForCurrentSession`, `MigratedKey`, the router's
  session gate) cannot tell the window from a live session. The a2d9f4 fix made
  providers return empty when the token is `'<anon>'`, but the token only flips
  when the owner listenable goes null, which happened after the loop.
sot_registry_entry: >
  hive_deletion_and_session_helpers (writer note and ranges updated);
  singleton_lifecycle_registry (three single-line cites re-pointed).
writers:
  - { file: lib/core/services/hive_user_session.dart, method: "_deleteAllFilesForCurrentUserLocked — clears the owner, hash and listenable only after the 7-box loop (now before it, with isSessionWipeRunning)", line: 613 }
  - { file: lib/core/services/hive_user_session.dart, method: "_closeAllLocked — account-swap close, no try/catch around close(), owner cleared after the loop (now per-box catch + finally)", line: 556 }
  - { file: lib/core/services/hive_user_session.dart, method: "_openForUserLocked — same-owner early return without a box check (now repairs closed boxes)", line: 241 }
readers:
  - { file: lib/core/services/guarded_box.dart, method: "wrapUserScopedBox — Hive.box(name) throws 'Box not found' with the owner set; the auto-open fallback wraps a closing box once the owner is null", line: 229 }
  - { file: lib/core/services/hive_user_session.dart, method: "ensureOpenedForCurrentSession — fast path returned the uid on owner == userId alone", line: 199 }
  - { file: lib/core/services/migrated_key.dart, method: "MigratedKey.write — with the owner null falls to the shared configBox", line: 80 }
  - { file: lib/core/router/app_router.dart, method: "_authRedirect — shouldGateOnSessionOpen ownerOpen and the postSessionRedirect sign-out argument", line: 818 }
  - { file: lib/features/auth/providers/auth_invalidation_provider.dart, method: "authUserIdTokenProvider — flips to '<anon>' only when hiveSessionOwnerProvider goes null", line: 48 }
hive_key_prefix: "<root>_<8 hex of the user id>, the seven per-user boxes"
hive_key_formula: "HiveUserSession.namespacedBoxName(root, userId)"
sync_methods: none changed.
restore_methods: none changed.
cloud_table: none.
cloud_columns: none.
contract_test_path: test/contracts/session_wipe_owner_first_behavioral_test.dart
related_bugs: [9d5d5e, a2d9f4, b7e4c1, b8e3f1, a7f2e1, c7d4f6, e7b3c5, 8c53f1]
recurrence: >
  Same window class as a2d9f4 (providers rebuilt while the session is closing):
  a2d9f4 closed it for the state AFTER teardown (the '<anon>' token guard, which
  fires once the owner is null) and its own test cleared the error list after the
  switch, so the in-loop part was never covered; 9d5d5e named it as "not in this
  piece" and made it long on web before piece 1 removed the blocking delete.
  Recurrence: a guard written for the AFTER state was trusted to cover the DURING
  state. Debugging bug class 2.178. Not a recurrence of b7e4c1 (the redirect
  guard) nor e7b3c5 (device identity).
ist_handling: not_applicable — no date key is read or written.
cross_account_guard: >
  Strengthened, not weakened. Before: a MigratedKey write that raced the wipe went
  to the user box about to be deleted (owner set). After the owner clear alone it
  would have fallen to the SHARED configBox, which clearAllData had just emptied,
  and carried one user's isPro / expiresAt / onboarding_completed / counters to
  the next user (the expiry-banner P0 class): MigratedKey.write therefore returns
  while the wipe runs (T3). The account-swap close is not reordered: auth uid B !=
  owner A already makes wrapUserScopedBox serve empty (Layer A).
provider_invalidations: >
  None added. The owner listenable now goes null at the START of the sign-out
  wipe instead of its end, so authUserIdTokenProvider flips to '<anon>' and the 35
  token-guarded providers return empty a loop earlier; the singleton registry also
  fires at that flip (service_providers.dart _wireResetHook) as well as at the end.
telemetry_op_types: >
  New recordNonFatal reasons: hive_user_session_close_box (a close that threw),
  hive_user_session_repair_open (a repair open that threw). New event:
  hive_session_reopen_repaired. No new report on the wipe path: the kill-switch
  read is silent (piece 1 T9' keeps its meaning).
forbidden_patterns_checked: >
  No deleteBoxFromDisk in the repair (it only reacts to an already-closed box; on
  web the delete is the blocking deleteDatabase of 9d5d5e). No reorder of
  _closeAllLocked. No per-row owner guard in the 20+ restore op loops (it would not
  change any persisted outcome). No second reader added without the flag term.
proposed_fix: >
  `_deleteAllFilesForCurrentUserLocked` clears the owner, hash and listenable
  before its first close and sets HiveUserSession.isSessionWipeRunning for the
  loop (a finally lowers it). wrapUserScopedBox returns an empty box while it runs
  (before the auto-open fallback; with no auth user it keeps the signed-out
  StateError); ensureOpenedForCurrentSession returns null; MigratedKey.write
  returns; the router's session gate asks AppRouter.ownerOpenForGate and
  postSessionRedirect gets the flag as its sign-out argument. A same-owner
  openForUser / ensureOpenedForCurrentSession reopens only the closed boxes
  (never deletes; a box that fails to open rests 60 s). _closeAllLocked gets a
  per-box try/catch and a finally so a throwing close() cannot leave the owner set.
  Kill switch migrationBox['disable_signout_teardown_hardening'] (OI-566 removes it).
regression_test_planned: >
  test/contracts/session_wipe_owner_first_behavioral_test.dart (native and web,
  real Hive, the loop paused between boxes by debugTeardownStepHookForTests inside
  the held lock), test/contracts/hive_session_same_owner_repair_behavioral_test.dart,
  ownerOpenForGate truth table in auth_redirect_session_open_guard_test.dart,
  presence pins in session_wipe_readers_presence_test.dart. RED FIRST: the hook
  seams were wired with no behaviour change and the new tests run against the
  unchanged behaviour: T1 (owner/hash/listenable still set, rows served), T1b, T2
  (ensureOpened returned the uid), T3 (MigratedKey wrote the user box), T4 and T8b
  (no finally), T6 (the provider read a closed box: expected 0, got null/error),
  T8, T9, T11, T13, T14, and the router and presence pins all failed on
  assertions. T7 and T7b describe the UNCHANGED behaviour (switch set, owner kept
  until after the loop) and pass against the old code on purpose: their protection
  is the switch mutants below, not a red-first run. (An unwired hook made the probe tests green with zero probes, so
  every probe test now asserts the hook ran at all 7 steps.)
  B-PASS FOLD ROUND (2026-12-02, seats 1 and 2), tests T14 (59 s and 61 s steps),
  T14b (clock stepped back), T14c (a swap clears the rest map), T16 / T16b (the
  first open still deletes and reopens a corrupt box, parallel and sequential),
  T1c (the flag is up when the listenable first turns null), T8b (hash). Mutants,
  each applied once (count 1), all five test files run: flag set after the
  listenable 2 red; negative age blocks the retry 1; cool-down 45 s 1 and 69 s 2;
  swap clears neither rest map 1; first open stops recovering 1 (parallel) and 1
  (sequential, T16b); `_closeAllLocked` finally keeps the hash 1; repair runs with
  the switch set 2. NOT proven, said plainly: `_repairFailedAt.remove(root)` after
  a successful repair is unobservable (a repair can only succeed after the rest has
  already expired, so a kept stamp is always older than 60 s), so that mutant
  survives as an equivalent one and no test claims it; the T14d that tried died of
  exactly this and was deleted. The two `_repairFailedAt.clear()` calls on a swap
  are redundant with each other; only both together are pinned (T14c).
  MUTATIONS, 23, each applied to one source file (match count checked to be
  exactly 1), the new tests run, the original bytes restored; none a compile error
  after M3 and M14 were redone (their first versions left a `try` with no
  `finally` and failed to load; they do not count). Red counts: owner cleared
  after the loop 13; flag never set 6; flag cleared without finally 2; guard
  dropped in wrapUserScopedBox 3, its supabaseAuthUid != null term 2; guard
  dropped in ensureOpened 2; MigratedKey.write guard 2; ownerOpenForGate without
  the wipe term 2, without the owner term 1, AND instead of OR 3; the
  postSessionRedirect argument term 1 (presence pin only); repair dropped 4;
  ensureOpened fast path ignoring the box check 2; switch polarity at the wipe 14,
  switch read inverted 19, switch never read 3; _closeAllLocked per-box catch
  removed 1, its finally removed 1; repair deleting a corrupt box 2; cool-down
  dropped 1; wipe clearing only the hash 5, only the full id 2, leaving the
  listenable 4. Boxes already closed take the existing null-owner serve-empty path
  in BOTH orders, so only the iterations on a box that is still open kill the
  wrapUserScopedBox guard mutant. A VM cannot see IndexedDB, a second tab, or an
  iPhone: the device checks are bunched at the end of the programme.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "hive_user_session.dart, guarded_box.dart, migrated_key.dart, app_router.dart; flutter analyze --no-fatal-infos on the whole project: 0 warnings, 0 errors." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "T1/T5 (native and web): owner, hash, listenable null and the wipe flag down afterwards; boxes closed/deleted (native) or emptied (web) exactly as before; piece 1's hive_web_signout_wipe_behavioral_test.dart passes unchanged except the reason text of T9'." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "No database, Edge Function or policy change." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "No request shape changed. Traced the sign-out sequence _teardown: clearAllData completes before the wipe in both callers (auth_provider.dart:1157/1162, main.dart:171/176), so the flag cannot affect it; auth.signOut follows the wipe and gotrue removes the session synchronously (gotrue_client.dart:1083-1094)." }
impact_analysis: >
  Sign-out and the ownership-exception handler in main.dart (both call the wipe),
  account swap (_closeAllLocked, only its failure handling), every
  ensureOpenedForCurrentSession caller (about 20 direct and about 100 sync
  wrappers) now sees null during the wipe and a repair when a box is closed.
  Stated imperfections: raw readers outside a guarded provider throw a StateError
  for the milliseconds of the wipe (they threw HiveError after the first close
  before); a sync push that read a box during the wipe throws and is reported as
  before; one continuation tick between the loop and auth.signOut where
  ensureOpened can still open; a wipe queued behind another lock holder has no
  flag yet; direct openForUser callers queued on the lock still reopen after the
  wipe (no flag can tell a stale caller from a same-user sign-in).
---

# The sign-out wipe cleared the session owner only after it had closed the boxes

## Writer / reader map

See the front matter. The wipe is the single writer of the owner state at sign-out
(`hive_user_session.dart:613`, called from `AuthNotifier._teardown` and from
`main.dart:176`); the readers are the five listed. The OI board's two cautions were
checked against the code: "production getters use `GuardedBox.rawBox`, which throws
on the empty stub" is true, and the raw readers do throw today as well. The B0
inventory (`HiveService.instance.<box>Box` read from a screen or widget, 29
sites) shows what stays exposed: almost all are sheets and handlers opened by a
user action. Three are read in a `build` or a first-frame path that can run in the
gap: `ai_coach/screen.dart:88` (`filterVisibleIntents`, coachBox),
`your_foods_section.dart:32` (customBox) and `your_exercises_section.dart:13`
(customBox). They threw at the end of the old loop too; now the owner is already null at the
first close, so a rebuild in the gap reads the same closed box a few milliseconds
earlier within one wipe. The exposure is unchanged in kind and its window does not
grow. The sign-out redirect (`postSessionRedirect`, which now honours the wipe flag)
navigates away from those tabs during the wipe, which is the only reason none of
them is expected to rebuild in the gap; that is NOT proven, and the device check
reads the console for `Box not found` from these three sites. The guarded
providers (token-flipped) are what this fix protects. And "nulling the owner early lets the router's gate and `openForUser`
callers reopen the session" is true as a mechanism, which is why each reader above
gets the flag term.

## Answer to the programme question: does a load running at sign-out hit closed storage?

Yes, and it does no lasting harm. A restore running when sign-out is tapped has
per-op writes (`_restoreWorkoutTemplates`, `_restoreWorkoutLogs`,
`_restoreWeightLogs`, the custom exercise/food restores and others) that carry no
owner guard. After the wipe starts each hits a closed box (before this fix
`HiveError: Box not found`, after it the empty stub's `StateError` on write). Each
op catches its own error (`_safeRestoreOp`, `sync_service.dart:2975-3017`) and
reports it (`restore_<op>`, `client_errors` noise). The restore then reaches its
next inter-step check, which is true because `auth.signOut` removed the session
(gotrue does it synchronously), and returns `cancelled` UNLESS its last check lands inside the wipe window:
`restoreAbortedFor` follows the live Supabase uid, which stays set until
`auth.signOut` runs after the wipe, and the final check has no await before
`RestoreResult.success()` (`sync_service.dart:2266-2294`, `:2525-2544`). So a
restore whose subscription refresh returns during the wipe can end `success` with
failed ops. On a slow iPhone IndexedDB wipe that window is not provably
negligible. `_restoreCancelled` is set by `cancelRestore` (`sync_service.dart:662`) and reset
at each restore's start (`:2083`) and on a user change (`:250`). Watch `client_errors` volume at the device
check. Nothing is persisted for the signed-out user (the boxes are cleared
or deleted) and nothing can reach another account (a closed or stub write throws).
An earlier draft of this fix also made `restoreAbortedFor` / `ownerChangedSince`
true during the wipe; plan review round 2 showed it changes only a check that lands
inside the wipe's own milliseconds (the last check has no await before `success`),
so it was dropped. No per-row guard was added.

## Not established

That the 28 November iPhone `restore_completed status=success` plus about 30
`Box not found` rows is explained by this window. A sign-out during a restore usually ends
`cancelled`, but can end `success` when the last check lands inside the wipe window
(see the answer above), so this window is NOT ruled out as the 28 November trigger;
the other candidate is a same-account sign-in while an earlier wipe was unfinished
(the late-teardown case: OI-208 / piece C, which owns the epoch gate). Which trigger produced the
two `HiveUserSession not opened` rows of 2026-12-01 is also not established
(OI-540 / piece A).

## Left open

OI-526 stays open until the programme's device checks. Gap 2 (the 20 s ceiling;
OI-208) is piece C. The kill switch is removed by OI-566 after the device checks.
Plan and three review rounds: `docs/plans/oi526-teardown-gaps.md`.
