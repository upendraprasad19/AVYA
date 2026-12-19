# Weight photo timeline, slice 1b, PR 2: the on-device photo cache

Programme board `docs/plans/weight-photo-timeline.md`, decision **D3**. PR 1 (the wipe,
`docs/plans/weight-photo-device-wipe.md`, PR 453) removes every photo file that does not belong
to the user whose auth session is live. This PR adds the only writer of such files: a cache
behind the viewer's existing bytes seam. The earlier whole-slice plan
(`docs/plans/weight-photo-device-store.md`) failed two review rounds; its section 10 lists the
binding inputs, each answered here (section 7).

## 1. What changes for the user

- A progress photo that was opened once in the photo viewer opens again without a download,
  and opens with no network at all (best effort: the OS may clear an app's cache directory).
- Nothing else changes: same viewer, same rings, same limits. On the web nothing changes.
- A photo the user deletes is removed from the phone's cache as well.

Readings of D3 to confirm with the founder (not blocking, on the board): full photos (the
bucket holds one object per photo, no thumbnail exists); the cache fills as photos are opened
(it does not refill on sign-in); it serves the viewer (the Home graph draws rings, not images).

## 2. Ground truth (base: `main` after PR 453; verify every line)

- The seam: `lib/features/profile/services/progress_photo_bytes.dart`.
  `ProgressPhotoBytesSource { load(ownerAtStart, storagePath); evict(storagePath) }`;
  `progressPhotoPathIsOwners(owner, path)` accepts exactly `'<owner>/<name>'` with no further
  `/`; `MemoryProgressPhotoBytes({download, currentOwner, capacity = 8})` checks the path and
  the Hive owner before a download and again when the bytes arrive, shares one download per
  path (`_inFlight`), and `clear()` refuses every later call;
  `progressPhotoBytesSourceProvider` builds one per `authUserIdTokenProvider` value and clears
  it on dispose; `progressPhotoBytesProvider` returns null for `'<anon>'`.
- The only `evict` caller: the viewer's RETRY, `photo_timeline_viewer.dart` (grep
  `.evict(photo.storagePath)`).
- The network read: `ProgressPhotoRepository.downloadObject(path, {timeout})`
  (`progress_photo_repository.dart`), null on any failure, never logs the path.
- Delete: `ProgressPhotoRepository.delete(id)` reads `userId` before its first await, reads the
  row's `storage_path`, deletes the row, calls `ProgressPhotoIndex.recordDeleted`, then
  `removeDeletedPhotoObject(path)`. `debugDeleteOverride` returns before all of it.
- Refresh: `_refreshIndexFor(owner)` reads at most 400 rows and calls
  `ProgressPhotoIndex.recordRefreshed(owner, rows, revisionAtStart)` (a `Future<bool>`).
- PR 1: `lib/core/services/progress_photo_files/progress_photo_file_sweep.dart`:
  `kProgressPhotoFilesDir`, `photoFileSweepFor`, `sweepProgressPhotoFiles` (keeps only a real
  directory named the lower-case live uid; inside it removes `.tmp` files older than 10
  minutes), `ProgressPhotoFileQueue.instance` (`run`, `pending`), the binder attached in
  `SupabaseService._doInitialize`.
- Files today: nothing in `lib/` writes under `<cache>/progress_photos` (grep
  `kProgressPhotoFilesDir`).

## 3. Design

### 3.1 The file store (core, no feature import)

`lib/core/services/progress_photo_files/progress_photo_file_store.dart`:

```dart
class ProgressPhotoFileStore {
  ProgressPhotoFileStore({root, queue, liveUid, hiveOwner, now});   // all injectable thunks
  static final instance = ...;  // production thunks: the same root, queue and live-uid reads as PR 1's attach
  Future<Uint8List?> read(String owner, String name);
  Future<void> write(String owner, String name, Uint8List bytes);
  Future<void> remove(String owner, String name);
  Future<void> prune(String owner, Set<String> keepNames);
}
bool progressPhotoFileNameOk(String name);   // pure
```

