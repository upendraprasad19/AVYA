# Weight photo timeline, slice 1: weekly photo check-in on the weight sheet

Programme board: `docs/plans/weight-photo-timeline.md` (decisions D1-D18). This slice covers D4-D6
(D1, D2 hold because the server is untouched). Branch / worktree `weight-photo-timeline`.

- **Scope cut in revision 3 (root CLAUDE.md 4.12.1):** the device image cache (D3) is NOT in this
  slice. Two review rounds in a row found new material defects in it (section 10), and it has no
  user-visible value before the slice 2 viewer exists (the Photos gallery cannot open offline at
  all: it needs a row read and signed URLs first). It is now board slice 1b, planned together with
  its reader in slice 2. Nothing in this slice touches `lib/features/auth`, `pubspec.yaml`,
  `migrationBox` or the Photos screen.
- Tier: **M** (touches `lib/features/home`, `lib/features/profile`, `lib/core`). Blast radius
  measured on the touched paths: `account`. Full pipeline: plan review, gate loop + CI, B-pass,
  plan-review record.
- Execution mode: **inline** (one session, one worktree), decided at start.
- Not a bug fix: no diagnose doc. New writer / reader contract: one SoT registry entry (section 7).
- No migration, no Edge Function, no server change. The server rule (migration 193) is untouched.

## 1. What the user gets

1. The weight sheet (Home > log weight) shows one extra row, between the weight input and SAVE:
   - **Open** (no photo held in this IST week): `THIS WEEK'S PHOTO CHECK-IN` + button `ADD PHOTO`.
   - **Done** (a photo held in this IST week): `THIS WEEK'S PHOTO CHECK-IN DONE` with a tick.
     A PRO user also sees the link `ADD ANOTHER PHOTO`. A free user sees no add control and no
     upgrade or PRO wording anywhere on this sheet, snackbars included (D4).
2. `ADD PHOTO` asks Camera / Gallery (the same two choices as the Photos screen), no angle question
   (D5), uploads through the existing repository, and the row turns to Done.
3. A photo added on Profile > Photos > Progress turns the row to Done too, and deleting this week's
   photo there reopens it (D6), because both doors write one local index.

## 2. Ground truth (file:line at base commit 68fe0e2f4; both review rounds confirmed the line refs)

- `lib/features/home/widgets/weight_log_sheet.dart`: a `ConsumerStatefulWidget`; the body is a bare
  `Column` with an AUTOFOCUSED `TextField` (line 198-223). `_weight` starts at `70.0` (line 28) and
  seeds `_controller` (line 44). `_loadLastWeightData` (line 51) replaces `_weight` with the last
  weigh-in, or the profile weight, when one exists; only then is `_lastWeight` non-null, and
  `_lastDate` is the last weigh-in's IST date key (null for a profile-only weight).
  `_showMeasurementsLink` is latched in `initState` (line 45-46); `_scrollIfLinked` (line 304)
  wraps the column in a scroll view only with the link. `_save` (line 90) awaits `logWeight`, then
  pops the sheet (line 107).
  `test/contracts/measurement_flag_off_identity_test.dart` (:485-500) requires the State's `build`
  to contain neither `ref.watch(` nor `ref.read(`, and `initState` to read the measurements flag
  before the prompt with `&&`. `test/contracts/health_read_service_test.dart:122` pins the line
  `weightEntriesOf(HiveService.instance.healthBox.toMap())` in the sheet.
- `lib/features/profile/repositories/progress_photo_repository.dart`: `capture` (line 328) picks,
  uploads bytes, inserts the row with `.select('id').single()` (line 380-388; only the id comes
  back), returns the id or null (a cancelled pick is also null, line 356), throws
  `ProgressPhotoProRequiredException` on the server's refusal; no tier decision. Its test seams
  (`debugCaptureOverride` etc.) return BEFORE the real body. `ensureFreeSlotOpen` (301) throws
  `PhotoQuotaException`. `listStrict` (515). `delete` (561). The header says there is no Hive
  mirror (240-246): this slice adds one.
  `test/contracts/progress_photo_capture_wiring_test.dart` pins: no `File(` and no `isPro(` inside
  `capture`; the tail of `capture` is sliced at its LAST `} catch (e) {` (so no new one may be
  added inside it); exactly one `debugPrint(` in the file (new code uses `_log`).
