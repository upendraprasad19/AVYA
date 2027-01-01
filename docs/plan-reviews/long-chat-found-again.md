---
branch: long-chat-found-again
date: 2026-12-26
plan: docs/plans/long-chat-found-again.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/e4ffaf652-review.md
---

# Plan-review record: a chat message over 500 characters is found again

**Ground truth.** Read at c8f5f34fc before the change: both look-ups and what follows a hit, the server's insert of a chat message and of a food text, the restore of a row with and without a key, the four test files that name this code. Tried on a throwaway PostgREST 12.2 with Postgres 17 (2026-12-26): the `like` pattern with every sign it reads. Measured on the live interface, read only: the length of an address it takes.

## Round 1 (2026-12-26, context-blind seat on b2fe00e58): needs changes, 0 P0, 0 P1, 1 P2, 8 P3

| Point | Answer |
|---|---|
| F1 (P2): sync is on the list of §4.6, the plan says "no switch", and step 2 was no longer the old request for a short text | True for the second half: step 2 had gained an order. A text of up to 500 characters now asks both requests as before, sign for sign, with a test for step 2. For the longer text the plan now says why the old way is not kept reachable: it finds nothing, or another message |
| F2: with several rows of the same short text step 2 took the oldest | Gone with F1 |
| F3: "no request grows" is not true for a text of nothing but signs the pattern escapes | Reworded: 500 Hindi letters stay the longest case, eight characters more than today |
| F4: ten rows are read before the phone compares; an eleventh is missed | Accepted: eleven messages of over 500 characters that begin alike within a quarter of an hour, with a day's limit of 7 or 20. Said in the plan; "never fewer" in F4 now speaks of the match only |
| F5: the stored text keeps its blanks, the look-up has none | True, as before for a short text. Said in the plan; a test stores a long one with a line break at its end |
| F6: four sentences in the documents | (a), (b), (d) corrected. (c): the entry names the function, and the function starts there; the line of the write is added |
| F7: the contract test pins only the order of the last call | One assertion more: the hit is read between the look-up and the orphan write |
| F8: the stand-in server differs from Postgres in two places no test reaches | Left as it is, as the point says |
| Its breaks | B1, B2, B3, B6 and B7 have a test each now, B5 had one. B4: the default it changed is gone from the code. B8 changes the stand-in server, not the app |

## Round 2 (2026-12-26, context-blind seat on 8455f1e01): needs changes, 0 P0, 0 P1, 1 P2, 7 P3

| Point | Answer |
|---|---|
| F1 (P2): the row of a food entry holds the first 500 characters of its text, so the old look-up linked a long meal text to it; the comparison with the whole text drops it and the pair of F6-4 is back | True, checked in `ai-proxy` and in both `cutText`. The phone now keeps a row that holds the whole message or exactly its first 500 characters: every row the old look-up found, and the whole message. A test for each step |
| F2: "what follows when the look-up fails is what follows today" | Reworded, with a test: when both fail the message waits, short or long, as before this change |
| F3: "the pattern adds eight" | About twenty with the columns. Corrected in both documents |
| F4: five test files here, four in the diagnosis | Four |
| F5: three line numbers | Corrected |
| F6: the caption of a photo is OI-192 | Named in the plan |
| F7: no switch, against the letter of §4.6 | The reason holds now that the new way finds all the old one did. The founder is told of it with the merge |
| F8: the stand-in server read `\*` as a star; PostgREST turns every `*` into `%` first | True. It does the same now, and a break that escapes the star is in the list |
| Its breaks | B1, B2, B3 have a test each. B4 is held by the tests of OI-503, as the seat expected. B5 changes the stand-in server, not the app |
| A third round, short, on what changed here | Follows, on the finished change |

## Round 3 (2026-12-26, context-blind seat on 7097e5259, only what changed since round 2): converged, 0 P0, 0 P1, 0 P2, 4 P3

| Point | Answer |
|---|---|
| F1: a cut at 499 would turn no test red | A test with a row of 500 and one of 499 plain letters |
| F2: the stand-in server's star is held by no test | A test of its own |
| F3: no test has both rows of one turn, and the plan does not say which is taken | The test of F1 has both; one sentence in the plan |
| F4: "every row the old look-up found" leaves out the limit of ten rows; the diagnosis' breaks are those of the first state | Both reworded |
| Its breaks | The first two have a test now. `trimRight` for `trim` changes nothing a server row can show: the phone and the server store a message without blanks before it. The fourth deletes a row of a test |
