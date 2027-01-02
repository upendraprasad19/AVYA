# A body weight is not taken for a set (OI-781)

Diagnose `b3c95e`. Platform tier: `ai-proxy` only, no app code, no migration.

## 1. What happened

Live on `ai-proxy` v166, 2026-12-28, 08:29 IST: "I weigh 75 kg today and my shoulder hurts when I press." The card for the shoulder came. Beside it the model called `logSet`; the tool refused the call, and the coach asked the user for sets and reps. (Which name the model gave the exercise was not kept.) A body weight has no tool: it is logged with the `log_weight` tag in the answer, and the refusal did not say so.

## 2. The change

`_shared/own_weight.ts`, asked by `runToolLoop` before a call is queued: when the user says in this message what they weigh, and the model hands `logSet` exactly that number, nothing is queued, and the model reads `OWN_WEIGHT_IS_NO_SET`: this is what the user weighs, log it with its tag (named as the prompt names it), do not ask for sets or reps. Repetitions do not change that when nobody named them: a model makes them up to get past the refusal.

The code decides from the user's words and their number, not the model: "I weigh", "I weighed", "my weight (is, today, went down to ...)", the same in Hinglish and Hindi, with the number behind it. Nothing for a goal, for another day ("last year", "kal"), for somebody else, for pounds or stones, or when the number or the weight is said twice in the message. Whatever is not seen goes on as before.

A lift, a walk or a hold stays what it is (review 2):

- a call with a duration or a distance is never stopped;
- nothing is stopped when the message tells of a set ("rep", "set", "once", "single", "baar");
- nothing is stopped when the message holds the whole name of the exercise the model gave;
- "my weight" is also what lifters call the load ("my weight is 60 for biceps"), so there a call is stopped only when its exercise has no name but a body weight's ("Body weight", "Weigh-in");
- a call with two or more repetitions is stopped only when what they weigh is the only number in the message and no word of the exercise is in it.

**A first version** put a note behind every refused single set with a weight. "Deadlifted 140 today" would have got it too, and the app takes 20 to 300 kg for a body weight: a lift could have ended as one (review 1). It was taken out before it was merged.

**Accepted**, all of them go on as before the change: "I'm 75 kg today"; pounds; a message in which "yesterday", "last" ("since last week"), "earlier", "kal", "once" ("once I press"), "set" or "single" stands anywhere; "my weight is 75" when the model gives the call the name of a lift; "I weighed 80 in March, I weigh 75 now". The other way round: "I weigh 75 kg and did a walk today" is stopped when the model gives the walk ("Brisk Walk") those 75 kg and no distance. The weight is logged, the walk is not asked for; the tool tells the model to send 0 there.

Unchanged: the set tool, its description and sentences, the bounds it shares with the app.

## 3. Tests

`_shared/own_weight_test.ts`: 33 ways to say it, 56 that are none, 29 pairs of a message and an exercise, the number and the repetitions, the whole turn with the shoulder's card, a lift and a walk as before. 122 breaks on a copy, each red.

## 4. The deploy

No deploy of its own: it goes with the next change of the coach, by its own go; that change's plan takes these two messages into its check, from a throwaway PRO account: the one above, and "deadlifted 140 today, one set". Read in the answer and in its tags: the first has a `log_weight` tag of 75 and no question for sets, the second none, and a question for the repetitions. Read too: the arguments of a refused `logSet` in the stored `tool_calls` (they were not kept on 2026-12-28; should the weight in them be 0, this rule does not see the case and OI-781 stays open), and that the answer does not repeat the note. The other cases are decided by code and pinned by the tests, so no message is spent on them. Way back: the version that is live before it.

**Done 2026-12-28, 11:14 IST:** `ai-proxy` v167 from main 859e20951, by the founder's own go, so that they can try it in the web app. Both messages read, the account deleted. The first: the shoulder's card, a tag of 75, no question. The second: no tag for a body weight; the coach did not ask for the repetitions but showed a card with one, to be confirmed. The arguments of the refused call: `log_weight`, 75, one set. That name closes the open question of section 1 and opens the second half of OI-781 ("my weight is 75"). Way back: v166.
