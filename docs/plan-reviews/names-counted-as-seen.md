---
branch: names-counted-as-seen
date: 2026-12-26
plan: docs/plans/names-counted-as-seen.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/2634ea289-review.md
---

# Plan-review record: a name is as long as a person sees it, and a long message sent twice is answered once

**Ground truth.** Read at c8f5f34fc before the change: the rule, its port, their six callers, every text field with a limit and every comparison of a length in `lib/`, the limits in the coach's tools, the indexes the names stand in, the coach's snapshot (it shortens lists, not names). Measured 2026-12-26: the two counts on 33 texts, and the finished port in the server's own runtime, run here from its public image. For part B: the repeat check, its row's three readers, the reservation, the caps of a day, the tests that pin the check's place; the length of an address the live interface takes was measured the same day (read only).

## Round 1 (2026-12-26, context-blind seat on 3c9ebd5bc): converged, 0 P0, 0 P1, 0 P2, 4 P3

| Point | Answer |
|---|---|
| F1: no case holds the bound of 600 units against the trimmed name; asked of the untrimmed one, all tests stay green | True. A case with 600 units and blanks around it is in the shared fixture, so both sides are asked. The break is caught on the server; on the phone it is in the list that runs on GitHub |
| F2: the look-up reads the answers of up to 25 rows and uses one | Kept: the other way costs a second request for every repeated message and saves one or two rows. Weighed in the plan now |
| F3: two breaks of the look-up stay green: another word for an error without a code, every channel but one let in | True. A row of a third channel and an error without a code are in the tests; both breaks are caught |
| F4: two line numbers in the plan are those from before the change | They are meant so, as section 2 says; the new ones stand beside them |
| Noted without a finding: phone and server can count a sign of a newer Unicode version differently | Accepted: it shows only at the sixtieth character, and then one side refuses a name the other takes |

## Round 2 (2026-12-26, context-blind seat on a200371be): needs changes, 0 P0, 0 P1, 1 P2, 8 P3; no third round

| Point | Answer |
|---|---|
| F1 (P2): OI-757 has no entry in this tree; on `long-chat-found-again` it is open, with another fix in it | Known: both branches are this session's. That one lands first; then main is taken in here, and the entry is closed with this outcome before the merge |
| F2: "some 2,000 letters" was not measured | Reworded: between 1,900 and 3,700, from the two addresses that were tried |
| F3: photos and videos of a PRO user stand on the same channel, so 25 rows are not more than a day has | True. 50, and the test adds up the four limits |
| F4: two line numbers of part B without a note | Noted beside them |
| F5: the runtime was tried as a public image, not the hosted one | One exercise with 60 joined letters is in the coach's exit test after the deploy |
| F6: an older build with the new server is not named | Named |
| F7: 11 of the 33 measured texts are in the fixture | All of them now, read by both sides |
| F8: a request that never arrives has an empty code, and the log line shows it empty | True. `||` in place of `??`, with a test |
| F9: three other limits that count units are not named | Named in the plan |
| F10: small sentences of the two diagnoses, the tier | Corrected |
| Its breaks | 1 and 2 have a row each in the test. 3 (the same letters in another Unicode form) is accepted: the same phone sends the same form twice. 4 changes nothing a person sees: a stored name has no blanks at its ends. 5 and 6 are prose or equal |
