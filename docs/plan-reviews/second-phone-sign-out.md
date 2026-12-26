---
branch: second-phone-sign-out
date: 2026-12-26
plan: docs/plans/second-phone-sign-out.md
blast_radius: account
review_rounds: 1
ground_truth_verified: true
verdict: in_review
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
