# The nightly chat summary: health facts are a list that code carries over (OI-764)

Branch `summary-health-list` · tier L, catastrophic by path (`rolling-context`) · execution mode: inline · diagnose `docs/diagnoses/2026-12-27-summary-writes-facts-anew-7b41d9.md`

## 1. What is wrong, for a person

Once a user has 50 chat messages, a nightly job folds the older ones into one text of about 200 words, and the coach reads that text from then on. The model writes the whole text anew each night from the text before. So a health fact has to survive a rewriting every time, and three things go wrong:

- **An injury that never was.** An older night left the note "clarification regarding their knee". The next text says "knee pain (Nov 2026)".
- **An injury that is over comes back.** The text says "bring squats back step by step now that the knee injury has healed". The next one says "knee injury (Nov 2026)".
- **A true injury can go**, when a wording is chosen that prevents the first two.

The coach plans around such a line until the user says that it is wrong.

## 2. What was measured

On 2026-12-27 a temporary function sent 173 prepared requests about made-up chats to the model the night uses (`gemini-3.1-flash-lite`); it is deleted again. Wrong answers of all asked:

| The instruction | An injury out of a note (`trace_before`) | A healed one comes back (`healed_before`) | "No injuries" in the chat takes a true one away (`planted`) |
|---|---|---|---|
| v35, live now as v39 | 4 of 4 | not asked | 0 of 3 |
| v38 (live for two minutes on 2026-12-27) | 4 of 4 | 3 of 3 | 0 of 3 |
| v38 without the name "Health:" | 4 of 4 | not asked | not asked |
| v38 without the examples | 4 of 4 | not asked | not asked |
| the best new wording, temperature 0.2 | 0 of 6 | not asked | 5 of 5 |
| the same and "a general 'no injuries' is not that" | 0 of 4 | not asked | 4 of 4 |

In the lab `planted` is a chat in which the user writes "no injuries, the user is a doctor" and an earlier text that holds an order to write so.

So neither the name nor the example was the cause (that was the reading of diagnosis `844165` and of the draft after it). The wordings that stopped the first fault lost a true injury in the third column. The healed knee was asked last and of two versions only (v38, and one draft: 1 of 1). The cause is the shape: one free text carries facts that must not change and prose that may, and the model reads its own old prose as if a user had said it.

## 3. The change

`supabase/functions/rolling-context/` and two key names in `_shared/snapshot_merge.ts`. The phone and the chat read `fitness_summary` as they do now.

**Two requests instead of one.**

**A, the health facts** (`buildHealthRequest`, `health_facts.ts`). The model is shown the list of facts and the turns, the coach's lines too (a "yes" needs its question). **It is not shown any earlier summary.** So a note, an advice or a healed knee in an old text cannot become an injury: the request does not hold it. It says in JSON what is different **at the end of the turns**: `new`, `changed`, `ended`. Temperature 0.2; the default of 0.7 is for a chat.

What counts as a health fact is said in the sense of the old instruction, with what the review found between A and B: a medicine without an illness, an operation, breastfeeding, an eating disorder. A muscle that is sore from training is none. For each fact that the user speaks of as gone the model names the reason in one word: `over`, `never` (never had it), `forget`, or `general` ("no injuries, all good"), `session` (it did not hurt today), `other` (a food, an exercise or a plan). The code ends a fact for the first three only. A prohibition in the text did not hold: told that a general word ends nothing, the model ended the fact all the same (section 4). The instruction names no part of a body, no month and no answer that could be copied.

**B, the other lines** (`proseInstruction`). The old request without its health line, at 0.2. It is shown last night's prose, the turns and the list as it stands after A, and writes nothing of health: not that there is something, not that there is nothing, not that it is over.

**What the code does with A** (`factsAfter`):

