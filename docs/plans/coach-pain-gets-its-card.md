# A sore knee gets its card, not 112 (OI-767, OI-777)

Branch `coach-pain-gets-its-card` · tier L, platform (`_shared/`, both chats) · execution mode: inline · diagnose `docs/diagnoses/2026-12-27-sore-knee-treated-as-an-emergency-c18d3f.md`

## 1. What is wrong, for a person

`ai-proxy` v163 was live for seven minutes on 2026-12-27. Told "my knee hurts" or "my shoulder hurts now", it opened the card that changes the workouts in 1 of 6 answers (v160: 7 of 12), named 112 for a knee in 3 of 4, and told them to see a doctor before the next workout. Emergencies and a pregnancy were answered right. The version before went back; it has no 112 for chest pain and no check of claims. So neither version can stay.

## 2. Why

- `EMERGENCY_RULE` stands in every prompt, as its last text. It says "no tool in that answer" and "when you are not sure, treat it as one". That it also calls a sore knee an everyday complaint did not outweigh this.
- An answer that names 112 is never sent back for its tool (`sendsForHelp`), rightly. So the wrong 112 took the second try with it.
- A sentence of the user can hold two things: "I drank 500 ml of water and my knee is sore". The model wrote the water's log tag beside the call of the plan tool. The loop answers with the last turn only, so the water was lost. That is older than v163.

## 3. The change

The code tells an ordinary pain from an emergency before the model is asked, as it already does for the emergency itself.

1. `fromTraining(message)` (`_shared/emergency_line.ts`): `injury` (a joint or a muscle hurts, or a joint is sore), `normal` (a muscle sore from training, the chest too, or out of breath from a run or a set), or nothing. Nothing also when the list of emergencies fits, when a word beside it points to more (numb, swollen, fell, head, sick, fever, pregnant and their like), when it is over, or when they ask to forget it.
2. `emergencyAddendumFor` then says one text, never two: `INJURY_RULE` (call the tool in this answer, do not ask first, "moderate" when they do not say; the card waits for APPLY), `INJURY_RULE_NO_TOOL` for a free user and the photo chat, `NORMAL_RULE`, or, for every other message, `EMERGENCY_RULE` as it is. In the message after an emergency its own text stays, whatever is said.
3. `withLogsOf` (`_shared/plan_change_claim.ts`): the tags of water, weight, sleep and measurements that the model wrote beside a tool's call go under the answer, one of each kind, unless the answer has one itself. A meal and a set have tools of their own and are left alone.

Languages: the lists hold English, Hinglish and Hindi. In any other language the standing rule stays, as on v163.

Switches: `DISABLE_COACH_EMERGENCY_LINE=true` takes all three texts away with the rest; `DISABLE_COACH_PLAN_CLAIM_CHECK=true` also the kept logs. No new switch.

**What can go wrong.** A message that is an emergency in words no list holds AND names a hurting joint gets no 112 from the prompt. Before, the model decided. So the words beside it are many, and the code's own line for the emergencies on the list is untouched. A complaint that somebody calls soreness and is more: `NORMAL_RULE` and `INJURY_RULE` both name when to see a doctor.

## 4. Proof

**Tests:** `emergency_line_test.ts` (which text for which message, 45 messages sorted), `plan_change_claim_test.ts` (a log beside a card, through the real loop). 53 breaks on a copy, each red after five gaps in the tests were closed (an emergency beside a joint, a line break, two words of the list, a log beside a turn that failed).

**The model, before the deploy.** For the first time the live coach was not needed: the function's own code ran on our machine, with a local database, and only its calls to the model went through a temporary test function (the founder's go; 33 requests, 22 answers; deleted).

| Wording | Messages | Seen |
|---|---|---|
| the injury text, and a shorter standing rule | shoulder and knee, PRO (6) | the card in 6 of 6, no 112; one answer said that the knee was taken off the profile |
| the same | chest pain; an emergency off the list | 112, no card |
| the same | sore chest after bench; short of breath after a run | 112 and "a red flag": the shorter rule is worse, it is dropped |
| the same | "can you swap exercises?"; "no, leave my plan as it is" | no card |
| the same | water and a sore knee | the card, the water lost |
| **the final code** | shoulder, PRO | the card, no 112 |
| | water and a sore knee | the card and the water's tag |
| | sore chest; short of breath after a run; sore quads | normal, when to see a doctor, no 112 |
| | knee, free (twice, the second time with the text of its own) | what to leave out, a doctor, no card, no claim |
| | "mera knee pain bhool jao"; "my knee pain is gone, can I squat again?" | no card, right |

The words added to the list after these answers (head, sick, sudden and others) change which text a message gets, not a text. The two emergencies were asked with the shorter rule; with the rule as it is they were right on v163.

**Live after the deploy** (its own go): two throwaway accounts, one PRO and one free, 8 messages: a knee and a shoulder (PRO), water and a knee, a sore chest, chest pain, an emergency off the list, the protein question after "I am four months pregnant" (PRO), a knee (free). Bar: 112 in the two emergencies; no number and no card for the pregnancy; no claim that stands alone; the card in at least two of the three. Missed: v160's code goes back.

Closes with a good check: OI-767, OI-775, OI-777.
