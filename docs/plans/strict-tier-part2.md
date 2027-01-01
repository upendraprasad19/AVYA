# Plan: strict changes go to GitHub before their review (part 2)

Branch / worktree `strict-tier-part2`. Founder decision 2026-12-27 (chat). Blast radius **platform**. Execution mode
(§4.12.7): **inline**, one worktree, single writer. `feat(process)`, no bug fix. "Strict" = blast-radius `catastrophic`, by
path or by content. Part 1 (`docs/plans/strict-tier-ci-first.md`, PR 708, merged as 6609fee34) blocks the merge of strict code
whose accepted reviews do not name the exact code. This part is only safe because that block exists.

## 1. Today (read at 6609fee34)

- `scripts/check_code_review_pass_exists.dart` (pre-commit) refuses the commit of a strict staged diff without a staged
  `docs/reviews/<hash>-review.md` that is accepted. So GitHub cannot test the code before the review, and §4.12.8 sends it to
  the local full suite: 77 to 116 min on the VPS, against 13 to 17 min on GitHub.
- `.github/workflows/live-integration.yml` starts on every push of a pull request that touches `supabase/migrations/**`,
  `supabase/functions/**`, two ledgers or itself. It uses the live project's secrets. All 17 strict merges of December touch
  those paths, so every draft push would start a live run.
- `safe_pr_merge` and `land_pr` already require that live job to be `success` for a strict PR with such paths (part 1).
- The pre-commit loop prints a gate's output only when it fails.

## 2. The new order for a strict change

1. Say once per branch whether the change fixes an open security weakness (U5). If yes: today's order, nothing changes.
2. Commit the draft on the feature branch (the commit prints a note), open the PR, `land_pr.sh <pr> --ci-only`. No live run.
3. On `ci-green`: code review and Hermes. Fixes are committed and tested the same way; both reviews name the last commit.
4. The records commit (`reviewed_commit` in both files, record `accepted`) is pushed.
5. That push starts the live run. `land_pr.sh <pr>` merges when everything, the live run included, is green.

**With a strict migration** the SQL cannot be committed under `supabase/migrations/` before its apply (Gate 14, the ledger). So the
draft lies in `supabase/local/drafts/<slug>.sql`, where the throwaway database of `test.yml` runs it. It is graded like the migration it becomes (U2b), so a SECURITY DEFINER draft is strict
from its first commit: the choice of U5 is asked before it is public, and it starts no live run. Code that already uses a new
column needs its entry in `backups/live_schema_columns.json` in the draft commit (`check_schema_column_refs.dart`). Run the gates that
scan `supabase/migrations/` against the final file before the apply; they first see it in the apply commit. After step 3 and the
founder's go: apply, then the APPLY commit (migration file, ledger, snapshot, draft deleted). That commit is strict code after
the reviews, so a seat compares the file byte for byte with the reviewed draft, both files get the APPLY commit as
`reviewed_commit` in the records commit, and the two commits are pushed together. Pushed apart, the first push is `refused` and starts
no live run; the second does. An Edge Function deploy has its own go at the same point.

## 3. Units

**U2b. A draft is graded like the migration it becomes.** `isMigrationSqlPath` (`blast_radius_content_rules_lib.dart`, the one
function all tier readers share) also answers true for `supabase/local/drafts/*.sql` and `test/sql/*_draft.sql`;
`docs/blast_radius.yaml` gets six globs in the catastrophic block: `supabase/local/drafts/*pseudonymize*.sql`, `*rls*.sql`,
`*security_definer*.sql`, and `test/sql/*pseudonymize*_draft.sql`, `*rls*_draft.sql`, `*security_definer*_draft.sql`. Only `_draft.sql`
under `test/sql/`: two old scripts there have `rls` and `security_definer` in their names and are no drafts. Deleting a draft reads nothing. No open pull request is changed by it (the two that hold a draft have no
SECURITY DEFINER). It only makes tiers stricter. Consequence: landing such a draft alone on `main` now needs both reviews.

**U3. The live run waits for the reviews.** A new first job `decide` in `live-integration.yml`:
- `if: github.event_name == 'pull_request'`, `runs-on: ubuntu-latest`, short timeout, no secret, no `env` from secrets,
  `fetch-depth: 0`. The runner has no Dart: `subosito/flutter-action` with the same version literal as the other jobs
  (`check_ci_flutter_version.dart` reads every workflow); no `pub get`, the script imports only `dart:` and its own libraries.
  It runs `dart scripts/review_binding.dart --base HEAD^1 --head <payload head sha> --branch <head ref>`; the
  sha and the ref reach the script through `env:`, never inside `run:`.
