# Hooks, gates and infrastructure — full detail

> Moved VERBATIM out of root `CLAUDE.md` (context-lean batch, 2026-09-29): the §0 "Git hooks (FIVE)" + CI block, and the long cells of the §7 pointer table. Root keeps a short summary and bare `topic | path` rows that point here. Counts quoted in this file are point-in-time prose; re-derive them (`ls scripts/check_*.dart | wc -l` etc.) rather than trusting them.

## Git hooks (FIVE) — tiered by blast radius (formerly root CLAUDE.md §0)

Installed once per clone via `sh scripts/setup-hooks.sh` (Git Bash on Windows). Not
version-controlled into `.git/hooks/`. Bypass a single run with `--no-verify` (sparingly — CI
runs the same gates). See §4 process invariants for the no-deferred-failures policy.

> **All five hooks resolve Dart through `scripts/_dart_bin.sh`, never a bare `dart`.**
> `flutter/bin/dart` is a WRAPPER that takes the SDK update lock and shells out to
> `git rev-parse` on the Flutter checkout on EVERY invocation — and the lock SERIALIZES
> concurrent callers, so its cost scales with the gate loop's job count instead of dividing by
> it. Measured 2026-08-17 on the real hook, same worktree, same gates, both exit 0:
> **182149 ms → 98447 ms** (a second, load-contended pair: 399370 → 163744). Bare
> `dart --version`, which does nothing at all, costs **3.4–10.5 s** via the wrapper and
> **0.10–0.22 s** via the SDK exe. Two hypotheses were tested and REFUTED — do not re-run them:
> Windows Defender (the exe is scanned identically and costs 280 ms) and the hook's `GIT_DIR`
> leak reaching `dart.bat`'s git call (no measurable effect). Corollary: **raising
> `PRE_COMMIT_GATE_JOBS` is not the lever** — it bought ~20% while the wrapper was in the path
> (that was lock contention, not parallelism headroom) and nothing measurable now that it is not.
> Pinned by `test/scripts/dart_bin_resolver_test.dart`, whose mirror test fails if any hook
> reverts to a bare `dart run` or drops the `.` source line.

- **`scripts/pre-commit.sh` (gates only, ~98 s measured):** **96** `check_*.dart` files exist
  (`ls scripts/check_*.dart | wc -l`, re-run 2026-09-19 after retiring `check_migrations_live.dart`
  — see below); the loop runs **84** (12 are case-skipped), and 2 more
  (`check_no_deferral_euphemism`, `check_skipped_discipline_budget`) are invoked explicitly after
  it, so real pre-commit coverage is **86 of 96** — `check_regression_catalog` makes 87 on a
  merge only. **Which gates the skip lists may name is no longer prose:** since OI-155
  (2026-09-19) Gate 33's allowlist is a typed map of runners (`file(path)` / `loop(preCommit|ci)`
  / `manual(OI-NNN)`), each checked on every commit — a `file` runner must INVOKE the gate on a
  live line, a `loop` runner must not case-skip it, a `manual` runner must name an OPEN or
  IN_PROGRESS OI on the merged boards (CLOSED / absent / unreadable board ⇒ FAIL), and an
  allowlist key with no script on disk is itself a violation. Three gates are `manual:` today and
  run NOWHERE by construction — `onconflict_live_arbiter` + `two_user_cross_account` (OI-283: no CI runner), and `test_runtime_budget` (OI-101). (A fourth, `migrations_live`, was `manual(OI-223)`
  for the same reason — cannot pass, 125/139 migrations applied raw and never registered live —
  and was RETIRED in the same batch: OI-223 closed, the script deleted, Gate 14
  `check_migrations_applied.dart` already owning "applied live".) Closing any of those OIs turns Gate 33 red until the gate
  gets a real runner — that is the point.
  ⚠ These counts are PROSE and no gate validates them (`check_claude_md_citations.dart` checks
  `§N` heading citations, not numeric claims), so they go stale on any commit that adds a gate —
  as this row did (it said 90 / 76 / 78 from 2026-08-25 until 2026-09-19). Re-run the `ls`
  above rather than trusting the number.
  Bounded-parallel, `PRE_COMMIT_GATE_JOBS` default 4. Plus Gate 40 + conditional index regens (the OPEN and
  diagnose indexes are UNTRACKED local builds since A2: a staged board or diagnose doc is validated by the
  same strict builder and nothing is staged; exit 3 = validation passed, write failed = a warning) +
  merge-commit regression-catalog walk (preceded, in a tree with `scripts/build_local_indexes.dart` whose diagnose
  index is untracked, by `build_bug_index.dart --lenient`). Blocks the commit on any failure. Prints a non-blocking
  `/code-review` (B-pass) reminder when the staged blast-radius is ≥`account` — the review itself
  is MANDATORY before the merge per §4.3; the echo is only the reminder, not the gate.
  It does **NOT** run `flutter analyze` or `flutter test` (cost split 2026-08-11 — see ADR-0018).
  The two flutter steps dominated commit cost and were the most duplicated work in the pipeline:
  `test/contracts/` is a strict subdirectory of `test/`, so pre-push (≥account, except on a branch push since 2026-10-10) and CI each re-run
  those same files. ⚠ **The exact seconds are contested. OI-102 is CLOSED** (2026-08-11 — ADR-0018
  removed its trigger); the unanswered measurement half was carried forward as **OI-106** (`Verified:
  never`), which owns the still-unexplained "CI runs 690 files in 417s while local ran 478 in
  1114.6s — ~3.9× slower per file locally at ~4× the parallelism". Corrected 2026-08-17: this row,
  `scripts/pre-commit.sh` and ADR-0018 all still called OI-102 OPEN, while the board — the
  authoritative source — had marked it CLOSED the same day those three were written. An
  in-session run measured 845s total (analyze 212s cold / ~18s warm, contracts 521s), while
  OI-102's board-verified JSON-reporter run the same day measured the contracts subset alone at
  1114.6s over 477 files. Treat 845s as a floor, not a settled figure; the decision holds under
  either. `PRE_COMMIT_FULL=1` runs analyze + the FULL suite here; `PRE_COMMIT_LEGACY=1` restores
  the old analyze + contracts-subset behaviour. If both are set, `PRE_COMMIT_FULL` wins.
