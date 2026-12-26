---
reviewed_at: 2026-12-22T11:20:00+05:30
staged_against: 9d6d0f970 (base 37e84ea70)
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 10
verdict: accepted
---

# Code Review: 9d6d0f970 (batched client telemetry, PR 590)

No P0 or P1. Four P2, five P3. Seat verdict: accept after fixes. The seat ran 30 mutations; 12 survived.
Confirm round on the fixes (79b0245ba, same seat): accept, no new P0, P1 or P2.

## Finding 1 - P2 - test gap: which path a failure takes
- **file:line:** lib/core/services/sync_service.dart `_reportSyncFailure`, `_sendDeadLetterTelemetry`; error_telemetry.dart `recordNonFatal`
- **claim:** a double send, a disabled dead-letter offer and an unredacted message all left the tests green.
- **status:** fixed. Wire tests count one queued row and no `log-client-error` call, and two calls with the switch off.
  The unredacted message was not a leak: the queue's `clean` redacts again. That second layer was the only one on the
  dead-letter path and had no test; it has one now, and breaking both layers reddens two tests.

## Finding 2 - P2 - test gap: Crashlytics and the console
- **status:** fixed by a source test (Crashlytics is absent in tests): one `crashlytics.log(opType)`, one guarded `[event]` print.

## Finding 3 - P2 - test gap: sign-out, background and launch sends
- **status:** fixed. `flushBeforeWipe` holds the 2 s bound and is tested with a hung send; hide and pause are tested through
  the real lifecycle listener; the call order in `auth_provider` and `checkAndSync` is a source test.

## Finding 4 - P2 - guard_without_its_mirror: a fired timer was never cleared
- **file:line:** lib/core/services/telemetry/telemetry_batcher.dart `_onTimer`, `_arm`
- **claim:** a timer that fired while batching was off stayed set, so no later row armed one; rows waited for the next background or launch.
- **status:** fixed, test `a timer that fires while switched off does not block later ones`.

## Finding 5 - P3 - the owner was read after an await
- **status:** fixed. `offer(uid:)` takes the owner `_reportSyncFailure` captured first.

## Finding 6 - P3 - a long offline queue can raise the spike alert
- **status:** accepted. The errors are real. The alert's own filter excludes an error only when its text
  looks offline and carries no database or HTTP marker, so most queued sync failures do count.
  The seat's note that the draft was never rehearsed was already out of date: PGlite, 14 checks (plan-review record).

## Finding 7 - P3 - sign-out also resets the kill switch and the daily budget
- **status:** accepted, as for every `configBox` switch; the plan now says so.

## Finding 8 - P3 - debatable debug names
- **status:** `edge_function_storage_race_retry` and `restore_op_done` (slow ops only) moved to product. `hive_session_opened`
  and `hive_session_closed` stay debug because they are frequent. Their breadcrumb is a name with no user id, so the
  account-switch trail in `hive_user_session.dart` now needs full logging for that user. A wrong path in the kinds test is corrected.

## Finding 9 - P3 - small points
- **status:** a throwing `toString` no longer reaches the caller (tested). Accepted: the rewrite of one value of at most 64 KB
  per event, events in the instant between the sign-out send and the wipe, a device clock set far ahead, and events between the wipe and the end of the auth
  session, which stay on the phone under their own account for up to 7 days and are never sent under another.

## Finding 10 (confirm round) - P3 - a failure raised while signed out
- **claim:** `origin.uid` is then the last known user, so the row waits on the phone until that user signs in, or ages out.
- **status:** accepted on purpose. Passing no owner would file one user's failure under the next user, which Finding 5 fixed.

## Author's mutations of the fixes
13 breaks plus the two redaction-layer breaks. Every one reddened a test except the first redaction layer alone, which the second covers.

## Tuning entry
- **2026-12-22** - blast-radius platform - 10 findings; 0 false_alarm; tuning: none. The useful brief line was "try your own mutations of the wiring, not only of the new class": 9 of the 12 survivors were call sites.
