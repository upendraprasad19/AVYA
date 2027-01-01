---
bug_id: 8c53f1
date: 2026-12-01
batch: oi559-error-resend
status: fixed
blast_radius: platform
symptom: >
  Founder's device tests, 2026-12-01: two "HiveUserSession not opened" rows in
  client_errors looked as if they had happened after a re-sign-in, and the
  founder's fix for the sign-out hang was suspected. They were queued re-sends:
  error_code was "String" (the Dart type of the stored text, not of the real
  error), created_at was the time of the re-send, client_version and
  retry_count were the re-sender's. Reading the code for it found five more
  faults in the same queue: a re-send that failed was lost, a failure queued
  during a drain was lost, nothing prevented two drains at once, a report
  queued by one account was sent (and filed) under whoever was signed in
  later, and subscription refresh failures made a second post that the server
  refused every time.
concept: >
  When the post of an error report to the log-client-error function fails, the
  report is queued in syncBox (pending_telemetry_failures, 50 entries). The next
  app start sends each entry again by calling the reporting function a second
  time with the stored text as a String. So the report arrives as a new
  failure, with the send time, the type String, the sender's version and a retry
  count of 0, and the sender's account. The drain also ended by writing the list
  of entries that had NOT thrown over the stored queue. The reporting function
  never throws (it queues instead), so that list was always empty.
sot_registry_entry: >
  telemetry_resend_queue (a concept added by this batch). The line ranges of
  error_telemetry_helper and streak_decay_restore_settled_marker were re-cited.
writers:
  - { file: lib/core/services/sync/telemetry_resend_queue.dart, method: "TelemetryResendQueue.enqueue (the only writer of new entries; captureOrigin reads who and when before any await)", line: 160 }
  - { file: lib/core/services/sync_service.dart, method: "_reportSyncFailure: origin captured right after RestoreFailureCollector.note, handed to _enqueueTelemetryFailure in the catch", line: 3119 }
readers:
  - { file: lib/core/services/sync/telemetry_resend_queue.dart, method: "TelemetryResendQueue.drain / _pass (re-reads before every entry, removes only what the server inserted)", line: 190 }
  - { file: lib/core/services/sync_service.dart, method: "drainTelemetryQueue and _sendQueuedReport (the production prepare and send)", line: 3075 }
  - { file: supabase/functions/log-client-error/index.ts, method: "the handler: needs error_code, platform, client_version; answers 200 ok:true, rate_limited:true without inserting", line: 300 }
