# Scale Phase 2c: a coach turn has an end (ai-proxy)

Status: DEPLOYED 2026-12-23 17:07 IST as `ai-proxy` v152 (from c01e57dcf; before it v151 from edd940226). Tier: platform (Edge Function, AI). Execution: inline, on main, beside 2b (no file in common). One deploy of `ai-proxy` (founder's go 2026-12-23: after tests and review, a test message after it, the old version back
if anything is wrong). No migration, no app change.
Founder's outline: the server stops at about 45 s and gives the message back; the phone waits about 60 s; one id per turn.

## 1. What is wrong (code at main f3ed583d1; live, one day to 2026-12-22 17:30 UTC)
- A chat turn has no total limit on the server: 3 rounds, each up to 2 passes over 2 models at 25 s. The 25 s timer of a call is cleared when the HEADERS arrive (`gemini.ts` `_callOnceWithTools`), so a body that stalls has no limit at all. A write tool that asks the model itself (`logMealByText`) is not bounded by the loop either.
  Live: 78 `ai-proxy` calls, 6 over 10 s, 1 over 30 s, and that one was the platform's 150 s wall clock: no answer, no refund, a `pending` row. The phone gives up at 75 s, so the server goes on for nobody, paying for tokens.
- The phone re-sends a turn by itself after a gateway 502, 503 or 504 (once, 12 s later, since scale 2a; before that, and with that switch off, at 2, 6 and 12 s). When the first run is still working, its row is `pending`; the 30 s dedup finds that row and `dedupDecision` says `process`, so the reservation trigger takes a SECOND
  unit of the daily allowance and the model runs twice.
- Food, scan and cart calls have limits per call. Not touched.

## 2. Design
### 2.1 One deadline for the turn (new `_shared/chat_turn_limit.ts`; `_shared/gemini.ts`, `_shared/tool-loop.ts`, `ai-proxy/index.ts`)
- `requestStartMs`: the first line of the handler. `chatDeadlineAt(startMs, nowMs) = min(max(start + 45 s, now + 20 s), start + 60 s)`, `now` being the moment before the loop. A slow database before the loop does not eat the whole turn, and the turn still ends before the phone's 75 s.
- It bounds MODEL AND TOOL time. The queries before and after the loop have no limit of their own; the phone's 75 s stays the last word.
- `ToolLoopOptions.deadlineAtMs`, `GeminiToolsOptions.deadlineAtMs`; absent means today's behaviour, exactly.
- `geminiChatWithTools`: ONE local wrapper round all four `_callOnceWithTools` sites. Under 3 s left (`MIN_MODEL_CALL_MS`) it makes no call; otherwise `timeoutMs = min(25 s, left)`, and with a deadline the timer also covers reading the body.
  - First attempt without time: leave both loops, nothing pushed to `attemptStatuses`.
  - A re-send without time (missing signature, refused forced function, empty forced reply): `result` stays the failure before it. So a refused request (400) or a blocked one does not become refundable because the clock ran out.
  - Another pass only when the pause and a call still fit.
  - The error carries `deadlineHit`. Without any attempt: status null, reason "turn time limit reached before a model call".
- `runToolLoop`: that error is thrown inside the existing `try`, so the "queued below" text and the refund decision are those of any other failure: apology, `had_hard_failure`, refund (at most 3 a day); with a queued write or a tile, no apology and no refund.
- Tools: a read tool gets `min(its limit, time left)`; a write tool's builder gets the time left (no limit of its own today); no time left, the tool is not started. The model and the log see what they see today for a tool that took too long or could not be queued. On the last round this still ends as `rounds_exhausted`, not refunded, as today.
- Alert: a turn that ended without ANY model attempt in its last call is not a Gemini outage. It is reported under its own source, `ai_proxy_turn_deadline`, so it neither reads as one nor hides one for 30 minutes.
- Switch: secret `DISABLE_CHAT_TURN_LIMIT`, exactly `true`, read per request: no deadline is passed.
### 2.2 A message that is still being answered is not answered twice (`_shared/chat_dedup.ts`, `ai-proxy/index.ts`)
The existing same-words query looks back 75 s instead of 30 and also reads `created_at`. A FINISHED or failed row counts only when it is at most 30 s old, as today. A `pending` row in the window answers 503 `in_progress`, the body the Retry button already gets; the phone keeps the message and says that the coach is still
working on it, and Retry then returns the stored answer without a unit. No extra query, no key needed, every installed phone. Past 75 s a `pending` row is a dead run and the message is processed, as today.
Not taken: finding the turn by `client_key` without the Retry marker (v2). The app REUSES the key when the same words are sent again within 60 s (`saveUserMessagePending`), so a second "yes" would have been answered with the reply to the first.
Switch: secret `DISABLE_CHAT_PENDING_GUARD`, exactly `true`: 30 s, and a `pending` row is processed. The keyed Retry path (`DISABLE_CLIENT_KEY_REPLAY`) is not touched.
### 2.3 The phone stays at 75 s
The founder's outline said about 60 s. A 502 can come after up to 20 s of cold start, the re-send waits 12 s, the server may take 45 s: 77 s. With 60 s the phone would give up on answers that arrive.