No method is named `log*`, `upsert*`, `complete*`, `delete*`, `_sync*`, `_restore*`.

- **Where:** `<application cache dir>/progress_photos/<owner>/<name>`. `owner` must match the
  UUID rule of PR 1 AND equal its own lower-case form; `name` must pass
  `progressPhotoFileNameOk`: not empty, at most 200 characters, only `[A-Za-z0-9._-]`, not `.`
  or `..`, not ending `.tmp`. Anything else: no file is touched (read gives null).
- **Who (the owner rule, section 10 item 5):** a call acts only while BOTH
  `hiveOwner() == owner` AND `liveUid() == owner`. Both thunks are guarded (`catch (_)` reads as
  "not the owner").
- **`write`** runs ON the queue: check the owner rule; create the owner directory; write
  `<name>.<n>.tmp` (`n` from a process counter), rename onto `<name>`; check the owner rule
  AGAIN and, if it fails, remove the file; then apply the cap (3.3). Any failure removes the
  temp file (best effort) and ends quietly: a write is never an error to the viewer. A second
  `write` of the same name simply replaces the file.
- **`read`** does NOT run on the queue (a long sweep must not hold a photo). It first waits
  for `queue.pending`, at most 2 s (`kProgressPhotoReadWait`). If the wait ran out it returns
  null. Otherwise: owner rule; read the file (missing or empty: null); owner rule again; set
  the file's modified time to now (best effort, unawaited, for the cap); return the bytes.
- **`remove`** runs on the queue: validates, removes `<owner>/<name>` if it is a file. It does
  NOT need the owner rule (removing a cached copy is always safe) but still validates owner
  and name, so it can only ever touch a file directly inside a UUID-named directory.
- **`prune`** runs on the queue: validates the owner; removes every FILE directly in the
  owner's directory whose name is not in `keepNames` and does not end `.tmp` (PR 1's sweep
  owns stale temp files; a fresh one is a live write).
- Every file-system call is `followLinks: false` where the API has it; a path that is not a
  plain file is never read.
- Failures: counted per process; the FIRST write failure of a process sends one sanitized
  `ErrorTelemetry.recordNonFatal(StateError('progress photo cache write failed'), null,
  reason: 'progress_photo_file_write', extra: {'thrown_type', 'os_error_code'})`, unawaited
  with a `catchError`; never a path, a name or a user id. Read, remove and prune failures are
  silent (the next sweep or write covers them).

### 3.2 The bytes source (profile)

`lib/features/profile/services/progress_photo_file_bytes.dart`:

```dart
class FileProgressPhotoBytes implements ProgressPhotoBytesSource {
  FileProgressPhotoBytes({store, download, currentOwner, capacity});
  // holds ONE MemoryProgressPhotoBytes whose `download` is _fileThenNetwork
}
```

- `load(owner, path)` = `_memory.load(owner, path)`. The memory source is used UNCHANGED: its
  path check, its Hive-owner checks before and after, its one-download-per-path and its
  `clear()` all stay in force.
- `_fileThenNetwork(path)` (called by the memory source only for a path that already passed
  `progressPhotoPathIsOwners`): split `owner/name`; `store.read(owner, name)`; on a hit return
  it. On a miss call the real `download(path)`; when it returns bytes,
  `unawaited(store.write(owner, name, bytes))` and return them. A read whose queue wait ran
  out is a miss that still writes (the write is queued behind whatever is pending).
- `evict(path)` = `_memory.evict(path)` + `unawaited(store.remove(owner, name))`. The viewer's
  RETRY evicts and then loads: the removal is queued first and the read waits for the queue,
  so the corrupt file is gone before the read (test).
