---
reviewed_at: 2026-12-31T13:13:15+05:30
staged_against: 84700e6bb
blast_radius: feature
reviewer: one fresh claude-sonnet seat
lens_set: [writer_reader_drift, guard_without_its_mirror, wrong_comparison, user_facing_words]
findings_count: 2
verdict: accepted
---

# Code review: the three findings of the training checks (O16, O17, O18)

No P0, P1 or P2. Each finding was checked against the code. The seat read the code and ran no test; it did not read the tests.

1. **P3, an unknown word could stand raw in the Reschedule question** (`listChangeLine`). Refused, it cannot happen: the three lists are normalised to the app's own words when the screen loads (`InjuryVocab.normalize`, `EquipmentVocab.fromProfile`, `sanitizedOwned`), and `equipment_chip_vocab_contract_test.dart` pins a real label for every item that can be picked.
2. **P3, a very old row that holds only `sets_detail` gets no LAST line** (`_bestWithoutLoad`). Refused: the load of LAST is read from `sets` alone, so with the suggested reader such a row of a loaded lift would say "8 REPS" and drop its kilos. No line is the safe answer, as before.

## Used in a browser

The web build of 84700e6bb with a local database and restored logs, 400 px wide: "plank" under the chip PUSH and "farm" under CORE show their matches under IN OTHER CATEGORIES in both sheets; Plank says LAST: 45 SEC, Push Up (12, 15, 10) LAST: 15 REPS, Barbell Bench Press LAST: 66.0KG × 8 REPS as before; the question says "Equipment you don't have: none → Bench, Cables" and "Injuries: none → Knee".

## Tuning entry
- **2026-12-31** - blast-radius feature - 2 findings; 2 refused with a reason; tuning: a suggested "use the shared reader" is checked against the OTHER value on the same line, or the two come from different rows.
