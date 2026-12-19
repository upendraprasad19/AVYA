---
reviewed_at: 2026-12-06T21:47:15+05:30
staged_against: f9a9881c09f940315b480f5864170eee88229f48
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [cross_account_privacy, file_system_safety, unawaited_no_error_sink, data_loss_and_cost, test_honesty]
findings_count: 5
verdict: accepted
verdict_note: no P0 / P1 / P2; five P3: three fixed in the follow-up commit on the same branch (each mutated once, red), two stated in the docs as accepted bounds. The reviewer ran the four named test files first (88 green) and nine mutations of its own (eight red, one green: finding 4)
---

# Code Review — f9a9881c0 (weight photo timeline, slice 1b PR 2, the cache; PR 454)

Committed three-dot diff `origin/main...HEAD` of the head whose CI is green (the plan-generator
sweeps ran). A fresh, context-blind reviewer; five lenses; the named tests first.

## Finding 1 — P3 — unawaited_no_error_sink
- **file:line:** `lib/core/services/progress_photo_files/progress_photo_file_store.dart`, `write` / `_writeTask`
- **claim:** a write that outlives its 30 s limit is not cancelled; a `forget` queued behind it can run and find nothing, then the write renames its file into place: a deleted photo's copy is back. The author had removed the post-rename check of the forgotten set as redundant; it is not, for this case.
- **verification:** by reading (needs a 30 s stall).
- **fix:** the forgotten set is checked again after the rename. Test "a write that OUTLIVED its time limit" with a stalled write; the check removed: 1 red.
- **status:** fixed

## Finding 2 — P3 — data_loss_and_cost
- **claim:** a photo whose object name is not plain (a label with a space or a non-ASCII character) is never cached, silently.
- **fix:** stated in `lib/core/services/CLAUDE.md` (safe: a miss, the network path).
- **status:** accepted

## Finding 3 — P3 — data_loss_and_cost
- **file:line:** `lib/features/profile/repositories/progress_photo_repository.dart`, `delete`, the "row already gone" branch
- **claim:** it returned before the cache was told, so the copy stayed until the next applied refresh.
- **fix:** the path is read from the local index before the index row is removed (`indexedPhotoPathOf`) and the copy forgotten. Table test and a source pin; the call dropped: 1 red.
- **status:** fixed

## Finding 4 — P3 — test_honesty
- **claim:** `prune` skipping what is not a plain file was not pinned (the reviewer's mutant: 0 red).
- **fix:** the prune test holds a link in the user's directory and expects it left alone; the skip removed: 1 red.
- **status:** fixed

## Finding 5 — P3 — data_loss_and_cost
- **claim:** every write lists the user's directory once for the cap; a read that waits over 2 s downloads again. Bounded.
- **status:** accepted

## Checked and clean
Cross-account interleavings (sign-out during a download, a queued write, a read; an account switch; a provider rebuilt mid-load; a cold start; Hive owner null while auth is live): none hands user B user A's bytes or leaves A's file. File-system safety: nothing reads, writes or removes outside `<root>/<lower-case uuid>/<plain name>`; a temp file is never served. Every fire-and-forget future has a sink. The registry ranges and the re-mapped `supabase_service.dart` cites match the files.

## Not done by the reviewer
The full suite (CI ran it green on this head), a device run, the real sign-out order beyond the brief.

## Founder triage notes
None needed: no P0 / P1 / P2.

## Tuning entry
- **2026-12-06** - blast-radius account - 5 findings; 0 false_alarm; tuning: none to the lenses. A check the author removed because its mutant stayed green was load-bearing for a case no test could reach (a task that outlives its own time limit): before deleting a guard as "redundant", ask which path makes the redundancy false, and note that a timeout abandons a task without stopping it.
