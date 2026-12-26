# Scale Phase 3, small: leave out what cannot apply, and end with an answer

Status: NOT BUILT (2026-12-23). Reviewed twice; kept as a record. Why: with steady traffic Google's free caching already makes the fixed part cost a tenth; leaving passages out saves Rs 0.003 a message warm and Rs 0.03 cold, and the hold-week block is the only text that answers "can I repeat Phase I?" (a free user at the end of week 4 has no
`hold` key yet); the "out of rounds" apology appears in 0 of the 45 chat rows kept since May. Look again when coach cost matters: the personal part (snapshot, history) first.

## 1. Measured (code at main 4287d3ea4; live to 2026-12-23)
- One round of a PRO message reads about 22,500 tokens: manual 36,099 characters, 21 tool declarations 29,402, the log and write-claim rules about 7,000, the rest personal (snapshot, memory, history). It was 13,400 in the week of 9 Nov.
- **Google's free caching already works with today's order.** Live test account, 2026-12-23: the first call `cached=0`, the second and third, 4 to 7 s later, `cached=12225` of about 14,650; twice. 13 minutes later 0 again: it needs steady traffic.
- So at launch the part that never changes costs a tenth anyway. Estimates for a PRO message of one round (input $0.25, cached $0.025, output $1.50 per million; Rs 86): cold Rs 0.50; warm Rs 0.19 with no change; warm with half the manual and tools Rs 0.17; warm with half the personal part Rs 0.13.
- Hence dropped: splitting the manual by topic, tool sets, moving the rules. Little gain at scale, and a risk for the answers (round 1 found ordinary messages for each of 13 tools that a word list would miss).
- A turn that still calls a tool in its third round ends in "ran out of rounds" (`HARD_FAILURE_APOLOGY_ROUNDS_EXHAUSTED`), and the message is not given back.

## 2. Design
### 2.1 Passages that cannot apply (`_shared/coach_prompt_trim.ts`, new)
`trimCoachHead(head, snapshot)` takes the first prompt part (manual and chat suffix) and leaves out:

| Passage | Left out when | Characters |
|---|---|---|
| HOLD WEEKS block, and the line "NOT TRUE OF A HOLDER, see HOLD WEEKS below" | `snapshot.hold` is absent or null | 1,740 |
| PLAN STATUS block | `snapshot.plan_status` is absent or null | 1,711 |
| "If snapshot.profile.diet_supplements is true AND age is 18 or more ..." block (the doses above it always stay) | `diet_supplements` is not `true`, or `age` is not a number of 18 or more | 1,111 |
| The nine promotion examples (the server writes those texts itself; "contract is met", the address rule and the rank codes stay) | always | 1,457 |

- Each block says itself that it does not apply when the key is absent. Its first line is its guard, and the guard goes with it. Nothing is reworded; the source text of the manual and its pins stay.
- A passage is found by a start and an end text. Not exactly one match, or the end before the start: that passage stays, and one warning is logged. Never throws. No snapshot (not an object): nothing is cut.
- ai-proxy only, chat only. `weekly-report` and the photo coach keep `captainManual()`.
- Switch: secret `DISABLE_COACH_PROMPT_TRIM`, exactly `true`: today's bytes. The size line in the log says how many passages were left out.
### 2.2 One closing answer (`_shared/tool-loop.ts`, `_shared/gemini.ts`)
- After the last round without a text, with nothing queued and no completion tile requested, and no failed call: ONE more call with the same tools declared and `functionCallingConfig.mode = "NONE"`, so the model answers with what it has already looked up. Only in the place where today the apology stands; every other turn is byte for byte the same.
- It takes its limit from the turn's deadline like every call. No time, an error, or again a tool call: today's apology and today's accounting.
- `GeminiToolsOptions.answerOnly`. HTTP 400 on it (mode refused): no second try, the apology stands.
- `ToolLoopOptions.closingAnswer`, passed by ai-proxy only (the loop's tests count calls). Switch: secret `DISABLE_COACH_CLOSING_ANSWER`, exactly `true`.
- Log line `[tool-loop] closing_answer=ok|failed`, so its use can be counted.

## 3. Tests
Deno. Trim: each condition on and off, with the exact remaining text (old minus the passage, compared as strings, so nothing else can change); all four at once; a snapshot of null, a string, an array; odd types (`hold: {}`, `age: "30"`); each old text switch on (the passage is found or stays whole); a missing or doubled anchor keeps the text; the switch; no
reference to a left-out passage remains. The anchors are found exactly once in today's manual, so a later edit of the manual that breaks one turns a test red. Loop: a model that calls tools for ever gets a fourth call with mode NONE and the same tools; its text is the answer, not a hard failure; a queued card, a tile, a failed call,
no time left, a tool call or an error in the closing call: as today. Off: three calls. Every rule broken once.
After the deploy: version, a real message, `system_prompt_size` about 6,000 smaller, no new error.

## 4. Risks
- A user on hold whose app sends no `hold` key: already told today that no hold applies.
- The closing answer may say less than a fourth look-up would have found. It replaces an apology.
- Mode NONE is documented by Google and not yet used here; the first live case will show it, and a refusal falls back to the apology.

## 5. Later, closer to launch
The personal part (snapshot and history, about 5,500 tokens) is what stays at full price: an app change with its own plan.

## 6. Review log
**Round 1 (2026-12-23, on v1, needs changes).** Taken: conditions from data only; the holder line goes with its block; dose bands, keto safety lines and the reading rules for the next rank always stay; the rules stay last; old switches untouched; mode NONE instead of fewer rounds. The caching question was answered from the live logs instead of an experiment.
**Round 2 (2026-12-23, on v2, needs changes).** If the closing answer is ever built: one pass over primary and fallback, no pause, stop at a 400; only in the existing `else` where the apology is set; only when every tool call of the turn is `ok`; at least 8 s left and a deadline; its own closing line "nothing is saved or changed by this reply"; no Gemini alert on
failure. If passages are ever left out: keep the definition of a hold week, and pass the snapshot into `chatLeadParts` (source pins in `chat_suffix_test.ts` and `coach_write_claim_wiring_test.dart`).
