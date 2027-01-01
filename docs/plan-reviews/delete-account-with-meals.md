---
branch: delete-account-with-meals
date: 2026-12-25
plan: docs/plans/delete-account-with-meals.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/540eeef72-review.md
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

## Round 2 (2026-12-26, a new context-blind seat, with the finished diff at b40c3d3a2, on a throwaway stack)

Verdict needs-changes: P0 0, P1 0, P2 3, P3 8. The SQL: "right and needs no edit", a second time, compared line by line and with migration 181's own check file, which answers "all ok" with the old and with the new bodies. The changes below touch the check and the documents, not the SQL.

| # | Point | Answer |
|---|---|---|
| P2-1 | The optional columns are filled for both users, so a trigger for the empty case is not seen | Taken: one user with every column, one with the required ones only, both deleted through the sign-in service |
| P2-2 | Optional links were never filled, and the plan said they were | Taken: they get the user's own row or the first row of a list |
| P2-3 | Section 5 cannot be done at night as written | Taken: the project, the four values, the question to ask before and after, where to stop, which account does what, what to do when the tool refuses |
| P3-1 | A rule over two people cannot be met | Taken: a second link names a second person, and `VALUES` wins for every column that is not the link itself |
| P3-2 | A parent that stays by one link and goes by another makes a false red | Taken: a child hangs on the parent that goes, where there is one, and is expected to go or stay with it |
| P3-3 | A needed link to an empty list stops the check | Taken: the list gets a made-up row |
| P3-4 | Names that need quotes, and a table without a primary key | Taken: names come quoted from the database; without a key the check says so |
| P3-5 | "The price" promises an alert that does not exist | Taken: silent to us until OI-753 is live; what GitHub sees is said as it is |
| P3-6 | A second try after 429; the helper's `|| true`; which key the sign-in uses | The first two taken. The key: the job on GitHub signs in with it and is green |
| P3-7 | Documents | Taken: the diagnosis is `fixed_in_code` until the apply; `e8a1c3` among the related ones; the correction in the older plan stands behind the false half-sentence; what a Google sign-in leaves is named in section 4. The renamed copy of `weekly-report` is named in the pull request |
| P3-8 | The count line cannot fail | Taken: under nine in ten the check fails |

From its last item: who watches until OI-753 is live is in section 3; one test account is no longer spent on the interface test alone, and a refusal stops the other two. Breaks after the rebuild: 28 cases, each as it should be.

## Code review (2026-12-26, at 540eeef72)

P0 0, P1 0, P2 2, P3 6; every point with its answer in `docs/reviews/540eeef72-review.md`. All break cases again after it, 34 on the throwaway stack and 10 in a copy: each as it should be.
