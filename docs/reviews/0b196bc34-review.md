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
2. **P2, no test of the real value of `warnOnly`.** The tests overwrote it. **Fixed:** the switch is gone; the tests run the script as it is.
3. **P2, a revert has no way through.** **Fixed:** `reuse-gate-approved: <why>` in a commit message of that PR, with the founder's yes; locally a variable for the first commit. It counts for that PR alone and is printed as a warning.
4. **P2, the local check read the disk.** Unfinished work blocked an innocent commit or hid a rise. **Fixed:** what is staged is judged; with open conflicts, the files as they are.
5. **P3, "Use use it".** **Fixed.**
6. **P3, unreadable base says nothing useful.** **Fixed:** what it is and what to do.
7. **P3, lenient locally without origin/main or with an old one.** Kept: CI compares strictly.
8. **P3, a swap can become a rise once main is lower.** Kept: right by the rule.
9. **P3, is GitHub's merge of a PR a real merge commit?** Checked: two parents, and the run of this PR compared with `7ca8f8a6f`, the tip of main.
10. **P3, two green PRs can together leave a file unused.** Kept, known in the plan: main's own run tells.
11. **P3, no record yet.** **Fixed.**

Simulated after the flip: PRs 779, 780 and 626 pass.

## Second look, on `e4fb209d7`

1. **P2, the way out could not merge:** turning `warnOnly` on made required tests red. **Fixed** by the line above instead of the switch.
2. **P2, the fall back to the disk was silent, and a path over 100 characters took it.** **Fixed:** long paths are read, and the fall back is said.
3. **P3, a worktree without `lib/` on disk was refused.** **Fixed.**
4. **P3, "stage the fix, then run again" was not said.** **Fixed.**

Held against `commit -a`, `commit <path>`, `add -N`, a linked worktree, renames, deletions, a concluded conflict.

The breaks of both looks run on GitHub on the commit that holds these fixes; their table is added here after it.

## Tuning entry

- **2027-01-02** - blast-radius platform - 11 findings; 0 false_alarm; tuning: when a switch is flipped, ask which test reads the real value; for a commit gate, ask whether it judges the index or the disk.
