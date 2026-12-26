---
reviewed_at: 2026-12-06T22:52:19+05:30
staged_against: 626b9a6109617ec2024e7422378054117434b1c5
blast_radius: platform
reviewer: claude-sonnet-via-skill (two fresh seats: server+SQL, client)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 9
verdict: accepted
verdict_note: no P0 or P1 from either seat; every P2 fixed in this batch, every P3 fixed or recorded in the diagnose doc
---

# Code Review (B-pass) — OI-428, branch oi-428-gateway-retry

Two fresh read-only Sonnet seats on `git diff origin/main...HEAD` at 626b9a610: seat S (ai-proxy wiring, `_shared/request_replay*.ts`, migration 204, the docker harness, the wiring pin) and seat C (callFunction cap, GatewayRetryPlan, the notifiers, the estimator and their tests). Each claim below was re-checked against the code by the coordinator before acting.

## Finding 1 — P2 — guard_without_its_mirror (seat S)
- **file:line:** supabase/functions/ai-proxy/index.ts (food stamp, `resolvePlaceholder`)
- **claim:** a food `in_progress` falls through to the 60 s pending dedup; that request reuses the first run's row with `foodIdOnRow = false`, so its failure stamp was unconditional and a late failure could overwrite the first run's finished success (a later re-send would then be `refused`).
- **verification:** read lines 440-505 and 630-640: confirmed (`reservationReused` blocks the refund, not the stamp).
- **fix:** the failure stamp of an id'd request is conditional also when the row was reused (`foodIdOnRow || (reservationReused && foodRequestId)`); flag OFF unchanged. Pin: ai_request_replay_wiring_test.dart (mutant: condition dropped, red).
- **status:** fixed in this batch

## Finding 2 — P2 — function_exception_swallow (seat S)
- **file:line:** ai-proxy/index.ts failure stamps; `_shared/quota_refund.ts`; migration 153 `refund_quota`
- **claim:** `refund_quota` latches the row to `failed_gemini` BEFORE the caller's stamp, so the pending-only failure stamp matched no row and `ai_response` stayed empty (no error, a zero-row update).
- **verification:** read quota_refund.ts header (ORDER MATTERS) and the stamp code: confirmed.
- **fix:** the failure stamp is `.in("model_used", ["pending", "failed_gemini"])` in both branches; a finished label is never in the set. Pin: same file (mutant back to `.eq pending`, red).
- **status:** fixed in this batch

## Finding 3 — P3 — guard_without_its_mirror (seat S)
- **claim:** `isDuplicateRequestError` matched any 23505, so another unique constraint hit by an id'd INSERT would answer 409 instead of its old 500.
- **fix:** the message names the replay index, or 23505 whose details name `client_request_id`; tests for both and for another constraint (mutant: any 23505, red).
- **status:** fixed in this batch

## Finding 4 — P3 — test pin (seat S)
- **claim:** the food window of saved_food_values_ai_proxy_wiring_test was widened by a magic number.
- **fix:** the window now ends at the `Vision abuse cap` marker. **status:** fixed in this batch

## Finding 5 — P3 (seat S, trace on record)
- A food `in_progress` with a dedup MISS reaches the INSERT, gets 23505 (the trigger's unit rolled back) and answers 409 `in_progress`. No change needed; recorded in the diagnose doc together with the fact that a food `in_progress` that HITS the dedup does make a second model call (no unit): the plan's "no geminiChat after in_progress" holds for scan and cart only.

## Finding 6 — P2 test gap — guard_without_its_mirror (seat C)
- **claim:** no loopback case for a 429, a handler-shaped 503/504 or a gateway-shaped 503/504 through a real notifier.
- **fix:** 8 loopback cases added (food: 429, handler 503/504, gateway 503/504 re-sent once; scan: 429, handler 503/504). 26 tests in the file pass. **status:** fixed in this batch

## Findings 7-9 — P3 (seat C)
- The one re-send always waits the last ladder step (12 s): a cold start under 12 s costs 12 s where the old ladder recovered after 2 s, and one longer than about 12 s fails after two sends (the old ladder had four). A stated trade (diagnose doc, plan section 4); no measurement exists for the c01d57 case. Recorded.
- `coldStartBackoffsOverrideForTest` is a mutable static on a production class (test seam, reset in tearDown). Recorded; no change.
- The Hive switch is read twice in the estimator path (cap in the default caller, id in `estimate()`); both mixed outcomes send at most the old four. Documented in the code. No change.

## Answers recorded
Flag OFF is byte-identical to origin/main for every request (both seats, by comparing the builder chains and the two retry loops); no path reaches geminiChat after replay, refused or a 23505; a replayed body equals the first response bytes for food, scan and cart; the id is minted before the first send and shared by every send; a 429 and a 409 are never re-sent; `capEngaged` is safe for a closed, missing or non-bool box.

## Founder triage notes
none (no P0/P1).

## Tuning entry
- **2026-12-06** - blast-radius platform - 9 findings; 0 false_alarm; tuning: none (both seats' P2 were real; the brief's explicit list of specific questions made both seats trace the flag-off identity and the dedup fall-through, keep it for the next server wiring).
