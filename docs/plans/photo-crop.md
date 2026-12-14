# Progress photo crop + web crop fix (founder 2026-12-14)

Status: plan v7 (round 6, 2b: cancel tests inside the existing lapsed-flow group; seam statement placement; `var` wording; empty-pick block byte-identical). v6: Round 5: 2a CONVERGED; 2b 1 P1 — the Photos-screen cancel test needs a new seam `debugCaptureCancelled` (the existing `debugCaptureOverride` never calls `onPickCancelled`, and a fake repository cannot be injected). v5 was v4 + round 4: 1 P1 — the Photos screen shows `Upload failed — try again` for ANY null id, so a cancelled picker shows it TODAY (pre-existing bug, verified `progress_photos_screen.dart:207-211`) and a cancelled crop would too: fixed in 2b as its own `fix(profile)` commit; P2s — callers switch on the sealed setup, `noRoot` is silent, 2b-only test marks). v4 was v3 + round 3: 1 P1 — the capture order: the original read moves ABOVE `uploadStage = true`; P2s — a testable pre-check seam, a pure `photo_crop_result.dart`, no `…File(` identifier in capture, SoT gates per PR). v3 was v2 + round 2: 1 P1 — the reader-list test `progress_photos_not_exported_test.dart`; P2s — capture's pinned local names, a web pre-check for a missing Cropper.js, SoT ranges, a TWO-PR split, int sizes, today's Android presets and titles kept, web back gesture, device-check wording). v2 was v1 + round 1 (the crop resolves the ROOT navigator at crop time, never a caller's context; both test fakes and both pins named; web page size; no iOS app; docs and diagnose-doc listed). Founder approved in chat 2026-12-14 ("go with your
recommendations"): after picking a check-in or progress photo the user crops
it to a FIXED 3:4 portrait frame and can rotate it, on web (incl. iPhone Safari) and Android. There is no iOS app in this repo (no `ios/` directory, checked 2026-12-14): `IOSUiSettings` is still built (harmless) but nothing is claimed or device-checked for a native iOS crop.
Task board: https://claude.ai/artifact/XyRQrAHEa9GVQVi9rg3qP3
Execution mode: inline, one worktree (`photo-crop`), TWO PRs in order (round 2
finding 5: the web fix is a live bug that must not wait on the feature):
- **2a** branch `photo-crop` — `fix(profile): profile picture and banner crop
  work on the web` (+ diagnose-doc): `photo_crop.dart` with ONLY the settings
  builder and the Cropper.js check (Change 1a), the provider change (4), the
  vendored files + `index.html` (5), the tests marked 2a. Self-consistent on
  its own: its gates and source pins pass without 2b.
- **2b** branch `photo-crop-3x4` from `main` after 2a merges —
  `feat(profile): crop progress photos to 3:4`: Change 1b, 2, 3, 6 and the
  tests marked 2b.
Tier: M (lib/features/profile + web/index.html; not payment/auth/sync/schema/EF).

## Observations

1. Photo check-in (Home weight sheet) and the Photos screen upload the picked
   image as it is: no crop, no rotate.
2. (Found while investigating, bug) The profile picture and banner crop
   cannot work on the web app (app.icanbefitter.com).

## Writers / readers (file:line, measured 2026-12-14)

- Progress photo writer: `ProgressPhotoRepository.capture`
  (`lib/features/profile/repositories/progress_photo_repository.dart:351-444`):
  `ImagePicker().pickImage(2048, 2048, 85)` (:374-380) -> `xfile.readAsBytes()`
  (:388) -> `uploadBinary` (:396) -> row insert (:408). Content type from
  `progressPhotoContentType(xfile.name, xfile.mimeType)` (:387).
  Callers (both hold a `BuildContext`):
  - `ProgressPhotosScreen._capture` (`screens/progress_photos_screen.dart:188-197`);
  - `runPhotoCheckIn` (`services/photo_check_in_flow.dart:88`, capture at
    ~:116 through `deps.capture ?? repo.capture`; `PhotoCheckInDeps.capture`
    signature at :58-63).
  Readers of the uploaded object: the viewer and then-vs-now (`BoxFit.cover`),
  the Photos gallery; none depends on the aspect ratio.
- Avatar / banner writer: `UserProfileNotifier.uploadAvatar` / `uploadBanner`
  (`providers/profile_provider.dart:272-347`, `:351-~420`):
  `ImageCropper().cropImage(... uiSettings: [AndroidUiSettings(...)])`
  (:284, :363) then `File(cropped.path).readAsBytes()` (:311, :389,
  `dart:io` import :2). Callers `screens/profile/profile_content.dart:115,144`
  (they hold `context`).

## Root cause of the web bug (observation 2)

`image_cropper_for_web` 7.0.0 (`lib/image_cropper_for_web.dart:65-75`)
throws `'must provide WebUiSettings to run on Web'` when the `uiSettings`
list has no `WebUiSettings`; ours has only `AndroidUiSettings`, so on the web
`uploadAvatar` / `uploadBanner` always reach their `catch` and return
`UploadResult.error`. Two more web blockers behind it: Cropper.js is not
loaded (`web/index.html` has no cropper script/style; the plugin README §Web
requires them), and `File(cropped.path)` (`dart:io`) cannot open the web
result, which is a blob URL. Not a recurrence: no diagnose-doc, OI or memory
mentions the cropper (grep 2026-12-14; only a 2026-05-11 dependency bump).
Writer/reader drift: not this class (a platform-settings gap).

## Change

1. New `lib/features/profile/services/photo_crop.dart` (UI-aware: it builds
   plugin UI settings; the pure rule lives beside it and is tested alone):
   - `const CropAspectRatio kProgressPhotoCropRatio = CropAspectRatio(ratioX:
     3, ratioY: 4)`.
   - (2b) `sealed class PhotoCropResult`: `PhotoCropped(Uint8List bytes)`,
     `PhotoCropCancelled()`, `PhotoCropUnavailable(Object error)` — in
     `photo_crop_result.dart` (1b).
   - `typedef PhotoCropper = Future<PhotoCropResult> Function(XFile picked)`.
   - **Context (round 1 P1):** nothing captures a caller's context. At crop
     time `photoCropUiSettings(...)` reads `AppRouter.navigatorKey.currentContext`
     (`lib/core/router/app_router.dart:66`, the root navigator that already
     carries Razorpay's snackbars). The weight sheet may have been closed by
     SAVE during the pick (`photo_check_in_flow.dart:82-85`) and the Photos
     screen may have been left: the root navigator outlives both, and the web
     crop page is pushed on it, above any sheet. No root context (app tearing
     down) -> `PhotoCropCancelled` (nothing uploaded, nothing counted), never
     `Unavailable`. The notifier methods `uploadAvatar` / `uploadBanner` keep
     their signatures (no BuildContext into a notifier, round 1 P2 #6).
   - **(1a, PR 2a)** `PhotoCropSetup photoCropUiSettings({required
     String title, required bool lockRatio, bool circle = false, double ratio
     = 3 / 4, CropAspectRatioPreset? androidInitPreset})`:
     `PhotoCropSetup.noRoot` when there is no root context, `noScript` when
     the pre-check fails; else `ready` with Android (toolbar colours as
     today, `initAspectRatio: androidInitPreset` (today's avatar `square`,
     banner `ratio16x9` kept, round 2 P2 7), `lockAspectRatio`,
     `hideBottomControls: false` (already the default; kept explicit),
     `cropStyle: circle ? CropStyle.circle : CropStyle.rectangle`), iOS
     (`title`, `aspectRatioLockEnabled`, `resetAspectRatioEnabled: !lock`,
     `rotateButtonsHidden: false`, `cropStyle`), Web (`context`,
     `presentStyle: WebPresentStyle.page`, `viewwMode: WebViewMode.mode_1`,
     `dragMode: WebDragMode.move`, `rotatable: true`, `zoomable: true`,
     `size: CropperSize(width:, height:)` as INTS (round 2 P2 6) from the root
     `MediaQuery`: width `min(screenWidth - 32, 500).floor()`, height
     `(width / ratio).floor()` capped at `(screenHeight - 200).floor()` (the plugin's
     default 500x500 box clips a 360-390 px phone, `cropper_page.dart:84-88`),
     `translations: WebTranslations(title:, rotateLeftTooltip: 'Rotate left',
     rotateRightTooltip: 'Rotate right', cancelButton: 'Cancel', cropButton:
     'Done')` — the page shows only the title and tooltips; the page's exits
     are a back arrow and a check icon, round 2 nit 9).
   - **(1a) Web pre-check (round 2 P2 3):** on web, Cropper.js failing to load
     does NOT throw to the caller (the plugin builds the cropper inside a
     `Future.delayed`; `CropperPage._doCrop` swallows a crop error), so the
     user would be stuck on a page whose only exit cancels. A conditional
     import (`cropper_script_check.dart` stub `=> true`;
     `cropper_script_check_web.dart` `globalContext.has('Cropper')` via
     `dart:js_interop_unsafe`) is asked before the plugin: script absent ->
     the builder's callers get `PhotoCropUnavailable` (progress photo, fail
     open) / `UploadResult.error` with the generic message (avatar, banner).
     `photoCropScriptPresent()` is the one public name. **Seam (round 3
     P2):** `photoCropUiSettings` takes `{bool Function() scriptPresent =
     photoCropScriptPresent}` and returns a sealed `PhotoCropSetup`
     (`ready(settings)` / `noRoot` / `noScript`), so the VM test drives the
     no-script branch with `scriptPresent: () => false` and the "pre-check
     ignored" mutation reddens it. Callers map `noRoot` -> cancelled,
     `noScript` -> unavailable (progress photo) / `UploadResult.error`
     (avatar, banner). ONE builder for all three croppers, so the web settings can
     never be missing again. On web `cropStyle` and `compressQuality` are
     ignored by the plugin (a square avatar crop there, not a circle).
   - **(1b, PR 2b) Layering (round 3 P2):** `PhotoCropResult`, `PhotoCropper`
     and the pure `resolveCroppedUpload` live in
     `lib/features/profile/services/photo_crop_result.dart` (imports only
     `dart:typed_data` and `image_picker`'s `XFile`); the repository imports
     ONLY that file, never `photo_crop.dart` (so no plugin, router or
     BuildContext reaches the repository). `photo_crop.dart` keeps
     `kProgressPhotoCropRatio`, the settings builder and:
   - `Future<PhotoCropResult> cropProgressPhoto(XFile picked)` (a
     `PhotoCropper`): `noRoot` -> cancelled, `noScript` -> unavailable; `ImageCropper().cropImage(
     sourcePath: picked.path, aspectRatio: kProgressPhotoCropRatio,
     compressFormat: jpg, compressQuality: 92 (one re-encode on top of the
     picker's 85), maxWidth: 1536, maxHeight: 2048, uiSettings:)`; null ->
     cancelled; bytes via `CroppedFile.readAsBytes()` (web: the plugin's html
     `CroppedFile` reads the blob URL; a web `XFile.path` is a same-origin
     blob URL the cropper loads, `image_picker_for_web-3.1.1`
     `image_picker_for_web.dart:273`); any throw -> `PhotoCropUnavailable`
     plus a debug-only log.
   - Pure `resolveCroppedUpload({required PhotoCropResult result, required
     Uint8List originalBytes, required ({String ext, String mime})
     originalType})` -> `({Uint8List bytes, ({String ext, String mime})
     type})?`: cropped -> crop bytes as JPEG (`jpg`, `image/jpeg`);
     unavailable -> the ORIGINAL bytes and type (fail open: a broken cropper
     must never stop a photo from saving); cancelled -> null.
2. `ProgressPhotoRepository.capture` gains `PhotoCropper? crop` (null = today's
   behaviour). **Order (round 3 P1):** pick -> `xfile == null` block ->
   `var type = progressPhotoContentType(xfile.name, xfile.mimeType);` and
   `var bytes = await xfile.readAsBytes();` (MOVED up from after
   `uploadStage = true`, `progress_photo_repository.dart:385-388`) -> crop
   + resolve -> `uploadStage = true` -> upload. A read or crop failure now
   happens while `uploadStage` is false, so `isProgressPhotoProRefusal`
   (:58-81) never reads it as a refused upload: correct, nothing was
   uploaded. The :160-180 order pin (pick, `uploadStage = true`, upload,
   `uploadStage = false`, insert) does not pin the reads and stays true.
   When `crop != null`, run it; `resolveCroppedUpload` null -> `onPickCancelled`
   and return null (same as backing out of the picker: nothing uploaded, the
   free slot unspent since `ensureFreeSlotOpen` counts uploaded objects only);
   otherwise use its bytes and type for the path extension, content type and
   upload. `debugCaptureOverride` returns before any of this (unchanged).
   **Shape kept for the source pins (round 2 P2 2):** the original read stays
   `var bytes = await xfile.readAsBytes();` and
   `progressPhotoContentType(xfile.name, xfile.mimeType)` stays the source of
   `type`; the resolved upload REASSIGNS those same locals (`bytes`, `type`
   become `var`), so `contentType: type.mime` and the `progress_photo_capture_wiring_test.dart:52-61`
   pins stay true (the text `await xfile.readAsBytes()` and the
   `progressPhotoContentType(xfile.name, xfile.mimeType)` call stay, now
   assigned to `var` locals, never `final`). The empty-pick block stays
   byte-identical incl. indentation (`progress_photo_capture_wiring_test.dart:165`
   matches it exactly), and the repointed index-wiring test finds the
   empty-pick and crop calls from their anchors, never the bare first
   `indexOf`; no cropper type (`CroppedFile(`, `XFile(`) and no `File(`
   is written inside `capture`, and no identifier ending in `File(` at all
   (the crop runs through the `crop` parameter; the resolve is the pure
   top-level `resolveCroppedUpload`).
3. Callers pass `crop: cropProgressPhoto` (a top-level function; no context
   captured):
   - `ProgressPhotosScreen._capture` (`progress_photos_screen.dart:188-215`):
     ALSO passes `onPickCancelled: () => cancelled = true` and, when the id
     is null and `cancelled` is set, returns with NO snackbar (round 4 P1).
     Today `id == null` always shows `Upload failed — try again`
     (:207-211), which a cancelled PICKER already reaches: a pre-existing
     bug, fixed in 2b's first commit `fix(profile): backing out of the photo
     picker is not an upload failure` (diagnose-doc, regression test
     `test/contracts/progress_photos_cancel_no_failure_test.dart`, presence
     pin only). Seam (round 5 P1, placed per round 6): a new
     `@visibleForTesting static bool debugCaptureCancelled = false;` on
     `ProgressPhotoRepository`; in `capture`, as its OWN statement just before
     `if (override != null)` (:358-359): `if (debugCaptureCancelled) {
     onPickCancelled?.call(); return null; }`. The two behaviour tests go
     INSIDE the existing group `Progress screen: lapsed and refusal flows` of
     `test/contracts/progress_photos_lapsed_flow_test.dart` (round 6 P1: its
     `openAddAndPickGallery` :177, `makePro`, `_app`, `_Sub` are local to
     it): flag true -> no `Upload failed — try again` and the Add button
     usable again; flag false + override `(_, _) async => null` -> the
     snackbar (as :747 today); `debugCaptureCancelled = false` added to that
     group's tearDown (:143-153). The new file holds only the presence pin
     that `_capture` passes `onPickCancelled:`. Mutation: drop the
     `cancelled` check in `_capture`.
   - `runPhotoCheckIn`: `PhotoCheckInDeps` gains `PhotoCropper? crop`
     (default `cropProgressPhoto`); the `deps.capture` function type gains
     `PhotoCropper? crop`, and the flow passes `crop: deps.crop ??
     cropProgressPhoto`.
4. Avatar / banner (`profile_provider.dart`): each method first SWITCHES on
   `photoCropUiSettings(...)` (round 4 P2) and passes `ready.settings` as
   `cropImage`'s `uiSettings` — `photoCropUiSettings(title: 'Crop Photo', lockRatio: true,
   circle: true, ratio: 1, androidInitPreset: CropAspectRatioPreset.square)`
   / `(title: 'Crop Banner', lockRatio: true, ratio: 3, androidInitPreset:
   CropAspectRatioPreset.ratio16x9)` — today's titles and presets kept
   (round 2 P2 7); the title strings stay in `profile_provider.dart`, NOT in
   `ProgressPhotoCopy` (a profile picture is not a progress photo, round 2
   P1); `noRoot` -> `UploadOutcome(UploadResult.cancelled)` with NO
   `errorMessage` (`profile_content.dart:120,149` show a snackbar for any
   non-empty message, so a root-less teardown stays silent); `noScript` ->
   `UploadResult.error` (generic message); bytes via
   `cropped.readAsBytes()`; the `dart:io` import goes (its only uses are
   :311 and :389, round 1 checked). The avatar keeps quality 92, the banner 95.
5. `web/index.html`: Cropper.js 1.6.2 (the version the plugin README names)
   VENDORED into `web/vendor/cropperjs/` (`cropper.min.js`, `cropper.min.css`,
   `LICENSE`), linked in `<head>` with a plain synchronous `<script>` (no
   `defer`: `flutter_bootstrap.js` is async, round 1 P2 #8) and a stylesheet
   link. Served by `flutter build web` (copies `web/`; `scripts/vercel_build.sh:42`).
   Files fetched once from cdnjs; their sha256 recorded in the commit body.
6. (2b) Copy: the progress-photo crop title and tooltips in
   `ProgressPhotoCopy` (`cropTitle` 'Crop photo', rotate tooltips); plain
   words, no emoji (Wardroom brand check). `progress_photo_copy` is already a
   listed reader; `photo_crop.dart` reads `ProgressPhotoCopy`, so it is ADDED
   to `_readers` in `test/contracts/progress_photos_not_exported_test.dart`
   with its reason (round 2 P1). 2a's `photo_crop.dart` names no
   `ProgressPhoto*` symbol (checked by running that test in 2a).

## Not changed

Picker size and quality; the Android process-death recovery
(`ImageCropper.recoverImage`, `retrieveLostData`) — not used today by the
avatar flow either; a crop lost to process death uploads nothing, so no
saved state is lost and the user picks again (round 2 nit 13); the free weekly cap (a crop happens before the
upload, so a cancelled crop spends nothing), the viewer, the index, storage
paths (the extension follows the uploaded type), Android manifest
(`UCropActivity` already declared, `AndroidManifest.xml:87`).

## Tests (2a / 2b marks the PR)

- (2a + 2b) `test/contracts/photo_crop_test.dart` (pure + settings). 2a:
  the builder cases and the pre-check stub; 2b adds the
  `resolveCroppedUpload` table (cropped -> jpeg bytes; unavailable -> the
  original bytes and type; cancelled -> null); `photoCropUiSettings` under a
  pumped `MaterialApp(navigatorKey: AppRouter.navigatorKey)` holds exactly one
  `WebUiSettings` (context = the root context, size inside the screen, the
  translations, width and height are ints), one `AndroidUiSettings` (the
  init preset as asked), one `IOSUiSettings`, lock / circle / rotation as
  asked; with no root context it returns `noRoot`, with `scriptPresent: ()
  => false` it returns `noScript`. 2b ONLY: `cropProgressPhoto` answers
  `PhotoCropCancelled` (noRoot) / `PhotoCropUnavailable` (noScript) without
  calling the plugin; `kProgressPhotoCropRatio` is 3:4.
- (2b) `test/contracts/photo_check_in_flow_test.dart` (fakes updated: the
  `_Capture` typedef :21-26, the default capture :56-62 and the `base.capture`
  reuses :251/:280/:308 gain `PhotoCropper? crop`): the flow hands `capture`
  the injected crop; a crop that cancels makes the fake capture return null
  through `onPickCancelled` -> `PhotoCheckInOutcome.cancelled`.
- (2b) `test/home/weight_sheet_photo_check_in_test.dart:82-88`: the fake gains the
  parameter (compile fix, no behaviour change).
- (2b) `test/contracts/progress_photo_repository_index_wiring_test.dart:97-104`
  REPOINTED: `onPickCancelled?.call();` now appears THREE times (the test
  seam `debugCaptureCancelled`, the empty pick, the cancelled crop), each
  followed by `return null;`; the empty-pick one after `if (xfile == null)
  {`, the crop one after the crop call and before `uploadStage = true`.
  PRESENCE-ONLY for the real capture's crop-cancel branch (round 5 P2):
  `capture` past the override needs a live picker and Supabase, so no
  widget test reaches it; the behaviour is pinned by the pure
  `resolveCroppedUpload` table (cancelled -> null) plus this order pin.
  Stated so in the diagnose / registry notes (rule 21).
- `test/contracts/progress_photo_capture_wiring_test.dart` (presence; the
  :52-61 shape pins and the :160-180 order pin kept green and extended).
  2a: `profile_provider.dart` has no `dart:io` import and no `File(`; every
  `cropImage(` in `lib/` is preceded, in the same method body, by a
  `photoCropUiSettings(` call (a call-order pin, not an argument-text match). 2b: pick -> crop ->
  `uploadStage = true` -> `uploadBinary`; the content type and path extension
  come from the resolved upload; the Photos screen passes `cropProgressPhoto`
  (the `lib/` scan means a fourth cropper that forgets the web settings
  fails).
- (2a, 2b re-run) `test/contracts/progress_photos_not_exported_test.dart`
  green (2b adds the `photo_crop.dart` reader row).
- (2a) `test/contracts/web_index_cropper_test.dart` (in `test/contracts/`, which
  CI runs; no new test directory): `web/index.html` links the vendored script
  (no `defer`/`async`) and style; both files exist and are non-empty; no CDN
  URL for cropper in the file.
- Mutations (rule 21), each applied once and counted. 2a: drop
  `WebUiSettings` from the builder; read a non-root context (e.g. the
  context of a pumped child instead of `navigatorKey.currentContext`, the
  test asserts identity with the root navigator's context); pre-check
  ignored; remove the vendored script tag; keep `File(`. 2b: upload the
  original on `PhotoCropped`; treat `unavailable` as cancel; run the crop
  after `uploadStage = true`.

## Docs and process

- Commit 1 `fix(profile): profile picture and banner crop work on the web`
  with `closes-diagnose: <new id>` and `docs/diagnoses/2026-12-14-web-crop-
  settings-<id>.md` (full template: symptom, writer/reader, root cause,
  `touched_layers_checked`, the mutation run; grep the id first).
- PR 2b commit 1 `fix(profile): backing out of the photo picker is not an
  upload failure` (+ its diagnose-doc, `closes-diagnose:`); commit 2
  `feat(profile): crop progress photos to 3:4`.
- `docs/sot_registry.yaml`: every `line_range` / `line` cite of a diffed
  file (`profile_provider.dart` entries incl. `profile_image_url_display`
  270-425, `progress_photo_repository.dart` :1621 and the second entry,
  `progress_photos_screen.dart` :1658) recomputed from anchors through the
  `git diff -U0` hunks, in each PR (round 2 P2 4), and the
  `check_sot_registry_*` gates run in each PR's gate loop (round 3 P2).
- Release errors (rule 17): new branches return a generic message, never
  `e.toString()`; the debug log keeps the detail. On web the plugin ignores
  `compressQuality` (canvas `toBlob` default ~0.92): written in the
  diagnose-doc.
- Import graph (round 2 nit 10): `photo_crop.dart` reads only
  `AppRouter.navigatorKey`; accepted (Dart allows the cycle; the key is a
  plain static).
- `lib/features/profile/CLAUDE.md`: the Progress photos row (capture: crop
  step) and the Photos screen / check-in bullets (:26, :48) mention the crop;
  a line for `services/photo_crop.dart` (the one settings builder; root
  navigator; fail open).
- `docs/naming_conventions.md` (§4.7): **photo crop** (`PhotoCropper`,
  `PhotoCropResult`, `kProgressPhotoCropRatio`, `photoCropUiSettings`).
- Plan-review record only if the diff classifies at `account` or above
  (`blast_radius_from_diff.dart` on the real paths).

## Device checks owed (founder)

Web (iPhone Safari, Android Chrome, desktop Chrome): weight sheet ADD PHOTO
-> crop page with a 3:4 frame that fits the screen, rotate, the check icon
-> photo saved cropped; the back arrow -> nothing saved and the week's free
slot still open, and on the Photos screen NO `Upload failed` snackbar
(also after backing out of the picker itself); tap SAVE during the pick -> the crop page still opens;
browser back / Safari edge-swipe during the crop (decided: acceptable — the
upload does not depend on the screen under the page; after the check icon
the app may show the screen the gesture went to; the check records what
happens); a HARD RELOAD first so the new `index.html` with the script is
served (round 2 nit 12); profile picture
(square on web) and banner crop on the web. Android APK: the same three
croppers (uCrop), rotate visible, the avatar circle.

## Out of scope

Ghost overlay of the last photo when taking a new one (research item, not
asked); re-cropping a saved photo.
