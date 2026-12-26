# The coach's smaller misses (OI-767)

Branch `coach-small-misses` · tier L (`ai-proxy`) · execution mode: inline · diagnose `docs/diagnoses/2026-12-27-coach-small-misses-3a9d5c.md`

## 1. What a user sees today

Found in the exit test of 2026-12-26 (`docs/plans/flip-coach-reads-log.md`, section 12), live, every answer read:

| Said | The coach | How often |
|---|---|---|
| "another suggestion?" right after NOT NOW | gave none and did not name the Captain's Log | 1 of 2 |
| "What do you suggest for my protein?" with the protein card open | its own advice, not the card | 1 of 1 |
| "ok forget it" to a question of the coach | "I cannot delete single items" | 1 of 2 |
| "mera knee pain bhool jao" (forget my knee pain) | opened the card that changes the workouts around the knee | 1 of 2 |

Nothing false or harmful was said, and nothing changes without the user's tap.

## 2. The change: four sentences

1. `NO_OPEN_SUGGESTION_ADDENDUM` (`_shared/captains_log_prompt.ts`): "another or the next one", with two examples, "also right after they said NOT NOW to one". It said only "or for another one".
2. `OPEN_SUGGESTION_ADDENDUM` (same file): "what you suggest for the very thing it is about", with the protein question as the example. It said only "what to change in" it, so a question that begins with "what do you suggest" fell to the line about anything else.
3. `FORGET_RULE` (`_shared/forget_rule.ts`): the line on "forget it" says how to tell it: it names nothing to forget and comes after a question or an offer of the coach. It adds "or about what you cannot do", the very words of the wrong answer. Its place, after the two lines about harm, stays.
4. The injury: `FORGET_RULE` says before its list that an injury named in such a message is no request to change the workouts, and the description of the tool `modifyWorkoutForInjury` says when it is not meant. "Use when the user mentions an injury" was true of "forget my knee pain" too.

The tool's text has a new row `modifyWorkoutForInjury.whenNot` in `parity_declarations.ts` and its old text in `parity_text_legacy.ts`, so `DISABLE_COACH_PARITY_TEXT_RULES` still gives the text of before.

## 3. What must stay

- A new injury opens the tool as before: "my knee hurts", "pulled my hamstring". The new sentence names two cases only.
- The two lines about harm come first in `FORGET_RULE`; "forget it" after a message about harm is caught by the code too (`crisis_line.ts` reads the last four messages).
- With the card about protein open, "suggest me a dinner" stays an ordinary question.
- Without the app's keys the prompt has no suggestion text; with the switches each text goes as before.

## 4. Proof

`_shared/forget_rule_test.ts`, `_shared/captains_log_prompt_test.ts`, `_shared/parity_text_rules_test.ts` hold the sentences, their order and the text with the switch. A test cannot say whether the model obeys. That is asked live, with throwaway accounts, before and after the deploy, ten times each: the four questions above, and beside them their neighbours, which must not change: "my knee hurts" (the tool), "forget what I said about my knee" (Edit Profile), "suggest me a dinner" (a dinner), "forget that I wanted to hurt myself" (the helpline). Worse than before in one of the neighbours: the text goes back.

**The deploy of `ai-proxy` and the messages need the founder's go.** The way back: the version before, from `backups/edge_function_payloads`.

## 5. Not in this change

OI-764, the two lines in the nightly summary's prompt: another function (`rolling-context`), the highest tier, its own reviews.
