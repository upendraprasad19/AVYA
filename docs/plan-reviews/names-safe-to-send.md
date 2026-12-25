---
branch: names-safe-to-send
date: 2026-12-26
plan: docs/plans/names-safe-to-send.md
blast_radius: platform
review_rounds: 1
ground_truth_verified: true
verdict: pending
---

# Plan-review record: a broken character in a name keeps nothing back

**Ground truth.** Read at 97b7b1752 before the change: every line that builds a key or an id from a name, every push that sends a text, every door that stores one, the reader and the writer of the coach's stored question on both sides, and the server's four inserts of a user's text. The refusals were seen on a throwaway PostgREST 12.2 and Postgres 17 (2026-12-25).

## Round 1 (2026-12-26, context-blind seat on f7b022f5c): needs changes, 0 P0, 0 P1, 3 P2, 7 P3

| Point | Answer |
|---|---|
| P2-1: the phone does not find a chat turn "by the stored text's first 500 units": the server stores a chat message whole, the 500 belong to the text of a food entry | True. The two cuts in `sync_coach.dart` are back to what they were, the plan, the diagnosis and the row in `coach-one-rule.md` say what is so, the older fault has its issue (OI-755) |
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