- **`scripts/pre-push.sh` (analyze always + blast-radius-tiered suite):**
  ⚠ **Branch-push skip (2026-10-10, OI-275, `push_class`):** the hook now reads git's pre-push stdin
  (it used to drain it). A push whose every ref is a well-formed `refs/heads/<x>` other than `main`/`develop`
  (`BRANCH_ONLY`) skips the ~39-minute local suite at a KNOWN ≥`account` tier — CI on the open PR runs the same
  suite (as parallel whole-file shards since 2026-10-11, OI-275 batch B3; it was ~13 min as one job —
  the measured wall clock is in `docs/audit/speedup-b3-test-matrix.closure.yaml`) and `sh scripts/safe_pr_merge.sh <pr>` refuses to merge a PR whose required jobs are not green
  (`main` has NO required status checks). A delete-only push (`DELETE_ONLY`) lands nothing and skips even with an
  empty range. Everything else (main/develop, tags, mixed, malformed/empty stdin, unknown tier, `PRE_PUSH_FULL=1`)
  runs the suite as before. Tests: `test/scripts/pre_push_branch_push_skip_e2e_test.dart`, `safe_pr_merge_*_test.dart`.
  The installed hook is a COPY: re-run `sh scripts/setup-hooks.sh` after pulling this change (drift is only a
  warning in `check_hooks_installed.dart`). **Install mechanics (A0, 2026-10-24):** `setup-hooks.sh` installs each hook
  ATOMICALLY and READ-ONLY (temp file next to the hook, `cmp` before and after, `chmod +x`/`a-w`, `mv -f`), records a
  failed hook and carries on (exit 1 with the list at the end), and writes `AVYA-HOOKS-README.txt` beside the hooks.
  The hooks dir is shared by every worktree, so install ONLY from the primary after `git fetch origin main && git merge
  --ff-only origin/main`; the installer REFUSES (exit 1, nothing replaced) when `origin/main` is not an ancestor of
  HEAD (behind, diverged or unreadable history, each with its own advice) unless `--allow-stale` is passed, REFUSES
  a tree that is not on `main` whose hook sources differ from `origin/main` unless `--allow-unmerged` is passed (on
  `main` that difference is only a WARNING: merged but not yet pushed), and notes when it runs from a linked worktree.
  A clone with no `origin/main` ref installs silently; an unknown argument exits 2 before anything runs. A failed
  `chmod +x` (unless the temp copy is already executable), a failed `git config core.sshCommand` and an unusable `cmp`
  are recorded failures, never silent. A plain `cp` over an installed hook FILE fails with `Permission denied` on
  purpose (an old tree's installer must not downgrade the shared hooks); the same message on the hooks DIRECTORY means
  its owner or mode is wrong (for example an install made with sudo). Rollback is `chmod u+w <hooks>/*`, then the
  installer. Windows: the FIRST install on Git Bash worked (founder, 2026-10-24); replacing already read-only copies (the
  `u+w` retry) is still unverified there until the first reinstall.
  Tests: `test/scripts/setup_hooks_atomic_install_e2e_test.dart`, `test/scripts/pre_commit_index_add_e2e_test.dart`.
  `flutter analyze --no-fatal-infos` runs **unconditionally**, above every early exit — placement
  is load-bearing, because on a `feature`-tier branch push it is the only compile check that runs
  anywhere (see the CI row).
  ⚠ **`--no-fatal-infos` suppresses INFOS, not WARNINGS.** A single `warning -` line makes analyze
  exit non-zero, the hook aborts, and git prints only `error: failed to push some refs` — no hint,
  no `remote:` line, nothing naming the file or the rule. **That error shape on a clean
  fast-forward means the LOCAL hook failed; read its output, not git's.** Measured 2026-08-26: one
  `avoid_dynamic_calls` warning among 268 infos cost a full push cycle, and it sat in the one file
  that had never been named in a `dart analyze` invocation. Analyze the files you WROTE.
  **Then the targeted contract sweep runs, for EVERY tier, unless the pushed branch has an open pull request**
  (OI-220, 2026-09-19; the exception 2026-12-24, founder, `docs/plans/push-sweep-open-pr.md`). The hook hands the
  branches of a plain branch push to `origin` to the runner (`--pushed-branches=`), the runner asks `gh` once per branch
  within 20 s in total, and it skips only when EVERY branch has an open, non-fork pull request into `main`/`develop`,
  whose CI runs the same files. No answer, no pull request, another remote, a tag, `main`/`develop` or
  `PRE_PUSH_FULL=1` runs it; `CONTRACT_SWEEP_ALWAYS=1` forces it; a delete-only push has nothing to sweep. After this a
  branch with an open pull request gets NO local test run, only analyze; the skip rests on the pull request existing, not
  on a CI run having started (a conflicted one gets none until it is synced), and `safe_pr_merge.sh` is what refuses an
  untested merge. The first push of a branch still sweeps: push the plan (prose under `docs/plans/` selects nothing)
  and open the pull request then. When it runs:
  `"$DART_BIN" run scripts/contract_sweep.dart --warn-only || true` selects the contract tests
  the push range can have broken — a changed path that is a `file:` of a SoT-registry concept
  → its `behavioral_test_path(_*)`; every changed non-doc file's basename → `git grep -l -F`
  over `test/`; changed `test/**_test.dart` themselves — over the three-dot
  `origin/main...HEAD` range, and spawns `flutter test <files> --exclude-tags golden`. Any
  unreadable input (registry, `git diff`, a `git grep` error, `origin/main` unresolvable) or
  internal exception falls back to the WHOLE `test/contracts/` subset — uncertainty must never
  look like a clean sweep. `--warn-only || true` is the §4.11 baseline; the hard-fail flip
  (after one clean batch, tracked on OI-220) removes BOTH tokens. Guards:
  `CONTRACT_SWEEP_SKIP=1` (kill switch) and `CONTRACT_SWEEP_NESTED=1` (set on its own spawn —
  on Windows the Dart spawn reaches the REAL flutter past a PATH stub, so without it the
  analyze e2e would recurse). It is deliberately NOT a `check_*` gate (the two loops enumerate
  `check_*` and the rule-24 ledger rejects non-`check_*` keys), so its wiring is pinned by
  `test/contracts/contract_sweep_wired_test.dart` and its proof is rule 21 (§7 row). Measured:
  1.9 s / 17 tests on a 15-file range; 18.5 s / 505 on a 366-file range.
  Then the full `flutter test` runs only when the pushed range's
  blast-radius is ≥`account` (auth/ai_coach/sync/ai-proxy/payment/migrations/CLAUDE.md/…).
  `feature`-tier pushes (docs / most of `scripts/` / `.claude/` / `backups/` / profile-only)
  **skip** the local full suite — note `scripts/` is NOT uniformly feature-tier: the hook scripts
  and the review/blast-radius machinery are individually pinned `platform` in
  `docs/blast_radius.yaml`.
  Fail-safe: any uncertainty runs the suite. Force it with `PRE_PUSH_FULL=1`. (Tier via
  `scripts/blast_radius_from_diff.dart`; lean-workflow batch 2026-06-01, analyze added 2026-08-11.
  Pinned by `test/contracts/hook_gate_placement_test.dart` +
  `test/scripts/pre_push_analyze_always_e2e_test.dart`.)
- **`scripts/pre-merge-commit.sh` (OI board integrity at the merge, ~2 s):** git invokes THIS
  hook — NOT `pre-commit` — for an automatically-created merge commit. Until 2026-08-17 it was
  not installed, so a **CLEAN auto-merge ran no hook at all**. That is the exact shape of the
  OI-number collision class: two sessions' board additions sit in different regions of the file,
  git combines them silently, and one number ends up naming two issues. Two places in the repo
  asserted the opposite — OI-112 (now in `closed_issues.md`; the line anchor this row used to
  carry rotted, which is its own lesson) and diagnose `b7e3d1:56-58`, both
  claiming "corruption cannot LAND — the merge commit regenerates the index and the gate fires" —
  and both were false for want of this hook. It runs the two board gates only
  (`build_oi_index.dart` for within-file duplicates, `check_oi_numbering_unique.dart` for
  cross-branch/cross-board), NOT the full gate loop: a merge needs board integrity, not a
  re-scan of a tree already gated at every commit on both sides. **A2:** when `docs/audit/OPEN_INDEX.md` is
  IGNORED (`git check-ignore -q`, not `ls-files`: a tracked or neither-tracked-nor-ignored file keeps the old
  backup/restore path byte for byte) the hook only validates: no backup, no restore (it would `rm -f` the fresh
  build), no "stale, `git add` it" NOTE; a duplicate `## OI-N` still exits 1, a failed write (exit 3) warns.
- **CI (`.github/workflows/test.yml`) is the full-suite source-of-truth for `main`** — analyze +
  full `flutter test` + all gates + a debug-APK compile + **the `deno-edge-functions` job**
  (in `test.yml`), which runs `deno test` AND a `deno check` type-check over the WHOLE
  `supabase/functions/` tree.
  ⚠ **That job was missing from this list until 2026-08-26, and the omission has teeth: until
  2026-09-12 there was no Deno on the dev machine, so NOTHING type-checked an Edge Function
  locally** — not `flutter analyze`, not the pre-commit gates (which are Dart source-greps), not
  pre-push. An EF type error was invisible until CI. It cost a red `main` that day: a removed
  `user_daily_snapshots` query orphaned two reads 60 lines below the edit, and `deno check`
  reported `TS2304 Cannot find name 'snapshot'` only after the push had landed. **Deno 2.9.6 is
  installed locally since 2026-09-12 (winget; `%LOCALAPPDATA%/Microsoft/WinGet/Links/deno.exe`)
  — run `deno check --node-modules-dir=none supabase/functions/<fn>/index.ts` on every EF you
  touch BEFORE the commit. ⚠ `--node-modules-dir=none` is load-bearing: the default `auto`
  mode replaced the TRACKED `node_modules/pg` with a symlink into `node_modules/.deno/` on its
  first run (22 files "deleted" in `git status`). Recovery: `rm -f node_modules/pg && rm -rf
  node_modules/.deno && git checkout -- node_modules/`. See `supabase/functions/CLAUDE.md`.**
  Nothing in the hooks runs it yet — it is a habit, not a gate; the pre-commit gates remain
  Dart source-greps. Also note CI's analyze step is named
  *"Flutter analyze (zero warnings allowed)"* (a step of the `analyze` job in `test.yml`) — stricter than a casual reading of
  the pre-push row suggests. ⚠ It triggers on `push: [main, develop]`
  **and `pull_request` targeting them** — **not on every push**. Counted live 2026-08-11:
  `git ls-remote --heads origin` = 29 refs (28 non-main); 8 have an open PR and so DO get CI on
  every push; the other ~20, including most `claude/*` working branches, get none. Corrected
  2026-08-11 — this row previously claimed "on every push, regardless of the local tier", and
  `pre-push.sh` justified its `feature`-tier skip with "CI runs it ~2 min after push (the
  backstop)" on the strength of it. (A first correction attempt overshot in the other direction,
  claiming "42 branches, none run CI"; 42 counts remote-*tracking* refs from `git branch -r`,
  including `origin/main` and refs deleted upstream, and it missed the PR trigger entirely.)
  The PR-less majority is exactly why pre-push analyze is unconditional rather than tiered.
  **The unit tests are a shard matrix (2026-10-11, OI-275 batch B3):** the `unit-test` job fans out into
  `Unit Tests shard n/N` legs, each running a disjoint set of WHOLE test files chosen by
  `dart scripts/ci_test_partition.dart n N` (the 0-based file i of the sorted `test/**/*_test.dart` list goes
  to shard `(i % N) + 1`), and the `unit-tests-gate` job — named exactly `Unit Tests`, the check name
  `safe_pr_merge.sh` requires green (`requiredSuccessJobs`) — passes only when every shard did. `/build-apk`
  Gate 3.5 and `reconcile_ci.dart` read no job name: they read the run-level conclusion of the whole
  `Test & Analyze` workflow, which any red shard turns red.
  **Not run twice on `main` (2026-12-24, plan `docs/plans/main-tested-once.md`):** on a push to `main` the job `Already tested?`
  (`scripts/ci_already_tested.dart`) asks whether the pull request ran these tests green on the same content: a merge of two
  parents, main's old tip inside the branch, the merge's tree equal to the branch head's, one merged pull request into `main`, and its checks green
  by the merge wrapper's own `evaluateCheckRuns`. Proven: `unit-test` and the gate are skipped, and `sweep-test` too when every sweep leg
  really ran there. Anything else, an error or 60 seconds without an answer: they run. Every other job runs on every push. The reason
  is in the run's summary; the repository variable `CI_ALWAYS_TEST_MAIN=1` switches it off. A pull request that changes the script or the two libraries it
  judges with (`safe_pr_merge_lib.dart`, `land_pr_lib.dart`) needs `--allow-workflow-change`, like one that changes `.github/`. Tests: `test/scripts/ci_already_tested_test.dart`
  and the matrix shape test.
  **Two matrices since 2026-11-24 (plan `docs/plans/2026-11-24-ci-sweep-split.md`):** the partition CLI now
  REQUIRES `--set core|sweep`. `unit-test` runs the core set (every test file not under `test/plan_generator/`,
  round-robin as above, 4 legs); the new `sweep-test` matrix (`Unit Tests sweep shard n/N`, 5 legs) runs the
  plan-generator sweeps, packed longest-first by the measured table `scripts/data/ci_sweep_durations.json`.
  The sweeps were 66-69% of all per-file test time and left two of four mixed shards near 21 min. The gate
  `Unit Tests` needs BOTH matrices `success`.
  **Scoped on a pull request:** each sweep leg has a scope step (`dart scripts/ci_sweep_scope.dart` over
  `git diff --no-renames --name-only HEAD^1 HEAD` of the merge commit) and its test step carries the job's only
  `if:` (`steps.scope.outputs.run != 'false'`). The sweeps are skipped ONLY when the script prints exactly
  `run=false`: no changed path is in the import closure of `test/plan_generator/**` (derived on every run), a
  declared input (`declaredInputs`: the exercise library, fixtures) or an always-run path. A push, a failing
  `git`/`dart`, a deleted Dart file, an unresolved import, a changed path that is not plain ASCII (git quotes
  it), a pull request that changes the scope or partition scripts or anything under `.github/` (the shell does
  not ask the script at all): the sweeps run. A skipped leg ends `success`, so
  `land_pr` prints `sweeps: ran | skipped (out of scope) | unknown` before `result:` (information only; it
  reads the test step's conclusion from `repos/{repo}/actions/jobs/{id}`). `ci-green` on a PR therefore means
  "every test whose inputs the PR changed"; a sweep red on `main` after a skipped PR is a scope miss, fixed by
  declaring the missed input. Tests: `test/scripts/ci_sweep_scope_test.dart` (exhaustive over the real
  closure; every path literal in every closure file must be classified). A local run without the sweeps:
  `flutter test $(dart scripts/ci_test_partition.dart 1 1 --set core) --exclude-tags golden`.
  This is NOT `flutter test --total-shards`, which was tried and reverted on 2026-08-10. The shell logic of both
  jobs is executed, and their wiring (`needs`, `if`, `continue-on-error`, the matrix keys, the step's last
  command) is pinned, by `test/contracts/ci_unit_test_matrix_shape_test.dart`.


## §7 pointer-table rows — full text (formerly root CLAUDE.md §7)

### Live schema column snapshot (Gate: `check_schema_column_refs.dart` validates every `.from().select/eq/gte/o...

| Topic | Path / detail |
|---|---|
| Live schema column snapshot (Gate: `check_schema_column_refs.dart` validates every `.from().select/eq/gte/order` + insert/update-key column ref in BOTH `lib/` (client) AND `supabase/functions/` (Edge Functions) — server-seam extension WI-1 2026-06-08, after the lib/-only gate stayed blind to 5 weeks of live cloud-contract bugs incl. the delete-account DPDP P0 b4e2a9) | `backups/live_schema_columns.json` — **regenerate in the SAME commit as any migration that adds/drops/renames a column** (regen SQL in the gate script header). Sibling gate `check_container_color_decoration.dart` blocks `Container(color:+decoration:)`. |

### Open-issues backlog — READ THE INDEX FIRST

| Topic | Path / detail |
|---|---|
| **Open-issues backlog — READ THE INDEX FIRST** | `docs/audit/OPEN_INDEX.md` — auto-generated, one line per open OI (`Blocked on` / `Verified` / line anchor), **~3,800 tokens (13,619 B, measured 2026-08-30)**. ⚠ This row said **"~950 tokens" for a month while the real figure reached 5,266** — TRUE when written (`e4bc9040`, 2026-07-29: 3,759 B ≈ 1,044 tok) and never re-derived, on the very row that tells every session to read this file first. **Do not trust this number either — measure it**: `wc -c docs/audit/OPEN_INDEX.md`, ÷3.6 for tokens. It is now gated (`check_context_artifact_budget.dart`, soft 15% warn / hard 50% block) precisely because prose cannot hold a number. The 2026-08-30 batch also capped `Blocked on`/`Verified` at 40 chars in the RENDER (`build_oi_index.dart`, reusing `_shorten`) — they were emitted RAW at up to 212 and 312 chars against a title capped at 74, which is where the bloat came from. Full detail: `docs/audit/open_issues.md` at the cited line (`Read(offset:, limit: 60)`); closed history archived in `docs/audit/closed_issues.md` — **which is where 27 CLOSED entries went on 2026-08-30, 46% of a board named "open"** (357,664 → 194,850 B — the FINAL figure across both archive commits; 200,300 B was the intermediate state after the first 26, and pairing the final count with the intermediate size is exactly the error round 1 caught here). Generator `scripts/build_oi_index.dart` regenerates on any commit touching the board (`pre-commit.sh`) and **fails closed** on a missing `Blocked on`/`Verified`. `closes-oi: OI-NN` is enforced at commit-msg by `scripts/check_closes_oi_cited.dart` when a status moves OPEN→CLOSED. Tests: `test/contracts/oi_index_test.dart`, `test/contracts/closes_oi_cited_test.dart`. **Why generated:** the board went 70 days unread because nothing referenced it, and its own "fixed by `check_open_issues_reconciled.dart`" note described a script that was never written. |

### Local indexes — the OPEN and diagnose indexes are untracked build products (A2, merge-conflict-treadmill, 2026-10)

`docs/audit/OPEN_INDEX.md` and `docs/diagnoses/INDEX.md` are **gitignored and untracked**: two branches that each add an
issue or a diagnose doc used to conflict in a file neither wrote by hand (47 of 52 replayed main-sync merges conflicted;
20 in `OPEN_INDEX.md`, 13 in `diagnoses/INDEX.md`). Plan `docs/plans/merge-conflict-treadmill.md` §6.

| Piece | What it does |
|---|---|
| `scripts/local_indexes_lib.dart` | the ONE home of: each index's input list, the diagnose-doc predicate (`.md`, not `INDEX.md`/`README.md`/`TEMPLATE.md`, so `x.md~` never counts), the **stamp**, `isStale`, the atomic write |
| stamp | line 1 of each output: `<!-- local-build: <sha256 of the sorted "name size mtime" lines of every input> -->` (stat only, never contents; the stats are taken BEFORE the inputs are read). A `touch` or a checkout that rewrites an unchanged input makes it stale: one rebuild answers it |
| `scripts/build_oi_index.dart`, `scripts/build_bug_index.dart` | `runOiIndex(root, {strict})` / `runBugIndex(root, {strict})` return an exit code instead of calling `exit`. **Strict** (the default; CI and pre-commit): any problem fails and writes nothing. **`--lenient`**: skip or FLAG the offender, say so, write the rest; a duplicate `## OI-N` fails in both modes, and so do a missing or unreadable board / docs directory (a board that is not valid UTF-8 is exit 1, not an exception). A `## OI-N` header the section regexp cannot read (a hyphen or en dash for the em dash, a U+2028 in the title, no title) fails strict and is listed under "Needs attention" in lenient: it would otherwise vanish from the index with exit 0 (the OI-68 scar). Exit **3** = validation passed, write failed (the old output stays) |
| `scripts/build_local_indexes.dart [--lenient]` | builds both, ALWAYS runs both (a builder that throws anyway counts as 1, is named on stderr, and does not stop the other), exits with the worst code (1 over 3 over 0), then a **self-check**: `isStale(root)` must be false. Root = the git toplevel when it holds this script, else the script's parent (a `git archive` tree). `ensureLocalIndexes` (builds a MISSING OI index; one test reads it) and `ensureBugIndexFresh` (builds a missing or STALE diagnose index, lenient) are the two consumer-side helpers |
| write | atomic: a temp file under `.dart_tool/local_indexes/`, then rename (one retry after 200 ms); a directory at the output path is replaced only when empty; stale `*.tmp` older than 1 h are swept |
| `validateDiagnoseDocs` (in `scripts/bug_index_lib.dart`) | strict rules: parseable frontmatter, a **bare** `date: YYYY-MM-DD` (the table sorts on the raw string and the merge-commit regression walk keeps only rows whose first cell has that shape, so a quoted or free-text date would silently drop that bug's test from the walk), a usable `symptom:`, `bug_id:` equal to the file name's 6-character suffix or the whole stem (one pair of quotes tolerated). This replaces Gate 25, deleted in A2 |
| `scripts/check_regression_catalog.dart` (the merge-commit walk) | **builds its own input**: `ensureBugIndexFresh` runs first, so a MISSING or STALE `docs/diagnoses/INDEX.md` is rebuilt (lenient) before the walk. Hooks are copies: a machine whose installed `pre-commit` predates A2 never builds the index, and the walk used to die on "not found" with a message about a failing TEST. The current hook also builds it first (its own exit-code policy and tracked-index guard); this is the net under every older copy |
| CI (`test.yml`) | a plain strict `dart run scripts/build_local_indexes.dart` step before the unit-test shards and before the Audit Gates loop (no `${{ }}`, no `if:`) |
| `scripts/check_local_indexes_untracked.dart` | fails when either path is TRACKED again (`git ls-files`); fails open when git cannot answer |
| SessionStart / bug-prompt nudge (`discipline_hook.dart`) | stat only, no spawn: `Local indexes stale/missing — run: dart run scripts/build_local_indexes.dart --lenient`. Fires only where `scripts/build_local_indexes.dart` exists. **No Claude Code hook builds anything (D7)**: builds are automatic in git hooks and CI only |
| hooks-not-reinstalled warning | SessionStart only, one `git rev-parse --git-path hooks` spawn: warns when the installed `pre-commit` or `pre-merge-commit` lacks the literal `build_local_indexes.dart` |

**Old hook, A2 tree (a mixed fleet; `test/scripts/fixtures/pre_a2_hooks/` holds the A0 hooks frozen).** The tree moves with `git merge --ff-only`, the hook copy only with `sh scripts/setup-hooks.sh`, so for a while a machine runs an OLD hook on a NEW tree. With the A0 hooks (what both machines had): a staged board or diagnose doc builds with the strict A2 builder and is NOT staged (A0's tracked-only guard); a merge commit works (the walk builds its own index, above); `pre-commit` BLOCKS on an index write failure (it knows only 0 and non-0, where A2 warns on 3); `pre-merge-commit` still validates the board and blocks a duplicate OI, and prints the `git add` NOTE for an index that is now ignored. With hooks that predate A0, a plain `git add` of an ignored index fails every commit that touches a board or a diagnose doc. The SessionStart warning names this once per session.
**Budget gate:** `check_context_artifact_budget.dart` still tracks `docs/audit/OPEN_INDEX.md`, now **as built locally**: absent = SKIPPED (fails open), present = measured against the recorded baseline; the stamp line adds about 87 B.
**Subagents:** an isolation worktree (`agent-*`) gets neither the nudge nor the files (ignored files are not copied, SessionStart does not fire for subagents), so the read recipe in CLAUDE.md §7 carries the no-Dart fallbacks (`grep -n '^## OI-' docs/audit/open_issues.md`, `grep -ril <term> docs/diagnoses/`).
**Roll-out (once per machine after A2 merges):** in the primary, `git checkout -- docs/diagnoses/INDEX.md docs/audit/OPEN_INDEX.md` if either is dirty; `git fetch origin main && git merge --ff-only origin/main`; `dart run scripts/build_local_indexes.dart --lenient`; then `sh scripts/setup-hooks.sh` (pre-commit and pre-merge-commit changed). **Merge note:** a branch cut before A2 that edited either index hits one modify/delete conflict on merging main: `git rm --cached` both paths, then run the builder. A pre-A2 worktree with a DIRTY tracked index refuses the sync merge ("local changes would be overwritten"): `git checkout -- docs/diagnoses/INDEX.md docs/audit/OPEN_INDEX.md` first.
Tests: `test/scripts/local_indexes_e2e_test.dart`, `test/scripts/bug_index_strict_test.dart`, `test/scripts/check_local_indexes_untracked_test.dart`, `test/scripts/ci_local_indexes_steps_test.dart`, `test/scripts/discipline_hook_local_indexes_e2e_test.dart`, `test/scripts/pre_merge_commit_e2e_test.dart`, `test/scripts/pre_commit_index_add_e2e_test.dart`, `test/scripts/context_artifact_tracked_list_test.dart`, `test/scripts/gitignore_classification_test.dart`, `test/scripts/script_closure_fixture_test.dart`, `test/scripts/gate_index_e2e_test.dart`.

### Discipline harness hooks (prompt-time §4 reminders + euphemism gate + MEMORY.md size nudge + worktree warni...

| Topic | Path / detail |
|---|---|
| Discipline harness hooks (prompt-time §4 reminders + euphemism gate + MEMORY.md size nudge + worktree warning + multi-machine main-sync warning) | `scripts/discipline_hook.dart` (UserPromptSubmit / PreToolUse:Skill / SessionStart → `.claude/settings.json`; the SessionStart matcher fires on ALL sources — startup/resume/compact: compact re-injects the hot-set, the shared-main worktree triggers the §4.13 warning, an over-cap MEMORY.md index nudges `/consolidate-memory` — user-level skill `~/.claude/skills/consolidate-memory/` — and `_mainSyncWarning()` compares local `main` to `origin/main`) + `scripts/check_no_deferral_euphemism.dart` (pre-commit gate, §4.2). ⚠ The MEMORY.md nudge's path derivation was FIXED 2026-09-23 (diagnose `c8d5b2`): it mangled `Directory.current.path` (the WORKTREE path in every §4.13 session) instead of the PRIMARY root, so the nudge silently never fired from any worktree — the exact bug class `batch_close_lib.dart`'s own `primaryRootFrom` doc comment already named, just never applied here. Now reuses that same function via the extracted, testable `resolveMemoryIndexPath`. Test: `test/scripts/discipline_hook_memory_path_test.dart` (5, mutation-proven). **Multi-machine main-sync warning ADDED 2026-09-24**, after a VPS clone's local `main` silently drifted 300 commits behind `origin/main` with no warning until someone happened to run `git status` — the incident that also surfaced several stale/duplicate files hand-copied between the laptop and VPS (that second half — untracked-file staleness — was explicitly left for a future step; see the design note below). `_mainSyncWarning()` prints `⚠️ MAIN BEHIND` / `MAIN AHEAD` / `MAIN DIVERGED` with the exact `git pull`/`git push`/reconcile command. **Deliberately DIFFERS from the OI board line's local-read-only precedent below**: it performs its own short, bounded (~4s) `git fetch origin main` before comparing, because staleness at the moment of session start matters more here than the fixed per-hook cost this line exists once per session (not per SessionStart source group) to answer — a slow/offline network degrades to the last-known local comparison with a staleness caveat (`(offline/fetch failed — last known sync was Xh ago)`) rather than blocking the session. Pure formatter `formatMainSyncWarning` + I/O wrapper `_mainSyncWarning`. Tests: `test/scripts/discipline_hook_main_sync_format_test.dart` (5, pure) + `test/scripts/discipline_hook_main_sync_e2e_test.dart` (8, real subprocess/git — in-sync, behind, ahead, diverged, offline-fallback, no-remote-silent, kill-switch, and the hang-is-actually-killed case from the B-pass fix below). Audit retrospectives: `memory/project_discipline_harness_hooks_2026_06_27.md`, `memory/project_memory_consolidation_2026_07_04.md`. |

### Memory write-guard (PreToolUse:Write\|Edit, WARN-ONLY, discipline v3 Phase 3, 2026-09-23 — adopted from ICA...

| Topic | Path / detail |
|---|---|
| **Memory write-guard** (PreToolUse:Write\|Edit, WARN-ONLY, discipline v3 Phase 3, 2026-09-23 — adopted from ICANBEFITTER's `claude-memory-write-guard.mjs`) — validates a memory-file write BEFORE it lands: topic-file frontmatter shape (`---`/`name:`/`description:`/`type:`) or, for MEMORY.md itself, the founder's own byte caps (600B/line pointer cap, 24,400B hard cap; the UTF-8 byte count, not `String.length`). `MEMORY_ARCHIVED.md` (append-only, no frontmatter, no byte-cap contract) gets its own no-op branch — fixed 2026-09-23 (round-1 review, P1) after it fell through to the frontmatter validator and warned on EVERY edit, the most routinely written memory file in the `/consolidate-memory` workflow. | `scripts/memory_write_guard_hook.dart` + pure `scripts/memory_write_guard_lib.dart`; wired at `PreToolUse` (matcher `Write\|Edit`) in `.claude/settings.json`. Deliberately WARN-ONLY, never blocking — a hygiene gate must not wedge a legitimate save (same fail-open philosophy as every other hook here). For `Edit`, simulates the real on-disk replacement (reads the current file, applies `old_string`→`new_string`) rather than validating the fragment alone. ⚠ **Cost, measured, not assumed**: the FIRST PreToolUse hook here matched on `Write\|Edit` rather than `Skill`/`Bash` — fires on every file edit, not a rare event. ~1.5-1.7s/call via the wrapper `.claude/settings.json` actually invokes; ~540-800ms via the SDK exe `_dart_bin.sh` resolves (not currently wired — same "separate, unmade decision" as its three siblings, but with a stronger frequency argument for making it; open follow-up). Tests: `test/scripts/memory_write_guard_lib_test.dart` (**31**) + `memory_write_guard_hook_e2e_test.dart` (**7**, real processes), mutation-proven on three legs (type-field check 2 red, line-byte-cap check 3 red, MEMORY_ARCHIVED.md no-op branch 1 red). |

### AST-style debt gates (report mode, never block) — Fitness App's equivalent of ICANBEFITTER's Rule 2 / Rule ...

| Topic | Path / detail |
|---|---|
| **AST-style debt gates (report mode, never block)** — Fitness App's equivalent of ICANBEFITTER's Rule 2 / Rule 3 (discipline v3 Phase 3, 2026-09-23): `check_hive_first_pattern.dart` flags a direct Supabase `.from(`/`.client.from(` call outside `lib/core/services/`, `lib/shared/repositories/`, `lib/features/*/repositories/` (CLAUDE.md §4.4 rule 4); `check_edge_function_scope.dart` flags any AI-provider endpoint domain or Edge-Function-only secret name anywhere in `lib/`, with NO allowed location (rule 9). Both are source-grep heuristics, not real AST — deliberately never fail a commit, for the same reason ICANBEFITTER's own Rule 2/3 don't ("if the guard is a source grep, assume it is defeatable" — code-review skill lens 6). | `scripts/check_hive_first_pattern.dart` + `scripts/check_edge_function_scope.dart`, auto-wired into the `scripts/check_*.dart` gate loop. Both verified against the REAL `lib/` tree before being written (zero violations, zero false positives measured, not assumed — see each file's header). ⚠ No baseline-raising mechanism exists yet for either (ICANBEFITTER's `check-baseline-notes.mjs` equivalent is Phase 2 scope, still separately incomplete) — these gates only print a count, nothing yet alarms if it grows. ⚠ `check_hive_first_pattern.dart`'s alias set was WIDENED 2026-09-23 (round-1 review, P2-5): a live grep found a real third alias (`supa.from(`, `rank_service.dart`) the original 2-alias pattern missed entirely — a coverage gap in the detector, not a live violation, since the call site was already inside an allowed dir. Tests: `test/scripts/check_hive_first_pattern_lib_test.dart` (**21**, mutation-proven on 3 legs) + `check_edge_function_scope_lib_test.dart` (**15**, mutation-proven on 1 leg). |

### End-of-batch enforcement — the `Stop` hook (§5). Before 2026-08-25 the three wired hook events all fired BE...

| Topic | Path / detail |
|---|---|
| **End-of-batch enforcement — the `Stop` hook** (§5). Before 2026-08-25 the three wired hook events all fired BEFORE work, so nothing watched the END of a batch, which is exactly where §5's rows live and exactly where four of them went unwalked in one batch. | `scripts/batch_close_hook.dart` + pure `scripts/batch_close_lib.dart`; wired at `Stop` in `.claude/settings.json`. Fires ONCE per HEAD (state file `.claude/.batch_close_state`, gitignored), only when HEAD has commits that are on neither `main` nor `origin/main` (since `c4e19b`, 2026-12-24: local `main` lags after a merge on GitHub, and a branch was told that main's commits were its own), and only for the session that made them: `safe_commit.sh` appends `<sha> <session id>` to `.claude/.batch_close_sessions` (gitignored, regenerable), and the hook is silent, without writing its state, when EVERY commit in the range (merges aside) is recorded as another session's. A cleared conversation has a new id: it is asked again after its own next commit, and never if no further commit follows. A batch that is committed AND merged within one turn is not asked either: nothing is left that is not on `main`. Three states per row — `[x]` satisfied, `[ ]` not, **`[?]` COULD NOT DETERMINE, which is not the same as fine**. Safety, in order: `stop_hook_active` short-circuit (blocking on Stop re-triggers Stop — an infinite loop), once-per-HEAD, kill switch `.claude/.batch_close.disabled`, and every error path exits 0. ⚠ Derives the harness memory dir from **`--git-common-dir`, never `--show-toplevel`** — every session works in a linked worktree per §4.13, so the worktree path never matches the harness's mangled directory name. Found by live-testing, not by a unit test. ⚠ Cost, stated because this file is intensely sensitive to exactly this lever elsewhere: `Stop` fires at turn-END, so Dart-wrapper startup (~2.2 s here) is now paid TWICE per turn rather than once. The 3 s stdin timeout is NOT added per turn — only when stdin stays open, which the harness's normal write-then-close does not do. Like its three siblings this hook does not route through `scripts/_dart_bin.sh`; wiring the hooks in `.claude/settings.json` to that resolver is a separate, unmade decision. Tests: `test/scripts/batch_close_lib_test.dart` + `batch_close_hook_e2e_test.dart` (real repos), mutation-proven on the range, the ownership log and six older legs — the three safety guards plus `primaryRootFrom`, the `-+` collapse, and the `readLineSync` hang. |

### Skill self-evolution gate (§5.1) — a code-review pass that produces a review file must also record what it ...

| Topic | Path / detail |
|---|---|
| **Skill self-evolution gate** (§5.1) — a code-review pass that produces a review file must also record what it learned, or the skill stops evolving | `scripts/check_skill_tuning_history.dart` + pure `scripts/skill_tuning_lib.dart`. Matches the dated-bullet SHAPE, never `contains(date)` — a date also appears inside older entries' prose, so a substring test would let an OLD entry satisfy a NEW review and the gate would go permanently inert. Reads the STAGED blob (OI-72's lesson). **Since 2026-10-24 (merge-conflict-treadmill A1)** the entry lives INSIDE the review file as a `## Tuning entry` section (heading at column 0 outside fences/comments, dated bullet first, date = `reviewed_at`, tier word = frontmatter `blast_radius` when both are a known tier; judged by a single-pass fence/comment scanner), and `tuning-history.md` is FROZEN: a non-merge commit whose staged archive holds more dated headers than its HEAD blob fails (exempt: a merge in progress, via `git rev-parse --git-path MERGE_HEAD`; local-only and transitional). Added reviews are read with `--no-renames` outside a merge so a rename cannot hide an add. Fails OPEN only on an unparseable `reviewed_at:`; an absent or unreadable archive means "no legacy entries". The pre-commit loop prints a FAILING gate's output (OI-482), so the block message is shown; re-run `dart run scripts/check_skill_tuning_history.dart` on the staged state to read it again. A review is identified by WHERE IT LIVES — any `docs/reviews/**.md` except `INDEX.md`/`README.md` — not by suffix: the first version matched only `-review.md` while **81 of 164** files use `-bpass.md`, so it was blind to the majority convention. ⚠ Its "code-review only" scope is currently protected BY ACCIDENT, not by a provenance check: the one hermes output living in `docs/reviews/` happens to use `staged_against:` rather than `reviewed_at:`, so it fails open. If `/hermes-pass` ever adopts `reviewed_at:`, this gate silently widens to cover it — and its `hermes-pass/SKILL.md` contract says it writes to `docs/audit/` anyway, which that file already contradicts. Tests: `test/scripts/skill_tuning_lib_test.dart` + `skill_tuning_history_e2e_test.dart` (counts are not kept here: they went stale), mutation-proven on three legs for the original gate (matcher→`contains` 4 red, fail-open→satisfied 3, filter→`-review.md` 2) and on the A1 scanner/freeze by the mutant list in `docs/reviews/` for that landing. |

### Worktree-per-session enforcement (one worktree per session; shared main folder = integration-only; prevents...

| Topic | Path / detail |
|---|---|
| Worktree-per-session enforcement (one worktree per session; shared main folder = integration-only; prevents cross-session git-index file-mixing) | **§4.13.** Pre-commit gate `scripts/check_commit_from_worktree.dart` (+ pure `scripts/worktree_guard_lib.dart`, test `test/contracts/check_commit_from_worktree_test.dart`) blocks non-merge commits in the primary worktree; helper `scripts/new-worktree.sh <slug>`; `scripts/discipline_hook.dart` SessionStart warning. Diagnose `f0c2d5`; `memory/feedback_worktree_per_session.md`. |

### Worktree lifecycle — retirement (the half §4.13 originally lacked; the count reached 106 dirs / 17 GB befor...

| Topic | Path / detail |
|---|---|
| Worktree **lifecycle** — retirement (the half §4.13 originally lacked; the count reached 106 dirs / 17 GB before this existed, reclaimed to 1.4 GB) | **§4.13 point 6.** `dart run scripts/retire_worktree.dart` (dry-run DEFAULT, `--execute` opt-in) + pure `scripts/retire_worktree_lib.dart`. Four-leg predicate: merged AND no tracked changes AND no non-regenerable ignored files AND nothing unpushed — "merged" alone would have destroyed 21 uncommitted files across 5 worktrees on 2026-08-09. Orphans (on disk, not in `git worktree list`) are a stricter separate category: only genuinely empty dirs (0 entries, counting directories) auto-remove. Operator-invoked, NOT a blocking gate. **OI-138 (2026-09-29):** after removal it also deletes the worktree's local branch with `git branch -d` (protected names/prefixes, ancestry re-check, `KEPT-BRANCH` on refusal) — §4.13 point 6. Tests `test/scripts/retire_worktree_lib_test.dart` + `retire_worktree_e2e_test.dart` (mutation-proven). |

### Gate registry — which script owns gate number N, and can that gate's test actually FAIL? (Before this, neit...

| Topic | Path / detail |
|---|---|
| **Gate registry** — which script owns gate number N, and can that gate's test actually FAIL? (Before this, neither question was mechanically answerable: "Gate 44" named TWO unrelated scripts, five surveys in one session returned five different collision counts, and only 6 test files in the whole repo asserted a red path.) | `docs/audit/GATE_INDEX.md` — **generated**, do not hand-edit; regenerated by `scripts/pre-commit.sh` when a baked input changes. Generator `scripts/build_gate_index.dart` + pure `scripts/gate_index_lib.dart`; freshness gate `scripts/check_gate_index_fresh.dart`. **The registry keys on the FILENAME**; a number is an optional alias (49 of 87 have one). Canonical declaration is `// Gate: N` alone on its line in the first 10 lines — the ONLY form the generator reads. Four claim sources: script headers, `_extraGateScripts` (for numbered non-`check_*` gates like `validate_audit_closure.dart` = Gate 40), `build-apk.md` sections, and the closure ledgers (BOTH `*_closures.yaml` and `*.closure.yaml`, BOTH mint orders) — a ledger mint is EVIDENCE, superseded once the script declares its own number, because ledgers are historical records that are never rewritten. Rule 24 ledger: `docs/audit/gate_test_ledger.yaml` + `scripts/check_gate_test_ledger.dart`. Tests: `test/scripts/gate_index_{lib,e2e,fresh_e2e}_test.dart`, `gate_test_ledger_lib_test.dart`. |

### OI number uniqueness across branches — numbers are ALLOCATED by `scripts/mint_oi.sh` (2026-09-12), never ey...

| Topic | Path / detail |
|---|---|
| **OI number uniqueness across branches** — numbers are ALLOCATED by `scripts/mint_oi.sh` (2026-09-12), never eyeballed. Before it: no allocator, the ceiling split across two files, six manual renumbers by 2026-09-12 (the last, 177/178→186/187, landed while the allocator was being specified). The detector alone was structurally late — two of its three placements run after the number is committed, and the early one was vacuous in the zero-commit worktree state (OI-176). | `scripts/mint_oi.sh` reserves `refs/heads/oi/N` as a server-side compare-and-swap: `gh api` on the laptop (NOT a `git push`, so pre-push never runs), `git push --force-with-lease=<ref>:` in the cloud (no `gh`, no hooks, and its credential writes `refs/heads/**` only — `refs/oi/*` is a 403). **That push is a documented exemption from §4.3's `safe_push.sh` rule:** it creates a ref that must not exist, so the exit code IS the landing verification, there is no range to gate, and `git_safety_hook.dart` cannot see it (it runs inside a script). Sync is `git fetch` into the SHARED `.git/`, so every laptop worktree sees a reservation instantly. Offline ⇒ the mint REFUSES (exit 2, nothing written) — the one deliberately fail-closed step; gates stay fail-open. Gate `scripts/check_oi_numbering_unique.dart`: Check B′ compares the UNCOMMITTED board against origin/main whatever shape HEAD has (closes OI-176, diagnose `f3a9c1`); Check C fails a commit whose new number has no `oi/N` — meaningful at pre-commit, pre-merge-commit (the backstop for hookless cloud branches) and CI-on-a-PR; VACUOUS by design at CI-on-main (published numbers are exempt because prune may already have removed their reservation); offline ⇒ SKIPPED naming which check. SessionStart prints `next free number is at least N` from LOCAL refs (no fetch — ~3 s over SSH, on every source incl. compact). Orphan reservations: adopt by hand or `--release N` — which refuses any number filed on ANY local branch and prints the ledger line (branch + time) before deleting, because from worktree B a sibling A's in-flight number looks unfiled. The cloud never prunes (no `gh`); the next laptop mint prunes for it. `vercel.json` skips `oi/*` builds (`ignoreCommand`). GitHub Issues as the allocator was REJECTED: issues+PRs share one sequence, max #23 < OI-185. Residue: a hookless environment pushing straight to `main` is checked for collisions but not reservations. Tests: `test/scripts/mint_oi_e2e_test.dart`, `oi_numbering_gate_e2e_test.dart`, `discipline_hook_oi_line_e2e_test.dart` — counts deliberately omitted; run them. Spec: `docs/superpowers/specs/2026-09-12-oi-allocator-design.md`. **Sibling (2026-09-29, OI-263):** `scripts/mint_migration.sh` allocates MIGRATION numbers the same way (`refs/heads/mig/N`, a parity-tested copy of this CAS core; its ref-create push is the same documented exemption) — see `supabase/migrations/CLAUDE.md`. |

### Dart binary resolution in the hooks — `flutter/bin/dart` is a wrapper that takes the SDK update lock + runs...

| Topic | Path / detail |
|---|---|
| **Claude Code hook commands run from the checkout root, not the shell's cwd** (OI-384, diagnose `8f3e35`, 2026-10-21) — the harness runs each `.claude/settings.json` hook via `sh -c` in the session's CURRENT directory, which follows the Bash tool's persistent `cd`; exit 2 blocks, any other non-zero is non-blocking. The old relative `dart run scripts/<x>.dart` exited 255 from any subdirectory, so EVERY hook (the git-safety guard included) silently did not run there, and dartdev left `<cwd>/.dart_tool/` behind (which blocked worktree retirement). | All nine commands are `r=$(git rev-parse --show-toplevel 2>/dev/null); [ -n "$r" ] && [ -f "$r/scripts/<x>.dart" ] \|\| r="${CLAUDE_PROJECT_DIR:-.}"; cd "$r" \|\| exit 1; DART_BIN=dart; p=$( (. scripts/_dart_bin.sh; use_dart_race_retry && echo ok) 2>/dev/null); if [ "$p" = ok ]; then . scripts/_dart_bin.sh; use_dart_race_retry; fi; "$DART_BIN" run [--verbosity=error ]scripts/<x>.dart` (`check_alerts` has no flag; the part from `DART_BIN=dart` on is OI-483, below). Checkout root wins (a linked worktree runs its OWN copy); a nested repo without the script, no git, or outside any repo falls back to `CLAUDE_PROJECT_DIR`, then `.`. ⚠ `cd … \|\| exit 1`, never `cd … &&`: `/bin/sh` is dash, whose failed `cd` exits 2 = BLOCK of every call. `dart` stays LAST so its exit 2 is the hook's; nothing before it reads stdin. **Shell dependency:** needs a POSIX shell (dash/macOS sh/Git Bash). On Windows WITHOUT Git Bash the harness falls back to PowerShell, which does not parse this form: non-blocking error, hooks skipped (the git hooks already require Git Bash, so the dependency is not new; OI-348 has the founder check). **Exposure:** after the session `cd`s into ANY checkout holding `scripts/<x>.dart`, hooks run THAT checkout's copy (already true at its root; now from its subdirectories too). Cost: 2.3 ms per call (20 runs) vs ~0.5-2 s dart start; the OI-483 probe and second source add about 0.4 ms under dash and 0.7 ms under bash (100 runs). The git-safety hook's own plan-review precheck resolves its root through the pure `precheckRoot` (`git_safety_lib.dart`), not the payload cwd. Tests: `test/scripts/claude_hooks_cwd_independent_test.dart` (C1 wiring, C2 shape, C3-C9 behaviour under dash and bash, C11 the real guard blocks a raw commit from `supabase/functions`, META mutants) + the `precheckRoot` groups in `test/contracts/git_safety_lib_test.dart` / `git_safety_hook_integration_test.dart`; every mutant fails its named check (the META group of that file). **Any new hook command must use this template** (C2 fails otherwise). |
| **Dart binary resolution in the hooks** — `flutter/bin/dart` is a wrapper that takes the SDK update lock + runs git on the Flutter checkout EVERY call, and the lock serializes the parallel gate loop | `scripts/_dart_bin.sh` (sourced by all five hooks; `DART_BIN_OVERRIDE` escapes it). Real-hook A/B: **182149 ms → 98447 ms**. Refuted hypotheses recorded in its header so nobody re-runs them: Defender, and the `GIT_DIR` leak. Mirror test `test/scripts/dart_bin_resolver_test.dart` fails if a hook reverts to bare `dart run` or drops the source line. |

### The `dart run` native-assets race at the git hooks, and what the pre-commit gate loop prints — `_dart_run_retrying` (OI-482, OI-117, diagnose c4e2a8, 2026-11-06)

| Topic | Path / detail |
|---|---|
| **Retry at the 22 `"$DART_BIN" run` sites of the five hooks** | `scripts/_dart_bin.sh`: `use_dart_race_retry` sets `DART_BIN=_dart_run_retrying` (a FUNCTION NAME; the real binary moves to `DART_BIN_REAL`), and each hook calls it through ONE guarded line after its `DART_BIN=` assignment (`type use_dart_race_retry >/dev/null 2>&1 && use_dart_race_retry \|\| true`; a NEW hook copy on an OLD helper is a no-op through that outer `type` guard, and the setter itself returns unchanged when `_dart_run_retrying` is missing (a helper with the setter but without the function), an OLD hook copy on a NEW tree never calls it). The call sites do not change, which is what keeps Gate 33 (`invokesGate`), `blast_radius_stdin_usage_lib.dart`, `dart_bin_resolver_test.dart` and `contract_sweep_wired_test.dart` (they read the `"$DART_BIN" run` form) green. The function retries ONLY a `run` whose child exits 254 AND whose stderr holds `File not formatted as yaml` (the signature of the race; measured in diagnose b7e2d9), at most twice, with `sleep 1` between, one `[dart-run-retry]` note per retry on stderr; anything else is re-emitted unchanged with the child's exact status. stdout and stdin pass straight through (`{ ... 2>&1 1>&3 3>&- ; } 3>&1`); only stderr is captured. **Kill switch:** `AVYA_DART_RUN_RETRY=0` (exactly `0`). |
| **Stated limits** | stderr is delivered when the child's stderr closes (not live, not a tty, lost if the hook is interrupted; a grandchild holding it delays the return by its lifetime; NUL bytes in it are dropped; a caller that merges the streams with `2>&1`, the gate loop included, gets all of stdout first and all of stderr last); with stdin CLOSED a stdin-reading child hangs under bash (git never closes a hook's stdin); with stdout CLOSED the child runs once, plainly, without a retry; the retry is SILENT at the four sites that discard stderr (`prepare-commit-msg.sh` tier extraction, `pre-commit.sh` tier extraction, `pre-push.sh` tier extraction, `commit-msg.sh` quiet diagnose pre-check), pinned as a closed inventory; Windows and macOS are not measured (the function adds one fork per call; the kill switch gives the A/B). NOT covered (OI-483): the `.claude/settings.json` harness hooks, the dart launchers (`land_pr.sh`, `sync_with_main.sh`, `safe_pr_merge.sh`, `safe_merge.sh`) and Dart scripts that spawn dart in the plain form. |
| **The pre-commit gate loop keeps what each gate said** (OI-117 core) | `scripts/pre-commit.sh`: each backgrounded gate writes its output to `$GATE_OUTDIR/<gate>` (a SECOND `mktemp -d`, never the marker dir) and, when it fails, its exit status to `<gate>.rc`; `_gate_diag \|\| true` (fail-safe: nothing in it can change `GATE_FAIL` or the verdict, even under `set -e`) runs BEFORE the `GATE FAIL` lines and prints: one `NOTE:` line per `[dart-run-retry]` note of any gate (a passing gate too; found by ONE `grep -l -a` over all kept outputs, so a passing gate costs no fork, which matters in Git Bash), and for each FAILING gate (the first 8 in name order; later ones get a one-line `output not printed` and still their status and sentence) its output (all of it up to 60 lines, else the first 20, an omitted-lines count and the last 30; every line cut at 2000 characters; lines counted with `grep -a -c ''` so an unterminated last line and a NUL byte count once), `--- <gate> exited N ---`, and a sentence for N in **129..192** (death by signal N-128, e.g. 137 = SIGKILL: the gate could NOT BE RUN, it found no violation) or for **254** (the Dart front end could not load the gate, or the race outlived the retries). 254 and 255 are Dart's own statuses, not signals (measured: a real SIGKILLed `dart run` returns 137). A killed gate STILL BLOCKS: OI-117's text asked that only the second sentence block, which is NOT adopted (a gate that could not run is not a pass). Both temp dirs are removed on the pass and the fail path (NOT on an interrupt: Ctrl-C leaves both, and the second holds the finished gates' outputs; the old loop also left its marker dir). |
| **Proof** | `test/scripts/dart_run_retry_test.dart` (the function against a stub dart, the REAL SDK: control, the empty-yaml canary, a real 254 retried to a real success with a real stdin payload, the kill-switch twin) and `test/scripts/hooks_dart_run_retry_e2e_test.dart` (the five real hooks against a stub that loses the race once per script, each with a switch-off twin; the gate loop's diagnostics; the installed-copy matrix of old and new hook copies against old and new helpers, with frozen fixtures in `test/scripts/fixtures/pre_oi482_hooks/`). Mutation table in the diagnose doc. After a merge the INSTALLED hook copies (`.git/hooks/*`, read-only) are re-installed from the primary (`sh scripts/setup-hooks.sh`, on a tree equal to `origin/main`); until then an old copy runs the real dart exactly as before. |

### The same race at the harness hooks, the launchers and the Dart spawns (OI-483, diagnose e4c1b7, 2026-11-07)

| Topic | Path / detail |
|---|---|
| **The nine harness commands** | `.claude/settings.json`: after `cd "$r"`, `DART_BIN=dart; p=$( (. scripts/_dart_bin.sh; use_dart_race_retry && echo ok) 2>/dev/null); if [ "$p" = ok ]; then . scripts/_dart_bin.sh; use_dart_race_retry; fi; "$DART_BIN" run ...`. A lost race used to exit 254, which the harness reads as allow, so `git_safety_hook.dart` let a raw commit through. Exit 2 BLOCKS a tool call, so the helper cannot be allowed to decide the outcome in either direction: it is sourced in a PROBE subshell first. `sh -n` is not enough: a helper that parses and fails at run time (`exit 3`, a failing `.`, a `readonly DART_BIN`) escaped it. The probe says yes only when its whole stdout is `ok`, printed after the setter succeeded, so no exit status of the helper can read as success (`exit 0` and `exit 7` both fall through), and the `;` after the `.` plus the plain assignment keep the source out of an `&&` list and out of an `if` condition, the two places where `set -e` is ignored (B-pass: each of those used to end the hook shell before dart, which would have turned a blocking exit 2 into an allow). Anything else the probe sees falls through to today's bare `dart run`. Bare `dart` stays, and the plain form is not used: `dart run` resolves packages in a fresh worktree where the plain form fails with 255, fail-OPEN for the guard. |
| **The launchers** | `land_pr.sh`, `sync_with_main.sh` and `safe_pr_merge.sh` call `run_dart_cli` (`scripts/_dart_bin.sh`), one copy of the signal block the first two had already drifted on: dart stays a direct background job, TERM, INT and HUP are forwarded as TERM, the real status comes back, and a status of 254 is retried at most twice unless a signal was seen. It keys on the status alone, because stderr stays live: no `main` of these CLIs exits 254. `safe_pr_merge.sh` keeps its literal `exec` lines as the fallback for an unusable helper and as the kill-switch path. `safe_merge.sh` uses `use_dart_race_retry` at both dart calls, silently (they discard stderr). `_dart_run_retrying` also retries the plain form, `"$DART_BIN" <file>.dart`. |
| **The Dart spawns** | `scripts/dart_race_retry_lib.dart` (`retryDartRace`, `retryDartProcess`) wraps seven: `batch_close_hook.dart`, `land_pr.dart` (the replay gate), `sync_with_main.dart`, `check_adr_index_fresh.dart`, `check_gate_index_fresh.dart`, `check_incident_index_fresh.dart`, `check_two_user_cross_account.dart`. The three fresh gates are the likeliest victims of all: they run in the parallel pre-commit loop and turn any builder failure into exit 1, which the hook-level retry cannot see. `git_safety_hook.dart:217` is exempt on purpose: an advisory precheck, and importing the lib would add a file to the guard's compile closure, whose compile error is a silent 254. |
| **Dart walks UP** | A script reads the nearest `.dart_tool/native_assets.yaml` from its own directory upward, so a directory with no `.dart_tool` is NOT out of the race: the replay clone at `<common dir>/land_pr_replay-*` reads the PRIMARY's yaml. Measured; `land_pr_replay_test.dart` pins it. |
| **Sweep pin** | `test/scripts/dart_race_retry_lib_test.dart` scans `scripts/*.dart` multi-line for every LITERAL dart spawn. A spawn through an executable held in a variable is out of its reach. |
| **Stated limits** | Three straight lost races at `git_safety_hook` still exit 254, non-blocking: not turned into exit 2, because a compile error there is also 254 and would block every Bash call. A checkout rewriting the helper between the probe and the second `.` can still end the hook (a window of one fork). The probe's assignment is outside the `if`, so a broken helper in a hook shell that runs with errexit ends the hook, under dash with exit 2 = BLOCK for a missing helper; the harness shell does not set it, and a sound helper is fine there (pinned). A helper that prints a bare `ok` while sourced passes the probe; dart still runs, with that line on stdout. A helper checked out with CRLF line endings fails the probe, so the retry is off with no message (`.gitattributes` keeps it LF). The hooks remain WRITERS of the yaml. With the retry active, under bash, a harness kill of the hook shell no longer hits dart directly, because the last command is no longer exec'd (the kill switch keeps that tree; dash never exec'd it). A SIGKILL of `safe_pr_merge.sh` alone leaves the background dart running (nothing sends one; `land_pr.dart` passes that wrapper no timeout, pinned). Windows Git Bash is not measured. |
| **Proof** | `test/scripts/claude_hooks_cwd_independent_test.dart` executes every command string under dash and bash, with a helper and without, including the hostile-helper table and a real SDK lost race; `launchers_dart_race_retry_e2e_test.dart`, `fresh_gates_race_retry_e2e_test.dart`, `dart_race_retry_lib_test.dart`, rows in `safe_merge_test.dart`, `land_pr_replay_test.dart`, `sync_with_main_e2e_test.dart`, `batch_close_hook_e2e_test.dart`. |

### Sourced-only shell helpers refuse to be EXECUTED — running one is a silent no-op that exits 0, so a caller ...

| Topic | Path / detail |
|---|---|
| **Sourced-only shell helpers refuse to be EXECUTED** — running one is a silent no-op that exits 0, so a caller reads success for work that never happened | **`scripts/_dart_bin.sh` and `scripts/_git_lock.sh`** each open with a `case "$0"` guard that exits **64 (EX_USAGE)** with the correct invocation. Both files define functions and nothing else, so `sh scripts/_dart_bin.sh run <script>` did nothing and exited 0 — on 2026-08-30 that shape was used repeatedly and gates/diagnose-doc validations were reported as passing on the strength of it. `$0` is the file's own path ONLY when executed; when sourced it belongs to the caller, so the guard cannot fire on the five hooks or the three `safe_*` wrappers, and `sh -n` (the parse-check every hook runs before sourcing) never executes it. Tests: `test/scripts/dart_bin_resolver_test.dart` `execution guard` group (**5**, verified by running the group — not counted by eye) — mutation-proven: deleting the guard block reddens **both** execute-must-fail tests (the full-path form and the bare-filename form, which exercise the pattern's two separate arms) while the three does-not-fire tests stay green. ⚠ This row said "(4) … reddens exactly the execute-must-fail test" for part of its own batch and was wrong on both counts within hours — a 5th test was added during review remediation and the prose was not re-derived. Exactly the stale-PROSE-count class §0 warns about; **re-run the group rather than trusting this number.** **Any future sourced-only helper owes itself the same guard.** |

### Pre-merge `bpass_review` verdict precheck — a `verdict: pending` review is unfixable after the merge, becau...

| Topic | Path / detail |
|---|---|
| **Reviews cover the exact code of a catastrophic change** (2026-12-27, `docs/plans/strict-tier-ci-first.md`) — BLOCKING before every merge | Rule: `scripts/review_binding_lib.dart` (CLI `scripts/review_binding.dart`, last line `binding: not-strict \| ok \| refused \| unreadable`; only the first two allow). Callers: `safe_pr_merge.dart` (a direct call too; prints `review binding: ...`), `land_pr.dart` (right after the sync, before the push and the CI wait), `check_plan_review_record_exists.dart` (on `main` and in the replay), `safe_merge.sh`, and `safe_push.sh`, which judges a push to `main`/`develop` with that gate's `--strict-only`; after the branch it passes on only a fixed list of options, because any bare word is one more refspec. A strict PR on the live-backend paths also needs `Live integration tests` green, not skipped. A PR that edits one of `judgeScripts` (`safe_pr_merge_lib.dart`) needs `--allow-workflow-change`. `git_safety_hook.dart` denies a raw `gh pr merge`. Not covered: GitHub's own merge button, `gh api` and a `gh pr merge` hidden in `bash -c`, a subshell or a loop (the gate on `main` goes red afterwards). Run a merge from the branch's own, synced worktree: an older tree has older scripts. **Because of this row a feature branch may commit catastrophic code before its review** (`docs/plans/strict-tier-part2.md`): `check_code_review_pass_exists.dart` lets it through when `git config branch.<name>.reviewFirst` is exactly `false`; not chosen, `true` (the change fixes an open security weakness), `main`, `develop` and a detached HEAD are blocked as before. The value dies with the branch. `safe_commit.sh` prints a reminder after such a commit; the nudge "before pushing" at the end of `pre-commit.sh` is older than this order and means "before the merge". Tests of that half: `test/contracts/strict_commit_before_review_test.dart`, `test/scripts/live_run_decision_test.dart`. Tests: `test/scripts/review_binding_test.dart`, `safe_pr_merge_e2e_test.dart`, `land_pr_replay_test.dart`, `safe_push_test.dart`, `safe_merge_test.dart`, `plan_review_record_gate_e2e_test.dart`. |
| **Pre-merge `bpass_review` verdict precheck** — a `verdict: pending` review is unfixable after the merge, because CI reads that file AT the merge commit | `scripts/safe_merge.sh` warns (never blocks) when the merging branch's plan-review record claims `bpass: accepted` while its `bpass_review:` file lacks a line-anchored `verdict: accepted`. **ADVISORY by construction**, matching `git_safety_hook.dart`'s own round-2 reasoning for the push-side twin: this must never wedge the only path that lands work on main, and every failure mode (missing record, unreadable field, absent file) falls through silently. The push-shaped precheck in that hook fires only AFTER the merge — by then the repair is a full `git reset --hard` unwind, which is what it cost on 2026-08-30. ⚠ **Two things its first version got wrong, both caught by the B-pass, both worth knowing before touching it:** it read the WORKING TREE, but this script runs on `main` before the merge and the record is authored on the FEATURE BRANCH — so it matched nothing on every real invocation (a no-op shipped as a guard against no-ops). It now reads `git show "$BRANCH:<path>"`, the same read-from-a-rev pattern the gate uses (`readAt` in `_validateRecord`, `gitBlobAt` in `scripts/version_bump_git_lib.dart`). And it interpolated the raw branch name, while the real filename comes from `plan_review_record_lib.dart`'s `recordSlug()` (strip `origin/`, map `/`→`-`) — so it was inert for every `claude/*` branch. Tests: `test/scripts/safe_merge_test.dart` (**20**, re-run 2026-10-11 after OI-275 B2 added 5, the fifth in its B-pass: a gitlink hidden by a `.gitmodules` `ignore = all` already on main must still warn, because the advisory's diff passes `--ignore-submodules=none` like the gate's path reader; it held 15 on 2026-09-19, when the row said 3 while the file held 12) — mutation-proven, and the fixture commits the record ON THE BRANCH deliberately: the first fixture wrote it onto `main`, which made all three tests pass against the broken working-tree read. A fixture that manufactures a state the workflow never produces asserts nothing about the workflow. **Second precheck, same script, same advisory contract (OI-181, 2026-09-19, diagnose `b7e2d4`, `safe_merge.sh:235-`):** the ABSENT-record case. The verdict precheck above fires only when a record EXISTS with a wrong pointer; a branch with NO record at all was silent, and the keystone gate (`check_plan_review_record_exists.dart`, the merge loop's `tier < account` skip and `_validateRecord`) then failed the merge commit in CI three times (2026-08-30, `dcb94a93` 2026-09-10, `0768a0ce` 2026-09-19). It now classifies the three-dot `refs/heads/main...refs/heads/$BRANCH` range with the real classifier (bare `-` stdin form; `refs/heads/` because a same-named TAG resolves first) and WARNS when the tier is ≥ account and `git show $BRANCH:docs/plan-reviews/<slug>.md` is empty; a non-empty path list that classifies to NOTHING prints one `NOTE:` (bad news vs no news); every other failure path is silent and the merge proceeds. The gate's version-bump exemption was deliberately NOT mirrored at first (`0768a0ce` was a version bump and the gate failed it, OI-222). **Since OI-275 batch B2 (2026-10-11) it IS:** the gate exempts a MERGE whose net change is a bare version bump, by content, and this precheck asks the same question through `scripts/version_bump_range.dart` (the gate's own `rangeIsVersionBump`, applied to `merge-base..tip`), printing a NOTE instead of the warning. Every failure to run that CLI (not installed, no merge base, an erroring dart, a non-bump) falls through to the original warning, so the advisory goes quiet only on a CLI exit 0. Mutation-proven: NOTE always on 3 red · never on 2 · CLI verdict ignored 1 · two-dot instead of the merge base 1 · advisory diff loses `--ignore-submodules=none` 1. Mutation-proven: block deleted 1 red · case arm widened 2 · three-dot → two-dot 1. |

### Pre-push contract sweep — the targeted SoT contract tests a push range can have broken, run for EVERY tier ...

| Topic | Path / detail |
|---|---|
| **Pre-push contract sweep** — the targeted SoT contract tests a push range can have broken, run for EVERY tier above the full-suite block, so a contract regression surfaces in seconds instead of after a full run (or, on a feature-tier push, never locally) | `scripts/contract_sweep.dart` (runner) + pure `scripts/contract_sweep_lib.dart` (OI-220, 2026-09-19; the pre-push bullet under "Git hooks (FIVE)" in this file has the arms, fallback and guards). **Not a `check_*` gate and carries NO rule-24 ledger entry, by design:** `pre-commit.sh:325` and `test.yml:234` (`for GATE in scripts/check_*.dart` — grep for the loop, the line shifts) enumerate every `check_*.dart` (a `check_contract_sweep.dart` would spawn `flutter test` at every commit and in CI's gate loop), and `gate_test_ledger_lib.dart:274` ("has a ledger entry but no scripts/<gate> on disk") rejects a ledger key with no `check_*` script on disk. Its wiring is pinned by `test/contracts/contract_sweep_wired_test.dart` (live line below the unconditional analyze, above `run_full_suite()`, via `"$DART_BIN"`) plus a behavioural assertion in `test/scripts/pre_push_analyze_always_e2e_test.dart` that the REAL hook reaches the sweep line; its proof is rule 21: 6 mutations, 9 reds (null-grep → `continue` 1; registry match → `false` 2; golden skip dropped 2; `warnOnly ? 0 : code` → `0` 1; `noMatchIsEmpty` → false 2; NESTED guard deleted 1) + un-wiring the pre-push line 2 — counts re-derived by the coordinator on the integrated branch for the first leg. Tests: `test/scripts/contract_sweep_lib_test.dart`, `contract_sweep_e2e_test.dart` (bare `origin.git` + `.bat` stub flutter on Windows), `contract_sweep_wired_test.dart`. **The open-pull-request skip (2026-12-24):** the decision is `decidePushSweep` (lib), the `gh` call (asked about the repository `origin` pushes to, `--repo`) and its shared limit are in the e2e, which branches the hook hands over is `pre_push_branch_push_skip_e2e_test.dart`; 20 mutations, 19 red by behaviour and 1 (gh in a shell, equal on Linux) by a source pin. ⚠ Its `unmapped` line is the baseline's recall signal, print-only: a changed non-doc file that no test names — including PROSE `.md` under `docs/audit/` and `docs/architecture/`, which are keys because the boards and `sync.md` have test readers (10 / 29). The flip criterion lives on OI-220. |

### Worktree config integrity — `core.worktree` must never be set (it silently redirects EVERY worktree at one ...

| Topic | Path / detail |
|---|---|
| Worktree **config integrity** — `core.worktree` must never be set (it silently redirects EVERY worktree at one branch's files, defeating §4.13 from underneath while its gate passes cleanly) | **§4.13 point 7.** Pre-commit gate `scripts/check_worktree_config_integrity.dart` + pure `scripts/worktree_config_integrity_lib.dart`; tests `test/scripts/worktree_config_integrity_lib_test.dart` + `worktree_config_integrity_e2e_test.dart`. Checks ALL git scopes (a global `~/.gitconfig` entry corrupts identically); **fails OPEN** when git cannot answer, so an environment quirk cannot wedge every commit. Diagnose `a4f7c2`. |


### Review-acceptance gate and branch sync — a conflicted `git merge origin/main` is graded by what the merge ADDS beyond main (landing C1, OI-413, 2026-10-25)

| Topic | Path / detail |
|---|---|
| **Branch-sync scope** of the catastrophic review gate | Gate `scripts/check_code_review_pass_exists.dart` + pure `scripts/merge_scope_lib.dart` (platform tier); plan `docs/plans/sync-merge-scope.md`; diagnose `d1264d`; tests `test/scripts/merge_scope_lib_test.dart`, `merge_scope_git_test.dart`, `merge_scope_git_fuzz_test.dart` and `test/contracts/merge_scope_gate_e2e_test.dart`. **Rule:** while a merge is pending whose single `MERGE_HEAD` is an ancestor of `refs/remotes/origin/main` (the TIP), a staged path is GRADED only if its index entry (mode + object id, or absent) differs from HEAD's AND from the TIP's, read with plumbing (`git diff-index --cached --name-only -z --ignore-submodules=none <HEAD or TIP-hex> --`); the HEAD read must equal the gate's own staged list as a set. Everything else is already in the branch or already on main. **Fail closed:** any failed precondition (no origin/main ref, `MERGE_HEAD` not an ancestor, an octopus or unreadable `MERGE_HEAD`, disagreeing reads, a git failure) grades the FULL staged list as before and says why in a NOTE; the lib never throws. The hash and the `docs/reviews/<hash>-review.md` name still come from the FULL staged diff. **Not a stand-down:** the earlier broader stand-down (`MERGE_HEAD`, `CHERRY_PICK_HEAD`, `REVERT_HEAD`) was rejected in `docs/plan-reviews/review-gate-tier-gap.md` (single-parent commits skip the CI keystone), and a `MERGE_HEAD`-only stand-down was rejected in the plan review of this landing because it waves through the human's hand edits in the same commit. **Visibility:** the NOTE is printed to stdout only when a merge is pending, names at most the first 20 graded paths and is not stored anywhere; the pre-commit loop shows a gate's output only when the gate FAILS or retried the native-assets race (a passing gate prints nothing, so this NOTE is not shown under `git commit`), so read it by re-running `dart run scripts/check_code_review_pass_exists.dart` while the merge is pending. When the gate FAILS in a branch sync it lists EVERY graded path on stderr, one per line, escaped. A scoped PASS reads `max blast-radius of the graded set`. **Limits:** only `refs/remotes/origin/main` is the reference (a sync from another remote or branch is graded in full); a clean automatic merge never runs pre-commit (only pre-merge-commit), so it did not trip before either; CI's keystone gate is unchanged. The same commit made the gate read its staged paths with `-z`, `--no-renames`, `--ignore-submodules=none` and a strict UTF-8 decode and gave `globToRegExp` `dotAll: true` (OI-337, the gate half; the blast-radius classifier script still has its lossy reader). The hash command carries `--ignore-submodules=none` too, so the review name binds a gitlink that `.gitmodules` `ignore = all` would hide. Rollback is a revert (no runtime flag). |

### Record-aware branch sync — `sh scripts/sync_with_main.sh` resolves two independent appends to a ledger by RECORD (landing C2, OI-309, 2026-10-26)

| Topic | Path / detail |
|---|---|
| **What it is** | Wrapper `scripts/sync_with_main.sh` (finds Dart through `_dart_bin.sh`, runs the CLI as a background child, forwards TERM/INT/HUP as TERM, owns the last stdout line for the exits the CLI cannot make), CLI `scripts/sync_with_main.dart` (every git and file effect) and pure lib `scripts/sync_resolver_lib.dart` (platform tier, imports only `dart:convert`). Plan `docs/plans/sync-resolver.md` (revision 4, three plan-review rounds, `docs/plan-reviews/sync-resolver.md`); parent `docs/plans/merge-conflict-treadmill.md` section 7. Opt-in: nothing calls it; rollback is a revert. |
| **Flow** | Refuses (exit 2, nothing changed) on a protected branch (`protectedBranchReason`), a detached HEAD, a shallow clone, a rebase / am / cherry-pick / revert / bisect in progress, an octopus or foreign `MERGE_HEAD`, unmerged entries with no merge, tracked changes with no merge pending, `--commit` on a merge it did not start, and a fetch that fails or times out (120 s, killed: `git fetch --no-tags origin +refs/heads/main:refs/remotes/origin/main` through `Process.start`, stdin closed, `GIT_TERMINAL_PROMPT=0`, the `b2f7e4` pattern). The tip is resolved ONCE to a SHA and that SHA is merged (`git merge --no-ff -m "Merge remote-tracking branch 'origin/main' into <branch>"`, `--no-commit`, or `--no-edit` with `--commit`). Up to date and a branch with no commit of its own (`--ff-only`) are exit 0. What happened is decided from git STATE (`MERGE_HEAD`, `HEAD`'s parents, `ls-files -u`), never from git's exit code. `git merge --abort`, `reset`, `checkout`, `clean` and `stash` are never run (a source-grep test pins it); the undo is named, not performed. |
| **Exit codes and the last line** | 0 done (`ready`, `committed`, `fast-forwarded`, `up-to-date`); 1 the merge is pending and paths remain (`pending`); 2 refused (`refused`); 3 `--commit` failed (`commit-failed`); 4 internal error (`error`). The last stdout line is always `result: <word>`, printed once from one exit point; the wrapper prints it itself for a bad argument or a missing `dart` (`refused`, 2) and for a child status above 4 (`error`, 4). **Never pipe it** (`check_safe_wrapper_not_piped.dart` only knows `safe_commit.sh` and `safe_push.sh`). Unbounded phases a supervisor must know (landing D): `git merge` and its hooks, the gate-index builder, and `--commit` (the full pre-commit loop for a conflicted merge, minutes: run it in the background); only the fetch has a deadline, so signal the wrapper's process group. A TERM/INT/HUP sent to the wrapper alone reaches only the Dart CLI, not its children: after such a signal a `git merge` or the `safe_commit.sh` of `--commit` may still be running and may still land the commit, although the wrapper has already printed `result: error` (exit 4). |
| **What it merges** | Only UNMERGED paths of `kResolvableFiles` in the lib: `open_issues.md` and `closed_issues.md` (`## OI-N `), `bug-classes.md` (`### N.M`), the debugging `SKILL.md` index table and changelog, the naming glossary table, `sot_registry.yaml` (`  - concept: `, with the comment block above it), `gate_test_ledger.yaml` (`name.dart:`), `applied_migrations.json` (elements with their commas). Per key the three stages decide like a three-way merge (equal sides; one side unchanged; both changed: `git merge-file -p --diff3` of THAT record only, markers kept around it); main's records come first when both sides append. Two sides ADDING the same key with different text is a collision and is left to a human, never renumbered. NOT on the list: the frozen tuning archive, the two local indexes, `CLAUDE.md` and other prose, code and tests, `ship_dark_pending_review.yaml`, `live_schema_columns.json`, `context_artifact_sizes.json`, the other generated indexes. The generated `GATE_INDEX.md` is rebuilt by `scripts/build_gate_index.dart` ONLY when it is the last unmerged path. |
| **Three checks before `git add`** | V-a line counts per distinct line against the three inputs (an interval, plus an exact rule for lines held at most once); V-b the non-blank lines of git's own merge OUTSIDE its conflict hunks must be a subsequence of the output; V-c a clean output parses again to the decisions (JSON decodes; registry and ledger shapes hold). A failure leaves git's file as it is and prints which check and why. Known limits (stated in the plan, pinned in the tests): V-a cannot see the dropped copy of a line shared by two records both sides ADDED, and rejects a few correct merges that net a shared line below the interval; V-b is blind inside git's hunks and rejects a correct merge when git keeps outside a hunk a line the record merge moves (a record both sides added at different places). The cost of a false rejection is a path left for the human; no record is ever lost. |
| **Safety** | Before a conflicted file is overwritten its bytes are copied to `<git dir>/sync_with_main_backup/<HEAD8>-<n>/<path>` (taken lazily, newest 20 run directories that hold files are kept); a failed backup means NO overwrite. The write is a temp file in `<git dir>/sync_with_main/tmp/` plus a rename, never a direct write. What the tool wrote is recorded in `<git dir>/sync_with_main/written/<path>` under an `identity` (HEAD, MERGE_HEAD sha, MERGE_HEAD mtime in ms): a changed identity discards the record; a file whose bytes differ from its record is left ("edited since the tool wrote it", with the state path to remove); a file with no marker line (resolved by hand or by rerere, not staged) is never overwritten. Modes other than plain 100644 (symlinks, gitlinks), a missing stage (add/add, delete/modify), a non-UTF-8 blob, CRLF, NUL, an unclosed code fence, a side that reordered records and a repeated key both sides changed are left with the reason. |
| **Measured** | History replay of the last 600 merges of origin/main (`git log --merges -600`) (448 not PR merges, 166 conflicted; `docs/plans/sync-resolver.md` section 7): A1 + A2 already clear 73; of the other 93 this tool resolves 53 completely (55 with the gate-index builder), 40 (38) remain, 11 of those live number collisions and 5 SoT `line_range` edits. 114 file merges reached the checks, 113 passed all of them (the one rejection is a glossary group a human has to edit anyway). |
| **Tests** | `test/scripts/sync_resolver_lib_test.dart` (merge matrix, parser refusals, YAML and JSON shapes, fence mirror of `bug_class_ids_lib`), `sync_resolver_real_files_test.dart` (the 8 real tracked files: round trip, appends at front / middle / end, two-sided appends), `sync_resolver_checks_test.dart` (V-a / V-b / V-c with pinned blind spots), `sync_resolver_fuzz_test.dart` (80 seeds x 3 shapes against an independent set model, real `git merge-file`), `sync_with_main_e2e_test.dart`, `sync_with_main_state_e2e_test.dart` and `sync_with_main_wrapper_e2e_test.dart` (the CLI and wrapper against real git in temp repos with a bare origin), `sync_with_main_source_pins_test.dart`; fixtures `test/helpers/sync_resolver_fixtures.dart`, `sync_cli_fixture.dart`. 330 tests in those eight files; the mutation table (205 mutants of the library, CLI and wrapper plus 4 controls that must stay green) ended with every mutant red, see section 9 of the plan. |

### One local full suite at a time — `scripts/_suite_lock.sh` + `sh scripts/run_full_suite.sh` (2026-11-11)

| Topic | Path / detail |
|---|---|
| **What it is** | `scripts/_suite_lock.sh` (sourced only; the `case "$0"` guard exits 64 when executed) defines `suite_lock_acquire [--no-wait]` / `suite_lock_release`: a `flock` on `<git common dir>/avya_full_suite.lock`, shared by every worktree of the clone, held through fd 9 of the CALLING shell. `sh scripts/run_full_suite.sh` (no arguments; run it in the background) is the only sanctioned LOCAL full suite: it waits for the lock, then runs CI's invocation `AVYA_SUITE_LOCK_HELD=1 TZ=Asia/Kolkata flutter test test/ --exclude-tags golden 9>&-` and exits with its status. The hooks' full-suite paths take the same lock with `--no-wait`: pre-push `run_full_suite()`, pre-commit `PRE_COMMIT_FULL` / `PRE_COMMIT_LEGACY`; when another suite holds it they print the last recorded holder and exit 1 (they run inside `safe_commit`/`safe_push`'s git lock, which other callers do not wait for, so they never sit on it). Both hooks source the helper only after `[ -r ] && sh -n` and otherwise define no-op functions, so an old or partial tree keeps the old behaviour. |
| **Why** | The 4-core VPS (1 thread per core) sat at 0 % idle, load 9.6, CPU-bound only (`wa`/`si`/`so` 0, 15 GB RAM free) because two sessions ran full suites at once; one local full suite took 76:52–116:28 min (11 runs, 2026-11-09..11) against ~16 min on CI. The other half of the fix is CLAUDE.md §4.12.8: review rounds take the full suite from CI (`land_pr --ci-only`, the Landing-a-PR section below). Plan `docs/plans/review-ci-suite-lock.md` (three plan-review rounds). |
| **The fd rule** | Every caller appends `9>&-` to the test command, so no `flutter` / `flutter_tester` / test child inherits fd 9: the kernel releases the lock when the calling shell exits or dies, and an orphaned test child can never hold it (49 orphaned `land_pr.dart` fixture processes, ~9 days old, were found on 2026-11-11). Stated limit: a SIGKILL of the calling shell alone releases the lock while its flutter tree may keep running. |
| **Fail open** | No git repository, no `flock` on the PATH (Windows Git Bash, macOS), a lock file that cannot be opened, or a failing `flock`: a WARNING on stderr and the suite runs unlocked. The lock saves CPU; it is never a gate. |
| **Nesting marker** | `AVYA_SUITE_LOCK_HELD=1` makes `suite_lock_acquire` return 0 at once, silently. `run_full_suite.sh` sets it on its suite, and the two tests that run the REAL hooks in the REAL repo (`pre_push_analyze_always_e2e_test.dart`, `pre_commit_lean_path_e2e_test.dart`) set it on every hook run, so a hook inside a locked suite never waits on the lock that suite holds. It is a STRIPPED child-env name (`scripts/regression_catalog_lib.dart` `childEnvStrippedNames`), so other tests never inherit it. Also the hatch: `AVYA_SUITE_LOCK_HELD=1 <command>`. |
| **Not serialised (stated)** | A full `flutter test` typed by hand (only the rule stands against it), `flutter analyze`, the pre-push `contract_sweep` targeted run, and `/build-apk` Gate 5 (a bare `flutter test` that also runs the goldens; `--from-green` skips it). |
| **Tests** | `test/scripts/suite_lock_e2e_test.dart` (throwaway git repos with a stub `flutter`, never the real lock: two runs never overlap under dash and bash, CI's invocation + marker + no fd 9 + status passthrough, usage refusal, no-`flock` fail-open, a SIGKILLed holder shell whose child keeps running releases the lock, the exec guard, `--no-wait` with the lock held, the marker, a copy of the real pre-push refusing / running with the marker / surviving a broken helper, source pins for the hooks); `test/scripts/pre_push_matches_ci_invocation_test.dart` (the runner's invocation equals CI's). Ten mutations, each reddening at least one test (plan §4). |

### Landing a PR — `sh scripts/land_pr.sh <pr>` syncs, pushes, waits for CI, replays the plan-review record and merges (landing D, OI-309, 2026-11-02)

| Topic | Path / detail |
|---|---|
| **What it is** | Wrapper `scripts/land_pr.sh` (C2's shape: finds Dart through `_dart_bin.sh`, runs the CLI as a background child, forwards TERM/INT/HUP as TERM, prints `result: error` only for a CLI status above 7), CLI `scripts/land_pr.dart` and pure lib `scripts/land_pr_lib.dart` (platform tier, no `File`/`Process`); the CI classifier `classifyCheckRuns` lives next to `evaluateCheckRuns` in `scripts/safe_pr_merge_lib.dart` and reads the same pass. Plan `docs/plans/merge-train.md` (revision 4, three plan-review rounds, `docs/plan-reviews/merge-train.md`). Opt-in: nothing calls it; rollback is a revert. Run it from the branch's OWN worktree: it drives only that branch, only through `sync_with_main.sh --commit`, `safe_push.sh` and `safe_pr_merge.sh`, and never runs a raw git commit, push or `gh pr merge`. Invoking it is the instruction to push the branch's unpushed commits (listed first) and to merge the PR (with `--ci-only`: to push, never to merge). |
| **`--ci-only` (review CI, 2026-11-11)** | `sh scripts/land_pr.sh <pr> --ci-only` (also with `--allow-workflow-change`, either order, each flag once): the same preconditions (the PR is open and NOT a draft), sync, push and CI wait, then `result: ci-green`, exit 0, and nothing after the CI wait: no main-moved round, no PR-head check, no record replay, no merge. It is the full-suite leg of the CLAUDE.md §4.12.8 gate loop: commit the draft, open the PR, run it (in the background: CI takes ~16-25 min), dispatch the review on the head that went green. `ci-green` is a review gate, not merge-readiness: CI ran on the merge ref GitHub computed when the run started. Exit 0 is shared with `merged`, so read the `result:` word, never only the status. The sync may add a merge commit; the review is dispatched after it, so the reviewer sees the synced diff. Founder decision and standing permission to push feature branches for it: 2026-11-11. Plan `docs/plans/review-ci-suite-lock.md`; tests in the `--ci-only` group of `land_pr_e2e_test.dart` and in `land_pr_wrapper_e2e_test.dart`. |
| **Why not a merge queue** | GitHub's merge queue is for organization-owned repositories (this one is owned by a personal account), would need a `merge_group` workflow trigger and would bypass `safe_pr_merge.sh`; auto-merge would merge at once because `main` has no required checks; a lock was rejected (OI-92 in `scripts/_git_lock.sh`: no automatic reclaim); a worker over other sessions' branches crosses the one-worktree rule. Comparison and the OI-309 option table: plan section 1 and 2. |
| **Flow** | Preconditions (nothing changes before they all hold): not detached, not a protected branch, no merge/rebase/cherry-pick/revert/bisect/sequencer, tracked files clean (`--untracked-files=no`), the PR (`gh pr view`) is from this branch, not a fork, OPEN, not a draft, base `main` (an already MERGED PR from this branch is reported `merged`), the PR's `.github/` edits need `--allow-workflow-change`, the remote branch exists and its tip is an ancestor of HEAD (never a force-push). Then up to 3 rounds: sync (`--commit`), re-read the remote tip, the local `.github/` check, push if HEAD is not the tip, wait for CI on HEAD (`gh api .../check-runs`, every 30 s up to 60 min; `green`/`red`/`pending` from `classifyCheckRuns`, a gh failure or unparseable reply is pending, ten in a row end in `error`, a job cancelled-only on three polls is red), fetch main (explicit refspec): if main moved, round again (after round 3, `needs-human`); the PR head must equal HEAD; the record replay; `safe_pr_merge.sh`, then the PR state is read back. |
| **The record replay** | `safe_pr_merge` skips the plan-review-record job (push-only), so the command replays it: in a scratch clone under `<git-common-dir>/land_pr_replay-<pid>-<epoch>` (deleted in a `finally`, swept when older than a day) it builds the merge commit GitHub will create (`commit-tree HEAD^{tree} -p main -p HEAD`, explicit identity) and runs the merge commit's own `scripts/check_plan_review_record_exists.dart` with `PUSH_BEFORE`, `GITHUB_REF=refs/heads/main`, `GITHUB_REPOSITORY_OWNER` and an empty `GITHUB_EVENT_PATH`. PASS only for exit 0 and the final `PASS: every landing in ... 1 merge(s)` line; a FAIL, a SKIP, the two vacuous PASS lines and every failure to run are `record-failed` (fail closed). It grades only this PR's merge commit. |
| **Exit codes and the last line** | 0 `merged` (or 0 `ci-green` with `--ci-only`); 1 `needs-human` (the sync stopped with paths or its `--commit` failed, someone pushed to the branch meanwhile, main moved three times or while the replay was prepared, or the PR head is not the commit that was synced and tested); 2 `refused` (a precondition; nothing changed yet); 3 `ci-failed` or `ci-timeout`; 4 `error` (internal, an unknown or missing sync result, a failed push, a signal); 5 `record-failed`; 6 `merge-refused` (the merge wrapper exited 1 and the PR is not MERGED); 7 `merge-unverified` (the wrapper exited 2 or the state could not be read). The last stdout line is always `result: <word>`, printed once from one exit point; every child line is passed through with a `sync> `, `push> `, `merge> ` or `gate> ` prefix so only that line starts with `result:`. **Never pipe it.** Unbounded phases a supervisor must know: the sync with `--commit` (it can run the full pre-commit loop), the push and the merge wrapper; only the CI wait, each fetch and each gh call have deadlines. A signal to the wrapper alone reaches only the CLI: it records the signal, lets the running child finish, deletes the scratch clone and ends `result: error` (or `merged` when the merge already landed); signal the wrapper's process group to stop the children. |
| **Residuals** | No mutual exclusion (two landings at once, or two runs in one worktree: a lock file has no safe reclaim, OI-92): they may waste a CI wait and a hand or web-UI merge can move main (the loop re-checks, at most 3 rounds); between the last check and the merge main can still move (only a real merge queue closes that); Windows needs `sh` (Git Bash) and is untested; the replay judges only the plan-review-record gate. |
| **Tests** | `test/scripts/land_pr_lib_test.dart` (pure decisions and the classifier against the judge), `land_pr_e2e_test.dart` (the CLI against real git with the stub protocol of `test/helpers/land_pr_fixture.dart`), `land_pr_replay_test.dart` (the real gate in throwaway repositories), `land_pr_wrapper_e2e_test.dart`, `land_pr_source_pins_test.dart`. |

### Deliberate breaks on GitHub — `sh scripts/remote_mutants.sh <spec.json>` (2026-12-24)

Rule 21 of CLAUDE.md §4.4 asks for a deliberate break ("mutant") per guard: does a test notice? Up to 90 of them run on GitHub's
machines instead of the VPS or the laptop (free while the repository is public; the command refuses on a private one). CLAUDE.md asks for it
above 5 breaks: fewer are quicker by hand, in a copy of your own.

| Topic | Detail |
|---|---|
| **Use** | Commit and push the branch, write a spec outside the work tree, run the command in the background. `{"tests": ["test/..._test.dart"], "mutants": [{"name", "file", "from", "to"}]}`; `from` must be in `file` exactly once. Every mutant runs against ALL listed tests, so list few files. The spec and the log are public. |
| **Answer** | One line per mutant, then `result: all-caught` (exit 0), `not-all-caught` (1), `refused` (2, nothing started) or `error` (4). |
| **What counts as caught** | The code compiles, and a test that passed on the unbroken code and under a mere comment (the control) failed twice on the broken code and passed again on the restored code. It says that a test NOTICED, not that the behaviour is protected: a test that only reads the text of the file notices as well, so a line "names <file>" asks you to look (rule 21: a source pin proves presence only). `didNotCompile`, `timedOut`, `notRun`, `noTestRan`, `notApplied` and `survived` are not proof. TypeScript is refused: a Flutter test can only read its text. |
| **Where it runs** | `.github/workflows/mutants.yml`, one job per 15 mutants, set up like a unit-test shard (pinned by `test/contracts/mutants_workflow_shape_test.dart`). The runner `scripts/run_mutants.dart` edits the checkout it is in, so it refuses anywhere but on GitHub. |
| **On a pull request** | One that changes the workflow or the runner runs the self-test: three mutants with known verdicts (`test/fixtures/mutants/`). |
| **The merge** | `safe_pr_merge` judges every check on the head commit. A finished run is green whatever its verdicts or its `error`, so it proves nothing for a merge. A run still going, one somebody cancelled, or a step that broke holds the merge back; the way out is the end of the run, a re-run of it, or a new commit. |

### CI lockfile guard — the `Analyze` job fails a PR whose `pubspec.lock` `pub get` would change (OI-520, 2026-11-22)

| Topic | Path / detail |
|---|---|
| **What it is** | Two steps of the `analyze` job in `.github/workflows/test.yml` (check name `Analyze`, required by `scripts/safe_pr_merge_lib.dart` `requiredSuccessJobs`): the unchanged `flutter pub get`, then `git ls-files --error-unmatch -- pubspec.lock && git diff --exit-code -- pubspec.lock`. Red when the pinned Flutter's `pub get` changes the committed lock (the log shows the diff) or when the lock is not tracked (a PR that deleted it: `pub get` regenerates it untracked and `git diff` ignores an untracked file). The other five install steps stay plain. |
| **Why not `flutter pub get --enforce-lockfile`** | Measured: it exits 0 on a lock whose only drift is metadata (an `sdks.flutter` floor, a direct/transitive flag) while the next plain `pub get` rewrites the lock, which is the symptom the guard exists for. Plan `docs/plans/2026-11-22-oi520-enforce-lockfile.md` F10. |
| **What it costs (read this before the first red Dependabot PR)** | A Dependabot `pub` PR whose lock was written by another SDK goes red and has NO lightweight fix: a human commit on a `dependabot/*` branch loses the merge gate's Dependabot exemption for good (`scripts/check_plan_review_record_exists.dart:611-619`, no record can restore it). Routes: (1) a NORMAL-named branch applying the dependency change and a lock regenerated with the pinned Flutter, which is a `platform`-tier change needing the full plan-review record (PR #314 was exactly this); (2) move the Flutter pin everywhere in one batch (`scripts/check_ci_flutter_version.dart` pins the literals); (3) hold the dependency back with a Dependabot `ignore` rule in `.github/dependabot.yml`. |
| **What it does not stop** | A merge made in the GitHub web UI: `main` has no required status checks (CLAUDE.md §4.3), so the red `Analyze` then shows on `main`, where `scripts/reconcile_ci.dart` warns at the next session start and `/build-apk --from-green` is blocked. Not pinned by the test: workflow-level `env:` / `defaults:`, a retargeted action tag, a lock that is a symlink, and YAML spellings the hand-written reader cannot read and does not reject (a complex key `? k`, an alias that smuggles a key in); the compensating controls are `--allow-workflow-change` and the `platform`-tier record on `test.yml`. The reader FAILS CLOSED on every other line it cannot interpret in the jobs section or the guarded job (a flow-style step or job, `-  name:`, a bare `-`, an anchor, `<<:`, an odd indent): `[unparsed]` / `[unparsed-jobs]`. |
| **Tests and proofs** | `test/contracts/ci_lockfile_enforced_test.dart` pins the shape of the two steps and of the job around them (71 cases: 61 in-memory mutants, each of which must report its own `[token]`, and 7 controls that must stay green; the Flutter pin is read from the file, so route (2) above needs no test edit; `requiredSuccessJobs` is read by import); real-runner red runs on throwaway PRs 319 (the flag), 320 (an `sdks` floor edit) and 321 (a deleted lock), all closed unmerged. |
| **Pitfall it fixed** | A guard that compares a REGENERATED file with the committed one is blind to the file being absent, and a hand-written reader that merges a line it cannot parse into its neighbour is blind to every spelling it does not know: fail closed (agent memory `feedback_mistake_guard_without_its_mirror.md`, the 2026-11-22 instance; not tracked in this repo). |

### Integration tests: a throwaway Supabase on every pull request, the live project at night (OI-632, replaces OI-527's rule)

Plan `docs/plans/oi632-ci-local-supabase.md`. Before this, every pull request and push ran its tests on the live project (about 84 % of its gateway requests on 2026-12-22).

| Topic | Rule |
|---|---|
| **`Supabase Integration Tests`** (`test.yml`) | Every pull request, Dependabot and forks included, and `main`. The runner starts its own Supabase (`scripts/ci/local_supabase.sh`), loads `supabase/local/live_structure.sql` (no user rows), makes `net.http_*` uncallable, fails on ANY difference from live's structure, applies the repository's migrations above the file's mark (`scripts/ci/pick_migrations.py`; scheduled jobs go to a stand-in that never runs), checks the columns against `backups/live_schema_columns.json`, and runs `test/supabase/` and `test/edge_functions/` with this branch's functions. No secret. REQUIRED: a skipped run cannot merge. |
| **Never green with nothing tested** | `scripts/ci/check_test_report.py` fails on any skipped test and below a fixed number of passes. Removing a test means lowering that number in the same diff. |
| **What the coach tests prove here** | Sign-in, quota, the stored row and the reply's shape. The key cannot work, so never a real answer; the nightly run has a real key. |
| **`Live integration tests`** (`live-integration.yml`) | Each night at 02:17 IST, by hand, and on a change of the backend contract (migrations, functions, the ledger, the column list). One shared QA account, so one literal concurrency group, `queue: max`. A pull request that needs a migration that is not live stays red here. A CATASTROPHIC pull request does not run it before its accepted reviews cover the exact code (2026-12-27): the job `May the live tests run` (`decide`, no secret, `scripts/ci/live_run_decision.sh`) asks `scripts/review_binding.dart`; `not-strict` and `ok` run the live tests, `refused` skips them, anything unreadable is red. The merge then requires them green. A red night opens a GitHub issue assigned to the owner; a green one closes it. |
| **What only the night sees** | A migration that was merged but never applied, a function that was merged but not deployed, and a change made by hand on live, as far as a test touches it. `compare` proves the throwaway database equals the FILE, not that the file equals live. Regenerate the file when live was changed outside a numbered migration. |
| **When a registry or the CLI is down** | The job cannot start, so nothing merges. Three tries are built in; then wait and re-run. There is no bypass, as for every required job. |
| **The merge** | `safe_pr_merge` refuses while the live job is red, running or only cancelled; none at all is fine (its paths did not change). `scripts/ci/` and `supabase/local/` count as CI configuration (`--allow-workflow-change`). |
| **Pins** | `test/contracts/ci_integration_job_on_pr_test.dart`, `test/scripts/safe_pr_merge_lib_test.dart`, `test/scripts/land_pr_e2e_test.dart`. |

## Pre-shortening root text (verbatim, formerly root CLAUDE.md)

> The sections below were tightened in root during the context-lean batch. This is their text exactly as it stood on 2026-09-28 (headings demoted two levels). Sections already preserved in full elsewhere (§4.3/4.4/4.10/4.12/4.13 in `process-invariants-detail.md`, §4.9 rows in `common-pitfalls.md`) are not repeated.


### Original text: Header, DISCIPLINE-FIRST, §0 environment/run/build/gradle/tests/lint

### CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

> **Scope:** root CLAUDE.md is the thin invariants index. Per-feature rules live in nested `lib/.../CLAUDE.md` (auto-loaded by Claude Code when you work in that subtree). Cross-cutting concerns live in `docs/architecture/<topic>.md` (Read explicitly when relevant). Bug history is searchable at `docs/diagnoses/INDEX.md` (auto-generated by `scripts/build_bug_index.dart`). See §7 for the full pointer table.

---

#### ⚠️ DISCIPLINE-FIRST (before ANY investigation, fix, or skill)

**Before investigating a bug, proposing a fix, OR invoking any skill:** load and apply the governing invariants first.

1. **Debugging a bug?** Load the six-step debugging methodology (`docs/playbook/common-pitfalls.md` + `.claude/skills/debugging/SKILL.md`) AND the §4.1 observation→propose workflow. Never jump to a root-cause hypothesis without naming writers + readers by file:line first.
2. **Proposing a fix?** Apply §4 process invariants (no-deferrals §4.2, build/commit gates §4.3, coding rules §4.4, discipline gates §4.5) before writing a single line.
3. **Invoking a skill?** Read the SKILL.md for that skill, apply the relevant §4 invariants, AND (for copy/UI work) load the Wardroom brand soul (`lib/shared/widgets/wardroom/CLAUDE.md`). Never fire a skill blind.
4. **This rule EXTENDS §4.12** (discipline-before-skill — founder directive 2026-06-13) to cover investigation itself. §4.12 covers skill invocations; this section covers the earlier step of investigation and root-cause analysis.
5. **No exceptions.** The observation workflow, the six-step methodology, and §4 invariants are not optional context — they are required pre-conditions for ANY code-touching action.
6. **Harness-injected (2026-06-28).** The highest-recurrence invariants here are now surfaced automatically at the trigger moment by `scripts/discipline_hook.dart`: the hot-set on a bug/fix/observation prompt (UserPromptSubmit), the discipline-before-skill note before any skill (PreToolUse), and a re-injection after compaction (SessionStart). A pre-commit gate (`scripts/check_no_deferral_euphemism.dart`) flags deferral euphemisms in staged docs. **The hook is a reminder, NOT a substitute** — still load the governing rules. See the §7 pointer row.

---

#### 0. DEVELOPMENT COMMANDS

##### Environment Setup
Copy `.env.example` → `.env` and fill in Supabase URL, anon key, and Razorpay key ID.
Environment variables are injected **at build time** via `--dart-define-from-file=.env` (NOT flutter_dotenv — the package was removed). Every `flutter run` / `flutter build` command **MUST** include this flag or the app will crash with "No host specified in URI".

```
SUPABASE_URL=https://dedsavbjuwgarrhphgnl.supabase.co
SUPABASE_ANON_KEY=<anon key>
RAZORPAY_KEY_ID=rzp_test_<key>   # use rzp_test_ for dev flavor
```

##### Run / Build (two flavors: `dev` and `prod`)
> ⚠️ **CRITICAL**: Every command below includes `--dart-define-from-file=.env`. Without it, SUPABASE_URL compiles to an empty string and auth will crash.

```bash
# Run dev flavor on connected device
flutter run --dart-define-from-file=.env --flavor dev -t lib/main.dart

# Run prod flavor
flutter run --dart-define-from-file=.env --flavor prod -t lib/main.dart

# Release APK (prod)
flutter build apk --dart-define-from-file=.env --flavor prod --release -t lib/main.dart

# Release App Bundle (Play Store)
flutter build appbundle --dart-define-from-file=.env --flavor prod --release -t lib/main.dart

# Web (no flavor needed)
flutter run --dart-define-from-file=.env -d chrome
flutter build web --dart-define-from-file=.env
```

##### Gradle Configuration
`android/gradle.properties` controls JVM memory. Current safe defaults for 16GB system:
- `-Xmx4G` heap (NOT 8G — causes silent OOM crash)
- `-XX:MaxMetaspaceSize=2G`
- `-XX:ReservedCodeCacheSize=256m`
- `org.gradle.parallel=true` + `org.gradle.caching=true`

If build hangs silently with no output, check `android/hs_err_*.log` for JVM crash dumps. Use `/build-apk` skill for the full automated pipeline.

##### Tests
```bash
# All unit tests (no device required)
flutter test

# Single test file
flutter test test/bmr_calculator_test.dart

# All integration tests (requires connected Android device + .env)
flutter test --dart-define-from-file=.env integration_test/app_test.dart --flavor dev

# Single integration flow
flutter test --dart-define-from-file=.env integration_test/flows/workout_log_flow_test.dart --flavor dev
```

Unit tests live in `test/`. Integration tests (require Hive + real device) live in `integration_test/flows/`.

##### Lint & Analysis
```bash
flutter analyze
```


### Original text: §0 Riverpod + Edge Function deploy, §1, §2, §2a, §3, §4 intro, §4.1, §4.1.5, §4.2

##### Riverpod Code Generation
The project has `riverpod_generator` installed but providers are currently written manually using `flutter_riverpod` directly (no `.g.dart` files). If you add `@riverpod` annotations, run:
```bash
dart run build_runner build --delete-conflicting-outputs
dart run build_runner watch   # watch mode during development
```

##### Edge Functions — host-shell deploy (preferred for any function with nested `_shared/tools/...` or payloads >100KB)

```bash
cd "C:/Upendra/Claude Code/Fitness App"
node .claude/emit_payload.js <fn> --auto --functions-dir <worktree>/supabase/functions
node .claude/deploy_via_api.js dedsavbjuwgarrhphgnl <fn> .claude/_payload_<fn>.json <verify_jwt>
```

- **Token:** auto-resolved by `.claude/token_path.js` to `<primary repo>/.supabase/supabase access token.txt` (gitignored; WORKS, HTTP 200, 2026-10-02). `supabase/.supabase/supabase access token.txt` (generated 2026-04-20 / file dated 2026-08-08) holds a REVOKED token on the VPS: HTTP 401, do not use it there.
- **Byte-identical to git** (no MCP path-mangling, no hand-trim risk). First used Phase C.5 → ai-proxy v43; now standard for all redeploys.
- **Path scheme:** all shared imports MUST use `from "../_shared/..."` (parent dir), NOT `from "./_shared/..."`. The OLD MCP `deploy_edge_function` tool silently mangled the wrong path; the new flow doesn't.

`mcp__ba7b5e8e__deploy_edge_function` (the legacy MCP path) still works for small single-file functions but is unsafe for the AI coach tools bundle. Do not use `supabase` CLI — it is logged into the wrong account (personal, not fitness app account). See §2a for account details.

---

#### 1. PROJECT IDENTITY

**App:** ICANBEFITTER — personalised fitness & nutrition platform for young professionals (22-35) in India.
**Model:** Freemium. ₹349/month or ₹2,999/year for PRO.
**Architecture:** Offline-first. Hive = primary. Supabase = backup + AI + community growth.

---

#### 2. TECH STACK

| Layer | Technology |
|---|---|
| Frontend | Flutter (Android + Web → iOS later) |
| State Management | Riverpod (with code generation) |
| Local Storage | Hive (offline-first, primary for all reads/writes) |
| Auth | Supabase Auth (Email + Google OAuth + Phone OTP) |
| Database | Supabase Postgres (47 tables — backup + AI + community) |
| Storage | Supabase Storage (exercise images, progress photos PRO) |
| AI Coach (all tiers) | Single Edge Function `ai-proxy` → Gemini 3.1 Flash Lite. Free: 7 msg/day FOREVER (no trial — OQ-1). PRO: 20 msg/day (not unlimited). Server-side gate. |
| Food AI | Gemini 3.1 Flash Lite (text analysis, scan meal, cart auditor) |
| Weekly AI Report | Gemini 3.1 Flash Lite, thinking on (PRO-only) |
| Plan Generator | Dart (local, queries Hive exercise_library, zero API cost) |
| Payments | Razorpay (WebView checkout → webhook → Supabase → poll → Hive) |
| Health | Google Fit / Health Connect / Samsung Health |

---

#### 2a. SUPABASE PROJECT — CONFIRMED IDENTITY

> ⚠️ CRITICAL: There are TWO Supabase projects on this account. ALWAYS use the one below. NEVER guess.

| Field | Value |
|---|---|
| **Project ID** | `dedsavbjuwgarrhphgnl` |
| **Project name** | myfitnessjourney1988@gmail.com's Project |
| **Region** | ap-southeast-1 |
| **DB host** | `db.dedsavbjuwgarrhphgnl.supabase.co` |
| **Confirmed by** | Querying actual tables — `users`, `exercise_library`, `food_database`, `workout_logs`, `ai_coach_interactions`, `subscriptions` etc. all present |

**The OTHER project** (`krcrkntuwutvnmdnkfqf`, named "icanbefitter" is for icanbefitter.com website) is a **different app entirely** (blog/content platform — `posts`, `members`, `media` tables). Never touch it.

**Rule: Before ANY Supabase operation, confirm project_id = `dedsavbjuwgarrhphgnl`.**

##### Supabase Access — TWO SEPARATE ACCOUNTS

The user has **two Supabase accounts** with different logins. These are NOT the same account.

| Account | Org ID | Org Name | Projects | Access via |
|---|---|---|---|---|
| **myfitnessjourney1988@gmail.com** | `hwwukmntixflgbxkwavm` | (default) | `dedsavbjuwgarrhphgnl` ✅ FITNESS APP, `krcrkntuwutvnmdnkfqf` (blog) | **MCP only** (auto-authenticated) |
| **Upendra's personal account** | `dsvxqvpitnpumftnsnwe` | ICANBEFITTER Supabase | `tjjmtscmwzvlzpbvgtbv` (Upendra-Prasad's Project), `zvwepplqqflhgubwalee` (ICANBEFITTER AI V1) | **CLI only** (`supabase login`) |

⚠️ The Supabase CLI (`supabase` command) is logged into the **personal account**, NOT the fitness app account. CLI commands like `supabase secrets set` will NOT work against the fitness app project unless re-authenticated.

**For Edge Function secrets / admin operations:** Use MCP tools (auto-authenticated to the correct account) or the Supabase Dashboard logged in as `myfitnessjourney1988@gmail.com`.

##### Credentials (Edge Function Secrets)

| Secret Key | Value | Status |
|---|---|---|
| `ONESIGNAL_APP_ID` | `fd37a411-121e-4022-9929-2af68c2371f5` | ✅ Set |
| `ONESIGNAL_REST_API_KEY` | *(set in dashboard, not committed to code)* | ✅ Set |
| `GEMINI_API_KEY` | *(set in dashboard, not committed to code)* | ✅ Set |
| `CEREBRAS_API_KEY_1` | *(already set)* | ✅ |
| `CEREBRAS_API_KEY_2` | *(already set)* | ✅ |
| `CEREBRAS_API_KEY_3` | *(already set)* | ✅ |
| `RAZORPAY_KEY_SECRET` | *(already set)* | ✅ |

##### Firebase / OneSignal

| Field | Value |
|---|---|
| Firebase project | AVYA |
| Firebase Sender ID | `194342788570` |
| OneSignal App ID | `fd37a411-121e-4022-9929-2af68c2371f5` |
| `google-services.json` | ✅ In `android/app/google-services.json` |
| Google Services Gradle plugin | ✅ Configured in `settings.gradle.kts` + `app/build.gradle.kts` |

---

#### 3. SCREENS (5 Tabs)

| Tab | Screen | Key Features |
|-----|--------|-------------|
| 🏠 Home | Dashboard | Streak, weekly calendar, quick actions, today's workout, nutrition snapshot, weight sparkline, PR snapshot |
| 🏋️ Train | Workouts | Phase plan, week selector, active workout mode, exercise swap, template builder, hold week |
| 🥗 Nutrition | Food Logging | BMR/TDEE, 2-tab Log Food (AI + Scan), food search (~1.4K DB), AI analysis (PRO), saved meals, water tracking, diet plan generator + PDF export |
| 💬 AI Coach | Chat | In-app chat, quick prompt chips, reasoning tab (PRO), photo/video upload (PRO) |
| 👤 Profile | Settings | Bio stats, goal card, edit profile, health sync, reports, subscription, logout |

---

#### 4. PROCESS INVARIANTS (NON-NEGOTIABLE)

> These rules apply EVERY interaction. Subagent dispatches inherit them.
> Pre-commit hook gates them. Violations are P0.

##### 4.1 Observation / bugfix workflow

- APK observations: WAIT for all → brainstorm → propose → user reviews → plan → execute. Never reflexively fix.
- Every fix must NAME writer(s) + reader(s) by file:line BEFORE proposing the fix.
- Writer/reader drift is the default suspect class.
- Every fix lands with a regression test in `test/contracts/` + a diagnose-doc.
- Refs: `feedback_observation_workflow.md`, `feedback_source_of_truth_audit.md`, `feedback_writer_reader_field_drift_recurring.md`.

##### 4.1.5 Bug-history lookup (BEFORE proposing root cause)

After observations captured + before brainstorming:
1. Grep `docs/diagnoses/INDEX.md` (a LOCAL build product: absent or stale → `dart run scripts/build_local_indexes.dart --lenient`; no Dart → `grep -ril <term> docs/diagnoses/`) for matching symptom / concept / file paths.
2. Read every matching diagnose-doc — what was the root cause, what fixed it.
3. Check `feedback_*.md` files for the recurrence class.
4. If recurrence: cite prior instances in the new diagnose-doc's `related_bugs:` + `recurrence:` fields; apply the known-good fix pattern.
5. If not recurrence: note explicitly so future audits can verify.
6. **Value-semantics grep (pre-work):** a batch that changes a stored value's MEANING sweeps `test/` AND `supabase/functions/` for that value BEFORE coding — not just `lib/` (codified 2026-09-18 in the code-review tuning history; `feedback_green_check_input_set_width` #47).

##### 4.2 No-deferrals

- Multi-bug batches: fix ALL in same batch. No "lower priority" tagging.
- No "context tight" / "responsible handoff" as a stopping excuse — context management is the agent's job (use TodoWrite, dispatch focused subagents, compact when needed). <!-- deu-quote: enumerates the banned phrases -->

- **The ban is on the SEMANTIC, not the literal string.** Re-wrapping a deferral as `dedicated batch` / `test-maintenance batch` / `cleanup batch` / `next-batch baseline` / `documented baseline for next batch` is the SAME violation as `defer` / `follow-up batch`. When the menu you write would force founder to ratify a deferral to pick any option, the menu is malformed — re-design it. Codified 2026-05-24 as 7th instance per `feedback_mistake_dedicated_batch_is_defer.md` after founder caught the recovery batch's first plan attempting to ship APK +31 with 50 test failures rolled to a "dedicated test-maintenance batch". <!-- deu-quote: §4.2 enumerating the banned re-wraps it forbids -->
- **Structural closed==N invariant (P1.E, 2026-06-18):** every multi-item batch (≥4 findings/units) or audit MUST produce a `docs/audit/<batch>.closure.yaml` with per-entry `terminal_state:` ∈ {`closed_in_commit`, `upstream_blocked`, `blocked_on_user`, `verified_clean`} and no `deferred:` key. Gate 40 (`scripts/validate_audit_closure.dart`) recomputes the closed tally and FAILS if any item is non-terminal (closed < N). This makes deferrals structurally impossible — a non-terminal item blocks the gate. Small 2–3 item bugfix batches keep the existing per-fix diagnose-doc + TodoWrite discipline instead.
- Refs: `feedback_no_deferrals.md`, `feedback_no_deferrals_recurrence.md`, `feedback_no_stop_until_done.md`, `feedback_mistake_dedicated_batch_is_defer.md`.


### Original text: §4.5-§4.8

##### 4.5 Discipline gates per fix

- Diagnose-doc REQUIRED with `touched_layers_checked` YAML field (per §6).
- Migration apply paired with `backups/applied_migrations.json` update in same commit.
- IST throughout for date keys + cloud `date` columns + counter resets. Helpers: `lib/core/utils/ist_date.dart`, `supabase/functions/_shared/ist_date.ts`.
- SoT registry update for new writer/reader contracts: `docs/sot_registry.yaml`.
- Pre-commit hook MUST pass — no `--no-verify`.
- Cron-dispatched Edge Functions MUST use `_shared/cron_telemetry.ts` (adoption gate test exists).

##### 4.6 Feature-flag protocol for risky changes

When touching payment / sync / auth / AI prompt / plan generator:
1. Default new code path behind `kDebugMode` gate OR Hive flag OR RemoteConfig.
2. Old path preserved verbatim, reachable when gate closed.
3. Roll the gate after manual verification.
4. Delete the old path in the SAME batch that rolls the gate — that batch is
   already touching and re-testing this exact code, so the deletion is cheapest
   and safest there. If the founder schedules the roll for later, the old path
   is tracked on the OI board (or in `docs/ship_dark_pending_review.yaml`, which
   §4.12.4 already uses for exactly this shape), never left as an intention.
   Corrected 2026-08-17: this step read *"Once verified, delete old path in
   follow-up batch"* — a §4.2 violation sitting inside the process rules, found <!-- deu-quote: records what the step said before it was fixed -->
   when `check_no_deferral_euphemism.dart` was widened from staged-diff-only to
   a full sweep of CLAUDE.md and the skills. A diff-scoped gate can never see a
   violation older than itself.

##### 4.7 Naming conventions

Before introducing any new file / symbol / Hive key / cloud column / Edge Function name:
1. Read `docs/naming_conventions.md`.
2. Check the reserved-domain glossary.
3. If introducing a new domain term, append to the glossary.

##### 4.8 Subagent brief preamble + audit lens registry

- Every subagent investigation dispatch MUST prepend `docs/agent_brief_preamble.md` to the task-specific brief.
- When invoking review / audit work, specify which lenses from `docs/audit/LENS_REGISTRY.md` (54 canonical lenses, L1–L54) are in scope. Prevents "we just look at code" audit blind spot.


### Original text: §4.11

##### 4.11 Gates before refactor (NEW — extends §4.6 feature-flag protocol)

When a planned refactor touches a known bug class (writer/reader drift, restore completeness, telemetry, secret exposure, etc.):

1. The regression-detection gate script (`scripts/check_*.dart`) lives + is wired into pre-commit + CI **before** the first refactor commit lands.
2. Gate runs `--warn-only` for 24h to baseline current violations, then flips to hard-fail.
3. Each refactor commit can detect its own partial-state drift via the gate. No commit lands without the gate green.

See `feedback_gates_before_refactor.md`. This rule turns multi-day refactors into atomic-safe rolling commits.


### Original text: §5, §5.1, §6

#### 5. PER-BATCH MAINTENANCE PROTOCOL

> At the end of any batch that lands a commit, walk this checklist.
> "No update needed" is a valid answer — the agent MUST consider each row.
> Invoke `/update-docs` to walk it mechanically.
>
> **ENFORCED since 2026-08-25 by a `Stop` hook** (`scripts/batch_close_hook.dart`),
> because "the agent MUST consider each row" is an intention and intentions decay —
> this file says so itself at §4.13 point 6: *everything with a gate holds, everything
> on intention decays.* An audit that day found **four** rows unwalked in one
> three-part batch (skill tuning, feedback memory, the CLAUDE.md rows, and an
> unstated full-suite scope); none surfaced until founder asked directly.
> The three previously-wired hook events all fire BEFORE work, so nothing was
> watching the END of a batch — which is where §5 lives.
> It fires ONCE per HEAD (not per turn), only when HEAD has commits of this session
> that are not on main yet, and hands the checklist back with each row marked `[x]` / `[ ]` / `[?]`.
> **`[?]` means the hook could not determine it, NOT that it is fine** — several rows
> are unknowable to any script and exist to be ANSWERED, not assumed. What is enforced
> is that the rows are answered, not that they were done; the content stays
> self-attested, same trust model as rule 21's `presence_only:` and rule 24's ledger.
> Kill switch `.claude/.batch_close.disabled`; every error path exits 0. ⚠ Its state file `.claude/.batch_close_state` (and `.claude/.batch_close_sessions`) is ALSO listed in `retire_worktree_lib.dart`'s `regenerableIgnoredPaths` — it must be, or the hook silently makes every worktree it fires in permanently unretirable (diagnose `b4d7e9`, 2026-08-27; the same shape OI-128 fixed for test outputs). Any future tool that WRITES a gitignored file into a worktree owes that list an entry.

```
[ ] Diagnose-doc written + validated (every bug fix; rule §4.5)
[ ] Contract test added + green (every bug fix; rule §4.5)
[ ] SoT registry updated if writer/reader file:line changed
[ ] backups/applied_migrations.json updated if migration applied
[ ] Root CLAUDE.md: new non-negotiable invariant emerged? (rare)
[ ] Nested CLAUDE.md updated if feature contract changed
[ ] docs/architecture/<topic>.md updated if cross-cutting concept changed
[ ] feedback_*.md added/updated if user corrected a claim OR recurring class
[ ] project_*.md retrospective written (every shipped batch)
[ ] Agent memory index (the HARNESS `~/.claude/projects/<mangled>/memory/MEMORY.md` — NOT repo
    `memory/MEMORY.md`, a pointer stub since its mirror sat 3 months stale): a shipped batch's
    DEFAULT destination is a `MEMORY_ARCHIVED.md` line, NOT an index line. It earns an index
    line only for something not already on the OI board — and if it is, file the OI instead.
    The old row said only "MEMORY.md index updated": it mandated the WRITE and defined no
    removal, the same unclosed loop §4.13 point 6 closed for worktrees, and each of the last
    three consolidation passes then had to archive 4 shipped lines. Test any surviving
    `IN-FLIGHT` label with `git merge-base --is-ancestor <branch> main` — on 2026-08-11 one
    was still labelled in-flight the day after it merged. **No detector: one was built,
    ×2-reviewed and WITHDRAWN (OI-68/OI-69, 3 generations of parser scars) — don't re-propose.**
[ ] Worktree retired if merged + clean (incl. ignored) + nothing unpushed (§4.13 point 6):
      dart run scripts/retire_worktree.dart          # dry-run first, ALWAYS
    This row IS the trigger — point 6 is deliberately ungated, so nothing else fires it.
[ ] Context-artifact budget re-baselined if a tracked doc drifted (§7 row):
      dart run scripts/check_context_artifact_budget.dart        # then --record if intended
    THIS ROW IS THE TRIGGER, for the same reason the worktree row above is one.
    The gate's SOFT band is invisible locally — pre-commit.sh keeps every gate's
    output and prints it only for a FAILING gate (or a retry note), so a PASS-with-WARN prints nothing; CI shows it, but only
    on main/develop pushes and PRs, which most branches never get. Without this row
    the first thing anyone sees is the HARD band blocking every commit in the repo.
    ⚠ `--record` REFUSES over a hard breach unless you also pass `--force-record`
    — deliberately, so a breach cannot be blessed by pasting the command the
    failure message prints.
[ ] Skill self-evolution: does any .claude/skills/<topic>/SKILL.md need a new bug-class entry, red flag, or trigger phrase?
[ ] Runtime verified on device — app launched, went through core flow, observed expected state (NON-NEGOTIABLE).
[ ] After the merge: `dart run scripts/retire_worktree.dart --execute <slug>` in the primary (§4.13.6).
```

##### 5.1 Skill self-evolution

**GATED since 2026-08-25 for the code-review skill** by
`scripts/check_skill_tuning_history.dart`: a commit that ADDS
`docs/reviews/<x>.md` must carry a `## Tuning entry` section inside that file (A1, 2026-10-24; it used
to require an appended entry in `.claude/skills/code-review/tuning-history.md`, which every parallel
review PR edited at the same line and which therefore conflicted on 35 of 52 main syncs). That archive
is now FROZEN: a non-merge commit that adds a dated entry to it is blocked, a merge in progress is exempt.
Born from the omission that motivated it — a B-pass produced a 4-finding review
that day and nothing was appended, so the skill's own self-evolution loop was the
thing decaying. **Scope, so this is not read as wider than it is:** code-review
only. `/hermes-pass` writes to the same directory but keeps its own tuning
section, and wiring that needs its own decision. Everything below — a new
bug-class in ANY skill — remains unenforceable by script and is prompted by the
§5 Stop hook instead.

After a batch that surfaced a new bug-class, red flag, or anti-pattern:
1. Check whether an existing skill's "Bug classes" or "Red flags" table covers it. If not, add an entry.
2. New entry cites: bug ID + one-line trigger + regression test path.
3. Skill edits commit in the SAME commit as the discovering fix.
4. New skills added under `.claude/skills/<topic>/SKILL.md` when 3+ batches share a pattern.

---

#### 6. MULTI-TIER COVERAGE PROTOCOL

> Every bug fix verifies state across every system tier it touches.
> Validator: `scripts/validate_diagnose_doc.dart` requires `touched_layers_checked` YAML field.

##### The 12 tiers

| # | Tier | How to verify |
|---|---|---|
| 1 | Client code | Read code, run tests, `flutter analyze` |
| 2 | Hive (local state) | Contract test in `test/contracts/`, manual Hive inspection |
| 3 | Postgres schema | `information_schema.columns`, `pg_constraint`, `pg_indexes` |
| 4 | Postgres data | Audit query on affected table |
| 5 | Migrations applied | MCP `list_migrations` vs `backups/applied_migrations.json` |
| 6 | Edge Function code vs deploy | API `GET /functions/<slug>` returns version |
| 7 | Cron jobs | `cron.job_run_details` last 24h for non-2xx |
| 8 | RLS policies | `pg_policies` for affected table |
| 9 | Storage buckets + objects | `storage.buckets` + `storage.objects` queries |
| 10 | Secrets / API keys | Smoke test Edge Function; check Vault `service_role_key` |
| 11 | External services | Razorpay / OneSignal / Firebase dashboard check |
| 12 | Client → server contract | Trace one full user flow end-to-end |

##### touched_layers_checked YAML field

Every diagnose-doc lists tiers with status `verified` / `fixed_in_this_batch` / `not_applicable` / `deferred` + evidence. Validator requires field non-empty + at least one `verified` or `fixed_in_this_batch`.

Subagent investigation dispatches prepend the 12-tier checklist via `docs/agent_brief_preamble.md` (§4.8).

---


### Original text: §7 short rows (before the table was reduced to bare topic | path)

| Topic | Path / detail |
|---|---|
| Active workout, swap, edit log, train screen | `lib/features/train/CLAUDE.md`; by topic `lib/features/train/.claude/rules/<topic>.md` |
| Food logging, water, scan meal, AI breakdown | `lib/features/nutrition/CLAUDE.md`; by topic `lib/features/nutrition/.claude/rules/<topic>.md` |
| Home cards, weight log, streak, freeze | `lib/features/home/CLAUDE.md`; by topic `lib/features/home/.claude/rules/<topic>.md` |
| AI coach chat + tool dispatcher | `lib/features/ai_coach/CLAUDE.md`; by topic `lib/features/ai_coach/.claude/rules/<topic>.md` |
| Onboarding (stepped flow) | `lib/features/onboarding/CLAUDE.md` |
| Auth, session, cross-account guard | `lib/features/auth/CLAUDE.md` |
| Profile & settings | `lib/features/profile/CLAUDE.md`; by topic `lib/features/profile/.claude/rules/<topic>.md` |
| WriteServices, sync fan-out, Hive contracts | `lib/core/services/CLAUDE.md`; by topic `lib/core/services/.claude/rules/<topic>.md` |
| Plan generator V4 | `lib/shared/repositories/plan_engine/CLAUDE.md`; by topic `lib/shared/repositories/plan_engine/.claude/rules/<topic>.md` |
| Wardroom design system | `lib/shared/widgets/wardroom/CLAUDE.md` |
| Edge Function deploy + AI architecture | `supabase/functions/CLAUDE.md`; by topic `supabase/functions/.claude/rules/<topic>.md` |
| Migration apply protocol | `supabase/migrations/CLAUDE.md` |
| AI architecture (model matrix, tools, triggers, semantic retrieval) | `docs/architecture/ai.md` |
| Sync schedule, SoT rules, Hive field-name contracts, restore-completeness | `docs/architecture/sync.md` |
| Database schema (47 tables) | `docs/architecture/database.md` |
| Subscription gate pattern | `docs/architecture/subscription.md` |
| Payment flow + DPDP delete-account | `docs/architecture/payment.md` |
| Business rules (free/PRO matrix, calorie calc) | `docs/architecture/business-rules.md` |
| Functionality flow (intended-behaviour TEST CHARTER — every feature, numbered assertions) | `docs/architecture/functionality-flow.md` |
| Directory structure (annotated tree) | `docs/reference/directory-structure.md` |
| Exercise library reference | `docs/reference/exercise-library.md` |
| Food database reference | `docs/reference/food-database.md` |
| Common pitfalls (cross-domain) | `docs/playbook/common-pitfalls.md` |
| Bug history index | `docs/diagnoses/INDEX.md` (gitignored LOCAL BUILD, A2; `dart run scripts/build_local_indexes.dart --lenient`) |
| SoT registry (machine-readable) | `docs/sot_registry.yaml` |
| Naming conventions | `docs/naming_conventions.md` |
| Audit lens registry (54 lenses; L54 = context-artifact cost, added 2026-08-30) | `docs/audit/LENS_REGISTRY.md` |
| Audit closure ledger (per-quarter) | `docs/audit/<YYYY_MM_DD>_audit_closures.yaml` (Gate 40 validator + `feedback_closure_yaml_per_finding_discipline.md`) |
| Blast-radius registry (4 tiers: feature/account/platform/catastrophic) | `docs/blast_radius.yaml` + `scripts/blast_radius_from_diff.dart` + `scripts/check_blast_radius_coverage.dart` |
| ADR registry (architectural decisions, MADR-lite) | `docs/adr/` (auto-generated `INDEX.md`; `/adr` scaffolds) |
| Handbook (durable working rules, portable) | `docs/handbook/` (auto-generated `INDEX.md`; bug-classes / process / conventions / audit / testing) |
| Incident playbook (post-mortems) | `docs/incidents/` + `alerts/_thresholds.yaml` + `/incident` skill (Phase 1 placeholder thresholds — Phase 2 tuning 2026-06-03) |
| Code review skills (B-pass per-commit, E-pass end-of-batch) | `.claude/skills/code-review/SKILL.md` + `.claude/skills/hermes-pass/SKILL.md` + `docs/reviews/` |
| E2E sim-testing (live-web cross-surface verification: Claude-in-Chrome real pixels, temp-PRO + cleanup, AI-coach tool driving, shared-Gemini-quota pacing, off-live canonical-routing fallback) | `.claude/skills/e2e-sim-testing/SKILL.md` |
| Device-CI runner + 4 critical Patrol flows | `docs/operations/DEVICE_TESTING.md` + `scripts/run-device-tests.sh` |
| Cron registry | `docs/operations/CRON_REGISTRY.md` (Gate 31) |
| Secret inventory | `docs/operations/SECRET_INVENTORY.md` |
| Fresh clone onboarding | `docs/onboarding/FRESH_CLONE.md` |
| Subagent brief preamble | `docs/agent_brief_preamble.md` |
| End-of-batch maintenance skill | `/update-docs` (`.claude/skills/update-docs/SKILL.md`) |

