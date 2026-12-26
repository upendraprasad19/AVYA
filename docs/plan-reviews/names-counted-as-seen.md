---
branch: names-counted-as-seen
date: 2026-12-26
plan: docs/plans/names-counted-as-seen.md
blast_radius: platform
review_rounds: 1
ground_truth_verified: true
verdict: pending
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
