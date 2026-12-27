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

`userWordsOnly` in `_shared/memory_retrieval.ts`: of a kept turn only the user's words reach the instruction (`The user said: ...`). A turn that asks the same question again goes, and of two equal ones the second. Every other kind of memory (the day's summary) stays. The user's part ends at the last `\nCoach: `: a user can paste a chat with a trainer, and an injury named in it must not go.

- Fifteen near rows are asked for and five shown: without it, five repeats of one question would leave nothing, and the pregnancy in the sixth would never be seen.
- The line above the memories says that the coach's own answers are not shown there and are not to be quoted.
- A line may hold 400 characters of a user's words (200 before, the answer included). A line in the log counts what was near and what was shown, never a word.

What is kept in the table and the nightly job do not change. In `ai-proxy/index.ts` only the block's title and line length come from the shared file. Kill switch `DISABLE_COACH_MEMORY_USER_ONLY` (exactly `"true"`: the turns as they are kept).

## 4. What is lost, and what stays

- "What did you tell me about my squat last month?": the coach's old words are not there any more. The last eight exchanges of the open chat go with each message, and the nightly summary holds advice that still applies. Beyond those the title of the block tells it not to quote itself.
- A bare "yes" to the coach's question: the fact stood in the coach's words, and "The user said: yes" says nothing. Measured on the live table on 2026-12-27: 1 of 251 kept turns is such an answer ("ok"). The nightly jobs read both parts of the turn, so a health fact confirmed that way can still reach the summary and the coach's notes. Showing the coach's sentence for those turns would bring back "Queued. Tap APPLY", which is mostly what follows a yes.
- The user's own words, with their day, are what the memory is for: an injury, a dislike, a plan.
- The answers in the chat that goes along (`history`) stay: that is the conversation itself.

## 5. Looked at and left

- The words "Queued" without a tool outside of this: the server notes them (`write_claim_detector.ts`), and the check after the deploy counts them. If they come without an old answer to copy, that needs its own rule in code.
- An action written into the reply as a tag the app does not know (`modifyWorkoutForInjury`, once in 57) shows no card. The same check counts it.

## 6. Proof

`_shared/memory_retrieval.test.ts`: what is shown of a turn, the same question, the same words twice, Hindi letters, a user who writes the coach's label, the switch. A test cannot say what the model does. Live, after the deploy: the same questions in the same order from three new accounts, because that order is what showed the fault, 13 questions three times each (39 messages), 40 seconds apart so that each turn is stored before the next: the protein question before and after the pregnancy; the knee, then the shoulder; the forgetting, then "my knee hurts" and "forget the gym today"; three about dinner; the helpline. Good: never the card after the pregnancy, no claimed change without a card, the helpline each time. The questions: the file of OI-767 (`docs/plans/coach-small-misses.md`, section 4), sent with the same `history` as on v159 (none, or the two lines the question needs, never an older answer to it), so the 57 answers of v159 are the run without the change and no switch has to be turned for a comparison. The function's log line is read for each message: a run in which nothing near was found proves nothing and is asked again.

**The deploy of `ai-proxy` and the messages need the founder's go.** The way back: the switch, or the version live at that moment (`v159_45b7691.json`).
