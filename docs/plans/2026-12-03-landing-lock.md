# Plan — advisory landing lock + round log for `land_pr` (OI-309 follow-up)

Branch / worktree: `landing-lock` (to create with `sh scripts/new-worktree.sh landing-lock`). Blast radius **platform**
(`scripts/land_pr*`, `scripts/git_safety_hook.dart`, `docs/architecture/hooks.md`). Tier **L** (§4.12.6). Execution
mode (§4.12.7): **inline**, one worktree, single writer. Type `feat(process)`; not a bug fix, so no diagnose-doc.
STATUS: DRAFT rev 0. Needs plan review x2 before execution (§4.12.1).

## 1. Problem, measured (2026-12-03, founder directive: "I am wasting time on this")

Source: `git log origin/main --first-parent` and `gh api repos/upendraprasad19/avya/actions/runs?event=pull_request`.

- 8 days (2026-11-25..12-02): 51 merges to `main`, median gap 99 min, 1 of 50 gaps under one CI run (16 min), but 20 of 50
  within 60 min of the previous: merges come in **bursts** (12-01: 14 merges; 12-02 16:02/16:20/16:37/17:32).
- 2026-12-01..12-03 (38 merged PRs, 121 PR CI runs): 3.2 runs per PR (96 green, 14 failed, 11 cancelled);
  **20 of 38 PRs (53%) had another PR merge while they were in flight**; median first-CI-to-merge 85 min against a ~12 min
  green run; ~35 CI minutes per PR against ~12 ideal.
- What this does NOT show: the split between re-syncs forced by main moving and new heads pushed for review fixes. Step 0
  (the round log, D2) exists to measure that split on real landings.
- The human cost: `roundNext` gives up after `maxRounds = 3` with `needs-human`
  (`scripts/land_pr_lib.dart:117-122`), so in a burst the founder re-launches landings and watches them.
- Correction to an earlier chat claim: a PR already green on the current main tip does NOT need a "skip re-run" feature.
  `land_pr.dart:359-379` re-reads `commits/<head>/check-runs`, which is already green, on the first poll. Not in scope.

## 2. Prior decision this plan reopens

`docs/plans/merge-train.md` section 1 row "A lock around the landing" REJECTED a lock: "Needs mutual exclusion from
`mkdir`/`mv`/`kill -0`; every automatic-reclaim design of that shape was broken in review (OI-92) ... buys one wasted CI
run, not correctness; a hand merge bypasses any lock (R1)". GitHub merge queue / auto-merge stay rejected (personal
account, no rulesets; `safe_pr_merge.sh` must stay the one merge control).

Why reopen, and why OI-92 does not apply:

1. **New evidence:** the plan priced the lock at "one wasted CI run". Measured: 53% of PRs overlap another landing and
   cost 3.2 runs each (section 1). In a burst of N landings the unserialized cost grows like N(N+1)/2 rounds.
2. **Different shape.** OI-92 refuted *correctness-critical local mutual exclusion* (`mkdir` + owner file + `kill -0`,
   decide-then-act reclaim). This lock is **advisory** (efficiency only) and its arbiter is the **git remote**:
   - Acquire = create the ref only if absent (`git push --force-with-lease=<ref>: ...`, the compare-and-swap
     `scripts/mint_oi.sh` already relies on, `mint_oi.sh:211`). The server's ref lock decides the winner. It works across the
     VPS and the laptop with no shared filesystem.
   - Reclaim = overwrite with `--force-with-lease=<ref>:<exact-old-sha>`. Two reclaimers read the same expired tip; the
     server lets exactly one succeed. There is no decide-then-act window to race on.
   - **Correctness never depends on it.** A slow holder whose lease was reclaimed, a hand/web-UI merge, or a lock-store
     outage all degrade to today's behaviour: the round loop (main-ancestor check, PR-head check, record replay,
     `safe_pr_merge`) still decides. This is the property that makes the OI-92 failure class non-fatal here.

## 3. Design

### D1 — Remote lease lock around the landing (the saving)
- Ref `refs/heads/lock/land`, one commit with an empty tree and no parent. Message = one JSON line:
  `{"holder":"<host>:<pid>","branch":"<b>","pr":<n>,"acquired":"<iso>","expires":"<iso>"}`.
- Scope: taken in `rounds()` before round 1's sync; released (delete with `--force-with-lease=<ref>:<own-sha>`) on every
  exit path incl. `_Stop`, `_Interrupted` and the zone handler. **`--ci-only` never takes it** (it merges nothing; review
  rounds must stay parallel).
- Lease TTL 30 min; renewed (a new commit with lease on own sha) at each phase boundary and during the CI wait whenever more
  than 5 min since the last renewal (the poll loop already ticks every 30 s). A crashed holder therefore blocks others for
  at most one TTL. `--break-lock` is NOT added (reclaim covers it).
