---
reviewed_at: 2026-12-30T21:26:36+05:30
staged_against: a5f391ffc
blast_radius: catastrophic
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, guard_without_its_mirror, missing_input, copy_truth, test_strength]
findings_count: 20
reviewed_commit: dafc25230d7ad74090e712737e3c0e3e634f54e0
verdict: accepted
verdict_note: accepted by the author under the founder's delegation of 2026-12-16; every finding is terminal; the last look is at the reviewed commit
---

# Code Review: the free AI ends four weeks after the plan starts (free-ai-screens, PR 758)

Four seats without context, Sonnet, each on a commit with all checks of GitHub green. Server and app at ec1f227a8; the
fixes and what the first two had not checked at bc8c5fb4a; the last look at the reviewed commit. No P0, no P1.

## Server (seat A, ec1f227a8): 2 P2, 3 P3
- A1 P2, no test pinned the 200 of the ended chat and the 403 of the food doors: **fixed**, a source test in `ai_ended_test.ts`; the break is red.
- A2 P2, the coach's manual names the end while the switch is off: **accepted**, deploy and switch are one sitting.
- A3 P3, "free: one, ever" and "free: first one only" beside the new rule: **fixed**, every free allowance of an AI feature is said to hold for those weeks.
- A4 P3, an ended user stays a nightly candidate and costs two small reads: **accepted**, nothing grows, such a user cannot write to the coach.
- A5 P3, documents state the rule as on: **accepted**, same sitting.
- Clean: every model call has its door, PRO is never refused, no unit, row or fetch before a refusal, the help lines come through.

## App (seat B, ec1f227a8): 1 P2, 4 P3
- B1 P2, a phone that holds the date stays locked up to 6 hours after the switch goes off: **fixed**, every offer asks the server again (`offerAfterFreeAi`).
- B2 P3, the weekly report and the body photo do not teach the phone the end: **no change needed**, both answers already say PRO.
- B3 P3, an older answer under way could take the end away: **fixed** (`_seq`).
- B4 P3, a pulled row without its source made the meal count too low: **fixed**, no number then.
- B5 P3, a restored refusal counted as a message of the day: **fixed** (diagnose a7c4e1).

## Second look (seat F, bc8c5fb4a): 3 P2, 3 P3; 20 breaks, one green
- F1 P2, someone whose payment is being confirmed was offered PRO again: **fixed**, `isVerifying` counts as PRO, for one payment window at most.
- F2 P2, a PRO account on a fresh phone could read "ended" before its subscription was read: **fixed**, `my_free_ai_ends_at` answers NULL to PRO.
- F3 P2, an old build shows a wrong error with the switch on: **settled by the order**, the web build comes before the switch and no store build exists.
- F4 P3, the sheet of the last free days was headed as if it were locked: **fixed**.
- F5 P3, one log line per tap while offline: **accepted**. F6 P3: see A3.
- The green break (the sheet's words in the last days) has its test now. 24 renders at 360 px up to text scale 2: no overflow.

## Last look (seat G, the reviewed commit): 4 P3, converged
The applied migration, its ledger hash and the six deployed payloads equal the reviewed texts.
- G1, a sheet that is open while the state turns to open keeps "are over": **accepted**, it says what it said when it was opened.
- G2, G3, after a payment window or a lapsed PRO the phone reads "open" until the next refresh or the first refusal: **accepted**, the server decides every call.
- G4, stale words in the plan and one line number: **fixed** with this file.

## Tuning entry
- **2026-12-30** - blast-radius catastrophic - 20 findings; 0 false_alarm; tuning: when a door fails OPEN, the brief must ask for every way to make its read fail. A limit computed from columns the owner can write was first bounded against late dates only; infinite and extreme dates raised an error on every call, which the door reads as open. Ask a seat to sweep the extremes of each owner-writable input.
