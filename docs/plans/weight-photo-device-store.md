# Weight photo timeline, slice 1b: progress photos kept on the device

Programme board: `docs/plans/weight-photo-timeline.md`, decision **D3** (a device cache for speed
and offline viewing, cleared on sign-out). Replaces the sketch in
`docs/plans/weight-photo-viewer.md` section 8, whose claims were checked against the code on
2026-12-06 (section 2 below): two were wrong or incomplete, and the sketch's main mechanism (a
new gated step inside `AuthNotifier._teardown`) is dropped.

**Version 2 (after review round 1: NOT converged, 3 P1; its findings are section 9).** What changed: the wipe is decided from the LIVE signed-in user id, not from the auth token; nothing reads a provider before Supabase is initialised; one serial queue orders writes and sweeps; the unit is cut into TWO PRs so the wipe is reviewed and merged before any photo byte is written to disk.

Execution: inline, one worktree per PR. Not a bug fix: no diagnose doc. No server, no migration.

## 1. What the user sees

- A photo opened once in the viewer opens at once the next time, also with no network.
- Signing out, switching account or deleting the account removes the photos from the device.
- The web app is unchanged (photos held in memory only).
- Nothing else changes: same viewer, same loading and failed states.

## 2. Ground truth (base: `main` at `801ee2cb9`; collected read-only, file:line)

**The seam.** `lib/features/profile/services/progress_photo_bytes.dart`:
`ProgressPhotoBytesSource { load(ownerAtStart, storagePath); evict(storagePath); }` (19-27);
`progressPhotoPathIsOwners` (35-39: exactly `<owner>/<name>`, no further `/`);
`MemoryProgressPhotoBytes` (46-117, capacity 8, owner equality before and after the download,
`clear()` not on the interface); `progressPhotoBytesSourceProvider` (131-138: one source per
`authUserIdTokenProvider` value, `ref.onDispose(source.clear)`); `progressPhotoBytesProvider`
(142-146, null on `'<anon>'`). The only non-test reader of the source provider is the viewer's
RETRY. The download is `ProgressPhotoRepository.downloadObject` (551-569).

