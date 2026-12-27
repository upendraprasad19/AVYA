---
reviewed_at: 2026-12-27T18:34:14+05:30
staged_against: ed91a75fc (origin/main...HEAD of PR 708, CI green)
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [fail_open, guard_without_its_mirror, wrongly_refused_flows, shell_correctness, loosened_tests, document_false_statement, side_effects]
findings_count: 12
verdict: accepted
---

# Code review: a catastrophic change merges only when its reviews cover the exact code (PR 708)

A context-blind seat attacked the real scripts in temporary repositories. 1 P0, 0 P1, 1 P2, 7 P3, no false alarm.
The same seat then attacked the fixes in d37fc175d (about 45 push calls, none moved main) and found 1 P2 and 2 P3 more: findings 10 to 12.

## Finding 1 - P0 - fail_open
- **file:line:** scripts/safe_push.sh:244-247 (at ed91a75fc)
- **claim:** from a checkout of main, `safe_push.sh origin feat HEAD` (also `@`, `refs/heads/m*`) pushed unreviewed strict code to main: only extra words with a colon or a literal name were refused.
- **status:** accepted, fixed: after the branch only a fixed list of options passes, every other word is refused. Found while fixing: `safe_push.sh --mirror origin` put an option in the remote's place; refused too. Tests: "from main itself: a second refspec or an option in place of the remote never reaches main".

## Finding 2 - P2 - wrongly_refused_flows
- **claim:** `--force-with-lease=feat:<sha>` and `-o a:b` on a feature branch were refused.
- **status:** accepted, fixed by the same list; option values are not read. Test: "the usual options still pass on a feature branch".

## Finding 3 - P3 - guard_without_its_mirror
- **claim:** the raw-merge check in git_safety_hook.dart was skipped when an approved hatch in the same command ended the hook.
- **status:** accepted, fixed: it runs first. Test at the wire level.

## Finding 4 - P3 - document_false_statement
- **claim:** a merge inside `bash -c`, a subshell or a loop is not seen, the text said otherwise; the pattern is quadratic.
- **status:** accepted: the texts say what is seen, the pattern reads at most 2000 characters. No parser was added on purpose (this file's own history); the gate on main reports such a merge.

## Finding 5 - P3 - document_false_statement
- **claim:** the new block sat between a comment and the call it describes; a refusal keeps the older push record.
- **status:** accepted, fixed: block moved, the kept record is stated.

## Finding 6 - P3 - wrongly_refused_flows
- **claim:** a merge of main into develop that carries strict code is refused.
- **status:** accepted as a stated limit: refused is the safe side, and develop does not exist on origin.

## Finding 7 - P3 - document_false_statement
- **claim:** safe_merge.sh with `-s` or `-X` makes another merge than the one judged.
- **status:** accepted: comment corrected; safe_push.sh judges the merge commit itself before it leaves the machine.

## Finding 8 - P3 - guard_without_its_mirror
- **claim:** files the wrappers source or run were not on the judge list.
- **status:** accepted, fixed: _dart_bin.sh, dart_race_retry_lib.dart, sync_with_main.sh and .dart added.

## Finding 9 - P3 - fail_open
- **claim:** a cited folder answered with its first file.
- **status:** accepted, fixed: the returned name must equal the cited path. Test: "a folder named instead of a file does not count".

## Finding 10 - P2 - fail_open
- **file:line:** scripts/safe_push.sh:246 (at d37fc175d)
- **claim:** `safe_push.sh origin main --delete` deleted main; the next push then counted as a repository's first one and was not judged.
- **status:** accepted, fixed: the delete options are off the list (no script or document uses them). Test: "main is never deleted, and never pushed to an address the check did not read".

## Finding 11 - P3 - guard_without_its_mirror
- **claim:** with a `pushurl` the tip is read from one address and the push goes to another.
- **status:** accepted, fixed: a push to main or develop needs a named remote with one address for both. Same test, with `pushurl` and `pushInsteadOf`.

## Finding 12 - P3 - document_false_statement
- **claim:** the 2000-character limit of the raw-merge check was not in its stated limits.
- **status:** accepted, fixed in the comment.

## Tuning entry
- **2026-12-27** - blast-radius platform - 12 findings; 0 false_alarm; tuning: test a refusal list from every checkout state (here: standing ON the protected branch), and prefer a list of what is allowed over a list of what is refused.
