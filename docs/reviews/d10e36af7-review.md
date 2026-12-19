---
reviewed_at: 2026-12-06T13:31:08+05:30
staged_against: d10e36af7ade8ecda4656c5e37dac70a56c9d2ea
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, unawaited_no_error_sink, blast_radius_mismatch, secrets_in_tree, missing_input]
findings_count: 9
verdict: accepted
verdict_note: reviewer verdict accept (no P0 / P1); every P2 and every actionable P3 fixed in the follow-up commit on the same branch, before the merge
---

# Code Review — d10e36af7 (weight photo timeline, slice 1; PR 446)

Fresh Sonnet reviewer, no conversation context, on `git diff origin/main...HEAD` after CI green.
It read code and ran no test (it could not edit, so it reasoned about mutants); the coordinator
then applied the fixes and ran the mutants named below.

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** lib/core/services/weight_photo_flags.dart:5-8; lib/features/home/CLAUDE.md
- **claim:** the kill switch `disable_weight_photo_checkin` is documented as written by the dev panel, but nothing writes it: the "switch off" path was reachable only in tests.
- **verification:** `grep -rn disable_weight_photo_checkin lib` hit only the reader.
- **suggested-fix:** add the dev panel toggle.
- **status:** fixed (`dev_panel_screen.dart`, "KILL photo check-in row" through `_toggleKillSwitch`; the flag's doc now says a release build has no switch).

## Finding 2 — P2 — guard_without_its_mirror
- **file:line:** lib/features/profile/repositories/progress_photo_repository.dart (`refreshIndex` / `_refreshIndexFor`)
- **claim:** the index row read had no timeout, so a request that never answers held the per-owner single flight for the rest of the app run and every later refresh joined it.
- **verification:** read against `ensureFreeSlotOpen`, which bounds its call.
- **suggested-fix:** `.timeout(progressPhotoStorageCallTimeout)`; a block body in `whenComplete`.
- **status:** fixed (both the real read and the seam are bounded; pinned in `progress_photo_repository_index_wiring_test.dart`; mutant "real read unbounded" reddens 1 test).

## Finding 3 — P2 — guard_without_its_mirror
- **file:line:** lib/features/profile/services/progress_photo_index.dart (`_write`, `recordRefreshed`)
- **claim:** the revision rule was racy. A Hive `put` shows in the box only after its disk write, and the revision was bumped after it, so a refresh arriving while a capture's `put` was in flight passed the revision check, read the old list and overwrote the capture; two overlapping writers lost each other's change the same way.
- **verification:** REPRODUCED after the fix was written: with the write queue removed, the new test "a refresh that arrives while a capture is still being written does not erase it" fails.
- **suggested-fix:** serialise the writes and judge the revision inside the serialised section.
- **status:** fixed (one write at a time through a future queue; owner check, revision check and list read all inside the turn; 4 new tests; mutants "writes not queued" reddens 1, "refresh check outside the turn" reddens 3).

## Finding 4 — P3 — writer_reader_drift
- **file:line:** lib/features/profile/services/progress_photo_index.dart (`recordCaptured`)
- **claim:** the documented 400-row cap held only for refresh writes; and `created_at` from the device clock can read "done" for a new week a little early on a fast clock until a refresh.
- **status:** fixed (`maxRows` applied in `recordCaptured` and `recordRefreshed`, test + mutant; the flow now refreshes after `added`, which brings the server's `created_at`).

## Finding 5 — P3 — guard_without_its_mirror
- **file:line:** lib/features/profile/services/photo_check_in_flow.dart
- **claim:** when the capture's local record is refused (no open session for this user) the flow still returned `added` and nothing refreshed, leaving the row "open" after a successful upload.
- **status:** fixed (`unawaited(refreshIndex())` on `added`; flow tests pin the call order; mutant "no refresh after added" reddens 2).

## Finding 6 — P3 — writer_reader_drift (inserted-lines sub-check)
- **claim:** the seven recomputed registry ranges are correct; older diagnose docs and one source comment cite line numbers in the shifted files and were already stale before this diff.
- **status:** verified_clean (no gate-read cite is wrong; historical prose left as it is).

## Finding 7 — P3 — unawaited_no_error_sink
- **claim:** every `unawaited(` the diff adds calls a function that swallows its own failures; the flow's catch-all returned `failed` with no log even in debug.
- **status:** fixed (a debug-only `debugPrint`, rule 17).

## Finding 8 — P3 — user-visible notes
- **claim:** (a) a signed-out token with the sheet still open shows the open row; (b) an orphan object with no row makes the tap say "already in" while the row says open, until the existing sweep; (c) a typed value equal to the prefill counts as not typed; (d) the keyboard with the source sheet over an autofocused field is unverified without a device.
- **status:** (a) and (d) are on the founder's device check list in the PR body; (b) and (c) are stated behaviour (plan sections 5 and 11), no change.

## Finding 9 — P3 — test gaps
- **claim:** no test for a weigh-in logged today plus a different typed weight; no test that the flow stops using `context` after the source sheet; `_stripComments` in the wiring test strips whole-line comments only.
- **status:** the first two fixed (two new tests); the third stated: the pins are presence pins by design and the behaviour they cannot reach is on the device check.

## Founder triage notes
Reviewer verdict accept. Nothing here needs a founder decision.

## Tuning entry
- **2026-12-06** - blast-radius account - 9 findings; 0 false_alarm; tuning: lens 6 gains the "async put window" sub-check (a guard keyed on a counter bumped AFTER an awaited write is open for the whole write; start the second caller without awaiting the first), and the plan-review brief for UI work gains "a snackbar behind an open modal sheet" (found at build time, missed by three plan rounds and not a finding of this pass).
