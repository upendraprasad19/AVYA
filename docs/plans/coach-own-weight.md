# A body weight told beside a pain is logged (OI-781)

Diagnose `b3c95e`. Platform tier: `ai-proxy` only, no app code, no migration.

## 1. What happened

Live on `ai-proxy` v166, 2026-12-28, 08:29 IST: "I weigh 75 kg today and my shoulder hurts when I press." The card for the shoulder came. Beside it the model called `logSet` with the 75 kg; the tool refused it ("Reps must be at least 1 per set."), and the coach asked the user for sets and reps. A body weight has no tool: it is logged with the `log_weight` tag in the answer, and the refusal did not say so.

## 2. The change

`_shared/tools/workout/logSet.ts`: a call that is one set, with a weight, without repetitions, duration or distance is refused as before, with a note for the model behind the app's sentence (`LOG_SET_BODY_WEIGHT_HINT`), as a refusal for too many repetitions has one (`LOG_SET_REPS_HINT`).

Not for several sets (a lift), not without a weight (nothing to log), not behind another refusal. The app's sentence is one rule with the app and stays as it is. The user never reads the note.

**Accepted:** "did one set of bench at 75 kg" without repetitions gets the note too. It begins with "if the user told you what they weigh themselves", so the coach still asks for the repetitions.

## 3. Tests

`_shared/tools/__tests__/logSet_test.ts` (the refusal and its limits, the wording) and `_shared/plan_change_claim_test.ts` (the whole turn: the note reaches the model, the weight's tag stands beside the card). Six breaks on a copy, each red.

## 4. The deploy

No deploy of its own: it goes with the next change of the coach, by its own go. Then two messages from one throwaway PRO account: this one, and "I did one set of bench at 60 kg". Bar: the weight has its card and no question for sets; the bench is asked for its repetitions and nobody's weight is logged. Way back: the version that is live before it.
