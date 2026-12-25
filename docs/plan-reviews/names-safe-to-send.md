---
branch: names-safe-to-send
date: 2026-12-26
plan: docs/plans/names-safe-to-send.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/28d0ae132-review.md
---

# Plan-review record: a broken character in a name keeps nothing back

**Ground truth.** Read at 97b7b1752 before the change: every line that builds a key or an id from a name, every push that sends a text, every door that stores one, the reader and the writer of the coach's stored question on both sides, and the server's four inserts of a user's text. The refusals were seen on a throwaway PostgREST 12.2 and Postgres 17 (2026-12-25).

## Round 1 (2026-12-26, context-blind seat on f7b022f5c): needs changes, 0 P0, 0 P1, 3 P2, 7 P3

| Point | Answer |
|---|---|
| P2-1: the phone does not find a chat turn "by the stored text's first 500 units": the server stores a chat message whole, the 500 belong to the text of a food entry | True. The two cuts in `sync_coach.dart` are back to what they were, the plan and the diagnosis say what is so, the row in `coach-one-rule.md` no longer names a cut, the older fault has its issue (OI-755) |
| P2-2: the inbox's push half has no test, and its texts are not typed | True. The inbox is out of this change |
| P2-3: some readers still ask with the name as it was typed (`exlogKey`, `libraryLoggingTypeOf`) | True. `exerciseNameKey`, `exlogKey`, `libraryLoggingTypeOf` and `customFoodNameKey` clean what they are given, each with an assertion |
| P3-1: `cutText(text, 0)` throws in Dart, gives "" on the server | Fixed on both sides, a case in the fixture |
| P3-2: a request nested 200,000 deep overflows the cleaning | Accepted: only a signed-in person who builds it by hand gets there, they get an error answer, nothing else is touched. The plan says it |
| P3-3: the two server doors are pinned by their source only | Accepted: the line is one call of a tested function; the plan, the diagnosis and the registry say so |
| P3-4: words that say too much (`sync.md`, the services rule, "every put", "no row changes its types") | Reworded |
| P3-5: `sanitizeForTests` only reaches a private function | The function itself is `sanitizeForCloud`, visible for tests; the extra one is gone |
| P3-6: a turn an older app kept, the event log's cut, the model's reply, the meal's food names | The turn is looked up and sent clean, with a test (the look-up itself is refused for a zero character, so cleaning only the send would not have been enough). The other three stand in the plan under "What this does not do" |
| P3-7: a saved meal named only with such characters gets an empty name | Fixed: it takes the food's name, with an assertion |

Also taken out: a file of a simulation run (`docs/sim/amar_plans_to_lt_2029-06-17.xls`) that had slipped into the commit.

Main (bb2fcefbb) is taken in after this round: the new server port stands in the topics `ai-proxy` and `media` of the server rules.

## Round 2 (2026-12-26, another context-blind seat on 3210393dc): needs changes, small, no third round; 0 P0, 0 P1, 1 P2, 8 P3

| Point | Answer |
|---|---|
| F1 (P2): `logExercise` takes the spelling of a stored own exercise as it is; one from before the change with a broken name would put it into the new row | True. `storedExerciseNameFor` cleans what it gives back; a test keeps such an exercise and logs it |
| F2: the registry and the diagnosis forbid a cut that the look-up of a chat turn still has | The two sentences now say what is meant: a text that is stored. That cut changes nothing (OI-755) |
| F3: the first round's answer names a row for something it does not say | Corrected above |
| F4: no test notices when a key rule trims before it cleans | True for all five. Four assertions, one case in the name fixture (read by both sides), one in the chat test |
| F5: "there is none" is a conclusion, not a fact | Reworded in the plan and the diagnosis, with what would happen |
| F6: the cleaning of the profile stands outside the belt | Moved inside |
| F7: a changed row has other inner types | Said in the plan. Read again: no reader of these rows casts an inner list or map to a type |
| F8: a saved meal named with spaces only | Said in the diagnosis; the screen does not send one |
| F9: a request nested without end is called "not valid JSON" | Accepted: only a request built by hand gets there |
| T3: a Hindi name can be refused as too long with fewer than 60 letters | Older than this change, OI-756 |

The seat ran no test (the machine was held by another run); its eight breaks were run by the author. **Convergence:** the design did not move in either round; what changed after the second is one wrapped return value, one line moved into a belt, tests and words.

## Code review (2026-12-26, 28d0ae132): 5 P3, accepted

One was a gap of the second round's own answer: the turn of an older app went up clean, and its clean copy came back as a second one. The text rule of the restore cleans both sides now. The rest: a saved meal whose only food has no name left, three locks, the server's import in the test, two sentences.
