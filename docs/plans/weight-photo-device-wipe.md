# Weight photo timeline, slice 1b, PR 1: the wipe of on-device photo files

Programme board `docs/plans/weight-photo-timeline.md`, decision **D3** (a device cache, cleared
on sign-out). The whole slice (the cache itself included) was planned in
`weight-photo-device-store.md` and failed two review rounds (3 P1, then 1 P1). By root
`CLAUDE.md` 4.12.1 it is split, and THIS plan is the smallest piece: the mechanism that deletes
photo files when the signed-in user is no longer their owner. **Nothing in this PR writes a
file.** The cache (a second PR, its own plan and two rounds) is built only after this is merged,
so the wipe is reviewed and live before any photo byte reaches the disk.

Execution: inline, one worktree, one PR. Not a bug fix: no diagnose doc. No server change.
Tier: `account` (`lib/core/services/**`, `docs/blast_radius.yaml:710`): B-pass + record.

## 1. What changes for the user

Nothing visible. On a device where a later build has stored photo files, they are deleted as
soon as nobody, or somebody else, is signed in.

## 2. Ground truth (base `main` at `801ee2cb9`; verified by review rounds 1 and 2, file:line)

- **Supabase start.** `SupabaseService._doInitialize` (`lib/core/services/supabase_service.dart:
  93-111`): `await Supabase.initialize(...)`, `_initialized = true`, then
  `_attachCrossTabSignOutReload()` and `_attachAuthSessionEpoch()`. The second (113-125) is the
  precedent: its own try / catch, `attachAuthSessionEpoch(Supabase.instance.client.auth.
  onAuthStateChange, onError: (Object _) {})`, a throw never fails init. `attachAuthSessionEpoch`
  (`auth_session_epoch.dart:71-88`) is a top-level function over an injected `Stream<AuthState>`
  with an `onError`; `test/contracts/auth_session_epoch_test.dart:271-351` tests it on a fake
  stream and on a real client. `initializerForTest` bypasses `_doInitialize`.
  Supabase is NOT started at boot: the splash (`splash_screen.dart:233`) or
  `AuthNotifier.ensureSupabaseReady` start it. Starting it from `app.dart` would set
  `initStarted` early and break the cold-load splash route (`app_router.dart:723`, OI-545).
- **The live user.** `SupabaseService.currentUser` (180-183) is null before `_initialized`.
  gotrue 2.27.1 / supabase_flutter 2.17.1 (locked): after `Supabase.initialize` returns,
  `currentUser` is already the persisted user (`setInitialSession` is awaited; the refresh is
  not). An expired session at an OFFLINE cold start keeps `currentUser` and sends a stream
  ERROR, not `signedOut`. A non-retryable refresh failure, `signOut()` (any scope but
  `others`) and a corrupt stored session clear the session BEFORE notifying `signedOut`. The
  auth stream replays every earlier event to a late subscriber, asynchronously. A subscription
  without `onError` crashes on the offline error.
- **Session ends** (none passes through one awaited point): `AuthNotifier._teardown`
  (`auth_provider.dart:1219-1287`; step 3 is `auth.signOut()`; when `_stepMayRun` skips it, a
  newer sign-in is live); delete account (`delete_account_screen.dart:112-115`: `clearAllData`,
  then global `signOut`); the ownership-exception handler (`main.dart:160-196`); the forced
  sign-out in `_ensureLocalUser` (`auth_provider.dart:1502`); `reset_password_screen.dart:98`;
  `confirm_email_screen.dart:250`; `perform_sign_out.dart:32`. Every one ends in a gotrue
  `signOut`, hence a `signedOut` event with `currentUser` already null. A token expiry /
  server-side sign-out: `signedOut` from the failed refresh.
- **Directory.** `getApplicationCacheDirectory()` (path_provider 2.1.5; Android
  `context.getCacheDir()`, the same directory as `getTemporaryDirectory()`); never in an OS
  backup or device transfer (`AndroidManifest.xml:35` `allowBackup="false"`; the extraction
  rules exclude only `app_flutter`). Nothing in `lib/` deletes the whole temp directory.
