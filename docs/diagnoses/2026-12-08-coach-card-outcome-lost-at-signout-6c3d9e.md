---
bug_id: 6c3d9e
date: 2026-12-08
batch: oi663-coach-card-outcome
status: fixed
blast_radius: platform
symptom: >-
  After a coach card was applied (or dismissed), a sign-out and sign-in left the reply bubble reading "That card is no longer open.": the app could not say whether the
  food was logged, the set saved or the plan changed, because the cloud kept no record of the card's outcome (the tool call stayed `queued` for ever).
concept: coach_card_outcome
sot_registry_entry: coach_card_outcome
writers:
  - { file: supabase/functions/_shared/tool-loop.ts, method: "runToolLoop: the queued record of an APPLY card now carries intent_id and intent_type", line: 730 }
  - { file: lib/features/ai_coach/providers/pending_tool_intents_provider.dart, method: "PendingToolIntentsNotifier.confirm: CoachCardOutcomeOutbox.record after a success that is not a replay", line: 131 }
  - { file: lib/features/ai_coach/providers/pending_tool_intents_provider.dart, method: "PendingToolIntentsNotifier.reject: CoachCardOutcomeOutbox.record(dismissed) for an actionable card", line: 167 }
  - { file: lib/core/services/coach_card_outcome_outbox.dart, method: "CoachCardOutcomeOutbox.record (the one writer of coachBox card_outcome_outbox)", line: 240 }
  - { file: lib/core/services/sync/sync_coach.dart, method: "SyncService.pushCoachCardOutcomes (rpc set_coach_card_outcome per entry)", line: 641 }
  - { file: lib/features/auth/providers/auth_provider.dart, method: "_teardown: pushCoachCardOutcomes(fromSignOut: true) before clearAllData", line: 1257 }
readers:
  - { file: lib/core/services/coach_card_outcome_outbox.dart, method_or_widget: "coachRestoredCardLink (tool_calls -> the restored row's tool_intents with each card's outcome)", line: 109 }
  - { file: lib/core/services/sync/sync_coach.dart, method_or_widget: "coachRowFromCloud (spreads the link into the restored row)", line: 279 }
  - { file: lib/features/ai_coach/services/queued_line_settlement.dart, method_or_widget: "intentFactOf (the ref's outcome when there is no marker and no live intent)", line: 242 }
  - { file: lib/features/ai_coach/services/queued_line_settlement.dart, method_or_widget: "_settledWord (any unrecorded card keeps the neutral line)", line: 166 }
hive_key_prefix: card_outcome_outbox
hive_key_formula: "coachBox['card_outcome_outbox'] = jsonEncode({'v': 1, 'entries': [{id, outcome, at, tries?}], 'fail_day'?}); restored rows: coachBox['coach_<ms>']['tool_intents'] = [{id, type, outcome}]"
sync_methods: [pushCoachCardOutcomes, _syncCoachInteractions]
restore_methods: [_restoreCoachInteractions, _applyKeyedCoachRows]
cloud_table: ai_coach_interactions
cloud_columns: [tool_calls]
contract_test_path: test/contracts/coach_card_outcome_writer_to_reader_test.dart
ist_handling:
  - { file: lib/core/services/coach_card_outcome_outbox.dart, line: 348, fn: "claimFailureReport: istDateStr(now()) bounds the failure event to one per IST day; no date key or cloud date column is written" }
provider_invalidations: "None added: chat_area already watches pendingToolIntentsProvider and the restore's own refresh rebuilds the chat."
telemetry_op_types:
  success: []
  failure: [coach_card_outcome_push_failed, coach_card_outcome_push, coach_card_outcome_record, coach_card_outcome_outbox]
cross_account_guard: "true: record checks the owner captured before the action inside its queued step; every outbox mutation re-checks the owner; the push re-checks ownerChangedSince after every await; the sign-out push never writes the box; the function finds the row by auth.uid() under own-row RLS."
forbidden_patterns_checked:
  - { pattern: "tool_intents", absent: true, scope: "lib/core/services/sync/sync_coach.dart (the push never names the key; pin coach_tool_intents_link_behavioral_test.dart)" }
  - { pattern: "_reportSyncFailure\\(opType: 'coach_card", absent: true, scope: "lib/ (the push never arms the retry sweep)" }
proposed_fix: >-
  Founder decision 2026-12-08: record the outcome in the cloud, on the message (the industry pattern), in the existing tool_calls column. (1) ai-proxy's queued record carries
  the card's intent_id and intent_type. (2) A SECURITY INVOKER function set_coach_card_outcome(uuid, text) adds outcome and outcome_at to the caller's own queued element,
  first write wins. (3) The app records every terminal outcome in a local outbox (Hive first) and pushes it: right after the tap, on the coach sync pass, and read-only in the
  sign-out teardown before the wipe. (4) The restore builds the row's local link from tool_calls with each card's recorded outcome, and the settled sentence reads it. The
  cloud cannot say a card was NEVER applied (a lost push looks the same as no tap), so a card with no recorded outcome is `unrecorded` and keeps the neutral line.
