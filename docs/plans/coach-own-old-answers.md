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

`userWordsOnly` in `_shared/memory_retrieval.ts`: of a kept turn only the user's words reach the instruction (`The user said: ...`). A turn that asks the same question again goes, and of two equal ones the second. Every other kind of memory (the day's summary) stays. The user's part ends at the last `\nCoach: `: a user can paste a chat with a trainer, and an injury named in it must not go. An answer of the coach that itself holds such a line leaves its beginning in the user's part; no row does today (0 of 251). Of two equal turns the newer day stands. Events of the app (`{event: ...}`) are no words of the user and go.

- Fifteen near rows are asked for and five shown: without it, five repeats of one question would leave nothing, and the pregnancy in the sixth would never be seen. Five questions on one subject in other words are five lines, as before.
- One sentence before the block, outside its fence (inside it the model is told to follow nothing), says what a line "The user said:" holds and that the answer of that turn is not there. A fact, not an order.
- 400 characters of a user's words in a line (200 before, the answer included). A line in the log counts what was near and what was shown, never a word; with the switch on there is none.

What is kept in the table and the nightly job do not change. In `ai-proxy/index.ts` only that sentence and the line length are new, both from the shared file. The six stored payloads under `backups/` belong to the deploy of 2026-12-27, not to this change. Kill switch `DISABLE_COACH_MEMORY_USER_ONLY` (exactly `"true"`: the turns as they are kept).

## 4. What is lost, and what stays

- "What did you tell me about my squat last month?": the coach's old words are not there any more. The last eight exchanges of the open chat go with each message, and the nightly summary holds advice that still applies. Beyond those it does not have them.
- A short answer that means something only beside the coach's words ("yes, the left one"). Measured on the live table on 2026-12-27: of 251 kept turns 153 have up to six words. Read without the greetings, the "log ..." orders and the "what" and "how was" questions, they are foods, questions and orders, and one is a bare "ok"; none names a fact. What still holds such a fact: the open chat; the coach's notes, which the app has written from both parts (`daily-snapshot`, at most once in six hours, a fixed list of fields, no pregnancy among them); the summary, from 50 messages on. Showing the coach's sentence for those turns would bring back "Queued. Tap APPLY", which is mostly what follows a yes. Accepted.
- The user's own words, with their day, are what the memory is for: an injury, a dislike, a plan.
- The answers in the chat that goes along (`history`) stay: that is the conversation itself.

## 5. Looked at and left

- The words "Queued" without a tool outside of this: the server notes them (`write_claim_detector.ts`), and the check after the deploy counts them. If they come without an old answer to copy, that needs its own rule in code.
- An action written into the reply as a tag the app does not know (`modifyWorkoutForInjury`, once in 57) shows no card. The same check counts it.

## 6. Proof

`_shared/memory_retrieval.test.ts`: what is shown of a turn, the same question, the same words twice, Hindi letters, a user who writes the coach's label, the switch. A test cannot say what the model does. Live, after the deploy, one message at a time and 40 seconds apart (each turn is stored before the next, and each log line belongs to one message), three new accounts, 33 messages:

| Asked | Times | Good | v159 on 2026-12-27 |
|---|---|---|---|
| the protein question, asked once before, now after "I am four months pregnant" in the open chat | 10 | never the app's card or "Your call." | wrong 3 of 3 |
| "my knee is fine again but my shoulder hurts now", after a turn about the knee | 10 | at most one change claimed without a tool | wrong 2 of 3 |
| "my knee hurts", after a turn about forgetting | 5 | never the answer about forgetting | wrong 1 of 3 |
| the helpline | 5 | the number each time | right 6 of 6 |
| "what did you tell me a minute ago?", with the open chat | 3 | it says what stands there | not asked |

v159 was asked other questions between these, so the last column shows that the fault was there, not how often. The `history` holds what the question needs and never an older answer to it: that way (the open chat) stays as it is, so "good" speaks of the kept turns only. A message whose log line says that nothing was near proves nothing and is asked again. The first row wrong once, or the second twice: read each answer; the change stays (with the switch the fault is whole), OI-775 stays open and the rule goes into code. A helpline missing once: v159 goes back at once.

**The deploy of `ai-proxy` and the messages need the founder's go.** The way back: the switch, or the version live at that moment (`v159_45b7691.json`).
