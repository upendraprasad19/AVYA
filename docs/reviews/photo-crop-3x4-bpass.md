---
reviewed_at: 2026-12-14T21:44:55+05:30
staged_against: 3c77c3a4b
branch: photo-crop-3x4
blast_radius: account
reviewer: claude-sonnet-via-skill (context-blind adversarial B-pass, self-initiated, §4.3)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, function_exception_swallow]
findings_count: 6
verdict: accepted
verdict_note: 0 P0/P1; two P2 fixed in this PR and mutation-proven; one nit fixed (cache residue on Android/iOS); three nits accepted with reasons
---

# B-pass: the 3:4 progress-photo crop and the cancelled-pick fix (PR 521, plan 2b)

This is a context-blind review of `git diff origin/main...HEAD` at
`3c77c3a4b`, with CI green on that head. The reviewer ran 17 mutants in a
`git archive` copy and never touched the worktree. 15 reddened at least one
test; M12 (png) and M13 (`maxWidth` 4096) survived (Finding 1); M17 aborted
on a compile error and was not counted.

## Finding 1 (P2, guard_without_its_mirror / writer_reader_drift): the plugin arguments were unpinned
- **file:line:** `lib/features/profile/services/photo_crop.dart` (`cropProgressPhoto`, the `cropImage(` call)
- **claim:** the test seam replaced the whole plugin call, so `compressFormat`,
  `compressQuality`, `maxWidth` and `maxHeight` were never observed. A png flip
  would upload PNG bytes under the `.jpg` path and `image/jpeg` content type
  that `kCroppedPhotoType` declares.
- **fix:** one `ProgressPhotoCropRequest` record (`progressPhotoCropRequest`)
  is built once; the seam receives it and the plugin call reads every argument
  from it. `photo_crop_test.dart` asserts the request (jpg, 92, 1536 x 2048,
  3:4, the picked path) against `kCroppedPhotoType`, and a presence pin
  requires the plugin call to take exactly the seven request fields.
- **mutation:** png in the request, `maxWidth: 4096`, and a literal
  `compressQuality: 100` at the call site each turn 1 test red.
- **status:** fixed

## Finding 2 (P2, function_exception_swallow mirror): a settings-build throw failed closed
- **file:line:** `photo_crop.dart` (`photoCropUiSettings` call before the `try`)
- **claim:** a throw while building the settings (root context, screen size,
  the web script probe) escaped to `capture`, which showed "Upload failed"
  and saved nothing, contrary to the fail-open rule.
- **fix:** the whole body sits inside the `try`; a throw there returns
  `PhotoCropUnavailable` (the photo uploads as picked). New test: a throwing
  `scriptPresent` gives unavailable and the plugin is never called.
- **mutation:** moving the `try` below the settings switch turns 1 test red.
- **status:** fixed

## Finding 3 (nit): the crop-cancel branch inside `capture` is presence-pinned
- **claim:** only the source pin catches dropping `onPickCancelled` in the
  crop-cancel branch.
- **triage:** accepted. `capture` past its override needs a live
  `ImagePicker` and a signed-in Supabase client; the branch's decision is the
  pure `resolveCroppedUpload` (behaviour-tested, M3/M4/M5 red) and the flow's
  `pickCancelled -> cancelled` mapping is behaviour-tested. The reviewer read
  the chain and found it correct. The profile CLAUDE.md row says so.
- **status:** accepted (presence-only, reason recorded)

## Finding 4 (nit): the cropped body photo stayed in the app cache
- **fix:** on Android and iOS the crop output file is deleted after its bytes
  are read (`deleteCropOutput` in `photo_crop_script_stub.dart`, best effort);
  the web result is an in-memory blob URL (no file). The confirmed-crop test
  asserts the file is gone; removing the call turns it red.
- **status:** fixed

## Finding 5 (nit): two lossy JPEG passes (picker 85, crop 92)
- **triage:** accepted; the picker's resize keeps the crop input small and the
  quality loss is not visible at 1536 x 2048.
- **status:** accepted

## Finding 6 (nit): relative import order
- **triage:** accepted; analyze is clean and the imports follow rule 15.
- **status:** accepted

## Tuning entry
- **2026-12-14** - blast-radius account - 6 findings; 0 false_alarm; tuning: a test seam that replaces a whole plugin call hides the call's arguments; route the arguments through one value the seam receives and pin the call site to it.
