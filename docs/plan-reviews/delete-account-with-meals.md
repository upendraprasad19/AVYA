---
branch: delete-account-with-meals
date: 2026-12-25
plan: docs/plans/delete-account-with-meals.md
blast_radius: platform
review_rounds: 1
ground_truth_verified: true
verdict: pending
---

# Plan-review record: an account with meals can be deleted again

**Ground truth.** The refusal was seen live (four accounts, the database's own log), rebuilt on a throwaway stack with the live structure and the sign-in service's live version, and the fix proven there one half at a time.

## Round 1 (2026-12-26, context-blind seat, with the draft, on a throwaway stack of its own turn)

Verdict needs-changes: P0 0, P1 0, P2 3, P3 9. The SQL: "right and needs no edit". The seat compared both functions with migration 181 line by line, measured rights, owner, settings and locks before and after, applied the way back, and tried to become the sign-in service's role with five others (refused).

| # | Point | Answer |
|---|---|---|
| P2-1 | Two reasons for not taking the owner's rights, or rights for the role, are false | Measured again by the author: right. A stranger's item is refused by its own policy before the trigger runs; the question about the missing user comes before the insert. Both rows are rewritten, and the sentence in the bug class and the diagnosis goes. The guard by name stays: it gives nobody more than today. Its price (the name) is in the plan now |
| P2-2 | The check passes with three faults the seat built | Taken: the optional columns get values, every schema of ours is read, both users sign in. The three are breaks of ours now, all red. What the check cannot show stands in its header and in the plan |
| P2-3 | Harmless new tables end in a bare error | Taken: links are read with the column they point to, a second link that needs a person names the same one, any other fault names the table, the column and what to do. A link over two columns stops with a sentence (none exists) |
| P3-1 | At 96 links the count breaks | Taken: one row per link instead of one object |
| P3-2 | The log's filter drops every line with "key" | Taken: secrets are masked, lines stay. It serves the restore check too |
| P3-3 | No way to allow a table that keeps the name | Taken: `MAY_NAME`, and the message says so |
| P3-4, P3-5 | Section 5: what happens at that second; what is compared before and after | Taken. Instead of the rolled-back file (its deletes need a click in the connector) one of the three test accounts adds and takes away a meal over the app's interface |
| P3-6 | The role's name is not watched live | In the plan: the check watches GitHub's version, OI-753's alert the live one |
| P3-7 | Documents | The older test says what it pins; the order of the class list; the header's tag; one order of the two guards in both functions. The renamed copy of `weekly-report` in the first commit belongs to the deploy of 2026-12-25, whose files had no other branch to go in |
| P3-8 | OI-753 misses the five tries an hour | Added |
| P3-9 | A public repository names the fault | It is a fault, no weakness: nobody gains anything by it, and it is told as the user sees it |