- `clear()` = `_memory.clear()` and sets a flag so that a download finishing later queues no
  write (the store's own owner rule would refuse it as well).
- `progressPhotoBytesSourceProvider`: `kIsWeb` builds `MemoryProgressPhotoBytes` exactly as
  today; otherwise `FileProgressPhotoBytes(store: ProgressPhotoFileStore.instance)`. Same
  `ref.watch(authUserIdTokenProvider)`, same `onDispose(clear)`.

### 3.3 The cap

After each successful write: list the owner's directory (plain files, not `.tmp`); while it
holds more than `kProgressPhotoCacheMaxFiles` (300) files or more than
`kProgressPhotoCacheMaxBytes` (200 MB), remove the file with the OLDEST modified time, never
the one just written. One listing per write; a listing failure skips the cap.

### 3.4 A deleted photo; a photo deleted on another device

In `ProgressPhotoRepository` (direct calls into the core store; no hook registration):

- `delete`: right after the row delete succeeded and before `removeDeletedPhotoObject`, when
  `progressPhotoPathIsOwners(userId, path)`:
  `unawaited(ProgressPhotoFileStore.instance.remove(userId, name))`. Not gated on
  `recordDeleted`'s result (section 10 item 8). The "row already gone" branch has no path and
  is left to the prune.
- `_refreshIndexFor`: when `recordRefreshed` returned true, the row list is not empty AND it
  holds fewer than 400 rows (a full page may be truncated: no prune then):
  `unawaited(ProgressPhotoFileStore.instance.prune(owner, names))`, `names` = the object names
  of the rows whose `storage_path` passes `progressPhotoPathIsOwners(owner, ...)`.
  The owner is the one captured at the refresh's start. (Build check: `_indexOwnerFor(userId)`
  must be the full user id; if it is not, the prune takes the user id captured beside it.)
  A file written for a photo captured after the refresh's read began can be pruned once: a
  cache miss, downloaded again at the next open.
- Both are pure functions of their inputs for testing: `progressPhotoNamesOf(owner, rows)`.

### 3.5 No kill switch (a deliberate departure from the earlier plan)

