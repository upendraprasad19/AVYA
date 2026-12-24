# Plan: one plan review when it finds nothing serious; the Stop hook asks the right session

Branch / worktree `one-review-when-clean`. Founder decision 2026-12-24 (chat): change 5 of the discipline optimisation, and the hook fault found
on the way. Blast radius **platform**. Execution mode (§4.12.7): **inline**. Type `feat(process)` + `fix`.

## 1. One clean round

Today every plan at `account` tier or above gets two independent reviews. Measured on the 111 plans of 2026-10 to 2026-12 whose record tells the
rounds apart: about 20 had a first round without P0 and P1; in one of these the second round found something serious (a data-sync change).
So roughly one second review in five can go.

- The gate (`scripts/check_plan_review_record_exists.dart`) accepts `review_rounds: 1` when the record says `tier: one_clean_round`, `round1_p0: 0`
  and `round1_p1: 0`, the merge is not catastrophic, and no changed path is in an area that keeps two.
- The areas are decided from the paths, not by the author (`pathNeedingTwoRounds`, `scripts/plan_review_record_lib.dart`): `supabase/`, `.github/`,
  `android/`, `web/`, `lib/core/`, shared repositories, services and providers, login, coach, onboarding, admin, the CI and landing scripts, the hooks,
  `CLAUDE.md`, the blast-radius list, `pubspec.*`; plus words in a code path (pay, subscri, sync, restore, auth, migrat, plan_engine, ...).
  The words are not asked of `docs/` and `test/`.
- Paths are the full diff of the merge against its first parent, the same list the tier is computed from.
- The counts are self-attested, like every other field. A P1 the author rejects still counts. The code review of the finished code stays as it is.

What is left as it was: `ship_dark_build`, the version-bump exemption, dependabot, one record for one landing.

## 2. The Stop hook (diagnose `c4e19b`)

- Range: HEAD without `main` and `origin/main`. After a merge on `main`: HEAD without `origin/main`. No mainline: silent, as before.
- Added reviews, subjects and the start date are read with `git log --no-merges`, so a sync brings in nobody else's files.
- `safe_commit.sh` appends `<sha> <session id>` to `.claude/.batch_close_sessions` when `CLAUDE_CODE_SESSION_ID` is set. The hook is silent, and does not
  write its marker, when the range holds recorded commits and none is this session's. In every doubtful case it asks.
- The file is gitignored and on the list of files a retirement may delete. The variable is stripped from test children.

A cleared conversation has a new session id: it is asked again after its own next commit.

## 3. Not done

No automatic reading of the reviewers' counts: the review texts have no fixed form. No change to the checklist rows.

## 4. Way back

Revert the pull request; records with `one_clean_round` that landed meanwhile are never judged again.

## 5. Tests and deliberate breaks

`plan_review_record_lib_test`, `plan_review_record_gate_e2e_test` (real gate, real merges), `batch_close_lib_test`, `batch_close_hook_e2e_test`,
`gitignore_classification_test`, `spawn_env_manifest_test`.

## 6. Review log
