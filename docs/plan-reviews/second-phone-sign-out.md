---
branch: second-phone-sign-out
date: 2026-12-26
plan: docs/plans/second-phone-sign-out.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/6ea6921a2-review.md
---

# Plan-review record: a second phone clears itself after the account was deleted

**Ground truth.** Read at 29b71a895: the sign-in library's renewal (gotrue 2.27.1), the app's listeners of the sign-in stream, the sign-out and its gate, the delete screen, the opening of a user's boxes. Tried on a local GoTrue v2.195.0: the answers for a deleted user, an ended session and a token that ran out.

**Round 1** (context-blind, at bbc0eebe7; 0 P0, 1 P1, 5 P2, 2 P3; needs changes).

| Finding | Answer |
|---|---|
| P1-1: with the note standing the phone was cleared without a question; a deletion that had failed and a session refused for another reason would clear a living account | true. The service is always asked. With the note only `bad_jwt` is enough too; an answer that the account is there takes the note away. Six cases in the test |
| P2-2: with nobody signed in the boxes refuse `clearAllData`; the test ran without that guard | true. The deletion of the files is what clears; it now says what it could not wipe, and the test runs with the guard |
| P2-3: the switch lay in a box every sign-out empties | true: `migrationBox`, read again before the clearing |
| P2-4: "cleared" was said for ends that did not clear | true: only after a finished sign-out with no box left; every other end says that some data may still be there |
| P2-5: the wiring in `app.dart` could be broken unseen | true: each argument is pinned, and the outcome is passed on in a test of its own |
| P2-6: the issue said more than the change does | true: the limit of an hour stands in OI-763 |
| P3-7: the web page could wait for ever; a failing reload was no longer reported | true: 40 seconds at most, every look is waited for, the failure is reported |
| P3-8: the release of the push identity under a new user; stale cites; the photo files; a dialog left over the sign-in screen | the first three corrected (the photo files stand in the plan). A dialog belongs to the page under it and goes with it when the router replaces that page |

**Round 2** (context-blind, at 8a11bd0f1; 0 P0, 0 P1, 4 P2, 5 P3; needs changes). Seven breaks of its own stayed green.

| Finding | Answer |
|---|---|
| P2-1: an answer that the account is there, given to the delete screen, did not take the note away, so a phone paused later could be cleared although the account lives | true. `runAccountDeletion` says it (`stillThere`), whoever of the two gave the answer; two cases. What is left stands in the plan, section 4 |
| P2-2: the second question who is signed in had no test | true: somebody who signs in while the old boxes are opened is left alone, tested |
| P2-3: `cleared:` in `app.dart` could be a constant | true: pinned with the rest of `say` |
| P2-4: five claims without an assertion | true: the token of the last renewal, a file that cannot be deleted, a user who is still open, the note of somebody else, a switch that cannot be read; each break is red now |
| P3-5: on the web the page reloaded before the line could be read | true: four seconds more |
| P3-6: the watch could clear beside the delete screen's own course | true: it stands back while that screen waits (`ownDeletionRunning`); the screen asks with the last token, so a session dropped meanwhile changes nothing for it |
| P3-7: "cleared" says nothing of the two shared boxes; the leftovers of an earlier wipe could stay | the second corrected. The first stands in the plan: they hold settings, and a failure is reported |
| P3-8: the switch has no writer in the app | as every switch of this kind: set by hand on a test phone |
| P3-9: stale cites, and the phone that asked does know | corrected |

**Code review** (a third seat, at 6ea6921a2; 0 P0, 0 P1, 1 P2, 5 P3): `docs/reviews/6ea6921a2-review.md`. A second try after a deletion that had worked was read as "the account is there" and took the note away; a session refused while the delete screen waited was never looked at again. Both corrected, with the four others.
