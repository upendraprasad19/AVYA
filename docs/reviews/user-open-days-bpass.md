---
reviewed_at: 2026-12-27T22:00:00+05:30
staged_against: 7aa17530a
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 6
verdict: accepted
---

# Code Review — user-open-days (PR #709)

Fresh reviewer on `origin/main...976a6f33`, then again on the fix delta `976a6f33..7aa17530` (no new finding).
No P0 or P1.

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** lib/core/services/open_day_recorder.dart, the rpc in `_send`
- **claim:** an unanswered request left the one run open, so nothing was recorded again until a restart.
- **status:** accepted, fixed (20 s limit on the bearer and the request)

## Finding 2 — P2 — asserted_fixture_value
- **file:line:** test/contracts/user_open_days_writer_to_reader_test.dart
- **claim:** five broken recorders passed every test: unpinned token, no backoff after no answer, `continue` instead of
  `return` on either failure, one backoff for all accounts.
- **status:** accepted, fixed (three tests; each break now turns one red)

## Finding 3 — P3 — guard_without_its_mirror
- **file:line:** lib/core/services/open_day_recorder.dart, `_refused`
- **claim:** a date refused once stayed blocked for the whole process, although it can become valid.
- **status:** accepted, fixed (refused for one hour)

## Finding 4 — P3 — guard_without_its_mirror
- **file:line:** lib/core/services/open_day_recorder.dart, `_liveUid`
- **claim:** account deletion wipes the box before signing out and does not set the sign-out flag.
- **status:** accepted, fixed (`DeletedAccountWatch.ownDeletionRunning`)

## Finding 5 — P3 — missing_input
- **file:line:** test/sql/user_open_days_local.sh
- **claim:** no case for an open time in the future; the clamp could be removed unseen.
- **status:** accepted, fixed (two C5 cases)

## Finding 6 — P3 — missing_input
- **file:line:** lib/core/services/sync_flags.dart, `openDayRecordEnabled`
- **claim:** sign-out clears the switch.
- **status:** rejected: every SyncFlags switch is stored so, and dropping the function is the server-side rollback (the
  app then makes one request per run and goes quiet). The reviewer accepted this.

## Tuning entry
- **2026-12-27** - blast-radius platform - 6 findings; 0 false_alarm; tuning: bug class 2.216 added.
