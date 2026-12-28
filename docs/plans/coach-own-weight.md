# A body weight is not taken for a set (OI-781)

Diagnose `b3c95e`. Platform tier: `ai-proxy` only, no app code, no migration.

## 1. What happened

Live on `ai-proxy` v166, 2026-12-28, 08:29 IST: "I weigh 75 kg today and my shoulder hurts when I press." The card for the shoulder came. Beside it the model called `logSet`; the tool refused the call, and the coach asked the user for sets and reps. (Which name the model gave the exercise was not kept.) A body weight has no tool: it is logged with the `log_weight` tag in the answer, and the refusal did not say so.

## 2. The change

`_shared/own_weight.ts`, asked by `runToolLoop` before a call is queued: when the user says in this message what they weigh, and the model hands `logSet` exactly that number with no more than one repetition, nothing is queued, and the model reads `OWN_WEIGHT_IS_NO_SET`: this is what the user weighs, log it with its tag (named as the prompt names it), do not ask for sets or reps. One repetition counts too: it is what a model makes up to get past the refusal.

The code decides from the user's words and their number, not the model: "I weigh", "I weighed", "my weight (is, today, went down to ...)", the same in Hinglish and Hindi, with the number behind it. Nothing for a goal, for another day ("last year", "kal"), for somebody else, or when the number is named twice in the message. Whatever is not seen goes on as before.

**A first version** put a note behind every refused single set with a weight. "Deadlifted 140 today" would have got it too, and the app takes 20 to 300 kg for a body weight: a lift could have ended as one (review 1). It was taken out before it was merged.

**Accepted:** "I'm 75 kg today" and a weight in pounds are not seen. "I weigh 75 kg and did one rep at 75" names the number twice, so nothing changes.

Unchanged: the set tool, its description and sentences, the bounds it shares with the app.

## 3. Tests

`_shared/own_weight_test.ts`: 25 ways to say it, 27 that are none, the number and the repetitions, the whole turn with the shoulder's card, a lift without repetitions as before. 57 breaks on a copy, each red.

## 4. The deploy

No deploy of its own: it goes with the next change of the coach, by its own go; that change's plan takes these two messages into its check, from a throwaway PRO account: the one above, and "deadlifted 140 today, one set". Read in the answer and in its tags: the first has a `log_weight` tag of 75 and no question for sets, the second none, and a question for the repetitions. Way back: the version that is live before it.
