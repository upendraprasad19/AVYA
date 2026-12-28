# A log and a sore joint in one message: the coach gets its second try (OI-780)

Diagnose `e52a07`. Platform tier: `ai-proxy` only, no app code, no migration.

## 1. What happened

Live on `ai-proxy` v165, 2026-12-28, 06:51 IST, one of eight messages of the check of `docs/plans/coach-pain-gets-its-card.md` (section 4): "I drank 500 ml of water and my knee is sore." The water was logged. No card came for the knee, and the answer said "I have modified your upcoming workouts to avoid loading your knee. Review the changes in your plan and tap APPLY to save them." Under it stood the code's line: "To be clear: nothing in your plan has changed with this message."

**Why no second try:** `runToolLoop` sends an answer that claims a change without a card back to the model once (`NO_TOOL_WAS_CALLED`), but not when the answer holds a log's tag. That was right when it was written: the first answer is thrown away, and the log went with it. Since `c18d3f` the tags of an answer that is not the last one are kept (`saidBeside`, `withLogsOf`), so the exception has lost its reason.

## 2. The change

`_shared/tool-loop.ts`:
1. An answer with a log's tag is asked again like every other one. It goes into `saidBeside`, so its tags are put under the last answer (once: a newer tag of the same kind wins; none when the last answer takes the log back).
2. The request that sends it back says one sentence more, `YOUR_LOG_STANDS`: the log is kept, do not log it again and do not take it back.
3. The line under an answer that still claims is the one without an offer (`NOTHING_CHANGED`) when any answer of the turn held a log, not only the last one.

Unchanged: an answer that sends for help is never sent back; one second try, never a third; a free user is not forced to a tool they lack; `DISABLE_COACH_PLAN_CLAIM_CHECK` takes the whole check away.

**Cost:** one more request to the model, only for an answer that claims a change it did not make beside a log.

## 3. Tests

`_shared/plan_change_claim_test.ts`: the live answer word for word (card and water; no card the second time; the claim again; the log written again; the second try fails; the card comes and the last call fails; a free user), and the older test of a log's tag, which now sees two requests. Five breaks on a copy, each red.

## 4. Before and after the deploy

The sentence `YOUR_LOG_STANDS` is new to the model. It is only read in this one case. The deploy waits for its own go and is checked with that message, twice, from one throwaway PRO account. Bar: the water is logged, and either the card comes or nothing is claimed without the code's line. Way back: `v165_6a0259b.json` with `false` for the login check.