- **File-store precedent.** `lib/core/services/exercise_media/exercise_media_store.dart`:
  `dart:io` imported unconditionally, constructed only off the web (`kIsWeb`); tests inject a
  temp directory, no `path_provider` mock. No test in `test/` pumps the real app root.
- **Pins on the teardown** (`signout_late_teardown_gate_behavioral_test.dart`: the exact
  four-entry trace in eleven places) are NOT touched: this PR adds no teardown step.

## 3. Design

All in ONE new file, `lib/core/services/progress_photo_file_sweep.dart` (core: the Supabase
service must not import a feature), plus three lines in `supabase_service.dart`.

### 3.1 The rule (pure)

```dart
sealed class PhotoFileSweep            // PhotoFileSweepNone | PhotoFileSweepAll | PhotoFileSweepKeep(owner)
PhotoFileSweep photoFileSweepFor({required bool ready, required String? liveUid})
```
- not `ready` -> none (a session may still be restoring; a cold start must not delete the
  signed-in user's files);
- `ready`, `liveUid == null` -> all;
- `ready`, `liveUid` a UUID (`^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$`) -> keep it;
- `ready`, `liveUid` anything else -> all (never a path segment).

### 3.2 The sweep

`Future<void> sweepProgressPhotoFiles(Directory root, PhotoFileSweep decision)`: total.
- none: nothing. A missing root: nothing.
- all: every entry of `root` is deleted (recursively), then `root` itself if empty.
- keep(U): every entry of `root` whose name is not exactly `U` is deleted (directories and
  stray files); inside `U`'s directory only files ending `.tmp` whose modified time is more
  than 10 minutes old (a live write of the current user is never touched).
- One failing entry does not stop the others; the failures of a run are reported as ONE
  `ErrorTelemetry.recordNonFatal` (reason `progress_photo_file_sweep`), never with a path or a
  user id.
`root` = `<application cache directory>/progress_photos` (constant `kProgressPhotoFilesDir`).

### 3.3 The queue

`ProgressPhotoFileQueue.instance.run(Future<void> Function() task)`: one process-wide chain;
tasks run one after another; a throwing task does not break the chain (its error is swallowed
after the telemetry above). The cache PR will put its writes and removals on the SAME queue;
this PR puts only sweeps on it. `pending` (a `Future` that completes when what is queued NOW
has run) is exposed for that PR and for tests.

### 3.4 The binder

```dart
StreamSubscription<AuthState>? attachProgressPhotoFileSweep(
  Stream<AuthState> authStates, {
  required bool Function() isReady,
  required String? Function() liveUid,
  required Future<Directory> Function() root,
  bool isWeb = kIsWeb,
})
```
- `isWeb` -> returns null, subscribes to nothing.
- `evaluate()`: queues ONE task that, when it RUNS, reads `isReady()` and `liveUid()` (each in a
  try / catch: a throw reads as not ready), computes the rule, resolves `root()` (a throw, for
  example `MissingPluginException`, ends the task quietly) and sweeps. It never uses an event's
  session: events are replayed and can be stale.
- Calls `evaluate()` once at attach, and on EVERY auth event (`initialSession`, `signedIn`,
  `signedOut`, `tokenRefreshed`, `userUpdated`, ...): for the same signed-in user the sweep is
  idempotent and deletes nothing. `onError`: nothing (no evaluation, no crash).
- No Riverpod provider is read (a root read of `authStateProvider` before init would cache an
  empty stream for the process), and nothing listens to the Hive owner (every session end
  comes with an auth event; the Hive owner plays no part in the rule).

Production wiring, in `_doInitialize` after `_attachAuthSessionEpoch()`:
```dart
_attachProgressPhotoFileSweep();   // own try / catch + recordNonFatal('progress_photo_sweep_attach'), as its neighbour
```
with `isReady: () => _initialized`, `liveUid: () => Supabase.instance.client.auth.currentUser
?.id`, `root: () async => Directory('${(await getApplicationCacheDirectory()).path}/
$kProgressPhotoFilesDir')`. The subscription lives for the process (as its neighbours').

### 3.5 What "the session ended" means

The auth session decides, not Hive. So:
- sign-out, account deletion, token expiry / server-side sign-out, the ownership-exception
  sign-out, the forced sign-outs: `signedOut` -> all;
- sign-in as B while A's files exist: `signedIn` -> keep(B), A's directory deleted;
- a cold start: the evaluation at attach -> all when nobody is signed in, keep(U) for a
  restored session (U's files stay, also offline with an expired token);
- the app killed between the teardown's Hive wipe and its `auth.signOut()`: the user is still
  signed in at the next start, and their files stay (stated; they are that user's own);
- delete account when `clearAllData` throws before the sign-out: the user stays signed in on
  the device until the next failed refresh signs them out, and the files stay until then
  (stated, not changed here).
Before Supabase has started in a run (the splash has not reached it) nothing is evaluated;
nothing can read photo files in that window either (the cache PR reads only for a signed-in
owner).

## 4. Risks

| Risk | Cover |
|---|---|
| A cold start empties the signed-in user's files | The rule needs `ready`; attach runs after `_initialized = true`, when `currentUser` is already the restored user. Table test; a binder test with a restored user. |
| A session end with no sweep | Every end is a gotrue `signedOut`; the REAL `AuthNotifier.signOut()` test and the delete-account sequence on a real client. |
| An offline start crashes or wipes | `onError` does nothing; test with a stream error. |
| A stale replayed event decides | The task reads the live uid when it runs; replay test. |
| Attaching breaks Supabase init or the router | Own try / catch after `_initialized = true`; no `initialize()` call anywhere new; source pin. |
| `path_provider` missing (tests, odd platforms) | The root thunk is resolved inside the task, in a try / catch. |
| The sweep deletes something that is not ours | It only ever lists `<cache>/progress_photos`; test that a sibling of that directory survives. |
| Web | `isWeb` returns before any `dart:io` object is built. |

## 5. Tests

1. `test/contracts/progress_photo_file_sweep_test.dart`
   - the rule: not ready (uid null / set), ready + null, ready + UUID, ready + `'abc'`, `''`,
     a UUID with a trailing `/..`, upper-case hex;
   - the sweep on real temp directories: all (nested directories, a stray file, the root
     itself removed); keep(U) with siblings V and W, a stray file in the root, U's files kept,
     a fresh `.tmp` kept and an 11-minute-old `.tmp` deleted (`setLastModified`); a missing
     root; none; a sibling directory NEXT TO the root untouched; an entry that cannot be
     deleted (a path replaced by a failing fake through an injectable delete function) does not
     stop the rest and is reported once;
   - the queue: order (a task queued behind a paused one runs after it); a throwing task does
     not stop the next; `pending`.
2. `test/contracts/progress_photo_file_sweep_binder_test.dart` (a `StreamController<AuthState>`,
   a temp root, a mutable uid):
   - attach with a signed-in U: V's directory goes, U's stays, with no event sent;
   - attach with nobody: everything goes;
   - not ready at attach: nothing; an event after `ready` flips: evaluated;
   - `signedOut` with the uid now null: all; `signedIn` as V: U's goes;
   - `tokenRefreshed` for U: nothing deleted;
   - a REPLAYED `signedOut` followed by `signedIn(B)` with the live uid B throughout: B's files
     survive both evaluations;
   - a stream error: no throw, nothing deleted, later events still work;
   - `liveUid` throws: nothing deleted; `root` throws: no throw, later events still work;
   - `isWeb: true`: null, the stream has no listener.
3. The real sign-out, in the harness of `signout_late_teardown_gate_behavioral_test.dart` (a
   real `SupabaseClient` over a `MockClient`; real `AuthNotifier.signOut()`): the binder
   attached to `client.auth.onAuthStateChange` with `liveUid: () => client.auth.currentUser
   ?.id`, a temp root holding A's file: after `signOut()` and the queue's `pending`, the root is
   empty; the file's four-entry trace assertions are unchanged. The same client driven through
   the delete-account sequence (`clearAllData`, `auth.signOut(scope: global)`): empty.
4. Source pins (presence only): `_doInitialize` calls `_attachProgressPhotoFileSweep()` after
   `_initialized = true`; the attach body has a try / catch; `lib/app.dart` and
   `lib/features/**` do not reference the binder; the delete-account screen still calls
   `auth.signOut(` after `clearAllData(`.

Mutations (each alone, applied, sources compared with a backup): not ready -> all; null uid ->
none; a non-UUID kept; keep(U) keeps everything; keep(U) keeps the wrong name; a fresh `.tmp`
deleted; an old `.tmp` kept; all leaves stray files; one failure stops the run; no evaluation
at attach; events ignored; the decision taken from the event's session; `onError` evaluating
all; the rule read at enqueue instead of at run; the sweep off the queue; `isWeb` ignored; the
attach removed from `_doInitialize`.

## 6. Docs

`lib/core/services/CLAUDE.md` (a row: what ends a session also empties
`<cache>/progress_photos`, by the auth event; where it is attached), `lib/features/auth/CLAUDE.md`
(one line pointing there), `docs/naming_conventions.md` (`progress_photos` cache directory),
the board, the artifact. The cache PR registers the SoT concept when files exist.

## 7. Open points for the reviewer

1. Is there a session end, in the code as it is, after which no gotrue auth event fires and
   `currentUser` stays non-null for a user who is no longer the device's user?
2. Is attaching in `_doInitialize` safe on the web and in every test path that reaches
   `_doInitialize` (does any test run it for real)? Does any pin on `supabase_service.dart`
   break (grep the file's name under `test/`)?
3. Is the real-sign-out test buildable as described in that harness?
4. Is a PR that deletes from a directory nothing writes yet acceptable to the repo's gates, and
   is anything in section 3 untestable?

## 8. Review round 1 of this plan (verdict: converged; 5 P2, P3 notes) and the binding changes

1. **`ready` is not what protects a cold start (3.1, risk table).** The attach sits after
   `_initialized = true`, so `isReady` is always true in production. What protects the signed-in
   user's files is the PLACEMENT: `Supabase.initialize` awaits `setInitialSession`, so
   `currentUser` is already the restored user when the first evaluation runs. The `ready` input
   stays as a seam for tests and as a guard if the attach ever moves; a source pin requires the
   attach call to come after `await Supabase.initialize(` and after `_initialized = true`.
2. **No raw error is reported (3.2).** A `FileSystemException` carries the path and so the user
   id. A run's failures are reported as one `StateError('progress photo sweep: N failed')` with
   `extra` = counts and runtime types only; the report is `unawaited(...)` with a `catchError`
   sink (never awaited inside the queue).
3. **Sweep hardening (3.2).** Entries are listed and classified with `followLinks: false`; a
   link is deleted as a link. A root that is a file: nothing is done (intended). An entry that
   vanished mid-sweep counts as done, not as a failure. The root directory itself is NEVER
   deleted. The `.tmp` rule looks only at files directly inside U's directory. A `.tmp` with a
   modified time in the future is kept.
4. **The keep owner is compared lower-cased** (the rule returns `uid.toLowerCase()`; a directory
   is kept when its name lower-cased equals it).
5. **File placement and names (Gate 7).** The file is
   `lib/core/services/progress_photo_files/progress_photo_file_sweep.dart` (a subdirectory, as
   `exercise_media/`), and no method in it starts with `log`, `upsert`, `complete`, `delete`,
   `_sync` or `_restore` (helpers are `remove...`, `sweep...`, `report...`).
6. **Evaluations coalesce (3.4).** If an evaluation is queued and has not started, a new event
   queues nothing (the queued one reads the live uid when it runs). `liveUid`, `isReady` and
   the root thunk are guarded with `catch (_)` (an `Error` such as a late-initialisation error
   included).
7. **Tests added or made specific (section 5).**
   - Read at run, not at enqueue: the queue is held by a paused task, an event arrives while
     the uid is A, the uid changes to B, the task is released: B's directory survives, A's goes.
   - The sweep is on the queue: with a paused earlier task, the binder's sweep has not touched
     the directory until the task is released.
   - `onError`: a sibling V directory exists and SURVIVES the error.
   - Stale events: the replayed events carry a `session.user` DIFFERENT from the live uid.
   - Coalescing: three events while one evaluation is queued run one sweep (a counting sweep
     function injected).
   - The real sign-out test asserts the file exists BEFORE `signOut()`, then polls the root
     until empty with a 2 s bound (events are delivered asynchronously; awaiting `pending`
     alone can pass early), and uses `client.auth.currentUser?.id` as the live uid.
   - The source pin of item 1.
   The undeletable-entry case uses the injectable remove function (permissions differ by
   environment).
8. Tests that run the real `_doInitialize` (`test/supabase/supabase_test_helper.dart:343`, the
   integration flows) are unaffected: without a `path_provider` mock the root thunk throws
   inside the task and is swallowed; with one, the sweep touches `<temp>/progress_photos` only.
9. Accepted and stated: a corrupt stored session reads as nobody signed in at attach, so the
   cache is emptied even if the session later recovers (cache loss only).

## 9. Review round 2 of this plan (verdict: converged; 6 P2, P3 notes): the build follows this

Round 2 re-verified in the locked sources that `Supabase.initialize` restores a persisted
session (expired or offline alike) before it returns, and that every local session removal is
followed by `signedOut` with the session already null. Binding, and winning over sections 3-5
and 8 where they differ:

1. **`evaluate()` is exactly:** `if (_queued) return; _queued = true; queue.run(() async {
   _queued = false; /* then the synchronous reads isReady(), liveUid() */ ... });`. The flag is
   per binder, cleared as the FIRST statement of the task; both reads are synchronous (a
   comment says they must stay so). An event that arrives while an evaluation is RUNNING queues
   a new one. Test: an event during a sweep held by a gated sweep function produces a second
   evaluation that sees the new uid. Mutation: the flag cleared at the end.
2. **Every event test does `await queue.pending` after attach** (the attach evaluation would
   otherwise absorb the events), and creates the directories under test after that point.
   The `onError` test: ready, uid U, attach, await pending, THEN create V, emit the error,
   await pending: V survives. The "read at run" test: attach, await pending, hold the queue
   with a paused task, ONE event (uid A), change the uid to B, release: B's directory survives.
   "ready flips": await pending after attach, flip, then an event.
3. **Text settled:** the root is never deleted (the test expects it to exist, empty); the file
   is `lib/core/services/progress_photo_files/progress_photo_file_sweep.dart`; the rule returns
   a lower-cased owner; `ready` is a seam (placement protects the cold start); the injectable
   function is named `removeEntry`; the queue swallows and reports nothing itself, and
   everything the sweep can throw (listing, `lastModified`) is counted inside the sweep.
4. **Only a real DIRECTORY named U is kept** (`FileSystemEntity.typeSync(path, followLinks:
   false)`); a file or link named U is deleted. Links are deleted with `Link(path).delete()`.
   "Vanished" is decided by `typeSync(...) == notFound` after a failed removal. A
   `lastModified()` that throws counts as a failure (the file is kept).
5. **Telemetry:** nothing when a run has no failure. Otherwise one sanitized report with
   `extra`: decision kind, entries seen / removed, failures by class (listing / file /
   directory / link), `OSError.errorCode`s and runtime types; never a message or `toString()`
   of a file-system error. A root-thunk failure other than `MissingPluginException` is reported
   too (reason `progress_photo_file_sweep_root`), so a device where nothing can be wiped is
   visible.
6. **Stated bounds (3.5):** a partly failed deletion is retried at the next auth event or the
   next cold start only (no timer); if gotrue's own storage call throws inside `signOut`, the
   session is cleared in memory with no `signedOut` and the persisted session survives, so the
   user is restored at the next start and the files stay theirs. Both accepted.
7. **Added tests and mutations:** a link in the root is removed and its target outside
   survives; a nested `.tmp` untouched; a future-dated `.tmp` kept; a FILE named U deleted; a
   vanished entry not reported; the report holds no path and no user id
   (`debugOnRecordNonFatalForTests`); the root survives `all`; `liveUid` throwing a
   `StateError` (an `Error`) is swallowed (mutation: `on Exception`); **R2 on a real client**:
   a `SupabaseClient` over a `MockClient`, `setInitialSession` with an expired session, the
   refresh failing as offline: U's directory stays and V's goes. The real-sign-out test asserts
   that the harness user id matches the UUID rule, cancels the binder's subscription in
   `tearDown`, and the binder takes an injectable queue (default: the singleton) so a held task
   in one test can never block another.
8. For the cache plan (not this PR): its directory must be created with exactly the lower-case
   owner name the sweep keeps, and its writes run on this same queue.

## 10. Build record (2026-12-06)

Built as sections 8 and 9 say. Files: `lib/core/services/progress_photo_files/progress_photo_file_sweep.dart`,
the attach in `lib/core/services/supabase_service.dart` (`_attachProgressPhotoFileSweep`, after
`_attachAuthSessionEpoch()`), tests `test/contracts/progress_photo_file_sweep_test.dart` (18),
`test/contracts/progress_photo_file_sweep_binder_test.dart` (20) and five cases added to
`test/contracts/signout_late_teardown_gate_behavioral_test.dart` (22 in that file).

Differences from the plan, stated:

- The "R2 on a real client" case uses `setInitialSession` (what `Supabase.initialize` calls) and then
  `recoverSession`, which fails offline in about 12 s (gotrue's own retries); the file carries a
  3-minute file-level timeout for it.
- A `lastModified()` that throws has no test (no seam makes it throw without a fake file system);
  the code counts it as a failure and keeps the file.
- One more case than planned in the sign-out harness: a superseded sign-out that never reaches
  `auth.signOut()` keeps the files of the user who is still signed in.

Mutations (script kept outside the tree; each applied alone, confirmed applied by an exact-count
replace, sources restored and compared by hash): 39 run, 38 red, none a compile error.

- Red: not ready -> all; null uid -> none; a non-UUID kept; the rule not lower-cased; keep keeps
  every directory; keep keeps the wrong name; the name compared case-sensitively; a file named U
  kept; links followed when classifying; a fresh `.tmp` deleted; `<` for `<=` on the age; an old
  `.tmp` kept; non-`.tmp` files of U deleted; a `.tmp` directory treated as a file; all leaves
  stray files; one failure stops the run; the root removed; a vanished entry counted as a
  failure; the report carrying the error text; a report with no failure; the report's decision
  kind; the queue broken by a throwing task; the queue not serial; no evaluation at attach;
  events ignored; `onError` evaluating; no `onError` handler; the uid read at enqueue; the sweep
  off the queue; `isWeb` ignored; the flag cleared at the end; no coalescing; the missing-plugin
  test inverted; the root failure's text in the report; the decision taken from the event's
  session; the attach removed; the attach before `Supabase.initialize`; the attach's try / catch
  removed.
- Not red (1): `on Exception` instead of the catch-all around the two reads. A `StateError` then
  leaves the task and is swallowed by the queue's own catch, so nothing changes for the user: the
  binder's catch is a second guard behind the queue's, not separately observable.

B-pass (`docs/reviews/d2dc3eebb-review.md`, 3 P3): added a test for a root that is itself a link
(the reviewer's mutant, the root check following links, had stayed green; now 1 red) and a
bound on one queue task (`taskTimeout`, 2 minutes; the bound removed: 1 red). The reviewer
confirmed section 8 item 9 in the installed source: an undecodable stored session reads as
nobody at attach and the files are emptied (cache loss only, accepted).
