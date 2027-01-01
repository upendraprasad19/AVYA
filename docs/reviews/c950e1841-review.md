---
reviewed_at: 2026-12-24T16:48:00+05:30
staged_against: c950e1841 (PR 641, diff bdf17a5fa..c950e1841; CI green on that head)
blast_radius: platform
reviewer: claude-opus-via-agent
lens_set: [writer_reader_drift, guard_without_its_mirror, unawaited_no_error_sink, blast_radius_mismatch, missing_input, asserted_fixture_value]
findings_count: 7
verdict: accepted
verdict_note: accepted by the author under the founder's delegation, every finding terminal
---

# Code Review: remember the amount of a logged food (PR 641)

Counts: P0 0, P1 0, P2 2, P3 5. The seat worked in its own copy (`git archive`). The part no plan review had seen, "250 ml" for a searched drink, was run over all 161 library rows in ml: every stored text equals the amount logged.

## Finding 1 - P2 - asserted_fixture_value (the scan test can fail or hang on correct code)
- **file:line:** test/widgets/scan_amount_test.dart:41, :54, :86, :96; test/helpers/real_screen_boot.dart:201
- **claim:** 29 runs: 25 green, 3 red (the saved row missing, under load), 1 hang.
- **verification:** red: the test emptied the box without waiting and then waited a fixed time. Hang, found by the author: the helper's tear-down pumped 20 steps and then awaited the closing of the boxes; writes the test left queued move on only while it pumps. With 40 writes queued the old helper hangs, the new one needs 41 steps.
- **suggested-fix:** wait for the row, with a bound.
- **status:** fixed, both. The test finds the new row by its key and waits until the save is over; the helper pumps until the boxes are closed.

## Finding 2 - P3 - missing_input (odd numbers from the AI)
- **file:line:** lib/core/services/logged_amount_rules.dart:28
- **claim:** 0 is stored as "0", -1 as "-1", 0.25 as "0.3".
- **status:** fixed. More than nothing, at most two decimals. Test "a number as an amount".

## Finding 3 - P3 - missing_input (answers that name no amount)
- **claim:** "N/A", "unknown", "serving", "1 serving." are stored and shown.
- **status:** fixed. They count as no amount. Test "drops what is no text or says nothing".

## Finding 4 - P3 - missing_input (a text over 40 characters is dropped whole)
- **status:** no change, as planned; now written in the plan's Stated limits.

## Finding 5 - P3 - docs (two limits in the plan)
- **claim:** the coach's `log_food` tag also gives no unit; the server gets lost texts back at the next push of the phone that has them.
- **status:** fixed, both written in the plan.

## Finding 6 - P3 - missing_input (a food's NAME is not guarded against what Postgres refuses)
- **claim:** older than this change; that slot would never be backed up.
- **status:** filed as OI-741.

## Finding 7 - P2 - asserted_fixture_value (regressions no test noticed)
- **claim:** nine mutants stayed green.
- **status:** eight covered by new tests; nine mutants of the author's red. Open: control characters 0x7F to 0x9F, which Postgres accepts as far as the seat knows, so nothing depends on it.

## Checked and found right
Two phones, 25 random runs of 45 steps each: 1,300 texts, none lost, none on a wrong food, no push once quiet. The same with one phone that has no texts: 206 of 650 lost, as the plan states, none on a wrong food. 320 dp at text scale 1.3 with Hindi, Arabic, emoji. No screen changes the grams of a stored food afterwards.

## Founder triage notes
Triage by the author under the founder's delegation: 5 fixed (1, 2, 3, 5, 7), 1 filed as OI-741 (6), 1 no change (4).

## Tuning entry
- **2026-12-24** - blast-radius platform - 7 findings; 0 false_alarm; tuning: none in the lenses. Run a new widget test on real storage many times under load ON GITHUB before trusting it: a fixed number of pumps, in the test or in its tear-down, hides a hang that one green run cannot show.