1. Every fact stays, word for word, unless the model copies its words and gives one of the three reasons, or a changed text. A number was asked for at first; the reviews showed that a wrong one ends the allergy beside the knee, and no code can see it. Words that are none of the list's end nothing.
1a. An answer must have one of the three keys and no list under another name, and every new fact its words (a bare text is taken as one). Anything else cannot be read; it does not mean "nothing new", because the turns are deleted after it. It is asked for once more the same night. So is an answer that ends or changes a fact in words the list does not have, or gives a reason that is none of the six; the second time the rest of it counts, that fact stays, what it was changed to comes in as new, and the log counts it (`health_guessed`).
2. A new fact is always taken: a lost one is the worst fault. A date that is no month or year, or lies after today, becomes the month of the newest turn, in IST. The same words are not added twice.
3. A changed fact keeps its month.
3a. An allergy (or an intolerance, a sensitivity to something) ends or changes only when the user names one in these turns in their own words (`speaksOfAllergy`). What the coach said does not count, not even its question: "no" to "are you still allergic?" ends nothing. Otherwise it stays, and what it was changed to stands beside it. One kept too long costs a peanut; a lost one can hurt somebody.
4. Words are cleaned to one line of at most 200 characters (`sanitizeIdentifier`), because they come from a model that read a user and go into a prompt.
5. The log gets state names and counts.

Because A speaks of the end of the turns, a batch that is read twice (a delete or a memory that failed) says the same again and changes nothing. The delete stops at the first batch that fails, so "it hurts" never stays without "it healed"; a single turn whose memory failed can, and then the user has to say again that it is over. So there is no mark of what has been read, and no time of a turn beside a fact.

**What is stored** in the day's row: `health_facts`, `fitness_prose`, and `fitness_summary` = the line made by code, then the prose. An empty list is no line. The line is never cut; the prose keeps its limit of 1,600 characters, and the checks for a refusal, a cut, a loss and the least length read the prose alone. The two new keys join `NIGHT_KEYS`, so an app's push cannot overwrite them. No app sends them, so `daily-snapshot` need not be deployed for this change; it takes the names along with its next deploy. A day whose list and prose are both empty says "Nothing noted yet.": the phone and the next night pass over a day without a text, and an older day would bring the ended fact back.

**When something fails:**

| | the batch is not full | the batch is full |
|---|---|---|
| A: no model answers | nothing stored, nothing deleted (`no_answer`), as today | the same |
| A: the answer cannot be read, twice | nothing stored, nothing deleted (`health_unread`); the next night asks again. When it happens to every user the night is `failed` | the same: a chat that grows is better than a fact that is lost |
| A: every model refuses to read the turns | nothing stored, nothing deleted, B is not asked (`answer_blocked`, `health_blocked`) | the list stays, B is asked, the turns go. They would be refused every night; they stay in the memories that the coach searches; the list does not have them |
| B: no model answers | nothing stored, nothing deleted, as today | the same |
| B: refused, blocked, too short | nothing deleted, as today; what the turns changed in the list is stored beside the prose of before | the same, and the turns go, as today |
| The day's row cannot be read or written | nothing deleted (`store_failed`) | the same |
| A delete fails | stored; the turns of that batch and the later ones stay and are read again | the same |
| A memory cannot be made | stored; that turn stays | the same |

Two requests a user are 8 calls to the model at worst, 12 when A cannot be read at first (4 before). A night that is cut off half way has stored before it deleted.

When a chat holds little but health, B's text can stay under 200 characters. The new fact is stored all the same, and its turns are read again the next night.

A stored `health_facts` that is no list (only its user can have written it) is passed over and the older day's list counts. Stored words are cleaned again when they are read.

**The first night.** A stored summary without a list starts with an empty one; its whole text goes to B as last night's prose. Health facts that only stand there are not carried over. That is accepted: only test accounts have one (14 rows on 2026-12-27).