- Free weekly rule, client mirror: `progressPhotoWeekStartUtc` (repository line 160),
  `parseStorageInstant` (168).
- `HiveUserSession.currentOwnerFullId` is the Supabase uid of the open Hive session; null between
  sessions and during a wipe (the wipe clears it BEFORE its first close,
  `lib/core/services/CLAUDE.md` row OI-526 gap 1); unchanged by a same-owner reopen.
- A user-scoped provider MUST watch `authUserIdTokenProvider` and return its empty value on
  `'<anon>'` BEFORE reading a box (`auth_invalidation_provider.dart:19-27`,
  `lib/features/auth/CLAUDE.md`); `test/contracts/auth_invalidation_contract_test.dart` and
  `test/contracts/signed_out_provider_rebuild_behavioral_test.dart` (`_kTokenWatchSites`, the
  per-file mention count, plus a case per provider) pin it. Precedent with the same shape as this
  plan's provider: `day_swap_provider.dart:128-143` (token, `'<anon>'` return, then a
  `ValueNotifier` listener calling `ref.invalidateSelf()`, removed in `ref.onDispose`).
- `GuardedBox` throws `HiveOwnershipException` (an `Error`-class throw) on an owner mismatch; an
  uncaught one reaches `main.dart`'s zone handler. New box access catches `Object`.

## 3. Design

### 3.1 Local index of the user's photo rows (new)

`lib/features/profile/services/progress_photo_index.dart`, class `ProgressPhotoIndex` (static).

- Storage: `userBox['progress_photo_index']`, a `List` of maps, newest first, each
  `{id, storage_path, body_area, taken_at, weight_kg_at_time, created_at}` (the row's own column
  names; no signed URL). Access through `HiveService.instance.userBoxGuarded`. `userBox` is
  user-scoped: the sign-out wipe removes it. The index is a local copy of a cloud table: it is
  not pushed and not restored; `refreshIndex` refills it.
- **Owner rule (every writer):** the caller passes `ownerAtStart`, the value of
  `HiveUserSession.currentOwnerFullId` it captured BEFORE its first await. A writer writes only
  when `ownerAtStart != null` and it still equals `currentOwnerFullId`. Otherwise it does nothing
  (a wipe needs no extra clause: the owner is null for its whole duration). Every writer and
  `read()` catch `Object` and never throw. Each successful write bumps
  `ProgressPhotoIndex.revision` (`ValueNotifier<int>`); a refused write bumps nothing.
- Writers of the key (the registry names these three):
  1. `recordCaptured(ownerAtStart, row)`: put the row first (a row with the same id is replaced).
  2. `recordDeleted(ownerAtStart, id)`: remove the id.
  3. `recordRefreshed(ownerAtStart, rows, revisionAtStart)`: replace the whole list, but ONLY when
     `revision.value == revisionAtStart` (a local capture or delete that landed while the read was
     in flight wins; the next refresh picks the cloud up). A skipped refresh bumps nothing, so it
     cannot starve itself.