**The one existing file store** (the pattern): `lib/core/services/exercise_media/
exercise_media_store.dart` `FileExerciseMediaBytesStore` (53-146): a folder thunk injected by the
provider (`exercise_media_provider.dart:26-30`, `getApplicationSupportDirectory()`), names
validated by `_checkName` (76-80: not empty, no `/`, `\`, `..`), temp file then `rename`
(97-113), stale `*.tmp` swept in `list()` (131-139), `dart:io` imported unconditionally and
only constructed off the web (`kIsWeb` ternary). It is SHARED across users and deliberately
survives sign-out; this store must do the opposite. Tests inject a temp directory
(`Directory.systemTemp.createTemp`), no `path_provider` mock.

**Session ends, and what each wipes today** (A-I of the research):
- Explicit sign-out: `AuthNotifier._teardown` (`auth_provider.dart:1219-1287`): four steps, each
  behind `_stepMayRun(gate, '<step>')` (1352-1380), under a 20 s ceiling after which the
  abandoned teardown keeps running.
- Delete account (`delete_account_screen.dart:112-119`): `clearAllData`, global sign-out,
  identity release. Not through `_teardown`.
- Token expiry / server-side sign-out: NOTHING wipes; the router goes to sign-in.
- Ownership exception (`main.dart:160-196`): clear, file wipe, sign-out, identity release.
- Cross-account clear in `_ensureLocalUser` (`auth_provider.dart:1477`): `clearAllData` only.
- Account switch by opening B over A: `HiveUserSession._closeAllLocked` then the in-place guard.
- There is NO awaited point every path passes through. `SingletonLifecycleRegistry.
  notifyUserChanged()` is synchronous, "no I/O" by contract and skipped when the owner is null.

**Tests that pin the teardown:** `signout_late_teardown_gate_behavioral_test.dart` asserts the
EXACT four-entry trace in eleven places and the count of four superseded events;
`signout_unbinds_sdk_identity_test.dart`, `profile_signout_routes_through_auth_notifier_test.
dart`, two sync tests slice the `_teardown` source. A fifth gated step breaks all of the first.

**The auth token.** `authUserIdTokenProvider` (`auth_invalidation_provider.dart:48`) re-emits on
every auth-state change and on the Hive owner edge; `'<anon>'` whenever the live user and the
Hive owner disagree or there is no user. It is what every user-scoped provider keys on.

**Tiers** (`docs/blast_radius.yaml`): `lib/features/profile/**` feature; `lib/features/auth/**`
account; `hive_user_session.dart`, `user_repository.dart` platform; `android/**` account;
`lib/app.dart` account (line 537); `lib/core/services/**` account. Both PRs are `account`: B-pass + record.

**Android backup:** `allowBackup="false"`; `data_extraction_rules.xml` excludes only
`app_flutter` (the documents directory) from cloud backup and device transfer. The
application SUPPORT directory (`files/`) is not excluded from device transfer; the CACHE
directory is never backed up or transferred by the OS.

**Photo size:** capture is 2048 px / JPEG 85 (`progress_photo_repository.dart:373-378`). No
measured size exists in the repo.

## 3. Design

### 3.1 The store is a CACHE, so deleting is always safe

Every file in it can be downloaded again. So the wipe can be over-eager and needs no ordering
against the sign-out teardown. No step is added to `_teardown` and no pinned test moves.

### 3.2 The one rule (pure): who may have files on this device right now

```dart
sealed PhotoFileSweep { noop | all | keepOnly(String owner) }
PhotoFileSweep photoFileSweepFor({required bool supabaseReady, required String? liveUid})
```
- Supabase not initialised yet -> `noop` (a persisted session may still be restoring: a cold
  start must NOT empty the signed-in user's cache; round 1, P1).
- initialised and `liveUid == null` -> `all` (nobody is signed in: nothing may remain).
- initialised and `liveUid == U` -> `keepOnly(U)` (every other user's directory goes), whatever
  the Hive owner is.
`liveUid` is `SupabaseService.instance.currentUser?.id`, the same live read the Hive guard uses.
It is NOT `authUserIdTokenProvider`: that reads `'<anon>'` while a session restores and does not
re-emit between "owner cleared" and "signed out" (round 1, P1).

### 3.3 When the rule is evaluated (the binder)

`ProgressPhotoFileSweepBinder` (a plain class, `lib/features/profile/services/`), attached once
from `lib/app.dart` `_ICanBeFitterAppState.initState` next to `DayRolloverObserver.instance.
init(ref)` and detached in `dispose` (the `onStateChanged` set / clear precedent there). It reads
NO Riverpod provider (reading `authStateProvider` before `Supabase.initialize` would cache an
empty stream for the whole process: round 1, P1). It:
1. waits for Supabase to be ready (the service's own init future / `isInitialized`; exact API
   named in the build from `supabase_service.dart:52-66,192`);
2. then subscribes DIRECTLY to `client.auth.onAuthStateChange` and to
   `HiveUserSession.currentOwnerListenable` (`hive_user_session.dart:143`), and evaluates the
   rule once at once and again on every event of either (a token refresh for the same user
   gives the same `keepOnly(U)`: an idempotent sweep that deletes nothing);
3. runs each resulting sweep on the store's serial queue (3.5).
Session ends covered, with what triggers the evaluation: explicit sign-out (the owner edge at
the wipe step, then `signedOut`); delete account (`signedOut` from the global sign-out); token
expiry or server-side sign-out (`signedOut`); the ownership-exception sign-out (`signedOut`);
account switch (the owner edge and `signedIn` as B -> `keepOnly(B)`); a cold start signed out
(the first evaluation -> `all`); a cold start signed in (-> `keepOnly(U)`, U's files stay).
A process killed mid-sign-out: at the next start the user is either still signed in (their
files may stay) or not (-> `all`).

### 3.4 Where the files live

`<application CACHE directory>/progress_photos/<owner>/<name>` (`getApplicationCacheDirectory()`,
path_provider 2.1.5; on Android the app cache dir):
- never in an OS backup or a device-to-device transfer (the manifest excludes only
  `app_flutter`; the cache dir needs no exclude);
- the OS may empty it under storage pressure and the user can with "Clear cache": offline
  viewing is best-effort (told to the founder); the build checks that nothing in the app
  deletes the whole temp directory (`export_data.dart:46` uses it);
- `<owner>` must be a UUID (`8-4-4-4-12` hex); `<name>` is the object name of `storage_path`,
  accepted only by `progressPhotoPathIsOwners` plus: not empty, not `.`, no `/`, `\`, `..`,
  NUL or `:`, not ending `.tmp`. Anything else: no file is read or written.
- **Full photos, not thumbnails.** D3 on the board says "thumbnails"; the bucket holds one
  object per photo (2048 px, JPEG 85) and no thumbnail exists server-side. The store keeps that
  object. A reading to confirm with the founder (not blocking); the cap (3.5) bounds the cost.

### 3.5 The file store (PR 2)

`FileProgressPhotoBytes implements ProgressPhotoBytesSource`,
`lib/features/profile/services/progress_photo_file_store.dart`, native only.
- ONE process-wide serial queue for every write, removal and sweep.
- `load(ownerAtStart, path)`: the owner rule exactly as the memory source; then memory (the
  wrapped `MemoryProgressPhotoBytes`, unchanged, which already shares one download per path) ->
  the owner's file (read after the queue's pending sweeps) -> the network.
- A write (queued): refuse if the store was cleared (`_cleared`, set by the provider's
  `onDispose`, as the memory source) or `liveUid != ownerAtStart`; write `<name>.<n>.tmp`
  (a counter, so two writers never share a temp name), rename, then read `liveUid` AGAIN: on a
  mismatch delete the file and, if empty, the owner directory. A failed read or write is never
  an error to the viewer.
- `evict(path)`: memory and the file. `remove(owner, path)`: the file.
- The sweep (`sweepProgressPhotoFiles(root, PhotoFileSweep)`, total, failures swallowed, one LOW
  telemetry event without a path): `all` deletes every entry of the root; `keepOnly(U)` deletes
  every entry but U's directory, and inside U's only `*.tmp` older than 10 minutes.
- Cap: after a write, while the owner's directory holds more than 200 MB or 400 files, the
  least recently shown file goes (a read sets the modified time), never the one just written.
- `progressPhotoBytesSourceProvider`: web, the kill switch, or `'<anon>'` -> the memory source
  (today's path, verbatim); else the file store. It queues `keepOnly(token)` at build, and
  because reads wait for the queue the store never serves beside a sibling directory.

### 3.6 A deleted photo; a photo that left the index (PR 2)

Two static hooks on `ProgressPhotoRepository`, set and cleared in `app.dart` beside the binder
(the `SubscriptionService.onStateChanged` precedent):
- after `delete`'s row delete, only when `recordDeleted` returned true: `remove(owner, path)`.
  The "row already gone" branch (path unknown) is left to the refresh prune.
- after `refreshIndex`, only when `recordRefreshed` returned true AND the row list is not
  empty (an expired token can answer 200 with no rows): the store deletes the owner's files
  whose name is not in the new list. A user with more than 400 photos loses the cached copies
  of the older ones, which the viewer cannot show anyway.
The seam call is a small function taking `(owner, path)`, unit-tested directly; its call sites
in `delete` / `refreshIndex` are presence-pinned (`debugDeleteOverride` returns early).

### 3.7 Switch (PR 2)

`migrationBox['disable_progress_photo_device_store']` (the `HiveUserSession.hardeningSwitchKey`
precedent: `migrationBox` is never cleared by `clearAllData`, so a set switch survives a
sign-out), read through a total helper, with its own dev-panel button. Set: the provider builds
the memory source and the binder sweeps `all` at every evaluation (files written before it was
set are removed). Default ON: the app is not in any store yet (root CLAUDE.md section 1: every
account is a testing account), the founder's device check needs it on in a release build (which
has no dev panel), and it lands only after PR 1's wipe is merged, with the full two rounds and a
B-pass. Not a ship-dark build; nothing goes into `docs/ship_dark_pending_review.yaml`.

### 3.8 The two PRs

| PR | What | Tier |
|---|---|---|
| **1** | `photoFileSweepFor`, `sweepProgressPhotoFiles`, the serial queue, the binder attached in `app.dart`. NO file is written by anything yet: the sweep clears a directory that does not exist in production. | `account` (`lib/app.dart`) |
| **2** | `FileProgressPhotoBytes`, the provider switch, the repository hooks, the kill switch and dev-panel line (count and total size of the store), docs. | `account` |

## 4. Risks

| Risk | Cover |
|---|---|
| A's photos remain after A's session ended | The rule on every auth event and owner edge + the queued sweep at source build + `load`'s owner rule. Tests list the directory after each kind of session end, incl. the REAL `AuthNotifier.signOut()`. |
| A cold start empties the signed-in user's cache | `noop` until Supabase is ready, then `keepOnly(U)`; table test + a binder test that starts "not ready". |
| The binder poisons `authStateProvider` | It reads no provider; a test builds the app-root wiring before Supabase init and proves a later sign-out still re-emits the token. |
| A late write lands after the sweep | Queue order + the post-rename `liveUid` re-read; interleaving tests (a)-(e) of round 1 with a pause hook. |
| The sweep kills the current user's write | Only `*.tmp` older than 10 minutes inside the kept directory; same queue. |
| A crafted path escapes the directory | The owner UUID check and the name check; tests. |
| Disk fills | The cap. |
| File I/O throws | Falls back to the network answer; test with an unwritable root. |
| The OS clears the cache | Accepted: fetched again when online. |

## 5. Tests

PR 1:
1. `test/contracts/progress_photo_file_sweep_test.dart`: the rule as a table (not ready / null /
   U); `all`, `keepOnly` on real temp directories (a stray file in the root; a missing root; an
   undeletable entry does not stop the rest; fresh vs 11-minute-old `.tmp` in the kept
   directory); queue order (a sweep queued behind a paused task runs after it).
2. `test/profile/progress_photo_file_sweep_binder_test.dart` (fake auth-event stream, the real
   owner listenable, a temp root): nothing before "ready"; ready + U keeps U and deletes V;
   `signedOut` deletes all; a token refresh for U deletes nothing; the owner edge re-evaluates;
   detach stops it; the switch is PR 2.
3. The real sign-out: in the harness of `signout_late_teardown_gate_behavioral_test.dart` (real
   `AuthNotifier.signOut()`, real Hive, stub client) with the binder attached and A's file on
   disk: after sign-out the root is empty; the existing four-entry trace assertions unchanged.
4. Delete account: the screen's two calls (`clearAllData`, global `signOut`) driven in the same
   harness -> the root is empty; a source pin that the screen still makes them.
5. `app.dart` attaches the binder once and detaches it (source pin, presence only) + the
   poisoning test of the risk table.

PR 2: `test/contracts/progress_photo_file_store_test.dart` (order memory -> file -> network; a
NEW store instance serves the file with the download throwing: the offline case; refusals with
no file created; the five interleavings; unique temp names; `evict` / `remove`; the cap; the
prune incl. the empty-list guard and the returned-false guard; an unwritable root);
`test/profile/progress_photo_device_store_wiring_test.dart` (provider: U -> file store, `'<anon>'`
/ web flag / switch -> memory; build queues `keepOnly`; with the switch set the binder sweeps
all); the repository seam function; the existing viewer and owner tests unchanged.

Mutations (each alone, applied, sources compared with a backup). PR 1: `noop` before ready ->
`all`; null uid -> `noop`; `keepOnly` keeps everything / the wrong owner; young `.tmp` deleted;
auth events ignored; the owner edge ignored; no first evaluation; the sweep off the queue;
detach a no-op. PR 2: the pre-write owner check; the post-rename check; `_cleared` ignored; the
shared temp name; file before memory; the network result not written; the name / UUID checks;
the cap never evicts / evicts the newest; a read not refreshing the age; `remove` / the prune a
no-op; the empty-list guard; the switch ignored by the provider / by the binder.

## 6. Founder / device

- Device check (board 1b.4): open a photo, go offline, kill and reopen the app, open it again;
  sign out and in. The dev panel line (debug builds) shows the store's count and size.
- Readings to confirm (not blocking): full photos rather than thumbnails; the cache directory
  (best-effort offline, never in a backup).

## 7. Docs

`lib/features/profile/CLAUDE.md`, `lib/features/auth/CLAUDE.md` (one line: what ends a session
also empties the photo cache, and how), `docs/sot_registry.yaml` (concept
`progress_photo_device_files`), `docs/naming_conventions.md`,
`docs/architecture/functionality-flow.md`, the board and artifact.

## 8. Open points for round 2

1. Section 3.2 / 3.3: is there a session end after which `currentUser` stays non-null and no
   auth event or owner edge fires? Is `currentUser` already null when `signedOut` is delivered?
2. The exact ready signal in `supabase_service.dart`, and whether a subscription made right
   after it can miss the `initialSession` event (the first evaluation covers that?).
3. Does attaching in `app.dart` `initState` run before or after `HiveService.init`; does the
   binder touch anything that is not ready there?
4. The real-sign-out test: can the binder be driven in that harness (stub client's auth events)?
5. Is PR 1 alone mergeable with no user-visible effect and no dead-code gate complaint?

## 9. Round 1 findings and what was done

| # | Finding | Done |
|---|---|---|
| 1 (P1) | `'<anon>'` at cold start wiped the signed-in user's cache | 3.2: the rule on the live uid, `noop` until Supabase is ready |
| 2 (P1) | The token does not re-emit anon -> anon; a sign-out could end with no sweep | 3.3: auth events + the owner edge, not the token |
| 3 (P1) | A root listener on the token would cache an empty `authStateProvider` stream | 3.3: the binder reads no provider and waits for init |
| 4 | Mount point | `app.dart` `initState`, a plain class, set / cleared like the existing hooks |
| 5, 6 | Sweep vs writes; temp names; empty directory; `_cleared` | 3.5: one queue, post-rename re-read, counter temp names, 10-minute `.tmp` rule |
| 7 | Cache dir facts; UUID and name checks | 3.4 |
| 8 | Hooks only on a true result; empty-list guard; "row gone" left to the prune | 3.6 |
| 9 | Switch box and default | 3.7: `migrationBox`; default ON with the reason stated |
| 10 | Missing tests (real sign-out, delete account, cold start, same-user refresh, races) | 5 |
| 11 | Split | 3.8 |
| 12 | D3 says thumbnails | 3.4, 6 |

## 10. Round 2 (verdict: NOT converged, 1 P1) and version 3: binding changes

Round 2 verified the rule's inputs against gotrue 2.27.1 / supabase_flutter 2.17.1: after
`Supabase.initialize` returns, `currentUser` is already the persisted user; an expired session
at an OFFLINE cold start keeps `currentUser` (a stream ERROR only, no `signedOut`), so the
signed-in user's cache survives; every sign-out path clears the session BEFORE it notifies
`signedOut`; a late subscriber gets every earlier event replayed. Its findings, each binding:

1. **(P1) Where the binder attaches.** `SupabaseService` has no readiness future, and calling
   `initialize()` from `app.dart` would set `initStarted` before the router's first redirect and
   break the cold-load splash route (OI-545, `app_router.dart:723`). So: NO `app.dart` edit.
   The binder is attached from `SupabaseService._doInitialize` right after `_initialized = true`
   (`supabase_service.dart:108`), in its own try / catch, exactly as `_attachAuthSessionEpoch`
   (line 116) is; attaching can never fail init; `initializerForTest` bypasses it. No wait, no
   detach. PR 1's tier stays `account` (`lib/core/services/**`).
2. **The subscription has an `onError`** that evaluates NOTHING (gotrue sends a retryable
   refresh failure as a stream error; without a handler an offline start crashes). Test.
3. **The rule reads the LIVE uid, never an event's session** (events are replayed). Test: a
   replayed `signedOut` then `signedIn(B)` ends in `keepOnly(B)`.
4. The live-uid read is wrapped: a throw reads as "not ready" (`noop`).
5. **The store's owner rule is BOTH** `HiveUserSession.currentOwnerFullId == ownerAtStart` AND
   `liveUid == ownerAtStart`, at the pre-write check, the post-rename re-read and before a file
   is served (the memory source's rule is the Hive owner; during a teardown the owner is null
   while the live uid is still A).
6. **No owner-edge subscription.** Every session end comes with an auth event or leaves the
   live uid unchanged; the auth stream alone triggers evaluation (plus the one at attach and
   the queued `keepOnly` at source build).
7. **The queue** holds writes, removals (`evict` included) and sweeps; `load` waits for what is
   queued, at most 2 s, then answers from the network and writes nothing from that call; a
   failed task never poisons the chain; the download itself is never in the queue.
8. **Hooks.** A deleted photo's file is removed right after the server row delete succeeded,
   with the user id read before the first await and the path validated; NOT gated on
   `recordDeleted`'s result. The refresh prune keeps both guards (`recordRefreshed` true, a
   non-empty list) and takes the owner captured at the refresh's start.
9. **Test seams.** The binder takes injected `{authStates, liveUid, isReady, root}` thunks. The
   real-sign-out test passes the harness's real client (`client.auth.onAuthStateChange`,
   `() => client.auth.currentUser?.id`) and a temp root; the production wiring in
   `_doInitialize` is source-pinned. Added tests: a stream error; the replay; a throwing root
   thunk (`MissingPluginException`) swallowed; the web flag a no-op; RETRY after a corrupt file
   (evict ordering); the read-wait bound; `keepOnly` with a non-UUID owner degrades to `all`;
   the delete hook when `recordDeleted` is false. The post-rename re-read is proven by a
   store-only test with a pause hook between rename and re-read (no binder running).
10. **Switch.** `migrationBox['disable_progress_photo_device_store']`, DEV-ONLY (the dev panel
    is debug-only; a release build cannot flip it, and the plan says so). Default ON departs
    from root CLAUDE.md 4.6 step 1 and is justified by section 1 (no store release; testing
    accounts only), the full two rounds + B-pass, and PR 1 landing first. An OI is minted in
    PR 2 for removing the switch and the memory fallback after the founder's device check.
11. The sweep re-decides the rule when it RUNS (not at enqueue); a non-UUID keep owner is `all`.
12. **D3, three readings to confirm with the founder** (not blocking): full photos, not
    thumbnails; the cache fills as photos are opened, it does not "refill on sign-in"; it serves
    the viewer (the Home graph draws rings, not images). Out of scope and said so: the image
    picker's own temporary copies in the OS cache directory.
13. Delete account: if `clearAllData` throws before the global sign-out, the user stays signed
    in on the device and the files stay until the next failed token refresh signs them out;
    stated, not changed.

Sections 3.3, 3.5, 3.6, 3.7, 3.8 and 5 are to be read with these changes; where they disagree,
this section wins. (To be merged into the body before round 3.)
