---
reviewed_at: 2026-12-04T01:23:15+05:30
staged_against: f6be87206 (branch head at review; land_pr merged main as 60c829f68, unrelated files) plus the fold commit that cites this file
blast_radius: platform
reviewer: three context-blind Sonnet seats (self-initiated, CLAUDE.md 4.3): seat A the alert and the nudge, seat B the shared rule pieces and the comparison screen, seat C the records (registry, docs, diagnose, plan-review record)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, guard_without_its_mirror]
findings_count: 13
verdict: accepted
verdict_note: all three seats returned no P0 and no P1 (1 P2, 12 P3); every finding was folded in the fold commit or answered (A-F1, A-F3); the fold's protections were mutated (7 mutants, 6 red, 1 equivalent on the VM, stated)
---

# B-pass: OI-538 Landing 4e-ii-a2-ii-a (the device states weight change by the one rule), branch l4e2a2iia-device-weight, PR 421

The seats read the code. Seat A ran the nudge test file, seats B and C the Deno rule test. Their reports are model
output and were treated as data: the author re-checked each finding against the code before folding (B-F3 / C-F5's
reachability by reading the weight sheet's input formatter and the coach's JSON path). Fold detail and mutants:
diagnose `docs/diagnoses/2026-12-04-device-weight-one-rule-a2d7e4.md`, section "B-pass fold". Ledger:
`docs/audit/coach-parity-l4e2a2iia-bpass.closure.yaml`.

## Seat A (the alert and the nudge), 3 findings: 3 P3

1. **A-F1 (P3, writer_reader_drift): the coach notice names the start day, not the latest weigh-in's day.** "Weight
   +1.2 kg since 2026-11-08" does not say the latest weigh-in may be up to 13 days old. **Answered:** the latest
   weigh-in is always inside the 14-day period (the rule needs one there), the coach snapshot carries `latest_weight`
   with its date, and the words are the shared `weightChangeLine` the a2-ii-b snapshot will use too. No change.
2. **A-F2 (P3, guard_without_its_mirror): the alert and the nudge's dedup read the clock separately.** A run that
   straddles IST midnight could judge them at different days (two weight cards, or none). **Folded:** `analyze()` reads
   `nowWall()` once and hands it to both, and the nudge hands it to `bodyweightTrendSignal(now:)`. Two tests with a
   clock that moves past midnight after its first read; three mutants red.
3. **A-F3 (P3, test fixture): four old tests seed device-local instants.** On a host off IST a row can move a day; the
   seat traced both directions and no outcome flips; CI pins IST. **Answered:** no change.

## Seat B (the rule pieces and the comparison), 3 findings: 3 P3

1. **B-F1 (P3, guard_without_its_mirror, pin-regex): the comparison pin could be satisfied by a commented-out call.**
   **Folded:** the pin matches the two exact lines with comment lines stripped; mutant "commented call plus inline" red.
2. **B-F2 (P3, writer_reader_drift): on the web `round()` can return -0, so `roundChange` could return -0.0.**
   Harmless today (every reader compares `== 0`). **Folded:** a zero is returned as 0.0; test "roundChange never
   returns a signed zero". Its mutant is equivalent on the VM (an int has no sign), stated.
3. **B-F3 (P3, function_exception_swallow): `weighIns` keeps a NaN weight, which `roundChange` would throw on in
   Nutrition History.** Pre-existing; not reachable (the sheet takes digits only, the coach's weight is JSON).
   **Folded:** `weighIns` drops a non-finite weight (as the TS port does); `deviceWeighIns` lost its own filter.

## Seat C (the records), 7 findings: 1 P2, 6 P3

1. **C-F1 (P2): the plan-review record said `bpass: pending` and this file did not exist.** **Folded:** this file,
   `bpass: accepted`.
2. **C-F2 (P3): the diagnose said 13 new tests.** **Folded:** 17 now (16 in the group with the two straddle cases, plus
   the pin).
3. **C-F3 (P3): the diagnose said 20 mutants; its list held 19.** **Folded:** 19.
4. **C-F4 (P3): the a2-i naming row defined `WeightChange` as `(change, anchorKey)`.** **Folded.**
5. **C-F5 (P3): `deviceWeighIns`' comment called it the list every reader uses.** **Folded** with B-F3: the comment
   names its readers, and `weighIns` itself now drops a non-finite weight.
6. **C-F6 (P3): a stale test comment named `getWeightHistory`.** **Folded.**
7. **C-F7 (P3): the `weight_change_rule` row in `supabase/functions/CLAUDE.md` did not mention `fromKey`, the generator
   or the device readers.** **Folded.**

The fold's own edits shifted four registry ranges (`_streakRisk` 121-138, `deviceWeighIns` 35-41, `_weightTrendAlert`
238-288 twice, `bodyweightTrendSignal` 418-462 twice); re-cited by reading each span at the fold head.

## Tuning entry
- **2026-12-04** - blast-radius platform - 13 findings; 0 false_alarm; tuning:
  - Give the records seat the mutant COUNT to check against the list: the diagnose said 20 while the runner held 19
    (an earlier draft of the list). A count in a self-attested record is a claim; recount it from the runner's output.
  - A seat asked "does the dedup call read the clock at the same instant" found a real midnight split that two plan
    rounds missed. Ask it of every pair of detectors where one is defined by the other's outcome.