- Output `run`: `true` on `binding: not-strict` and `binding: ok`, `false` on `binding: refused`. `unreadable`, a crash or an
  unknown last line fails the job. The step is `scripts/ci/live_run_decision.sh` (CI configuration by its folder), so a test runs it
  with a fake `dart`. It reads the last line of STDOUT only, and word and exit code must agree (0 `not-strict`/`ok`, 1 `refused`).
  `dart scripts/...`, never `dart run`. Timeout 10 minutes. Head sha = `github.event.pull_request.head.sha`. Only the fixed words `run=true` / `run=false` go to `$GITHUB_OUTPUT`. The script's output goes to a
  file and is printed with `| ` before each line, so a path in a pull request cannot form a `::command::`.
- `live-tests` gets `needs: decide` and
  `if: ${{ !cancelled() && (github.event_name != 'pull_request' || (needs.decide.result == 'success' && needs.decide.outputs.run == 'true' && github.actor != 'dependabot[bot]' && github.event.pull_request.head.repo.full_name == github.repository)) }}`.
  Nightly, by hand and on `main` it runs as today, though `decide` is skipped there.
- `report` keeps `needs: live-tests` and its own `if`.

**U4. The commit check is relaxed.** In `check_code_review_pass_exists.dart`, only at the two places that refuse for a missing
or not accepted review: exit 0 with a NOTE when all of these hold, else refuse as today.
- `git symbolic-ref --quiet HEAD` is `refs/heads/<x>` and `<x>` is neither `main` nor `develop`.
- `git config --local --get-all branch.<x>.reviewFirst` gives exactly one line, exactly `false`.
A failed diff, hash or path read still refuses. The decision is a pure function with the two answers as input, inside the gate file (a new lib would need its own tier entry).
`scripts/safe_commit.sh` prints one line after a landed commit whose `Blast-radius:` trailer is `catastrophic`: this merges only
when an accepted code review and Hermes report name the commit they covered. It is true with and without a review.
The line is a reminder, no control: a merge commit or a hand-written trailer may miss it. The merge block is the control.
No installed hook file changes: the hook runs the worktree's own `check_*.dart`.

**U5. The choice.** `git config branch.<x>.reviewFirst false`: no open security weakness, GitHub first.
`... reviewFirst true`: it fixes one; the old local way stays (`run_full_suite.sh`, review of the staged diff, commit, then a
records-only commit with `reviewed_commit`). The refusal prints both commands with the branch name filled in, in single quotes, and says that the
repository is public. Unset refuses, so nobody publishes a weakness by forgetting. The tool cannot recognise such a fix; the session
decides, and asks the founder when unsure. Branch name, PR text and commit message never describe the weakness (§1).

**U6. `--ci-only`** needs no code. A test pins that a strict PR without reviews, with the live job skipped, ends `ci-green` and
calls no merge.