- Call sites (all in `ProgressPhotoRepository`, in the real bodies, after the seams' early
  returns). Each is ONE line calling a never-throwing helper, so `capture` gains no new
  `catch` block:
  - `capture`: `final owner = HiveUserSession.currentOwnerFullId;` next to the existing `userId`
    read (before the first await); after the insert returned a non-null id:
    `ProgressPhotoIndex.recordCaptured(owner, {...})` with `created_at` and `taken_at` both
    `progressPhotoTakenAtWire(takenAt)` (UTC with `Z`; the server's own `created_at` replaces it at
    the next refresh; both fall in the same IST week except within the upload's few seconds around
    Monday 00:00 IST, where the server's cap decides anyway).
  - `delete`: owner captured at the top; after the row delete succeeded: `recordDeleted(owner, id)`.
  - `refreshIndex()` (new): returns at once with no `currentUser` (inside try); captures owner and
    revision; reads `select('id, storage_path, body_area, taken_at, weight_kg_at_time,
    created_at')` ordered by `taken_at` desc with a literal `.limit(400)`; `recordRefreshed`.
    Whole body in `try { } catch (_) { }` logging through `_log` (Supabase not started, no network:
    the index is left alone). Single flight. Row read behind a `@visibleForTesting` seam
    `debugIndexRowsOverride`.
  - `listStrict` does NOT write the index (its 200-row page would truncate a longer one).
- Readers: `ProgressPhotoIndex.read()` (total: anything unreadable is an empty list) and the pure
  `photoHeldThisIstWeek(List rows, DateTime now)`: true when any row's `created_at`
  (`parseStorageInstant`, fallback `taken_at`) is at or after `progressPhotoWeekStartUtc(now)`.

### 3.2 Provider (new)

`lib/features/profile/providers/photo_check_in_provider.dart`: `photoCheckInProvider`, a
`NotifierProvider<PhotoCheckInNotifier, PhotoCheckInState>`. `build()`, in this order (the
`day_swap_provider.dart` shape):

1. `final token = ref.watch(authUserIdTokenProvider);`
2. `if (token == '<anon>') return const PhotoCheckInState(doneThisWeek: false, canAddMore: false);`
   (before any box read and before the listener is added).
3. `ref.watch(restoreCompletedTickProvider)`;
   `final isPro = ref.watch(subscriptionInfoProvider.select((s) => s.isPro));`
4. Add a listener on `ProgressPhotoIndex.revision` calling `ref.invalidateSelf()`; remove it in
   `ref.onDispose`.
5. Return `doneThisWeek: photoHeldThisIstWeek(ProgressPhotoIndex.read(), nowWall())`,
   `canAddMore: isPro`. `canAddMore` is DISPLAY only, the same kind of read as the Photos hub
   subtitle (`user_photos_screen.dart:40`); the tap always runs the server-verified gate (rule 19).

Added to `DayRolloverObserver._doRolloverWithRef`'s invalidation list (Monday 00:00 IST reopens
the slot), with its own pin in the rollover writer-to-reader test, and a case in
`signed_out_provider_rebuild_behavioral_test.dart` (`_cases()` and `_kTokenWatchSites`).

### 3.3 The add flow (new)

`lib/features/profile/services/photo_check_in_flow.dart`:
`Future<PhotoCheckInOutcome> runPhotoCheckIn(BuildContext context, {double? weightKg,
PhotoCheckInDeps deps = const PhotoCheckInDeps()})`; outcome enum
`{ added, cancelled, weeklyUsed, tryLater, failed }`.

