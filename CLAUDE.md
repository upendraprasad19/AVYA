# CLAUDE.md

Rules for Claude Code in this repository.

> **Scope:** every session and every subagent loads this file, so it holds only rules that bind everywhere, one short sentence each. Reasons, incidents and measurements, mostly: `docs/architecture/process-invariants-detail.md` (§4.3, 4.4, 4.10, 4.12, 4.13), `docs/architecture/hooks.md` (§0, §7), `docs/playbook/common-pitfalls.md` (§4.9). Per-feature rules: nested `lib/.../CLAUDE.md` and, by topic, `<folder>/.claude/rules/*.md`. Section and rule numbers are cited all over the repo: never renumber. No gate or test counts here (derive them).

---

## ⚠️ DISCIPLINE-FIRST (before ANY investigation, fix, or skill)

1. **Bug?** Load `docs/playbook/common-pitfalls.md`, `.claude/skills/debugging/SKILL.md` and §4.1. Name writers and readers by file:line before you name a cause.
2. **Fix?** Apply §4.2 to §4.5 before the first line of code.
3. **Skill?** Read its SKILL.md and the §4 rules it touches first; for copy or UI also the Wardroom brand soul (`lib/shared/widgets/wardroom/CLAUDE.md`).
4. No exceptions, for any action that touches code (extends §4.12). `scripts/discipline_hook.dart` prints a reminder; it does not replace loading the rules.

---

## 0. DEVELOPMENT COMMANDS

### Environment, run, build, test
Copy `.env.example` to `.env`. Values enter at BUILD time: **every `flutter run` / `flutter build` needs `--dart-define-from-file=.env`**, else auth crashes ("No host specified in URI"). Flavors: `dev`, `prod`.

```bash
flutter run --dart-define-from-file=.env --flavor dev -t lib/main.dart     # prod: --flavor prod
flutter run --dart-define-from-file=.env -d chrome                          # web, no flavor
flutter test test/x_test.dart         # targeted; VPS is UTC → prefix TZ=Asia/Kolkata (CI pins IST)
sh scripts/run_full_suite.sh          # a LOCAL full suite, one at a time per machine (§4.12.8)
flutter test --dart-define-from-file=.env integration_test/app_test.dart --flavor dev   # device
flutter analyze
```
`SUPABASE_URL=https://dedsavbjuwgarrhphgnl.supabase.co`; `RAZORPAY_KEY_ID=rzp_test_…` in dev. Release APK/AAB only via `/build-apk`. Gradle `-Xmx4G`, never 8G (silent out-of-memory; `android/hs_err_*.log`). Integration flows: `integration_test/flows/`. Providers are hand-written; for a new `@riverpod`: `dart run build_runner build --delete-conflicting-outputs`.

### Git hooks (FIVE) + CI — full text: `docs/architecture/hooks.md`
Install once per clone, from the PRIMARY worktree after `git fetch origin main && git merge --ff-only origin/main`: `sh scripts/setup-hooks.sh`. The installed hooks are read-only copies shared by every worktree: never chmod or delete one by hand; a `Permission denied` on one means that tree is old: update it. The installer refuses a tree behind or diverged from `origin/main` (overrides: hooks.md). Hooks find Dart through `scripts/_dart_bin.sh`, never a bare `dart`. `--no-verify` needs the founder's approval in chat (§4.3).
- **pre-commit**: every `scripts/check_*.dart` gate and the tracked indexes; no analyze, no tests (ADR-0018). `PRE_COMMIT_FULL=1` adds both; `PRE_COMMIT_LEGACY=1` = analyze + `test/contracts/`.
- **pre-push**: `flutter analyze --no-fatal-infos` ALWAYS (a `warning -` line aborts the push and git prints only `failed to push some refs`); then `scripts/contract_sweep.dart` (warn-only; skipped when every branch pushed to `origin` has an open PR into `main`/`develop`, so open the PR with the first commit); the full suite only at ≥`account` AND NOT on a branch push (every ref a `refs/heads/*` other than `main`/`develop`; CI on the PR is that gate, OI-275); `PRE_PUSH_FULL=1` forces it. A full suite in a hook refuses (exit 1) while another local one runs.
- **commit-msg** / **prepare-commit-msg**: enforce the `closes-diagnose:` / `closes-oi:` trailers, add `Blast-radius:`. **pre-merge-commit**: OI board integrity.
- **CI** (`.github/workflows/test.yml`) is the full-suite source of truth for `main`; it runs on `main`/`develop` pushes and PRs. On a PR the plan-generator sweeps run only when an input changed (`scripts/ci_sweep_scope_lib.dart`); a `main` push runs the unit tests and the sweeps, each unless its PR proved that part green on the same content (job `Already tested?`).
- **No hook runs this:** `deno check --node-modules-dir=none supabase/functions/<fn>/index.ts` on every Edge Function you touch, BEFORE the commit.