The earlier plan had `migrationBox['disable_progress_photo_device_store']`, dev-only. It is
dropped: a release build has no dev panel, so the switch could never be flipped where it would
matter, and it would add a third input to PR 1's rule. What it guarded (a cache bug in a
release) is covered instead by: the cache is only ever a faster copy (every miss and every
failure falls through to today's network path, which is unchanged and still the web path); a
wrong or corrupt file is removed by the viewer's RETRY; PR 1 removes every file at sign-out.
The app is not in any store (root CLAUDE.md section 1). Root CLAUDE.md 4.6 lists payment,
sync, auth, AI prompt and the plan generator; this is none of them. Open point 1 asks the
reviewer to object if a hazard is left unguarded.

### 3.6 What is NOT in this PR

Writing the bytes at capture time (the photo is cached at its first open instead); thumbnails;
the Photos gallery (signed URLs, unchanged); the image picker's own temporary copies; any
change to PR 1's rule, sweep or binder; any change to `MemoryProgressPhotoBytes`.

## 4. Risks

| Risk | Cover |
|---|---|
| User B is shown user A's photo | Files live under the owner's UUID directory; the store's two-sided owner rule before and after a read; the memory source's own Hive-owner checks around `_fileThenNetwork`; PR 1 removes A's directory at the sign-out event. Tests in both layers. |
| A write lands after the sign-out sweep | Writes and sweeps share one queue; a write checks the owner rule when it RUNS and again after the rename. Test: a write queued, the live uid changes, the write runs: no file. |
| A corrupt file is served forever | RETRY evicts memory and the file, in queue order. Test. |
| A sweep holds a photo | `read` waits at most 2 s, then answers from the network. Test with a held queue. |
| The cache grows without bound | The cap after every write. Test with small injected limits. |
| A name escapes the directory | `progressPhotoFileNameOk` plus the UUID owner rule. Table test, `..`, separators, NUL, a long name. |
| A deleted photo stays on the phone | The delete call; the refresh prune; PR 1 at sign-out. |
| Offline start | `read` needs no network; the viewer's index is local. Test: a failing download with the file present returns the bytes. |
| Tests that run the real provider with no `path_provider` | The root thunk throws inside `read` / `write`: read is a miss, write ends quietly. The viewer tests override the source already. |

## 5. Tests

1. `test/contracts/progress_photo_file_store_test.dart` (real temp directories, injected thunks
   and queue):
   - name table; owner table (upper-case, non-UUID);
   - write then read returns the bytes; the file is at `<root>/<owner>/<name>`; no `.tmp` left;
   - write refused when the Hive owner differs, when the live uid differs, when either thunk
     throws; refused AFTER the rename when the live uid changes during the write (a hook
     between rename and re-check): no file left;
   - read refused for another owner; refused when the live uid changed while the file was
     being read (hook); a missing file, an empty file, a directory at the file's path: null;
   - read waits for a held queue and returns null after the bound (injected short bound); a
     queue released within the bound: the bytes;
   - read touches the modified time;
   - remove; remove of a missing file; remove with a bad name touches nothing;
   - prune keeps the named files and fresh `.tmp` files, removes the others, leaves other
     owners alone; an empty keep set removes all plain files (the caller guards emptiness);
   - the cap by count and by bytes: the oldest go, the one just written stays;
   - a write failure (root thunk throws; the directory path is a file): no throw, one report
     with no path / name / uid, a second failure sends none;
   - with PR 1's sweep on the same queue: a write for A queued before `sweep(all)`: the file is
     gone after both; queued after it with the live uid null: never written.
2. `test/contracts/progress_photo_file_bytes_test.dart`:
   - miss: one download, the bytes, a file afterwards; second source instance (a new token for
     the same user): NO download, the same bytes;
   - offline: the download throws, the file exists: the bytes;
   - a path of another owner: no read, no download (the memory rule, unchanged);
   - the Hive owner changes during the download: null, and no file;
   - `evict` then `load`: the file is removed first, one new download, the new bytes on disk;
   - `clear()` during a download: null and no file;
   - two `load`s of one path at once: one read, one download.
3. `test/contracts/progress_photo_bytes_owner_test.dart` (existing): unchanged and green.
4. Repository: `progressPhotoNamesOf` table; source pins (presence only) that `delete` calls
   the store's `remove` after the row delete and before `removeDeletedPhotoObject`, and that
   `_refreshIndexFor` prunes only under the three conditions.
5. Provider: `kIsWeb` false builds the file source, the source is cleared on a token change
   (extend the existing provider test); a source pin that the web branch builds the memory
   source.
6. `test/profile/photo_timeline_viewer_test.dart`: unchanged and green (it overrides the
   source).
7. SoT: concept `progress_photo_device_files` in `docs/sot_registry.yaml` (writer
   `ProgressPhotoFileStore.write`, readers `read` and PR 1's sweep), behavioural test path =
   file 1.

Mutations (each alone, applied by exact-count replace, sources restored and compared): either
side of the owner rule dropped at each of its four sites; the post-rename re-check dropped; the
name rule widened (`/` allowed; `..` allowed); the owner compared without the UUID rule; write
off the queue; read not waiting; the read bound ignored; evict without the file removal; the
removal after the load; the cap removing the newest; the cap off; prune removing the kept
names; prune on a full page; prune on an empty list; the delete call dropped; `clear` not
stopping a late write; the web branch building the file source; the report carrying the path.

## 6. Docs

`lib/core/services/CLAUDE.md` (the PR 1 row gains the writer), `lib/features/profile/CLAUDE.md`
(the bytes seam: file source on native), `docs/naming_conventions.md` (photo cache),
`docs/sot_registry.yaml`, the board, the artifact.

## 7. The earlier plan's section 10, item by item

1 attach point: PR 1, done. 2 `onError`: PR 1. 3 live uid, never the event: PR 1. 4 guarded
read: PR 1 and 3.1 here. 5 two-sided owner rule at pre-write, post-rename and before serving:
3.1. 6 no owner-edge subscription: PR 1. 7 one queue for writes, removals and sweeps; `load`
waits at most 2 s; the download is never on the queue: 3.1, 3.2 (differs in one point: a load
whose wait ran out still queues its write, which is safe because the write re-checks the owner
when it runs). 8 delete not gated on `recordDeleted`; prune guards: 3.4 (plus the full-page
guard). 9 seams and tests: section 5. 10 the switch: dropped, 3.5. 11 the sweep decides when
it runs: PR 1. 12 D3 readings: section 1. 13 delete account when `clearAllData` throws:
unchanged, stated in PR 1.

## 8. Open points for the reviewer

1. Is any hazard left unguarded by dropping the switch (3.5)?
2. Is there a path by which `_fileThenNetwork` can return user A's bytes to a caller showing
   user B, given the memory source's checks and the store's?
3. Does `read` outside the queue open a window the owner checks do not close?
4. Is `_indexOwnerFor(userId)` the full user id (3.4), and is the 400-row guard right?
5. Does any existing test or gate pin `progressPhotoBytesSourceProvider`'s body or
   `ProgressPhotoRepository.delete`'s statement order?
6. Is anything in section 3 untestable as described?

## 9. Review round 1 (verdict: NOT converged; 3 P1, 6 P2, 4 P3) and the binding changes

Round 1 confirmed section 2 line by line except one sentence (item 6 below), found no path by
which user B is given user A's bytes, and confirmed `_indexOwnerFor` returns the full user id
and that fewer than 400 rows is the complete set. Its findings, each binding; where sections
3 to 5 disagree, this section wins.

1. **(P1) An existing test breaks.** `test/contracts/progress_photo_bytes_owner_test.dart:196`
   and `:206` cast the provider's source to `MemoryProgressPhotoBytes`. Section 5 item 3 is
   withdrawn. The provider body becomes one call to a top-level
   `buildProgressPhotoBytesSource({bool isWeb = kIsWeb, bool enabled =
   kProgressPhotoDeviceCacheEnabled, ProgressPhotoFileStore? store})`; both sources expose
   `isClearedForTests` (the file source forwards its memory source's); that test is rewritten
   to assert through the getter, and gains cases: `isWeb: true` builds the memory source,
   `isWeb: false` the file source, `enabled: false` the memory source (behavioural, no
   `kIsWeb` pin needed).
2. **(P1) One root, not two.** `Future<Directory> progressPhotoFilesRoot()` is added next to
   `kProgressPhotoFilesDir` in `progress_photo_file_sweep.dart`; `SupabaseService
   ._attachProgressPhotoFileSweep` passes it as `root:` (replacing its inline closure) and
   `ProgressPhotoFileStore.instance` uses the same function. PR 1's source pin on the attach
   body is repointed (`root: progressPhotoFilesRoot`), a pin requires the store's production
   constructor to name the same function, and no other `getApplicationCacheDirectory()` call
   may sit beside `kProgressPhotoFilesDir` in `lib/`. Mutation: the store given its own path.
3. **(P1) The store is total, and its callers do not rely on it.** `read`, `write`, `remove`,
   `forget` and `prune` never throw synchronously and their futures never complete with an
   error (validation and thunks run inside a try; test: every thunk throwing, a root that is a
   file). Every fire-and-forget call site is
   `unawaited(Future<void>.sync(() => ...).catchError((Object _) {}))` (the
   `exercise_animation_view.dart:241` pattern), so a throw can neither reach `delete`'s catch
   (which would turn a successful delete into `false`) nor become an unhandled zone error.
   Test: `delete` returns true with a store whose `forget` throws (through a seam on the call).
4. **(P2) A late download must not bring a deleted photo's file back.** The store keeps a
   process-level set of forgotten `owner/name` (at most 1,000, oldest dropped). `forget(owner,
   name)` (used by `delete` only) adds the name and removes the file; `write` refuses a
   forgotten name; `remove` (used by `evict`, the RETRY path) does NOT add it, so a retry can
   write the file again. Object names carry their capture time, so a name is never reused.
   Test: forget, then a write of the same name: no file. Mutation: `write` ignoring the set.
5. **(P2) Stated residue:** a photo deleted on ANOTHER device, when it was the user's last
   photo (an empty row list never prunes), stays in this phone's cache until sign-out or the
   OS clears it. No screen can show it (the index has no row). The risk table's row reads so.
6. **(P2) Text corrected (3.4):** a capture or delete during a refresh bumps
   `ProgressPhotoIndex.revision`, so `recordRefreshed` returns false and NO prune runs
   (`progress_photo_index.dart`, `allowed: () => revision.value == revisionAtStart`). The
   "pruned once" race does not exist. Test: a revision bump during the read: no prune.
7. **(P2) Tests made specific.** Every assertion about the disk after a `load`, `evict` or
   `delete` first awaits the injected queue's `pending`. The evict-then-load case holds the
   queue with a paused task, calls `evict` then `load`, releases, and asserts the order
   (removal ran, then one read miss, then one download). `read`'s touch of the modified time
   is awaited inside `read` and wrapped in its own try / catch (a file removed meanwhile is
   not an error, and nothing is created). The post-rename re-check is tested through a direct
   hook between the rename and the re-check (through the real queue a later sweep would hide
   the mutant).
8. **(P2) No kill switch, said plainly.** A release bug in the owner rule would have no off
   switch short of a rebuild; that is accepted ONLY because the app is in no store (root
   CLAUDE.md section 1, founder 2026-10-17: every account is a testing account). The revert is
   one line: `const bool kProgressPhotoDeviceCacheEnabled = true` in the store file, read by
   `buildProgressPhotoBytesSource` (false builds today's memory source; files already written
   then stay until sign-out, which is what PR 1 guarantees anyway). It is a compile-time
   constant, not a runtime flag, so nothing is logged in `docs/ship_dark_pending_review.yaml`.
9. **(P2) SoT registry.** The concept `progress_photo_device_files` copies the field set of
   the existing no-Hive concept `exercise_media_delivery` (writer file and method with an
   in-bounds `line_range`, readers, `behavioral_test_path`), and the registry gates
   (`check_sot_registry_parity.dart`, `check_sot_behavioral_test_paths.dart`,
   `check_sot_registry_citations.dart`) are run on the draft before the B-pass.
10. **(P3) Web.** `delete`'s and the refresh's store calls sit behind `if (!kIsWeb)`, so
    "nothing changes on the web" is true in code.
11. **(P3) One constant.** The prune's full-page guard reads `ProgressPhotoIndex.maxRows`; a
    test fails if `_refreshIndexFor`'s `.limit(400)` and `maxRows` diverge. The prune adds no
    `.timeout(progressPhotoStorageCallTimeout)` (an existing test counts exactly two in that
    body), and the call in `delete` sits after the second `recordDeleted(` and contains
    neither `.delete()` nor `recordDeleted(` (`progress_photo_repository_index_wiring_test.dart`
    pins the order and the count).
12. **(P3) The cap is by bytes only** (200 MB); the file-count cap is dropped (a photo is a few
    MB; the byte cap binds first).
13. **(P3) Waiting writes are bounded.** At most 4 writes may be waiting on the queue; a
    further `write` is dropped (a hung file system must not pile photos up in memory). Test
    with a held queue.

## 10. Review round 2 (verdict: converged; no P0 / P1, 5 P2, 6 P3): the build follows this

Round 2 re-walked the privacy interleavings on the real sign-out order (`clearAllData`, the
Hive wipe, `auth.signOut()` last: the Hive owner is null before the auth session ends) and
found none that gives user B user A's bytes or leaves A's file after A's sign-out. Binding,
and winning over sections 3 to 5 and 9 where they differ:

1. **Tier and mode.** Blast radius `account` (`lib/core/services/**`, `supabase_service.dart`);
   execution inline, one worktree (`weight-photo-device-cache`); B-pass and the record
   `docs/plan-reviews/weight-photo-device-cache.md` before the merge.
2. **Two repository-level functions carry the store calls** (the store is a parameter, default
   `ProgressPhotoFileStore.instance`), because `delete` cannot be driven in a unit test
   (`debugDeleteOverride` returns first; the rest needs a client):
   `forgetDeletedPhotoCopy(userId, path, {store})` and
   `pruneAfterRefresh(owner, rows, applied, {store})`. Each returns at once when
   `kIsWeb || !kProgressPhotoDeviceCacheEnabled`, validates, and wraps its one store call in
   `unawaited(Future<void>.sync(...).catchError((Object _) {}))`. They are tested
   behaviourally (a throwing store; a full page; an empty list; `applied == false`); `delete`
   and `_refreshIndexFor` call them (presence pins). The "revision bump during the read: no
   prune" case drives `_refreshIndexFor` through `debugIndexRowsOverride` with a
   `@visibleForTesting static` store override beside the file's other `debug*` seams. Section
   9 item 3's "delete returns true with a throwing store" becomes the function-level test.
3. **Existing pins to respect (each read before the edit):**
   - `signed_out_provider_rebuild_behavioral_test.dart:163` counts `authUserIdTokenProvider`
     mentions per lib file: `progress_photo_bytes.dart` must stay at 2 and the NEW file
     `progress_photo_file_bytes.dart` must not mention the token at all (the providers stay in
     `progress_photo_bytes.dart`; `buildProgressPhotoBytesSource` lives there too).
   - `progress_photo_capture_wiring_test.dart:53`: the repository must not import `dart:io`
     (it needs only `dart:async` for `unawaited`).
   - `progress_photo_repository_index_wiring_test.dart`: in `delete`, the first `.delete()`
     and exactly two `recordDeleted(`; in the refresh slice exactly two
     `.timeout(progressPhotoStorageCallTimeout)`, the literal `.limit(400)`, no
     `createSignedUrl`, the revision captured before `debugIndexRowsOverride`.
   - `test/sync/closeout_maintenance_test.dart`: the literal
     `await removeDeletedPhotoObject(path);` stays in `delete`.
   - `progress_photo_file_sweep_binder_test.dart`: the attach pins on
     `getApplicationCacheDirectory()` and `/$kProgressPhotoFilesDir` are repointed to
     `root: progressPhotoFilesRoot`; its "nothing else attaches" sweep bans the texts
     `progress_photo_file_sweep.dart`, `attachProgressPhotoFileSweep` and
     `ProgressPhotoFileSweepBinder` outside `lib/core/services/progress_photo_files/` and
     `supabase_service.dart`: the profile feature imports ONLY the store file; the store file
     may import the sweep file.
   - `supabase_service.dart` loses its now-unused `path_provider` (and, if unused, `dart:io`)
     import with the inline closure (an unused import is a `warning`, which aborts the push).
4. **`isClearedForTests` stays on the two concrete classes** (not on the interface, which the
   viewer test's `_Source` and the owner test's `_Recording` implement); the rewritten test
   reads it through a small type switch.
5. **Call-time guarantees (requirements, not test luck).** `remove`, `forget` (the set
   insertion included) and `write`'s enqueue happen synchronously in the call, before any
   await; `read` takes `queue.pending` synchronously; `_fileThenNetwork` calls `store.read`
   before its first await. `write` checks the forgotten set when it RUNS. Tests: queue held,
   `write`, `forget`, release: no file; `remove` then `write`: the file exists (the RETRY
   path); the evict-then-load order of section 9 item 7.
6. **More mutants and their tests.** `remove` also forgetting; the forgotten set dropping the
   NEWEST at its bound (test: 1,001 names, the first is writable again, the last is not); the
   touch removed from `read` (cap test: old modified times, read the oldest, overflow, the
   read file survives and the next oldest goes).
7. **The waiting-write bound, defined.** A counter of writes ENQUEUED AND NOT YET FINISHED
   (the running one included); a `write` that finds it at 4 is dropped; the counter is
   decremented in a `finally`, so a failed or throwing write releases its slot. Tests: five
   writes behind a held queue leave four files; after four failing writes a fifth succeeds.
8. **Text settled by section 9 item 12:** the cap is by bytes only; section 3.3 and the tests
   and mutations that say "by count" are read as "by bytes"; the mutation is "the cap off" and
   "the cap removing the newest".
9. **The one-line revert disables every store call:** `forgetDeletedPhotoCopy` and
   `pruneAfterRefresh` return at once when the constant is false (item 2), and the provider
   builds the memory source.
10. **SoT registry.** Fields as `exercise_media_delivery`: `concept`, `domain`,
    `behavioral_test_path`, `contract_test_path`, `description`, `writers` and `readers`
    (`file`, `line_range`, `method`). The parity gate reads the FIRST identifier of `method:`,
    so the writer is `method: write` with a range that holds the method (or the class name
    with a range that holds the class line). Ranges are computed after the last edit of the
    sweep file (adding `progressPhotoFilesRoot` shifts it) and the cites of
    `supabase_service.dart` are re-mapped through the diff hunks. No catch in the store is
    `debugPrint`-only. `check_naming_audit.dart` and the three registry gates run on the draft.
11. **A hung file-system call (accepted, stated).** A file call that never returns inside a
    queued task would hold the one queue, PR 1's sweep included. Reads are bounded (2 s);
    each `write` task as a whole is bounded by `.timeout(kProgressPhotoWriteTimeout)` (30 s),
    after which the chain moves on (the temp file is left for PR 1's 10-minute rule); the
    sweep itself is not bounded (it is PR 1's, unchanged).

## 11. Build record (2026-12-06)

Built as sections 9 and 10 say, on `main` after PR 453. Files: the store
`lib/core/services/progress_photo_files/progress_photo_file_store.dart`; the phone's source and
the two repository calls in `lib/features/profile/services/progress_photo_file_bytes.dart`;
`buildProgressPhotoBytesSource` in `progress_photo_bytes.dart`; `progressPhotoFilesRoot()` and
`progressPhotoOwnerDirOk` in the sweep file; `SupabaseService` passes the root function. Tests:
`test/contracts/progress_photo_file_store_test.dart` (28),
`test/contracts/progress_photo_file_bytes_test.dart` (23), the rewritten provider case in
`progress_photo_bytes_owner_test.dart`, the repointed root pin in
`progress_photo_file_sweep_binder_test.dart`. SoT concept `progress_photo_device_files`.

Differences from the plan, stated:

- The two repository functions and `progressPhotoNamesOf` live in
  `progress_photo_file_bytes.dart` (no third file).
- Besides the file itself, an owner DIRECTORY that is a link is never read or written through
  (the sweep would remove it at the next auth event anyway).
- A write also refuses empty bytes. The write-failure report skips `MissingPluginException`
  (a unit test with no `path_provider`), as PR 1's root report does.
- After the rename only the OWNER rule is checked again. A check of the forgotten set there was
  built and then removed: its mutant stayed green because `forget` always queues its own removal
  behind the running write, so the check could never change the outcome.

Mutations (script kept outside the tree; each applied alone by an exact-count replace, sources
restored and compared with backups): 58 run, 55 red, none a compile error. Not red (3):

- the forgotten set not re-checked after the rename: the redundant check above, now removed;
- `read`'s FIRST owner check dropped: the second check (after the bytes are read) refuses the
  same calls; the first only saves a file read;
- `read` taking the queue's pending work after an await instead of before: what must hold is
  that a removal queued BEFORE the read is waited for, and it still is; the test for that
  order (RETRY with a held queue) is red for "read does not wait" and for "evict keeps the
  file".

B-pass (`docs/reviews/f9a9881c0-review.md`, 5 P3; the reviewer's nine mutations: eight red, one
green = its finding 4):

- A write that outlives its 30 s limit is not cancelled, so a `forget` queued behind it can run
  (and find nothing) before the rename. The forgotten set IS therefore checked again after the
  rename: the "redundant" removal above was wrong for that case. Test with a stalled write
  (seam `debugBeforeWriteForTests`); the check removed again: 1 red.
- A photo found already gone on the server (deleted on another device) now has its cached copy
  forgotten too, with the path read from the local index before the index row is removed
  (`indexedPhotoPathOf`); the call dropped: 1 red.
- `prune` leaving a link alone is now pinned (the skip removed: 1 red).
- Stated in the docs row: the forgotten names live for one app run (the newest 1,000); a photo
  whose object name is not plain is never cached.
- Accepted: every write lists the user's directory once for the cap; a read that waits more
  than 2 s downloads again.

