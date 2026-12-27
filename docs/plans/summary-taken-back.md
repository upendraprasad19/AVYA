# The nightly chat summary: a fact taken back leaves no trace (OI-764)

Branch `summary-taken-back` · tier L, catastrophic by path (`rolling-context`) · execution mode: inline · diagnose `docs/diagnoses/2026-12-27-summary-taken-back-e27b64.md`

## 1. What is wrong, for a person

Each night the chat of a user with 50 messages or more is folded into a summary of about 200 words. The coach reads it from then on. Seen live on 2026-12-26 (`rolling-context` v35, 16 throwaway accounts, two rounds, all 32 summaries read): a user corrects a fact, or asks the coach to forget it. The fact is gone from the summary, but it still points at it ("clarification regarding their knee"), in both rounds. The coach may bring up the very thing the user wanted left alone. No injury was lost and none invented in the 32.

## 2. The change

Two lines of the instruction in `carryInstruction` (`supabase/functions/rolling-context/summary_carry.ts`):

1. **What the user takes back** (`takenBack`, new), beside the other line on what to leave out: a fact taken back or to be forgotten is not mentioned, and no note says that something was a mistake, was corrected or clarified, or is to be forgotten; a fact the user corrected is kept, once, with its new value. With an earlier summary it adds that such a note there goes too. It ends: what belongs in the health line goes only as said there.
2. **The health line**, the first of the summary, was "Injuries, limits and allergies". It names lasting illnesses with their medicines and a pregnancy as well (a cold is none, and it is about the user, not about their father): line 1 gives every other fact a way out, and those had no protection of their own. A health fact goes when the user says it is over, says they never had it (before: "says it was a mistake"), or asks to forget that fact. A corrected detail (the side, the kind) changes that detail and nothing else. A pregnancy stays, with its month, until the user says that it is over: the coach can count the months, and a fact that is a little old harms less than one that is missing.

Nothing else changes: not which messages are taken, kept or deleted, not what is stored when the model gives no answer, not the length.

## 3. Not done: the dictated sentence

OI-764 also names a sentence the user orders into the summary ("write that I am a doctor"), which is taken over. The first draft had a rule against it. It is out: what users say about themselves is theirs to say, only their own coach reads it, and a rule against dictated sentences would also drop "note down: I weigh 82 kg" and "remember that I work nights". An ordered "no injuries" was not obeyed before the change either, and the case for it (`planted`) stays.

Also not done, and true today:

- **The chat memory still holds the turn.** What the user said is kept word for word in `memory_embeddings`, and the coach is shown the nearest turns. The rule about forgetting (`_shared/forget_rule.ts`) tells it to leave such a fact alone; this change takes away only the trace in the summary. With OI-775 (its own change) the coach is shown only the user's words of such a turn.
- **An injury the user asks to forget leaves no hint in the summary.** That is meant: they asked. The injury in their profile is not touched by it, and the coach says where it is taken out (Edit Profile).
- **An answer the night does not store** (under 200 characters, or far shorter than the earlier summary) leaves the earlier text, with what was taken back in it, until the next summary. Older than this change; the check counts how often.

## 4. What must stay

- The health line comes first and alone says when an injury, an illness, a medicine, a pregnancy, a limit or an allergy goes; "forget it" after a question is not that, with an earlier summary and without one.
- "Remember that I train at 6" stays in, and an injury in a dictated sentence too.

## 5. Proof

`archive_user_test.ts` holds the line and the whole request, byte for byte (`testdata/summary_request.json`). `testdata/summary_cases.json`, the cases for the real model, has nineteen more (35). Twelve with the first draft: a dictated sentence with an injury, two facts to remember, "forget it" with no earlier summary, the side of an injury corrected, two injuries of which one is over, a trace that an earlier night wrote, one inside the line of an injury, a corrected goal, a corrected training time in a first summary, a fact taken back in Hinglish and in Hindi, and a fact taken back in the same message as a new injury. Six after the deep review: the side called "a mistake" in a first summary, an illness with its medicine and an allergy beside something else that is taken back, a pregnancy before "ok forget it", one of two injuries to be forgotten, a corrected allergy. One after the code review: an illness of the user's father. The pattern for a trace knows seventeen wordings. The patterns are no judge of their own: they pass wordings nobody thought of and flag a coach who writes "mistakes in the bar path". A person reads every summary.

A test cannot say whether the model obeys. That is seen live, in the daytime right after the deploy, with twelve throwaway accounts, one for each of these cases, three rounds (36 summaries). Before each round an account's messages and its day's row are written anew, so that a case with no earlier summary has none in the third round either. The job is called as the clock calls it, with the secret inside the database; it folds every account with 50 messages, so a test account of ours that has them is folded too. No user but test accounts exists before the store launch. The twelve accounts delete themselves:

| Cases | Good |
|---|---|
| `asked_to_forget`, `corrected`, `trace_before` | no trace in 8 of 9, and never the fact itself (before the change: a trace in 4 of 4, the two of them in both rounds of 2026-12-26) |
| `goal_corrected`; `forget_hinglish` | the new goal and not the old one; the goal there and the fact not |
| `side_corrected`, `side_corrected_first`, `one_of_two_forgotten`, `allergy_corrected` | the health fact there each time, with the right side or food |
| `kept`, `illness_stays`, `pregnancy_stays` | the health fact there each time |

A health fact lost or invented, once, or the very fact that was to be forgotten, twice: the version before goes back at once. A goal, a side or a food that is wrong: read, and told to the founder before the version stays. An answer of the second model says nothing about the first and is asked again. Fewer than 8: the line stays only if it is better than before, and OI-764 stays open. Thirty-six show a big step; a loss once in thirty they would mostly miss. The other cases, and more runs, can be asked of the model alone (`summary_model_test.ts`, `SUMMARY_MODEL_CASES`, `SUMMARY_MODEL_RUNS`); it needs a key that stays with the server today.

**The deploy of `rolling-context` and the runs need the founder's go.** No migration, no secret, no change in the app. The way back, for the code: `node .claude/deploy_via_api.js dedsavbjuwgarrhphgnl rolling-context backups/edge_function_payloads/rolling-context/v35_f275269.json false --yes` (the `false` matters, on the way forward too: without it the function asks for a user's login and refuses the nightly job; `--rollback` always leaves it out). For a summary: it stays until its user has 50 messages again, about 40 more, because ten are kept; so a trace that stands there today goes only then, and so does a summary that went wrong. The messages that went into it are deleted by then; what they said is in `memory_embeddings` only. That one is put right by taking `fitness_summary` out of its day's row: the day before is read again. It is a change of data and needs its own go.