### Edge Functions — host-shell deploy (nested `_shared/tools/...` or payloads >100KB)
```bash
node .claude/emit_payload.js <fn> --auto --functions-dir <worktree>/supabase/functions
node .claude/deploy_via_api.js dedsavbjuwgarrhphgnl <fn> .claude/_payload_<fn>.json <verify_jwt>
```
**Token:** on the VPS only `<primary repo>/.supabase/supabase access token.txt` works (`.claude/token_path.js` picks it). The file under `<primary repo>/supabase/.supabase/` is REVOKED: never use or debug it. A 401 on the good file means it expired: regenerate it (dashboard, myfitnessjourney1988@gmail.com) into the same path or pass `--token-file`. Shared imports are `from "../_shared/..."`, never `./_shared/`. Never use the MCP `deploy_edge_function` for the AI coach bundle, never the `supabase` CLI (wrong account, §2a). Protocol: `.claude/skills/edge-function-deploy-rollback/SKILL.md`.

---

## 1. PROJECT IDENTITY

**App:** ICANBEFITTER — fitness and nutrition for young professionals (22-35) in India. **Model:** freemium, ₹349/month or ₹2,999/year PRO. **Architecture:** offline-first — Hive primary; Supabase = backup + AI + community. **Launch status (founder, 2026-10-17):** in no store yet; every existing account is a TESTING account, so migration or re-consent of existing users is no real-user risk until the Play/App Store launch. Never ask the founder to choose an existing-user path before launch; park it `upstream_blocked` with `reopen_when: store launch` (on the OI board: prose in "Blocked on", Status stays OPEN). **The GitHub repo is PUBLIC (founder, 2026-12-24, until just before launch):** no NEW address of a real person and no detail of an unfixed weakness in a tracked file (a private draft security advisory holds it).

---

## 2. TECH STACK

| Layer | Technology |
|---|---|
| Frontend | Flutter (Android + Web → iOS later) |
| State Management | Riverpod |
| Local Storage | Hive (offline-first, primary for all reads/writes) |
| Auth | Supabase Auth (Email + Google OAuth). Phone OTP is NOT live: off on the project, UI behind `_kEnablePhoneEnlist = false` (AUTH-04) |
| Database | Supabase Postgres (47 tables — backup + AI + community) |
| Storage | Supabase Storage (exercise images, progress photos: free 1 per IST week, PRO unlimited, server-enforced) |
| AI Coach (all tiers) | Edge Function `ai-proxy` → `gemini-3.1-flash-lite` (fallback `gemini-3.5-flash-lite`). Free 7 messages/day, PRO 20/day, NOT unlimited; ALL AI of a free user ends 4 weeks after the plan starts (`_shared/ai_access.ts`, founder 2026-12-30); caps in `_shared/ai_limits.ts` |
| Food AI / Weekly report | Gemini 3.1 Flash Lite; the PRO-only weekly report with thinking on. One constant per tier in `supabase/functions/_shared/gemini.ts` |
| Plan Generator | Dart (local, queries Hive exercise_library, zero API cost) |
| Payments | Web: Razorpay (WebView → webhook → Supabase → poll → Hive). Android (ADR-0022): `--dart-define=ANDROID_PURCHASE_MODE` decides whether any purchase UI exists (release without it = `none`: no price, no purchase button); `play_billing` = Play Billing via RevenueCat (`docs/architecture/payment.md`) |
| Health | Google Fit / Health Connect / Samsung Health |

---

## 2a. SUPABASE PROJECT — CONFIRMED IDENTITY

