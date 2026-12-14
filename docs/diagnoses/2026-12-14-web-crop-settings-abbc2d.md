---
bug_id: abbc2d
date: 2026-12-14
batch: photo-crop PR 2a (founder observation 2026-12-14, "no option of cropping" on a check-in photo; this web bug was found while investigating it)
status: fixed
tier: m_fix
blast_radius: feature
related_bugs: []
recurrence: "Not a recurrence. No diagnose-doc, OI or memory mentions the image cropper (grep 'crop' over docs/diagnoses, docs/audit/open_issues.md and the memory index, 2026-12-14; the only hit is a 2026-05-11 dependency bump). Not writer/reader drift: a platform-settings gap plus a dart:io read on the web."
symptom: |
  On the web app (app.icanbefitter.com), Profile > change profile picture or banner: after picking an image the crop never opens and the upload fails (UploadResult.error; profile_content.dart shows the error snackbar). Found by reading the plugin, not reported by a user: image_cropper_for_web 7.0.0 (lib/image_cropper_for_web.dart:65-75) throws 'must provide WebUiSettings to run on Web' when the uiSettings list has no WebUiSettings, and both calls passed only AndroidUiSettings. Two blockers behind it: Cropper.js was not loaded by web/index.html (the plugin requires window.Cropper), and the cropped result was read with dart:io File(cropped.path), which cannot open the web result (a blob URL).
concept: profile_image_url_display
sot_registry_entry: profile_image_url_display
writers:
  - { file: lib/features/profile/providers/profile_provider.dart, method_or_widget: "UserProfileNotifier.uploadAvatar: photoCropUiSettings then cropImage then cropped.readAsBytes then UserRepository.uploadImage", line: 271 }
  - { file: lib/features/profile/providers/profile_provider.dart, method_or_widget: "UserProfileNotifier.uploadBanner: same steps for the banner", line: 360 }
readers:
  - { file: lib/features/profile/screens/profile/profile_content.dart, method_or_widget: "avatar tap reads UploadOutcome (snackbar on a non-empty errorMessage)", line: 115 }
  - { file: lib/features/profile/screens/profile/profile_content.dart, method_or_widget: "banner tap reads UploadOutcome", line: 144 }
hive_key_prefix: not_applicable
hive_key_formula: "unchanged (profile avatar_url / banner_url written as before after a successful upload)"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/photo_crop_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not applicable: the change is in how the crop is configured and how its bytes are read; the upload path, user id check and Hive write are unchanged."
forbidden_patterns_checked:
  - { pattern: "import 'dart:io' in profile_provider.dart", absent: true, scope: "lib/features/profile/providers/profile_provider.dart" }
  - { pattern: "a cropImage( with a hand-written uiSettings list", absent: true, scope: "lib/" }
  - { pattern: "a CDN URL for the cropper in web/index.html", absent: true, scope: "web/index.html" }
proposed_fix: |
  One settings builder for every cropper, lib/features/profile/services/photo_crop.dart photoCropUiSettings: it answers a sealed PhotoCropSetup. Ready carries Android, iOS and Web settings; the web page is pushed on the ROOT navigator (rootNavigatorKey, lib/core/router/root_navigator_key.dart, the object AppRouter.navigatorKey points to; the builder must not import app_router.dart, which imports every screen: the first CI run of this PR reddened test/scripts/ci_sweep_scope_test.dart when profile_provider.dart's import closure grew by every screen's asset paths) with a box sized to the screen (photoCropWebSize: at most 500 wide, 16 px margins, height capped at screen - 200; the plugin's default 500 x 500 clips a phone). NoRoot (app tearing down) is a silent cancel. NoScript (on the web, window.Cropper missing) is an error with a generic message, because the plugin would otherwise strand the user on a page whose only exit cancels (it builds the cropper in a delayed future and swallows a crop error). The check is a conditional import (photo_crop_script_web.dart, globalContext.has('Cropper'); the stub answers true off the web). uploadAvatar / uploadBanner switch on the setup, keep today's titles ('Crop Photo', 'Crop Banner'), presets (square, ratio16x9) and qualities (92, 95; on the web the plugin ignores compressQuality and the canvas encodes at about 0.92), and read the crop with cropped.readAsBytes() (the plugin's own reader, which fetches the blob URL on the web); the dart:io import is gone. Cropper.js 1.6.2 (the version the plugin names) is VENDORED in web/vendor/cropperjs/ (MIT, LICENSE kept; sha512 of both files equals the cdnjs SRI values) and linked by web/index.html with a plain synchronous script before the async Flutter bootstrap.
regression_test_planned: |
  test/contracts/photo_crop_test.dart (behavioural under a pumped root navigator, plus presence pins): Ready holds exactly one Android, iOS and Web settings, the web context IS the root navigator's, the box is 358 x 358 (avatar) / 358 x 119 (banner) on a 390 x 844 phone, titles and presets as today; no root -> NoRoot; scriptPresent false -> NoScript; the photoCropWebSize table; every cropImage( in lib/ is preceded by photoCropUiSettings( and has no hand-written list; profile_provider.dart has no dart:io and no File(. test/contracts/web_index_cropper_test.dart: the vendored files exist and are the MIT 1.6.2 build; the script tag is synchronous and before flutter_bootstrap.js; the stylesheet is linked; no CDN URL.
mutation_proof: |
  Rule 21, seven mutants, each applied by an exact-match replace asserted to hit once and run against both test files (none counted when it failed only to compile): the WebUiSettings dropped from the builder (2 red); the web context taken from the root navigator's overlay instead of the root (1 red); the script pre-check removed (1 red); the script tag removed from index.html (1 red); the dart:io import and File(cropped.path) read restored (1 red; a first run without the import failed only to compile and was redone with it); a hand-written AndroidUiSettings list restored in uploadAvatar (1 red); NoRoot answered as NoScript (1 red). Every file restored and the tree diffed clean against the fixed state.
impact_analysis: |
  Client only. Android: the plugin merges each setting's toMap() and WebUiSettings.toMap() is empty, so the native crop gets the same settings as before (titles, colours, presets, lock) plus hideBottomControls false, which is already the default, and an explicit rectangle crop style for the banner (the default). The avatar circle is kept. iOS settings are built but there is no iOS app in this repo. Web: the crop opens as a page on the root navigator; the avatar is square there (the web plugin has no circle). Not verified by any test here: the real Cropper.js page in a browser (Safari on an iPhone, Android Chrome, desktop) and the native uCrop screen; those are the founder's device checks after the web deploy (a hard reload is needed so the new index.html is served).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "photo_crop.dart (builder, setup, script check), profile_provider.dart (both uploads), web/index.html + web/vendor/cropperjs; flutter analyze lib/features/profile clean of warnings; 10 tests green; seven mutants red." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "updateProfile({'avatar_url'|'banner_url'}) after a successful upload is unchanged (read in the diff)." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: verified, evidence: "UserRepository.uploadImage to the avatars / banners buckets at '<uid>/avatar.jpg' / '<uid>/banner.jpg' is unchanged; only the bytes' source changed." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: verified, evidence: "Cropper.js 1.6.2 files compared against the cdnjs SRI sha512 values (both equal); served same-origin, no third-party request at runtime." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# Web: the profile picture and banner crop could not run

`image_cropper_for_web` requires a `WebUiSettings` entry and Cropper.js on the
page; the app gave it neither, and then read the crop with `dart:io`, which
cannot open the web result. Every cropper now takes its settings from one
builder that always includes the web settings and checks that Cropper.js is
loaded; Cropper.js is bundled with the web app; the crop is read with the
plugin's own reader.
