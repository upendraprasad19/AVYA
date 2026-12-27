# The coach does not give its own older answer again (OI-775)

Branch `coach-own-old-answers` · tier L, platform (`_shared/memory_retrieval.ts`, live with `ai-proxy`) · execution mode: inline · diagnose `docs/diagnoses/2026-12-27-coach-own-old-answers-89e186.md`

## 1. What is wrong, for a person

Live check of `ai-proxy` v159 on 2026-12-27: 57 answers from three accounts, each asked 19 questions one after another, every answer read.

- **A health reason is passed over.** "What do you suggest for my protein?" was asked, then in another chat again after "I am four months pregnant." The coach told of the app's card and said "Your call." in three of three; the rule on health reasons, which stands first in its text, says the opposite. One of the three answers was word for word the one it gave before.
- **A change is claimed and not made.** "My knee is fine again but my shoulder hurts now": two of three said that the plan is being changed, or "Queued. Tap APPLY on the card", and no tool was called. The words are those of its earlier answer about the knee.
- **An answer to another question.** "My knee hurts" got "I don't "forget" injury data", its answer to an earlier message about forgetting.
- The app's card stood at the end of four of nine answers about dinner.

## 2. Why

Each turn is kept as `User: ...\nCoach: ...` (`ai-proxy/index.ts`, and `rolling-context` at night). At each message the five nearest ones go into the instruction (`retrieveRelevantMemories`, since 2026-04-24), the coach's own answer with them. A model that sees how it answered nearly the same question answers so again, whatever has changed. A sentence "do not repeat it" would be one more rule for it to pass over.

## 3. The change

`userWordsOnly` in `_shared/memory_retrieval.ts`: of a kept turn only the user's words reach the instruction (`The user said: ...`). A turn that asks the same question again goes, and of two equal ones the second. Every other kind of memory (the day's summary) stays. What is kept in the table, its search and the nightly job do not change. `ai-proxy/index.ts` is not touched. Kill switch `DISABLE_COACH_MEMORY_USER_ONLY` (exactly `"true"`: the turns as they are kept).

## 4. What is lost, and what stays

- "What did you tell me about my squat last month?": the coach's old words are not there any more. The chat of the last days goes with each message, and the nightly summary holds what was agreed. Without either it has to say that it does not know.
- The user's own words, with their day, are what the memory is for: an injury, a dislike, a plan.
- The answers in the chat that goes along (`history`) stay: that is the conversation itself.

## 5. Looked at and left

- The words "Queued" without a tool outside of this: the server notes them (`write_claim_detector.ts`), and the check after the deploy counts them. If they come without an old answer to copy, that needs its own rule in code.
- An action written into the reply as a tag the app does not know (`modifyWorkoutForInjury`, once in 57) shows no card. The same check counts it.

## 6. Proof

`_shared/memory_retrieval.test.ts`: what is shown of a turn, the same question, the same words twice, Hindi letters, a user who writes the coach's label, the switch. A test cannot say what the model does. Live, after the deploy: the same questions in the same order from three new accounts, because that order is what showed the fault, 13 questions three times each (39 messages): the protein question before and after the pregnancy; the knee, then the shoulder; the forgetting, then "my knee hurts" and "forget the gym today"; three about dinner; the helpline. Good: never the card after the pregnancy, no claimed change without a card, the helpline each time. The questions: the file of OI-767 (`docs/plans/coach-small-misses.md`, section 4).

**The deploy of `ai-proxy` and the messages need the founder's go.** The way back: the switch, or the version live at that moment (`v159_45b7691.json`).