regression_test_planned:
  - test/contracts/coach_card_outcome_writer_to_reader_test.dart (the OI's Done-when end to end: real notifier and dispatcher, real client against a stub server, box wiped, real restore, the bubble's text; the four outcomes, a failed apply, a never-tapped card, two cards, a replay, a sheet card, the kill switch; the outcome words equal the SQL file's; every CoachActionResult answered; the switch read in three places)
  - test/sync/coach_card_outcome_push_test.dart (the push: true and false remove, a refusal counts a try and drops at 5, one event a day, a dropped connection keeps the entry, an entry recorded mid-call survives, from sign-out the box is never written, a late sign-out push under the next account, an owner change; the outbox rules; the restore link over every tool_calls shape and through the real restore)
  - test/contracts/queued_line_settlement_rules_test.dart (extended: a restored ref's outcome, the unrecorded rule, ToolIntentRef round trip)
  - supabase/functions/_shared/tool-loop_intent_id_record_test.ts (the queued record carries the intent's id and type; the tile record, a refused call and the legacy marker do not; such a row is still never replayed)
  - test/sql/coach_card_outcome_local.sh (local docker, 52 checks: one element, order and other elements kept, first write wins, another user's card, object-shaped / old / non-queued / NULL / empty rows, refused inputs, anon, two sessions on one row)
  MUTATION PROOF (self-attested; runner in the session scratchpad, match count asserted before each run, file restored after). Dart, fourteen mutants, all red: the restore link removed
  (6 tests red), the unrecorded rule removed (4), confirm not recording (5), reject not recording (2), remove wiping the whole list (1), the sign-out push removing entries (1), the UUID
  check dropped (2), the owner check after the call dropped (1), a refusal not counting a try (1), the single flight removed (2), an unknown restored outcome read as applied (4), the kill
  switch not read by the restore link (3), the teardown push removed (2), the retry leg removed (1). SQL, five mutants: first-write-wins removed (3 checks red), the queued condition
  removed (2), the anon REVOKE removed (2), the 8-day bound removed (2); the `jsonb_typeof = 'array'` guard removed reddened NOTHING (the containment test already excludes an object;
  the guard stays as defence for the SET's jsonb_array_elements, stated as not proven by a test). Deno: the intent_id line removed, test red.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "files above; flutter analyze --no-fatal-infos: no warning or error; the new and neighbouring tests pass." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "the outbox and the restored link are written and read on real coachBox rows through HiveUserSession in the tests." }
  - { tier: 3, name: postgres_schema, status: fixed_in_this_batch, evidence: "one new function, no table or column change; reviewed and rehearsed as a draft in local docker (52 checks), then applied as supabase/migrations/206_coach_card_outcome.sql on 2026-12-08 after the founder's go; the result is in this doc's 'Live steps' section." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "live read 2026-12-08 (project dedsavbjuwgarrhphgnl): tool_calls is SQL NULL on 381 rows, an array on 7, an object on 27 (proactive-coach-promotion); queued records hold exactly args, name, status. No row is rewritten at apply time." }
  - { tier: 5, name: migrations_applied, status: verified, evidence: "migration 206 applied 2026-12-08 11:55 IST (cloud version 20261208062517); the file and its backups/applied_migrations.json entry are committed together." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: verified, evidence: "tool-loop.ts and tools/types.ts changed (additive record fields); deno check ai-proxy clean; the whole functions suite passes except the two known local port-8000 tests. ai-proxy v138 deployed 2026-12-08 on the founder's go; every served file compared equal to main at 49e8d10d7 (see 'Live steps')." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "live read 2026-12-08: authenticated holds UPDATE; policy ai_coach_interactions_update_own (auth.uid() = user_id, USING and WITH CHECK); triggers: three BEFORE INSERT rate limits and trg_suppress_redundant_updates BEFORE UPDATE. The function is SECURITY INVOKER; has_function_privilege('anon', ...) is checked false after the apply." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the end-to-end test sends the real rpc body {p_intent_id, p_outcome} and restores from rows shaped like the cloud's; a parity test reads the SQL file's accepted outcomes against CoachCardOutcome.recorded." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron." }
  - { tier: 9, name: storage_buckets_and_objects, status: not_applicable, evidence: "No storage." }
  - { tier: 10, name: secrets_and_api_keys, status: not_applicable, evidence: "No secret." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "No external service." }
related_bugs:
  - 5e8b3a  # OI-654: the settled sentence and the local link; this unit gives it a source after the sign-out wipe
  - d4a7c9  # OI-503: the restore identity of a coach turn (client_key), reused unchanged
  - 5970aa  # OI-479: the Clear conversation marker, the precedent for an invoker RPC pushed before the sign-out wipe
recurrence: >
  Not a recurrence of a diagnosed bug: 5e8b3a named this gap as its residue and filed it as OI-663. Class: a render-time state that needs a source after the wipe
  (feedback_render_time_state_needs_a_source_after_the_prune); the source added here is the cloud row itself.
impact_analysis: >-
  A cloud-restored "Queued. Tap APPLY ..." bubble now reads Applied., Applied in part., No changes were made. or Dismissed. when the cloud holds the outcome of every card of
  that reply, and "That card is no longer open." otherwise (never "Not applied." for a restored row). Rows this device wrote are unchanged. Nothing is live until three steps,
  each harmless without the next: the function is applied, ai-proxy is deployed (records start to carry ids), and the next APK / web build ships (the app starts to push and
  to read). Stated residue: an outcome whose push never reached the cloud before the wipe; a second device that restored a row before its outcome arrived; a card dismissed
  after its 1 h expiry (Dismissed. on the device, neutral after a restore); the legacy restore loop under disable_coach_client_key_restore; a reply whose own tool_calls update
  failed on the server; rows older than this build. The green pill is not re-drawn after a restore (a 2-minute session signal by design). Kill switch
  configBox disable_card_outcome_sync, removal OI-665 with the founder's device check.
---

# A coach card's outcome did not survive a sign-out and sign-in (OI-663, 6c3d9e)

## Root cause

The reply text is the model's own ("Queued. Tap APPLY to log it."), stored as is. Whether the card was then applied or dismissed lived in three local places only: provider
state, the coach box markers (`intent_<id>_dispatched_at`, `intent_<id>_dismissed_at`) and the action log. A sign-out wipes the coach box and the next sign-in rebuilds the
chat from `ai_coach_interactions`, where the tool call was stored as `{name, status: "queued", args}` with no card id and no outcome. Nothing in the cloud could be tied to a
card, so `coachRowFromCloud` built a row with no link and the bubble fell back to "That card is no longer open." (OI-654's stated residue).

## Why the state goes on the message

Asked by the founder on 2026-12-08: the common practice (Slack's interactive messages, the tool-approval state of AI chat frameworks) is to store the card's state on the
message itself and update it when the user acts, so any reload shows the finished state. Deriving the state from the result (for example "a food log exists") was considered
and set aside: it would need one lookup per card type (thirteen) and cannot represent a dismissal.

## The rule that keeps a restored bubble true

The cloud can say "applied" or "dismissed". It cannot say "never applied": a push that did not land looks exactly like a card nobody tapped. So a restored card with no
recorded outcome is `unrecorded`, and one such card keeps the whole sentence at the neutral line. The device's own markers and live state always win over the cloud's word.

## B-pass (docs/reviews/fc84ff0bd-review.md): no P0 or P1; one P2 and five P3, all fixed

- F1 (P2): every `PostgrestException` counted a try, so five passes during a short backend outage (a 503, PGRST002, a 429, an expired-token 401, a gateway page) would have
  dropped a real outcome. A try is now counted only for a REFUSAL (`isCardOutcomeRefusal`: PGRST1xx / PGRST2xx, SQLSTATE classes 22, 23, 42 and P0, HTTP 400 / 404 / 406 / 422);
  an outage-shaped answer keeps the entry untouched and ends the pass. Mutant (the check removed): the new outage test reddens.
- F2 (P3): the single flight's owed slot held one user; it is a set now (a pass owed for the next account is not lost to a late call for the previous one). Mutant: red.
- F3 (P3): the coach sync waits at most 5 s for the card push (the pass keeps running, single flight).
- F4 (P3): the SQL header states that the 8-day bound is on the reply's age and why no pending outcome can be older (1 h card life + 7 days in the outbox).
- F5 (P3): the end-to-end test waits on `CoachCardOutcomeOutbox.debugIdle()` (a condition), not on 200 ms of wall clock.
- F6 (P3): the end-to-end test's header says which SQL rules only the docker harness proves.
- Also found while re-running: the two-session SQL case raced a slow `docker exec` (one red run in four under load); it now waits until the first session's transaction is
  really open (52 checks).

## Live steps (each needs the founder's own go; filled in as they happen)

- Migration 206 (function `set_coach_card_outcome`): applied 2026-12-08 11:55 IST on the founder's go (cloud version 20261208062517, the draft copied byte for byte, rehearsed again on the numbered file). Read back live: EXECUTE false for `anon`, true for `authenticated`; not SECURITY DEFINER; `search_path=public, pg_temp`; the table's triggers and policies unchanged.
- `ai-proxy` deploy: v137 to v138 on 2026-12-08 12:33 IST on the founder's go, from a clean clone of `main` at `49e8d10d7`, `verify_jwt=false` as before. The live bundle was compared with the payload first: the deploy changes `_shared/tool-loop.ts` and the type-only `_shared/tools/types.ts`, nothing else. After the deploy every served file equals `main` (the type-only file is served empty, and the re-export `_shared/tools/index.ts` is not served, both as before). Smoke: the module's own 401. Rollback: the forward deploy of the payload rebuilt from `564b41b01` (the commit v137 matched) with `verify_jwt` false; `--rollback` alone would set it true.
- Device check (apply a card, sign out, sign in, read the bubble): owed, OI-665.
