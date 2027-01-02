---
reviewed_at: 2027-01-02T11:15:21+05:30
staged_against: 2c3264d331e3be7e4ff7478102ed1593fd2a7933
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [every_property_old_against_new, states_of_every_caller, copies_left_alone, dead_code, registry_rows, what_the_new_test_proves, merge_with_the_open_branches]
findings_count: 3
verdict: accepted
---

# Code review: one head for three sign-in screens

Verdict of the seat: no P0, no P1. Nothing changes to the eye or in behaviour.

1. **P3, four lines stood too far to the right.** **Fixed.**
2. **P3, the new test shows the head alone, not in its three screens.** Kept: the screens have their own tests (342 around them pass), and the seat compared the three callers by hand.
3. **P3, the arrow of the new-password screen has a key now.** Harmless; the same key as on the sign-in screen.

## Breaks

Two, one test red each: no arrow while something runs, an arrow where there is none.

## Tuning entry

- **2027-01-02** - blast-radius account - 3 findings; 0 false_alarm; tuning: when one widget replaces hand-drawn copies, compare what each parent does with its width, not only the copy itself.
