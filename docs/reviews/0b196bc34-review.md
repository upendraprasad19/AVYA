---
reviewed_at: 2027-01-02T04:16:44+05:30
staged_against: 0b196bc344950a28449f30109c05e31b2635fb0a
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [refused_while_not_at_fault, passes_while_at_fault, wiring_in_hook_and_ci, stale_text, open_branches_simulated, tests_against_the_real_value, can_a_stranger_get_unblocked]
findings_count: 11
verdict: accepted
---

# Code review: the reuse gate stops a commit, PR 781

Verdict of the seat: converges with a test of the real value and no merge before 2027-01-03 02:27 IST. No P0 or P1.

1. **P2, too early.** Held until then; the comment no longer names a duration. **Fixed.**
2. **P2, no test of the real value.** The tests overwrote it. **Fixed:** the copy keeps it.
3. **P2, a revert has no way through.** **Fixed in words:** the header says how, with the founder's yes; the tests go red with it on purpose, so it cannot stay unnoticed.
4. **P2, the local check read the disk.** Unfinished work blocked an innocent commit or hid a rise. **Fixed:** what is staged is judged; with open conflicts, the files as they are.
5. **P3, "Use use it".** **Fixed.**
6. **P3, unreadable base says nothing useful.** **Fixed:** what it is and what to do.
7. **P3, lenient locally without origin/main or with an old one.** Kept: CI compares strictly.
8. **P3, a swap can become a rise once main is lower.** Kept: right by the rule.
9. **P3, is GitHub's merge of a PR a real merge commit?** Checked: two parents, and the run of this PR compared with `7ca8f8a6f`, the tip of main.
10. **P3, two green PRs can together leave a file unused.** Kept, known in the plan: main's own run tells.
11. **P3, no record yet.** **Fixed.**

Simulated after the flip: PRs 779, 780 and 626 pass.

## Breaks

| Break | Tests red | The first of them |
|---|---|---|
| `warnOnly` back to true | 10 | local: one more is refused, and the answer names the file and the shared piece |
| the disk is read instead of the staged tree | 1 | local: what is staged is judged, not the unfinished work beside it |
| open conflicts are not judged | 1 | local: a merge with open conflicts is judged on the files as they are |
| the answer does not say what is counted | 1 | local: what is staged is judged, not the unfinished work beside it |

## Tuning entry

- **2027-01-02** - blast-radius platform - 11 findings; 0 false_alarm; tuning: when a switch is flipped, ask which test reads the real value; for a commit gate, ask whether it judges the index or the disk.