hive_key_prefix: "pending_telemetry_failures (syncBox, shared by every account on the device)"
hive_key_formula: "constant; the owner is stored INSIDE each entry (uid)"
sync_methods: drainTelemetryQueue
restore_methods: none.
cloud_table: client_errors
cloud_columns: [error_code, error_message, op_type, retry_count, client_version, platform]
contract_test_path: test/sync/telemetry_resend_queue_behavioral_test.dart
related_bugs: [9d12af, f7b2c9, e8c3a1, b6e4f2]
recurrence: >
  Same class as 9d12af (telemetry reports silently lost, there through the
  server's rate limit and the client cooldown). The queue itself came with the
  closeout maintenance batch (32b1201d) and had this fault from the start. f7b2c9 is the sibling rule (one writer of
  client_errors per failure): the second subscription post here was the kind of
  second sink it forbids, and was dead on top. e8c3a1 (every sink redacts) is
  kept: stored text is redacted at enqueue AND again at send, because entries
  written by the old code are cleaned only by the second. A search of the
  diagnose index on 2026-12-01 for resend, re-send, queued, pending_telemetry
  and error_code String found no earlier record of the re-send being wrong.
ist_handling: >
  not_applicable. queued_at is a UTC instant (the log-client-error row stores
  created_at itself); nothing here is a date key.
cross_account_guard: >
  An entry carries the account it belongs to (the live user at the moment of
  the failure, else the last one this process saw). A pass sends it only while
  that account is the live one, checks again after the token refresh, and keeps
  and skips an entry that belongs to another account. Sign-out and account
  deletion still clear syncBox, so a held entry is bounded by the wipe and the
  cap. An entry with no known owner (a failure raised signed out in a fresh
  process) is sent under whoever is live and is not marked signed out.
provider_invalidations: none.
telemetry_op_types: >
  New recordNonFatal reasons: telemetry_resend_entry, telemetry_resend_pass.
  Removed: the type "subscription_refresh_failure" post (always refused).
forbidden_patterns_checked: >
  A second client_errors post per failure (f7b2c9): the drain posts directly
  and never through _reportSyncFailure, and subscription refresh keeps ONE
  report. A report dropped for failing: nothing is dropped for a server answer,
  an attempt count or an age. A comparison of timestamps to order entries
  (zoneless and Z strings sort wrongly): age is list position. A write from an
  earlier snapshot of the list: every change is a fresh read, then one write
  with no await between them. A queued live rate_limited answer: not queued,
  it is the server's deliberate budget.
proposed_fix: >
  New lib/core/services/sync/telemetry_resend_queue.dart owns the queue.
  _reportSyncFailure captures who and when before any await and passes it to
  the queue on failure. Each entry keeps its id, op_type, redacted text,
  error_code (the real runtime type), account, signed-out flag, client
  version, retry count and UTC queue time. A drain is single flight, visits
  each id once, re-reads before each, and sends oldest first: it removes an
  entry only when the answer is a Map with ok true and no rate_limited; a
  400/413/500 moves the entry to the front and the pass stops after three of
  them; any other failure keeps the entry and stops. The re-send carries the
  original code, version, retry count and time (message suffix " [re-sent;
  queued <UTC>]", "; signed out" when it was), and text cleaned again at send.
  prepare() (token refresh) and send() (the post, 30 s limit) are seams so the
  re-check after the refresh and the limit are testable. Subscription refresh
  keeps its one recordNonFatal report and loses the extra post.
  Kill switch configBox['disable_telemetry_resend_fix'] (SyncFlags
  .telemetryResendFixEnabled, unreadable = ON) runs the old enqueue and drain
  bodies; a field rollback is a revert (OI-95). Removal filed on the board.
regression_test_planned: >
  test/sync/telemetry_resend_queue_behavioral_test.dart (52 tests, real Hive
  box, fake token refresh and post) and
  test/sync/telemetry_resend_sync_service_behavioral_test.dart (11 tests, the
  real SyncService against a stub log-client-error; test/helpers/
  sync_stub_server.dart gained functionResponders). The first test of the
  second file was written and run on the UNCHANGED code before any fix and
  failed as predicted: after one drain whose re-send failed the queue was empty
  (Actual: []). After the B-pass (two seats, no P0/P1, one P2) tests were
  added for a box that throws (enqueue and drain complete, the pass reports
  telemetry_resend_pass, an entry that cannot be prepared reports
  telemetry_resend_entry), a stored value that is not a list, an error whose
  toString throws, a token refresh that never answers, the retry-count bounds,
  an empty owner, a liveUserId that throws and the extra token refresh a skipped
  entry must not cause. MUTATIONS: 47 before the B-pass and 12 after it (59), each one edit to one source file (the match
  count was checked to be exactly 1), the two files run, the original bytes
  restored. All 59 reddened at least one test; for the 43 that reddened exactly
  one, the failing test's name was read to rule out a compile error. Examples:
  time not sent 4, a failed post removing the entry 3, every reply counted as
  inserted 4, no cap 1, the owner rule off 2, owner not re-checked after the
  refresh 1, no time limit 1, no single flight 1, a refused entry not moved 1,
  500 not a refusal 1, 503 a refusal 1, no last known user 2, listener not
  seeded 1, text not cleaned at send 1, a cut splitting a pair 1, the old drain
  kept while the switch is off 6, an unreadable switch meaning off 1, the
  second subscription post put back 1, its report silenced 1. The first run of
  the contract tests after the change failed
  no_silent_debugprint_in_services_test (two catches with debugPrint only):
  both now report through recordNonFatal, which does not feed this queue.
  NOT shown on a device: a re-send after a real outage (needs the founder's
  phone: queue a failure offline, reopen online, read the client_errors row).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "telemetry_resend_queue.dart (new), sync_service.dart, sync_flags.dart, subscription_service.dart; full flutter analyze --no-fatal-infos run before commit." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "syncBox pending_telemetry_failures: entry shape, fresh read before every change, a wipe stays wiped (tests 'data wiped during a post', 'data wiped during the token refresh')." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "log-client-error/index.ts inserts error_code, error_message, op_type, retry_count, client_version, platform; all six are columns of client_errors in backups/live_schema_columns.json." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No Edge Function change; the function was read to take the answer shapes (200 ok, 200 ok+rate_limited, 400/401/500)." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "The service-level tests read the body the stub received: error_code FormatException, retry_count 2, client_version, message with the suffix, and the queue emptied only on a real insert." }
impact_analysis: >
  Error telemetry on the device: the live post path is unchanged except its
  catch. Effects accepted and recorded on OI-559 and in docs/plans/
  oi559-error-resend.md section 5: delivery is at least once (a post that
  succeeds after the 30 s limit, or a kill between insert and removal, is sent
  again); after an outage old reports arrive dated at send time and count
  towards the migration 147 alert (the suffix tells them apart); web tabs hold
  separate copies of syncBox; an operation of account A that fails after B
  signed in is stamped B; a server rate limit ends the pass until the next
  launch; a report the server always refuses is moved to the front on every
  pass, so in practice it stays until a wipe (only 50 newer entries between two
  passes would trim it) and costs up to 3 requests per launch; with 4 or more
  such reports ahead of good ones, the good ones wait about one launch per 3;
  a failure report arriving while sign-out clears syncBox can come back after a
  restart (the old code had the same race); a pass that joins another account's
  still-running pass can leave the new account's reports to the next launch.
---

# Re-sent error reports lost their time and type, and a failed re-send was lost

## Not established

Why the two `HiveUserSession not opened` errors of 2026-12-01 happened in the
first place. They were found to be re-sends of reports queued earlier; their
cause is a separate question (OI-526).

## Sign-out still clears the queue

Reports waiting at sign-out are lost. Keeping them would need a store the wipe
does not clear, holding one account's error text while another is signed in.
Decision recorded on OI-559.

## Plan and reviews

`docs/plans/oi559-error-resend.md`: three review rounds (14, 13 and 5 findings).