- Waiters: poll every 30 s +- jitter, print `land_pr: waiting for the landing lock (held by <holder> pr <n>, <m> min)`, give up
  after `--lock-wait-ms` (default 4 h) with the existing `needs-human` result word (no new word: parsers read exactly one
  `result:` line and the word set is closed).
- **Fail open:** any git/remote error while acquiring or renewing prints `land_pr: lock unavailable (<why>); landing
  without it` and proceeds unlocked (today's behaviour). `--no-lock` is the explicit opt-out.
- A holder that finds its lease reclaimed on renewal prints a warning and CONTINUES (advisory); it does not abort a merge.

### D2 — One summary line per landing (the measurement)
- Before `result:`: `land_pr: summary rounds=<n> restarts_main_moved=<n> lock_wait_s=<n> ci_wait_s=<n> lock=<held|skipped|unavailable|ci-only>`.
- Information only, like the `sweeps:` line: it can never change the result word or exit code.

### D3 — Unchanged on purpose
`maxRounds = 3` and `roundNext` stay (hand merges and direct pushes still move main). Revisit only after D2 data.

## 4. Touch list
- `scripts/land_pr_lib.dart`: pure lease parse / expiry / decision (`LeaseDecision`), summary-line formatter.
- `scripts/land_pr.dart`: acquire / renew / release around `rounds()`, `--no-lock`, `--lock-wait-ms`, seams
  `--lock-remote <url-or-path>` and `--lock-ttl-ms` for tests; summary line.
- `scripts/git_safety_hook.dart` (+ its test): sanctioned exemption for the lock-ref push, exactly like `mint_oi.sh`'s
  ref-create push. Verify FIRST how `mint_oi.sh` avoids `scripts/pre-push.sh` (its header says "NOT a git push"); copy that
  mechanism or the lock push will run `flutter analyze` on every renewal.
- `docs/architecture/hooks.md` (lock section), `docs/plans/merge-train.md` (a dated addendum on the "lock" row and R1).
- NOT touched: `.github/workflows/`, `plan_generator`, CLAUDE.md (no new invariant; avoids the context-budget gate).
- Sweep `test/` for source-grep contracts on `land_pr.dart` before editing (§4.9 row), repoint never loosen.

## 5. Tests (behavioural, against a real local bare repo as `origin`)
1. Two concurrent acquirers: exactly one wins; the loser waits and acquires after release.
2. Expired lease, two concurrent reclaimers: exactly one wins (the OI-92 case).
3. Crash simulation: holder killed (SIGKILL) -> a waiter acquires after TTL, not before.
4. Renewal keeps the lease; reclaimed-lease holder continues with a warning.
5. Remote unreachable / push rejected for a non-race reason -> proceeds unlocked, exit status unchanged.
6. `--ci-only` and `--no-lock` never touch the ref.
7. Released on `_Stop`, SIGTERM during CI wait, and merge-unverified.
8. Summary line present on every exit and never alters `result:`.
Mutation proof (§4.4 r21) for each: replace the lease argument with a bare `--force`; drop the release in `finally`; compare
expiry with `<=` instead of `<`; treat unreachable remote as fatal. Each must redden at least one test; record counts in the
review record.

## 6. Rollout, review, rollback
- Review: full x2 (L tier, §4.12.1) + B-pass; record `docs/plan-reviews/landing-lock.md`. Reviewer briefs carry
  `docs/agent_brief_preamble.md` and lenses from `docs/audit/LENS_REGISTRY.md` for concurrency / race, and fail-open behaviour.
- Ship default ON with `--no-lock` as the escape (one full review, vs. ship-dark + a second full review at the flip; the lock
  is advisory and fail-open, so the dark phase buys little).
- First real use: land the plan's own PR with the lock plus a second concurrent landing from the other machine.
- Rollback: `--no-lock` per run; revert the commit; delete `refs/heads/lock/land` on the remote. Nothing else depends on it.
- Success measure (re-run the section 1 queries after one burst week): PRs with >=1 overlapping merge no longer cost >1
  extra round; zero `needs-human` from `mainMovedMessage`; runs per PR toward <=2.

## 7. Risks and open questions
- **R1** a hand/web-UI merge bypasses the lock: unchanged, the round loop still covers it.
- **R2** stale lock after a crash costs waiters up to 30 min: accepted; TTL is a flag-free constant, tune after D2 data.
- **R3** the lock ref is a branch: `lock/` must be protected from `retire_worktree_lib.dart` branch deletion
  (`protectedBranchReason` list) and from CI branch-push triggers; check `.github/workflows/test.yml` `push:` filters.
- **R4** fairness: random wake order, no FIFO. Starvation is bounded by `--lock-wait-ms`; a ticket queue is deferred
  to a later plan ONLY if the D2 data shows lock_wait outliers (state that in the review record, not as a deferral here).
- **Q1** does the VPS git token allow pushing a new `refs/heads/lock/*` ref (it does for `refs/heads/oi/*`)?
- **Q2** the laptop runs the same scripts from its own clone: confirm both machines read the same lock ref via `origin`.
