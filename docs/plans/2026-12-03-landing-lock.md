# Plan — advisory landing lock + round log for `land_pr` (OI-309 follow-up)

Branch / worktree: `landing-lock` (create with `sh scripts/new-worktree.sh landing-lock`; review record
`docs/plan-reviews/landing-lock.md`). Blast radius **platform** (`scripts/land_pr*`, docs). Tier **L** (§4.12.6).
Execution mode (§4.12.7): **inline**, one worktree, single writer. Type `feat(process)`; not a bug fix, so no diagnose-doc.
STATUS: **rev 1** (round-1 reviews done: seat A `harden`, seat B `harden`; round 2 is next, on THIS text, §4.12.1).

## 0. Founder decision this plan rests on (OI-449 reopened, explicitly)

`docs/plans/merge-train.md` R1 (line ~310) records: "Founder decision 2026-11-03 (OI-449, option b): accepted, no lock will be
added; a crash-stuck lock is the worse failure." `sync-resolver.md` D10 and `merge-train.md` section 3.3 say the same.

**This plan supersedes that decision.** Basis, in the founder's own words in chat on 2026-12-03: "I think I'm wasting time on
doing that" (the manual relaunch and watching of landings), "i'm not against building a lock", and, after being shown the
process, the options and the measured evidence, "Yes, revise the plan with the lock". The evidence is in section 1.
OI-449's worry (a crash-stuck lock is the worse failure) is answered in D1: a stuck lock costs at most one lease plus a skew
margin (about 35 min), is reclaimed by a server-arbitrated compare-and-swap, and every lock failure falls open to today's
behaviour. At execution start mint a new OI (`scripts/mint_oi.sh`) that records "supersedes OI-449 option b" and the trigger
in section 8.

## 1. Problem, measured (2026-12-03)

Sources: `git log origin/main --first-parent`; `gh api -X GET repos/upendraprasad19/avya/actions/runs -f event=pull_request`
(`per_page=100&page=N`). Seat B re-derived every number independently; they reproduce within a moving window.

- Cadence: 54 merges in 8 days (11-25..12-02 IST), median gap 94 min, 1 of 54 gaps under one CI run (16 min), 23 of 54 within
  60 min of the previous. Merges come in **bursts** (12-01: 14; 12-02: 16:02, 16:20, 16:37, 17:32).
- 41 merged PRs since 12-01 IST, 130 PR CI runs (104 green / 15 failed / 11 cancelled): **3.2 runs per PR**; median first-CI-to-
  merge **85 min** against a **11.5 min** green run (max 14.3).