## 3. Tests
Deno, with a fake clock and a fake fetch that honours the abort signal: each call gets at most the time left; none under 3 s; a stalled body is cut; the pause counts; the three re-send sites one by one, with the earlier status kept and no extra pass; an earlier 400 stays not refundable; no attempt, refundable, with its own
alert and a text; a cut read tool, then the next round ends as `transport`; a cut write builder; on the last round, not refunded; a queued write and a tile with a deadline: no apology, no refund; no option, the calls and timeouts of today; the arithmetic of the deadline. The dedup: pending at 10, 40 and 74 s, dead at 76 s;
finished at 29 and 31 s; failed rows; both switches. Source pins for the wiring. Every rule broken once.
After the deploy: version, one real chat turn, the same body sent again about 5 s after the first (the row is written about 2.5 s after the request; an earlier repeat passes, as before), the function's logs; roll back on anything unexpected.

## 4. Risks
- A turn that would have answered after 45 s now apologises and gives the message back; none such in the day measured.
- After a gateway failure with the first run still working, the user taps Retry once, where today a second run answered at the price of a second message.
- With a slow database the whole request can still pass 60 s.
- Still charged twice: a turn that took over 30 s and had FINISHED when the phone re-sent it (its row counts for 30 s from the reservation; a longer window would answer a deliberate repeat with the old reply), and two sends within about 2.5 s (both read before either reserves; the phone's own re-send comes after 12 s).
- A row that stays `pending` because its closing write failed answers "still working" to the same words for 75 s.

## 5. Review log
**Round 1 (2026-12-23, one seat, needs changes).** Taken: the deadline is thrown inside the loop's `try` (a plain break gave the wrong apology and no refund); earlier failures keep their meaning; the start is the request's; the promise is about model and tool time; the pending window of the Retry path stays; the
phone stays at 75 s; the double charge is fixed on the server, not with a marker from the phone.
**Round 2 (2026-12-23, another seat, on v2, needs changes).** Must-fix taken: 2.2 by `client_key` could replay an old answer to a deliberate repeat; replaced by the pending guard above, which needs no lookup. Taken: the 60 s cap; the alert's own source and text; one wrapper; `canRetry`; write builders; what each switch restores; the tests listed.
Not taken: running two lookups in parallel (there is only one now); the server waiting for the first run's answer (rare, Retry gives it).
**Code review (2026-12-23, two fresh seats, accepted).** `docs/reviews/7de80c343-review.md`: the alert got words of its own; the two remaining double charges are named above.

## 6. Deploy record
- `ai-proxy` v152, `verify_jwt=false` as before, 103 files: this change and the merged removal of `plateau_risk_score` from `coach_memory.ts` (OI-606; the column is already gone).
- Roll back with the ARCHIVE, not with `--rollback`: that mode sends `verify_jwt=true` and this function runs with false. `node .claude/deploy_via_api.js dedsavbjuwgarrhphgnl ai-proxy backups/edge_function_payloads/ai-proxy/v151_edd9402.json false --yes`
- Seen live right after: boot, 401 without a token, the daily cap (429) with one; no alert. A real answer at 17:16 IST (the founder's own message, two rounds with a tool): 200 in 5.4 s, one row. The repeat: the nightly live test (T18 / T20), whose account was capped that day.
