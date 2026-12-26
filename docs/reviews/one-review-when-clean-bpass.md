---
reviewed_at: 2026-12-24T17:22:00+05:30
staged_against: e4990799e53bde150c5def8b1e6bdd9828d99ff0
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [guard_without_its_mirror, function_exception_swallow, test_green_for_wrong_reason, regex_and_path_matching, git_range_semantics, shell_portability, env_leaks_in_tests, doc_vs_code, blast_radius_mismatch]
findings_count: 3
verdict: accepted
---

# Code Review - one-review-when-clean, part 2 only (Stop hook; pull request 645, head e4990799e)

Scope note: the coordinator removed part 1 (the `one_clean_round` rule of the plan-review gate) from the branch while this review ran. Findings about it are dropped and not listed. (For the record only: I had found that its path list lets files through that the registry `docs/blast_radius.yaml` marks account or platform, for example `lib/features/profile/services/notification_prefs_repository.dart`, `profile_write_service.dart`, `lib/features/train/services/session_changes.dart`. It is moot if the rule is gone; do not bring the rule back with that list.)

Summary: no P0 and no P1 in part 2, one P2 (a guard no test pins). I tried to make the hook ask the wrong session, stay silent for the right one, count main's commits as the branch's, or break a commit through the new line in `safe_commit.sh`, and could not. What I found: two documents that do not match the code, and test gaps that are equivalent mutants or reachable only by a state I could not build.

