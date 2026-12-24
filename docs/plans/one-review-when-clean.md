# Plan: the Stop hook asks the right session (and why one plan review is NOT enough)

Branch / worktree `one-review-when-clean` (the name is from the first scope). Blast radius **platform** (hook and commit wrapper). Execution mode
(§4.12.7): **inline**.

## 1. Withdrawn: one plan review when it finds nothing serious

The founder agreed on 2026-12-24 to drop the second plan review when the first finds nothing serious, except for payment, login, sync, database and
plan engine. It was built (`tier: one_clean_round` in the plan-review gate) and taken out again after measuring:

- Counted by hand on 111 plans of 2026-10 to 2026-12: about 20 had a first round without P0 and P1, one of them with something serious in round two.
- Which changes are safe cannot be read from the path. A list of risky areas missed referral, account deletion and most gates (round 1). A list of
  allowed folders let through files that write the profile, move training days, or delete photos (round 2).
- A list that holds (screens and widgets only, no risky name, no storage or server call in the file, rule documents out) fits 1 of the last 157 code
  merges; without the look into the file, 4. With one clean first round in five, that saves about nothing.

So every plan keeps two reviews. Do not build this again without a new measurement; the code is in the history of this branch (e4990799e).

## 2. The Stop hook (diagnose `c4e19b`)

- Range: HEAD without `main` and `origin/main`. After a merge on `main`: HEAD without `origin/main`. No mainline: silent, as before.
- Added reviews, subjects and the start date are read with `git log --no-merges`, so a sync brings in nobody else's files.
- `safe_commit.sh` appends `<sha> <session id>` to `.claude/.batch_close_sessions` when `CLAUDE_CODE_SESSION_ID` is set. The hook is silent, and does not
  write its marker, when every commit of the range (merges aside) is recorded as another session's. One commit nobody recorded, and it asks.
- The file is gitignored and on the list of files a retirement may delete. The variable is stripped from test children.

Not asked: a cleared conversation (new session id) until its own next commit; a batch committed and merged within one turn, because nothing is left that
is not on `main`. The checklist rows are unchanged.

Way back: revert the pull request.

## 3. Tests and deliberate breaks

`batch_close_lib_test`, `batch_close_hook_e2e_test` (real hook, real `safe_commit.sh`, real repositories), `gitignore_classification_test`,
`retire_worktree_lib_test`, `spawn_env_manifest_test`.

17 deliberate breaks of the hook, its library, `safe_commit.sh` and the retirement list, run on GitHub (run 51571611161): 15 caught. The two others: a test
of the missing session id used a log with a gap and could not fail (repaired; the break, applied again, turns it red), and one exclusion in the hook's
first count changed no reachable state (deleted). The code review ran ten more: one gap (a sync merge in another session's worktree) got its test, one more was closed on the way.

## 4. Review log

Round 1 (2026-12-24, on 061f095d0): 0 P0, 0 P1, 3 P2, 8 P3. For the hook: a commit nobody recorded makes it ask; the write in `safe_commit.sh` is silent on a
read-only folder; the retirement test names the new file. Adopted.
Round 2 (fresh reviewer, on e4990799e): 0 P0, 1 P1 and 2 P2 on the one-review rule, which is withdrawn (section 1); for the hook 1 P2 (a landing within one turn
is not asked, now stated) and wording. No sequence found in which another path leaves the owing session unasked. The hook part is **converged**.