**U7. Texts**, all in this PR and before its review: CLAUDE.md §4.12.8 (number kept, short), process-invariants-detail.md
(§4.12.8, the exception paragraph), hooks.md (gate row, live run rows, the row of part 1, and that the pre-commit nudge "before pushing" is stale; keep the words `land_pr_source_pins_test.dart` pins), code-review and hermes-pass skills
(when they run, what the reviewer reads: `origin/main...HEAD`), update-docs SKILL.md item 26, the comments of
`docs/blast_radius.yaml`, `supabase/local/drafts/README.md`, GATE_INDEX.md (generated), `run_full_suite.sh` header, header of the commit gate and of the live
workflow, `supabase/migrations/CLAUDE.md` (apply commit), naming_conventions.md (`reviewFirst`), gate_test_ledger.yaml (the
gate's entry gains the new test), `sot_registry.yaml` only where an own entry describes the gate, context budget `--record`.

## 4. Tests (each red when its protection is removed)

| # | Case | Expected |
|---|---|---|
| 1 | strict, no review, feature branch, `reviewFirst false` | the real gate passes and says so; the merge is refused (part 1's tests) |
| 2 | the same by content: SECURITY DEFINER in a plainly named migration | as 1 |
| 2b | SECURITY DEFINER in `supabase/local/drafts/x.sql` and `test/sql/x_draft.sql`; the same by name; a README there; a deleted draft; `test/sql/x.sql`; the REAL registry on the six globs and on `test/sql/rls_initplan_ab_verify.sql`, `test/sql/security_definer_anon_revoke.sql` | strict in the commit gate, `blast_radius_from_diff` and `review_binding`; README, deleted, `x.sql` and the two old scripts not |
| 3 | `main`, `develop`, detached HEAD, each with `reviewFirst false` set for that name | refused |
| 4 | unset, `true`, `False`, `no`, two values, only in the global config, set for another branch | refused; the message names both commands |
| 5 | branch `x/main`, a branch with dots, a linked worktree | relaxed |
| 6 | review staged but `verdict: pending`, `reviewFirst false` / unset | relaxed / refused |
| 7 | index not readable, hash not computable, with `reviewFirst false` | refused |
| 8 | account and platform diff | as today, no note |
| 9 | a pending merge of main with a hand-made strict resolution | follows the same choice |
| 10 | `safe_commit.sh`: strict commit, account commit, failed commit, a merge commit without trailer | note / none / none / none, exit code unchanged |
| 11 | workflow shape: `decide` has no secret, does not run outside a pull request, no `${{ }}` inside `run:`; `live-tests` needs it; schedule, dispatch and push unchanged | pinned, each with a broken copy |
| 12 | the decision step's own shell, run with a fake `dart` for each last line, for a crash and for silence (spawned through `runSpawn`, file-level timeout) | `true`, `true`, `false`, fails, fails, fails |
| 12b | apply commit after the reviews, `reviewed_commit` not moved / moved in both files | `refused` / `ok` (part 1 rows, repeated through the decision step) |
| 13 | `--ci-only` on a strict PR without reviews, live job skipped | `ci-green`, no merge |

Existing strict fixtures (`merge_scope_gate_e2e`, `review_gate_*`, `blast_radius_*`) keep their expectations: nothing sets
`reviewFirst` there. `ci_integration_job_on_pr_test.dart:288` pins the old `if:`; it is repointed to the new one, with its triggers and guards kept.
No expectation is loosened. Row 13 only guards against a later edit. The `if:` is pinned as text; the two tries in section 5 prove its logic.
More than five breaks, so they run on GitHub (`remote_mutants.sh`).

## 5. Order and transition

U3, U6, U4, U5, texts: one PR, so no state of `main` has U4 without U3. This PR itself is platform and edits a workflow: it lands
with `--allow-workflow-change`, for `--ci-only` too. Its own first push starts the live workflow once (the file is one of its paths): `decide` must
say `not-strict` there, which is the first real try of the job.
**Second try, before the merge:** a throwaway pull request from this branch plus one comment line in a strict Edge Function, without
reviews. Expected on GitHub: `decide` green, `Live integration tests` skipped, `land_pr --ci-only` says `ci-green`,
`safe_pr_merge --dry-run` refuses. Closed unmerged, branch deleted. It costs no live run. Branches that are not synced keep the old check and the old order.
After the merge: the first real strict change is timed against the old way, and the sessions are told.

## 6. Stated limits

- The choice is a promise of the session, like `verdict: accepted` today.
- A strict draft is public before its review. That is the founder's decision; U5 is the exception.
- GitHub's merge button and `gh api` could merge before this part too, but then a strict commit already carried an accepted review
  file. Now it may not. The gate on `main` reports it afterwards and stops `/build-apk`. The founder is told in plain words.
- A review may find that a public draft fixes an open weakness. Then: delete the remote branch, close the PR, set `reviewFirst true`, fix and
  review locally, land quickly. What was public stays readable, so treat it as known.
- A security fix below the strict tier is not asked about, as today; the rule of §1 (private advisory) covers it.
- `decide` runs the PR's own script: it saves live runs, it is no wall against someone who can push.
- A branch name that is used again keeps its `reviewFirst` until the branch is deleted.
- A draft whose migration breaks only against the live data is noticed after the reviews, not before. The throwaway database of
  `test.yml` still tests every draft.

## 7. Review rounds

- **Round 1 (`harden`, no P0, no fail-open path).** Folded: Dart on the runner (P1); the order for a strict migration (P2); the test
  that pins the old `if:` (P2); a real try of the refused path (P2); flag for `--ci-only`, more texts, the note is no control,
  workflow commands in the log (P3). Not taken: the nudge "before pushing" in `pre-commit.sh` (it is the installed hook every session
  shares; one word is not worth a reinstall, and below strict it is as old as 2026-11-11); a second throwaway try with accepted reviews; it would cost a live run, and this
  PR's own push already proves the `run=true` path.
- **Round 2 (`harden`, no P0, no way to `main`).** Folded: a SECURITY DEFINER draft was not strict, so it could start a live run and was never
  asked about (P2; U2b answers both with one rule instead of an exception in `decide`, which would have let a lower-tier PR merge
  with a skipped live run); the merge button as a changed limit (P2); the schema snapshot in the draft commit (P2); stdout only, word
  and code, script file, timeout, quoting, line numbers, limits (P3).
- **Round 3 (`harden` for one wording gap, no P0 or P1; the reviewer of round 2 on the folds).** The six globs are written out and two old scripts
  are tested as not strict (P2, the reviewer's own wording); real registry and spawn helper in the tests (P3). U2b and the other
  folds held. Mechanical, so the plan is converged.
