---
reviewed_at: 2026-12-14T19:30:35+05:30
staged_against: 3cc596236f4a
branch: photo-crop
blast_radius: feature
reviewer: claude-sonnet-via-skill (context-blind adversarial B-pass, self-initiated, §4.3)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, secrets_in_tree]
findings_count: 4
verdict: accepted
verdict_note: 0 P0/P1; the P2 (untested outcome mapping) fixed and mutation-proven in the same PR; nits addressed or accepted
---

# B-pass — web profile picture / banner crop (PR 517, plan 2a)

Context-blind review of `git diff origin/main...HEAD` at `3cc596236`, CI
green on that head.

## Finding 1 — P2 — the outcome mapping was not tested
- **file:line:** lib/features/profile/providers/profile_provider.dart (the `switch (setup)` in `uploadAvatar` / `uploadBanner`)
- **claim:** nothing pinned NoRoot -> silent cancel and NoScript -> error with the message; the reviewer swapped the two arms in a copy and no test reddened.
- **fix:** the mapping is ONE pure function `uploadOutcomeForCropSetup` (same file), called by both uploads; `test/contracts/photo_crop_test.dart` gains a behavioural table (NoRoot cancelled with no message, NoScript error with `kPhotoCropUnavailableMessage`, Ready null) and a presence pin that each upload asks it between the builder and the crop and returns the refusal before `cropImage(`. Mutants: the arms swapped (2 red); `return refusal;` dropped in `uploadAvatar` (1 red).
- **status:** fixed

## Finding 2 — nit — the NoScript wording after "Upload failed: "
- `profile_content.dart:134,163` prefix the message with `Upload failed: `; the line is now `the photo editor did not load. Reload the page and try again.`
- **status:** fixed

## Finding 3 — nit — NoRoot shows nothing
- Intended (the app is tearing down); the plan says so.
- **status:** accepted

## Finding 4 — nit — a stale IST cite on `logSleep`
- The `ist_sites` bare cite points at a closing brace, as it did on main before this PR (not a regression; the shift kept it equal to the base text).
- **status:** accepted (pre-existing, not introduced here)

## Checked clean (reviewer)
- Android: the builder sends the same values as the old inline settings (title, colours, lock, presets; avatar circle; banner rectangle = the plugin default); `hideBottomControls` false = uCrop's default.
- Web: the plugin requires WebUiSettings (`image_cropper_for_web.dart:64-75`); page style pushes on the root navigator's own context (`Navigator.of` special case, `navigator.dart:2919`); `CroppedFile.readAsBytes` reads the blob URL; `globalContext.has('Cropper')` matches the plugin's `@JS("Cropper")`; the synchronous script precedes the async bootstrap.
- `rootNavigatorKey` is the one `GlobalKey<NavigatorState>` in `lib/` (GoRouter, Razorpay).
- SoT spot checks consistent.
- Mutations in a git-archive copy: WebUiSettings removed (2 red); `defer` added to the script tag (1 red).

## Founder triage notes
None needed.

## Tuning entry
- **2026-12-14** - blast-radius feature - 4 findings; 0 false_alarm; tuning: a refusal mapping inside a method that needs a live picker is untestable in place; ask for the mapping as a pure function in the plan, not after the review.
