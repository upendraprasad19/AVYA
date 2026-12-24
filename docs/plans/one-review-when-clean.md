# Plan: one plan review when it finds nothing serious; the Stop hook asks the right session

Branch / worktree `one-review-when-clean`. Founder decision 2026-12-24 (chat): change 5 of the discipline optimisation, and the hook fault found
on the way. Blast radius **platform**. Execution mode (§4.12.7): **inline**. Type `feat(process)` + `fix`.

## 1. One clean round

Today every plan at `account` tier or above gets two independent reviews. Counted by hand on the 111 plans of 2026-10 to 2026-12 whose review
log tells the rounds apart: about 20 had a first round without P0 and P1; in one of these the second round found something serious (a sync change).

- The gate (`scripts/check_plan_review_record_exists.dart`) accepts `review_rounds: 1` when the record says `tier: one_clean_round`, `round1_p0: 0`
  and `round1_p1: 0`, the merge is not catastrophic, and EVERY changed path is in an area where one round is enough.
- The areas are a list of what is allowed (`pathNeedingTwoRounds`, `scripts/plan_review_record_lib.dart`): `lib/features/{home,train,nutrition,profile}/`,
  shared widgets, texts, theme, `docs/`, tests, skills. Inside product code a repository or a name of payment, login, sync, restore, referral or
  account deletion still needs two. The documents that are rules need two. A folder nobody listed needs two.
- Measured on the last 157 merges on `main` that touch code: 23 have only such paths, nearly all screen work. With a clean first round in about one
  plan of five that is a small saving; it costs nothing when it does not apply.
- Paths are the full diff of the merge against its first parent, the same list the tier is computed from (renames give both names).
- The counts are self-attested, like every other field. A P1 the author rejects still counts. The code review of the finished code stays as it is.

What is left as it was: `ship_dark_build`, the version-bump exemption, dependabot, one record for one landing.

## 2. The Stop hook (diagnose `c4e19b`)

- Range: HEAD without `main` and `origin/main`. After a merge on `main`: HEAD without `origin/main`. No mainline: silent, as before.
- Added reviews, subjects and the start date are read with `git log --no-merges`, so a sync brings in nobody else's files.
- `safe_commit.sh` appends `<sha> <session id>` to `.claude/.batch_close_sessions` when `CLAUDE_CODE_SESSION_ID` is set. The hook is silent, and does not
  write its marker, when every commit of the range (merges aside) is recorded as another session's. One commit nobody recorded, and it asks.
- The file is gitignored and on the list of files a retirement may delete. The variable is stripped from test children.

A cleared conversation has a new session id: it is asked again after its own next commit, and not at all when none follows.

## 3. Not done

No automatic reading of the reviewers' counts: the review texts have no fixed form. No change to the checklist rows.

## 4. Way back

Revert the pull request; records with `one_clean_round` that landed meanwhile are never judged again.

## 5. Tests and deliberate breaks

`plan_review_record_lib_test`, `plan_review_record_gate_e2e_test` (real gate, real merges), `batch_close_lib_test`, `batch_close_hook_e2e_test`,
`gitignore_classification_test`, `spawn_env_manifest_test`.

32 deliberate breaks of the code after round 1, run on GitHub (run 51571611161, `remote_mutants.sh`): 30 caught. The two others were folded: a test of the missing session
id used a log with a gap and could not fail (repaired; the break, applied again, turns it red), and one exclusion in the hook's first count changed no
reachable state (deleted).

## 6. Review log

Round 1 (2026-12-24, on 061f095d0): 0 P0, 0 P1, 3 P2, 8 P3. Adopted: the list of areas turned round (it missed referral, account deletion, repositories and most
gates); a commit nobody recorded makes the hook ask; words count at their start only (`display` is not `pay`); the write in `safe_commit.sh` is silent on a
read-only folder; the retirement test names the new file; stale "×2" sentences; the measurement is called what it is, a count by hand.