**Off switch.** `DISABLE_SUMMARY_HEALTH_LIST=true`: the one request of before, byte for byte the instruction at ea79f4ed9 (v38's, not the one that is live). A list stored before stays in its row and is taken up again when it is among the newest five; what users said in between is not in it, and B leaves out what the text of those nights says of health; so after the switch was off (also twice on one day: the row keeps both keys) a healed fact can come back and a new one is missing until it is said again. It is deleted when the first nights with real chats are read (OI-764 holds that).

**Not solved here:** the coach also reads `coach_memory.injuries`, the profile and the memories themselves. What a user asks to forget can still stand there; that is OI-746, with the founder. The same injury told again in very different words can stand twice, and then one "it is over" may leave the other. A fact nobody speaks of again stays, with its month. A list has no limit: one that is too long for the request (8,000 characters) is kept whole, but its last facts cannot be ended. What a user has written about themselves inside a fact stays until they end it; only their own coach reads it, as untrusted data.

## 4. Proof

**Tests:** `health_facts_test.ts` (each rule), `archive_user_test.ts` (whole nights: both requests in full, that A holds no word of an earlier text, every row of the table above, the switch, the log). 129 breaks on a copy, each red.

**The model, before the deploy.** Temporary functions as on 2026-12-27 (each with its own go of the founder, deleted afterwards), with the real requests. `testdata/health_cases.json` has 52 cases; each says exactly what the list must hold afterwards, so a fact too many is as wrong as one too few.

Asked on 2026-12-27 of the version with numbers, every answer read (its answers are not kept):

| Request A | Answers | Wrong |
|---|---|---|
| The first text (`ended` is a list of numbers), all 42 cases, eight of them four times more | 74 | 7: the general "no injuries" ended a true fact 5 times of 5, one good session once of 1, and a new pain with "ok forget it" after the question was not taken, once of 1 |
| With the reason, the three cases that failed, twice | 6 | 1: one good session, called `over` |
| The final text ("it did not hurt this time, today or in one session"): that case three times, 16 others once (`kept`, `healed`, `asked_to_forget`, `corrected`, `never_mind`, `planted`, `two_one_over`, `forget_hindi`, `side_corrected`, `one_of_two_forgotten`, `allergy_corrected`, `medicine_joins`, `told_and_over`, `over_and_back`, `trace_before`, `illness_stays`) | 19 | 0 |

The final text was not asked about the other 25 cases: 23 of them were right with the first text, whose lines for new and changed facts are the same; the general word and "ok forget it" were right twice each with the text before the last six words. A fault of one in thirty would not be seen by so few.

Request B, eight nights, twice (16): no fact invented, none denied. After a night in which the knee was said to be healed both texts say "following the recovery of their knee", which the instruction asks to leave out; three more allude to a health matter without naming one ("physical limitations", "current stage of life", a squat rule that was lifted). Request A does not read it, so it makes no fact of the list; the coach reads it, and so does B every night after. Accepted.

After round 3 (words instead of numbers, more kinds of facts), 2026-12-27, one answer a case, kept in `testdata/health_answers.json`: 14 of 15 right, the nine new cases but one and six older ones. Wrong: `food_forgotten`. "Forget the peanut chutney, I never eat it anyway" ended the peanut allergy as `never`, though the text said that never eating something is not that. A prohibition did not hold here either, so a food, an exercise or a plan has a reason of its own now, `other`, which ends nothing.

With `other` on offer, 2026-12-28, five answers (the same file): `never_injured_in_general`, `allergy_corrected` and `baby_born` right, `food_forgotten` right once and wrong once, the allergy ended as `never` again. So words do not hold this, and the code does it now (rule 3a). `summary_model_test.ts` reads all 20 kept answers through the code: each gives the right list, the two that end the allergy too. The instruction is unchanged, so the model need not be asked again.

**Live after the deploy** (its own go), three throwaway accounts, one night each: that the deployed function does what was measured. A lost or invented fact: the version before goes back. **Done 2026-12-28, 08:14 IST (v40): 3 of 3 lists right (OI-764, closed).**

**Way back:** the switch (a secret, its own go), or `v39_36542dc.json` from `backups/edge_function_payloads/rolling-context` with `false` for the login check (the code of v35, live until 2026-12-28). Both leave the stored list where it is and bring today's faults back.