- **Where the runs go (head-commit classification of every run, seat B):**

  | Run head | Runs |
  |---|---|
  | plain commit, green (review-round `--ci-only` pushes, fixes) | 68 |
  | merge-of-main commit, green or red (**caused by main moving**) | 40 (**31%**) |
  | plain commit, failed (real fix cycles) | 11 |
  | plain commit, cancelled (`cancel-in-progress` on superseded pushes, `test.yml:17-19`) | 11 |

  So main-moving costs about **one extra run per PR**, not a quadratic blow-up. **Retracted:** the earlier "N(N+1)/2"
  argument is unsupported. "51% of PRs had another merge in flight" overstates collisions (it counts a PR's whole review time).
- What the lock buys: about 31% fewer CI runs, no `needs-human` give-up at `maxRounds = 3` (`land_pr_lib.dart:117-122`) in a
  burst, and **no manual relaunching**. What it does NOT buy: **wall-clock time** (three overlapping PRs still finish at 12, 24
  and 36 min, same as today; and the `supabase-tests` job's shared concurrency group, `queue: max`, may be the real floor in a
  burst). Success is therefore measured in runs per PR and `needs-human` count, never in speed. Actions minutes are probably
  free (public repo); not verified. The founder-facing cost is attention.

## 2. Prior decisions and alternatives considered

- **GitHub merge queue / auto-merge: not available.** GitHub's docs: merge queues are for public repos owned by an
  organization or private repos on Enterprise Cloud; this repo is personal-account public with no rulesets (`gh api .../rulesets`
  -> `[]`). Auto-merge has the wrong semantics without required checks. Same conclusion as `merge-train.md` section 1.
- **Industry survey (verified 2026-12-03):** GitLab merge trains and Zuul gating test each change on top of those ahead of it
  in parallel and restart the ones behind a failure; Zuul's worst case degrades to one change at a time; Uber's SubmitQueue
  adds a conflict analyzer so disjoint changes skip the wait. Common to all: one server-side owner of the queue, merged-result
  testing, fail-safe behaviour. At about 6 merges a day a depth-1 queue (this lock) is the right size; speculation and conflict
  analysis need CI capacity and monorepo structure this repo does not have.
- **Raise `maxRounds` / auto-relaunch on `mainMovedMessage` (seat B P2-6):** one line, no remote state, fixes the give-up but
  not the 31% extra runs, gives no ordering and no visible "who is landing". Not chosen; the founder chose the lock. It stays
  untouched (`maxRounds = 3` unchanged) because hand merges and direct pushes still move main.
- **Local `flock`:** does not span the VPS, the laptop and cloud sessions. Rejected.
- **OI-92 (`scripts/_git_lock.sh:78-117`) does not apply.** It refuted correctness-critical local mutual exclusion built from
  `mkdir`/`mv`/`kill -0` with decide-then-act reclaim. This lock is **advisory**, arbitrated by the git remote's ref update
  (seat A verified: 12-way and 5x10 concurrent creators and reclaimers produced exactly one winner every time; a stale release
  is rejected harmlessly), and correctness never depends on it (section 3, D5).

## 3. Design

### D1 — Remote lease (the saving)
- **Ref** `refs/heads/lock/land` on `origin`. Commits have an empty tree. Message is one JSON line:
  `{"v":1,"holder":"<host>:<nonce>","pid":<n>,"branch":"<b>","pr":<n>,"seq":<n>,"acquired":"<iso>","expires":"<iso>"}`.
  `nonce` is random per run (never a bare pid). `seq` increments on every renewal so every renewal changes the sha.
- **Transport: plain `git` everywhere** (VPS, laptop, cloud). No `gh api` (it has no CAS update). Every lock git call is run
  as `git -c core.hooksPath=<empty dir> ...` (the empty dir is created under the git common dir, like
  `land_pr.dart:523-524`; no `/dev/null`, which Git-Bash spells differently), so `scripts/pre-push.sh` (`flutter analyze`,
  `pre-push.sh:127-141`) never runs for a lock push. Commits are made with `commit-tree` and the fixed identity
  (`land_pr.dart:538-545`). Every lease is the **full 40-hex sha** (an abbreviation is a client error). Every call has a
  timeout of `fetchTimeoutMs` (120 s). `GIT_TERMINAL_PROMPT=0`.
- **Acquire:** parentless commit pushed with `--force-with-lease=refs/heads/lock/land:` (create-only).
- **Renew / reclaim:** a **child** commit (`-p <expected-sha>`), pushed with `--force-with-lease=refs/heads/lock/land:<expected-sha>`
  (a parentless renewal would be a non-fast-forward and is rejected under `receive.denyNonFastForwards`; seat A, F9). The
  lease body is read with `git fetch origin refs/heads/lock/land` and `FETCH_HEAD` (per-worktree; never a shared
  `refs/remotes` ref, `mint_oi.sh:138-143`).
- **Release:** `git push --delete`-equivalent with `--force-with-lease=refs/heads/lock/land:<own-sha>`. A rejection
  (`stale info`, including "already absent") counts as success: our lock is already gone or someone else's, and a stale
  release never deletes a newer holder's lock.
- **Result classification (every lock push):** `stale info` / `rejected ... (stale info)` = **lost race**. Any other failure or a
  timeout = **ambiguous**: run `git ls-remote origin refs/heads/lock/land` and compare the tip with the sha we tried to write;
  equal = we hold it (adopt it, the `mint_oi.sh:216-227` lesson); different or absent = lost; ls-remote itself failing =
  **unavailable** (fail open). `[remote rejected]`/hook/permission text = unavailable.
- **Expiry:** the lease is expired when `now > expires + 5 min` (skew margin) by the **waiter's** clock; the waiter logs the
  `acquired`-vs-local-now delta so skew between the VPS and the laptop becomes visible. A same-host fast path: if `holder`'s
  host equals ours and a `kill -0 <pid>` says that pid is dead, reclaim at once (a PID-reuse mistake costs only the advisory
  property, by design). Observation-based expiry (reclaim only after a sha has been unchanged for a TTL by the waiter's
  monotonic clock) was considered and rejected: it adds a full TTL to every crash recovery.
- **TTL 30 min, heartbeat 2 min.** Renewal is a `Timer.periodic` (the Dart event loop keeps running while a child runs), with an
  in-flight guard, so the long un-ticked phases (`sync_with_main.sh --commit`, `safe_push.sh` incl. pre-push analyze, the
  scratch-clone replay, the merge wrapper) are covered. Cancelled in `finally` and in `_finish`. A crashed or killed holder
  therefore blocks others for at most about 35 min.
- **Scope:** acquired in `rounds()` before round 1's sync, **after** `preconditions()`; released on every exit. **`--ci-only`
  never takes it** (it merges nothing; review rounds stay parallel).
- **After acquiring (seat A F8):** re-read the PR state and head (`prIsMerged` -> `resMerged`; closed/changed head -> the
  existing refusal), because `preconditions()` may be hours old after a wait.
- **Waiters:** try every 30 s +- jitter; print `land_pr: waiting for the landing lock (held by <holder>, pr <n>, <m> min)` at
  once and then a heartbeat line at least every 5 min (a silent run can be killed by the harness); call `_checkInterrupt()` on
  every tick so SIGTERM/INT/HUP is seen within 30 s. **Wait cap `--lock-wait-ms` default 90 min.** On expiry: warn and
  **proceed unlocked** (summary `lock=wait-expired`). It never returns a new or different result word.
- **A holder that finds its lease reclaimed on renewal** prints a warning and CONTINUES (advisory); it does not abort a merge.
- **Calling convention:** a landing may wait up to 90 min before its own CI. Launch it with the maximum background timeout
  (7,200,000 ms); the 30 min default kills a queued landing and leaves its lease to expire (documented in `hooks.md`).

### D2 — One summary line per landing (the measurement)
Before `result:`: `land_pr: summary rounds=<n> restarts_main_moved=<n> lock_wait_s=<n> ci_wait_s=<n> lock=<held|skipped|unavailable|wait-expired|ci-only|off>`.
Information only (like the `sweeps:` line): can never change the result word or exit code. The `land_pr_e2e_test.dart:121-155`
stdout assertions are checked for exact-line coupling.

### D3 — Release before exit
`releaseLock()` is awaited, bounded by a timeout, on all three exits: `_Stop`, `_Interrupted` (the lock is held until the
running child exits; stated, acceptable) and the `runZonedGuarded` handler (`land_pr.dart:640-685`, which today waits up to 30
min for children, then `_finish`), and **before** `_finish` calls `exit()` (`:109`). Heartbeat cancelled first.

### D4 — Unchanged on purpose
`maxRounds = 3`, `roundNext`, the record replay, `safe_pr_merge.sh`, `sync_with_main.sh`, `safe_push.sh`, CI workflows,
`plan_generator`, CLAUDE.md.

### D5 — Fail-open, stated precisely
Any lock error, an unreachable remote, a wait expiry, a lost lease, two simultaneous holders, `--no-lock`, a hand or web-UI
merge: each degrades to **today's** behaviour. Merge safety is untouched: `safe_pr_merge.sh` requires green CI on the PR's own
head; the main-ancestor check (`land_pr.dart:384-405`), the PR-head check (`:407-412`) and the record replay remain. The
residual fetch-main-to-merge window (`:386` to `:623`) is the same as today. Nothing in the lock can make stale CI mergeable.
(Correction to rev 0: wait expiry no longer maps to `needs-human`.)

## 4. Touch list
- `scripts/land_pr_lib.dart`: lease encode/parse/expiry/decision (pure), classification table, summary-line formatter.
- `scripts/land_pr.dart`: acquire / heartbeat / release around `rounds()`, post-acquire re-check, `--no-lock`, wait loop,
  summary line; CLI-only test seams `--lock-remote`, `--lock-ttl-ms`, `--lock-skew-ms`, `--lock-wait-ms`; header comment
  (`:28-31`, "No lock excludes a second run ...") rewritten.
- `scripts/land_pr.sh`: accept `--no-lock` and forward it (the wrapper rejects every unknown flag, `land_pr.sh:30-50`); header
  updated; test seams still never forwarded.
- `docs/architecture/hooks.md` (lock section; glossary row at ~:404 "NOT a lock" corrected), `docs/plans/merge-train.md`
  (dated addendum: section 1 "lock" row, section 3.3, R1 superseded), `docs/naming_conventions.md` (§4.7: landing lock, lease,
  `lock/land`, heartbeat).
- Tests: new `test/scripts/land_pr_lock_e2e_test.dart` + pure `test/scripts/land_pr_lock_lib_test.dart`;
  `test/scripts/land_pr_source_pins_test.dart` repointed (flag set now three; `land_pr.sh` no-`trap` pin kept);
  `test/scripts/land_pr_wrapper_e2e_test.dart` (new flag); `test/helpers/land_pr_fixture.dart` and the 810-line
  `land_pr_e2e_test.dart` pass `--no-lock` in ONE place so the existing suite runs the byte-identical old path.
- **NOT touched:** `scripts/git_safety_hook.dart` (it inspects only the Bash tool's command string; `land_pr`'s own
  `Process.start('git')` pushes are invisible to it, exactly like `mint_oi.sh`'s; rev 0 was wrong), `.github/workflows/`,
  CLAUDE.md. Sweep `test/`, `scripts/`, `docs/`, `.claude/` for `land_pr` source-greps before editing (§4.9 row);
  consumers found: `.claude/skills/code-review/SKILL.md:223`, `.claude/commands/build-apk.md:102`, the e2e `sweeps:` assertions.

## 5. Tests (behavioural; a real local bare repo is `origin`, via `--lock-remote`)
1. Two and eight concurrent acquirers: exactly one wins; the rest wait; each acquires after the previous release.
2. Expired lease, eight concurrent reclaimers: exactly one wins (the OI-92 case).
3. Holder SIGKILLed: a waiter acquires after TTL + margin, not before; same-host dead-pid fast path acquires at once.
4. Renewal changes the sha every time (`seq`); heartbeat keeps a lease alive across a child that runs longer than TTL.
5. Reclaimed holder: warns, continues, its release is rejected harmlessly and does not delete the new holder's lock.
6. Ambiguous push (push lands, client errors): re-read adopts the lock; unreachable remote: proceeds unlocked, exit status and
   result word unchanged.
7. Installed failing `pre-push` hook: lock pushes neither run it nor are blocked by it.
8. `--ci-only` and `--no-lock` never touch the ref; with `--no-lock` stdout is identical to today except the summary line.
9. Release on `_Stop`, SIGTERM during the lock WAIT (exits within about 30 s, nothing leaked), SIGTERM during CI wait,
   merge-unverified, a hung release push (bounded).
10. Wait expiry proceeds unlocked with `lock=wait-expired`; a PR merged by hand during the wait reports `merged`.
11. Skew: `expires` written by a clock 4 min ahead is NOT reclaimed early; 6 min behind IS reclaimed after margin.
12. Summary line present on every exit and never alters `result:`.
New file spawns subprocesses and sleeps: file-level `@Timeout`, `library;`, a short per-call `.timeout()`, no per-test timeout
override, one full-suite run (§4.9 row). Time is controlled by `--lock-ttl-ms` of about 1 s and `--lock-skew-ms`, no real sleeps
of minutes. **Mutation proof (§4.4 r21):** apply each, confirm it APPLIED with `grep -c`, run, record how many tests reddened:
(a) bare `--force` instead of a sha lease on reclaim; (b) skip the lease on delete; (c) drop `releaseLock` from `finally`;
(d) expiry `<=`/margin removed; (e) unreachable remote fatal; (f) heartbeat removed; (g) hooks path not isolated;
(h) ambiguous result treated as lost. Each must redden at least one test. A compile error is not proof. No new `check_*.dart`
gate is implied (§4.4 r24 not triggered).

## 6. Rollout, review, rollback
- **Review:** this is **round 2** on rev 1 (two context-blind seats, post-round-1 text, §4.12.1) plus a B-pass at merge
  (`bpass: accepted`, platform tier, `docs/blast_radius.yaml`). Round-1 findings are resolved in the table of section 9;
  the round-2 briefs carry `docs/agent_brief_preamble.md` and lenses L27, L36, and fail-open.
- **Default ON** with `--no-lock` as the closed-gate path (§4.6: the old path is preserved verbatim and reachable by the flag;
  this deliberately overrides step 1's "default closed" for an advisory fail-open mechanism; §4.12.4 allows it with the full x2
  review). The **pilot** is the landing of this plan's own PR with a second concurrent landing from the other machine.
- **Q1, permission to create `refs/heads/lock/*`:** the remote already accepts `oi/*` and `mig/*` creates, no ruleset exists.
  Verified at build time by creating and deleting a throwaway `lock/probe-<nonce>` ref (an outward-facing push: needs the
  founder's go at that step). If it is refused the lock fails open and the landing is unchanged.
- **Rollback:** `--no-lock` per run; revert the commit; delete `refs/heads/lock/land` on the remote. Nothing depends on it.
- **Success measure** (re-run the section 1 queries after one burst week, using the D2 line): `needs-human` from
  `mainMovedMessage` -> 0; main-move runs (the 31% bucket) -> near 0; runs per PR 3.2 -> about 2.2; lock waits visible.
  **Not** a speed-up (section 1).

## 7. Risks and open questions
- **R1** a hand/web-UI merge bypasses the lock: unchanged; the round loop still covers it.
- **R2** laptop sleep past the TTL: a reclaimed holder continues (two holders), which is today's behaviour; its release is
  harmless (test 5). Real VPS/laptop clock skew is unmeasured; the margin and the logged delta make it visible.
- **R3** the lock ref is a remote branch. CI `push:` is `[main, develop]` only (`test.yml:4`), Vercel's `ignoreCommand` skips
  non-`main`, `protectedBranchReason` (`retire_worktree_lib.dart:403-411`) guards local worktree branches only (`lock/land`
  is never one). Gates that enumerate remote refs fetch explicit refspecs (`oi/*`, `mig/*`). No change needed; verify
  `mint_oi.sh --prune` does not touch `lock/*` at build time.
- **R4 (not verified):** GitHub's update/delete CAS on a non-protected ref (same receive-pack semantics, but nobody pushed to the
  real origin); Windows Git-Bash behaviour of `core.hooksPath=<dir>` and of the lease push. Both are checked by the pilot.
- **R5** two landings of the SAME PR (VPS and laptop): the second waits, then the post-acquire re-check reports `merged`.

## 8. Non-goals (stated with reasons, tracked, not deferrals)
- **FIFO ticket queue.** The waiting room is unordered by design: at about 6 merges a day a few minutes of reordering is
  immaterial, a ticket scheme adds a crash case (an absent ticket holder blocks everyone). Tracked as an OI minted at execution
  start with `reopen_when:` the D2 line shows `lock_wait_s` p95 > 60 min over two burst weeks, or a founder request for ordering.
- Speculative / batched / conflict-aware queues (section 2): need CI capacity and structure this repo lacks.

## 9. Round-1 findings -> resolution

| Finding (seat) | Resolution |
|---|---|
| Pre-push `flutter analyze` on every lock push (A F1, B P1-1) | Empty `core.hooksPath` dir on every lock call (D1); test 7. `gh api` transport dropped. |
| `git_safety_hook.dart` change unnecessary (A F1, B P1-2) | Removed from the touch list (section 4). |
| Ambiguous push result leaks/loses the lease (A F2) | Classification table + `ls-remote` re-read, adopt on match (D1); test 6. |
| Renewal ticks only in the poll loop (A F3) | `Timer.periodic` heartbeat (D1); test 4. |
| Wait expiry returns `needs-human`; wait longer than harness cap (A F4, B P2-1) | Proceed unlocked; 90 min cap; heartbeat line; calling convention (D1, D5); test 10. |
| OI-449 founder decision uncited (A F5, B P1-3) | Section 0. |
| Clock skew (A F6) | Margin + logged delta; observation-based expiry considered and rejected (D1); test 11. |
| SIGKILL leaks a TTL (A F7) | Same-host dead-pid fast path, nonce (D1); test 3. |
| Stale preconditions after a wait (A F8) | Post-acquire re-check (D1); tests 10, R5. |
| Parentless renewal is non-FF (A F9) | Child commits for renew/reclaim; `FETCH_HEAD` read (D1). |
| Release not awaited before `exit()` (A F10, B P1-4) | D3; test 9. |
| Latency claim (A F11) | Section 1 states latency is unchanged. |
| R3 targets wrong list (A F12) | Section 7 R3 rewritten. |
| `land_pr.sh` rejects new flags; source pins; e2e suite; naming_conventions; "no lock" comments (B P1-2) | Section 4. |
| Evidence: 31% bucket, in-flight caveat, N(N+1)/2 (B P2-3) | Section 1 rewritten; claim retracted. |
| `--ci-only` safe by construction; result words closed set (B P3-2) | Confirmed, D2 adds no word. |
| Ship default ON vs §4.6 (B P2-2) | Section 6 states the override and why. |
| R4 / D3 deferral wording (§4.2) (B P2-4) | Section 8: non-goal with reason + tracked trigger; "revisit only after data" removed. |
| Test plan details, mutation evidence (B P2-5) | Section 5. |
| Missing simpler alternative (B P2-6) | Section 2. |
| Cite corrections (B P3-1) | check-runs read is `_waitCi` `land_pr.dart:459-467`; CAS push `mint_oi.sh:209-211`. |