`PhotoCheckInDeps` holds the calls the flow makes, defaulting to the real ones, so a test can
observe every argument (the repository's own seams drop `weightKgAtTime`): `gate`,
`ensureFreeSlotOpen`, `capture`, `verifyStillPro`, `paymentInFlight`, `refreshIndex`.

Steps (the Photos screen's decisions one for one; the screen is not touched):

1. `gate` = `SubscriptionService.instance.gateAndVerify(AppConstants.featureProgressPhotos, ...)`.
2. Free verdict: `ensureFreeSlotOpen()`; `PhotoQuotaException` -> `unawaited(refreshIndex())`
   (so the row can turn to Done when a row exists on the server) and `weeklyUsed`; nothing picked.
   PRO verdict: `unawaited(cleanupOrphanedStorage())`.
3. `context.mounted` false -> `cancelled`. Else the Camera / Gallery sheet; dismissed -> `cancelled`.
4. `capture(source, bodyArea: 'checkin', weightKgAtTime: weightKg, onPickCancelled: ...)`.
   - `capture` gains ONE optional named parameter `void Function()? onPickCancelled`, called at
     `if (xfile == null)` just before `return null`. Its return contract and the Photos screen's
     call are unchanged. The flow maps a cancelled pick to `cancelled`, any other null to `failed`.
   - id -> `added`.
   - `ProgressPhotoProRequiredException` -> payment in flight: `tryLater`; else a forced
     `verifyFromServer` (10 s, timeout = still PRO): not PRO -> `unawaited(refreshIndex())` and
     `weeklyUsed`; PRO -> `tryLater`.
5. After step 3 the flow no longer uses `context` (the sheet may have been closed by SAVE).

`bodyArea: 'checkin'` is a new label value; the gallery prints it in capitals (`CHECKIN`); the
storage path embeds it (`<uid>/<iso>_checkin.jpg`).

### 3.4 Weight sheet row

`lib/features/home/widgets/weight_photo_check_in_row.dart` (new `ConsumerStatefulWidget`), mounted
by `weight_log_sheet.dart` between the weight input row and SAVE as
`WeightPhotoCheckInRow(currentWeight: _photoWeight)`.

- The sheet's own `build` gains no `ref.watch` / `ref.read`; the row does its own watching.
- Presence is latched in the sheet's `initState`, AFTER the measurements latch and without `ref`:
  `_showPhotoCheckIn = !weightPhotoCheckInDisabled()` (a plain function in
  `lib/core/services/weight_photo_flags.dart` reading `configBox['disable_weight_photo_checkin']`;
  total; unreadable = enabled). `_scrollIfLinked` scrolls when the link OR the row is shown. With
  the switch set the sheet's tree is today's. Like the other `disable_*` switches in `configBox`,
  a sign-out resets it (stated in the nested CLAUDE.md).
- `initState` fires `unawaited(ProgressPhotoRepository.instance.refreshIndex())` when the row is
  shown (it returns at once with no signed-in user, which is also what every existing widget test
  of the sheet gets).
- `_photoWeight()` (the weight stamped on the photo): the parsed field text when it is 20-300 AND
  (the text differs from the seed text the sheet opened with OR `_lastDate` equals today's IST
  date key, `istDateStr(nowWall())`); otherwise null. So a photo is stamped only with a weight the
  user typed now or logged today: never the invented 70.0, never an old weigh-in carried forward.
- Inside the row: `ref.watch(photoCheckInProvider)` plus a local `_busy` flag. Open -> button;
  busy -> a 20 px spinner in the button's place and taps ignored; done -> the tick line, plus the
  `ADD ANOTHER PHOTO` link when `canAddMore`.
- Tap: capture `ScaffoldMessenger.of(context)` BEFORE the first await; `_busy = true`; run the
  flow; then, only `if (mounted)`, `_busy = false`; the snackbar goes through the CAPTURED
  messenger, so it shows even when SAVE closed the sheet during the upload. SAVE stays enabled
  while busy (the weight save and the photo upload are independent).
- Test injection: `@visibleForTesting static PhotoCheckInDeps? debugDepsForTests` on the row; the
  tap passes `debugDepsForTests ?? const PhotoCheckInDeps()`.
- Snackbars (new constants in `lib/core/copy/progress_photo_copy.dart`; no em dash; none of the
  words PRO / upgrade / unlock / subscribe, so `purchase_literal_inventory_test` counts stay):
  - `added`: `Photo check-in saved`.
  - `weeklyUsed`: `This week's photo is already in. Next one from Monday.`
  - `tryLater`: `Couldn't add the photo just now. Try again in a minute.`
  - `failed`: `Photo upload failed. Try again.`
  - `cancelled`: nothing.

## 4. What does not change

- Server: migration 193's triggers, the bucket, RLS. Free cap 1 per IST week, PRO uncapped.
- `ProgressPhotosScreen`: not edited at all (its grid keeps `Image.network`).
- `capture`'s return contract. It gains the optional `onPickCancelled`, one owner read and one
  index line. `delete` gains one owner read and one index line.
- The weight write path (`logWeight`), the measurements link, the target-refresh snackbar.
- Sign-out, `pubspec.yaml`, `migrationBox`: untouched.

## 5. Risks and how each is covered

| Risk | Cover |
|---|---|
| The row re-creates the autofocused field's subtree | Presence latched in `initState`; later changes happen inside the row. Widget test: the `TextField`'s State object is identical across open -> busy -> done. |
| Account A's check-in state shown to B | Token watch + `'<anon>'` return; `userBox` is user-scoped. Case in the signed-out rebuild test. |
| A read or capture started for A lands in B's box | `ownerAtStart` rule. Behavioural test with an owner swap between start and write. |
| A slow refresh erases a just-captured row | `revisionAtStart` rule. Behavioural test. |
| The sheet is closed (SAVE) during the upload | Captured messenger; `mounted` guards the `setState`; the flow stops using `context` after the source sheet. Widget test: SAVE mid-upload still shows `Photo check-in saved` and throws nothing. |
| An invented or stale weight stamped on the photo | `_photoWeight()` rule. Widget tests: no history + untouched -> null; history from an earlier day + untouched -> null; logged today + untouched -> that weight; typed -> typed. |
| Index says "open" while the server holds a photo | The tap runs `ensureFreeSlotOpen` and the server cap -> `weeklyUsed` + a refresh; `refreshIndex` on open usually corrects the row first. An orphan object with no row keeps the row Open until the existing sweep removes it (60 min, 2 for this device's own); accepted. |
| Index says "done" after a delete on another device | `refreshIndex` on open; until it lands a free user sees Done. Accepted: self-heals within one read. |
| A local `isPro` that is stale-true (lapsed) | The link shows, the tap ends in `weeklyUsed` through the gate. Flow test. |
| Picker over a bottom sheet with the keyboard up; keyboard reappearing after the camera | Device-check item; the row and field survive (test above). |
| `weightEntriesOf` or a sync domain mistaking the index for health data | The index is in `userBox` under one key holding a List. |
| D6 through the REAL `capture` / `delete` bodies cannot be driven in a unit test (they need the picker and Supabase) | Stated: the index helpers are tested behaviourally (test 1), their call sites by presence pins (test 6), and the device check adds a photo on Profile > Photos and watches the sheet row. |

## 6. Tests (all new unless marked)

Pure / behavioural (real Hive through the user-session helpers the existing contract tests use):
1. `test/contracts/progress_photo_index_writer_to_reader_test.dart`: `recordCaptured` -> `read`;
   same id replaces; `recordDeleted`; `recordRefreshed` replaces; revision changed -> refresh
   skipped and no bump; owner null / owner changed since start -> no write and no bump; corrupt
   value -> empty list; one bump per successful write.
2. `test/contracts/photo_held_this_ist_week_test.dart`: hand-written table: Sunday 23:59:59.999
   IST vs Monday 00:00:00.000 IST exactly, a row with only `taken_at`, unreadable dates, year end.
3. `test/contracts/photo_check_in_provider_behavioral_test.dart`: an index write flips the state
   with no manual invalidate; `'<anon>'` gives the empty state with a row seeded; restore tick
   rebuilds; the rollover list invalidates it (Monday reopen); `canAddMore` follows `isPro`.
4. `test/contracts/photo_check_in_flow_test.dart`: every outcome through `PhotoCheckInDeps` fakes:
   free open -> added (weight argument observed); free used -> weeklyUsed, capture never called,
   refresh called; PRO -> added with no slot check; refusal x {payment in flight, not PRO, still
   PRO}; null id -> failed; cancelled pick -> cancelled; source sheet dismissed -> cancelled;
   stale-true `isPro` lapsed user -> weeklyUsed.
5. `test/contracts/progress_photo_repository_index_wiring_test.dart`: PRESENCE pins on the real
   bodies (comment-stripped source): `capture` reads the owner before `pickImage`, calls
   `recordCaptured` after the insert, calls `onPickCancelled` before the null return; `delete`
   calls `recordDeleted` after the row delete; `listStrict` does not name the index; literal
   `.limit(400)`. BEHAVIOUR of `refreshIndex` through `debugIndexRowsOverride`: rows land in the
   index; single flight; a failed read keeps the index; a capture recorded mid-read survives.

Widget:
6. `test/home/weight_sheet_photo_check_in_test.dart` (through `debugDepsForTests` with a
   controllable capture future): open shows the button; free done shows no control and none of
   `PRO`, `GO PRO`, `Upgrade` in the whole sheet; PRO done shows the link; busy ignores a second
   tap (ONE source sheet); the field's State survives; the kill switch gives the tree without the
   row and without a scroll view; the four `_photoWeight` cases; SAVE mid-upload.

Existing tests that pump the sheet or pin these files (run every one; repoint, never loosen):
- `test/home/weight_sheet_measurements_link_test.dart`: its "no scroll view" cases (:201-229) and
  geometry cases (:432-500) are about the measurements link alone, so they set the kill switch;
  the control case that needs the weight row to overflow under the test font is kept overflowing.
- `test/contracts/measurement_flag_off_identity_test.dart` (the sheet's flag-OFF cases set the
  kill switch; the source pins at :485-500 hold by design).
- `test/home/weight_sheet_target_snackbar_test.dart`, `test/home/weight_last_readers_test.dart`,
  `test/contracts/weight_log_invalidation_awaitable_test.dart`,
  `test/contracts/health_read_service_test.dart` (run and confirm).
- `test/contracts/progress_photo_capture_wiring_test.dart`, `progress_photo_free_slot_test.dart`,
  `progress_photo_client_rules_test.dart`, `test/sync/closeout_maintenance_test.dart`,
  `progress_photos_screen_gate_test.dart`, `progress_photos_lapsed_flow_test.dart`,
  `progress_photos_free_flow_test.dart` (run and confirm; the screen is not edited).
- `test/contracts/purchase_literal_inventory_test.dart`, `auth_invalidation_contract_test.dart`,
  `signed_out_provider_rebuild_behavioral_test.dart` (new case + count),
  `day_rollover_provider_invalidation_*` (new pin), `test/scripts/check_hive_first_pattern_lib_test.dart`.

Mutation (rule 21), one each, recorded in the PR body with the number of tests that reddened:
(a) `photoHeldThisIstWeek` `>=` -> `>`; (b) drop the owner-changed clause; (c) drop the revision
bump; (d) drop the `revisionAtStart` check; (e) make the free path skip `ensureFreeSlotOpen`;
(f) show the link for a non-PRO done state; (g) `_photoWeight` returns the seed for an untouched
field; (h) drop the `'<anon>'` return.

## 7. Docs in the same PR

- `docs/sot_registry.yaml`: concept `progress_photo_index` (writers `recordCaptured`,
  `recordDeleted`, `recordRefreshed` in `progress_photo_index.dart`; reader `photoCheckInProvider`;
  `behavioral_test_path:` test 1 and `behavioral_test_path_provider:` test 3; identifiers only in
  citations; no `reader_manifest_complete` / `key_prefix` (an exact key)).
- `lib/features/profile/CLAUDE.md` (the index, the flow, the repository header's "no Hive mirror"
  sentence), `lib/features/home/CLAUDE.md` (the row, its latch, and the rewritten "without the
  link the tree is today's" sentence: true only with the kill switch).
- `docs/naming_conventions.md`: glossary term "photo check-in"; keys `progress_photo_index`
  (userBox), `disable_weight_photo_checkin` (configBox).
- `docs/plan-reviews/weight-photo-timeline.md` (the record) and the programme board's rows.

## 8. Build order

1. Index + pure week rule + tests 1, 2.
2. Repository wiring (`capture`, `delete`, `refreshIndex`, `onPickCancelled`) + test 5.
3. Provider + rollover list + test 3 + the signed-out rebuild case.
4. Flow + copy constants + test 4.
5. Sheet row + kill switch + test 6; run and repoint the existing sheet tests.
6. Docs, registry, gate loop, whole-project analyze, PR, CI, B-pass.

## 9. Open points for round 3

1. Anything round 2's fixes or the scope cut introduced that is wrong or left dangling (a
   reference to the removed cache anywhere in sections 1-8).
2. `_photoWeight()`: is `_lastDate` reliably the IST date key of the last weigh-in in the form
   `istDateStr` produces (`weightEntriesOf(...).last.date`)?

## 10. Review history

**Round 1 (2026-12-06, not converged, 6 P1).** Folded in: provider watches the auth token;
`ownerAtStart` in every index writer; index writes as separately tested functions; the flow's
injectable deps; `_photoWeight()` (no invented 70.0); captured messenger and `mounted` guard;
`revisionAtStart`; `listStrict` no longer writes the index; `onPickCancelled`; the sheet's own
neutral sentences (the Photos screen's sentences stay put). Its cache findings (stamp in a box
that sign-out clears, clear hooked to a function account-delete never calls, full-size not
thumbnails) were fixed in revision 2 and then superseded by the scope cut.

**Round 2 (2026-12-06, not converged, 3 P1).**
- P1-1 `flutter_cache_manager` 3.4.1 `emptyCache()` removes its records but not the files
  (`cache_store.dart`: it deletes `io.File(relativePath)` where the path is a bare `<uuid>.<ext>`),
  so "emptied on sign-out" was false on disk; P1-2 the gallery cannot open offline at all;
  P2-5 the owner-stamp helper had no failure direction, timeout or pinned call sites; P2-9 the
  lock file. **All four belong to the cache: removed from this slice (board slice 1b).** Carried
  to 1b's plan as inputs: delete the directory itself, own the file store, decide thumbnails,
  design the offline read path with the viewer, and clear the default image cache question
  (avatars, coach images are never cleared at sign-out today).
- P1-3 the `'<anon>'` early return and the `_kTokenWatchSites` case: section 3.2 and 6.
- P2-4 dead wipe-flag clause: dropped (3.1). P2-6 stale weight: `_photoWeight()` now needs a typed
  value or a weigh-in logged today (3.4). P2-7 `created_at` built from `takenAt`, no new catch in
  `capture` (3.1). P2-8 `debugDepsForTests`, and the D6 proof limits stated (3.4, 5). P2-10 two
  registry keys (7). P2-11 the test list (6). P3: catch `Object`; refresh after `weeklyUsed`.

## 11. Round 3 (2026-12-06, verdict: converged, no P0 / P1) and what the build takes from it

1. `progress_photo_capture_wiring_test.dart` pins the exact line `if (xfile == null) return null;`:
   it is REPOINTED to the block form and also asserts the callback sits before `return null;`.
2. `refreshIndex`'s single flight is keyed by `ownerAtStart` and cleared in `finally` (an account
   switch never gets the previous account's in-flight read). Test with an owner swap.
3. The latch gets its own test (flip `disable_weight_photo_checkin` AFTER the sheet opened: the
   tree does not change) and mutation (i): read the switch in `build`.
4. `_photoWeight` uses `istTodayStr()`; its tests seed `healthBox` directly with that key. The
   seed text is kept in a field when `_controller` is built.
5. `refreshIndex` filters `.eq('user_id', userId)` and, like `capture` and `delete`, writes only
   when `userId == ownerAtStart`. The row-read seam sits AFTER the owner and revision capture.
6. `delete` also calls `recordDeleted` when the row is already gone (deleted on another device).
7. The flow fires `unawaited(refreshIndex())` on `failed` and `tryLater` too (an insert that
   committed but lost its answer).
8. The rollover pin is the exact statement `ref.invalidate(photoCheckInProvider);` plus a case in
   `day_rollover_provider_invalidation_behavioral_test.dart`.
9. `PhotoCheckInDeps` has nullable function fields resolved inside the flow (a const default
   cannot hold instance tear-offs). The row labels live in `progress_photo_copy.dart` too.
10. Stated on purpose: a typed but unsaved weight IS stamped on the photo (the user typed it now);
    SAVE during the gate's wait ends in a silent `cancelled`; the index holds the newest 400 rows
    and no signed URL; `WeightLogSheet` has a second door (`rest_day_sheet.dart:84`), in the
    device check; the owner-null-during-wipe fact depends on the teardown hardening switch being
    unset; the glossary entry says "photo check-in" is not the readiness check-in.
11. Not taken: a refresh throttle (single flight is enough at one read per sheet open).

## 12. Build notes (what the build changed against sections 3-6, and why)

1. **Messages are drawn inside the row, not as snackbars, while the sheet is open.** A snackbar
   belongs to the page's Scaffold, which sits BEHIND the modal weight sheet (and the keyboard):
   `weeklyUsed`, `tryLater` and `failed` would have been invisible. The row shows the line under
   its label; `added` shows nothing extra (the done state says it). The captured messenger is
   still used when the sheet is already closed. No review round caught this.
2. The index reads and writes `HiveService.instance.userBox` (the `DaySwapAllowance` precedent),
   not `userBoxGuarded`: the owner rule is checked explicitly in every writer, and the repository
   passes an owner only when it equals the signed-in user id (`_indexOwnerFor`).
3. `refreshIndex` has a second seam, `debugIndexUserIdOverride`, because a unit test has no
   Supabase user; in production the id is `currentUser?.id`.
4. `PhotoCheckInDeps` also carries `cleanupOrphans` and `pickSource`; a gate that dispatches no
   verdict ends in `failed`; any unexpected throw ends in `failed` (the flow never throws).
5. Mutations run (rule 21), each applied, confirmed by an exact-match replace, and the listed test
   files run: (a) week boundary `>=` -> `>`: 3 tests reddened; (b) owner-changed clause dropped: 1;
   (c) revision bump dropped: 4; (d) `revisionAtStart` check dropped: 2; (e) free path skips the
   slot check: 7; (f) add link shown for a non-paid done state: 2; (g) photo weight returns the
   prefill: 2; (h) `'<anon>'` return dropped: 1 (the provider test; the signed-out rebuild case
   stays green under it because its windows have Hive closed and the reader is total); (i) the
   kill switch read in `build` instead of latched: 1. None was a compile error.