## Finding 1 - P2 - test_green_for_wrong_reason
- **file:line:** scripts/batch_close_hook.dart:253-256 (`rev-list --no-merges` fed to `ownedByAnotherSession`); test/scripts/batch_close_hook_e2e_test.dart:219
- **claim:** `--no-merges` on that `rev-list` is what lets a worktree that synced with main (the usual state of another session's branch: `sync_with_main.sh` makes a merge commit that is on no mainline, so it IS in the range) stay silent for the wrong session. Without it the merge commit is unrecorded, `every(...)` fails, and the hook asks the wrong session again, which is the fault c4e19b fixes. No test pins it: the only "another session" fixture holds one plain commit by the wrapper.
- **verification:** mutant V (drop `'--no-merges'` from that `rev-list`), applied, ran batch_close_hook_e2e_test + batch_close_lib_test (47 tests): All tests passed. Reasoned: `git merge origin/main` on a branch gives a non-recorded commit that `git rev-list HEAD ^main ^origin/main` lists.
- **suggested-fix:** in the c4e19b e2e test, after the wrapper commit make a merge commit on the worktree (a branch with one commit merged `--no-ff`) and expect session-b still silent; the mutant is then red.
- **status:** fixed: the two-session test now contains a sync merge that git concluded itself; mutant V turns it red.

## Finding 2 - P3 - doc_vs_code
- **file:line:** docs/architecture/hooks.md:283 (the `Stop` hook row: "`batch_close_lib_test.dart` (**22**) + `batch_close_hook_e2e_test.dart` (**7**)")
- **claim:** the row states test counts and this change edits that very row, but leaves the counts. `origin/main` already has 27 and 12 `test(` calls in the two files; the head has 33 and 14 (this change adds 6 and 2). The row also says "mutation-proven on six legs", which the new legs (range, owner log) are not part of. A reader taking the row as the list of what is pinned gets a stale picture of the guard this change is about.
- **verification:** `grep -c "^\s*test("` on both files at head and on `git show origin/main:<file>`.
- **suggested-fix:** drop the numbers from the row (they rot each batch) or update them, and name the two new legs.
- **status:** fixed: the counts are gone from the row, the range and the ownership log are named.

## Finding 3 - P3 - test_green_for_wrong_reason
- **file:line:** scripts/safe_commit.sh:81; scripts/batch_close_hook.dart:229-244 (names and subjects read with `--no-merges`)
- **claim:** three breaks of the new code leave every test in `batch_close_hook_e2e_test.dart` and `batch_close_lib_test.dart` green: (a) mutant T, the `CLAUDE_CODE_SESSION_ID` non-empty test removed from `safe_commit.sh` (with an empty id the line written is `<sha> ` and the hook's `parts.length == 2` ignores it, so it is equivalent in behaviour, but it writes a junk line and the test of the missing id does not see it); (b) mutant S, `--no-merges` removed from the subjects log (equivalent unless a merge subject itself starts with `fix:`); (c) mutant R, `--first-parent` added to the names log (a sync merge then hides nothing it did not hide before; equivalent for the fixture). None of the three can give a wrong answer I could construct, but a reader who counts `--no-merges` on the names log as pinned by "the review is not this batch" is right only for that one of the three logs; the subjects log has no pin of its own.
- **verification:** mutants S, T, R run in my own clone against both test files, 47 tests, all green; each mutant confirmed applied (`git diff` not empty).
- **suggested-fix:** none required. If wanted: one fixture where a merge commit has a subject beginning `fix(x):` (a hand-written merge message) and the branch has no fix of its own, expecting no `feedback_*.md` row.
- **status:** fixed for S (the fixture's sync merge has a subject beginning `fix(y):`; the mutant is red); R and T accepted: neither can give a wrong answer.

## What I verified (no finding)
- Range (`chooseRange`, `_range`): feature branch, lagging local `main`, branch with no commit of its own, post-merge `main`, local `main` ahead of `origin/main`: each gives the own commits only (read against the e2e fixture and `git rev-list` semantics). No `main` and no `origin/main`: null, silent, as before. Only `origin/main`: `HEAD ^origin/main`. A sibling branch merged in (not on main) counts as the branch's own, as before.
- `ownedByAnotherSession`: `every` with `isNotEmpty`, a null/empty session id, an unrecorded commit, a line with other than two fields, the last line winning for a sha seen twice. Mutants A (`any`), F (own commits counted as foreign), Q (empty range counts as foreign) are each caught (2, 1, 1 tests).
- Merge commits: `rev-list --no-merges` for ownership (not pinned, Finding 1), `log --no-merges` for files, so a merge git concluded itself never blocks silence; an octopus is a merge too. Renamed files: the names log uses `--diff-filter=A` per commit; a rename is "R", not "A", so a renamed review is not counted as added (same as before the change, where `git diff --diff-filter=A` also used rename detection).
- `safe_commit.sh`: runs after `cd "$REPO_ROOT"`, so the path is the worktree's own `.claude`, whatever directory the caller stood in; `set -u` safe (`${...:-}`); the brace group with `2>/dev/null || true` survives a read-only folder and a missing `.claude` in dash (the `[ -d .claude ]` test) and cannot change the exit code, which comes after. Written after the HEAD check, so a failed commit records nothing.
- The session id: `CLAUDE_CODE_SESSION_ID` in this reviewer's shell is the id of the session that dispatched it (not the reviewer's own transcript id), so commits made by a subagent through the wrapper are recorded under the dispatching session, the one whose hook asks. I did not observe a hook payload from a subagent (`SubagentStop` is not wired).
- Test environment: `CLAUDE_CODE_SESSION_ID` is stripped in `childEnvStrippedNames`, mirrored in `spawn_env_manifest_test.dart` and allowed explicitly by the one test that sets it (`allowControl`); the file is in `regenerableIgnoredPaths`, in `.gitignore` and in `gitignore_classification_test.dart`.
- Documents: CLAUDE.md section 5 text, the diagnose doc's citations (`safe_commit.sh:82`, `batch_close_hook.dart:282`, `batch_close_lib.dart:54` and `:76` all land on the cited lines), hooks.md's two rows say what the code does ("every commit in the range, merges aside").

## Mutants (own clone of the head, TZ=Asia/Kolkata; lib tests: batch_close_lib_test; e2e: batch_close_hook_e2e_test)
| # | Mutant | Tests reddened |
|---|---|---|
| A | lib: `every` to `any` in ownedByAnotherSession | 2 |
| F | lib: drop `owners[s] != sessionId` | 1 |
| P | lib: `parts.length == 2` to `>= 2` | 0 (equivalent: ids hold no spaces) |
| Q | lib: drop `rangeShas.isNotEmpty` | 1 |
| R | hook: `--first-parent` on the names log | 0 (Finding 3) |
| S | hook: `--no-merges` off the subjects log | 0 (Finding 3) |
| T | safe_commit: drop the session-id test | 0 (Finding 3) |
| U | lib: `originMainExists` branch returns null | 9 |
| V | hook: `rev-list` without `--no-merges` | 0 (Finding 1) |
| W | hook: never read `session_id` from stdin | 1 |

## What I did NOT check
- No real Stop hook run in a live session, no real two-session incident; the hook payload of a subagent.
- Shallow clones, detached HEAD and a missing local `main` were reasoned from the code (`rev-parse --verify` failing gives null or the `origin/main` branch), not run.
- Windows paths and `sh` other than dash and bash.
- The full suite; the other jobs of CI; the documents outside the diff.
- Part 1 (removed from the branch).

## Triage
Two fixed, the third fixed in part and accepted for the rest, in the commit that adds this file.

## Tuning entry
- **2026-12-24** - blast-radius platform - 3 findings (0 P0, 0 P1, 1 P2, 2 P3); 0 false_alarm; tuning: none (a guard that keeps a merge commit out of an ownership test needs a fixture with a merge; also a count in a document row rots at once).
