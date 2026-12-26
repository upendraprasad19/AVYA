# Plan: drop READ_MEDIA_IMAGES (Play photo/video permission policy)

Batch `media-permission`, 2026-12-16. Blast radius: account (`android/**`, `docs/blast_radius.yaml`).
Founder approved "yes, build +53" after the explanation in chat.

## Problem
Play Console pre-review check on 1.0.0+52: "Use alternative system pickers for photos / videos"
(READ_MEDIA_IMAGES / READ_MEDIA_VIDEO). One-time or infrequent photo access does not qualify.

## Ground truth (verify, do not trust)
- Writer: `android/app/src/main/AndroidManifest.xml:5` declares `READ_MEDIA_IMAGES` (added in `bae46c2c2`,
  comment: gallery access for profile photo and banner upload). Lines 6-8 declare
  `READ_EXTERNAL_STORAGE` with `maxSdkVersion="32"`.
- Manifest merger report of the +52 build attributes `READ_MEDIA_IMAGES` to the app manifest only.
  `READ_MEDIA_VIDEO` is absent from the merged prod release manifest.
- Readers: every photo door in `lib/` uses `image_picker` `pickImage` (gallery or camera): profile avatar and
  banner (`profile_provider.dart`, `edit_profile_screen.dart`), progress photos and weight check-in
  (`progress_photo_repository.dart`, `progress_photos_screen.dart`, `photo_check_in_flow.dart`), meal scan,
  cart auditor, AI coach media picker. No `permission_handler`, `photo_manager`, MediaStore or
  save-to-gallery use.
- `image_picker_android` 0.8.13+14 (pubspec.lock) declares no storage/media permission; with
  `useAndroidPhotoPicker` unset it launches `ACTION_GET_CONTENT`, which grants access to the picked item only.
  CAMERA stays declared and unchanged.

## Change (revised after review #1)
1. Replace the `READ_MEDIA_IMAGES` declaration with two merger removals,
   `<uses-permission android:name="android.permission.READ_MEDIA_IMAGES" tools:node="remove"/>` and the same
   for `READ_MEDIA_VIDEO`, so no library can add either to the merged manifest. Add
   `xmlns:tools="http://schemas.android.com/tools"` to `<manifest>`. Keep `READ_EXTERNAL_STORAGE`
   (maxSdk 32, outside the policy check).
2. `profile_provider.dart:292` and `:376`: the cancelled outcome of avatar and banner upload carries
   "No image selected. Check gallery permissions in Settings.", shown as a snackbar on every cancel
   (`screens/profile/profile_content.dart` shows any non-empty message). No gallery permission exists to
   grant: drop the message so a cancel is silent.
3. New `test/contracts/android_media_permission_test.dart`, on the comment-stripped source manifest:
   every `uses-permission` naming `READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO` or
   `READ_MEDIA_VISUAL_USER_SELECTED` carries `tools:node="remove"`; the IMAGES and VIDEO removals exist; the
   `tools` namespace is declared; `CAMERA` stays. A second group pins that the two cancelled outcomes carry
   no message (source check: `pickImage` needs a platform channel). Mutations: drop `tools:node="remove"`,
   delete a removal, restore the message; each must redden.
4. Diagnose doc `docs/diagnoses/2026-12-16-play-photo-permission-<id>.md`.
5. After merge, a SEPARATE bare version-bump PR 1.0.0+52 -> +53 (OI-275 exemption), then
   `/build-apk --bundle --purchase-mode none --from-green` from `main`.
6. Post-build check: the merged prod release manifest of the +53 build has no `READ_MEDIA_` permission.
7. Play judges the active bundle on every track: +53 must replace +52 wherever +52 is active (founder).

## Not in scope
iOS (no `ios/` directory), switching to the Android photo picker UI, Play Console actions (founder).

## Not verified before release
No device run by the agent. Founder checks profile photo, banner, weight check-in and progress photo on the
internal-testing install of +53, including Android 13+.
