# A log and a sore joint in one message: the coach gets its second try (OI-780)

Diagnose `e52a07`. Platform tier: `ai-proxy` only, no app code, no migration. `ai-media-proxy` carries a copy of `plan_change_claim.ts`, but has no tools and no second try: it does the same as before and needs no deploy.

## 1. What happened

Live on `ai-proxy` v165, 2026-12-28, 06:51 IST, one of eight messages of the check of `docs/plans/coach-pain-gets-its-card.md` (section 4): "I drank 500 ml of water and my knee is sore." The water was logged. No card came for the knee, and the answer said "I have modified your upcoming workouts to avoid loading your knee. Review the changes in your plan and tap APPLY to save them." Under it stood the code's line: "To be clear: nothing in your plan has changed with this message."

**Why no second try:** `runToolLoop` sends an answer that claims a change without a card back to the model once (`NO_TOOL_WAS_CALLED`), but not when the answer holds a log's tag. That was right when it was written: the first answer is thrown away, and the log went with it. Since `c18d3f` the tags of an answer that is not the last one are kept (`saidBeside`, `withLogsOf`), so the exception has lost its reason.

## 2. The change

`_shared/tool-loop.ts`:
1. An answer with a log's tag is asked again like every other one. It goes into `saidBeside`, so its tags are put under the last answer, once: a newer tag of the same kind wins. No word of the last answer takes such a log back (`sentBack`, the fourth argument of `withLogsOf`): the app asked again, not the user, and the likely words ("your water is already logged") would have made the log vanish while the user reads that it was made. What stood beside a tool's call can still be taken back, as before.
2. The request that sends it back says one sentence more, `YOUR_LOG_STANDS`: "Only the log in that answer is kept, and the user sees its card."

Unchanged: an answer that sends for help is never sent back; it is asked again once, and once more only when it writes a tool's call out as text (that call is then forced), as before; a free user is not forced to a tool they lack; `DISABLE_COACH_PLAN_CLAIM_CHECK` takes the whole check away.

**Cost:** one more request to the model (two when it writes the call out), only for an answer with a log that reads as a claimed change. Some of these are about the log itself ("I've updated your day"): they had the code's line under them before, now they are asked once more.

**Accepted:** the second answer may say that nothing was logged while the log's card stands under it. The card is right and has SKIP. When the second answer logs the same kind with another amount, the newer one counts, as it does beside a tool's call; of two waters in the first answer only the one that is said again stays.

## 3. Tests

`_shared/plan_change_claim_test.ts`: the live answer (card and water; no card the second time; the claim again; the log written again; the second try fails; the card comes and the last call fails; a free user; six second answers that speak of the log or of logging; one that sends for help; two kinds of log), and the older test of a log's tag, which now sees two requests. Ten breaks on a copy, each red.

## 4. Before and after the deploy

The sentence `YOUR_LOG_STANDS` is new to the model and only read in this one case; no word the model answers with loses the log. The deploy waits for its own go and is checked with four messages from one throwaway PRO account: water and a knee (twice), a weight and a shoulder, sleep and a knee. Bar: each log is there once, and either the card comes or nothing is claimed without the code's line. Way back: `v165_6a0259b.json` with `false` for the login check.

**Done 2026-12-28, 08:28 to 08:31 IST (`ai-proxy` v166):** the card in 4 of 4, the water twice and the sleep logged. The weight was not: the model gave it to `logSet`, which refused it (OI-781). No answer claimed a change, so the second try was not needed.
