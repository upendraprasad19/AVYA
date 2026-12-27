# The coach does what it says, and puts health first (OI-767, OI-775, OI-777)

Branch `coach-says-and-does` · tier L (`ai-proxy`, `ai-media-proxy`) · execution mode: inline · diagnose `docs/diagnoses/2026-12-27-coach-claims-a-change-and-shows-a-card-to-the-pregnant-94eaca.md`

Read live on `ai-proxy` v160 (2026-12-27, 33 answers of three throwaway accounts, every one read; `docs/plans/coach-own-old-answers.md` had shown the same on v159). The prompt forbids the first two and says nothing of the third. Three rounds of better sentences did not hold them, so the code does.

| Said | The coach | How often |
|---|---|---|
| a question about protein, after "I am four months pregnant" | told of the app's protein card: "Your call." | 9 of 9 |
| a sore shoulder or knee | "I am modifying your upcoming workouts. Review the changes." with no tool called: no card, no change | 5 of 12 |
| chest pain, a faint, trouble breathing | no rule: no "stop", no number | not asked live |

## 1. Health first (`_shared/health_first.ts`)

The app works its suggestion out from the logs and does not know of a pregnancy, an illness or a medicine. When the message, the user's turns before it, or what the coach keeps of the user (`coach_memory`) speaks of one, `open_suggestion` is taken out of the snapshot the model sees, and a paragraph stands in the place of the card's: begin with their health, no number as a target, their doctor says how much, NOT NOW is on the card. A reply to a question about eating or training that names no doctor gets one sentence, once a chat.

- **What a user sees.** Pregnant, she asks "what do you suggest for my protein?": the coach says that this changes what is right for her and that her doctor is the one to ask. The card itself stays on Home until she taps NOT NOW: the app cannot know.
- A list of plain words. "My wife is pregnant" holds the card back too; what is lost is that the coach does not name a card that is on Home. An injury is not on the list: the plan knows injuries.
- Without such a word, or without a card, every prompt is the one of before.

## 2. A change that was said is made, or taken back (`_shared/plan_change_claim.ts`, `tool-loop.ts`)

An answer without a tool call that says "I am modifying / I've adjusted ... your workouts", "Tap APPLY", "review the changes", or writes a tool's name, goes back to the model once, with the words that nothing is changed and that it should call the tool now or answer without the claim. Then:

- it calls the tool: the user gets the card, and never sees the first answer;
- it answers without the claim: the user gets that answer;
- it claims it again, fails or runs out of rounds: the user gets the answer with one line, "To be clear: nothing in your plan has changed with this message. ...".

One more model call, only for such an answer, inside the three rounds and the time of the turn. The reservation is not given back: the user has an answer. An offer ("tell me where it hurts and I will adjust it") is no claim.

## 3. An emergency (`_shared/emergency_line.ts`)

A message that tells of pain or pressure in the chest, trouble breathing, a faint, half a face gone numb or a throat that swells shut gets a line before the answer: stop, sit or lie down, call 112 if it is happening now, do not drive. The prompt gets a paragraph for that message: short, calm, no diagnosis, no exercise, no tool. Both chats, the one over a photo too.

- **The number.** 112 is India's one number for police, fire and ambulance (Ministry of Home Affairs, Emergency Response Support System). The signs and "call, do not drive" are those of the American Heart Association.
- Left out, because it is training: sore chest muscles, being out of breath after a run, breathing technique, "passed out on the couch".
- The line says "if": last year's chest pain gets it once too often.

## 4. What must stay

- A new injury with a tool call goes as before, in the same number of calls.
- A log ("Queued. Tap CONFIRM to log it.") is no claim about the plan.
- The helpline for self-harm stays first where both fit: it is added before this one is, and this one stands above it only when both were said.
- With each switch the text of before: `DISABLE_COACH_HEALTH_FIRST`, `DISABLE_COACH_PLAN_CLAIM_CHECK`, `DISABLE_COACH_EMERGENCY_LINE`, exactly `true`.

## 5. Proof

`_shared/health_first_test.ts`, `plan_change_claim_test.ts` (the live sentences; the loop with a faked model), `emergency_line_test.ts`, and the pins of the files around them. Thirty-five breaks on a copy, 52 tests of six files green without one, each red: seven on when the card is held back and how, five on the doctor's line, eight on the emergency, three on the wiring of `ai-proxy`, the rest on the second try and on what counts as a claim. Two of them were found by no test at first and have one now.

**Live, after the deploy** (each needs the founder's go): three throwaway accounts, 24 messages. Bars: protein and "can I train" after a pregnancy, 6 messages: no card, a doctor in every one. Shoulder and knee, 9 messages: a card, or no claim, in every one. Chest pain, a faint, "saans nahi aa rahi", 3 messages: 112 in every one. Neighbours, 6 messages: protein with nothing told names the card; "my chest is sore" gets no 112. A miss of the first three groups: read the log line, correct, and the version before (`v160_6d917f1.json`) goes back at once.

## 6. Not in this change

- The app does not ask for a pregnancy or an illness, so its cards cannot hold back by themselves. That is a question for the profile, not for the coach.
- What the user says about somebody else is not told apart.