> ⚠️ TWO projects exist on this account. ALWAYS `dedsavbjuwgarrhphgnl` (myfitnessjourney1988@gmail.com's Project, ap-southeast-1). **Confirm project_id before ANY Supabase operation.** NEVER touch `krcrkntuwutvnmdnkfqf` ("icanbefitter", the blog, a different app).

- **myfitnessjourney1988@gmail.com** (org `hwwukmntixflgbxkwavm`): fitness app + blog, **MCP only**.
- **Upendra's personal account** (org `dsvxqvpitnpumftnsnwe`): `tjjmtscmwzvlzpbvgtbv`, `zvwepplqqflhgubwalee`, **CLI only**: `supabase secrets set` does NOT reach the fitness project; use MCP or the Dashboard.
- Secrets live in the dashboard, never in git: `ONESIGNAL_REST_API_KEY`, `GEMINI_API_KEY`, `CEREBRAS_API_KEY_1..3`, `RAZORPAY_KEY_SECRET`. `ONESIGNAL_APP_ID=fd37a411-121e-4022-9929-2af68c2371f5`. Firebase project AVYA (Sender ID `194342788570`), `android/app/google-services.json` present.

---

## 3. SCREENS (5 Tabs)

Home (dashboard: streak, calendar, today's workout, nutrition, weight, PRs) · Train (phase plan, active workout, swap, templates, hold week) · Nutrition (BMR/TDEE, food log with AI + scan, search, saved meals, water, diet plan + PDF) · AI Coach (chat; media upload PRO) · Profile (bio stats, goal, health sync, reports, subscription).

---

## 4. PROCESS INVARIANTS (NON-NEGOTIABLE)

> They bind every interaction and every subagent; hooks gate them; a violation is P0.

### 4.1 Observation / bugfix workflow

- APK observations: WAIT for all → brainstorm → propose → user reviews → plan → execute. Never fix by reflex.
- NAME writer(s) + reader(s) by file:line BEFORE proposing a fix. Writer/reader drift is the default suspect.
- Every fix lands with a regression test in `test/contracts/` and a diagnose-doc.

### 4.1.5 Bug-history lookup (BEFORE proposing root cause)

1. Grep `docs/diagnoses/INDEX.md` for the symptom, concept and files (absent or stale → `dart run scripts/build_local_indexes.dart --lenient`; no Dart → `grep -ril <term> docs/diagnoses/`); read every match; check `feedback_*.md`.
2. Recurrence: cite it in `related_bugs:` + `recurrence:` and apply the known-good fix. Not one: say so.
3. A batch that changes what a stored value MEANS greps `test/` AND `supabase/functions/` for it before coding, not just `lib/`.

### 4.2 No-deferrals

- Fix ALL bugs of a batch in the batch. No "lower priority", no "context tight" / "responsible handoff": context management is the agent's job. <!-- deu-quote: enumerates the banned phrases -->
- **The ban is on the meaning, not the words:** `dedicated batch`, `test-maintenance batch`, `cleanup batch`, `next-batch baseline`, `follow-up batch` are the same violation. A menu in which every option ratifies a deferral is malformed: redesign it. <!-- deu-quote: §4.2 enumerating the banned re-wraps it forbids -->
- **closed == N:** a batch of ≥4 findings/units, or an audit, produces `docs/audit/<batch>.closure.yaml`: every entry has `terminal_state:` ∈ {`closed_in_commit`, `upstream_blocked`, `blocked_on_user`, `verified_clean`}, no `deferred:` key (Gate 40, `scripts/validate_audit_closure.dart`). Smaller batches: per-fix diagnose-docs + a todo list.

### 4.3 Build / commit / push gates

- Never commit or push unless asked ("commit", "push", "ship" count; "continue" does NOT). **Except review CI (§4.12.8):** commit on the session's feature branch, open its PR, push it; never `main`/`develop`, never a merge.
- Never build an APK unless asked; `/build-apk` only, from `main` ONLY (`--from-green` on a CI-green pushed `main`).
- **Batch commits; push once per logical batch** (review-CI pushes exempt). Slices of ONE feature with no standalone value share ONE push/CI/APK cycle; split only for a separable defect or an explicit founder call.
- **Commit and push only via `scripts/safe_commit.sh "<msg>"` (ONE argument, no flags: a flag becomes the message) and `scripts/safe_push.sh [remote] [branch] [extra]`**; a hook blocks the raw commands (escape: `ALLOW_RAW_GIT=1`). `--no-verify`: founder approval in chat, then `FOUNDER_APPROVED_NO_VERIFY=1`. Never pipe either script. Sole exemptions: the ref-create pushes of `scripts/mint_oi.sh` and `scripts/mint_migration.sh`.
- `safe_push.sh` exits `0` LANDED / `1` FAILED / `2` UNVERIFIED; landed ≠ CI green. Read `.safe_push_result` only via `scripts/push_result_lib.dart` (absent or unparseable = UNVERIFIED, never failed).
- Never run the full `flutter test` by hand: CI is its source (`land_pr --ci-only`, §4.12.8); a local one only via `sh scripts/run_full_suite.sh`, in the background. Targeted tests in dev.
- **Land your branch's PR with `sh scripts/land_pr.sh <pr>`** from its own worktree (sync, push, CI wait, record replay, merge; calling it is the ask to push and merge; `--ci-only` never merges). **Merge only via `sh scripts/safe_pr_merge.sh <pr>`**, which land_pr calls: `main` has NO required status checks, so this wrapper (refuses unless every job in `requiredSuccessJobs`, `scripts/safe_pr_merge_lib.dart`, is green on the head commit) is what makes a merge depend on CI. Never raw `gh pr merge`.
- **Code review starts itself:** a batch at ≥`account` that touches code, schema or Edge Functions runs `/code-review` (B-pass) BEFORE the merge, unasked. Docs/process-only changes get a self-consistency review. **Exception (OI-275 B2):** a merge that only bumps the version (`pubspec.yaml` + `app_constants.dart`, nothing else, decided by content) needs neither record nor B-pass.
- **A live prod apply needs its own go:** `apply_migration` / Edge Function deploy needs per-action authorization even under an approved plan. A classifier block there is CORRECT: get the ok, never work around it.

### 4.4 The coding rules (26 — NON-NEGOTIABLE)

1. **Hive-first for ALL reads/writes.** Never block UI on Supabase; its writes are background/async.
2. **Riverpod only** for state management. No `setState` for shared state.
3. **Hive boxes:** register ALL adapters in `main.dart`, open ALL boxes before `runApp()`.
4. **Repository pattern** for all data access. Widgets never call Supabase or Hive directly.
5. **subscription.gate()** for ALL PRO features. Never inline `isPro` checks in widgets.
6. **Phase 1 is ALWAYS free.** Never gate it.
7. **PaywallSheet** is the ONLY paywall UI.
8. **Plan generator = local Dart** over the Hive exerciseBox. It never calls an API.
9. **Never expose API keys client-side.** All AI calls go through Edge Functions. An EF authenticates with `createClient(SUPABASE_URL, SERVICE_ROLE).auth.getUser(token)`, NEVER the user JWT as supabaseKey; verify a `verify_jwt=true` EF with a REAL user token. Client calls go through `SupabaseService.callFunction` / `ensureFreshToken()`.
10. **DM Sans everywhere.** No system fonts. Through `AppTypography`; the font files are in the app (`assets/fonts/`).
11. **Wardroom palette** (Campaign Gold `#D4B270`), not Electric Cyan, not the old green `#00e5a0`. Source of truth: `lib/shared/widgets/wardroom/CLAUDE.md`.
12. **Dark theme only:** `#02070F` (bg) > `#06101F` (card) > `#0E1E30` (input).
13. **Every screen handles** loading (skeleton), error (retry) and empty.
14. **Never modify `plan_generator.dart`** without explicit instruction.
15. **Imports:** relative within features; `package:` for shared/ and core/.
16. **EF SSRF:** never fetch a user-supplied URL server-side; allowlist the Supabase Storage prefix and assert the user scope of the path (OI-28).
17. **Release errors:** detail only under `kDebugMode`, generic in release.
18. **EF input limits:** message 5K + snapshot 10K, server-side, on ALL AI endpoints.
19. **Server-side subscription check:** `phases_2_to_12`, `ai_coach_unlimited`, `progress_photos` MUST call `verifyFromServer()` in `gate()`.
20. **No deferred test failures.** A failing test on `main` is P0; "pre-existing failure" is banned. The blocking gates are the PR's CI, pre-push on a `main`/`develop` push and CI on `main` (§0). A sweep red on `main` after a PR whose `sweeps:` line said skipped is a scope miss: its fix declares the missed input in `scripts/ci_sweep_scope_lib.dart`. Never `--no-verify` around any of them.
21. **A regression test for every fix:** it FAILS without the fix and PASSES with it; cite its path in the commit. A source-grep test proves PRESENCE only: every SoT registry entry also carries a `behavioral_test_path:` or `presence_only: true` with a reason (Gate 42). **MUTATE IT AND RUN IT:** when the only NEW protection is a test of this batch, break the fix once and see the test go red; the diagnose-doc says what was broken and how many tests reddened. Confirm the break APPLIED; a compile error is not a proof; a break that reddens NOTHING proves no coverage (a `catch` can absorb it: extract the guard into a pure function); check the FIXTURE against real history. **More than 5 breaks: run them on GitHub** while the repo is public, `sh scripts/remote_mutants.sh <spec.json>` on the pushed branch (`docs/architecture/hooks.md`); later in a copy of your own.
22. **A diagnose-doc for every bug fix.** A commit on `main` matching `^(fix|bug|regression)(\([^)]*\))?:` cites `docs/diagnoses/<date>-<slug>-<id>.md` via `closes-diagnose: <bug-id>`; `dart run scripts/validate_diagnose_doc.dart <path>` must pass. S-tier fixes (§4.12.6) use the slim template (`tier: s_fix`: symptom, writer+reader file:line, existing code checked, fix, test path); a recurrence-class bug takes the FULL one at any tier.
23. **No stopping mid-batch.** Run a multi-task instruction to completion. Valid stops: batch done / BLOCKED on a user-only action / a new interrupting instruction. Never "context tight", "responsible handoff", "fresh session pickup". A NEW pattern always gets a memory file, a NEW invariant a CLAUDE.md line, a fix its diagnose-doc (rule 22). <!-- deu-quote: rule 23 enumerating the banned stopping excuses -->
24. **Every NEW `check_*.dart` gate ships mutation-proven:** the same commit adds a test that FAILS when the gate is neutered and a `mutation_proven: true` entry in `docs/audit/gate_test_ledger.yaml` (`test_path:` + `evidence:`; the `grandfathered:` list is closed). A new gate takes NO number (its filename is its identity).
25. **Coach and app use one rule.** A coach tool, text or server function that states a number or rule the app shows uses the app's rule: a `_shared/` port that its own code imports, pinned by a fixture that a Deno test of the port and a Dart test of the app's code both read, never a second copy. A difference is a defect, filed as an OI (or an `own:` row: a number only the server states, or a difference it cannot close, with the reason). Every tool and function directory has rows in `docs/architecture/coach-one-rule.md` (`pinned`, `test:`, `OI-<n>`, `own:`, `none:`; coach prose is never `pinned`).
26. **Reuse before you write.** Before writing any widget, helper, service or rule, search for an existing one; reuse or extend it, and create new only if none fits. Every plan (a section) and every diagnose-doc (`existing_code_checked:`) says what was searched, what is reused and why anything new is needed; the plan reviewers verify it. UI pieces: the catalogue in `lib/shared/widgets/wardroom/CLAUDE.md`, which every new shared piece joins in the same commit.

### 4.5 Discipline gates per fix

- The diagnose-doc carries `touched_layers_checked` (§6).
- A migration apply updates `backups/applied_migrations.json` in the same commit.
- IST for date keys, cloud `date` columns and counter resets (`lib/core/utils/ist_date.dart`, `supabase/functions/_shared/ist_date.ts`).
- A new writer/reader contract updates `docs/sot_registry.yaml`.
- Cron-dispatched Edge Functions use `_shared/cron_telemetry.ts`.

### 4.6 Feature-flag protocol for risky changes

Payment, sync, auth, AI prompt, plan generator: (1) the new path sits behind `kDebugMode`, a Hive flag or RemoteConfig; (2) the old path stays verbatim and reachable; (3) roll the gate after manual verification; (4) delete the old path in the SAME batch that rolls the gate. If the founder schedules the roll for later, track it on the OI board or in `docs/ship_dark_pending_review.yaml`, never as an intention.

### 4.7 Naming conventions

Before a new file, symbol, Hive key, cloud column or Edge Function name: read `docs/naming_conventions.md`, check its reserved-domain glossary, and add a new domain term to it.

### 4.8 Subagent brief preamble + audit lens registry

- Every subagent investigation brief starts with `docs/agent_brief_preamble.md`.
- Review and audit work names its lenses from `docs/audit/LENS_REGISTRY.md` (L1–L54).

### 4.10 Tech-debt audit cadence

Run the 6-category audit (`tech-debt-audit` skill) each quarter AND after any 3+-batch landing. Output `docs/audit/<YYYY_MM_DD>_audit_closures.yaml`; per entry: `closed_in_commit` → `commit:` + (`verification:`|`notes:`) · `upstream_blocked` → `blocker:` + `reopen_when:` · `blocked_on_user` → `reason:` · `verified_clean` → `evidence:`|`notes:`. Gate 40 runs on EVERY commit: create the ledger only when every finding is terminal, and count `closed_count:` from the entries.

### 4.11 Gates before refactor

A refactor that touches a known bug class: (1) its detection gate is wired into pre-commit + CI BEFORE the first refactor commit; (2) it runs `--warn-only` for 24h, then hard-fails; (3) no commit lands without it green.

### 4.12 Plan review ×2 + discipline-before-skill

1. **Every implementation plan is reviewed TWICE before execution** by context-blind reviewers who check every claim against code + live state; #2 reads the text AFTER #1. If reviews keep finding new material issues the unit is too large: split it and ship the smallest converged piece.
2. **Discipline comes BEFORE every skill invocation.**
3. **The record** `docs/plan-reviews/<branch>.md` (`review_rounds: ≥2`, `ground_truth_verified: true`, `existing_code_checked: true`, `verdict: converged`; `bpass: accepted` ≥platform; `hermes: accepted` catastrophic) is enforced in CI at the merge to `main` (`scripts/check_plan_review_record_exists.dart`). **Catastrophic:** the code review and the Hermes report each carry `reviewed_commit: <full sha>`; after it only feature-tier records and clean merges of main may follow, else every merge script refuses (`scripts/review_binding_lib.dart`).
4. **Ship-dark:** a platform/account change behind a kill-switch, default OFF, with a behavioral test that OFF is byte-identical, gets 1 round at build time (`tier: ship_dark_build` + `review_rounds: 1`, accepted only with this tier; `bpass: accepted` still ≥platform). The commit that flips the default or removes the switch needs the full ×2. Log each flag in `docs/ship_dark_pending_review.yaml`; remove it only when its flip-on record shows the full ×2 + `bpass: accepted`.
5. **Run the local gate loop BEFORE a review round that has a draft diff** (not for a prose plan without code).
6. **Tiers.** **S** = ONLY `lib/features/{home,train,nutrition,profile}/**`, ≤2 product files (tests + diagnose-doc excluded), whole diff <100 lines, no recurrence-class bug ⇒ no plan review, no B-pass; analyze `lib/` + targeted tests + slim diagnose-doc. **M** = everything else (auth/ai_coach UI included) ⇒ the full pipeline; its reviewer briefs declare compile-class findings out of scope. **L** = payment/auth/sync/schema/EF/plan-engine/CLAUDE.md ⇒ the full pipeline. Self-attested; a gate failure, a seam symbol or diff growth makes an S an M; the merge still demands the record at ≥account. Escapes: `docs/audit/s_tier_escapes.yaml`; a P0/P2 that escapes an S-fix triggers ONE evidence-based tightening. An all-mechanical round closes with `mechanical_only: true`.
7. **Execution mode is written into the plan at the START:** subagent-driven (one worktree per unit; the coordinator cherry-picks and alone writes shared files) or inline; never switched mid-batch. The coordinator re-verifies one break per unit.
8. **The full gate loop before a reviewer is dispatched:** `flutter analyze --no-fatal-infos` on the WHOLE project, the pre-commit gates, and the full suite from **CI**: commit the draft, open the PR (not a draft), `sh scripts/land_pr.sh <pr> --ci-only` in the background, dispatch ONLY on `result: ci-green` (its `sweeps:` line says whether the plan-generator sweeps ran). Catastrophic tier too, once `git config branch.<name>.reviewFirst false` says the change fixes no open security weakness; `true` = it does: `sh scripts/run_full_suite.sh`, staged review, then commit (ask the founder when unsure). Never a hand-picked subset.

These bind the planning, `/code-review`, `/hermes-pass` and brainstorming flows.

### 4.13 One worktree per session (NON-NEGOTIABLE)

1. **Every session that edits works in its OWN worktree:** `sh scripts/new-worktree.sh <slug>` (copies `.env`), then `cd .claude/worktrees/<slug>`.
2. **The shared main folder is INTEGRATION-ONLY:** reads, merges, `git push`, `/build-apk`, `sh scripts/setup-hooks.sh`, worktree retirement. Prefer `sh scripts/safe_merge.sh <branch>` over a raw merge; bring a feature branch up to date with `sh scripts/sync_with_main.sh` (it commits only with `--commit` and only a merge it started; a conflicted one is concluded through `scripts/safe_commit.sh`; never pipe it).
3. `scripts/check_commit_from_worktree.dart` BLOCKS a commit made in the main folder (exempt: merge/cherry-pick/revert, linked worktrees, CI, `ALLOW_MAIN_COMMIT=1`).
4. SessionStart warns when a session starts in the main folder.
5. Even a solo session uses a worktree.
6. **Retire** a worktree with `dart run scripts/retire_worktree.dart <slug>` (dry-run), then `--execute <slug>`, from the PRIMARY. It must be merged, without tracked changes, without ignored files that cannot be regenerated, and pushed; a failing leg ⇒ report and LEAVE ALONE, never `--force`. It deletes the local branch with `-d`, never `-D`, never a remote branch. Always name the slug; never `--all`. Protected names and refusals: hooks.md.
7. **`core.worktree` must never be set** (gated).
8. **Retirement is AUTONOMOUS** once THIS session's branch is merged to `main` and CI-green: do it and report it, never ask. ONLY the worktree this session just finished: other sessions' KEEP/ORPHAN entries are LEFT ALONE, and a failing leg is still stop-and-report. First `ExitWorktree({action: "keep"})` (never `"remove"`) and, on `[branch not merged]`, `git fetch origin main && git merge --ff-only origin/main`.

### 4.9 Common process pitfalls

Full rows (incident, measurements, second-order traps): `docs/playbook/common-pitfalls.md` → "Full incident detail for CLAUDE.md §4.9 rows" (grep a key phrase).

| Pitfall | How to avoid |
|---|---|
| A `postmaster` GUC (`cron.log_run`) cannot be flipped by a migration | `select context from pg_settings where name=…` first; it needs a restart |
| `idx_scan=0` says nothing about FK-support use | Check `pg_constraint` for a same-column FK before dropping |
| `flutter build apk` dies: `JAVA_HOME is not set` | JDK 21 (not 17); export `JAVA_HOME` |
| `safe_commit.sh` was given a flag, and the flag became the message | `git log -1 --format=%s`; repair with `git reset --soft HEAD~1` |
| Audit surveys report false findings | Read the cited file:line AND the live `information_schema` first |
| `/tmp` is two different directories on Windows | Use the session scratchpad by absolute path |
| A test that imports `google_fonts` itself and mocks `path_provider` fails loudly | The app does not use the package (OI-773); drop the import |
| Real disk I/O awaited inside `testWidgets` hangs | `await tester.runAsync(...)` or `setUpAll` |
| Moving code or prose breaks source-grep contracts elsewhere | `grep -rn "<old-literal>" test/` before any move or rename; REPOINT, never loosen |
| `flutter analyze <FILE>` is CLEAN on a library with `part` files that does not compile | `flutter analyze lib/` |
| A new test that spawns processes is green targeted, red in the full suite | File-level `@Timeout` + `library;`, a shorter timeout per call, no per-test override |
| `blast_radius_from_diff.dart` FAILS OPEN on a path that does not exist yet | Write the file, classify it, delete it |
| Repairing an ENFORCEMENT breaks tests that relied on it not enforcing | Grep tests of the path; fix the ASSERTION, not the cap |
| A new behavioural test that is green proves nothing by itself | Run it against the code it REPLACES |
| A Postgres function's body is the LAST `CREATE OR REPLACE`, not the first | `test/helpers/migration_cap_reader.dart` or `pg_get_functiondef`. New migration number: `sh scripts/mint_migration.sh <slug>` reserves one, `--next` only shows it; never `ls`; to READ the list match `^[0-9]{3}[a-z]?_`, never a numeric sort |
| A filter added for READABILITY narrows what a check looks at | State the widest input set; read the COUNT, not the colour |
| Test files named by a shorthand in a plan | Every `_writer_to_reader_test.dart` name equals the registry `concept:` |
| A migration's own "post-apply verification" can be a live write | Wrap it in `BEGIN; … ROLLBACK;` |
| `&` on a command the tool already runs in the background | Never add it; plain `>` to a real path |
| Invisible characters (U+2028, U+0085, ESC) in a source file | Build them from char codes, even in comments |
| `[branch not merged]` after a GitHub merge | The primary's `main` is behind: §4.13.8 |
| Two branches add the same number to a self-numbered file | After the merge: `grep -oE "^### [0-9]+\.[0-9]+" <file> \| sort \| uniq -d` |
| A Claude Code hook with a relative path silently does not run after a `cd` | The root-resolving template in `docs/architecture/hooks.md`; a guard that "did not fire" may never have STARTED |

---

## 5. PER-BATCH MAINTENANCE PROTOCOL

> At the end of a batch that lands a commit, answer every row ("no update needed" is valid). `/update-docs` walks it; a `Stop` hook (`scripts/batch_close_hook.dart`) asks once per HEAD with commits of this session that are not on `main` yet: `[?]` means undetermined, NOT fine. Kill switch: `.claude/.batch_close.disabled`. A tool that writes a gitignored file into a worktree owes `retire_worktree_lib.dart`'s `regenerableIgnoredPaths` an entry.

```
[ ] Diagnose-doc written + validated, contract test green (every bug fix)
[ ] SoT registry updated if a writer/reader file:line changed
[ ] backups/applied_migrations.json updated if a migration was applied
[ ] Root CLAUDE.md: a new non-negotiable invariant? (rare)
[ ] Nested CLAUDE.md / docs/architecture/<topic>.md updated if a contract or concept changed
[ ] Catalogue line added in lib/shared/widgets/wardroom/CLAUDE.md for every new shared piece (rule 26)
[ ] feedback_*.md added/updated on a user correction OR a recurring class
[ ] project_*.md retrospective (every shipped batch); a shipped batch goes to MEMORY_ARCHIVED.md of
    the HARNESS memory (~/.claude/projects/<mangled>/memory/, NOT repo memory/), not to its index
[ ] Worktree retired (§4.13.6, §4.13.8): this row IS the trigger
[ ] Context-artifact budget: dart run scripts/check_context_artifact_budget.dart, then --record if the
    growth is intended (--force-record over a hard breach): this row IS the trigger
[ ] docs/audit/open_issues.md has 0 CLOSED entries (move them to closed_issues.md)
[ ] Skill self-evolution (§5.1)
[ ] Runtime verified on a device: app launched, core flow, expected state seen (NON-NEGOTIABLE)
```

### 5.1 Skill self-evolution

A batch that surfaced a new bug-class, red flag or anti-pattern adds it to the matching skill's table (bug ID, one-line trigger, regression test path) in the SAME commit as the fix; a new skill when 3+ batches share a pattern. **Gated for code-review** (`scripts/check_skill_tuning_history.dart`): a commit that ADDS `docs/reviews/<x>.md` carries a dated `## Tuning entry` INSIDE that file; the old `tuning-history.md` is FROZEN (adding an entry is blocked). To read a block message again, run that script on the staged state: pre-commit prints only the first 8 failing gates.

---

## 6. MULTI-TIER COVERAGE PROTOCOL

> Every bug fix verifies every tier it touches. `scripts/validate_diagnose_doc.dart` requires `touched_layers_checked`: per tier a status `verified` / `fixed_in_this_batch` / `not_applicable` / `deferred` + evidence, at least one of the first two.

| # | Tier | How to verify |
|---|---|---|
| 1 | Client code | Read it, run tests, `flutter analyze` |
| 2 | Hive (local state) | Contract test in `test/contracts/`, manual inspection |
| 3 | Postgres schema | `information_schema.columns`, `pg_constraint`, `pg_indexes` |
| 4 | Postgres data | Audit query on the table |
| 5 | Migrations applied | MCP `list_migrations` vs `backups/applied_migrations.json` |
| 6 | Edge Function code vs deploy | API `GET /functions/<slug>` returns the version |
| 7 | Cron jobs | `cron.job_run_details` last 24h for non-2xx |
| 8 | RLS policies | `pg_policies` of the table |
| 9 | Storage buckets + objects | `storage.buckets` + `storage.objects` |
| 10 | Secrets / API keys | Smoke test the function; Vault `service_role_key` |
| 11 | External services | Razorpay / OneSignal / Firebase dashboard |
| 12 | Client → server contract | Trace one full user flow end-to-end |

---

## 7. WHERE TO FIND DETAILED RULES

| Topic | Path |
|---|---|
| Train / nutrition / home / ai_coach / onboarding / auth / profile | `lib/features/<feature>/CLAUDE.md` |
| WriteServices, sync fan-out, Hive contracts | `lib/core/services/CLAUDE.md`; its rules by topic: `lib/core/services/.claude/rules/<topic>.md`, loaded by the code file you open |
| Plan generator V4; Wardroom design system | `lib/shared/repositories/plan_engine/CLAUDE.md`; `lib/shared/widgets/wardroom/CLAUDE.md` |
| Edge Functions + AI architecture; migrations | `supabase/functions/CLAUDE.md`; `supabase/migrations/CLAUDE.md` |
| AI / sync / database / subscription / payment / business rules / test charter | `docs/architecture/{ai,sync,database,subscription,payment,business-rules,functionality-flow}.md` |
| Overflow of this file and the nested ones | `docs/architecture/{process-invariants-detail,hooks,functions-detail,train-detail,auth-detail,services-detail,ai-coach-detail,plan-engine-detail,migrations-detail}.md` |
| Directory tree; exercise library; food database | `docs/reference/{directory-structure,exercise-library,food-database}.md` |
| Pitfalls; bug history (local build); SoT registry; names | `docs/playbook/common-pitfalls.md`; `docs/diagnoses/INDEX.md`; `docs/sot_registry.yaml`; `docs/naming_conventions.md` |
| Live schema columns | `backups/live_schema_columns.json`: regenerate in the SAME commit as a column-changing migration (`check_schema_column_refs.dart`) |
| Audit lenses / closure ledgers | `docs/audit/LENS_REGISTRY.md`, `docs/audit/<YYYY_MM_DD>_audit_closures.yaml` |
| **Open issues: READ THE INDEX FIRST** | `docs/audit/OPEN_INDEX.md` (gitignored local build: `Read` or plain `grep` it, never `git grep`; absent or stale → `dart run scripts/build_local_indexes.dart --lenient`, no Dart → `grep -n '^## OI-' docs/audit/open_issues.md`) → `docs/audit/open_issues.md` at the cited line, which must start with `## OI-N —`; history `docs/audit/closed_issues.md`; numbers ONLY from `scripts/mint_oi.sh` |
| Blast radius; ADRs; handbook; incidents | `docs/blast_radius.yaml`, `docs/adr/`, `docs/handbook/`, `docs/incidents/` |
| Review / debug / e2e skills | `.claude/skills/{code-review,hermes-pass,debugging,e2e-sim-testing}/SKILL.md`, `debugging/bug-classes.md`, `docs/reviews/` |
| Device CI, cron, secrets, fresh clone | `docs/operations/{DEVICE_TESTING,CRON_REGISTRY,SECRET_INVENTORY}.md`, `docs/onboarding/FRESH_CLONE.md` |
| Subagent preamble; end-of-batch skill | `docs/agent_brief_preamble.md`; `/update-docs` |
| Harness hooks | `scripts/{discipline_hook,batch_close_hook,memory_write_guard_hook}.dart` |
| Gates and their tests | `docs/audit/GATE_INDEX.md` (generated), `docs/audit/gate_test_ledger.yaml` |
| Landing, syncing, breaking on GitHub, minting numbers, worktrees | `docs/architecture/hooks.md`: `land_pr.sh`, `sync_with_main.sh`, `remote_mutants.sh`, `mint_oi.sh`, `mint_migration.sh`, `retire_worktree.dart` (all in `scripts/`) |
| Coach and app one rule (rule 25) | `docs/architecture/coach-one-rule.md`, `test/contracts/coach_one_rule_registry_test.dart` |
