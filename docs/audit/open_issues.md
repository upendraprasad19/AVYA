# Open Issues — class-level audit follow-ups

Evergreen task board. Every gap surfaced by any audit / observation /
diagnose pass that hasn't yet been closed by a shipped commit lives here.

## How this file is used

- **Append-only at the bottom.** Never re-number a closed issue; the OI
  number is its permanent identifier (referenced from diagnose-docs +
  commit messages).
- **Numbers are ALLOCATED, never eyeballed (2026-09-12).** File a new issue with
  `sh scripts/mint_oi.sh "<title>"` — it reserves the next free number as the
  remote branch `oi/N` (an atomic create on GitHub, so two sessions cannot both
  get N, laptop or cloud) and appends the stub. An UNRESERVED number FAILS the
  commit (`check_oi_numbering_unique.dart`, Check C) at pre-commit and at
  pre-merge-commit — adopting an orphan reservation by hand is fine. Run it in
  YOUR worktree (§4.13) — it edits this file. A number filed before the
  allocator existed: `sh scripts/mint_oi.sh --reserve N "<title>"`. Never mint
  offline — the script refuses, by design. The cloud never prunes (no `gh`);
  the next laptop mint prunes for it. Spec:
  `docs/superpowers/specs/2026-09-12-oi-allocator-design.md`.
- **Status transitions:**
  - `OPEN` — identified, not started
  - `IN_PROGRESS` — being worked this session
  - `CLOSED` — shipped, with hex diagnose-doc ID + commit SHA
- **One section per issue.** Status line first so a quick scroll surfaces
  open work without reading prose.
- **Cross-reference both directions:** every diagnose-doc that closes an
  commit that closes one cites `closes-oi: OI-NN` in the message body —
  **enforced** since 2026-07-29 by `scripts/check_closes_oi_cited.dart`, wired
  into `scripts/commit-msg.sh`. It fires only when a `**Status**:` line actually
  moves OPEN → CLOSED, so ordinary commits pay nothing.
  (The old companion rule — a `oi_closed: OI-NN` field in diagnose-doc
  frontmatter — is **dropped**. It reached 2 diagnose-docs in 74 issues and no
  script ever read it. The board already records each closing commit's SHA, so
  OI→commit traceability survives; the gate above supplies the commit→OI
  direction. A third documented-but-unenforced convention is worse than none.)

## Why this file exists

5+ APK test iterations have surfaced the same recurring bug class
(writer/reader drift). Memory files capture retrospectives; diagnose-docs
capture forensics; `sot_registry.yaml` captures concept structure. None
of them answer the question "what's still open from prior audits?" This
file does. It's the queryable backlog the user explicitly asked for on
2026-05-17.

---

## Closed (chronological)

- **OI-07** (2026-05-17) — AI snapshot field-name contract manifest
  shipped. `docs/snapshot_contract.yaml` + self-consistency contract
  test. closed_diagnose_id: `93aeac`. commit_sha: pending. Gate
  enforcement (OI-03) remains OPEN as planned.
- **OI-01** (2026-05-17) — Reader-manifest gate now enforces EXHAUSTIVE
  reader completeness (Phase 2 added to
  `scripts/check_reader_manifest_complete.dart`; registry populated
  with 14 new `readers:` entries + 67 `reader_allow_files:` entries
  across 16 concepts; contract test
  `test/contracts/reader_manifest_exhaustiveness_test.dart` pins the
  gate as a subprocess). closed_diagnose_id: `0a1e17`. commit_sha:
  pending.
- **OI-02** + **OI-08** (2026-05-17) — Symmetric ReadServices shipped
  for workout / nutrition / health domains (`workout_read_service.dart`,
  `nutrition_read_service.dart`, `health_read_service.dart`). PR
  per-set MAX semantic (OI-08) centralised in
  `WorkoutReadService.bestPerSetReps` / `.bestPerSetDuration` /
  `.bestPerSetWeight`; `WorkoutRepository.loadAllExercisePRs` collapsed
  ~90 lines of inline switch math to 4 delegating calls;
  `train_screen.dart` file-private helpers DELETED;
  `NutritionRepository.dailyMacros` delegates. 3 new SoT registry
  concepts + 6 existing concept `reader_allow_files:` updates so the
  Phase 2 reader-manifest gate passes. 3 contract tests (30 cases).
  closed_diagnose_id: `8d85c2`. commit_sha: pending.

---

# Second wave (2026-05-17) — surfaces NOT covered by the writer/reader drift sweep

The OI-01 through OI-10 batch closed the writer/reader drift class
exhaustively. Founder's follow-up question on 2026-05-17 ("does our
audit cover everything — UI / backend / APIs?") surfaced 8 additional
audit surfaces never systematically swept. Added below as OI-11..OI-18
with risk ranking. Visual regression harness explicitly NOT added per
founder direction (low priority — no historical pure-visual bug has
shipped).

# Hermes audit 2026-05-17 (evening) — OI-26 through OI-43

External Hermes cross-check on 2026-05-17 evening surfaced 13 REAL findings (3 P0 + 6 P1 + 4 P2) + methodology lens-registry work. Verification report: `~/.claude/plans/i-did-an-audit-glittery-meerkat.md`. Each finding becomes one OI below for tracking.

# OI-43 lens-scan findings (filed 2026-05-17, ready for follow-up batches)

## OI-78 — 3 more public-schema RPCs retain the PUBLIC-default-ACL anon/authenticated EXECUTE gap (P3)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-07-31 (round-1 review of Unit 5, re-engagement-prefilter) — live
  `has_function_privilege` query against `dedsavbjuwgarrhphgnl` for every non-trigger
  `public`-schema function.
- **Identified**: 2026-07-31 · round-1 review of Unit 5 (OI-48, re-engagement-prefilter), while
  independently re-verifying migration 117's claim that `find_orphan_chat_media` was the only
  instance of the migrations-090/091 gap class still live. The same `has_function_privilege`
  query applied repo-wide surfaced 3 more.
- **What's wrong**: none of these three ever had their PUBLIC-default grant revoked. Migrations
  090/091 (2026-06-11) fixed 9 SECURITY DEFINER functions (live-verified prosecdef=true); migration
  117 fixed the sibling `find_orphan_chat_media` (created by migration 071, 2026-05-17 — ~25 days
  BEFORE 090/091, not after as an earlier draft of this entry said). None of the 4 functions this OI
  and migration 117 cover were missed for timing reasons — 090/091's REVOKE pass specifically
  targeted SECURITY DEFINER functions, and all 4 (these 3 plus `find_orphan_chat_media`) are plain
  SQL/STABLE, categorically outside that scope regardless of creation order:
  - `get_users_with_message_count(int)` — created `010_...sql:76`, never revoked. Sole caller:
    `rolling-context/index.ts:137` (service_role).
  - `match_memories(uuid,vector,int,float8)` — created `20260331000001_...sql:70`, never
    revoked. Sole caller: `_shared/memory_retrieval.ts:114` (service_role).
  - `morning_alert_pick_quarter(...)` — `046_...sql:50` grants `authenticated, service_role`
    explicitly but never revokes the PUBLIC-default grant anon still inherits. Sole caller:
    `morning-alert/index.ts:577` (service_role).
  None are `SECURITY DEFINER` (all run with the caller's own privileges), and each table they
  touch has an RLS backstop consistent with the reasoning migration 117 documents for
  `find_orphan_chat_media` (verify per-function before treating that as established rather than
  assumed) — so this is unwanted attack surface, not a confirmed live data leak. Severity is P3
  for that reason, matching the pre-fix `find_orphan_chat_media` classification.
  **Not in scope, seen and deliberately excluded (round-2 review N7):** `email_is_registered`
  is also anon+authenticated-executable and SECURITY DEFINER, but that is an intentional,
  reviewed exception (migration 106, pre-auth sign-in flow — `revoke all from public; grant
  execute to anon, authenticated;` explicitly) documented as the "15/16" carve-out in the
  2026-06-11 audit closure. Noted here so a future sweep doesn't rediscover it as a "4th
  instance" of this OI's class.
- **Fix shape**: same pattern as migrations 090/091/117 — `REVOKE EXECUTE ... FROM PUBLIC, anon,
  authenticated` + `GRANT EXECUTE ... TO service_role` (or `TO authenticated, service_role` where
  a real authenticated caller exists — confirm per function, don't assume service-role-only).
  Given this is the fourth time this exact gap class has been found by whichever unit happens to
  be using one of these functions as a reference pattern, the more durable fix is a structural
  gate: a live query enumerating every `public`-schema function's `anon`/`authenticated` EXECUTE
  privilege against an explicit allowlist (mirroring how `check_schema_column_refs.dart` already
  does this for column references), run at `/build-apk` or in CI, so a 5th instance can't ship
  silently. Whether to fix the 3 functions one-by-one or build the gate first is a scoping call
  for whoever picks this up — not pre-decided here.
- **Blast radius estimate**: likely `platform` (migration touching 3 existing functions' grants
  only, no DDL/table change) — confirm via `scripts/blast_radius_from_diff.dart` at diff time;
  the `SECURITY DEFINER` content-rule will NOT fire here since none of these are SECURITY
  DEFINER, so don't assume catastrophic without checking.

## OI-80 — check_snapshot_contract silently skips one reader citation while counting it (P2)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-09-26 — ROOT CAUSE FOUND: the reader regex at `scripts/check_snapshot_contract.dart:252` captures `fn:\s*([\w-]+),`, which rejects the `/` in `fn: _shared/notification_prefs` (`docs/snapshot_contract.yaml:578`), so that reader line never matches and is never checked. The skip-list half of this OI is already done (OI-155).
  PRIOR (kept verbatim): 2026-08-01 (Unit 9, `oi79-paged-cron-reads`) — measured, not inferred.
- **Identified**: 2026-08-01, while correcting reader citations that OI-79's paging refactor moved.
- **What's wrong**: `scripts/check_snapshot_contract.dart` reports `8 reader citations checked` and
  exits 0, but the `_shared/notification_prefs` entry under `extra_server_written_keys` →
  `notification_preferences` → `readers:` is **never validated**. Setting its `line:` to `700`
  (600+ lines past EOF) still PASSES, while the identical mutation on the `streak-guardian` entry
  *directly below it in the same list* correctly FAILS. So the gate counts a citation it does not
  check — the a9f2c6 "gate exits 0 while doing nothing" class, in miniature.
- **Cause NOT diagnosed.** The obvious theory (comment lines between `readers:` and the first
  `- {` entry breaking the parser) was **tested and refuted** — moving the comments below the
  entries changed nothing. Recorded as unknown rather than guessed.
- **Why it matters**: that citation is the one most likely to drift, since `notification_prefs.ts`
  is the file OI-79 rewrote most heavily (+67 lines, the reader moved 77 → 106). A stale pointer
  sends the next audit to a function parameter and invites the conclusion that the reader is gone.
- **Compounding**: `check_snapshot_contract.dart` is in the skip allowlist of BOTH
  `scripts/pre-commit.sh` and `.github/workflows/test.yml` (both `check_*.dart`
  gate-loop case-skip blocks — cited by anchor, not line: the 2026-08-10 CI
  sharding batch moved both); it runs only via
  `test/contracts/snapshot_contract_consolidated_test.dart`.
- **Interim mitigation (already shipped in `337bf6eb`)**: the YAML carries an inline ⚠ warning at
  that entry, and its `line: 106` was verified BY HAND. Nothing currently depends on the gate
  maintaining it.
- **Fix**: find why that entry is skipped (start by instrumenting `_Key.readers` parsing for the
  `extra_server_written_keys` block), add a negative-control test that a deliberately-wrong
  citation FAILS for every reader entry, and remove the gate from both skip allowlists.

**UPDATE 2026-09-26 (backlog triage + `ci-green-batch-a`):** Fix is one capture, `[\w-]+` → `[^,]+`; the one affected citation (`notification_prefs.ts:231`) is currently correct, so it surfaces 0 new violations and can hard-fail on day one. Add a negative-control test that mutates every reader entry's line. Pairs with OI-216 (per-entry slack, same script).

## OI-81 — 10 per-user reads still destructure `data` without `error` in 4 cron functions (P2)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-08-01 (Unit 9) — counted during the OI-79 sweep; NOT re-verified since.
- **Identified**: 2026-08-01, while fixing the same class in `streak-guardian` (F16) and
  `weekly-recalc:326` (F37).
- **What's wrong**: `const { data } = await supabase.from(...)` with no `error` destructure coerces
  a FAILED query to `data ?? []`, which downstream reads as a legitimate empty result. Two live
  instances found in this batch were not theoretical: `streak-guardian` turned a failed
  "who trained today" read into "nobody trained" (⇒ alert everyone), and `weekly-recalc:326` left
  the monotonic guard's comparison map empty, silently re-opening diagnose `3a7b9f` (every user's
  LIFETIME `total_workouts_done` overwritten by a 4-week count).
- **Scope**: ~10 further sites across 4 cron functions this batch did not otherwise touch. The
  count is from a sweep, not a per-site audit — re-derive before fixing rather than trusting it.
- **Why not fixed here**: OI-79's scope was row-count bounding. These sites are correctly bounded;
  the defect is error handling. Fixing them means auditing each caller's intended failure mode
  (abort the tick vs. skip the user), which is a different judgement per site.
- **Fix**: per site, decide abort-vs-skip, then either destructure and handle `error` or route
  through `paged_fetch` (which throws). Gate candidate: extend
  `scripts/check_unbounded_cron_reads.dart` to flag `const { data }` with no `error` in the same
  chain — it already parses these chains.

# Reconciliation 2026-07-26 — board revived after 70 dormant days

This file was last touched `32437ee7` on **2026-05-17** and then went unread while dozens of
batches shipped. Root cause: it had **no mechanism** — no gate, no hook, no CI job referenced it
(`grep open_issues scripts/ .github/ .claude/settings.json` → nothing). Everything in this repo
with a gate holds; everything on intention decays. Same disease §4.12 records for plan quality
("100% honor-system").

> ⚠️ **CORRECTION (2026-07-29).** The line that stood here claimed this was *"Fixed in this
> batch by `scripts/check_open_issues_reconciled.dart` + a SessionStart injection in
> `scripts/discipline_hook.dart`."* **Neither was ever written.** `git log --all --
> scripts/check_open_issues_reconciled.dart` returns nothing, and `discipline_hook.dart`
> contains zero references to `open_issues`. The section diagnosed the disease exactly right
> and then recorded a cure that did not exist — which is the disease, one level up: a claim
> with no mechanism behind it, decaying unread.
>
> The mechanism is real as of **2026-07-29**: `scripts/build_oi_index.dart` regenerates
> `OPEN_INDEX.md` (a gitignored local build since 2026-10-24) from this file, wired into `scripts/pre-commit.sh` beside
> the other index regens, and it **fails closed** if any open entry is missing its
> `Blocked on` / `Verified` fields. `scripts/check_closes_oi_cited.dart` (commit-msg) enforces
> the `closes-oi:` citation. Both are exercised by `test/contracts/`.

**Audit of the 8 still-OPEN OIs against live code (2026-07-26).**

> ⚠️ **An earlier draft of this section claimed "All verified STILL OPEN" and "Every line citation
> had drifted, so they are refreshed here." Both statements were FALSE.** Only 4 of 8 were audited
> and only 3 of ~20 citations were refreshed. Review round 1 caught it. The claim is corrected below
> rather than quietly edited, because a backlog that overstates what is open is only marginally more
> useful than one nobody reads — and this is the third instance today of the
> `feedback_mistake_unverified_done_claims` class.

| OI | Verified 2026-07-26 | Citation |
|---|---|---|
| OI-44 | **STILL OPEN** — `checkAndUnlock` at `badge_service.dart:18` | `getCurrentRank()` 176 → **`rank_service.dart:217`**. NOT refreshed: `isPro` `sub.service.dart:233` → **`subscription_service.dart:320`**; `gate()` 306 → **:420** |
| OI-45 | **STILL OPEN** — `increment()` body is still `final current = read(); await write(current + 1)` **[SUPERSEDED 2026-07-29 by the usage-counter-race batch correction in OI-45's own entry above — this row re-confirmed the CODE SHAPE only; the RUNTIME behavior it implies does not reproduce, downgraded CRITICAL → LOW]** | 74-79 → **`usage_counter_service.dart:100-106`**. NOT refreshed: `UserRepository.updateProgress` 75-84 → **:133**; `HealthSyncService.syncToHive` 190-192 → **:148** |
| OI-46 | **STILL OPEN** — migration 026 explicitly scopes to `food_text_analysis`; no daily-cap trigger on `ai_coach_interactions` | — |
| OI-47 | ~~**STILL OPEN** — `_shared/sanitize_for_prompt.ts` **absent**; raw `User name: ${name}` live~~ **SUPERSEDED — OI-47 CLOSED 2026-07-28** (merge `9d5e9d31`, deployed to all 16 LLM-reaching functions). `sanitize_for_prompt.ts` exists. Row kept as the dated 2026-07-26 snapshot it is; annotated 2026-08-07 because a grep for "OI-47" hits this row before the closed entry, and this board's own index cites OI-47 by name as the item that "read as authoritative for a day while being wrong". | 243 → **`morning-alert/index.ts:278`** |
| OI-48 | **MATERIALLY STALE — the stated harm no longer describes the code.** `e78e2c7e` (2026-07-08, OPT-E) batched the per-user reads via chunked `.in()`. The outer `from("users").select(...)` remains, so the O(all users) *shape* survives, but "~5 Postgres reads × N users" does not. **Needs re-scoping, not carrying forward.** | — |
| OI-51 | ~~**PARTLY CLOSED.** … **Still genuinely open:** Crashlytics `setUserIdentifier('')` and `OneSignal.logout()`~~ **SUPERSEDED — OI-51 CLOSED 2026-07-28** (merge `9d5e9d31`, `ff716e29`; test `signout_unbinds_sdk_identity_test.dart`). Row kept as the dated 2026-07-26 snapshot it is; annotated 2026-08-07 for the same grep-precedence reason as OI-47 above. ⚠ Its closed entry records a residual worth re-checking: the fix is CLIENT-side and was not in APK `1.0.0+37`; whether it has reached users depends on which build shipped after `+38`. | auth_provider 543/760 → **:587/:607**; razorpay 30-32 → **:40-42** |
| OI-25 | Carried forward — **NOT audited this pass.** | — |
| OI-50 | Carried forward — **NOT audited this pass.** Spot-check found `sets.first` moved `train_provider.dart:72` → **:85**, and the cited `mealType[0]` does **not exist** in `todays_meals_card.dart` at all (it is in `nutrition_screen.dart`). Citations unreliable. | — |

**Standing rule this establishes:** an OI carried forward without an audit says so explicitly. "Carried
forward" is a statement about effort spent, not about truth — conflating the two is what let a
70-day-old file read as authoritative.

---

# Pending work as of 2026-07-26 (OI-52 … OI-67)

Everything currently owed, from any source — not only audit findings. `MEMORY.md` remains the
durable *why* (scars, retrospectives) but lives in the harness dir outside git and is invisible to
cloud sessions; **this file is the cross-session backlog.**

## OI-54 — Confirm `/admin` access

- **Status**: OPEN
- **Verified**: never
- **Identified**: 2026-07-26 · admin dashboard shipped 2026-07-13
- **Blocked on**: FOUNDER (must load `/admin` signed-in)
- **What's missing**: Verify `ADMIN_USER_IDS` actually contains the founder UUID.

## OI-55 — Live `amar` re-verify (Unit 0)

- **Status**: OPEN
- **Verified**: 2026-08-05 — BLOCKER ONLY (OI-52 confirmed CLOSED at `closed_issues.md:1048`,
  2026-07-27). This issue's own substance has NOT been re-checked since filing.
- **Identified**: 2026-07-26 · Unit 0 shipped `34621203`
- **Blocked on**: FOUNDER sign-in. (The "sequenced after OI-52" half is dead — OI-52 closed
  2026-07-27; the founder-sign-in half is real and still blocks.)

## OI-56 — Revert repo to private

- **Status**: OPEN
- **Verified**: 2026-08-05 — visibility read live (`gh repo view` → **PUBLIC**); CI cost measured
  from the Actions API (below). Supersedes the earlier "after billing is fixed" blocker, which
  never said what about billing.
- **Identified**: 2026-07-26 · public since 2026-07-18
- **Blocked on**: FOUNDER — **dated decision 2026-08-05: stay public until September 2026**, then
  flip. Nothing technical blocks it; this is a scheduling call with a measured reason. Public repos
  get unlimited free Actions minutes, private ones are metered, and the measurement below puts the
  current cadence at ~98% of the free private quota. Deliberately kept `OPEN` rather than given
  some "parked" status — it is not done, and it should keep showing up in the open count.
- **What's missing**: flip the repo back to private.
- **The CI-cost measurement that decides this** (taken 2026-08-05 so September does not re-derive
  it): all 6 jobs run on `ubuntu-latest` — the 1× multiplier, cheapest tier. Per-job time on run
  `31006716605`: Analyze & Unit Tests 430 s · Build Check (APK) 192 s · Audit Gates 59 s ·
  Plan-review record 35 s · Supabase Integration 23 s · Deno EF tests 12 s = **751 s of job time**.
  GitHub bills each JOB rounded UP to the whole minute, so that is **16 billed minutes per run**,
  not the 12.5 the raw seconds imply — four sub-minute jobs cost a full minute each. At **123 runs
  per 30 days** that is **~1,968 min/month against GitHub Free's 2,000-minute private quota
  (~98%)**. GitHub Pro (~$4/mo) lifts it to 3,000 and gives real headroom. Wall-clock is a trap
  here: a run takes ~7 min end-to-end but bills 16, because jobs run in parallel and are billed
  individually.
- ⚠ **Two inputs to that number are UNVERIFIED**: the account plan could not be read
  (`gh api user` returned `plan: null` — token scope), so GitHub Free is *assumed*; and the quota
  figures come from model knowledge, not from the billing page. Confirm both at billing before
  flipping, or the headroom calculation is built on a guess.
- **Security consequence while public** — unchanged, and now runs ~4 weeks longer than planned:
  fork-PR branch-name collisions are a live concern for the keystone gate (owner-guard added
  `d947743d`).

## OI-57 — Decide the 7 open Dependabot PRs

- **Status**: OPEN
- **Verified**: 2026-08-05 — every PR's `mergeStateStatus` + check rollup read live from the GitHub
  API this session, and every PR body checked for a security-advisory section.
- **Identified**: 2026-07-26
- **Blocked on**: FOUNDER — **dated decision 2026-08-05: merge #16 only; the other six are
  declined as churn** (see below). #16 was taken in this batch.
- ⚠ **NONE of the 7 is a Dependabot *security* update.** No security labels, no "Vulnerabilities
  fixed" section on any of them — they are ordinary "a newer version exists" PRs. This corrects the
  framing this entry previously invited: OI-57 had been ranked as a *supply-chain* item, and it is
  not one. The single security mention anywhere in the set is inside **#5**'s changelog, where
  `actions/setup-java` upgraded its own bundled `form-data` — the action's supply chain, not ours.
- **Live state (2026-08-05, measured)**: #17 CLEAN · #16 CLEAN · #15 CLEAN · #5 CLEAN ·
  **#14 DIRTY** (conflicted) · **#9 DIRTY** (conflicted — this was the entry's one `UNKNOWN`, now
  resolved) · **#10 UNSTABLE, 3 FAILURE checks**.
- **Declined, with reasons (2026-08-05)** — a recorded decision, not a deferral; re-open any of
  these if its premise changes:
  - **#17** `onesignal_flutter` 5.5.4→5.6.6 — version churn, no fix we need.
  - **#15** `build_runner` 2.13.1→2.15.1 — dev-only, and this repo generates no `.g.dart` today
    (providers are written manually; root CLAUDE.md §0), so it is near-inert either way.
  - **#14** `actions/checkout` 4→7 — **three major versions**, and conflicted. The keystone
    plan-review CI job depends on `fetch-depth: 0` to reach `HEAD^1..HEAD^2`; a major bump here
    can break the gate that enforces every other gate. Not worth it for zero gain.
  - **#10** `flutter_native_splash` 2.4.7→2.4.8 — dev-time generator, and currently failing 3
    checks.
  - **#9** `patrol` + `patrol_finders` — device-test framework churn, conflicted.
  - **#5** `actions/setup-java` 4→5 — the `form-data` fix is internal to the action; also requires
    a plan-review record by design (below).
- **The `github-actions` rule still stands** for #14/#5 whenever they are revisited: `pub` bumps
  merge under the content-verified exemption, but the 2 `github-actions` bumps require a
  plan-review record **by design** — a bot must not rewrite the CI that enforces every other gate.
  Documented in `.github/dependabot.yml`.

## OI-58 — Keystone gate: subject-spoof bypass (single-parent half CLOSED as OI-58a)

- **Status**: OPEN
- **Blocked on**: none — but see the correction below; the OPEN status now covers only the
  subject-spoof residual, not both bypasses this title once bundled.
- **Verified**: never (for the residual below; the single-parent half IS verified — see next)
- **⚠ CORRECTED 2026-08-30 — this entry described BOTH bypasses as unaddressed for 33 days
  after one of them was fixed.** The single-parent half shipped the DAY AFTER the split-out
  below, as `bd91c6eb` (2026-07-28, diagnose `d9b4e7`, `status: fixed`) — exactly the
  `reopen_when` condition the split-out names: direct-to-main commits judged per-commit,
  exemption verifies every changed LINE is a version line. Live today in
  `plan_review_record_lib.dart`; `check_plan_review_record_exists.dart:385` names it
  explicitly as "OI-58a". Re-verified 2026-08-30 by RUNNING the tests, not re-reading docs:
  the 8-test group `OI-58a — direct-to-main landings are judged` in
  `test/scripts/gate_input_family_e2e_test.dart` passes 8/8 against the live gate as a real
  subprocess, including the exact attempt-1 and attempt-2 bypasses described below.
  `docs/audit/gate-input-family.closure.yaml`'s own `OI-58a` entry had the SAME staleness —
  `terminal_state: upstream_blocked` for 34 days while its own file header said "closed in
  code" two lines above it — corrected in the same batch.
  **Why this was found:** `bd91c6eb` cited `closes-oi: OI-58` — this whole ticket — while its
  own commit body correctly scoped itself to only the single-parent half ("OI-58b … remains
  OPEN and is not claimed here"). That is real, verified, tested work, NOT a false citation
  in the OI-150 sense (cited, zero work performed) — but it cites a two-part parent ticket for
  a one-part fix, and this entry's prose never caught up. `scripts/check_closes_oi_performed.dart`
  (new, same batch) would flag this shape going forward — it checks a citation against the
  BOARD's status, and OI-58 (the union) correctly still read OPEN, so a citation against it
  is only satisfied once the whole ticket is. The lesson generalises: cite the SPECIFIC entry
  the fix closes, not a broader parent that bundles other still-open work.
- **Attempted and SPLIT OUT 2026-07-27** (branch `gate-input-family`, founder-approved
  per §4.12.1). The enforcement was built twice and failed review twice, each time in
  the same place, BEFORE the fix above landed the next day. **Read this before touching the
  residual below:**
  - **Attempt 1** judged all direct-to-main commits in a push as ONE union before testing
    the exemption, so a single `feature`-tier commit alongside the version bump killed
    it. That is the standard release flow (`2c4cbddd` bump 05:24 + `6a364656` docs 06:42,
    the two halves of APK +37) and it FAILED — verified by running the gate over
    `3bca83a8..HEAD`.
  - **Attempt 2** fixed that per-commit and introduced a worse bug: the exemption is
    `paths.every(versionBumpAllowedPaths.contains)`, an all-of test over an ALLOW-LIST,
    which accepts every proper subset. **Confirmed by execution**: a direct commit
    rewriting `monthlyPriceInr = 1` and `freeAiMessagesPerDay = 9999` in
    `app_constants.dart` — no version line touched — passed at `account` tier with a
    `NOTE (version-bump exemption)`. `check_app_version_matches_pubspec.dart` only pins
    the `version:` string, so it backs nothing else in either file.
  - **The fix shape for attempt 3**: verify the changed LINES, not the paths — every
    changed line in the diff of those two files must be a version line. That matches the
    standard the Dependabot exemption in the same file already meets ("earned by what the
    diff contains, not by trusting a branch name"). Do NOT simply require both files:
    10+ historical bumps touched `pubspec.yaml` alone.
  - **Do not re-derive the baseline**: 5 of the last 60 first-parent commits are
    single-parent, 3 of those ≥account — `be3b4baf` (account, 11 files, password reset)
    and `8c38c855` (account, 8 files) are real unreviewed auth landings; `2c4cbddd`
    (platform, 2 files) is the bump the exemption exists for. Measure per-COMMIT: the
    per-push figure is different and justifying hard-fail on the wrong one is how
    attempt 1 shipped.
  - **What DID ship**: the pushed-range walk, two-dot diffs and dual-registry tiering
    (OI-70/OI-71) — so the range machinery this needs already exists.
  - Residual first-time merge-subject spoof stays **founder-only**: no in-repo script can
    close it; the control is requiring PRs so GitHub writes the merge subject.
- **Identified**: 2026-07-26 · diagnose `d3f8a2`, ci-governance batch
- **Risk class**: enforcement bypass
- **What's missing** (residual only — the single-parent half above is CLOSED, corrected
  2026-08-30; this used to describe both and was wrong on the first for 33 days): Branch
  identity derives from the merge SUBJECT (author-controlled free text), which
  `git merge --no-ff -m "Merge branch 'other'"` can spoof to resolve to another branch's
  approved record. Disabling GitHub's squash/rebase buttons closed the GitHub-originated path.
  The ACCIDENTAL half (slug + quote truncation) is closed. Residual is the DELIBERATE,
  first-time spoof — founder-only, no in-repo script can close it (a script's every input is
  authored by the person being checked); the control is requiring PRs so GitHub, not the
  committer, writes the merge subject.
- **Fix shape**: stop keying on the subject/`HEAD^2`; evaluate the pushed range via
  `github.event.before..after` (used nowhere in the repo today). Materially different design — own
  reviewed unit.

## OI-61 — Coach-UX: live-verify test7, v74 hardening, temp-PRO cleanup

- **Status**: OPEN
- **Verified**: 2026-09-26 — narrowed. v74: H2 is in source (`ai-proxy/index.ts:1075-1092`), H1/H3 already founder-decided (`docs/plan-reviews/v74-coach-telemetry.md:19-21`); the Units 2+3+FC8 live-verify was superseded by later live-tested batches. LIVE: test7 still has 2 `referral_trial` subscription rows `status=active` past end_date (latest 2026-07-13).
  PRIOR (kept verbatim): 2026-08-05 — BLOCKER ONLY (OI-52 confirmed CLOSED at `closed_issues.md:1048`,
  2026-07-27). This issue's own substance has NOT been re-checked since filing.
- **Identified**: 2026-07-26 · Units 2+3+FC8 shipped `237c347`, ai-proxy v73
- **Blocked on**: none — its only blocker was OI-52, which closed 2026-07-27. Pickable now.

**UPDATE 2026-09-26 (backlog triage + `ci-green-batch-a`):** Narrowed to the ONE remaining item: test7's 2 expired `referral_trial` rows still read `status=active` (live 2026-09-26). Needs a founder yes for a prod data UPDATE marking them expired; then close.

## OI-62 — Coach-reliability: FC6 + Unit A

- **Status**: OPEN
- **Verified**: 2026-09-26 — FC6 SHIPPED (`_clampMealPayload` on all write paths, `nutrition_write_service.dart:117,270`, plus restore; APK now +47). Unit A (F1 restore EF cold-start, F3) has NO content anywhere in the repo — its only record was a harness-local memory file not present on this machine.
  PRIOR (kept verbatim): 2026-08-05 — BLOCKER ONLY (OI-52 confirmed CLOSED at `closed_issues.md:1048`,
  2026-07-27). This issue's own substance has NOT been re-checked since filing.
- **Blocked on**: FC6 is unblocked — its OI-52 dependency closed 2026-07-27. Unit A: F3 anytime,
  F1 founder-gated.
- **Identified**: 2026-07-26 · Unit B merged `b2ea2e3`, ai-proxy v72

**UPDATE 2026-09-26 (backlog triage + `ci-green-batch-a`):** FC6 is done. Unit A exists only as a name here. Founder question: close OI-62, or re-file Unit A with its substance?

## OI-64 — Discipline-overhead: the three unbuilt gates

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-07-26 · discipline-overhead shipped `dd51a40a`
- **What's missing**: Stop-hook completion gate · automatic ship-dark verification gate (proving a
  flag really is default-OFF and byte-identical from a script) · ship-dark ledger-enforcement gate.

## OI-65 — Qualification-Exam feature

- **Status**: OPEN
- **Blocked on**: FOUNDER — **dated decision 2026-08-05: pick this up in January 2027.** Nothing
  technical blocks it and it blocks nothing else; it is a pure enhancement, and the founder scoped
  it out of the current horizon deliberately. Kept `OPEN` rather than given some "parked" status —
  it is not done, and it should keep showing up in the open count. Same shape as OI-56's
  September decision, and for the same stated reason.
- **Verified**: 2026-08-05 — BLOCKER ONLY (the founder decision above was taken in-session). The
  issue's own substance — the 9 locked decisions and the branch state — has NOT been re-checked
  since filing.
- **Identified**: 2026-07-26
- **What's missing**: 9 decisions locked, committed `7328c99` on branch `qualification-exam`,
  **unpushed**. Pre-implementation.
- ⚠ **Not an agent-side deferral under §4.2.** That rule bans an AGENT from re-labelling its own
  unfinished work to avoid completing it. This is the founder making a product-scope call with a
  date attached, which is the one case §4.2 explicitly reserves to them ("an explicit founder
  product-scope decision"). Recorded here so a future session reads it as neither pickable work
  nor a violation.

## OI-69 — Nothing detects this backlog going stale AGAIN

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-07-26 · review round 1, "what this misses"
- **Risk class**: the original failure, recurring
- **What's missing**: even the withdrawn mechanism would not have caught renewed neglect — its gate
  was satisfied by typing `none-affected`, and its digest was passive. The 70-day dormancy would
  recur identically. None of the checks that would actually detect it exist: (a) days-since-this-file
  -last-modified exceeding a threshold, (b) when a record declares specific `OI-NN` ids, requiring the
  merge diff to actually touch this file, (c) verifying an OI declared closed really flipped to
  `CLOSED`.
- **Honest framing**: shipping this file repo-tracked makes the backlog **visible** from any machine,
  any session, and GitHub. That is the durable half and it is real. It does not make neglect
  **detectable**. Recorded rather than papered over.

## OI-73 — ~10 Edge Functions still run the pre-`9ab9f42b` cron auth gate

- **Status**: OPEN — hygiene, **not** an outage
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-07-27 · after the cron-auth restore
- **Corrected 2026-07-27** (gate-input-family batch), two errors in this entry's own text:
  1. It cited **`a3ff9571`** as the restoring commit. That is not a commit —
     `git log a3ff9571` returns *unknown revision*. It is a **review-file** hash
     (`docs/reviews/a3ff9571fbc9-review.md`). The actual cron-auth restore is `9ab9f42b`,
     merged as `d2b1b74b`. The title above is corrected.
  2. It said the affected functions "carry a live `deno.land/x/jose` remote import". True of the
     **deployed bundles**, not of git — the only tracked hits are a history comment and
     `import_map.json`. Wording corrected below. Same class as
     `feedback_mistake_unverified_done_claims`: an artifact hash read as a commit, and a
     deployed-side fact stated as a source-side one.
- **Count revised ~15 → ~10.** The six notif-prefs deploys on 2026-07-27 shipped from current git,
  so five of them incidentally picked up the clean gate. Verified in the deployed bytes rather than
  by version number: `jwtVerify` = 0 occurrences, `env.get("SUPABASE_JWT_SECRET")` = 0,
  `CRON_SECRET` = 10, and `jose` appearing only inside a comment.
- **What's true**: cron auth is LIVE. Migrations 107-110 plus the dashboard secret restored it with
  no redeploy, because the deployed gate checks a legacy `CRON_SECRET` hatch *before* the
  unreachable `SUPABASE_JWT_SECRET` path. `cron_call_log` shows 15 functions succeeding 2026-07-26.
- **What's left**: the remaining functions still carry the dead `SUPABASE_JWT_SECRET` branch, and
  their **deployed bundles** still resolve a `deno.land/x/jose` remote import. If that pinned URL
  ever 404s upstream, every one of them boot-fails at once
  (`feedback_mistake_remote_dep_rot`). `morning-alert`, `compute-coach-signals`, `weekly-recalc`
  and `compute-admin-metrics-daily` already carry the clean gate, as do the five cleaned on 07-27.
- **How to do it**: one function at a time with verification between — the deploy skill's §6.6
  warns that latent dep-rot boot-fails only on the NEXT redeploy, so a blind batch is the wrong
  shape.

## OI-74 — Notification-prefs helper fetches whole snapshot_json history, unbounded

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-07-27 · B-pass on notif-prefs Units C..G
- **Risk class**: silent degradation to SEND at scale
- **What's wrong**: `supabase/functions/_shared/notification_prefs.ts` selects the entire
  `snapshot_json` for EVERY historical row of every queried user — no `.limit`, no `.range`, no
  JSON-path projection. `morning-alert` deliberately paginates users at `PAGE_SIZE = 200` "to cap
  memory", and this query re-imports each page's whole snapshot history underneath it.
- **Failure shape**: Edge Function memory/timeout, or PostgREST max-rows truncation silently
  dropping the oldest-latest users from the map. Truncation degrades to SEND, so a user's OFF stops
  being honoured with **no error and no signal** — the same silent-inertness class the batch closed.
- **Fix shape**: `.select("user_id, snapshot_json->notification_preferences")` and/or a
  `DISTINCT ON (user_id)` RPC. Schema-adjacent, so it wants its own review rather than a late edit.
- **Not urgent today**: 17 users, 91 rows. It becomes real with growth, which is exactly when
  nobody is looking.

## OI-77 — AI-coach chat photo references never round-trip through cloud sync/restore

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-07-30 (B-pass, coach-media-consent / Unit 8) — read the actual push and
  restore payloads directly, not inferred.
- **Identified**: 2026-07-30 · round-1 review of Unit 8 (coach-media-consent, OI-25). A
  `mcp__ccd_session__spawn_task` chip (`task_e8b00d00`) was also raised in that session for
  convenience, but a chip is ephemeral session UI state, not a durable repo artifact — this entry
  is the authoritative, git-tracked record; the chip is not required for this to be actionable.
- **What's wrong**: `lib/core/services/sync/sync_coach.dart`'s push payload
  (`_syncCoachInteractions`, `:149-157`: `id, user_id, channel, user_message, ai_response,
  model_used, created_at`) and restore payload (`_restoreCoachInteractions`, `:204-217`: `id,
  user_message, ai_response, model_used, mode, is_user_message, created_at, channel, source`) have
  never included ANY `media_*` field — not `media_url`/`media_type` (pre-existing, predates OI-25
  entirely), and not the two OI-25/Unit-8 fields (`media_storage_path`, `media_save_state`), which
  simply inherit the same pre-existing gap rather than introduce a new one.
- **Failure shape**: on a cross-device (or post-reinstall) restore, a HISTORICAL AI-coach chat
  message that had a photo degrades to caption-only text — `ChatBubble`'s `hasMediaUrl` gate and
  `chat_area.dart`'s `onSaveMedia` wiring are both null-gated on fields that never survived the
  restore, so neither the image thumbnail nor the save-consent chip render at all. The photo
  itself is NOT lost (it still exists in `chat-media`/`coach-media` Storage, and an
  already-saved copy still renders correctly in `SavedCoachPhotosScreen`, which lists directly
  from Storage, not from restored Hive state) — only its appearance in that one historical chat
  bubble on the second device.
- **Fix shape**: extend both `_syncCoachInteractions`'s push payload and
  `_restoreCoachInteractions`'s restore payload to include `media_url`, `media_type`,
  `media_storage_path`, `media_save_state`. Needs its own scoping pass first: whether this was a
  deliberate scope-limit on what channel gets cloud-synced (vs. an oversight) was not determined —
  distinguishing the two is exactly the judgment call this OI exists to hold, not a guess to bake
  into a fix.
- **Blast radius estimate**: `account` (touches `sync_coach.dart`'s push/restore contract for an
  existing table, no new migration).

## OI-85 — repair the `schedule_*` rows a DECLINED phase advance leaves behind (P2)

- **Status**: OPEN
- **Blocked on**: none — but three mechanisms are already refuted (below). The next attempt needs
  the losing generation's own key set, which nothing currently records.
- **Verified**: 2026-08-05 (telemetry-readiness re-checked against live v11 + `pubspec.yaml`
  `1.0.0+37` — see the measurement note below; the three refutations were reproduced from code
  2026-08-03 in Unit A / diagnose `d1f6b3` and are unchanged)
- **Identified**: 2026-08-03 · split out of OI-83 per §4.12.1 after two context-blind review
  rounds refuted two successive repair designs, the second as a data-loss risk.
- **Risk class**: stale local rows after a lost advance race (not a demotion — the counter is
  correct; the plan content is not)
- **What's wrong**: when `commitPhaseAdvance` DECLINES after `generateAndSchedule` has already
  run, the `schedule_*` rows and plan window written for the phase we did not advance to are
  left in place. Nothing rolls them back, so the user can read a plan for a phase they are not
  on. Instrumented via `phase_advance_declined_rows_stale` — Unit A added the telemetry precisely
  so the frequency can be measured before more repair machinery is built.
- **⚠ THE MEASUREMENT HAS NOT STARTED (verified 2026-08-05).** Both halves were checked directly,
  not assumed. Server: the `log-client-error` HIGH-priority lane went live 2026-08-05 as **v11**
  (it had been v10 since ~2026-06-18, so this op-type was classified LOW — and therefore droppable
  past the 2000/day budget — for the whole time it existed). Client: the emitter at
  `pro_phase_advance.dart:405` landed in `5131244e` (2026-08-03), but the newest shipped APK is
  `1.0.0+37` from `99e145d2` (**2026-07-27**), so **no installed build emits this event at all**.
  The deploy pre-positioned the server; the clock starts at the next APK ship, not before. Reading
  an empty `client_errors` count today as "the condition is rare" would be reading a silent
  pipeline, which is exactly the mistake `feedback_backend_collapse_blinds_telemetry` names.
- **Three refuted mechanisms — do not re-propose without new evidence:**
  1. *Make the restore writers take `withPhaseAdvanceLock`.* It is a TRY-lock
     (`pro_phase_advance.dart` returns `ifBusy` immediately, no queue), so a restore arriving
     mid-generation is turned away and the user's cloud progress never lands. Trades stale rows
     for a DROPPED RESTORE.
  2. *Force `PlanIntegrityReconciler.reconcile` past its `needsHeal` gate.* Inert:
     `mergeScheduleEntry` then applies the same "local already has exercises → keep local"
     predicate per row, and these rows have their exercises. Only rest days would heal.
  3. *Add `preferSnapshot` + delete rows past the re-anchored `plan_end`.* DATA LOSS. Cloud
     `plan_json` is pushed only by the daily full sync (`sync_service.dart` `_fullSyncInterval`),
     so the snapshot can describe the PREVIOUS phase window and the sweep would delete the
     winner's freshly-generated rows. Separately, `_syncWorkoutPlan` snapshots every `schedule_*`
     key box-wide, so `preferSnapshot` would also revert an un-synced local exercise swap on any
     planned day (`swap_service.dart` rejects only `completed`).
- **Fix shape (what a fourth attempt needs)**: the set of keys the LOSING generation wrote.
  `generateAndSchedule`'s caller knows its `startDate` and phase; recording that window (or the
  written key set) and scoping the repair to it removes every dependency on a stale cloud
  snapshot. Measure `phase_advance_declined_rows_stale` first — if the condition is rare enough,
  the honest answer may be to keep reporting and not build the repair at all.
- **Blast radius estimate**: `account` (`lib/shared/services/pro_phase_advance.dart` +
  `graduation_screen.dart`); no migration.

## OI-86 — two concurrent `flutter test` runs on this machine corrupt each other's Hive state (P2)

- **Status**: OPEN
- **Blocked on**: founder scheduling of U2b (its own plan + ×2 review) — not technical.
- **Verified**: 2026-09-26 — NARROWED. The "Box not found" in the expiry-banner and
  realtime files was at least partly a SINGLE-process race, not only cross-process
  contention: tests waited for an unawaited `_downgradeLocally()` with a proxy, and
  tearDown closed Hive under the running chain (OI-242, diagnose `b3f8e5`). Those
  files plus the paused-guard file now use `ProDowngradeWaiter`. REMAINING scope is
  exactly two files, split out of `ci-green-batch-a` per §4.12.1 after review round 3
  kept surfacing new issues in the machinery proposed for them:
  (1) `test/contracts/subscription_cqrs_behavioral_test.dart` — 12 `_settle` sites
  still on the a3e9b7 onStateChanged-chained sampler; R3 found the proposed tripwire
  unsound (F1) and a downgrade started in setUp that no per-test wait drains (F4);
  (2) `test/contracts/subscription_payment_grace_window_behavioral_test.dart` (its
  `:79-81` 12×5 ms tearDown drain) — R3 F2: every site there must `wait()`, a teardown
  drain alone is not loud. The per-process Hive directory fix below still stands for
  the cross-process half.
  PRIOR (kept verbatim): 2026-08-03 (twice in one day, both times the same tests passed standalone
  immediately afterwards on the identical tree)
- **Identified**: 2026-08-03 · Unit B (`b4e9c7`) — once during overlapping `safe_commit` runs,
  once during a `safe_push` whose pre-push suite raced another session's suite.
- **Risk class**: test-harness isolation / false-red on a real gate
- **What's wrong**: Hive test boxes are opened from a **process-shared** location, so two
  `flutter test` runs executing at the same time on this machine collide. The loser sees
  `HiveError: Box not found. Did you forget to call Hive.openBox()?` from
  `HiveService.userBoxGuarded` → `wrapUserScopedBox` (`guarded_box.dart:341`), and whatever
  assertion followed the failed read then reports a *value* mismatch rather than the underlying
  throw — which is what makes it easy to mis-diagnose.
- **Two confirmed occurrences, same day, same test family**:
  1. Two `safe_commit.sh` invocations overlapped (the first had not finished when a second was
     launched after a tool timeout). `subscription_expiry_banner_behavioral_test.dart`
     "a marker stamped under session A is NOT visible to session B" failed, then passed
     standalone seconds later on the identical tree.
  2. `safe_push.sh`'s pre-push full suite ran while another session had ~10 dart/flutter
     processes live. `subscription_cqrs_behavioral_test.dart` "genuine expiry still downgrades
     and still stamps `pro_lapsed_at`" AND the same expiry-banner test failed —
     `Expected: null / Actual: '2026-08-02T20:05:42.435058'`, immediately preceded by
     `[MigratedKey.delete] userBox expiresAt threw: HiveError: Box not found`. The push was
     correctly REJECTED (`git exit 1`, `origin/main` unmoved). A retry with the machine quieter
     passed **4188 tests, 0 failures** on the same commit with no code change.
- **Why it is not "just flaky"**: CI is green on the same commits — an isolated single-runner
  environment never hits it. The failure is deterministic given concurrency, and it produces a
  **false red on a real gate**, which is the dangerous shape: it invites exactly the hook-bypass
  reflex CLAUDE.md bans, and it trains the reader to dismiss genuine failures in that test
  family.
- **Fix shape (not yet attempted)**: give each test process its own Hive directory — a per-run
  temp dir keyed on PID or the runner's shard id, set in the shared test bootstrap rather than
  per-file. The git-index half of this exact "one machine, two sessions" problem was solved
  structurally by §4.13 (one worktree per session → one index per session); this is the Hive
  half.
- **Interim discipline (already in force, and not a fix)**: never launch a second
  `safe_commit.sh` / `safe_push.sh` while one may still be running — a Bash tool timeout does
  NOT kill the process (`feedback_git_landing_verification.md`). Both occurrences today began
  that way.
- **Blast radius estimate**: `feature` (test harness + bootstrap only); no migration, no schema,
  no runtime code.

## OI-87 — one session's non-compliant merge into local `main` blocks every other session's push (P2)

- **Status**: OPEN
- **Blocked on**: none. The concrete instance RESOLVED 2026-08-05 — the session that did the work
  produced `docs/plan-reviews/restore-onboarding-signin-fix.md` (`review_rounds: 2`,
  `ground_truth_verified: true`, `verdict: converged`, `bpass: accepted`), so the keystone gate is
  satisfied by a real review rather than by anyone attesting to work they did not do. The
  STRUCTURAL problem below is unfixed and is what this entry now tracks.
- **Verified**: 2026-09-26 — mostly fixed by OI-181 (`safe_merge.sh:235-290` warns at merge time when a ≥account branch has NO record). Residual: a record that EXISTS but is not converged gets no warning, and a raw `git merge` bypasses `safe_merge.sh` (`git_safety_hook.dart` has no merge clause).
  PRIOR (kept verbatim): 2026-08-05 — record confirmed present by direct read of its frontmatter, and CI is
  green on the pushed range containing that merge (`9e7d4769`), which is the gate's own verdict.
  The 2026-08-03 reproduction of the blocked push (both worktrees + the then-missing file) stands.
- **Identified**: 2026-08-03 · Unit B (`b4e9c7`) push attempt
- **Risk class**: cross-session shared mutable state / coupled compliance
- **What happened**: with `origin/main` green at `14c7aeed`, another session merged
  `onboarding-oauth-session-fix` into **local** `main` at 20:43 (`f0b98c8b`). That branch is
  `>=account` (it touches `lib/features/onboarding/providers/onboarding_provider.dart`) and has
  **no** `docs/plan-reviews/onboarding-oauth-session-fix.md` — not committed, not drafted; the
  other worktree's tree is clean. This session then tried to push an unrelated docs-only commit
  (OI-86) and `check_plan_review_record_exists.dart`, run over the full prospective push range,
  correctly FAILED on the foreign merge. The push was not attempted.
- **Why this is structural, not just someone forgetting**: §4.12.3 puts the gate at **push time
  in CI** on purpose — a local pre-commit `MERGE_HEAD` check is bypassable and a `--no-ff` merge
  skips the local hook entirely, so CI-at-push is the only point that cannot be evaded. Correct
  for ENFORCEMENT. The unintended consequence is that a non-compliant merge can sit in local
  `main` indefinitely, and because the gate is RANGE-based, it is inherited by whoever pushes
  next. Compliance becomes coupled across otherwise-independent sessions, and the session that
  is blocked is precisely the one that cannot fix it: the only remedy is an attestation that
  must come from whoever actually ran the review.
- **The dangerous incentive it creates**: the blocked session's fastest path to unblocking is to
  author the missing record itself. That would be a FALSE ATTESTATION — a claim that a ×2
  context-blind review and ground-truth audit happened when they did not. This is strictly worse
  than any defect the review would have caught, and worse than the class of false-claim finding
  this very batch fixed (a P1 where three documents said a fix "was restated" when the file had
  not been touched). Any future automation here must not make fabrication the path of least
  resistance.
- **Third instance of one pattern today** — "one machine, N sessions, shared mutable state":
  1. `.git/index` — **solved** by §4.13 (one worktree per session).
  2. Hive test boxes — **OI-86** (concurrent `flutter test` runs corrupt each other's state).
  3. local `main` itself — THIS item. §4.13 explicitly designates the shared main folder as
     "INTEGRATION-ONLY: reads, `git merge <branch>` + `git push`", i.e. multi-session merging
     into one local `main` is by design. §4.13 fixed the index facet and, by encouraging many
     parallel session worktrees, made facets 2 and 3 more likely rather than less.
- **Fix shape (not yet attempted)**: a LOCAL, immediate, advisory warning at merge time — a
  `post-merge` hook (or a check inside the documented merge step) that, when a `--no-ff` merge
  into `main` brings in a branch whose blast-radius is `>=account`, prints loudly if
  `docs/plan-reviews/<branch>.md` is absent or non-converged. It cannot be an enforcement gate
  (post-merge hooks do not fail the merge, and any local check is evadable — which is exactly
  why §4.12.3 chose CI). But it would surface the problem to the session that CAUSED it, at the
  moment it was caused, instead of to an unrelated session minutes-to-hours later. That is the
  whole delta: same enforcement, correct attribution.
- **Interim discipline (already in force)**: always run
  `PUSH_BEFORE=<origin tip> dart run scripts/check_plan_review_record_exists.dart` over the FULL
  prospective push range before pushing — never `HEAD^1..HEAD`. That is what caught this. Failing
  to do so on 2026-08-03 morning is what put `ca4ef2c3` on `origin` red.
- **Blast radius estimate**: `feature` (a hook + docs); no runtime code, no migration, no schema.

**UPDATE 2026-09-26 (backlog triage + `ci-green-batch-a`):** Narrowed to the residual in the Verified line.

## OI-88 — `restoring_screen.dart` split owed (allow-list entry now removed) (P3)

- **Status**: OPEN
- **Blocked on**: nothing external — but the split is now known to be **bigger than "move two
  widgets"**, and the file has **ZERO margin**. See the 2026-08-10 update.
- **Verified**: 2026-08-10 (`wc -l` = **800** on `main` @ `1e981c82`;
  `check_god_screen_max_lines.dart` passes — at exactly the ceiling, so the NEXT change to this
  file fails the gate outright)
- **UPDATE 2026-08-10** · `google-signin-misroute`, merge `1e981c82`, diagnose `c2e9f4`. The
  **extraction half shipped**: `_healAfterRestoreInBackground` → `restoring/heal_after_restore.dart`
  and `_AnimatedDots` → `restoring/animated_dots.dart`, both as `part` files of the same library
  (private names unchanged, no call site moved). That is exactly the two candidates the fix shape
  below names. It did **not** close this OI, because the fix's own new code consumed the headroom
  it bought: 791 → 728 → 800.
  - ⚠ **The remaining work is the STATE-CLASS split, and it was attempted and REVERTED in that
    same batch.** Moving `_RestoringScreenState` into `restoring/state.dart` leaves the head file
    at 63 lines and immediately breaks: **5 `line_range` citations in `docs/sot_registry.yaml`**,
    `check_reader_manifest_complete.dart`, and `restoring_screen_timeout_test.dart` — because a
    dozen registry entries and several source-grep tests point at line numbers INSIDE this file.
    Re-anchoring all of them is the actual owed work, and it is its own batch. Landing a
    half-migrated registry to save one refactor trades contained hygiene debt for live correctness
    risk.
  - One thing that batch DID make safe: `test/helpers/read_screen_source.dart` gained
    `readLibrarySource()` / `readRestoringScreenSource()`, which resolve parts by parsing the head
    file's own `part` directives instead of a hardcoded folder map. **17** test files source-read
    this screen (the figure carried in earlier sessions was "4"); they now follow a split
    automatically rather than silently reading a subset.
- **Prior verification**: 2026-08-05 (`wc -l` = 791 on `repo-gate-pattern-sweep`; allow-list entry
  removed in the same commit; `check_god_screen_max_lines.dart` passes with the file no longer
  exempt)
- **UPDATE 2026-08-05** · `repo-gate-pattern-sweep`, diagnose `e7c3b9`. A comment trim took the
  file 824 → 791, so the allow-list entry was removed — the gate protects this file again on its
  own terms. **This did not do the owed work.** No code moved, no file was created; the trim was
  comments only (proven byte-identical in code by strip-and-compare, twice). The fix shape below
  is untouched and this OI stays OPEN, narrowed to it. Two things to carry forward: (a) that
  batch's plan-review record claimed removing the entry would *close* OI-88 — it was wrong and is
  corrected in the same commit as this update; (b) 791 leaves **nine lines** of margin, which is
  precisely the condition the allow-list's own `graduation_screen` note records as having created
  OI-84 (it sat six under, so a fix could not touch it at all). The next change to this file will
  most likely have to do the split first rather than trim further.
- **Identified**: 2026-08-03 · `restore-onboarding-signin-fix` batch. Diagnose `a3f6d9`'s fix
  (local-onboarded-flag stamp at all three paths to `/home` in `RestoringScreen`) added 24 lines
  net after comment-trimming, pushing the file from 800 to 824 lines — 24 over Gate 43's ceiling.
- **Risk class**: god-screen / tech-debt ladder regression — same class as OI-84
  (`graduation_screen.dart`).
- **What happened**: `restoring_screen.dart` sat exactly at the 800-line ceiling pre-diff (never a
  C3/C4 target). The a3f6d9 fix could not land without tripping Gate 43. Comments were trimmed to
  the minimum non-obvious "why" first (saved ~15 lines); the remainder is irreducible without
  either restructuring the file or resorting to single-line `if` statements inconsistent with the
  rest of the file's style. Added to the gate's transitional allow-list
  (`scripts/check_god_screen_max_lines.dart`) on explicit founder authorization in chat.
- **Why this is tracked rather than closed**: same rationale as OI-84 — the allow-list's own header
  says it "MUST shrink to empty when the audit ladder closes". An eighth entry with no owed-work
  record would quietly reverse that direction. This OI is that record.
- **Fix shape (revised 2026-08-10 — the easy half is DONE)**: the two named extraction candidates
  (`_healAfterRestoreInBackground`, `_AnimatedDots`) shipped in `1e981c82` as `part` files under
  `lib/features/auth/screens/restoring/`. The allow-list entry was already removed on 2026-08-05.
  **What remains is the state-class split, and its cost is the citation re-anchoring, not the
  move:**
  1. Move `_RestoringScreenState` into `restoring/state.dart` as `part of '../restoring_screen.dart'`
     (mechanical; the head file keeps its `*_screen.dart` name so it stays inside Gate 43's
     filename regex — deliberately unlike `active_workout/screen.dart`, which the regex does not
     match at all).
  2. Re-anchor **every** `docs/sot_registry.yaml` entry whose `file:` is `restoring_screen.dart` —
     there are ~5 with `line_range`s plus a dozen `forbidden_patterns` exemption rows.
  3. Fix `check_reader_manifest_complete.dart` and `restoring_screen_timeout_test.dart`, both of
     which key off content that moves.
  4. Verify with `sot_registry_completeness_test.dart` (the Gate-7 mirror that catches
     `line_range` overruns) and `reader_manifest_exhaustiveness_test.dart`.
  Sequence matters: do this BEFORE any other change to the file, because there is no margin left
  to absorb one.
- **Blast radius estimate**: `account` (`restoring_screen.dart` is on the auth post-auth-boot path);
  no migration, no schema.

## OI-90 — `GuardedBox.empty`'s "reads serve empty" is bypassed by the seven plain `Box` getters (P2)

- **Status**: OPEN
- **Blocked on**: nothing — but the reader-vs-writer split below must be measured before a fix is
  scoped, and that measurement is the first unit of work.
- **Verified**: 2026-08-04 (call-site counts below produced by direct grep; the getter bodies and
  the throw site re-read directly)
- **Identified**: 2026-08-04 · the B-pass review of the Unit 1 onboarding session-guard batch
  (diagnose d4e8a2). Deliberately NOT folded into that batch — adding an unrelated
  core-services change to a diff that had just passed ×2 review + B-pass would have invalidated
  the review it just passed.
- **Risk class**: cross-account guard / auth-transition resilience — same family as b8e3f1
- **What's wrong**: b8e3f1 established the contract that during the auth/Hive disagreement window
  (authenticated, Hive owner still null) a user-scoped box **serves empty on reads and throws loud
  on writes** — reads degrade to an empty state, only writes fail. That contract is implemented on
  `GuardedBox`. But all seven plain `Box` getters at
  `lib/core/services/hive_service.dart:225-231` are defined as
  `Box get userBox => userBoxGuarded.rawBox;` (and the same for workout/nutrition/health/custom/
  coach/notifications) — and `GuardedBox.rawBox`
  (`lib/core/services/guarded_box.dart:170-176`) throws
  `StateError('GuardedBox.empty: rawBox unavailable during auth/Hive disagreement')`
  unconditionally when the stub is in play. So any caller on a plain getter gets a **throw on a
  READ**, which is precisely what b8e3f1 exists to prevent.
- **Scope (measured, and deliberately incomplete)**: `HiveService.instance.<box>` plain-getter
  call sites under `lib/` — userBox 38, workoutBox 48, nutritionBox 20, healthBox 26, customBox
  17, coachBox 22, notificationsBox 8 = **179 total**, against **14** uses of the `*Guarded`
  getters. ⚠ That 179 counts reads AND writes together; writes SHOULD throw, so it is an upper
  bound on the affected surface, not the finding's size. Splitting read-vs-write across those 179
  is the first thing the fix needs and has not been done.
- **Why it likely hasn't bitten visibly**: the disagreement window is short (~50-500 ms on
  signOut+signUp transitions), and `app_router._authRedirect` routes an authenticated-owner-null
  session to `/restoring` before most screens mount. So this is a latent resilience gap, not a
  standing breakage — consistent with b8e3f1 having been found via a blank-Home crash rather than
  a broad outage.
- **Fix shape (not yet attempted)**: measure the read/write split across the 179 sites; then
  either migrate read call sites to the `*Guarded` getters, or give `rawBox` a read-safe sibling
  that returns an empty view instead of throwing. Either way it needs the same behavioral
  treatment as b8e3f1 — a test driving a real authenticated-owner-null window and asserting reads
  degrade rather than throw — plus a kill-switch, since this touches the cross-account guard.
- **Blast radius estimate**: `platform` (`lib/core/services/hive_service.dart` +
  `guarded_box.dart` are core session/auth infrastructure); no migration, no schema.

## OI-93 — a deployed Edge Function can lag the repo indefinitely; the parity test that would notice compares repo-to-repo (P2)

- **Status**: OPEN
- **Blocked on**: nothing. The mechanism is understood and was measured, not inferred. Building
  the detection is the work.
- **Verified**: 2026-08-05 (found by measuring the repo-vs-live delta of `log-client-error` during
  its authorized deploy; live source read directly via the management API, both before at v10 and
  after at v11)
- **Identified**: 2026-08-05 · while deploying `log-client-error` under explicit founder
  authorization
- **Risk class**: silent server/client contract drift — observability lane specifically
- **What's wrong**: `test/contracts/high_priority_op_types_parity_test.dart` pins the Dart client
  list (`lib/core/services/error_telemetry.dart:86`) against the Edge Function's
  `HIGH_PRIORITY_OP_TYPES` **as it exists in the repo**. Its own header even documents the missing
  step — "Fix path when this test fails: … 3. Server-side: redeploy `log-client-error` Edge
  Function" — but a repo-to-repo source-grep is green whether or not that redeploy ever happened.
  Nothing anywhere compares repo source to deployed source.
- **The measured instance**: live `log-client-error` sat at **v10 since ~2026-06-18**. Three
  commits landed on `index.ts` after that. At the moment of the 2026-08-05 deploy the live
  allowlist ended at `streak_freeze_lapse_reset` and was missing **7** op-types — 4 from Hermes C8
  (`e33c39e4`, 2026-07-30) and 3 from Unit A / OI-83 (`5131244e`, 2026-08-03). Every one of those
  events was being classified LOW server-side, i.e. droppable once a user passed the 2000/day
  budget, which is the exact silent-drop failure the priority lane was built to prevent.
- **Why it is easy to miss**: the drift is invisible from inside the repo. `flutter test`, the
  pre-commit gates and CI were all green throughout the seven weeks, because every one of them
  reads the repo. The only witness is the live project.
- **Two prior instances of the same class** (this is the third): OI-73 — ~10 Edge Functions still
  running the pre-`9ab9f42b` cron auth gate; and the `restore-user-snapshot` redeploy note at
  `open_issues.md:481`. Both are "deployed artifact lags committed source, noticed by hand."
- **Fix shape (not yet attempted)**: a check that reads deployed Edge Function source via the
  management API (`GET /v1/projects/<id>/functions/<slug>`) and diffs the contract-bearing
  constants against the repo. Two honest constraints to design around: it needs a management-API
  token, so it cannot run in the ordinary pre-commit path and probably belongs in CI with a
  secret, or in `/build-apk`'s gate set; and it must not fail closed on unrelated formatting, so
  the comparison should target named constants rather than whole files. A far cheaper first
  version — a release-checklist line item that lists every Edge Function whose repo source has
  commits newer than its deployed version — would have caught this instance and needs no new
  parsing at all.
- **Blast radius estimate**: the gate itself would be `feature` (a script plus CI wiring). The
  drift it detects is not — this instance sat on the telemetry lane, and OI-73's sits on cron
  auth.

- **FOURTH INSTANCE, 2026-08-08 — same function again, inside a single batch.** During
  `post38-auth-fixes` slice-0 scoping: deployed `log-client-error` **v12** carries a FIVE-entry
  `PRE_AUTH_OP_TYPES`; the repo source carries **six**. Round-1 review of that same batch added
  `auth_send_phone_otp_failed` — the one pre-auth op_type that was already emitted signed-out and
  therefore still 401'd — and the redeploy never happened. Measured by decoding
  `.claude/_payload_log-client-error.json` as UTF-8 and diffing against the worktree source
  (18334 chars deployed vs 19253; the allow-list block is the sole difference). Latent, not
  live-broken: `_kEnablePhoneEnlist = false` (`lib/features/auth/screens/sign_in_screen.dart:27`)
  makes `signInWithPhone` unreachable, so nothing emits that op_type today.
  What this instance adds to the case: the drift opened and went unnoticed **within one batch,
  between a review round and the commit** — not over seven weeks. So the "release-checklist line
  item" cheap version above would NOT have caught it; the window was hours, not weeks. Recorded
  in `docs/diagnoses/2026-08-06-preauth-failures-unloggable-b6e4f2.md` tier 6.
  ⚠ Note on how it was found: the first diff read the payload with Python's `open()`, which
  defaults to cp1252 on Windows, producing mojibake that looked like an `emit_payload.js`
  encoding bug. It is not — that script reads `'utf-8'` at both sites (`:123`, `:188`). Decode
  explicitly before concluding anything about deployed bytes.

## OI-94 — `anonKey` is deprecated; production still passes it to `Supabase.initialize`

- **Status**: OPEN
- **Verified**: 2026-08-05 — surfaced by the analyzer immediately after the supabase_flutter
  2.12.4→2.17.1 bump in this batch; the call site was read directly, not inferred.
- **Identified**: 2026-08-05 · `deps-board-equipment` batch (the OI-57 #16 merge)
- **Blocked on**: nothing technical to *start*, but it needs a founder/dashboard step — see below.
- **What it is**: `supabase_flutter` now deprecates `anonKey` in favour of `publishableKey`
  ("anonKey will be removed in a future major version"). The production call site is
  `lib/core/services/supabase_service.dart:51`. Six test call sites carry the same deprecation
  (`password_reset_redirect_flow_test.dart:334`, `ai_proxy_test.dart:40`, `pgvector_test.dart:51`,
  `lt_journey_plan_export.dart:122` + `:127`, `supabase_test_helper.dart:66`).
- **Severity is genuinely low, and saying so precisely matters**: it is `info`-level, the parameter
  still works on the whole 2.x line, and removal lands in 3.x. Nothing is broken today.
- **Why it was NOT folded into the bump that surfaced it**: the migration is not a rename. It
  needs a *different key* issued from the Supabase dashboard (`sb_publishable_…`, not the legacy
  anon JWT), which means `.env` on every dev machine, the CI secret, and the Vercel web build all
  change together — an auth-configuration change with a founder/dashboard dependency. Bundling
  that into a dependency bump would have put a config change to the auth boot path inside a commit
  whose whole verification story is "the client library moved." Recorded with a reason rather than
  done silently or dropped silently.
- **Fix shape**: issue the publishable key in the dashboard → add it alongside the existing var
  (do not swap in place) → switch `AppConstants` + `supabase_service.dart:51` → verify auth boot on
  device AND on web → then retire the old var from `.env`/CI/Vercel. The test call sites can move
  in the same pass.
- **Blast radius estimate**: `account` — it is the auth client's boot credential. Would want the
  ≥account review and an APK + live-web check, exactly like the bump that surfaced it.

## OI-95 — a kill-switch is only reachable in DEBUG builds, so no flag can be reverted without an APK respin

- **Status**: OPEN
- **Verified**: 2026-08-06 — found by the round-2 reviewer of the `deps-board-equipment` batch and
  re-confirmed by direct read, not accepted on the reviewer's word.
- **Identified**: 2026-08-06 · `deps-board-equipment` (the e2d6b8 equipment-exclusions flip)
- **Blocked on**: nothing technical. It needs a PRODUCT decision on *where* an operator switch
  belongs (see below) before any code.
- **What it is**: every `PlanEngineFlags` kill-switch lives in the local, unsynced `configBox`.
  The only in-app writer of any of them is `DevPanelScreen`, and `app_router.dart:336` registers
  `/dev` behind `if (kDebugMode)` — so the whole panel is compiled out of
  `--flavor prod --release`. `grep -rn "RemoteConfig" lib/` finds nothing but
  `sync_service.dart:254`'s comment confirming none exists.
- **Why it matters**: §4.6's feature-flag protocol requires the old path stay "reachable when the
  gate is closed". In a shipped APK it is not reachable — reverting ANY flag requires a code
  change plus a full APK respin and store round-trip. The protocol's rollback promise is
  therefore satisfied in the repo and not on the device, which is the gap that matters.
- **Surfaced by, but NOT specific to, e2d6b8**: the equipment-exclusions flip wired a dev-panel
  toggle (`_toggleEquipmentExclusions`) and its closure entry initially claimed that made the
  kill-switch operable. Round 2 showed that is true only in debug. The same is true of
  `enable_hold_weeks` (deleted 2026-11-16 by OI-175's flip) and every one of the thirteen OI-53 flags (all flipped; OI-53 closed 2026-11-16 by generator step 4, whose `disable_volume_titration` / `disable_plateau_escalation` toggles are debug-only too) — this is architectural.
- **Fix shape (needs the product call first)**: the honest options are (a) an `/admin`-gated
  operator screen — `/admin` IS registered unconditionally (`app_router.dart:344+`) and is
  founder-gated by `ADMIN_USER_IDS`, so a flag panel there would be release-reachable without
  exposing plan-engine internals to users; or (b) a genuine server-side remote config, which is
  a much larger piece and would also give staged rollout. (a) is small and closes the immediate
  gap; (b) is the real capability. Do NOT expose kill-switches on a user-facing settings screen.
  ⚠ (a) depends on OI-54 — whether `/admin` is actually reachable for the founder has never been
  confirmed.
- **Accepted risk in the meantime** (recorded as a judgement, not a fact): the flags gated this
  way change plan CONTENT, not crash-safety or data integrity, so respin latency is tolerable.
  That reasoning would NOT hold for a flag guarding auth, payment or sync.
- **Blast radius estimate**: `feature` for (a); `platform` for (b).

## OI-96 — community promotion has TWO mechanisms and the trigger may starve the cron's copy step (P2)

- **Status**: OPEN
- **Blocked on**: a PRODUCT decision — which mechanism owns promotion. The mechanism is understood
  and read from live state; what to DO about it is not a mechanical call.
- **Verified**: 2026-08-07 — both definitions read directly (the trigger from live `pg_proc`, the
  cron from source), and the live counters queried. See the evidence block below.
- **Identified**: 2026-08-07, while closing OI-82 (diagnose `d5b8c2`). Filed rather than fixed
  inside a vote-tally cleanup, per the round-2 plan-review note that the cron/trigger relationship
  "is not established anywhere".
- **Risk class**: two writers, one concept — the SoT class root `CLAUDE.md` §4.1 names as the
  default suspect.
- **What's wrong (read, NOT observed — see the live-state caveat)**: `community_review_queue`'s own
  registry entry says items auto-promote "via the SECURITY DEFINER trigger
  `trg_auto_approve_community` **and** the `promote-community-item` cron (both BYPASSRLS)". They do
  different things and interact badly:
  - **The trigger** (`public.auto_approve_community_item()`, read live from `pg_proc`) fires on an
    approve vote, counts `community_reviews`, and at `approve_count >= 10` sets
    `user_custom_foods.approved = true` / `user_custom_exercises.approved_for_library = true` on the
    SOURCE row. It does NOT copy anything into the public library and does NOT notify.
  - **The cron** (`promote-community-item`) tallies the same votes with the same threshold of 10,
    then for each item over threshold fetches the source row and **`if (source.approved === true)
    continue; // already promoted`** — before the step that copies into `food_database` /
    `exercise_library` and calls `notifySubmitter`.
  Read literally, the trigger always wins: it flips the flag synchronously on the 10th vote, so by
  the time the daily cron runs, every qualifying row is already `approved = true` and is skipped.
  The copy-into-library and submitter-notification steps would then never execute, and no community
  item would ever reach the public library — while both mechanisms report success.
- **⚠ UNPROVEN, and that is stated deliberately**: with **0 approve votes ever cast** the
  interaction has never been exercised, so this is a reading of two definitions, not an observed
  failure. Do not treat it as confirmed until it is reproduced (cast 10 approve votes against one
  item on a branch, then run the cron and check whether a `food_database` row appears).
- **Live state 2026-08-07** (`dedsavbjuwgarrhphgnl`): `community_reviews WHERE vote='approve'` = 0;
  `user_custom_foods WHERE approved` = 0; `user_custom_exercises WHERE approved_for_library` = 0;
  `food_database WHERE source='community'` = 0; `exercise_library WHERE source='community'` = 0.
  The whole surface is dormant, which is why this is P2 and not P0 — it bites the first time the
  feature is genuinely used.
- **Second, separable finding — a traceability gap**: `auto_approve_community_item()` is defined
  **cloud-only**. No migration in `supabase/migrations/` creates it; the only repo references are
  `053`/`090`/`091` ALTERing or REVOKEing something that must already exist, and `092`. Its body is
  recoverable solely by querying `pg_proc`, so a reviewer reading the repo cannot see the threshold,
  the columns it writes, or that it is SECURITY DEFINER. Whatever is decided about the mechanism,
  the definition should be captured in a migration so the repo stops under-describing live schema.
- **2026-12-03 (OI-568):** the CLIENT's community pull (`syncCommunityItems`, own-only RLS: it could only read the user's own approved rows) was removed, so nothing on the client pretends to deliver an approved item to other users. How an approved item reaches OTHER users' libraries (the `promote-community-item` copy into `food_database` / `exercise_library`, or a service-role feed the client reads) is exactly the decision below.
- **Product question to answer first**: should the trigger own promotion (and then the cron's
  copy/notify steps need to stop keying off `approved`), or should the cron own it (and then the
  trigger should not pre-empt the flag)? One mechanism should own the transition; today two claim it.
- **Blast radius estimate**: `platform` — a fix touches an Edge Function and probably a migration
  defining/altering a SECURITY DEFINER function. Note the `security definer` content rule
  (`blast_radius_content_rules_lib.dart`) escalates any `supabase/migrations/**.sql` whose TEXT
  matches `/security\s+definer/i`, comments included — writing that phrase in the migration, even in
  a comment, self-escalates the change to `catastrophic`. Plan for that or phrase around it
  deliberately; do not discover it at push time.

## OI-97 — five PaywallSheet labels fall through to generic copy (P3)

- **Status**: OPEN
- **Blocked on**: nothing — mechanical, but it is copy work, so it wants the Wardroom brand soul
  loaded (§0.3) rather than a mechanical string drop.
- **Verified**: 2026-09-26 — 2 live mismatches, not 5: `'AI Weekly Report'` (`reports_screen.dart:1011`) vs `case 'Weekly AI Report'` (`paywall_sheet.dart:151`); `'AI Body Composition Assessment'` (`edit_profile_screen.dart:1657,1700`). `'PRO'`/`'PRO Upgrade'` are deliberate generic sentinels; `'Readiness Trends'` has no call site (readiness went free).
  PRIOR (kept verbatim): 2026-08-07 — `_featureSubtitle`'s switch read directly against every
  `showPaywallSheet` call site in `lib/`.
- **Identified**: 2026-08-07, while fixing OI-76's paywall half (diagnose `a7e3d1`). OI-76's own
  call site was the worst instance (it passed a snake_case id and rendered
  "progress_photos is a PRO feature"); these five are the residue on call sites that fix did not
  touch, and are recorded so the class is not mistaken for closed.
- **What's wrong**: `paywall_sheet.dart` `_featureSubtitle` switches on display strings and returns
  a feature-specific benefit line, else the default *"Upgrade to PRO and unlock your full
  potential."*. Five labels reach it with no matching `case` and therefore show generic copy on a
  screen whose entire job is to convert: `'PRO'`, `'PRO Upgrade'`,
  `'AI Body Composition Assessment'`, `'Readiness Trends'`, `'AI Weekly Report'`.
  Note `'AI Weekly Report'` is a near-miss — the switch has `case 'Weekly AI Report'`, a word-order
  difference, which is exactly the kind of drift a `default:` arm hides.
- **Why it is P3 and not lower**: no user sees a wrong claim, only a weak one. But the default arm
  silently absorbs typos, so this is also the mechanism by which a future renamed feature loses its
  copy without anything failing.
- **Fix shape**: add the five cases; consider whether the labels should be constants shared with the
  call sites so a rename cannot silently fall through again (the deeper fix, and the only one that
  stays fixed).
- **Blast radius estimate**: `feature` — one widget, copy only.

**UPDATE 2026-09-26 (backlog triage + `ci-green-batch-a`):** Scope is now the two labels above plus shared label constants (the entry's deeper fix). Copy must follow the Wardroom brand soul (`lib/shared/widgets/wardroom/CLAUDE.md`).

## OI-141 — retire the notification-preferences snapshot fallback once APK +39 is adopted (P3)

- **Status**: OPEN
- **Blocked on**: APK +39 adoption — a founder release decision, not a code state. Nothing
  technical blocks the removal itself; the code is written and marked.
- **Verified**: 2026-08-26 — filed as the tracked half of OI-98's fix, per §4.6's provision that
  an old path whose roll the founder schedules later is tracked on the board, never left as an
  intention.
- **What survives, and why**: OI-98 moved notification preferences to
  `user_preferences.notification_preferences`. Two pieces of the old path were deliberately KEPT
  so client and server deploys did not have to be ordered:
  1. **Client** — `compileDailySnapshot` (`sync_service.dart:899`) still emits the key into
     `snapshot_json`, but ONLY when the device has a local record (it omits it entirely
     otherwise, which is what stopped a reinstalled device asserting an all-enabled default).
  2. **Server** — `_shared/notification_prefs.ts` reads the column first and falls back to the
     newest snapshot row **only for users the column does not answer for**.
- **Why they must retire TOGETHER**: removing the server fallback alone would strand every user
  still on APK +38 — they would read ABSENT ⇒ SEND, taking honoured users from 2 of 5 to 0 of 5.
  Removing the client emission alone would strand a +39 user whose column write failed. Both are
  marked in code with the same retirement note so neither can be removed without the other being
  noticed.
- **The trigger, stated so it is checkable**: +39 adoption sufficient that the snapshot path is
  dead weight, AND a re-run of the zero-`false`-values query immediately before the removal:
  ```sql
  select count(*) from user_daily_snapshots d, jsonb_each(d.snapshot_json->'notification_preferences') e
  where d.snapshot_json ? 'notification_preferences' and e.value->>'enabled' = 'false';
  ```
  It was **0** when OI-98 shipped, which is what made the cutover lossless. It stops being 0 the
  moment a user on +38 turns something off, and at that point the fallback is carrying real data
  and must not be dropped without reading it first.
- **What to remove when it fires**: the client emission + `emissionMap()`'s padding + the
  `pushSnapshot()` call in `NotificationPrefsRepository.write` that exists only to feed it; the
  server fallback block; the `legacy_fallback:` stanza in `docs/sot_registry.yaml`; and the
  `notification_preferences` entry under `extra_server_written_keys:` in
  `docs/snapshot_contract.yaml`. ⚠ `emissionMap()`'s removal retires the sole send-side pin on
  **OI-76/a7e3d1** (PRO-locked keys must never be scoped out of what is sent) — re-express that
  against the column writer rather than deleting it.
- **Blast radius estimate**: `platform` — `_shared/**` plus `lib/core/services/sync/**`.

## OI-111 — the stale-`userId` sink guard covers the nutrition fan-out only; ~26 sibling sinks share the shape

- **Status**: OPEN
- **Blocked on**: nothing — this is bounded work, not a decision
- **Verified**: 2026-08-07 (grep below run against `post38-auth-fixes`)
- **Filed by**: round-1 review of `post38-auth-fixes`, which caught that the e5c2d1 diagnose-doc
  claimed this OI had already been filed when it had not. Filing it for real is the fix for that
  claim — a scope statement closed against a tracker entry that does not exist is a deferral to
  nowhere (`feedback_spawn_task_chip_not_durable`).
- **What e5c2d1 actually fixed**: `SyncService.ownerChangedSince(ownerId)` is now checked at the
  WRITE SINK in `sync_nutrition.dart` — all four of that file's sinks (`nutrition_logs`,
  `nutrition_log_items`, `water_logs`, `user_saved_meals`). The RESTORE half is global, because
  its guard lives in the shared between-step check (`restoreAbortedFor`).
- **What remains**: every other sync fan-out method resolves the owner id once — at its own entry
  or in a caller that passes it down — and then carries it across awaits to a cloud write.
  `grep -rn "'user_id': userId" lib/core/services/sync/` finds the sibling sinks across
  `sync_workout`, `sync_health`, `sync_profile`, `sync_coach` and `sync_community`.
- **Why it matters**: the observed incident was caught by RLS (22 × 42501), which is the LAST
  line of defence, not the intended one. The same race with the opposite interleaving — captured
  id equal to the NEW user while the ROWS came from the previous user's Hive box — satisfies
  `auth.uid() = user_id` and is written, and Postgres cannot distinguish that from a legitimate
  write. So the unguarded sinks are a silent cross-account-write risk, not just a noise source.
- **Fix shape**: mechanical sweep — `if (ownerChangedSince(userId)) return;` immediately before
  each cloud write, plus a case in
  `test/contracts/session_owner_inflight_guard_behavioral_test.dart` per domain. Consider a
  `check_*.dart` gate that flags a `'user_id': userId` sink with no preceding guard within N
  lines, so the sweep cannot silently regress (§4.11 gates-before-refactor).
- **Blast radius estimate**: `platform`.

## OI-110 — ~90 diagnose-docs cite a `sot_registry_entry:` concept that does not exist

- **Status**: OPEN
- **Blocked on**: nothing — bounded, mechanical work. Gate 44 already prevents new instances.
- **Verified**: 2026-08-08 (`dart run scripts/check_sot_registry_citations.dart` reports the
  count live on every run; it is not a hand-written snapshot)
- **Identified**: 2026-08-08 · while building Gate 44 during `post38-auth-fixes` slice 0
- **Risk class**: documentation integrity — a citation that resolves to nothing
- **What's wrong**: `scripts/validate_diagnose_doc.dart` — the validator every diagnose-doc must
  pass — contains **zero** references to the SoT registry. It checks the `sot_registry_entry:`
  field is present and non-empty; it has never checked the value RESOLVES. Across 370 tracked
  docs that has accumulated **~90 unresolved identifier-shaped citations across 82 distinct
  names** since 2026-05-03, plus **29** citations written as free prose that no tool can
  adjudicate at all.
- **Why a dangling citation is worse than an absent one**: §4.1's writer/reader discipline sends
  you to the registry to find the contract. Finding nothing reads as "this concept was never
  registered" rather than "this doc named something that does not exist" — so the reader
  concludes the CODE lacks a contract when the real defect is in the doc.
- **What is already done**: Gate 44 (`scripts/check_sot_registry_citations.dart`, pure logic in
  `scripts/sot_citation_lib.dart`, test `test/contracts/sot_registry_citations_test.dart`) hard-
  fails any doc dated >= `2026-08-01` whose citation does not resolve, and reports the older
  backlog as a live WARN count. Scoped by date because a repo-wide hard fail would have been
  unsatisfiable on day one, which is how gates end up bypassed
  (`feedback_mistake_claimed_gate_unsatisfiable.md`).
- **Fix shape**: walk the 82 distinct dangling names. Each resolves to one of three: a registry
  concept that was RENAMED (repoint the citation), a concept that genuinely should exist, or a
  doc where no concept applies (use `not_applicable`).
  ⚠ Adding a concept is NOT cheap any more: **Gate 42 flipped STRICT on 2026-08-07**, so a new
  entry needs a real `behavioral_test_path:` or `presence_only: true` with a documented reason.
  The `behavioral_test_required: true` backlog marker was REMOVED and is now itself a hard
  blocker. An earlier draft of this entry said otherwise — written from a CLAUDE.md read that
  was one day stale. Budget a behavioral test per added concept, not a placeholder.
  Then move `citationCutoff` back and delete the backlog branch —
  the gate graduates to `--strict` by default. Normalising the 29 prose citations to a bare
  identifier or a sentinel closes the gate's remaining blind spot.
- **Blast radius estimate**: `feature` (docs + a constant), though it touches many files.

## OI-113 — the anon telemetry lane's daily budget is a non-atomic count-then-insert

- **Status**: OPEN
- **Blocked on**: nothing
- **Verified**: 2026-08-09 (B-pass on `d4a8de00`, reviewer read the deployed function source)
- **Identified**: 2026-08-09 · raised by the B-pass reviewer as an un-filed caveat rather than a
  finding, because it is not a regression from that commit
- **Risk class**: soft rate limit presented as a hard one
- **What's wrong**: `log-client-error`'s anon lane counts existing rows and then inserts, with no
  DB-side reservation or trigger — unlike this codebase's own ai-proxy reservation pattern. Under
  concurrency the effective ceiling exceeds `ANON_DAILY_RATE_LIMIT = 200`. It is now reachable
  with only the public anon key, which is what makes it worth writing down.
- **Why it is not urgent**: the lane is allow-list-only (six op_types, all `_failed`), is forced
  non-high-priority so it cannot bypass the priority budget, and writes `user_id NULL` rows that
  the authenticated RLS policy still refuses. The exposure is noise volume, not authz.
- **Fix shape**: either a Postgres-side reservation (the ai-proxy pattern) or accept the soft cap
  explicitly and say so in the function header, so nobody later reads 200 as a guarantee.
- **Blast radius estimate**: `platform` (Edge Function + possibly a migration).

## OI-114 — `.claude/deploy_via_api.js` cannot be unit-tested, so its logic is only ever proven by hand

- **Status**: OPEN
- **Blocked on**: nothing
- **Verified**: 2026-08-10 (read the file; confirmed the top-level IIFE and CI's node absence)
- **Identified**: 2026-08-10 · while fixing `a7c3f9` (two defects in this same script)
- **Risk class**: untestable tooling on the production-deploy path
- **What's wrong**: the script ends in a bare top-level `async` IIFE with no `require.main === module`
  guard and no `module.exports`, so importing it *attempts a deploy*. Its pure logic —
  `SMOKE_TOLERATED_CODES`, `provenanceSha`, `isHighPriority`-style helpers — therefore cannot be
  exercised by any automated test. Compounding it, `.github/workflows/test.yml` provisions **deno
  only** (lines 108/125), never node, so even a hand-written JS test would not be gated by CI.
- **Evidence it matters**: `a7c3f9` fixed two defects here that had shipped through at least the v11
  and v12 deploys of `log-client-error` unnoticed. Both were proven by *extracting source text and
  eval-ing it* — a technique that works but tests a copy of the parse, not the module. The
  `log-client-error` Edge Function this tool deploys already solves exactly this, with
  `if (import.meta.main) serve(handler)` plus explicit test exports; the deploy tool never adopted
  the same pattern.
- **Fix shape**: wrap the IIFE in `if (require.main === module)`, add `module.exports` for the pure
  helpers, add a node test, and add a `node --test` step to CI (or port the helpers to Dart so the
  existing `flutter test` gate covers them). Deliberately NOT bundled into `a7c3f9`: changing the
  execution model of the script that had just performed a live production deploy, in the same commit
  that fixes the defects that change would test, is the wrong order — the guard lands first and
  standalone, per §4.11.
- **Blast radius estimate**: `feature` (`.claude/` + `.github/workflows/`), but the *consequence* of
  a defect in this file reaches production deploys.
## OI-99 — Gate 26 has no `docs/` zone, and the destination files OI-91 rewrote into are themselves not immune to dead/wrong `CLAUDE.md §N` citations (P3)

- **Status**: OPEN
- **Blocked on**: nothing technical. Needs its own false-positive analysis before a fix, same
  reason OI-91's code zone didn't reuse the markdown zone's bare-section pattern — prose docs
  likely cite external specs/RFCs differently than code comments do, and that has to be measured,
  not assumed.
- **Verified**: 2026-08-08 — B-pass on branch `oi91-claude-md-citations`, dispatched as part of
  landing OI-91. Found by reading `docs/architecture/ai.md` directly, not by extending the gate.
- **Identified**: 2026-08-08 · B-pass review of branch `oi91-claude-md-citations` (diagnose
  `b2f7a4`).
- **Risk class**: docs-rot / broken agent navigation — same class as OI-91, different zone.
- **What's wrong**: `scripts/check_claude_md_citations.dart`'s two zones (markdown contract files;
  code comments under `lib/ test/ scripts/ supabase/ integration_test/`) both stop short of
  `docs/**`. That is a real gap specifically because OI-91 made it one: 96 of the 138 citations
  that batch rewrote now point INTO `docs/architecture/*.md`, and those destination files carry
  their own `CLAUDE.md §N` citations, un-scanned by either zone. A live instance was found by
  reading, not grepping: `docs/architecture/ai.md:40` cited "CLAUDE.md §6 rule 1" — old §6 was the
  coding rules, current §6 is unrelated (MULTI-TIER COVERAGE PROTOCOL) — the exact "wrong-but-live"
  shape OI-91 spent its effort finding and fixing elsewhere. That specific instance (plus two
  softer ones in `docs/reference/food-database.md` and `docs/reference/directory-structure.md`)
  were fixed on the spot in the same commit as this filing; the STRUCTURAL gap — nothing stops the
  next one from appearing — is what stays open.
- **Fix shape (not attempted)**: extend Gate 26 with a third zone over `docs/architecture/**`,
  `docs/reference/**`, `docs/naming_conventions.md`, `docs/playbook/**`, mirroring the code zone's
  anchored-pattern approach (`CLAUDE\.md.{0,3}§N`, not bare `§N`) — but first measure how many bare
  section tokens exist in that zone and what fraction are false positives, the same survey OI-91
  did for code before committing to the anchored shape. Land report-only per §4.11, baseline, then
  flip to hard-fail.
- **Blast radius estimate**: `feature` (docs-only; no migration, no schema, no application code).

## OI-100 — `prior_art_checked:` needs to reference a VERIFIED artifact, not be free text — §4.1.5 has now been skipped twice, the second time inside the batch built to prevent it (P1)

- **Status**: OPEN
- **Blocked on**: nothing technical. The design below is settled; it needs implementation plus the
  fixture updates it forces.
- **Verified**: 2026-08-11 — round-2 context-blind review of branch `safe-push-verifier`, plus
  direct counts by the main thread (110 records, 42 with `date:`).
- **Identified**: 2026-08-11 · ×2 plan review of `safe-push-verifier`.
- **Risk class**: process-discipline decay — the recurrence class `ci-speedup.closure.yaml` CI-10
  already documents.
- **What's wrong**: CI-10 recorded a full plan → ×2 review → B-pass → implement → merge → red CI →
  revert cycle spent re-deriving an option this repo had measured and rejected 15 days earlier,
  because the §4.1.5 bug-history lookup was never run. The remedy proposed at the time was a
  `prior_art_checked:` field on the plan-review record. **It happened again during the very batch
  that proposed that field**: the dispatched §4.1.5 subagent was stopped and never reported, the
  plan proceeded anyway, and then asserted in writing that the lookup "paid for itself". It had not
  run. That is the point: the CI-10 failure was a **false assertion**, and a free-text field
  receives the same false assertion. As designed it would be, in the reviewer's words, "a habit
  with a checkbox" — strictly weaker than every other field on that gate, since `bpass:` and
  `hermes:` already carry anti-fabrication backing.
- **Fix shape (design settled, not attempted)**: require `prior_art_checked:` to NAME a committed
  artifact that EXISTS at the merge rev — reusing the `refs` mechanism verbatim at
  `scripts/check_plan_review_record_exists.dart:842-866`, which already does exactly this for
  `bpass_review`/`hermes_report` (file must exist at `atRev` AND contain a line-anchored marker).
  A diagnose-doc, a closure-YAML entry, or a committed grep transcript all qualify.
  **Do NOT make the requirement date-conditional** — that was tried in review and is worse than the
  hole: only **42 of 110** existing records carry a `date:` field at all, so the rule needs an
  implicit "no date ⇒ exempt" clause, and any future record then opts out by omitting one line.
  Self-attested dates are also trivially back-dated. Gate the requirement on the merge commit's
  reachability from a marker commit if a cutover is needed at all.
- **Also required by this fix**: the e2e fixtures at
  `test/scripts/plan_review_record_gate_e2e_test.dart:136-145` and `:222-231` build records with
  today's exact field set and will redden; `test/scripts/gate_input_family_e2e_test.dart:601-622`
  asserts on WHICH failure fires first and can break even while the exit code stays 1;
  `test/contracts/review_gate_staged_content_not_working_tree_test.dart:278,298,315` writes review
  artifacts for the same gate. Rule 21 needs a test that FAILS without the new field — updating
  fixtures is the opposite direction.
- **Blast radius estimate**: `platform` (`scripts/check_plan_review_record_exists.dart` is the
  keystone merge gate).

## OI-101 — Gate 41 (`check_test_runtime_budget.dart`) is shipped, dormant, and points at a destination it was never wired to (P2)

- **Status**: OPEN
- **Blocked on**: a founder scope decision — re-arm or retire. Two named options is precisely why
  this could not ship inside `safe-push-verifier`.
- **Verified**: 2026-08-11 — prior-art sweep + round-2 review of `safe-push-verifier`; skip entries
  read directly at `scripts/pre-commit.sh:222` and `.github/workflows/test.yml:224`.
- **Identified**: 2026-08-11 · the sweep that found this batch was rebuilding it.
- **Risk class**: dormant-gate / false-assurance — a closure ledger says a finding is closed by an
  artifact that never runs.
- **What's wrong**: `scripts/check_test_runtime_budget.dart` landed 2026-05-21 (commit `4d912d3`)
  closing audit finding T9, and has **zero invocation sites**: every one of its ~10 references is a
  skip list, an allowlist, a ledger, or a generated index. `docs/audit/2026_05_20_audit_closures.yaml:485-496`
  says it was "intended for /build-apk skill + CI artifact runs" — grep of `.claude/commands/build-apk.md`
  for it returns **nothing**. This is why a later batch proposed building it again from scratch:
  a shipped-but-dormant gate is invisible to anyone searching for whether the capability exists.
- **Fix shape (not attempted; ~10 files, 4 platform-tier — this is why it is its own unit)**:
  - **If RETIRED**: delete the script; remove skip entries at `pre-commit.sh:222` and `test.yml:224`
    (both platform); remove the Gate 33 allowlist entry at `check_gate_scripts_wired.dart:72-73`
    (platform); remove the grandfathered name at `check_gate_test_ledger.dart:110`; **remove
    `docs/audit/gate_test_ledger.yaml:251` or the build HARD-FAILS** — `gate_test_ledger_lib.dart:274`
    errors on "has a ledger entry but no scripts/$gate on disk" (verified); regenerate
    `docs/audit/GATE_INDEX.md`; fix the generator line `audit_test_pyramid.dart:338` that still
    emits the dead name. **Blocker**: retiring deletes the artifact that closed audit finding T9,
    silently reopening it — which §4.2 forbids. T9 must be re-closed by something else first.
  - **If RE-ARMED**: standalone mode runs `flutter test --reporter json` over the whole suite, the
    exact reason it was allow-listed. `--analyze` mode needs a JSON artifact **CI does not produce**
    (`test.yml:112,369,377` all use `--reporter expanded`), so this also edits `test.yml` (platform).
    Its default budget is 30s/test against a suite whose measured p95 is 38.4s and max 149.0s per
    file — arming at default plausibly reddens `main` immediately. §4.11 also mandates a 24h
    `--warn-only` baseline, which a single-push batch cannot satisfy.
- **Blast radius estimate**: `platform`.

## OI-103 — `safe_push.sh` reports OK from a detached HEAD when given an explicit branch argument (P3)

- **Status**: OPEN
- **Blocked on**: nothing; needs its own small analysis, deliberately not bundled into
  `safe-push-verifier` because no fix had been designed and the stated mechanism was wrong.
- **Verified**: 2026-08-11 — round-2 review of `safe-push-verifier` corrected the earlier claim.
- **Identified**: 2026-08-11.
- **Risk class**: landing-verification (`feedback_git_landing_verification.md`).
- **What's wrong**: `safe_push.sh:64` resolves `LOCAL_SHA` from a branch **name**, so from a
  detached HEAD with an explicit branch argument it pushes that branch's (possibly stale) sha,
  ls-remotes the same name, matches, and reports OK — while the commits you are actually sitting on
  are not the ones that landed. **Correction to the earlier framing**: the NO-argument case is
  already safe — `BRANCH` becomes the literal `HEAD`, `git push origin HEAD` fails on an unqualified
  destination, `GIT_EXIT != 0`, and the script exits 1 loudly. Only the explicit-branch-arg form
  has the misleading shape, and that form is arguably *correct* ("push the branch you named, verify
  the branch you named").
- **Fix shape (not attempted)**: probably a WARNING when `HEAD` is detached and an explicit branch
  arg is given, not an abort — aborting would break the documented 2-positional-arg form
  (`safe_push.sh:12-17`) that exists precisely so callers don't fall back to raw, unverified git.
- **Blast radius estimate**: `platform` (`docs/blast_radius.yaml:158`).

## OI-106 — local `flutter test` runs ~3.9x slower per file than CI, cause unknown (P3)

- **Status**: OPEN
- **Blocked on**: a contamination-free measurement on a quiet machine. Every candidate so far has
  died to a measurement artifact.
- **Verified**: never — this is OI-102's unanswered half, carried forward unmeasured on 2026-08-11.
- **Identified**: 2026-08-11 (as OI-102; re-scoped to OI-106 when ADR-0018 removed OI-102's symptom).
- **Risk class**: developer-cycle-time. No correctness risk.
- **What's wrong**: CI runs 690 files in 417s while local ran 478 in 1114.6s — roughly 3.9x slower
  per file locally, at ~4x the parallelism. Nobody knows why. This was the open question underneath
  OI-102; ADR-0018 removed the *pain* (the suite no longer runs per-commit) without explaining the
  *gap*, so it survives on its own. It still costs real time at every pre-push and every CI run.
- **What has ALREADY been ruled out — do not re-derive** (inherited verbatim from OI-102, which was
  closed 2026-08-11; read that entry for the full evidence):
  - *Optimising the slow files*: distribution is flat. Top 10 files = 8.4%, top 200 = 59.7%.
  - *`flutter test` -> `dart test`*: measured ~18% against a >=50% bar set in advance.
  - *`--concurrency`*: UNPROVEN and the obvious measurement is a trap — the apparent 2.1x died to
    the reverse-order control. Alternating j8/j16 is perfectly aliased with an observed period-2
    oscillation; identify the oscillator BEFORE assigning a swing to either arm.
  - *A "37% fixed per-file startup" figure*: wrong — inferred from spans measured under 8-way
    contention, which include queueing.
  - *Diff-conditional test selection*: rejected in `docs/adr/0013-blast-radius-tiered-gating.md:52-67`.
- **Fix shape (measurement first, no predetermined outcome)**: counterbalanced blocks
  (`j8x3, j16x3, j16x3, j8x3`) or randomised order, n>=5 per arm, on a machine with no subagents
  running, reporting the paired distribution.
- **Interaction**: OI-86 (concurrent `flutter test` runs corrupt each other's Hive state) is the
  named hazard for any concurrency increase; 112 contract files use Hive. It is intermittent, so
  "twice consecutively green" does NOT clear it.
- **Blast radius estimate**: `platform` (any fix touches `scripts/pre-push.sh` or `test.yml`).
## OI-107 — `build-apk.md`'s two inline `gh run list` copies should move onto `scripts/gh_run_lib.dart` (P3)

- **Status**: OPEN
- **Blocked on**: nothing technical. It is deliberately sequenced AFTER the new helper has proven
  itself on a low-stakes call site, not blocked by a missing capability.
- **Verified**: 2026-08-12 — both call sites read directly while building the reconciler; the
  helper they would move onto (`scripts/gh_run_lib.dart`) shipped in the same batch and is
  test-covered.
- **Identified**: 2026-08-12 (post-push CI reconciler batch, branch `ci-reconciler`).
- **Risk class**: duplication / release-gate correctness. No live user risk.
- **What's wrong**: the `gh run list --json headSha,conclusion,...` idiom exists twice, inline, in
  `.claude/commands/build-apk.md` — Gate 3.5 (~`:92-123`, hard-aborts an APK build on a red or
  mismatched CI conclusion) and the `--from-green` fast path (~`:357-366`). They are near-identical
  but drift in their flags: `--limit 1` + first-entry vs `--limit 20` + `select(.headSha==...)[0]`.
  Neither sorts explicitly, so both depend on `gh run list`'s **undocumented** default ordering —
  checked against `gh run list --help` and the CLI manual on 2026-08-12: no ordering guarantee is
  stated, and `createdAt` is available precisely so callers can sort themselves. On a **re-run**
  (several runs for one SHA) that is the difference between reading the original red result and the
  newer green one. `scripts/gh_run_lib.dart` now does sort explicitly, and its test supplies the
  rows oldest-first so a naive `.first` reddens.
- **Why it was NOT done in the batch that created the helper**: Gate 3.5 gates every APK release.
  Rewriting the highest-stakes `gh` call site in the repo, in service of a session-start warn-only
  tool, is the wrong order of operations — the helper should earn trust on the call site where a
  mistake costs a spurious warning before it is put on the one where a mistake costs a bad release.
  This is an OI with a terminal state, not a prose deferral (§4.2).
- **Fix shape**: a bash block cannot `import` a Dart library, so this needs a thin CLI wrapper
  (e.g. `dart run scripts/gh_run_query.dart --sha <sha> --branch <b> --workflow "<w>"` emitting one
  JSON line) that both markdown blocks call. Land the wrapper + its test FIRST, verify it returns
  byte-equivalent verdicts against several real historical SHAs (green, red, absent, re-run), and
  only then swap the two call sites — each swap verified against a real build.
- **Blast radius estimate**: `platform` (`.claude/commands/build-apk.md` + a new `scripts/*.dart`).
## OI-108 — `safe_commit.sh` silently accepts a git FLAG as the commit message (P2)

- **Status**: OPEN
- **Blocked on**: nothing. The fix is a few lines; it is filed rather than bundled because it
  belongs to the commit wrapper, not to the batch that tripped over it.
- **Verified**: 2026-08-12 — hit live while committing branch `ci-reconciler`. Reproduced, then
  repaired by `git reset --soft HEAD~1` + recommit.
- **Identified**: 2026-08-12 (post-push CI reconciler batch).
- **Risk class**: silent-wrong-result in a platform-tier wrapper. No data loss (the tree committed
  correctly); the damage is a commit whose message is unusable.
- **What's wrong**: `scripts/safe_commit.sh:27` takes the message as `MSG="${1:-}"` and runs
  `git commit -m "$MSG"` (`:47`). It supports NO git-style flags. Invoking it the way one invokes
  `git commit` — `sh scripts/safe_commit.sh -F /tmp/msg.txt` — produces a commit whose **subject is
  the literal string `-F`**, with the message file silently ignored. Every gate passes, the wrapper
  reports `OK -- HEAD advanced ...`, and the only symptom is the echoed subject, which is easy to
  miss in a long gate log. Observed exactly this on `0b3f2125` before it was redone as `32c145b7`.
- **Why it matters more than a typo**: this wrapper exists BECAUSE "it reported success" and "it
  actually did the right thing" must not diverge (`feedback_git_landing_verification.md`). A commit
  that lands with a garbage message while the wrapper prints OK is that same divergence in a
  different field. It is also a foot-gun aimed squarely at muscle memory: `-m`, `-F`, `--amend` and
  `-a` are all things a person types at `git commit` by reflex, and every one of them would be
  swallowed as message text.
- **Fix shape**: reject a first argument that begins with `-` (a message legitimately starting with
  a dash can still be passed after an explicit `--`), and separately consider supporting `-F <file>`
  properly — multi-paragraph messages via `"$(cat file)"` work but are awkward, which is what
  motivated reaching for `-F` in the first place. Same audit applies to `safe_push.sh` and
  `safe_merge.sh`, which take positional args and would mis-handle a leading-dash argument the same
  way — check all three, not just the one that bit.
- **Blast radius estimate**: `platform` (`scripts/safe_commit.sh` is pinned platform; the hook
  scripts are individually pinned per `docs/blast_radius.yaml`).

## OI-122 — `check_regression_catalog.dart` runs `flutter test` with no concurrency bound, on a machine §4.13 guarantees is shared (P2)

- **Status**: OPEN
- **Blocked on**: nothing technical. Needs a measurement before a value is picked — see below.
- **Verified**: 2026-08-13 — read directly at `scripts/check_regression_catalog.dart:56-64`:
  `Process.run('flutter', ['test', ...dartPaths], runInShell: true)`. No concurrency argument.
- **Identified**: 2026-08-13, as the root cause behind diagnose `c3f9a7`.
- **Risk class**: gate credibility. Blocks MERGE commits specifically — the one commit type where
  §4.4 rule 20 forbids bypassing the hook and the reader most needs red to mean red.
- **What's wrong**: the runner self-parallelises at `flutter test`'s CPU-count default. §4.13
  simultaneously mandates one worktree per session, and sessions genuinely run concurrently — three
  were committing at once on 2026-08-13. Neither half is wrong alone; together the suite competes
  with itself and its siblings. Measured symptom: five merge attempts returned 11 / 7 / 8 / 4
  failures on an unchanged tree, all `TimeoutException`, zero assertion failures.
- **Why `c3f9a7` did not fix this**: that raised the three affected files' timeouts — the symptom.
  Bounding the runner is the cause, but it slows EVERY merge commit, so the trade needs a number.
- **What a fix needs first**: measure the catalog's wall-clock at the default vs a bound (2, 4) on a
  quiet machine, counterbalanced — per `feedback_green_check_input_set_width`, a cold/warm ordering
  confound has already killed one measurement in this repo. Only then pick a value.
- **Blast-radius estimate**: `feature` (`scripts/**`), though it is gate machinery, so it wants a
  real review despite the tier.

## OI-120 — the c3f9a7 timeout raise leaves the CI `unit-test` job with ~2 min of headroom (P2)

- **Status**: OPEN
- **Blocked on**: nothing; needs the same measurement OI-116 needs, and should probably be picked
  up with it.
- **Verified**: 2026-08-13 — both numbers read directly, not inferred.
  `.github/workflows/test.yml:93` sets `timeout-minutes: 20` on the `unit-test` job, and `:112`
  runs `flutter test test/ --exclude-tags golden --reporter expanded` — the FULL suite, unfiltered.
  `test/contracts/git_safety_hook_integration_test.dart` now declares 9 tests × 2 min. Tests within
  one file run **sequentially** (no `test.parallel` in the file), so that file's worst-case timeout
  exposure went from 8×30s + 1×60s = **5 min** to **18 min**.
- **Identified**: 2026-08-13, by the B-pass on `supabase-test-http`. Missed by the author, who
  checked the local gate (OI-116) and not CI.
- **Risk class**: signal quality, and it is the same trade `c3f9a7` was meant to improve. This does
  NOT invalidate the raise — the historical evidence (≈30 failures, 100% `TimeoutException`, 0
  assertion failures) is solid, and no current test has a code path where waiting longer changes
  the RESULT rather than the duration (all 21 test bodies read; none has retry or fallback logic).
  The exposure is forward-looking: if a FUTURE regression genuinely hangs this file, the signal
  degrades from "9 named TimeoutExceptions in ~5 min, attributable to one file" to "the whole
  `unit-test` job timed out at 20 min", which names nothing. That is strictly worse, and it is
  precisely the conflation OI-117 and `c3f9a7` exist to fight.
- **Why it is separate from OI-116**: OI-116 is scoped to the LOCAL `check_regression_catalog.dart`
  path. This is the CI job budget. Different runner, different limit, different fix.
- **Fix shape**: options are (a) raise `unit-test`'s `timeout-minutes`, (b) bound test concurrency
  so per-file wall-clock stops being the binding constraint, (c) lower the per-test timeout once
  OI-116's root cause is fixed and the generous value is no longer load-bearing. (c) is the honest
  end state — the 2-minute value exists to absorb contention, not because any test needs 2 minutes.
- **Blast-radius estimate**: `platform` (`.github/workflows/test.yml`).

## OI-119 — `git_safety_hook.dart` matches command TEXT, so it blocks commands that merely mention a banned form (P3) — and, newly evidenced, MISSES 13 executable spellings

- **Status**: OPEN
- **Blocked on**: nothing, but it needs a false-positive analysis before a fix — the hook is
  load-bearing and over-narrowing it would reopen the raw-push hole it exists to close.
- **⚠ BOTH DIRECTIONS ARE NOW MEASURED (2026-08-17, review round 2 of `cycle-time-and-board-gaps`).**
  This entry was filed about false POSITIVES. The false-NEGATIVE half was executed against the real
  hook for the first time, and it is the larger number. Each of these is a RAW `git commit` /
  `git push` that the hook ALLOWS (exit 0):
  `(git commit …)` · `{ git commit; }` · `/usr/bin/git …` · `./git …` · `sudo git …` ·
  `nohup git …` · `time git …` · `exec git …` · `eval 'git commit'` · `` OUT=`git commit` `` ·
  `OUT=$(git commit)` · `echo x | xargs git commit` · `git --git-dir=… commit` ·
  `cd /tmp & git commit` (a single `&` is not in the separator set) · a bare `\r` separator.
  The `--no-verify` deny still fires in all of them (its match is unanchored), so the
  skip-hooks control is intact; what leaks is the use-the-wrapper control.
  **NOT introduced by that batch, and NOT made worse by it** — `stripCommandPrefixes`, added there,
  is a net gain in this exact direction (`FOO=1 git commit` and `FOO=1 git push` went ALLOW → BLOCK).
  Recorded here rather than fixed there because closing them means touching the deny path, whose
  one intolerable failure mode is a false BLOCK, and that is precisely the analysis this entry is
  already blocked on. Do the two directions together or not at all.
- **Sibling gap, same review**: `commandUsesWrapper` (`git_safety_lib.dart`) matches a path
  **suffix** and is command-WIDE, so `sh /tmp/evil_safe_commit.sh && git commit -m x`,
  `mysafe_commit.sh && git commit -m x`, and `sh scripts/safe_commit.sh "m" || git commit -m m`
  all read as "went through the wrapper". Also strictly tighter than the pre-batch
  `command.contains(basename)` it replaced, so again not a regression. Fix shape: require an exact
  basename AND pair the allow with the statement that carries the raw git, the same
  same-statement discipline `inlineEnvAssignment` now uses (diagnose `c8b3e6`).
- **Reproduction harness exists** — drive the hook by feeding
  `{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"…"}}` on stdin;
  exit 2 = blocked, 0 = allowed. ⚠ Put the cases in a FILE: the hook matches command TEXT, so a
  matrix written inline on a Bash command line blocks the harness itself. Always include a control
  that must block, or the whole matrix can be measuring nothing.
- **Verified**: 2026-08-13. ⚠ **The two detectors are NOT equally leaky, and the original filing
  conflated them** — corrected by the B-pass, which reproduced the real one involuntarily while
  reviewing this entry:
  1. **CONFIRMED, and it is the leaky one.** `scripts/git_safety_lib.dart:32-33`'s
     `commandHasNoVerifyFlag` is a fully **unanchored** `RegExp(r'--no-verify\b')` over the whole
     command string. So writing this OI entry was blocked (the prose contains the flag name), and
     so was the reviewer's read-only `grep -n -- "--no-verify" docs/audit/open_issues.md` — a grep
     with no `git` in it at all.
  2. **DOES NOT REPRODUCE as originally described.** I filed a claim that a `grep` for the text
     `git`+`commit` tripped the hook. `commandInvokesGitSubcommand` (`:18-27`) splits on statements
     and anchors on `^git`, so a bare `grep "git commit"` does not match it. My original block was
     almost certainly clause 1 firing on a different part of that same command; I attributed it to
     the wrong detector without checking.
- **Identified**: 2026-08-13.
- **Risk class**: friction that manufactures workaround pressure. A hook firing on mentions makes
  routine diagnosis (grepping logs, process lists, writing docs) fail in a way whose obvious escape
  is the documented bypass env var — training the exact reflex the hook exists to prevent.
- **What's wrong**: substring matching cannot distinguish "invoke X" from "mention X". Note the
  second instance defeats the obvious cheap fix of "ignore matches inside a `grep` argument" — that
  one was a heredoc writing a Markdown file.
- **Fix shape**: **split it — the two detectors need different treatment.** `commandHasNoVerifyFlag`
  is the leaky one and is tightenable at low risk (require the flag to be an actual argument token
  rather than any substring); `commandInvokesGitSubcommand` is already anchored per statement and
  should be left alone, since loosening OR tightening it risks reopening the raw-push hole the hook
  exists to close. Parsing shell properly is out of scope. Any change MUST keep the raw-push and
  raw-commit detections intact — verify against
  `test/contracts/git_safety_hook_integration_test.dart`, which covers those paths.
- **Blast-radius estimate**: `platform` (hook script).

## OI-123 — the test-suite UPSERT path is guarded only transitively, by file ordering (P2)

- **Status**: OPEN
- **Blocked on**: nothing — scoped and understood; needs the same treatment the delete
  path got in `acffbd43`, applied to the write path.
- **Verified**: 2026-08-15 — Hermes lens (destructive-op safety) on branch
  `supabase-creds-test6`, reproduced by direct read.
  `grep -rn "\.upsert(" test/supabase/ test/edge_functions/` → 12 hits, **none**
  preceded by a guard call.
- **Identified**: 2026-08-15, during the test6 credential repoint (diagnose `d3b8f1`).
- **Risk class**: production data overwrite. NOT data loss — RLS bounds every write to the
  signed-in user's own rows (live `pg_policies`: all 12 tables `auth.uid()`-qualified, none
  granted to `anon`), so the ceiling is "corrupt the configured test account", not "reach a
  third party".
- **What's wrong**: `acffbd43` put `assertDisposableTarget` in front of all three DELETE
  sites and (in `7d2582f1`) in front of `ai_proxy_test`'s write path. It did **not** guard
  `SupabaseTestHelper.insertRow` / `upsertRow`, nor the direct upserts in
  `test/supabase/auth_restore_test.dart:51` (`from('users').upsert(...)`). Those are safe
  **today** only because `cleanup()` is the first statement of `setUp` in every file that
  upserts, and it throws first. That is a property of the current file ordering, not of the
  write path. A new `test/supabase/` file that upserts without a `cleanup()` in its `setUp`
  has no boundary at all, and nothing would flag it.
  ⚠ `users` is **not** in `cleanupTables`, so `auth_restore_test.dart:51`'s write to the
  account's `email` / `full_name` / `onboarding_completed` is permanent and never cleaned.
- **Fix shape (not attempted)**: route `insertRow` / `upsertRow` through
  `assertDisposableTarget` the way `cleanup()` is, and add the same call to the direct
  upsert sites — OR, better, make the guard structural rather than per-callsite so a new
  file cannot silently opt out. A contract test asserting "every `.upsert(`/`.insert(` in
  `test/supabase/` is preceded by a guard" would catch the class rather than the instances.
- **Blast-radius estimate**: `feature` (test infrastructure only).

## OI-124 — the device delete-account test hard-deletes `auth.users` with NO allow-list (P1)

- **Status**: OPEN
- **Blocked on**: nothing technical. It is currently `skip: true` with its body commented
  out, so there is no live exposure — the decision needed is whether to guard it before it
  is ever un-skipped, or delete it.
- **Verified**: 2026-08-15 — Hermes lens (destructive-op safety), read directly at
  `integration_test/device/delete_account_patrol_test.dart:40-75`.
- **Identified**: 2026-08-15, during the test6 credential repoint (diagnose `f7a2c4`).
- **Risk class**: irreversible account destruction. Strictly worse than the `cleanup()`
  class OI-115 covered: that deletes ROWS for a user, this deletes the USER.
- **What's wrong**: the batch that closed OI-115 established a thesis —
  *"environment-driven credentials are safe because the delete boundary is keyed on a uuid
  allow-list"*. **That thesis does not extend to this file.** It reaches the DPDP
  delete-account flow, which hard-deletes from `auth.users`, and
  `integration_test/helpers/auth_helper.dart` gates on credential **presence**
  (`kTestCredentialsPresent`), never on **identity** — there is no `qaUserIds` equivalent
  anywhere on the device surface. Whoever un-skips this test inherits an unguarded
  irreversible delete against whatever account `SUPABASE_TEST_EMAIL` names.
- **Fix shape (not attempted)**: before un-skipping, assert the signed-in uuid is in
  `SupabaseTestHelper.qaUserIds` (or a device-side equivalent) and fail closed otherwise.
  Deleting the test outright is also a legitimate terminal answer — it has never run.
- **Blast-radius estimate**: `account` if un-skipped as-is; `feature` for adding the guard.

## OI-125 — Selectable past hold weeks (FOB-6) — 6 named lifecycle traps

- **Status**: OPEN
- **Verified**: 2026-08-13 — filed from `docs/ship_dark_pending_review.yaml` FOB-6, whose trap list
  was produced by a live walkthrough plus two independent context-blind reviews on 2026-07-25. The
  traps themselves have NOT been re-verified against current source since then.
- ⚠ **Renumbered 2026-08-16 (was OI-106).** Filed on branch `claude/open-issues-triage-976962` while `main` independently advanced to OI-124, so OI-106 collided with a different, unrelated issue already on the board. Commit `0e4d97cd`'s message still cites the OLD number — it was pushed before the collision was found and is not rewritten. Mapping: 106→125, 107→126, 108→127.
- **Identified**: 2026-08-13 · split out of OI-60 by founder decision when OI-60 was broken into 7
  pieces (round-1 review returned NOT CONVERGED with structural redesigns in four items).
- **Blocked on**: none technically — but it is a NEW FEATURE, not a correctness fix, and it is the
  only FOB item of that kind. Sequence it after the remaining correctness pieces (FOB-1, FOB-3/4,
  FOB-5, FOB-7a/b) so the flip-on is not gated on feature work.
- **What's missing**: during a hold the THIS WEEK rows show the phase's ORIGINAL week 4 while the
  user trains the hold week, and both the W4 chip and the current H chip render gold. Six traps,
  verbatim from the ledger: (a) extracting the row→WorkoutDayData mapping depends on loop var `w`
  for dayNumber, so the refactor runs for EVERY user and is NOT hold-gated — it needs a
  characterization test before extraction; (b) a notifier watching `holdStatusProvider` is reset by
  every `currentPlanProvider` invalidation, clobbering manual selection; (c) needs the
  `authUserIdTokenProvider` cross-account guard every sibling Train provider carries; (d) the hero
  card sources TODAY unconditionally, so selecting a past hold shows today's workout above another
  hold's rows; (e) `expandedDayProvider` must collapse on selection or a stale index carries over;
  (f) terminal states (hold elapses, PRO advance empties holds) are undefined.
- ⚠ **Hold chips must NEVER drive `selectedWeekProvider`** — hold rows are stamped `week = 4 + ordinal`
  but `CurrentPlanData.weeks` stops at the phase's 4, so `getWeek(5)` is empty and selecting it
  renders "Week 5 hasn't started yet" over a week the user is training
  (`lib/features/train/CLAUDE.md`, `hold_display_read_path`).

## OI-126 — The `logged` / `custom_template` training-day predicate split (5 call sites)

- **Status**: OPEN — wrapper shipped ship-dark 2026-09-25 (`fc797551`), kill-switch OFF; the
  flip-on decision is the remaining open item, tracked here per §4.6 step 4 rather than as an
  unstated intention.
- **Verified**: 2026-08-13 — the 5 call sites and the two predicate shapes were read directly while
  fixing a3f8d1; `type: 'logged'`'s two writers were confirmed by grep.
- **Shipped 2026-09-25** (`fc797551`, branch `oi126-training-day-predicate`, diagnose `b7e3a1`,
  ×2 plan review + self-triggered B-pass both accepted): a live re-grep at implementation time
  found the split was actually **12** call sites, not 5 — 6 more found by the original Task 3/4
  grep, plus a 12th (`weekly_calendar.dart`) found only by the final whole-branch review because
  its predicate was split across two booleans instead of one joined expression. All 12 now
  delegate to `PlanEngineFlags.isRestDayConsideringLogged(type)`
  (`lib/shared/repositories/plan_engine/plan_engine_flags.dart:513-518`), which reads
  `configBox['enable_logged_counts_as_phase_training_day']` (default OFF — every site is
  byte-identical to the pre-fix inline ternary until the flag flips) and, when ON, delegates to
  the new `isPhaseCompletionTrainingType` (`lib/core/utils/phase_completion.dart:80-81`).
  **Remaining**: flipping the flag to ON is explicitly out of scope for this batch and needs its
  own full ×2 review per CLAUDE.md §4.12.4 (this was the ship-dark BUILD tier, 1 review round
  covering the wiring; the FLIP tier requires 2). Only 3 of 12 sites have real call-through test
  coverage under flag-ON (`currentPhaseCompletionRate`, `PlanIntegrityReconciler.needsHeal`,
  `StreakWarningEligibilityNotifier.isWorkoutDayToday`) — a disclosed, deliberate gap for this
  batch; the flip-on batch's own plan should budget closing it (4 UI-layer widget-pump tests for
  `home_screen.dart`/`day_detail_sheet.dart`/`weekly_calendar.dart`).
- ⚠ **Renumbered 2026-08-16 (was OI-107).** Filed on branch `claude/open-issues-triage-976962` while `main` independently advanced to OI-124, so OI-107 collided with a different, unrelated issue already on the board. Commit `0e4d97cd`'s message still cites the OLD number — it was pushed before the collision was found and is not rewritten. Mapping: 106→125, 107→126, 108→127.
- **Identified**: 2026-08-13 · surfaced by round-1 review of the a3f8d1 batch
- **Blocked on**: none. The flip-on commit needs its own full ×2 review (see above); the wiring
  itself is shipped.
- **What's missing**: the repo holds TWO shapes of one rule. The EXCLUSION shape
  (`type != 'rest' && type != 'off'`) now lives in `isTrainingDayType`
  (`lib/core/utils/phase_completion.dart:59`) and is used by the weekly-streak reckoning and
  `holdWeekSessionProgress`. The INCLUSION shape (`type != 'workout' && type != 'custom_template'`)
  is now unified behind `PlanEngineFlags.isRestDayConsideringLogged` at all 12 sites (see above).
  The two shapes still DISAGREE about `type: 'logged'` at flag OFF (unchanged pre-fix behavior) —
  written by `WorkoutWriteService.markCompleted`'s no-prior-schedule branch (AI-coach-only
  logging, `workout_write_service.dart:510`) and by the restore synthesize path in
  `sync/sync_workout.dart:985`, whose own comment states a logged row "counts as a workout day in
  the streak walk". So a coach-logged or cloud-restored day still counts as a training day for
  the streak but as a REST day for phase completion, the home rest-day banner, and the PRO-advance
  gate input — until the flip-on commit lands.
- ⚠ Note `phase_completion.dart`'s existing doc comment describing the inclusion rule is CORRECT for
  its own function — do not "fix" it to match the exclusion helper. A round-2 review claimed it was
  wrong; round 3 showed both of `phaseCompletionRate`'s callers really do compute the inclusion form.

## OI-127 — `plan_start` moving under a live hold week: is the streak identity still sound?

- **Status**: OPEN
- **Verified**: 2026-08-13 — the four `plan_start` write sites were enumerated by grep and are fact.
  The BEHAVIOUR when one fires mid-hold is explicitly NOT verified — that is the whole question.
- ⚠ **Renumbered 2026-08-16 (was OI-108).** Filed on branch `claude/open-issues-triage-976962` while `main` independently advanced to OI-124, so OI-108 collided with a different, unrelated issue already on the board. Commit `0e4d97cd`'s message still cites the OLD number — it was pushed before the collision was found and is not rewritten. Mapping: 106→125, 107→126, 108→127.
- **Identified**: 2026-08-13 · §4.12.1 split out of the a3f8d1 batch after three review rounds
- **Blocked on**: none. Route to the piece that already owns `plan_integrity_reconciler.dart`
  (the FOB-7a/7b piece) so one batch holds the reconciler context.
- **What's missing**: the hold-week streak identity is `(normalizeToMonday(workoutDate) − plan_start)`
  in whole weeks + 1, computed at COMPLETION time from the then-current `plan_start`. It is ≥ 5 at
  materialization. Whether that survives `plan_start` moving mid-hold is unresolved. Four write
  sites: `workout_schedule_read_service.dart:188` and `:348`, `sync/sync_workout.dart:1126`,
  `plan_integrity_reconciler.dart:175`. The last two are the concerning pair — both write `reStart`
  from `PlanWindowReanchor.resolve` with **no `existingStart == null` guard**.
- ⚠ **READ THIS BEFORE RE-ANALYSING — three rounds produced three different answers:**
  - R1: "a phase advance sets `plan_start = rollStart + 7`, so the hold drops out of window" —
    right conclusion, wrong mechanism.
  - R2: "false — the advance passes `startDate: DateTime.now()`, the hold survives, identity = 1" —
    **misattributed**: `train_provider.dart:567` is inside `_autoGeneratePlan` (the auto-regenerate
    path), NOT the PRO advance.
  - R3: "the advance passes `nextPhaseStartDate()`, so R1 was right after all" — confirmed by direct
    read: it returns `_normalizeToMonday(max(plan_end + 1, today))`
    (`workout_schedule_read_service.dart:1577`), and during a hold `plan_end` is the hold week's
    Sunday, so `plan_start` becomes `holdMonday + 7` and the hold dates ARE before the window
    (`:833` filters on a strict `isBefore`).
    ⚠ **CITATIONS CORRECTED 2026-08-25** (batch `oi60-client-blockers`, found by that batch's review
    round 1 and re-verified by reading each line). R3's text said `:1446-1458` for
    `nextPhaseStartDate` — that range is `pastPhaseBlocks()`'s legacy 28-day bucketing — and `:803`
    for the `isBefore` filter, which is prose. **Both were labelled "confirmed by direct read" and
    neither was.** They survived three rounds and were copied verbatim into a fourth batch's plan
    before anyone opened the file. `:1577` is the pre-batch line; the `oi60-client-blockers` changes
    push it to `:1615`.
  So the PRO-advance path looks safe. The OPEN question is the two unguarded re-anchor movers, plus
  `_autoGeneratePlan`'s first-generation branch writing `normalizeToMonday(today)` while `is_hold`
  rows survive.
  ⚠ **CITATION CORRECTED 2026-08-25** (same batch): this read `_autoGeneratePlan`'s "first-generation
  branch (`:345-350`)". That range is exercise-category resolution and `_autoGeneratePlan` starts at
  **`train_provider.dart:638`** — a DIFFERENT FILE from the one the surrounding text is citing, which
  is what made the error invisible.
  ⚠ **A fix REFUTED here so it is not re-attempted (round 1, `oi60-client-blockers`, 2026-08-25):**
  guarding the re-anchor with `existingStart == null` would be a P0. `plan_window_reanchor.dart:46-56`
  treats `localStart == null` as the documented FRESH-INSTALL path that seeds a new device's
  `plan_start` at all, so the guard would break every fresh install and first restore. That batch
  instead declined to WIDEN the exposure: `plan_integrity_reconciler.dart`'s re-anchor now fires only
  on `triggers.mayReanchor`, which reduces to exactly the pre-batch condition — identical, NOT
  narrower (an overstated "narrows" claim was struck after review round 2 proved the reduction). Live risk assessed as nil by R3 (the `!=` dedup gate only suppresses a
  second same-week credit, and the pre-fix clamped behaviour was strictly worse), which is why this
  was filed rather than blocking the fix.

## OI-130 — concurrent sessions have no way to see what another is working on, so the same bug gets diagnosed and fixed twice (P2)

- **Status**: OPEN
- **Blocked on**: nothing technical, but the cheap fixes are all partial and the complete ones are
  expensive — see "Why this is hard" before picking one.
- **Verified**: 2026-08-16 — three measured instances, all within ~72 hours, all discovered by
  accident rather than by any mechanism:
  1. **The same bug diagnosed twice, two diagnose-docs.** Subprocess-test timeouts: I filed
     `c3f9a7` (`concept: subprocess_test_timeout_under_suite_parallelism`) while another session
     independently filed `4f2a9e` (`concept: git_hook_env_leak`) for the *same failing files and
     the same symptom*, landing `80abfbd0` + `a90d3732` on main mid-flight. Different root causes,
     same remedy shape (raise the timeouts), colliding edits. I found out at merge time.
  2. **Duplicate OI ids, twice in one day.** `OI-109` and then `OI-115`/`OI-116` were each minted
     on two branches at once. `build_oi_index.dart`'s duplicate detector caught the second pair;
     its own error text already names the pattern — *"the boards MERGED CLEANLY because the
     additions sat in different regions… sweep EVERY branch for the ceiling, not just this one.
     It moves."* This is OI-112's class, recurring.
  3. **A whole investigation duplicated.** 2026-08-16: dispatched a 10-agent workflow to determine
     whether the failing RR-1 test or the redeem-referral EF was wrong. While it ran, another
     session diagnosed it identically and landed the fix (`62b8892c`, branch `rr1-referral-401`).
     Both reached the same conclusion — the test asserted the function's contract against a
     GATEWAY response (`verify_jwt: true` rejects a no-Authorization request before the module
     boots). Cost: ~1.36M subagent tokens for an answer that was already landing.
  Live instance while writing this entry: `git log origin/main..main` showed **2 commits from
  another session, merged into local `main` 55 seconds earlier and not yet pushed**
  (`80d3d4dd` + `147c8ad3`). Nothing surfaced that; it was noticed only because an unrelated
  ahead/behind check was run first.
- **Identified**: 2026-08-16.
- **Risk class**: wasted work, and — more seriously — **divergent records of the same fact**. Two
  diagnose-docs for one bug means a future reader finding one has half the picture. Instance 1 is
  now cross-referenced in both directions by hand, but nothing made that happen except catching it.
- **What's wrong**: `§4.13` mandates one worktree per session and sessions genuinely run in
  parallel (three were committing simultaneously on 2026-08-13). Every coordination signal the repo
  has is **post-hoc**: `git fetch` shows another session's work only once it is pushed, the OI board
  only once an id is committed, `docs/diagnoses/INDEX.md` only after the doc lands. There is no
  *pre*-declaration of intent, so two sessions can spend hours on the same problem and only
  discover it at merge.
- **Why this is hard (read before proposing a fix)**: the obvious remedies are each partial.
  - *A shared "who is working on what" file* — needs writing before the work, which is exactly the
    discipline that decays without a gate (`§4.13` point 6's lesson). And it is itself a
    concurrently-edited file, i.e. the same collision class one level up.
  - *Mint OI ids from `origin/main` after a fetch* — narrows instance 2 only, and does not help at
    all when the other session has not pushed yet (as above, 55 seconds).
  - *A session registry keyed on the worktree name* — `new-worktree.sh` already names every
    session's workspace, and `git worktree list` is readable from any session without a fetch. That
    is the most promising primitive: the data already exists, unpushed, locally. But a worktree slug
    (`supabase-test-http`) says nothing about which *bug* is being worked; instance 1's two sessions
    had unrelated slugs.
  - **No detector was attempted here deliberately.** `docs/audit/oi-mechanism.closure.yaml` D5
    records a staleness detector for a neighbouring problem that was built, ×2-reviewed and
    WITHDRAWN wholesale after three generations of parser scars. Do not re-propose that shape.
- **What a fix must clear to be worth building**: it must (a) surface intent BEFORE the work, not
  after the push, (b) not itself become a concurrently-edited file with the same collision class,
  and (c) not depend on a discipline that decays — i.e. it needs a trigger, not a convention.
- **Blast-radius estimate**: `feature` for a docs/convention change; `platform` if it touches
  `scripts/new-worktree.sh` or a hook.

## OI-131 — the golden tests are excluded from every gate on every platform, so they only ever pass on one machine (P2)

- **Status**: OPEN
- **Blocked on**: nothing technical — but it needs a decision on WHICH of the two real fixes to
  buy, and both cost more than a hook edit. See "The two candidates" below.
- **Verified**: 2026-08-20 — measured while fixing `b2e9f4`, not inferred.
  - CI has always excluded them: `.github/workflows/test.yml:112` runs
    `flutter test test/ --exclude-tags golden`.
  - `scripts/pre-push.sh` used to run them, by accident rather than intent — it ran a bare
    `flutter test`, which includes the tag. On this Linux container that produced 2 hard
    failures (`test/goldens/wardroom/ward_rank_pill_golden_test.dart`, Lt and SD1 collapsed)
    on a commit CI passed cleanly.
  - `b2e9f4` aligned pre-push with CI, which is correct on its own terms and makes the
    exclusion **uniform**: the goldens now run in no automated gate anywhere.
- **What this means concretely**: the wardroom goldens pass only on the machine whose fonts
  rendered the master images — Windows. Every other environment fails them on rasterisation.
  So they are not a regression gate; they are a machine-dependent surprise. A real visual
  regression would reach `main` unnoticed by any gate, and the person who eventually notices
  would be whoever next runs them on the one machine where they work.
- **Why this was filed rather than fixed in `b2e9f4`**: that batch was aligning a hook with CI.
  Making goldens genuinely portable is separate, larger work with its own trade-offs, and
  bundling it would have widened a `platform`-tier hook fix into a test-infrastructure change.
  Stated as a deliberate trade in that diagnose-doc's `impact_analysis`, and tracked here so
  the trade does not decay into an unowned gap — the §4.13-point-6 lesson (a rule with no
  trigger regrows the problem it solved).
- **The two candidates**, neither obviously right:
  1. **Regenerate goldens per platform** and gate them per-runner. Honest, but multiplies the
     master images by the number of platforms and makes every intentional UI change a
     multi-machine chore.
  2. **Run them in ONE pinned container** (a fixed image with fixed fonts) and gate on that,
     ignoring host rendering entirely. One source of truth, but adds a container step to CI
     and makes local golden runs advisory-only by design.
  A third option — delete them — should be considered explicitly rather than by default. They
  are currently paying no rent.
- **What a fix must clear**: whichever candidate wins, the goldens must run in an automated
  gate on every push that can change them, and a failure must be reproducible by anyone
  rather than only by the master image's author.
- **Blast-radius estimate**: `platform` (touches CI config and/or the hooks).

---

## OI-134 — mutation-proving runs in the shared worktree, where §4.13's guarantee does not reach (P2)

- **Status**: OPEN
- **Blocked on**: nothing. Small and self-contained.
- **Verified**: 2026-08-20 — observed live, twice, by two independent reviewers in the same session.

§4.13 makes cross-session file-mixing structurally impossible by giving each session its own
index. Mutation-proving defeats that from a direction the rule does not cover: it deliberately
edits tracked files **in place** and restores them seconds later, so any concurrent reader sees a
tree that matches neither HEAD nor any commit.

Both happened during the FOB-1/FOB-5 Hermes pass:

- The L1 reviewer watched `workout_schedule_write_service.dart:338` change from
  `hold_week_started` to `hold_week_begun`, then saw a second `log()` call appear at `:238`, then
  saw migration `120:101` flip one of its three predicates. It reverted one edit before
  recognising the pattern, then stopped touching the tree and re-verified every finding against
  `git show HEAD:`.
- The L9/L13 reviewer caught the same two mutations and states plainly that had it sampled once
  and reported, it would have filed a **phantom P0 against clean code**.

Both landed on the same framing independently: *a mutation run in the primary worktree while a
reviewer reads it is the §4.13 shared-index problem in a new costume.*

The dispatch was the author's, not the reviewers' — mutation agents and read-only reviewers were
pointed at one tree at the same time.

**Silver lining worth recording:** because the reviewers caught the mutations in flight and
identified them as the author's own, the mutation run was **independently corroborated** rather
than self-attested — a stronger result than rule 24's ledger trust model normally yields. That is
an argument for making this observable on purpose, not for pretending it did not happen.

**Fix shape:** mutation proving runs in a dedicated worktree (`new-worktree.sh mutate-<slug>`),
and the §4.12 review dispatch states which tree it is reading. Cheap. The alternative — a
reviewer that re-verifies every finding against `git show HEAD:` — is what both reviewers were
forced to invent mid-flight, and it should not be an improvisation.



---

## OI-136 — Gate 40 validates "closure YAML" without ever parsing it as YAML; 2 files in the repo are invalid and it passes all 32 (P2)

- **Status**: OPEN
- **Blocked on**: nothing technical. Needs the same grandfather-or-backfill decision as OI-135 — 2 pre-existing files would redden a strict parse, so a hard flip is a ship-stop until they are fixed or enumerated.
- **Verified**: 2026-08-20 — measured, not inferred. `yaml.safe_load` over every `docs/audit/*closure*.yaml` + `*closures*.yaml`: **2 fail to parse**, while `validate_audit_closure.dart` reports `PASS: 32 closure file(s) validated`.

```
docs/audit/2026_06_11_audit_closures.yaml  -> mapping values are not allowed here
docs/audit/gate-registry.closure.yaml      -> while scanning a double-quoted scalar
```

`scripts/validate_audit_closure.dart` is a **line scanner**. It greps for `terminal_state:` and
the forbidden `deferred:` key and tallies `closed_count:` — all by reading lines, never by loading
the document. So a closure file can be syntactically broken and still be "validated".

**Found twice in two days, both times by accident**, which is the argument for a real parse:
1. The B-pass on `47eaf8318774` found `hermes-fob-remediation.closure.yaml` used `*wip` six times
   with no `&wip` anchor — not valid YAML, Gate 40 green.
2. Writing `oi132-cron-registry.closure.yaml` the very next hour, **the identical anchor mistake
   was made again** and Gate 40 was green again. It was caught only because the author happened to
   run `yaml.safe_load` by hand. Sweeping the rest then turned up the two above.

A gate that cannot detect the mistake its own authors keep making twice in two days is not
enforcing the thing it appears to enforce.

**Why it matters beyond tidiness.** These files are the §4.2 no-deferrals mechanism — the
structural claim is that a non-terminal item BLOCKS the gate. That claim rests on the gate
reading the file correctly. A file that does not parse has never been meaningfully checked, and
its `terminal_state:` values are being counted by string-matching lines that may not mean what
they appear to.

**Fix shape:** load each file with a real YAML parser before the line checks; on a parse error,
fail with the parser's message. The 2 existing failures get fixed (both look mechanical) or
enumerated by name as a terminal exemption, exactly the precedent
`check_gate_test_ledger.dart` set. Then the line checks can keep working on the parsed document
instead of raw text, which also closes the class quietly rather than one anchor at a time.

**Related:** OI-135 (a ledger field nothing recomputes), OI-132 (a gate whose input could not see
the failure it existed to catch). Same family — the check exists, looks green, and is not
checking what its name claims.

---


## OI-139 — the only tool that DELETES developer work is tiered `feature`; every tool that merely BLOCKS a commit is pinned `platform`

- **Status**: OPEN
- **Verified**: 2026-08-25 — `grep -n retire_worktree docs/blast_radius.yaml` returns NOTHING, and
  `git diff --name-only main...board-hygiene | dart run scripts/blast_radius_from_diff.dart -`
  printed `Blast-radius: feature` for a branch whose only code change is to
  `scripts/retire_worktree_lib.dart`.
- **Identified**: 2026-08-25, while closing OI-128 — surfaced by the tier coming back `feature`
  when both OI-128's own estimate and the closing commit message said `platform`.
- **Blocked on**: FOUNDER. This is a governance decision, not a defect fix: pinning changes the
  REVIEW BURDEN for every future change to these files (≥account ⇒ ×2 plan review + plan-review
  record + B-pass). Deliberately not applied unilaterally inside a hygiene commit, which would
  also have retroactively changed the required review for the very commit adding it.
- **What's missing**: two lines in `docs/blast_radius.yaml`, above the `scripts/** → feature`
  catch-all:
  `- { glob: "scripts/retire_worktree.dart", tier: platform }` and
  `- { glob: "scripts/retire_worktree_lib.dart", tier: platform }`.
- **Why the current tiering is backwards**: `retire_worktree` is the ONLY tool in this repo that
  destroys developer work — it runs `git worktree remove`, and OI-138 proposes adding
  `git branch -d` on top. Its four-leg predicate exists precisely because a wrong answer is
  unrecoverable: on 2026-08-09 five worktrees held 21 uncommitted files while classifying as
  merged, and a merged worktree holding an ignored `secrets/.env` was removed with exit 0 and the
  file was gone. Meanwhile every sibling whose worst failure is a REFUSED COMMIT is pinned
  `platform`: `git_safety_hook.dart`, `git_safety_lib.dart`, `check_commit_from_worktree.dart`,
  `worktree_guard_lib.dart` (`blast_radius.yaml:76-79`). The tiering is inverted with respect to
  blast radius: block-a-commit is recoverable in seconds, delete-a-worktree is not recoverable at
  all.
- **What it cost already**: this exact gap is why the three P0s in `isRegenerableIgnored`
  (none→prefix→basename→exact) each shipped and were caught only by the NEXT round rather than by
  a required review — a `feature`-tier change needs neither a ×2 plan review nor a B-pass.
- **Counter-argument, stated fairly**: §4.13 point 6 makes retirement deliberately NOT a blocking
  gate, and pinning `platform` raises the cost of routine maintenance on a tool that is
  operator-invoked and dry-run by default. The counter to the counter is that tier governs REVIEW
  of changes to the tool, not how often the tool runs.
- **Blast radius estimate**: `platform` — editing `docs/blast_radius.yaml` itself is the
  registry that every other tier decision reads.
- **Related**: OI-128 (CLOSED 2026-08-25, whose own `platform` estimate was wrong and propagated
  into a commit message), OI-138 (adds the branch deletion that makes this sharper), §4.13 point 6.
## OI-140 — nothing detects a duplicate diagnose `bug_id`, though the identical OI-number bug shipped six times and got its own gate

- **Status**: OPEN
- **Verified**: 2026-09-26 — LIVE, worse than filed: 3 current `bug_id` collisions in `docs/diagnoses/` — `d3f7b2`, `e8a3b1`, `f7a2c9` (`grep -h '^bug_id:' docs/diagnoses/*.md | sort | uniq -d`).
  PRIOR (kept verbatim): 2026-08-25 — `ls docs/diagnoses/*.md | sed -E 's/.*-([0-9a-f]{6})\.md$/\1/' | sort |
  uniq -c | awk '$1>1'` returned `2 d3b8f1`, a live collision between
  `2026-08-15-cleanup-delete-boundary-keyed-on-uuid-d3b8f1.md` (landed `acffbd43`) and a doc minted
  in the `oi60-client-blockers` batch. Read `scripts/validate_diagnose_doc.dart` directly: it takes
  exactly one path argument and never enumerates the directory, so it cannot see the class at all.
- **Identified**: 2026-08-25, by the B-pass on `2e9503eb`. The colliding doc was renamed to `b9d4c2`
  before merge, so no collision is live — but nothing would have caught it, and nothing would catch
  the next one.
- **Blocked on**: none.
- **What's missing**: `scripts/check_diagnose_id_unique.dart`, mirroring
  `scripts/check_oi_numbering_unique.dart` — wired into `pre-commit.sh` and CI.
- **Why this is worth a gate rather than care**: the repo ALREADY concluded this, for the sibling
  identity space. `check_oi_numbering_unique.dart` exists because OI numbers are minted by
  eyeballing the board's tail and six collisions shipped by 2026-08-16 — one undetected for 3 days
  0h 34m, with its pushed commit message still citing superseded numbers. Diagnose ids are minted
  the same way (a human picks six hex chars), have the same one-number-space-across-two-locations
  problem (`docs/diagnoses/` plus every `closes-diagnose:` trailer in git history), and carry a
  sharper consequence: rule 22 makes `closes-diagnose: <id>` the ONLY machine-readable link between
  a fix commit and its rationale, so a duplicate id makes that link ambiguous **forever**, and git
  history cannot be rewritten to repair it.
- ⚠ **The mint-time half is the tractable half, and the cross-branch half may not be worth it.**
  Within-tree duplicate detection is a directory scan and is trivially correct. Cross-BRANCH
  detection (two sessions minting the same id concurrently) is the part that made
  `check_oi_numbering_unique.dart` hard — it needed a three-point predicate, fails OPEN, and its own
  first live run reported PASS against an empty parse because `Process.runSync` defaults to
  `systemEncoding` and mangled an em-dash. Read that script before writing this one, and consider
  shipping only the within-tree scan rather than re-deriving the three-point machinery.
- **Blast radius estimate**: `platform` — a new `check_*.dart` gate wired into pre-commit and CI.
  Per rule 24 it ships mutation-proven with a `docs/audit/gate_test_ledger.yaml` entry.
- **Related**: OI-112 (the OI-number version, whose mint-time half is closed), rule 22, the
  `id_collision_note:` in `docs/diagnoses/2026-08-25-hold-days-dilute-phase-completion-b9d4c2.md`.

**UPDATE 2026-09-26 (backlog triage + `ci-green-batch-a`):** Three live collisions now exist (listed above); any `closes-diagnose:` trailer citing one of them is ambiguous. Pairs with OI-167 (skill bug-class number collisions) as one 'hand-minted id collision' batch.

## OI-143 — nothing checks whether a multi-task BATCH is finished; the Stop hook only asks the §5 rows (P2)

- **Status**: OPEN
- **Blocked on**: nothing technical. Needs a design call on what "unfinished" means mechanically
  (see "The hard part" below) before a script is worth writing.
- **Verified**: 2026-08-28 — observed live, repeatedly, during the OI-89 equipment-capability batch.
- **Identified**: 2026-08-28 · founder, after the agent ended four consecutive turns mid-batch with
  "continuing with Task N" and then stopping. Founder: *"again you stopped? dont we have a hook or
  something which keeps on checking if work is complete or not?"*
- **Risk class**: process / agent-discipline enforcement
- **What's wrong**: the four wired hook events are `UserPromptSubmit`, `PreToolUse:Skill`,
  `SessionStart` and `Stop`. Three fire BEFORE work. `Stop` fires at turn-end — but
  `scripts/batch_close_hook.dart` only asks the §5 close-out rows (retrospective, skill
  self-evolution, CLAUDE.md, worktree retirement, full-suite scope). **None of them asks the
  question that actually matters mid-batch: "is the work the founder asked for finished?"**
  So the agent can answer all five §5 rows honestly, correctly, and still stop with 6 of 13
  planned tasks unstarted. The hook's own design note says it fires "only when commits have
  landed and are unpushed" — which is exactly the state a HALF-DONE batch is in, and it reads
  that state as an end-of-batch signal rather than a mid-batch one.
- **Why the existing guards do not cover it**: `feedback_autonomous_auto_mode.md` and
  `feedback_no_stop_until_done.md` both cover it in PROSE, and §4.4 rule 23 ("No stopping
  mid-batch") is a stated invariant. This file's own §4.13 point 6 records the governing lesson:
  *"everything with a gate holds, everything on intention decays."* Rule 23 has no gate.
- **The hard part (why this is not a 20-minute script)**: a script would have to know what "the
  work" is. Candidate signals, none free of false positives:
    - an implementation plan under `docs/superpowers/plans/` with unticked `- [ ]` boxes — but
      plans legitimately outlive a single session, and a plan is not always present;
    - a `docs/audit/<batch>.closure.yaml` with non-terminal entries — but Gate 40 already
      hard-fails on those, and the file is written at batch END, not start;
    - TodoWrite state — ephemeral, not readable from a hook.
  A false "you are not done" on a genuinely finished batch is worse than the current silence: it
  would train the agent to dismiss the hook, which is how the §5 rows decayed in the first place.
- **Fix shape (not yet attempted)**: most promising is the plan-file signal, scoped narrowly — if
  a plan file was modified or added in the unpushed range AND still has unticked steps AND the
  session has landed commits against it, emit an advisory (NOT blocking) line naming the next
  unticked step. Advisory because a blocking Stop hook re-triggers Stop, which
  `batch_close_hook.dart` already guards against with `stop_hook_active`.
- **Blast radius estimate**: `platform` (`scripts/**` hook machinery is pinned platform in
  `docs/blast_radius.yaml`); no migration, no schema.

## OI-142 — deploy-artifact commits are unenforced: prod runs Edge Function code whose deploy record exists only in one machine's working tree (P2)

- **Status**: OPEN
- **Verified**: 2026-08-27 — the class was LIVE in the working tree at filing time, not inferred.
  Ten Edge Functions were deployed at `5416431a` (confirmed against prod: `list_edge_functions`
  shows all ten — `streak-guardian` v23, `morning-alert` v32, `expiry-reminder` v19,
  `weekly-recap-ready` v21, `workout-window-closing` v11, `protein-gap-alert` v12, `pr-detection`
  v13, `plateau-alert` v11, `re-engagement` v13, `proactive-coach-promotion` v11 — with
  `updated_at` in that window). Their payload archives were written under
  `backups/edge_function_payloads/`, and the result sat UNCOMMITTED across two subsequent merges
  (`d7930a2a`, `1ea33bb7`) before `300f5563` landed it.
- **Identified**: 2026-08-27, while cross-checking whether OI-98 had actually shipped. Found by
  reading `git status` in the primary worktree, not by any gate.
- **Update 2026-10-24**: recurred and widened - the prune step deletes TRACKED archive files, so every deploy leaves a dirty tree even when the new archive is committed; the primary holds 16 uncommitted archive entries today. Policy conflict and options recorded in OI-405.
- **Blocked on**: none.
- **Recurrence — twice in three days**: `6ad1a28e` (2026-08-25) is literally
  *"chore(repo): land the deps-board-equipment close-out that never committed"*. Same class, same
  directory, two days earlier. Neither instance was caught by tooling; both were caught by a human
  reading `git status` for an unrelated reason.
- **What's wrong — and the trap is the near-miss, not the absence**: nothing gates this. The
  obvious candidate is NOT one. `scripts/check_edge_function_payloads.dart` is **Gate 12**, which
  validates that a Flutter caller's payload KEYS are a subset of what the Edge Function reads from
  the request body — a different concern entirely — and it currently returns
  `PASS (no-op) — no edge_function_payloads defined in registry yet`. Its NAME reads as coverage it
  does not provide, which is the more dangerous half: an auditor grepping for a payload gate finds
  one, sees green, and moves on.
- **Why this is more than tidiness**: between deploy and commit, prod runs code whose deploy record
  exists only in one machine's working tree. §6 tier 6 ("Edge Function code vs deploy") is
  unanswerable during that window — the repo cannot say what is live. It also hard-fails
  `/build-apk` **Gate 1** (`git status --porcelain` non-empty, untracked files included), so it
  silently blocks every APK build until somebody notices. That is how this instance surfaced: it
  was standing between the repo and APK +39.
- **What's missing**: an assertion that a deploy's payload archive is committed. The cheapest
  correct place is `deploy_via_api.js` itself — it already writes and prunes the archives at
  `:585-600`, so it is the one process that KNOWS a deploy happened and can refuse to exit clean
  while they are unstaged. A `scripts/check_*.dart` gate is the alternative, but it must answer
  "was there a deploy?" from repo state alone, which is the harder question.
- **Blast radius estimate**: `platform` — `.claude/deploy_via_api.js`, plus (if taken as a gate) a
  new `check_*.dart` shipping mutation-proven with a `docs/audit/gate_test_ledger.yaml` entry per
  rule 24.
- **Related**: OI-140 (same shape — a real class with no detector, filed the same week), §6 tier 6,
  `/build-apk` Gate 1, `GO_LIVE_CHECKLIST.md` row 5.4 (the `+38` size-ledger entry that also sat
  uncommitted — the third instance of this family).

## OI-145 — 34 licence-clean drawings depict bodyweight exercises the library does not have (P3)

- **Status**: OPEN
- **Blocked on**: nothing technical. It needs the per-exercise authoring that OI-89 did for its 33
  rows, and its own spec + review — it must not ride along inside another batch.
- **Verified**: 2026-08-29 — the 302-entry manifest of `github.com/bryllim/workout-guide` was
  matched against all 292 library rows; 68 drawings have no library equivalent, 34 of them in the
  bodyweight family. 30 of the 34 were then probed by name against `exercise_library.json`
  individually and none exists.

- **What it is**: the exercise-plates work (branch `exercise-plates`,
  `docs/plans/exercise-plates-spec.md`) adopts that drawing catalogue under CC BY-SA 4.0. The
  catalogue is larger than our library in exactly the place ours is thinnest. These 34 arrive with
  artwork already licensed and already downloaded — the only cost is authoring the row.
- **Why it matters**: OI-89 established the bodyweight tier as a HARD floor, and its own residual
  records that some bodyweight patterns have a single candidate. Glute isolation at the bodyweight
  tier is the sharpest gap and the catalogue has six for it.
- **The 34, grouped**:
  - glutes, bodyweight: `clamshell`, `fire-hydrant`, `donkey-kick`, `side-lying-hip-abduction`,
    `side-lying-leg-raise`, `hip-airplane`
  - posterior chain: `bird-dog`, `superman`, `superman-hold`, `back-extension`,
    `glute-focused-back-extension`, `lying-hamstring-walkout`
  - knee-dominant: `bodyweight-squat`, `cossack-squat`, `shrimp-squat`, `forward-lunge`,
    `step-down`, `single-leg-calf-raise`
  - core: `hollow-rock`, `heel-tap`, `plank-shoulder-tap`, `seated-knee-tuck`, `squat-thrust`
  - household kit: `chair-dip`, `wall-walk`, `stability-ball-hamstring-curl`
  - conditioning: `skater-hop`, `lateral-shuffle`, `fast-feet`, `sprawl`, `seal-jack`
  - flexibility: `seated-forward-fold-stretch`, `butterfly-stretch`
  - triceps: `weighted-dip`
- **Why it is NOT part of the plates batch**: a new row is not a name and a picture. Each needs
  `coaching_cues`, `common_mistakes`, `breathing_cue`, `movement_pattern`, `equipment_tier`,
  `rep_range`, `priority_tier` and injury tags, or it degrades the generator rather than helping
  it. 34 such rows would make the plates batch un-reviewable. Founder agreed 2026-08-29.
- **Cheap when it happens**: each lands with its `demo_slug` already known, so it gets a plate for
  free on the same `_exerciseLibraryVersion` bump.
- **Related**: OI-89 (the bodyweight floor and its single-candidate residual),
  `docs/plans/exercise-plates-spec.md`.

---

## OI-148 — 23 equipment-variant exercises the plate mapping surfaced, blocked on a selection-skew answer (P2)

- **Status**: OPEN
- **Blocked on**: upstream for 3 rows (the weighted rows wait on Batch D's plan, founder d11; `reopen_when`: Batch D's plan lands); the founder for 11 rows (not in d10's approved list, so adding any is the founder's pick). The selection-skew question below is answered (refreshed 2026-11-12, Unit 1B-F closure `1B-8_OI-148_*`).
- **Verified**: 2026-08-29 — each named row checked absent from all 292 rows of `assets/data/exercise_library.json`.

**Split out of `exercise-plates`.** The plate adjudication found the catalogue depicts several
movements we already carry, but **with different equipment** — a dumbbell sumo squat where ours is
bodyweight, a seated dumbbell press where ours is standing. The spec's split rule says: keep our
row exactly as it is (renaming orphans `exlog_*` history, which hashes the exercise NAME) and add a
new row named for the equipment shown, which takes the drawing.

⚠ **The spec attributes these to OI-145. That is the wrong issue.** `open_issues.md` scopes OI-145
to *34 licence-clean drawings depicting bodyweight exercises the library does not have* —
`clamshell`, `fire-hydrant`, `bird-dog` and so on. These 23 are equipment **variants of rows that
already exist**, sharing none of those slugs. Naming a real-but-wrong OI reads as tracked and is
worse than naming none.

Confirmed absent from the library today: `EZ Bar Curl`, `Seated Dumbbell Shoulder Press`,
`Weighted Russian Twist`, `Dumbbell Sumo Squat`.

**⚠ The blocker, which is a product question and not a technical one:** the bodyweight rows are
already tiered into `home_dumbbells` / `basic_gym` / `full_gym`, so a dumbbell user would see
**both** rows of every split pair — the same movement twice in one selection pool, drawing double
the slot probability of its neighbours. That is exactly OI-146's defect, reproduced deliberately 23
times. Answer it before any of these ship.

**Not blocking the plates feature.** `Barbell Curl` keeps its name and its `ez-bar-curl` drawing
(founder, 2026-08-29), so nothing in the shipping 165 depends on this.

**Refreshed 2026-11-12 (Unit 1B-F, item 1B-8).** The selection-skew blocker is answered by the same-movement rule (Library Batch S1b-2, seed v23: a loaded version and its original never share a day, `same_movement_day_gate_test.dart`), and nine loaded versions (N14 to N22) shipped there. Of the rest: the 3 weighted rows wait on Batch D (d11); the other 11 of the 23 were not in d10's approved list. This entry stays open for those 14.

## OI-152 — six-plus call sites fire `syncX()` and `pushSnapshot()` back to back, doubling round-trips per user action (P3)

- **Status**: OPEN
- **Blocked on**: nothing technical. Bounded, mechanical work. Filed rather than bundled into the
  OI-150 batch because that batch is a correctness fix to the sync/restore seam and this is a
  round-trip optimisation — mixing them would widen a `platform`-tier diff for no correctness gain.
- **Verified**: 2026-08-30 — every call site below read directly in the worktree, full grep, not
  sampled.
- **Identified**: 2026-08-30, during the OI-150 write-durability research.
- **Risk class**: efficiency. NOT a correctness issue — both calls succeed today.

**The pattern.** A user action writes to Hive, then fires TWO fire-and-forget cloud calls in
succession, where the second is derived from the same data the first just pushed:

| file:line | the pair |
|---|---|
| `lib/features/train/repositories/workout_repository.dart:1589-1590` | `syncWorkoutData()` + `pushSnapshot()` |
| `lib/features/train/providers/train_provider.dart:2176-2177` | `syncWorkoutData()` + `pushSnapshot()` |
| `lib/features/home/widgets/swap_sheet.dart:143-144` | `syncWorkoutData()` + `pushSnapshot()` |
| `lib/features/train/screens/template_builder_screen.dart:448,460` | `pushSnapshot()` + `syncWorkoutData()` |
| `lib/features/nutrition/providers/nutrition_provider.dart:1313-1314` | `syncCustomItemsNow()` + `pushSnapshot()` |
| `lib/features/profile/screens/edit_profile_screen.dart:1816-1817` | `syncProfileNow()` + `pushSnapshot()` |
| `lib/features/profile/screens/edit_profile_screen.dart:2006-2008` | `syncProfileNow()` + `pushSnapshot()` |
| `lib/features/train/widgets/create_custom_exercise_sheet.dart:92-93` | `syncCustomItemsNow()` + `pushSnapshot()` |

**Why the existing coalescer does not already cover it.** `SyncCoalescer` (Unit H, `c4f8d2`)
de-duplicates repeated calls to the SAME fan-out entry point. These are two DIFFERENT entry
points fired once each, so both pass through. The snapshot debounce (H1b Part B1, `e7c1a9`)
delays the second but does not merge it.

⚠ **Do NOT "fix" this by deleting the `pushSnapshot()` calls.** The snapshot is the AI coach's
context payload and the source for reports/alerts; `sync_service.dart:830` calls the next-login
snapshot push a durability backstop that "MUST be durable". The fix shape is to let the snapshot
be derived from the sync that just ran (one round-trip), not to drop it.

**Blast-radius estimate**: `account` — 8 call sites across train/nutrition/profile, no schema
change.

**Related:** diagnose `c4f8d2` (SyncCoalescer), `e7c1a9` (pushSnapshot debounce), OI-150.

---

## OI-154 — a cleared profile field silently reverts on the next sign-in (P3, was P1)

- **Status**: OPEN
- **Blocked on**: FOUNDER — product choice (below). Deferred 2026-09-29 as non-critical; nothing technical blocks it.
- **Verified**: 2026-09-29 — re-traced against `main` @ 628798ec; citations below are corrected, the chain is unchanged. See "2026-09-29 re-scoping". Not reproduced on a device.

### 2026-09-29 re-scoping (supersedes the P1 framing and the "only a tombstone survives" conclusion below)

**Reachable blast radius is ONE field, `city` — not 33.** Only fields a user can empty through the UI
can hit this: `phone` has no client writer to `users.phone` and is not in the `user_profile` payload;
`avatar_url`/`banner_url` are set-only (`profile_provider.dart:136-140, 214-218`);
`date_of_birth`/`wake_up_time`/`preferred_workout_time` use `?iso` and omit the key when unset
(`edit_profile_screen.dart:1866-1868`); `injuries`/`equipment_*` use `[]` as "not answered".
`body_fat_percent` never reaches sync when cleared, so it is a separate defect: **OI-271**. The other
~27 guarded fields have no clear affordance, so they are LATENT, not user-visible. Only readers of
`city`: `ai_snapshot_builder.dart:107` (already skips empty) and the Edit Profile seed `:214` — hence P3.

**Corrected citations** (the code moved): payload builder `lib/core/services/sync/sync_profile.dart:197-255`
(`city` at `:230`); restore merge `sync_profile.dart:764-771` (a second cloud-over-Hive merge sits at
`auth_session_bootstrapper.dart:525-532`); `_hasValue`/`_hasNumber` at `sync_service.dart:2718`/`:2726`;
`restoreLightweightAlways` defined `:1520`, called `:1478`. Counts still hold: `_hasValue(p[` ×20, `_hasNumber(p[` ×13.

**A design was drafted and REJECTED on cost (2 plan-review rounds, both NOT CONVERGED)** —
`docs/superpowers/specs/2026-09-29-oi-154-profile-city-clear-design.md` (kept as the record). v1 "send `''`
when Hive holds `''`" is WRONG: `edit_profile_screen.dart:1864` writes `'city': _cityController.text.trim()`
on EVERY save, so anyone who ever saved without a city already holds `city: ''`, and an unrelated save from a
stale device would wipe a real cloud city. v2 (a local clear-intent marker) needs, per round 2: success
detection on `Result.isOk` (the failed-push path enqueues a marker then `return;`s normally —
`sync_profile.dart:258-296`), a generation stamp with compare-and-clear, the second merge site, and the marker
written inside the `ProfileWriteService` lock before the profile write. Judged disproportionate for one P3 field.
Do NOT re-propose v1. Verified clean by round 2: sending `''` to `user_profile.city` is safe at the DB
(nullable text, no CHECK/trigger/RLS obstacle, nothing in `supabase/functions/` reads it).

**Options when picked up (founder to choose):**
1. **A — UI guard (recommended)**: if a city is already stored and the box is emptied, block Save with
   "City can't be removed. Change it to another city instead."; a user with no stored city can still save empty.
   One file (`edit_profile_screen.dart` ~`:1864`), S-tier, no sync/migration. Cost: a user can never remove a
   stored city (privacy question for the founder; delete-account is the only erasure).
2. **B — empty means unchanged**: omit `city` from the save map when the box is empty. Simpler, but silently ignores the user.
3. **v2 marker design** from the spec, if removal must work — L-tier, needs the round-2 amendments and a third review round.

### Original entry (2026-09-03, kept for history; its P1 rating and tombstone-only conclusion are superseded above)
- **What**: audit finding ARCH-1 (Slice C). `_hasValue` returns false for `''`
  (`sync_service.dart:2366-2370`), so `sync_profile.dart:230` omits a cleared field from the upsert
  entirely; the cloud keeps its old value; restore at `:766-767`
  (`for (final e in cloud.entries) if (e.value != null)`) re-hydrates it; and
  `restoreLightweightAlways` runs on **every sign-in** (`sync_service.dart:1326`) — not just reinstall.
- **Blast radius — 33 fields, not 6**: `_hasValue(p[` ×**20** plus `_hasNumber(p[` ×**13**
  (`_hasNumber` at `sync_service.dart:2374-2378` shares the absent/cleared conflation). Two audit
  passes reported 6 then 20; both were too narrow.
- **Two designs already REFUTED — do not re-propose**: (1) "make a server-side null authoritative"
  causes DATA LOSS — `sync_profile.dart:755-757` documents that cloud nulls deliberately do not wipe
  Hive, to preserve local-only edits not yet synced. (2) a per-field sentinel is inexpressible —
  the guarded set spans `date`, `numeric` and `text[]`, and for arrays `[]` already means
  "not answered" (`:216-221`). Only a tombstone (new column + migration + restore-side subtraction)
  survives.
- **Must exclude** `equipment_owned` (`:223`) — its omission is deliberate. **Must converge with**
  diagnose `c3f2d8`, which fixed this for `body_fat_percent` — itself a `_hasNumber` field (`:233`).
- **Related**: `docs/audit/2026-09-02/remediation-plan.md` §11 Slice C.

## OI-156 — CLAUDE.md numeric claims drift because nothing re-derives them (P2)

- **Status**: OPEN
- **Blocked on**: nothing — mechanical
- **Verified**: 2026-09-03 — each count re-measured
- **What**: audit findings DOC-1..DOC-9, DOC-15..DOC-19, INFRA-3, INFRA-7, TEST-8 (Slice E).
  Measured vs claimed: gates **95** not 90 (`pre-commit.sh` says 89 — three surfaces, three numbers);
  live tables **50** not 47 (`CLAUDE.md:224`, `:819`, `database.md:12`), with `alerts`,
  `readiness_daily`, `admin_metrics_daily` documented nowhere; GATE_INDEX **49 of 96** not "49 of 87";
  `presence_only:` **10** not 6; `docs/reviews/` **87 of 177** not "81 of 164"; committed
  `feedback_*.md` **1** not two; nested `lib/**/CLAUDE.md` **12** vs §7's 10.
- **The control that proves the mechanism**: every GATED numeric held
  (`check_context_artifact_budget` → PASS, 3 within band); nearly every UNGATED one drifted.
- **Fix is a gate, not a sweep**: `check_claude_md_numeric_claims.dart` re-deriving each count from
  its source of truth. ⚠ Two exclusions: the live table count cannot be gated (a pre-commit gate must
  not need DB access), and DOC-15/16/17 are **not** count drift — they are dangling method names
  (`logSteps`/`logMood`/`logEnergy`: 0 hits repo-wide), dangling `test/contracts/` paths (3 missing),
  and a dangling file path (`profile_screen.dart` does not exist). Those need path/symbol resolution,
  which Gate 26 (§N headings only) does not do.
- **DOC-18 is an invariant edit**: rule 14 protects `plan_generator.dart`, now a **5-line re-export
  shim** — repoint it at `plan_engine/plan_generator.dart`.
- **INFRA-7**: the 14 non-root `CLAUDE.md` (207 KB) are auto-loaded agent context and sit outside
  `backups/context_artifact_sizes.json`, which tracks 3 files.
- **Related**: `docs/audit/2026-09-02/remediation-plan.md` §11 Slice E.

## OI-157 — no SAST and no SCA run anywhere in CI (P1)

- **Status**: OPEN
- **Blocked on**: founder call on Semgrep scope
- **Verified**: 2026-09-03 — grep, 0 hits
- **What**: audit findings INFRA-1 / DEP-5 (the founder-seeded item) + DEP-9.
  `grep -rniE "semgrep|opengrep|codeql|trivy|gitleaks|snyk|osv-scanner|npm audit|pub audit"
  .github/ scripts/` → **0**. `.github/workflows/` holds one file; its 7 jobs are analyze, unit-test,
  deno-edge-functions, audit-gates, plan-review-record, supabase-tests, build-check.
  `deno check` type-checks but applies no security rules. The ~95 `check_*.dart` gates encode KNOWN
  bug classes, so they are structurally blind to unknown ones.
- **SCA is the wider, unseeded half**: `dependabot.yml` covers `pub` (:13) and `github-actions` (:51)
  only — no npm, no Deno, across ~110 server-side remote imports.
- **Scope recommendation**: Semgrep (Apache-2.0; Opengrep only matters for the paywalled ruleset)
  scoped to `supabase/functions/` — Dart support is thin and `lib/` already has ~95 bespoke gates
  plus `flutter analyze`. **Coupled to DEP-9**: `deno.lock` is gitignored (`.gitignore:140`), so 105
  integrity hashes exist on one machine only; URL pins fix the version, never the bytes. Commit the
  lockfile first, then scanning has something to scan.
- **Related**: `docs/audit/2026-09-02/remediation-plan.md` §6.

## OI-158 — tests and gates that cannot fail (P2)

- **Status**: OPEN
- **Blocked on**: TEST-1 needs one device run to establish truth
- **Verified**: 2026-09-03 — source-verified
- **What**: audit findings TEST-1..TEST-7, TEST-9..TEST-13, ARCH-6, CODE-14.
  **TEST-2**: `test('SKIPPED: …', () {});` then `return` renders as a **PASS** in 5 live-cloud files —
  a credential-less run is indistinguishable from success. The sibling `redeem_referral_test.dart:157`
  already diagnoses and fixes this; the lesson reached 1 of 6 files.
  **TEST-3**: `subprocess_test_timeouts_declared_test.dart` asserts `hasLength(3)` on its guarded
  set, so **adding a 4th guarded file fails the test**; `sot_registry_citations_test.dart` spawns 2
  subprocesses with no `@Timeout`. **TEST-4**: `dart_test.yaml` still has no repo-wide `timeout:` —
  the self-documented better fix, still undone; do BOTH (a repo-wide timeout raises the floor for
  genuinely hung tests). **TEST-1**: ~129 non-skipped `integration_test/` tests are run by nothing
  (`pre-push.sh:141` and `test.yml:112` are both `flutter test test/`); they may not even compile.
  **INFRA-4/TEST-5**: Gate 42 `exit(0)`s if `sot_registry.yaml` is absent and never resolves a
  `behavioral_test_path:` to disk. **ARCH-6**: Gate 46 claims to catch an 8th leak-prone singleton
  against a hardcoded const of 7. **CODE-14**: Gate 20 advisory 3.5 months, live **81+** findings,
  and its tracker OI-44 is CLOSED and about a different topic.
- **blocked_on_user**: TEST-12 — all 4 Patrol device flows are `skip: true` and Gate 54 stays green;
  needs a founder run on the Pixel before the gate means anything.
- **Related**: `docs/audit/2026-09-02/remediation-plan.md` §4.

## OI-159 — sync and Edge Function correctness residue (P2)

- **Status**: OPEN
- **Blocked on**: nothing — but see OI-154 for the ARCH-1 half
- **Verified**: 2026-09-03 — source-verified
- **What**: audit findings ARCH-2..ARCH-5, ARCH-7..ARCH-10, CODE-5, CODE-9, CODE-10, CODE-11, CODE-12.
  **ARCH-2**: `sync_queue.dart:8-12` documents 4 drain triggers; `connectivity_plus` is **not a
  dependency** (`grep -c connectivity pubspec.yaml` → 0) and no periodic timer exists — a transient
  failure waits for a cold launch or a manual tap. **ARCH-3**: `_backoffSeconds` has 7 entries but
  `_isDue` clamps to `retryCount-1` while dead-lettering at `>= 7`, so the 24h step is
  **unreachable** — real budget ≈ **2h35m**, not ~26h; and the test cited at `:102` to pin it
  (`sync_queue_retry_budget_consistency_test.dart`) **does not exist** — repo-wide grep returns only
  the citation. **ARCH-4**: `_executeUserProfileUpsert` (`sync_service.dart:745-757`) lacks the
  cross-account guard both siblings carry (`:689-693`, `:724-728`). **CODE-10**: a weekly-recalc run
  where 49% of users failed writes `success` to `cron_call_log`, so the health alert can never see it.
  **CODE-11**: an unchecked read feeds a spread-merge that can replace a day's `snapshot_json` with
  three keys. **CODE-5**: fire-and-forget embedding write; `EdgeRuntime.waitUntil` appears **nowhere**
  in the tree. **CODE-9**: IST date concatenated with a `Z` suffix — 5h30m window drift.
- **Related**: `docs/audit/2026-09-02/remediation-plan.md` §5.

## OI-160 — dependency + build-toolchain hygiene (P2)

- **Status**: OPEN
- **Blocked on**: DEP-7 needs a founder unpin decision
- **Verified**: 2026-09-03 — versions read from files
- **What**: audit findings DEP-1, DEP-2, DEP-3, DEP-4, DEP-6, DEP-8, DEP-11, DEP-13, CODE-13.
  **DEP-8**: CI builds the APK on **JDK 17** (`test.yml:494`) while the machine and CLAUDE.md require
  **JDK 21** (`openjdk 21.0.12.1`) — CI cannot catch a JDK-21-only Gradle failure.
  **DEP-2/DEP-3**: `@supabase/supabase-js` at 3 versions (37× 2.39.3, 1× 2.42.0, 2× 2.45.4) and
  `deno.land/std` at 3 (9× 0.177.0, 3× 0.208.0, 62× 0.224.0) — the Feb-2023 `std@0.177.0` sits on the
  payment path. **DEP-1**: `import_map.json` is inert — 0 imports resolve through it.
  ⚠ **Do NOT simply delete it**: Gate 27 asserts THREE things, and its floating-pin scan is wrapped in
  `if (importMap.existsSync())` (`check_import_map_present.dart:62`), so deleting the file disables
  the detector during the very work that converges pins (§4.11 inversion). Make the scan
  unconditional FIRST. Note the scan matches **only** `supabase-js` (`:71`), so DEP-3 gets no cover
  from it. **DEP-6**: 84 packages locked below available, 11 constraints below resolvable.
  **DEP-11**: `riverpod_annotation` (a runtime dep with 0 `@riverpod` uses and 0 `.g.dart` files),
  `cupertino_icons`, `pg` all unused.
- **DEP-7 (blocked_on_user)**: pub's solver now shows `share_plus 13.3.0` as *Resolvable*, so the
  block recorded in `project_share_plus_13_blocked.md` may have lifted. Needs a real
  `pub upgrade --dry-run` (runnable without the founder) and then an unpin decision (not).
- **Related**: `docs/audit/2026-09-02/remediation-plan.md` §6.

## OI-161 — two blind spots in our own observability and discipline gates (P3)

- **Status**: OPEN
- **Blocked on**: INFRA-13 is platform-tier, needs its own review
- **Verified**: 2026-09-03 — live query + grep
- **What**: audit findings INFRA-12, INFRA-13.
  **INFRA-12** — telemetry `error_code` values are opaque: one live hour (2026-08-29 18:00) held
  `minified:a0Y` ×47, `String` ×22, `minified:a4d` ×4. `String` is exactly the
  `error.runtimeType.toString()` antipattern lens L32 names, and `minified:*` are unresolved web-build
  symbols. Writer is `lib/core/services/error_telemetry.dart:267,278`. These rows also count toward
  the alert threshold while carrying no diagnostic value.
  **INFRA-13** — `check_gate_scripts_wired.dart:62-77` contains *"tracked separately"* ×4 and
  *"dedicated remediation batches"*, which §4.2 bans. `check_no_deferral_euphemism.dart:15-16` scans
  only staged `*.md` plus a full sweep of CLAUDE.md and `.claude/skills/**/SKILL.md` — it **never
  scans `.dart` source**, so the gate built to catch deferral euphemisms is blind to the ones inside
  gate source.
  ⚠ **INFRA-13's fix is not a one-line widening**: the same banned phrases appear in
  `check_no_deferral_euphemism.dart`'s own header (it quotes the ban), in `discipline_hook.dart`, and
  17× across `lib/`+`test/`+`supabase/`. Markdown has a `deu-quote` escape (`:129-130`); a Dart-comment
  equivalent must be designed, and that script self-declares **platform tier** (`:37-38`), so the
  change needs its own plan-review record + B-pass.
- **THIRD instance, added 2026-09-03 by the Slice A B-pass (`docs/reviews/db5584050b6b-review.md`
  Finding 3): Gate 42 under-reports its own tally.**
  `dart run scripts/check_sot_behavioral_test_paths.dart` prints
  *"…; 7 carry presence_only: true (Deno-EF/static)"* while
  `grep -c "presence_only: true" docs/sot_registry.yaml` → **12**. Cause at
  `scripts/check_sot_behavioral_test_paths.dart:78-86`: the classifier is
  `if (hasBehavioralPath) … else if (hasPresenceOnly) …`, so a concept carrying BOTH fields — the
  CORRECT, documented pattern — is bucketed as behavioral for reporting and never counted.
  ⚠ Does NOT affect the PASS/FAIL verdict (a concept needs only one of the two fields), so this is
  a self-reported-count defect, not a coverage hole. Same class as CLAUDE.md rule 21's own
  *"6 entries carry it today"*, which is likewise wrong — it is 12.
  Fix: count both independently, or test `presence_only` first. Left here rather than folded into
  Slice A because it is a platform-tier gate edit unrelated to that slice's correctness, and the
  slice was deliberately narrowed after two review rounds.
- **NOT a finding — recorded so it is not re-raised**: the 37-day client-error alert silence is
  CORRECT. The detector is alive (670 succeeded / 2 failed in 7 days) and thresholds were tuned
  2026-06-06 to `info_at: 100` REAL errors/hour excluding `event`/`info` breadcrumbs; the worst recent
  hour held 76 real errors. Verified by re-measuring the hour under the actual rule, including the
  failure-shaped op_type re-inclusion (which added ~0).
- **Related**: `docs/audit/2026-09-02/findings-by-lens.md` INFRA-5 resolution.

## OI-163 — the four-tag migration header has NO gate, and two places claimed it did (P2)

- **Status**: OPEN
- **Blocked on**: nothing — needs a gate written, mutation-proven, ledger entry
- **Verified**: 2026-09-05 — repo-wide grep + the live cost on migration 129
- **What is true**: `supabase/migrations/CLAUDE.md` mandates a four-line header (`Intent:`,
  `Destructive?:`, `Rollback strategy:`, `Linked diagnose-doc:`). **Nothing enforces any of it.**
  `grep -c Destructive scripts/pre-commit.sh` → 0; no `check_*.dart` reads the tags. The only
  repo-wide hit for `Destructive?:` under `scripts/` is `seed_exercise_library.js:74`, which
  WRITES the tag into a migration it generates.
- **Why it is filed rather than assumed harmless**: that file asserted, in TWO places, that the
  pre-commit hook greps for the tags. Both were false and both were believed. Corrected
  2026-09-05 (`485bde42`) to say self-attested — but a correction is not a gate.
- **It has already cost one migration, permanently**: 129 shipped with `Intent:` and
  `Rollback strategy:` only, while its own diagnose-doc (`e7c4b2`) asserted it "carries the
  four-tag header". Caught by a context-blind B-pass grepping instead of reading. An applied
  migration is IMMUTABLE, so the omission cannot be repaired — only recorded.
- **Shape of the fix**: a `check_*.dart` reading the STAGED blob of any added
  `supabase/migrations/*.sql`, requiring all four tags. Rule 24 applies — mutation proof + a
  `gate_test_ledger.yaml` entry in the same commit. Grandfathering by name is the established
  pattern for the migrations that predate it.
- **Related**: `supabase/migrations/CLAUDE.md` (the correction), diagnose `e7c4b2`, OI-135
  (the sibling class: the ledger `hash` field is present-but-never-compared).

## OI-164 — the shared QA account caps CI at ~3 runs per IST day (P2)

- **Status**: OPEN
- **Blocked on**: a founder decision on test-account provisioning
- **Verified**: 2026-09-05 — live `usage_counters` + the arithmetic + a red CI run
- **What changed**: OI-162 slice 2 (migration 129) made the chat cap actually enforce. It counts
  a durable ledger now instead of a table `rolling-context` prunes nightly.
- **The arithmetic**: `ai_proxy_test.dart` sends THREE live chats per run (T15/T18/T19), all as
  ONE shared QA account, against a 10/day free cap. **Three full CI runs per IST day**; the
  fourth is refused. Observed live: `test6@gmail.com chat_app used=10`, and `485bde42` went red
  with `Expected: <200> Actual: <429>`.
- ⚠ **Main is NOT red today and this is not urgent.** `c46ccd5b` taught those tests to accept
  200 OR 429 and assert the contract of each, so the ceiling no longer reddens the build. **The
  ceiling itself is unchanged** — that fix corrected an assertion, it did not buy quota.
- **Why it will get worse**: slices 3 and 4 move six more quota readers onto the same ledger, and
  any new live-quota test spends the same account.
- **Options, none chosen**: a dedicated per-run QA account; a PRO QA account (the chat trigger
  exempts PRO entirely, so its chats cost nothing); or resetting the counter pre-run — which is a
  CI job mutating prod state and is the worst of the three.
- **Related**: diagnose `e7c4b2`, `test/edge_functions/ai_proxy_test.dart`
  (`chatBodyOrAssertCapped`), root CLAUDE.md §4.9 enforcement-repair row.

## OI-166 — regeneration RESTARTS the periodization wave instead of continuing it, so the wave index and the week counter disagree (P2)

- **Status**: OPEN
- **Blocked on**: OI-190 only. OI-175 (the window-alignment half — `redoWeek4`/`holdWeek` + the strip's `isCurrent` clamp) CLOSED 2026-11-16 by generator step 3D (`redoWeek4` deleted, the Monday-aligned `holdWeek` always on, the marker follows the hold; diagnose `d3b7e5`). Unit 1 (`7f6cf74b`) and Unit 2 (`de52f1e8`) have both SHIPPED; what is left of this issue lives in OI-190 (OI-189 CLOSED 2026-09-13, `b9e4d1`). The filed symptom's "now" highlight past real week 4 is fixed by OI-175's marker (`weekChipLit`: during a hold only today's H chip is lit), so this stays OPEN for OI-190 only.
- ⚠ **Blast radius is `account`, NOT `≥platform`** — corrected 2026-09-07 by running the classifier over the actual de-duplication file set (`lib/core/services/**` → `docs/blast_radius.yaml:326`; `lib/features/ai_coach/**` → `:235`; positive control `sync_workout.dart` → `platform`, so the classifier discriminates). `bpass: accepted` is still required and still planned — `account` mandates the ×2 review and a self-initiated B-pass (§4.3). This line previously asserted `≥platform` on no measurement
- ⚠ **SPLIT 2026-09-07 after FIVE non-converging review rounds** (§4.12.1: *"successive reviews keep surfacing new material issues ⇒ the unit is too large"*). Round 5 found 7 P1s, **four of them inside round 4's own remediations**, and independently recommended the same split point. **Unit 1 (converged, ships)**: the `check_single_schedule_row_builder.dart` gate scoped to `lib/` and defaulting to warn · `rawWeekNumber()` extracted from `getCurrentWeekNumber()` · implementation D's (`hotel_workout_planner.dart`) three wrong stamps corrected per-row-date. **Unit 2 (re-planned from scratch)**: the pure `buildScheduleRows`, callers A/B/C, the deload dual write, the coach's `current_plan` write, and the preview-cache staleness rule. Plan + all five rounds' findings of record: `docs/audit/oi166-regen-wave-alignment-plan.md`
- ⚠ **OPEN DESIGN QUESTION owned by the Unit 2 re-plan — Q7, the `switch_goal` refresh regression** (raised round 3, unclosed through rounds 4 and 5): bounding a regen's writes at `plan_end` means a `switch_goal` no longer refreshes orphan rows past it, so those keep **old-goal** workouts where today they are rewritten. Options: (a) accept until OI-174's prune, leaving stale forward workouts after an explicit goal change; (b) extend the regen's delete range past `plan_end` to cover existing forward rows — OI-174's prune scoped to a single regen. Lean is (b): a regeneration leaving stale forward workouts contradicts what the user asked for, and "rows this regen is replacing" is a smaller claim than a global prune. **Recorded here rather than in the plan doc because that doc is being rewritten and an open question inside a document under rewrite has no owner**
- **Verified**: 2026-09-06 — every citation below re-read in-session against source
- **Identified**: 2026-09-06 · filed as "the AI-coach regen writes ROWS but never `current_plan`", then WIDENED the same day: a founder-led brainstorm found the same defect class on the **shipped Edit-Profile path**, which DOES write the blob and is still wrong
- **The defect, one sentence**: a regeneration lays out a **fresh 4-week wave anchored at the current week's Monday**, while `getCurrentWeekNumber()` keeps counting from `plan_start` — so the wave index and the week counter disagree by `(currentWeek − 1)` for the rest of the phase
- **Two entry points, one cause**:

  | | AI coach (`RegeneratePlanPlanner`) | Edit Profile (`generateAndScheduleFromDate`) |
  |---|---|---|
  | Writes `current_plan`? | **No** — `grep -c` for `current_plan`/`_planKey`/`week_plans` on `regenerate_plan_planner.dart` + `workout_write_service.dart` → **0 and 0** | Yes, `workout_schedule_read_service.dart:388` |
  | Moves `plan_start`? | No | No — `:382-386`, written only `if (isFirstGeneration)` |
  | Symptom | the strip shows the OLD phase's wave, indefinitely | the strip highlights the WRONG NODE, by one per elapsed week |

- **Worked example (Edit-Profile path, real dates)**: joins Tue 1 Sep 2026 ⇒ `plan_start` normalizes to **Mon 31 Aug**, `plan_end` 27 Sep. Weeks: W1 31 Aug–6 Sep · W2 7–13 · W3 14–20 · W4 21–27. He regenerates Wed 9 Sep. `_normalizeToMonday(9 Sep)` = **Mon 7 Sep** — exactly W2's own boundary, so the DATES align and only the INDEX is wrong. The new wave's `week_plans[0]` now covers 7–13 Sep, but `getCurrentWeekNumber()` = (9 Sep − 31 Aug) = 9 days ⇒ `9~/7+1` = **2**, and `phase_arc_strip.dart:102` renders `isCurrent: (i + 1) == arc.currentWeek` ⇒ it highlights `week_plans[1]`:

  | dates | counter says | strip highlights | he actually trains |
  |---|---|---|---|
  | 9–13 Sep | 2 | overreach | baseline |
  | 14–20 Sep | 3 | peak | overreach |
  | 21–27 Sep | 4 | **deload + the reason line** | **peak** |
  | 28 Sep–4 Oct | 5 → clamped 4 | deload | deload (right by accident) |

- ⚠ **The week-4 row is the sharpest symptom and it lands on a feature shipped 2026-09-06.** The deload reason line gates on `arc.currentWeek == 4` (`phase_arc_strip.dart:74-75`), so it explains a deload during the user's PEAK week. **Unit B's guard cannot catch this by construction**: `validatedDeloadReason` compares the stamp against week 4 of the blob, and week 4 of the blob genuinely IS a deload. Both halves are self-consistent; both point at the wrong week
- ⚠ **A defensive workaround for this already exists inside another feature.** `deload_evaluator.dart` guard 5 bails on any week-4 row whose `generated_via` starts `ai_coach`, because "their own week-numbering + unconditional wave + never-persisted base make an arithmetic un-deload unsafe". The fix below removes the reason that guard has to exist
- **Corroboration**: `workout_schedule_read_service.dart:1182`'s own comment predicts "a `current_phase==1` plan with **week-5/6 rows**" — exactly what a week-2 (→ week 5) or week-3 (→ week 6) regen produces under the current fresh-4-weeks layout
- **Locked design (founder, 2026-09-06)**:
  1. **Base week is the join date, always.** `plan_start` never moves on a regen (already true in code; now an affirmed invariant, not an accident). Founder's reason includes future billing alignment
  2. **A regen writes rows only up to the current phase's end** (`plan_end`) — never beyond; later weeks are the next phase's business. Kills the week-5/6 orphans
  3. **A regen CONTINUES the wave (weeks N..4); it never restarts it at 1.** Wave index and `getCurrentWeekNumber()` then agree by construction, so the arc defect goes away structurally rather than by a display patch
  4. **Regen in week 4 ⇒ that ONE week only**, carrying whatever character week 4 currently holds
  5. **A goal/equipment change mid-phase does NOT move the deload** — week 4 stays the deload of the original base (founder: simpler to maintain)
  6. **One rule for every regeneration entry point** — AI coach, Edit Profile, anywhere else
  7. **The cold-start weight estimate is free for all tiers** → split out as **OI-173**
  8. **A regen READS the deload decision; it never re-runs it.** The week-3→4 rollover has already decided by then, so the regen preserves week 4's current `week_character` (`deload` stays deload; an already-lifted `working` stays working). Chosen over clearing `deload_evaluated_for_phase_<N>`: no "regenerate repeatedly until the deload lifts" exploit, and one decision per phase as designed. ⚠ Implementation: a LIFTED week 4 must regenerate as the WORKING variant — the `working_sets`/`working_reps` stash (SoT `deload_working_base_stash`) already exists for exactly this
  9. **Coach truncation is STATED, not silent.** A request longer than the phase's remaining weeks is truncated to them and the coach says so, naming the phase end (enforcement is the SILENT clamp at `regenerate_plan_planner.dart:143`, `final n = weeks.clamp(1, 12);` — `:61` is only a doc comment; and `RegeneratePlanResult` returns just `totalWeeks` (`:305-312`), so stating the truncation needs a NEW requested-vs-granted field out of `plan()`, i.e. a signature change, not copy alone). Proposed copy — card context line `Rest of phase rebuilt — 3 weeks`; coach reply "Rebuilt the rest of this phase — 3 weeks, through 27 Sep. Weeks beyond that come with your next phase." The coach reply is model-generated, so this lands as a prompt / tool-result instruction, not a literal string
- ⚠ **Round 1 of the plan review (2026-09-06) found a P0 in the first draft's rule, and it constrains any fix here**: `getCurrentWeekNumber()` CLAMPS to 1..4 (`:1263`), so `4` means week 4 AND weeks 5, 6, 7… identically. `redoWeek4()` (`workout_schedule_write_service.dart:178-215`) extends `plan_end` by 7 days WITHOUT moving `plan_start` and is the live free-tier “keep training Phase 1” write (`keep_training_phase1_action.dart:29-36`, since `enable_hold_weeks` is OFF). In that state `isPhaseExpired()` is FALSE (`:1360`), the delete loop (`:362-372`) runs FIRST, and a rule keyed on the clamped week would **delete the remaining days and write nothing**. Any fix must key on the UNCLAMPED week and refuse BEFORE deleting. Invariant: **a regeneration never deletes a row it does not replace.**
- ⚠ **A fourth disagreeing number, not in the table above**: rows carry `'week'`, stamped from the LOOP INDEX (`:271, :303, :473, :502`; `regenerate_plan_planner.dart:278, :352`) and rendered as “Week N” on the Home today-card (`hold_week_labels.dart:133` ← `home_screen.dart:798`) and the day-detail sheet (`:146` ← `day_detail_sheet.dart:108`). A fix that aligns only `week_character` leaves both Home surfaces wrong.
- **Follow-on filed**: **OI-174** — this unit stops NEW past-`plan_end` rows; it does not prune existing ones, which are sync-durable and delay the PRO phase advance.
- ⚠ **A SECOND live bug the same fix cures, found 2026-09-06 while resolving plan-review Q3: the AI coach schedules workouts on the WRONG WEEKDAYS.** `_getDayPattern` returns Monday-indexed values and says so inline — `regenerate_plan_planner.dart:118-131`, `case 3: return [0, 2, 4]; // Mon, Wed, Fri`, documented at `:116` as *"Returns 0-indexed weekdays (0=Mon, 6=Sun)"*. `generateAndScheduleFromDate` honours that by laying each week out from a Monday (`:435-439`, `weekStart = monday.add(week*7)`). **The coach does not**: `start` defaults to TODAY (`:144-146`, `startDate != null ? DateTime.parse(startDate) : _today()`), `weekStart = start.add(weekIdx*7)` (`:224`), and the Monday-indexed pattern is then applied as an OFFSET FROM START (`dayPattern.contains(dayOfWeek)`). So a 3-day user who asks the coach to regenerate on a Wednesday is scheduled **Wed/Fri/Sun instead of Mon/Wed/Fri**. It fires on every coach regen not initiated on a Monday. The planner's own header claims the opposite (`:99-101`: *"Day-of-week pattern matches [WorkoutScheduleService._getDayPattern] exactly so the rest-day distribution stays consistent with manual plan generation"*) — a comment asserting an invariant the code does not hold. Anchoring the coach to plan-week Mondays, which decision 3 already requires, fixes it. ⚠ Rows ALREADY written with skewed weekdays are not repaired by the fix; they are corrected the next time anything regenerates that window, and rewriting them proactively would be a destructive migration over a user's live forward plan — tracked here, not silently assumed away.
- **One unit closes four things**: this OI · the (previously unfiled) Edit-Profile off-by-N · the week-5/6 orphan rows · and it retires the reason `deload_evaluator` guard 5 exists
- ✅ **UNIT 2 SHIPPED 2026-09-12** — `cecda187` on `regen-wave-unit2`, merge `de52f1e8`, CI run 34678095394 green (7/7 jobs). Diagnose `d7f3b2`; record `docs/plan-reviews/regen-wave-unit2.md` (9 rounds, converged, `bpass: accepted`); ledger `docs/audit/regen-wave-unit2.closure.yaml`. Closes the CONTENT half: `contentFlavorIndex((w-1)%4)` cycles the wave past week 4 for both writers, B's loop is anchored to the stored `plan_start` and bounded at the stored `plan_end`, and the AI-coach path (writer C) now writes `current_plan` (a spliced 4-node window preserving completed weeks) — so the phase-arc strip no longer renders a stale wave after a coach regen. **What this did NOT close, each now with its own number:** the window-alignment half and the strip's `isCurrent` clamp (OI-175, pre-existing); **Q7 below — dropped by the re-plan, never decided** (OI-189, filed 2026-09-12 when a post-ship audit found zero mentions of it across v4→v10, nine rounds and the B-pass); and the founder's 2026-09-07 "one implementation" de-duplication, which Unit 2 deliberately did not do — B and C were fixed in place — leaving Unit 1's §4.11 gate WARN-only with no flip owner (OI-190).

## OI-174 — schedule rows written past `plan_end` are never pruned, and they delay the PRO phase advance (P2)

- **Status**: OPEN
- **Blocked on**: none — NARROWED 2026-09-13 by OI-189 (see the last bullet): the local half is closed; what remains is the cloud `scheduled_workouts` prune + a freshness guard on `PlanWindowReanchor`, platform tier, needs its own plan
- **Verified**: 2026-09-13 — re-derived while closing OI-189: `_syncScheduledWorkouts` is upsert-only (never deletes a cloud row); `_restoreWorkoutPlan` (`sync/sync_workout.dart:1131`, every returning launch), `_restoreScheduledWorkouts` (since 2020-01-01) and `plan_integrity_reconciler.dart:288-306` are all unbounded by `plan_end`; `PlanWindowReanchor.resolve` (`plan_window_reanchor.dart:45-60`) treats a differing cloud window as authoritative. Both prod censuses 2026-09-13 → 0 rows past `plan_end` (10 users, 369 rows each copy)
- **Identified**: 2026-09-06 · surfaced by round 1 of the OI-166 plan review (finding P1-3), which caught the OI-166 plan claiming these rows were "fixed" when the fix only stops NEW ones being created
- **How they get there**: a mid-phase regen lays out 4 fresh weeks from the current week's Monday, so a week-2 regen writes through `plan_start+34` and a week-3 regen through `plan_start+41` — i.e. week 5 and week 6 rows inside a 4-week phase. `workout_schedule_read_service.dart:1182`'s own comment already warns about "a `current_phase==1` plan with week-5/6 rows". **OI-166 stops the creation; it does not clean what is already there**
- **They are durable, not transient**: `sync/sync_workout.dart:1036-1043` snapshots **every** `schedule_*` key with no date filter into `plan_json.schedules`, and `_restoreWorkoutPlan` (`:1131+`) / `plan_integrity_reconciler.dart:290-300` re-apply them across reinstall and across devices. `test/contracts/phase_adherence_rate_test.dart:191-208` already encodes the week-5/6 state as live reality
- **Consequence beyond tidiness**: `isPhaseExpiredFrom` returns false while any workout row exists on-or-after today (`:1376-1379`), so orphan rows keep a finished phase looking un-expired for up to 7 days. `autoGenerateNextPhaseIfNeeded` early-returns on `!isPhaseExpired()` (`:546`) and `deload_evaluator.dart:61,63` read the same pair — so **the PRO phase advance is delayed** for exactly the users who regenerated mid-phase
- **Why it is NOT folded into OI-166**: pruning is a destructive one-time migration over user data with its own blast radius, and cleaning it CHANGES phase-advance timing (it starts firing on schedule) — a real behaviour change on a PRO path needing its own test. OI-166 is a layout fix. Keeping them separate is a scope split, **not** a §4.2 deferral: OI-166 ships complete and correct without this, and this is filed with a terminal owner rather than left as an intention
- ⚠ **The design question that must be answered first**: what happens to a **`completed`** orphan — a workout the user genuinely performed, logged, and earned a streak for, that happens to sit past `plan_end`? Deleting it destroys real history and could move streaks/PRs/adherence. A prune almost certainly must keep `completed` rows and remove only `planned`/`rest` ones, but that needs stating and testing, not assuming
- **NARROWED 2026-09-13 by OI-189 (`b9e4d1`, branch `oi189-plan-end-bound`)** — what is now TRUE on the device: (i) no phase-layout writer creates a row past `plan_end` any more (A by construction, B since `d7f3b2`, C since `b9e4d1`); (ii) every regen — Edit Profile, coach `regeneratePlanBlock`, coach `switchGoal` — sweeps non-completed rows past `plan_end` locally (`sweepNonCompletedRowsPastPlanEnd`) and pushes `plan_json` right after, so the `plan_json` cloud copy no longer resurrects them; (iii) the `completed`-orphan question above is ANSWERED: completed rows are history and are KEPT by the sweep (the same rule the in-window delete loop applies); (iv) founder decision D2: user-placed rows past `plan_end` (assignTemplateToDate, coach hotel workout, coach reschedule destination) are swept too. **What remains, owned here**: (a) the cloud `scheduled_workouts` table is never pruned — `_syncScheduledWorkouts` is upsert-only — and the three restore writers are unbounded, so a row swept locally can RETURN on a restore (reinstall / new device) until the next regen sweeps it again; (b) an OFFLINE phase advance (writer A with `pushPlanWindow: true`, or `redoWeek4`) cannot push, so `PlanWindowReanchor` can mirror the STALE cloud window back on the next launch and the sweep would then delete the live phase's rows — mitigated by the immediate pushes (online case closed), not eliminated. **Fix design**: a cloud delete issued by the sweep for the same keys (check the RLS delete policy on `scheduled_workouts` first) + a freshness guard on the reanchor (a cloud window older than the local one is not authoritative). Platform tier. A restore-side date filter was REJECTED (hides the stale rows, does not remove them).
- ⚠ **A FOURTH residual, found 2026-09-13 by OI-189's own B-pass (finding B-3), distinct from all
  three above:** `isPhaseExpiredFrom`'s own predicate `_scheduledWorkoutDays()`
  (`workout_schedule_read_service.dart:1642`, pre-existing, untouched by OI-189) filters rows by
  `type` only, never by `status` — so a FUTURE-dated `completed` row past `plan_end` (correctly
  preserved by OI-189's sweep as history) still keeps `isPhaseExpired()` false, reproducing this
  entry's own "orphan rows delay the PRO phase advance" symptom for that one row shape. Verified
  by a probe test (seed a future-dated completed row 3 days out, plan_end 5 days past: sweep
  removes 0 as it should, `isPhaseExpired()` stays false before AND after). Not fixed by OI-189 —
  scoped out as touching a different, pre-existing function with its own blast radius. Fix design:
  `_scheduledWorkoutDays()` (or `isPhaseExpiredFrom` itself) needs a "not completed" filter to
  match the sweep's own rule, symmetric with how the sweep already treats completed rows as
  history that should not block anything.
- ⚠ **A NEW cloud reader of rows past `plan_end`, 2026-11-16 (generator step 3D, B-pass seat A F2/F4):** Unit 3D-a's server hold rule (`supabase/functions/_shared/hold_week.ts`, deployed in weekly-recap-ready v29 / weekly-report v41) reads `scheduled_workouts.week_number > 4` for the current IST week and does not read `plan_end`. Every local delete of a `schedule_*` row stays local (`_syncScheduledWorkouts` is upsert-only; `index.commit(liveKeys:)` prunes the skip index only), so a cloud copy of a deleted hold row can still make the Sunday push say "Hold week" for that week. Two new local deletes join the existing sweep: `holdWeek`'s orphan clean-up (rows dated before this week's Monday, so never the current week) and its rollback after a failed row write (`_rollBackHoldRows`: a target date that had no row is deleted; a date that had a row is rewritten, and that push corrects the cloud). The rollback case needs a failed Hive write after an earlier row's push went out. The cloud prune this entry owns closes it.

## OI-169 — a local run of `test/edge_functions/` reports "All tests passed" having executed nothing (P2)

- **Status**: OPEN
- **Blocked on**: nothing — needs a decision on which signal to use
- **Verified**: 2026-09-07 — `flutter test test/edge_functions/ai_proxy_test.dart` → `00:00 +1: All tests passed!` on a file containing ~24 tests. `--dart-define-from-file=.env` changes nothing, because the missing keys are not in `.env`
- **Identified**: 2026-09-07 · while verifying the fix for diagnose `a7c3e9`
- **Symptom**: every file under `test/edge_functions/` opens with a credential gate — `if (!SupabaseTestHelper.hasCredentials) { test('SKIPPED: …', () {}); return; }`. `SUPABASE_TEST_EMAIL` / `SUPABASE_TEST_PASSWORD` are **CI-only secrets**, absent from the local `.env`, so the whole file collapses to that one placeholder and reports GREEN.

- **Why this is worse than an ordinary skip**: the placeholder is a PASSING test, so the runner's colour, exit code and summary line are all indistinguishable from a real pass. The only tell is the COUNT — `+1` where two dozen were expected — and a count is exactly what a human skims past. It cost a false "the fix is verified" claim during a red-`main` repair, which is the worst possible moment to be wrong about whether a test ran.
- ⚠ **The skip itself is correct** — a dev machine has no business holding CI secrets. The defect is that the skip is INVISIBLE, not that it happens.

- **Options**:
  1. Make the placeholder a real `skip:` (`test('…', () {}, skip: 'CI-only secrets')`) so the runner prints `~1` instead of `+1`. One-line change per file, and `~` is visually distinct.
  2. Have the placeholder PRINT a loud banner naming the missing variables.
  3. A gate asserting every `test/edge_functions/**` file uses the `skip:` form, so a new file cannot reintroduce the silent shape.
- **Recommendation**: option 1 + option 3. `skip:` is the mechanism Dart already has for exactly this, and it changes the summary line, which is the thing that lied.

## OI-177 — the live-cron snapshot that gives Gate 31 its only fileless-migration coverage has no regeneration trigger, and is already stale (P2)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-09-10 — `backups/live_cron_jobs.json` holds **28** jobs; `select jobname from cron.job` returns **29**. The absentee is `usage_counters_retention_daily` (jobid 37), scheduled by `128_usage_counters.sql`. The snapshot has not been regenerated since `887fbd82`, the commit that created it.
- ⚠ **NOT a live coverage gap today, and the entry says so up front so nobody fixes the wrong thing**: that job IS in `128_usage_counters.sql` and IS in `CRON_REGISTRY.md`, so Gate 31's input A (the migration scan) sees it and the gate legitimately passes — `PASS: 6 job(s) from migrations and 28 from the live snapshot`.
- **The actual risk, which is narrow and specific**: the snapshot exists *only* to catch jobs input A cannot see — a migration applied to prod leaving no `.sql` file, which is exactly what happened on 2026-08-15 and went unseen for five days (OI-132). **A stale snapshot is dangerous for precisely the one class it was built to cover, and harmless for everything else.** It went stale within three weeks of being created.
- **Why it went stale**: regeneration is "a documented step on any migration that schedules or unschedules a job" — i.e. an intention. `scripts/check_cron_registry.dart:42-43` states the limitation honestly ("proves registry-vs-snapshot parity, not snapshot-vs-live freshness"), so this is a known, disclosed hole rather than a surprise. CLAUDE.md §4.13 point 6 already names the pattern: everything with a gate holds, everything on intention decays.
- **Proposed repair**: give it a trigger rather than a reminder — either a §5 close-out row (the mechanism that carries worktree retirement and the context budget, both ungateable for the same reason), or a gate comparing the snapshot's last-touched commit against the newest migration containing `cron.schedule`. The latter is checkable offline and needs no credentials, which matters because CI holds zero Actions secrets (OI-105).
- **Reduced-severity residue from the 2026-08-16 Hermes pass (L24-F1…F5)**: input A's parser still misses `cron.schedule_in_database` (the only form that can set `active=false`), the `cron.unschedule(bigint)` overload, the 2-arg `cron.schedule` form, `$$`-quoting, `EXECUTE '...'`, and direct `INSERT INTO cron.job`. **These are no longer the headline** — input B now covers what input A misses, which is why the architectural fix Hermes asked for was the right call and was made. They matter only in combination with the staleness above.
- **Blast radius**: `scripts/**` is individually pinned `platform`; a new gate needs its own test plus a `mutation_proven:` ledger entry per rule 24.
- **Class**: `feedback_green_check_input_set_width` — a second input was added precisely because the first had the wrong corpus; the second now has a freshness problem the first did not.

## OI-180 — `check_sot_registry_parity` silently skips every single-number `line_range:`, so 30 citations are validated by nothing (P2)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-09-10 — `scripts/check_sot_registry_parity.dart:141` matches `line_range:\s*(\d+)-(\d+)` only. Counted in `docs/sot_registry.yaml`: **30** entries use the single-number form and **640** use the dash form. The 30 get no file-exists check, no range check, and no method-appears check — they are not validated at all.
- **Identified**: 2026-09-10 · B-pass finding 3 on `4f6eb6532418` (the realtime PRO-gate rebase).
- **How it surfaced, which is the useful part**: the `sync_realtime_subscription` concept cited `sync_service.dart:808 method: checkAndSync`. That was correct when authored and pointed at a bare `}` 167 lines from the real call site after the rebase. **The gate never noticed, because 808 is single-number.** Converting that one citation to the dash form during the fix made the gate check it — and it immediately FAILED, because the range named a call site rather than the declaration. The same gate went from silent to blocking on the same citation purely because of its punctuation.
- ⚠ **A second, different false negative sits next to it**: the dash-form check asks only whether the method NAME appears anywhere inside the range. `_onUserChanged` cited `158-195`, and line 158 is `SingletonLifecycleRegistry.register('SyncService', _onUserChanged);` — a *reference*, not the definition (which is at 166). The gate was satisfied by the mention. So even the checked form can be green while pointing at the wrong place.
- **Proposed repair**: validate the single-number form too (at minimum file-exists plus method-appears-near-N), and for the dash form prefer matching a DECLARATION (`method_name(` preceded by a type or `Future<`) over a bare substring. Both are offline checks needing no credentials.
- **Blast radius**: `scripts/**` is individually pinned `platform`; needs its own gate test + `mutation_proven:` ledger entry per rule 24.
- **Class**: `feedback_green_check_input_set_width` — the gate's input set silently excluded 4.5% of the citations it exists to police. Also `feedback_bad_news_vs_no_news`: an unchecked citation and a valid one both report nothing.

**UPDATE 2026-09-26 (backlog triage + `ci-green-batch-a`):** OI-209 closed as a duplicate of this entry. Its census, re-measured 2026-09-26 by simulating the gate regex: **39** bare single-number `line_range` entries (was 30); of the 28 that name a symbol, **21** would go stale if bare-N were parsed (OI-209 said 15); 11 are prose. Related blind spot found the same day — see OI-207's UPDATE: `method: a / b / c` fails `_bareSymbolRe` and is prose-skipped entirely (417 of 663 dash-form entries).
## OI-184 — 4 tables rely on RLS-zero-policy default-deny alone; the raw grants under it were never narrowed (P2, systemic, pre-existing)

- **Status**: OPEN
- **Blocked on**: none — mechanically straightforward (a `REVOKE` batch), but
  sized as its own reviewed unit (4 live tables, needs the same live
  before/after ACL diff discipline this batch used for migration 130), not a
  drive-by edit inside slice 4.
- **Verified**: 2026-09-11 — LIVE, via the Management API (read-only queries,
  no DDL): for all 4 tables, `pg_class.relrowsecurity = true`,
  `count(*) from pg_policies = 0`, and `has_table_privilege('anon'|
  'authenticated', <table>, 'SELECT'|'INSERT'|'UPDATE'|'DELETE'|'TRUNCATE')`
  all return `true`. Re-derive with the query in "Proposed repair" below
  rather than trusting this snapshot.
- **What**: `usage_counters`, `account_deletion_log`, `admin_metrics_daily`,
  and `cron_call_log` each have RLS ENABLED with ZERO policies — Postgres's
  implicit default-deny is CURRENTLY the only thing stopping `anon`/
  `authenticated` from reading/writing them, because all 4 ALSO hold full
  raw table-level grants (SELECT/INSERT/UPDATE/DELETE/TRUNCATE) for both
  roles. Two of the four are more precisely wrong than "pre-existing since
  128": `admin_metrics_daily`'s OWN creating migration
  (`102_admin_metrics_daily_snapshot.sql:54-55`) explicitly ran
  `revoke all on public.admin_metrics_daily from public; grant select,
  insert, update on public.admin_metrics_daily to service_role;` — but live
  state shows the narrowing did not take: `anon`/`authenticated` hold full
  CRUD anyway. This is the exact class `feedback_revoke_from_public_not_role.md`
  names: revoking from the PUBLIC pseudo-role does not touch a privilege a
  named role (`anon`/`authenticated`) holds directly (Supabase's platform
  provisioning grants broadly to those roles at schema level, not through
  PUBLIC) — the same trap diagnose a9d3f1 documents for function EXECUTE,
  here on tables. That same migration's comment (`102:45-48`) also called
  `account_deletion_log` "the documented exception" with RLS NOT enabled —
  but live state shows RLS IS enabled on it. No migration file anywhere runs
  `ENABLE ROW LEVEL SECURITY` on either `account_deletion_log` or
  `cron_call_log` (checked: `grep -rin "row level security"
  supabase/migrations/*.sql` returns zero hits naming either) — RLS on both
  was turned on by an action this repo's migration history does not trace,
  which is itself worth noting independent of the grants question.
- **Consequence**: SAFE TODAY (RLS's default-deny blocks SELECT/INSERT/
  UPDATE/DELETE for any non-`rolbypassrls` role) but fragile on two axes:
  (1) it would weaken the instant any future policy is added to any of
  these 4 tables for an unrelated reason — a narrow, well-intentioned
  own-row policy for one command opens exactly that command up to the FULL
  breadth the un-narrowed grant allows, with no narrower backstop behind it,
  because the raw grant was never reduced to match the intended access
  pattern; (2) RLS does not cover `TRUNCATE` at all in Postgres, and all 4
  tables grant it to `anon`/`authenticated` directly. (2) is NOT reachable
  through the app's actual client surface today — PostgREST's REST API
  exposes only SELECT/INSERT/UPDATE/DELETE verbs, never TRUNCATE — so this
  requires a direct Postgres wire-protocol connection under one of these
  roles, which the app's clients do not have; noted as excess privilege
  worth closing, not as a live exploit path.
- **Surfaced by**: Hermes L2 (findings 2 + 6), OI-162 slice 4 hermes-pass,
  2026-09-11 — while investigating `usage_counters`' own RLS-zero-policy
  posture for migration 130's B-pass. The compacted summary this session
  inherited named these same 4 tables and this same shape from EARLIER
  session work; re-verified live rather than trusted, because the earlier
  claim turned out to need correction on exactly the two points above
  (migration 102's own narrowing attempt, and account_deletion_log's RLS
  provenance) that a memory-only citation would have missed.
- **Proposed repair**: mirror migration 130's own pattern — for each table,
  `REVOKE ALL ON <table> FROM anon, authenticated;` (naming the ROLES
  directly, not `PUBLIC` — the exact fix `feedback_revoke_from_public_not_role.md`
  prescribes), keeping `service_role`'s grant. Re-verify live before/after
  via the query in "Verified" above (same discipline as this batch's
  `test/sql/oi162_slice4_quota_boundary_and_acl_live_verify.sql` Part B).
  Not done here: 4 tables × before/after ACL diff × its own B-pass is a
  properly separable unit, not a drive-by inside slice 4's delete-account/
  verify-payment scope.
- **Blast radius**: `supabase/migrations/**` — platform tier (live grants on
  4 tables, one of them, `usage_counters`, load-bearing for two rate limits
  this batch just shipped).
- **Related**: OI-162 (parent), diagnose a9d3f1 (the function-EXECUTE
  sibling of this same class), `feedback_revoke_from_public_not_role.md`.


**Note 2026-10-25 (payment-hardening hermes pass, seat C, L2).** Also measure `promo_code_uses` and `subscriptions`: no migration revokes their table privileges, so the platform default (all eight privileges, TRUNCATE included, for `anon` and `authenticated`, as migration 163 measured on `promo_codes`) is inferred, not measured. RLS blocks row access on both; TRUNCATE ignores RLS but PostgREST does not expose it.
**Note 2026-11-06 (migration 172 Hermes pass, seat C, L2).** `cron_call_log` is one of the four tables above, and from migration 172 the bound "at most two rows per `function_name` past 10 days" rests on this default-deny alone: where RLS is off (migration 068 says it stays disabled, so any fresh replay of the migrations) or a policy appears, a client with the anon key could insert arbitrary names and each would now be kept for good. The 172 apply therefore reads `relrowsecurity` and the policy count before and after (the plan's Live apply section). Revoking `anon` and `authenticated` on this table is still this OI's job, not 172's.

## OI-185 — `check_schema_column_refs.dart` validates only the FIRST line of a multi-line insert/update map (P2, gate gap, pre-existing)

- **Status**: OPEN
- **Blocked on**: none — carried out of OI-162 (closed 2026-09-12), where it rode as the
  "paired gate finding INFRA-14" of the 2026-09-02 tech-debt audit and was never in any slice's scope.
- **Verified**: 2026-09-03 — by the audit (a prototype run) and by the gate's own header; NOT re-run
  since. Re-measure before designing.
- **What**: the gate's SCOPE/LIMITS header says it validates insert()/update()/upsert() map-literal keys
  for "single-line + first line of multi-line maps". `.insert({` puts every key from line 2 onward, so
  most of every multi-line insert map is unchecked. It ran clean (`840 references validated; 0 drift`)
  while `delete-account` inserted two columns that do not exist (`prompt_snippet`, `response_snippet`,
  OI-162) — the gate's own header calls this class "invisible BY CONSTRUCTION" and it closed only the
  single-line half.
- **Why not a one-liner**: a naive balanced-brace extension measured **12** violations of which **10**
  were keys of nested JSONB value objects (`ai-proxy` `metadata: { date, channel, model, is_pro }`,
  `rolling-context`, `daily-snapshot`, `proactive-coach-promotion`). The fix needs brace-depth-1-only key
  validation, plus ES6 **shorthand** keys (`.insert({ user_id, embedding, content })` currently
  contributes zero checked refs). It can never see the NOT NULL half (the snapshot stores column
  names only) — a Deno test asserting `error === null` is the acceptance evidence for that half.
- **Proposed repair**: extend `scripts/check_schema_column_refs.dart` key extraction to depth-1 keys of
  multi-line maps + shorthand keys; ship `--warn-only` first per §4.11, baseline, then hard-fail;
  mutation-proven per rule 24 (a planted phantom key on line 3 of a multi-line insert must redden).
- **Blast radius**: `scripts/check_*.dart` — platform tier (an enforcement script); no runtime code.
- **Related**: OI-162 (parent, closed), audit `docs/audit/2026-09-02/slice-a-plan.md` §0,
  `backups/live_schema_columns.json` (the snapshot), diagnose `f2c8d5`.

## OI-186 — the AI coach cannot replace ONE day with a different workout: the only route is a 2-step template chain that pollutes the saved-templates library, and it cannot name an exercise outside today's snapshot (P2)

- **Status**: OPEN
- ⚠ **Provenance — renumbered TWICE.** Minted as OI-177 in this branch's working tree (2026-09-10) while `origin/main` independently minted OI-177 for the live-cron/Gate-31 snapshot trigger → renumbered to OI-182; then, before this branch merged, `origin/main` independently minted OI-182 again ("the payment grace window closes before the last verify-payment retry fires", OI-162 slice 4, `0c13a144` in merge `f95cae45`) → renumbered to **OI-186** (2026-09-12). Renumbered per `check_oi_numbering_unique.dart` (gate precedent `0cb4120a`). Mapping: 177→182→186, 178→183→187, 179→184→188 — **OI-185 deliberately skipped**: the unmerged branch `oi162-close` (`3267b992`, checked out in another worktree) had already minted OI-185 for a different issue (`check_schema_column_refs.dart` multi-line map gap), so taking 185 here would have forced a third collision at THAT branch's merge; the board already tolerates gaps (OI-19/20/22). Neither renumber rewrites a pushed commit message: `20302f30` (pushed 2026-09-10, on `origin/regen-wave-unit2`) files this entry as **OI-177** — an earlier version of this bullet claimed "no pushed commit cites the old number", which was wrong for 177 and 178 (`git ls-remote --heads origin regen-wave-unit2` = `8e343151`; verified 2026-09-12) and is corrected here rather than deleted.
- **Blocked on**: founder product decision on tier (see the FREE-tier note below) — the engineering is unblocked
- **Verified**: 2026-09-10 — full census of `supabase/functions/_shared/tools/registry.ts:32-65`, **20 registered tools**, read individually. No tool takes "a date + a desired focus" and rewrites that one day. Denominator stated deliberately: an earlier pass in the same session claimed the only route was `regeneratePlanBlock(weeks:1)` and that was WRONG — it had read two of the five tool directories
- **Identified**: 2026-09-10 · founder scenario: *"today, when he woke up, he asks the coach — I'm not in the mood, so let's do a rest workout today"*, one day only, without touching a completed workout

### What DOES exist for a single day (all verified against the tool files)

| User intent | Tool | Tier | Confirmation |
|---|---|---|---|
| rest / skip today | `pausePlan(startDate, days:1)` → `status='paused'`, row preserved | **PRO** | destructive |
| shorten today | `shortenWorkout(minutes)` — keeps compounds, drops accessories | **FREE** | trivial |
| move today elsewhere | `rescheduleWeek(daysAvailable)` — non-fitting workouts DROPPED | PRO | destructive |
| bodyweight/no-gym today | `generateHotelWorkout(days:1)` | PRO | destructive |
| put a SAVED template on today | `scheduleTemplate(templateId, dates:[today])` | PRO | destructive |

All honour the completed guard already — `pausePlan` *"Already-completed workouts are NOT paused (skipped silently)"*; `scheduleTemplate` *"Already-completed dates are silently skipped — history is never overwritten"*; `generateHotelWorkout` *"completed workouts are preserved"*.

### The actual gap, precisely

"Do legs instead of push today" has exactly one route: `createCustomTemplate` → `scheduleTemplate(dates:[today])`. Three problems with it, none cosmetic:

1. **It permanently pollutes the user's library.** `createCustomTemplate` saves to `snapshot.saved_templates[]` with no ephemeral mode — a one-off mood change leaves "Legs Day" in their saved templates forever.
2. **Two `destructive` confirmation cards** for a one-day change, versus `shortenWorkout`'s single `trivial` one.
3. ⚠ **The coach cannot name an exercise it cannot already see.** `createCustomTemplate`'s `exerciseId` says *"Use the exact `exercise_id` from `snapshot.today_workout.exercises[]` OR `snapshot.custom_exercises[]`. Never invent IDs."* — and `swapExercise.ts:8-10` carries the identical constraint for `newExerciseId`. **There is no tool that searches the exercise library.** So when today is a push day, the coach structurally cannot compose a leg session: the leg exercise IDs are not in its context.

Point 3 is the load-bearing one — it means this is not merely an ergonomics gap that a new tool closes on its own. Any `replaceWorkoutDay` tool needs an ID source, so either a `searchExercises` read tool ships with it, or the replacement is generated app-side by `PlanGenerator` from a focus string (`'legs'`) rather than composed by the model. **That half is now tracked as OI-187** (which also found the write path already accepts any library ID — this is a missing READ tool, not a missing capability). **OI-186 cannot be closed without OI-187 or its option 3.**

### Tier question for the founder

`pausePlan` is **PRO**. So a FREE user saying *"I'm not in the mood, rest today"* is refused by the tier gate, while *"I only have 20 minutes"* (`shortenWorkout`, FREE) is honoured. Rule 6 says Phase 1 is always free; whether a free user may take a rest day through the coach is a product call, not a bug. Surfaced, not decided.

### Sequencing note

This gets MORE visible once OI-166 Unit 2 caps `regeneratePlanBlock` at the 4-week phase block (founder locked 2026-09-10). Today a user can abuse `regeneratePlanBlock(weeks:1)` — 7 days from today — as a blunt substitute. After the cap it is still 7 days and still wrong, so the workaround does not improve; it just stops being reachable for longer horizons.

- **Blast radius**: `supabase/functions/**` is `account`; a new tool also touches `registry.ts`, the coach prompt, and `tool_dispatcher.dart`. Needs its own live-deploy authorization per §4.3
- **Class**: not a writer/reader drift — a genuine capability gap. Related: OI-166 (regen scope), OI-175 (`rawWeek > 4` semantics)

## OI-187 — the AI coach has no read path to the 292-exercise library: the WRITE path already accepts any library ID, the model can never learn one (P2)

- **Status**: OPEN
- ⚠ **Provenance — renumbered TWICE.** Minted as OI-178 in this branch's working tree (2026-09-10) while `origin/main` independently minted OI-178 for pg_cron/alerting visibility → renumbered to OI-183; then, before this branch merged, `origin/main` independently minted OI-183 again ("`enforce_vision_analysis_daily_limit`'s channel guard is NULL-unsafe", OI-162 slice 4, `0c13a144` in merge `f95cae45`) → renumbered to **OI-187** (2026-09-12). Renumbered per `check_oi_numbering_unique.dart` (gate precedent `0cb4120a`). Mapping: 177→182→186, 178→183→187, 179→184→188 — **OI-185 deliberately skipped**: the unmerged branch `oi162-close` (`3267b992`, checked out in another worktree) had already minted OI-185 for a different issue (`check_schema_column_refs.dart` multi-line map gap), so taking 185 here would have forced a third collision at THAT branch's merge; the board already tolerates gaps (OI-19/20/22). Neither renumber rewrites a pushed commit message: `20302f30` (pushed 2026-09-10, on `origin/regen-wave-unit2`) files this entry as **OI-178**, and `5f8d6930` / `8e343151` correct it under that number — an earlier version of this bullet claimed "no pushed commit cites the old number", which was wrong for 177 and 178 (`git ls-remote --heads origin regen-wave-unit2` = `8e343151`; verified 2026-09-12) and is corrected here rather than deleted.
- **Blocked on**: nothing technical — needs a design choice between a `searchExercises` read tool and a snapshot digest (options below). Founder directed 2026-09-10: *"ai coach should have the tools whatever necessary"*
- **Verified**: 2026-09-10 — every claim below re-read against source in-session
- **Identified**: 2026-09-10 · surfaced while filing OI-186; it is the reason OI-186 cannot be closed by a `replaceWorkoutDay` tool alone

### The asymmetry, which is the whole issue

**The write path is ALREADY fully capable.** `swap_service.dart:221` — `_hive.exerciseBox.get(toExerciseId)` is a direct key lookup into the **complete** library; any of the 292 exercises resolves. (`:225-236` then falls back to `customBox`, matching on id **or name**.)

**The model can never produce a valid ID.** Verified chain:
- `assets/data/exercise_library.json` holds **292** exercises, keyed by opaque IDs — `E001` = "Barbell Bench Press"
- `seed_service.dart:185-192` — *"writes every exercise into exerciseBox keyed by its `id`"*. So the Hive key IS `E001`; a NAME does not resolve on the library branch (only on the custom branch)
- `ai_snapshot_builder.dart` — `grep -c "exercise_library"` → **0**. No library key in the snapshot at all
- its `custom_exercises` key reads `_hive.customBox` (`_readCustomExercises`) — **user-created only**, not the built-in 292
- `getFormCues` (the only library-touching read tool) resolves a NAME → cues/mistakes/muscles/difficulty/logging_type and **returns no `id`** (the exact and the partial return blocks of `getFormCues.ts`). So there is no name→id recovery hop either

⇒ The tool descriptions are honest about the cage: `createCustomTemplate.ts:5-6` *"Use the exact `exercise_id` from `snapshot.today_workout.exercises[]` OR `snapshot.custom_exercises[]`. **Never invent IDs.**"*; `swapExercise.ts:8-10` identical for `newExerciseId`.

**This is a missing READ tool, not a missing capability.** Nothing in the write path needs to change.

### What it silently costs today, in production

- **`swapExercise` (live, PRO)** — its entire purpose is "swap X for something else", yet the model's only legal `newExerciseId` values are exercises **already in today's workout** (a no-op or a duplicate) or the user's own customs. For a user with no custom exercises the tool cannot make a single meaningful swap the model chose. Its `reason` field advertises *"Equipment substitute for home"*, *"Easier on the shoulder"* — neither is reachable
- **`createCustomTemplate` (live, PRO)** — can only compose from exercises visible in today's snapshot, so "build me a leg day" on a push day is structurally impossible
- **OI-186's `replaceWorkoutDay`** — blocked on this for the same reason

⚠ **UNMEASURABLE TODAY — corrected 2026-09-10, same day this entry was filed.** This row first said *"check `ai_coach_interactions` for `exercise_not_found` before designing the fix"*. **That query returns zero for a reason that has nothing to do with how often it happens**, so acting on it would have been the `bad_news_vs_no_news` collapse:
  - `tool_dispatcher.dart:281-282` catches `SwapExerciseException` and returns `ToolExecutionResult.failure(_swapExerciseErrorMessage(e))` — **no `logEvent`, no `recordNonFatal`**. The multi-swap site `:598-599` likewise only appends to a local `errors` list.
  - The generic `logEvent('tool_dispatch_..._unexpected_failure')` at `:227-235` lives in `dispatch()`'s defensive catch and fires ONLY for errors no handler caught — a HANDLED `SwapExerciseException` never reaches it.
  - `ai_coach_interactions` is chat history + `channel='app_event'` rows (`app_events_service.dart:60`), not tool outcomes.
  ⇒ `exercise_not_found` reaches **no telemetry sink at all**. Its frequency is currently unknowable, and **"no reports" must not be read as "not happening"**. Any fix for this OI should add telemetry to the swap failure path in the same commit, or the prevalence question stays permanently unanswerable. Related class: `feedback_observability_silent_drop`.

### Options

1. **`searchExercises` read tool** — `(query|muscle_group|equipment) → [{id, name, equipment, muscles}]`, capped ~20 rows. Mirrors `getFormCues`'s existing `exercise_library` Postgres query, so the seam is proven. FREE tier (a read). Composes with every write tool above, including OI-186's.
2. **Library digest in the snapshot** — all 292 as `id|name|equipment` costs real tokens on EVERY message, for a need that arises rarely. Rejected on cost unless filtered by the user's equipment.
3. **App-side generation from a focus string** — `replaceWorkoutDay(date, focus:'legs')` hands off to `PlanGenerator`, which already queries the library (rule 8). Solves OI-186 without giving the model IDs, but does NOT fix `swapExercise` or `createCustomTemplate`.

**Recommendation: option 1**, because it is the only one that fixes all three call sites. Option 3 remains worth doing for OI-186's generate-a-day case — they are complementary, not alternatives.

- **Blast radius**: `supabase/functions/**` = `account`. New tool = `registry.ts` + the tool file + coach prompt + `zodToGemini` shape; a read tool needs no `tool_dispatcher.dart` write branch. Live deploy needs its own authorization per §4.3
- **Class**: capability gap + **`feedback_bad_news_vs_no_news`** — a tool that cannot express the request and one that expresses it badly are indistinguishable from the transcript, which is why this survived 20 shipped tools unnoticed
- **Related**: OI-186 (blocked on this), OI-166 (regen scope)

## OI-188 — no re-entry path for a returning user: the free path hands them a DELOAD at their full pre-absence load, and the PRO ramp-back is an order of magnitude too slow (P1)

- **Status**: OPEN
- ⚠ **Provenance — renumbered TWICE.** Minted as OI-179 in this branch's working tree (2026-09-10) while `origin/main` independently minted OI-179 for the `alert_cron_function_dead` coverage gap → renumbered to OI-184; then, before this branch merged, `origin/main` independently minted OI-184 again ("4 tables rely on RLS-zero-policy default-deny alone", OI-162 slice 4, `0c13a144` in merge `f95cae45`) → renumbered to **OI-188** (2026-09-12). Renumbered per `check_oi_numbering_unique.dart` (gate precedent `0cb4120a`). Mapping: 177→182→186, 178→183→187, 179→184→188 — **OI-185 deliberately skipped**: the unmerged branch `oi162-close` (`3267b992`, checked out in another worktree) had already minted OI-185 for a different issue (`check_schema_column_refs.dart` multi-line map gap), so taking 185 here would have forced a third collision at THAT branch's merge; the board already tolerates gaps (OI-19/20/22). Unlike its two siblings, no commit message on this branch ever cited OI-179 — it was filed in the working tree only (`git log main..HEAD` grep, verified 2026-09-12).
- **Blocked on**: founder product decision on the absence-length branch table (§ "Recommended shape" in the research doc). The engineering is unblocked once that is picked
- **Verified**: 2026-09-10 — app behaviour read from source by the main thread; external research graded and recorded at `docs/research/returning-user-reentry.md`. ⚠️ Defects 2, 3 and 4 were **corrected the same day** by plan-review round 3 (F4): defect 3 cited default-OFF code and pointed the wrong way, and the decay turns out to be unreachable for free users. Read the per-defect correction notes, not the original wording
- **Identified**: 2026-09-10 · founder brainstorm: *"a pro user completes phase one, then he's missing for six weeks, then he comes back"*

### Why this is P1 and not a nice-to-have

The evidence-backed risk on return is **injury, not lost gains** — CSCCa/NSCA cite NCCSIR data that *"almost 60% of non-contact injuries occur during these periods in which the athlete is transitioning back into training following a period of inactivity."* We currently have no re-entry concept at all.

**And the market is empty.** Of 21 apps checked, exactly ONE (StrongLifts) has a documented automatic return-after-absence adjustment; two ask the user; the rest do nothing. This is an open goal, not catch-up.

### Four defects in what ships today (all main-thread verified)

1. ⚠️ **The LIVE free-user return path prescribes a DELOAD — but the fix is already WRITTEN and sitting behind a flag.** *(Corrected 2026-09-10 after founder caught the original wording: "we were repeating week 3 and not week 4, check". They were right.)*
   - **LIVE:** `holdWeeksEnabled` defaults **false** (`plan_engine_flags.dart:63-69`), so a returning free user gets **`redoWeek4`**, which sources `week4Start = planEnd - 6d` (`workout_schedule_write_service.dart:183`) — the TRAILING week of the window, i.e. the deload week on a clean 28-day phase. Coleman et al. 2024: an *unnecessary* deload in trained lifters *"appears to negatively influence measures of lower body muscle strength."* They have already had a forced deload; we give them another.
   - **ALREADY BUILT, ship-dark:** `holdWeek` (`:266-270`) sources `planStart + 14..20` = **week 3 (PEAK)**, dropping to `+21..27` (deload) only on **every 4th hold** — so a long-term holder keeps the wave rhythm peak/peak/peak/deload instead of deloading forever. Its own comment names the live behaviour as the defect: *"NEVER plan_end-derived (redoWeek4's bug was copying the trailing deload week every time)"*.
   - ⇒ **This defect's remedy is OI-60's flag flip, NOT new engineering.** Scope this OI to the three defects below, and treat item 1 as one more argument for OI-60. Anyone planning work here should read `holdWeek` before designing anything — the smarter rule already exists.
   - ✅ **DEFECT 1 FIXED 2026-11-16 by generator step 3D (OI-175, founder d57; Unit 3D-b, PR #290):** `enable_hold_weeks` and `redoWeek4` are deleted, so a returning free user's "Keep training Phase 1" is always `holdWeek` (Peak, Peak, Peak, Deload). This entry stays OPEN for defects 2-4.
2. **The decay cuts the quality they RETAINED — and for a FREE user it never fires at all.** `lib/core/utils/detraining.dart` scales **weight** (≤7d 1.0 · 8-21d 0.925 · 22-35d 0.825 · >35d **0.50**). But Bosquet 2013 (103 studies) puts work capacity worst (SMD −0.62) and peak power best-retained (−0.20); Bjørnsen 2019 finds ~60% of strength gain retained at 20 weeks. **What they lost is volume tolerance, not load.** Points at cutting sets/frequency rather than weight.
   - ⚠️ **Scope, corrected 2026-09-10 (round 3):** `detrainingDecayEnabled` is default ON, but **both** call sites are closed to a free user. ⑦(a) lives inside `ProgressionResolver.resolve()`, which returns `{}` for `phase <= 1` (`progression_resolver.dart:55`); ⑦(b) (`train_provider.dart:1312`) is behind `sessionDetrainingCutEnabled`, default OFF. A free user is on phase 1 by definition (rule 6 / rule 19 gate `phases_2_to_12`).
   - ⇒ **The returning FREE user is prescribed their exact pre-absence load, undecayed** — on top of the deload-week copy `redoWeek4` hands them (defect 1). Two independently wrong things in the one path most returning users are on. The decay debate above is a **PRO-only** question until ⑦(b) flips.
3. ⚠️ **The ramp-back is far too SLOW, and the plan-suggested weight is constant within a phase.** *(Corrected 2026-09-10 by plan-review round 3 finding F4. The original entry claimed the ramp was performance-gated and returned users to full load in 3-4 weeks, citing `progression_resolver.dart:307`/`:318`. **Both citations are inside `_gradedSuggestion`, called only under `gradedProgressionEnabled` (`:61`, `:189`), which is default FALSE** — so "beginners are on the unconditional ramp" was false in production, and the arithmetic assumed a per-session ramp that does not exist. The hazard is the opposite of the one filed.)*
   - **What ships** is the fixed rule at `progression_resolver.dart:203-215`: reps ≥10 → `base + 5.0` (lower) / `+2.5` (upper); ≥5 → hold; <5 → back off.
   - **It runs once per PHASE, not per session.** `resolve()` has exactly one caller (`plan_generator.dart:235`) and returns `{}` for `phase <= 1`. Its output becomes `suggestedWeight`, applied **identically to every week** of the phase (`periodization_engine.dart:112-115`); the wave varies sets and reps, never weight (`_waveReps`, `:262`).
   - ⇒ From a −50% cut, the plan's suggested weight recovers at **+2.5–5 kg per 4-week phase** — roughly **10 phases** to undo a 100 kg → 50 kg cut. A returning user is left with a suggestion far below what they can lift, for months, so they override it manually and the prescription becomes noise.
   - The time-gating argument still holds on the evidence (Kubo 2012: tendon stiffness ~3 months to build, **1 month to lose**, so a strong first session is not readiness — ⚠️ n=9, one tendon, isometric, the only direct human time-course data found). But it argues for a **deliberate, bounded re-entry ramp**, not for slowing down a ramp that is already an order of magnitude too slow.
4. **Half the feature is switched off, so for a PRO user the two halves disagree in production.** `sessionDetrainingCutEnabled` defaults **false** (`plan_engine_flags.dart:110-120`). On phase ≥2 generation prescribes −50%; the active-workout screen then prefills the **old undecayed** last-logged weight, with no welcome-back banner and no explanation. The user sees two different numbers and no reason for either. ⚠️ Per defect 2's scope correction this disagreement is **PRO-only** — on phase 1 neither half decays, so they agree, wrongly.

⚠️ **CORRECTED 2026-09-16 (OI-53 batch 2) — the premises of defects 2, 3 and 4 above all changed under this OI**, discovered while flipping four unrelated flags and re-grepping every live reference to their old key names before landing. `sessionDetrainingCutEnabled` and `gradedProgressionEnabled` both flipped from default-OFF to default-ON (kill-switches `disable_session_detraining_cut` / `disable_graded_progression`). Read each correction below against the CURRENT code, not the defect text above it, which now describes the PRE-flip state:
- **Defect 2's "for a FREE user it never fires at all" is now FALSE.** `ActiveWorkoutNotifier.startWorkout` (`train_provider.dart:1320-1334`) applies ⑦(b) unconditionally on the flag — there is no phase or tier check anywhere near it — so a free (phase-1) user now gets the session-prefill cut too. This does not touch ⑦(a) (`ProgressionResolver.resolve()` still returns `{}` for `phase<=1`), so it does not "fix" the free-user decay gap this defect was filed against; it changes WHICH half a free user gets.
- **Defect 3's "beginners are on the unconditional ramp is false … `gradedProgressionEnabled` … is default FALSE" is now FALSE.** The flag is default TRUE, so the ORIGINAL claim round 3 was correcting — "beginners are on the unconditional ramp" — is TRUE again in production (`ProgressionResolver`'s beginner auto-linear window, `training-age < 120d`, always progresses regardless of rep-range). **This needs its own re-verification, not an inference from this note** — round 3's correction may have found other reasons the original hazard was overstated beyond the flag's default; nobody has re-checked those since. Flagged here so the next reader does not carry forward a "corrected" verdict whose load-bearing premise no longer holds.
- **Defect 4's "the two halves disagree… PRO-only… on phase 1 neither half decays, so they agree, wrongly" is now FALSE in the OPPOSITE direction.** For phase ≥2 the two halves now AGREE (both decay) — the defect as originally filed is resolved there. But phase 1 flips from "neither decays" to "⑦(b) decays, ⑦(a) doesn't" (⑦(a) is phase-gated at `phase<=1`; ⑦(b) is not) — a NEW disagreement, inverted, and still live. Nothing in OI-53 batch 2 touched ⑦(a)'s phase gate; this is a byproduct of ⑦(b) alone moving.
This is reported as-is, not resolved — the underlying re-entry/detraining PRODUCT design is explicitly `Blocked on: founder product decision` above, and a 4-flag ship-dark batch is not the place to redesign it.

### The unsettled part, stated so nobody re-litigates it

**Do NOT pick a load-reduction percentage.** Published guidance spans **10% to 60%** for overlapping scenarios with no experiment adjudicating — the single most confident "not settled" finding in the research. The recommendation is to **re-baseline from what the user actually logs** in the first sessions back. Our flat −50% sits at the aggressive end of a range nobody has validated.

### Constraints to honour

- **Never gate the re-entry ramp behind PRO.** It is a safety feature; no app was found paywalling one. Gate depth (AI re-planning, analytics), never the lighter first week.
- **Forgive, don't reset, and say so BEFORE they lapse.** Silverman & Barasch 2023 (*JCR* 49(6), seven studies): a broken streak's demotivating effect is **amplified when users blame themselves** and **attenuated when the streak can be repaired**.
- **Calibrate the ceremony down.** ~5% of lapsed users resurrect after 30+ days and retain ~20% worse than new users (Duolingo, published). A warm card and a good first session beats an elaborate re-onboarding flow.
- **Copy should name work capacity, not strength** — it is what they will actually feel, and it pre-empts the "I lost everything" misread that causes the second quit.
- **Never diagnose without prescribing** (Garmin's anti-pattern: labels *"your fitness level is decreasing"*, offers no action).
- ⚠️ **Do not cite the "88% of lapsed users feel shame — UCL 2025" statistic.** The press release was read directly; **the figure is not in the study**.

### Relationship to OI-166 Unit 2

Unit 2's blocked question — what a regeneration does when the plan window is EXTENDED (`redoWeek4`/hold) or EXPIRED — is really this issue wearing a different hat. Unit 2 now bounds its writes at `plan_start + 27d` and **leaves out-of-phase state on its current behaviour**, so it introduces no regression and this OI owns the improvement. Neither blocks the other.

- **Blast radius**: `lib/shared/repositories/plan_engine/**` is `platform` (`docs/blast_radius.yaml:67`); touching `progression_resolver.dart` or the decay bands lands there ⇒ `feature_flag` + `bpass: accepted`
- **Full research record**: `docs/research/returning-user-reentry.md` — 21-app table with per-row evidence grading, detraining timelines, UX patterns with verbatim copy, and an explicit list of what the evidence does NOT settle
- **Related**: OI-166 (regen scope), OI-60 (hold-weeks flip — hold weeks are the *other* answer to the same moment; closed 2026-11-16, holds always on), OI-53 (ship-dark flag flips, incl. `sessionDetrainingCutEnabled`; closed 2026-11-16, all 13 flipped)
## OI-190 — Unit 1's §4.11 gate `check_single_schedule_row_builder.dart` is WARN-only past its window because the shared builder it guards was never built: the 2026-09-07 "one implementation" decision has no owner (P2, process/gate)

- **Status**: OPEN
- **Blocked on**: none — needs a plan. Input is already written: `docs/audit/oi166-regen-implementation-inventory.md` (the B-vs-C divergence table, with a 2026-09-11 note that its B citations shifted +42..+49 after Unit 2 — re-grep symbols, do not cite its numbers).
- **Verified**: 2026-09-12 — `dart run scripts/check_single_schedule_row_builder.dart` on `main` @ `de52f1e8` prints `PASS: 479 lib/ file(s) scanned … (2 pending OI-166 Unit 2 migration)`; `_hardFail = false` at `:39`; `lib/core/services/schedule_row_builder.dart` (allowlisted as "created by OI-166 Unit 2") does not exist; the two `pendingUnit2` exemptions are `workout_schedule_read_service.dart` (A+B) and `regenerate_plan_planner.dart` (C).
- **Identified**: 2026-09-12 · post-ship audit of Unit 2, by the founder's question *"did we face any discipline gaps?"*
- **What happened**: Unit 1 (`4282a4e8`, 2026-09-08) shipped this gate per §4.11 ("gate lives BEFORE the first refactor commit; WARN-only to baseline; then flips to hard-fail"), with its header asserting *"OI-166 Unit 2's final commit flips it to `true`, at which point every `pendingUnit2` allowlist entry must already be gone."* Unit 2's round-1 review then found the shared builder as specified could not express what caller C already does; the re-plan (v4→v10) fixed B and C **in place, deliberately unconverged** — and nobody carried the consequence back to the gate or to the board. The 24-hour baseline window §4.11 names has been open since 2026-09-08. The de-duplication survived only as a prose banner in the inventory doc: *"still owed"*. Prose is where owed work goes to decay (§4.13 point 6: *"everything with a gate holds, everything on intention decays"*).
- **What the gate is doing today**: it still guards against a THIRD implementation of a schedule-row constructor appearing in `lib/` (its allowlist is pinned by `schedule_row_builder_gate_lib_test.dart`), which is real value — but in WARN mode inside `pre-commit.sh` (every gate runs `>/dev/null 2>&1`) a violation prints nothing locally; only CI would show it. Its header and the allowlist comment describe a Unit 2 that did not happen.
- **Fix, in order**: (1) this batch corrects the gate's header + allowlist comment to say the truth and point here (`docs`-tier edit, no logic change); (2) a planned unit builds `schedule_row_builder.dart` from the inventory, migrates A/B/C onto it, removes both `pendingUnit2` entries, flips `_hardFail = true` in the SAME commit (the gate's own header describes this sequence), and decides OI-189's horizon once for both writers; (3) that unit's ×2 review must re-read THIS entry and OI-189 as inputs — the way Q7 was lost is the way this would be lost.
- **Rule this should leave behind** (proposed for §4.11, not yet written into CLAUDE.md): a WARN-only gate is born with an OI naming its flip condition and owner, so the flip cannot be dropped by a re-plan that changes scope.
- **Blast radius**: the de-dup touches `lib/core/services/**` (account) and `lib/features/ai_coach/**` (account); the gate script is feature-tier by path.
- **Related**: OI-166 (parent), OI-189 (CLOSED 2026-09-13 — the horizon rule is decided: every writer stops at the stored `plan_end` and every regen sweeps past it; the unified builder must carry the same bound AND the same sweep), OI-174, OI-176 (the other OI-166-batch gate with a known blind spot).
- **Input added 2026-09-13 by OI-189's review (round 2 F12 + round 4 F7)** — the coach card's copy for the BOUNDED regen case is authored outside the diff preview and is wrong in two places, to be decided ONCE here: (1) the confirm card's summary line is EF-authored — `supabase/functions/_shared/tools/plan/regeneratePlanBlock.ts:54` `previewSummary` says "Regenerate next N weeks" and `:5-6,42` tells the model "1-12 weeks … start a new phase", both contradicting a block the client bounds at `plan_end` (catastrophic-tier deploy; a client-side substitution would not rebuild when the planner cache fills, because `tool_confirm_card.dart:307` renders before the diff widget's async `plan()`); (2) `tool_confirm_card.dart:409-410` `_executedMessage` says "Plan regenerated" for a sweep-only success (`count: 0, cleared: N`) — it keys on the intent TYPE and never sees `data`; carrying the result to the card needs a `ToolIntent` field.

## OI-192 — the orphan-sync dedupe can never match a photo turn: client writes `[Photo] …`, server writes `[Photo: image] …`, so every media exchange upserts a phantom `in_app_orphan` duplicate (P2)

- **Status**: OPEN
- **Blocked on**: none — pick ONE placeholder shape (or skip `mode == 'media'` rows in the orphan path, which is what `recentHistoryExchanges` already does for replay)
- **Verified**: 2026-09-13 — source only: `lib/features/ai_coach/providers/ai_coach_provider.dart` `sendWithMedia` writes `userMessage: '[Photo] $captionForLog'` (`:625`) with a `coach_<ms>` id (NOT a uuid — `coach_interaction_repository.dart` `saveUserMessagePending`, `'id': id` where `id = mintCoachKey()`); `supabase/functions/ai-media-proxy/index.ts` writes the server row as `` `[Photo: ${media_type ?? "image"}] ${message}` `` (`:598`, `:868`). The live count of `in_app_orphan` rows starting `[Photo` was measured 2026-09-13 (after the 06:54–07:10 IST DB-starvation episode that had timed out the first three attempts): **0** orphan photo rows AND **0** server-authored `[Photo:` rows exist in `ai_coach_interactions` — and 0 rows of ANY `[Photo`-prefixed shape, in a table whose oldest retained row is 2026-05-11 — so the defect is LATENT: no photo turn has left a row in this table's retained history (`rolling-context` prunes it nightly, so absence is not proof none was ever made), and the phantom appears on the first PRO photo turn that survives to a sync. Re-run `select count(*) from ai_coach_interactions where channel = 'in_app_orphan' and user_message like '[Photo%'` before fixing; a non-zero count means the double-count is already in `founder_metrics_engagement()`.
- **Mechanism**: `lib/core/services/sync/sync_coach.dart` `_syncCoachInteractions` skips a row only when its `id` looks like a uuid (the server-authored case) or when a server row with the SAME `user_message` exists within 5 minutes (`.eq('user_message', userMsg)`, the audit-2026-05-16 F6-4 cross-channel dedupe). A media row fails both: its id is `coach_<ms>`, and its `user_message` differs from the server's by the `: image` infix — so the dedupe SELECT returns nothing and the row is upserted under `channel: 'in_app_orphan'` with the analysis as `ai_response`. That is the P2-B "phantom duplicate" class (audit 2026-05-12, 81 phantom rows) re-opened for exactly one message shape. Consequence: interaction analytics (`founder_metrics_engagement()`, migration 120, counts `in_app_orphan` as chat) double-count every photo turn; `recentHistoryExchanges` is NOT affected (it drops `mode == 'media'` rows locally, and the restored orphan carries channel `in_app_orphan`, which is in `_coachChatChannels`, so a RESTORED phantom WOULD be replayed as a prior chat turn — a second-order effect worth checking on a fresh install).
- **Repair options**: (a) make the client write the server's exact shape (`[Photo: image] …`) — one literal, but couples two writers on a format string; (b) skip `mode == 'media'` rows in `_syncCoachInteractions` outright — the server row already exists for every media turn (the media proxy inserts BEFORE Gemini), so the orphan path has nothing to add; **lean (b)**, mirroring the replay filter. Regression test: extend `test/contracts/` sync-coach coverage with a media row fixture asserting no upsert.
- **Blast radius**: `lib/core/services/sync/**` — account (sync); no schema, no EF.
- **Related**: OI-153 (found while tracing every writer of `[Photo`-shaped rows for the PRO cap work), the audit-2026-05-12 P2-B entry (same class).

## OI-193 — Gate 31 treats a COMMENTED `cron.unschedule('X')` as a real unschedule, so nine migrations' rollback blocks silently drop their own job from the registry check (P2, gate gap)

- **Status**: OPEN
- **Blocked on**: none — strip `--` comments before the unschedule scan (the same `stripSqlComments` `test/helpers/migration_cap_reader.dart` already has), then re-baseline
- **Verified**: 2026-09-12 — `scripts/check_cron_registry.dart` `unschedulePattern` (`cron\.unschedule\s*\(\s*['"]([^'"]+)['"]`) runs over the RAW file content with no comment stripping; `grep -ln "^--.*cron\.unschedule('" supabase/migrations/*.sql` → **9** files whose inline-rollback comment names a job (076, 077, 086, 087, 102, 109, 110, 121, 128 — the OI-153 plan's "ten" was a miscount, corrected here by re-running the grep); and the SECOND shape, measured the same way: **16** migrations mention `cron.unschedule('…')` at all, **11** of them UNCOMMENTED (015, 028, 031, 040, 046, 061, 069, 077, 086, 087, 102) — genuine unschedule-then-re-schedule sequences (102's `perform cron.unschedule(...)` DO-block guard before its `cron.schedule` is the clearest). The gate computes `scheduled − unscheduled` as SETS with no ordering, so every job that was ever re-scheduled under its own name (`morning_alert_generate`, `compute_coach_signals`, the alert crons, …) is ALSO absent from input A today. Comment-stripping closes the 9-file shape; "last-wins by POSITION" (a `cron.schedule` after a `cron.unschedule` of the same name, in file order across the numbered sequence, re-activates the job) closes the 11-file shape. Input B is the only thing covering either right now
- **What**: input A of Gate 31 is "scheduled − unscheduled (last-wins)". A migration that schedules `X` and, per the migration-header convention, carries `-- SELECT cron.unschedule('X');` in its commented rollback block therefore contributes `X` to BOTH sets, and `X` drops out of `activeJobs`. The registry row for `X` is then never demanded by input A. Input B (the live-cron snapshot, `backups/live_cron_jobs.json`) still catches it — as long as the snapshot is fresh, which OI-177 says it is not guaranteed to be. So the two inputs currently cover each other's blind spot by accident: A is blind to every job whose migration documents its own rollback, B is blind to everything scheduled since the last regeneration.
- **Why it matters now**: the convention that CAUSES it is the one every migration is told to follow (`supabase/migrations/CLAUDE.md`: inline rollback = commented reverse DDL). Migration 131 (OI-153) deliberately writes its rollback as `cron.unschedule(<the job name scheduled above>)` — an unquoted placeholder — to stay visible to input A, and says so in a comment. That is a workaround, not a fix; the gate should strip comments.
- **Repair**: comment-strip before both patterns (schedule AND unschedule), add a red-path test to the gate's test file (a fixture migration with a commented unschedule must still demand a registry row), ledger entry per rule 24. Then 131's placeholder comment can become a normal quoted rollback line.
- **Blast radius**: `scripts/**` pinned platform (gate script).
- **Related**: OI-177 (input B freshness — the other half of the same coverage story), OI-132 (why input B exists).

## OI-194 — `compute_admin_metrics_daily` (jobid 30) skipped its 2026-09-11 18:15Z tick with no `cron_call_log` row while 27 other cron calls logged that day — a silent-skip class no alert covers (P2, observability)

- **Status**: OPEN
- **Blocked on**: none for the code (repair (d) below is a `_shared/cron_telemetry.ts` unit); the FLEET redeploy that makes it live in every cron function needs the founder's per-deploy go (§4.3)
- **Verified**: 2026-09-12 — `select function_name, started_at from cron_call_log where started_at >= '2026-09-11'` returned 27 rows across the other cron functions and none for `compute-admin-metrics-daily`; `cron.job_run_details` had no retained row for jobid 30 at 18:15Z and `net._http_response` retention was too short to recover the request (measured during the OI-153 plan's ground-truth pass)
- **What**: a cron tick that never reaches the Edge Function leaves no `cron_call_log` row — `logCronStart` runs INSIDE the function. `alert_edge_function_health` and `alert_cron_function_dead` (8-day window) read that table, so a job that fails to dispatch (pg_net failure, gateway timeout before the module boots, a 401 at the gateway) is invisible to both until 8 days pass. One tick was observed missing; whether it recurs is unknown because nothing records the absence.
- **SECOND INSTANCE, MECHANISM NOW MEASURED (2026-09-13, `founder_digest_daily`'s first natural
  fire)**: at 02:30:00Z three cron EFs booted together (morning-alert, pr-detection,
  founder-digest). The Supabase logs show three `POST /rest/v1/cron_call_log?select=id` at
  02:30:01 — two `201`, ONE **`504`** — and the digest's own log line at 02:30:08:
  `[cron_telemetry] start insert failed for founder-digest { message: "Gateway Timeout" }`. The
  function then ran to completion: `POST | 200 | …/founder-digest` at 02:30:20 (the message was
  delivered), yet `cron_call_log` holds NO row for that run, because `logCronStart` returned
  `null` and `logCronEnd(null, …)` is a no-op by design (`_shared/cron_telemetry.ts`: "Failures
  inside the telemetry call itself are SWALLOWED"). So the class is wider than "a tick that never
  reaches the function": **a tick whose START insert loses a race with the rest of the 02:30Z
  burst is invisible too, and the function may have succeeded.** `cron.job_run_details` for
  jobid 38 says `succeeded / 1 row` (pg_cron's view of the enqueue), `net._http_response` says
  `timed_out` at 5000 ms (pg_net's view), the function said 200 (the truth) — three records, and
  the one every alert reads is the one that is empty. The 2026-09-11 18:15Z compute-admin-metrics
  miss has the same shape available to it (18:15Z is a `*/15` slot shared with pr-detection and
  alert_edge_function_health).
- **Repair candidate (d), now the strongest**: make `logCronEnd(null, …)` INSERT a terminal row
  (`function_name, status, http_status, error_summary: 'start insert failed'`) instead of
  returning, and/or retry the start insert once after a short backoff — a run must never be
  erased by its own telemetry losing a race. `_shared/cron_telemetry.ts` is bundled into every
  cron function, so the fix reaches each one only on its next redeploy; state that in the unit.
- **Repair candidates (a)–(c), now SECONDARY** — every one of them reads `cron_call_log`, which (d) shows is lossy at the very ticks that matter: (a) the founder digest reads `cron_call_log` for yesterday and lists functions with ZERO rows against `CRON_REGISTRY.md`'s expected daily set — the digest already exists and is the cheapest place; (b) a `pg_cron`-side check joining `cron.job_run_details` (status/return_message) per job per day — needs longer `job_run_details` retention than `jrd_retention_daily` (jobid 33) keeps today; (c) the pg_net response table with a longer retention. Decide, then file the chosen one as a unit.
- **Blast radius**: `supabase/functions/founder-digest/**` (platform) for (a); `supabase/migrations/**` (platform) for (b)/(c).
- **Related**: OI-153 (the digest), OI-177 (cron snapshot freshness), the backend-CPU-starvation in-flight batch (a starved DB is one plausible cause of a missed dispatch).

## OI-196 — `morning-alert`'s Telegram sender logs the raw fetch error, whose message embeds the bot token (P2, latent)

- **Status**: OPEN
- **Blocked on**: none — one-line change in one function; ships with the next `morning-alert` redeploy
- **Verified**: 2026-09-13 — read `supabase/functions/morning-alert/index.ts` `sendTelegramMessage` (the `catch (err) { console.error(\`Telegram error for ${chatId}:\`, err); }` arm); confirmed the URL shape at the `fetch(\`https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage\`` call two lines above it
- **What**: Deno's `fetch` rejects a network-level failure with `TypeError: error sending request for url (https://api.telegram.org/bot<TOKEN>/sendMessage): …` — the request URL, token included, is INSIDE `.message`. `sendTelegramMessage` logs the error object whole, so on any DNS/TLS/connection failure the bot token lands in the Edge Function logs (retained by the platform, visible to anyone with dashboard access). A `console.error(err)` is not a leak on a 4xx/5xx (`response.ok` false takes the OTHER branch and logs Telegram's body, which never echoes the token) — only the thrown path leaks, which is why it has stayed invisible: it fires only when Telegram is unreachable.
- **Why P2 and not P0**: the token has not been observed in a log (no unreachable-Telegram incident is recorded); the audience of function logs is the founder's dashboard; and the fix is trivial. It is filed rather than fixed in OI-153 because `morning-alert` is a different function with a different blast radius (per-user PRO delivery) and OI-153 did not touch it.
- **Widened 2026-09-13 (Hermes L40)**: the SAME two lines (`:382` `console.error(\`Telegram send failed for ${chatId}:\`, errorBody)` and `:388`) also print a USER's Telegram `chatId` — a persistent identifier from `telegram_connections` — on every failure, and `:382`'s `errorBody` is unbounded. The repair must cover all three: token (never log `err`), chat id (log a user-id prefix or nothing), body (slice to 200 chars as the digest does). Fixing only the `err.name` line would fix the instance, not the class (`feedback_mistake_guard_without_its_mirror`).
- **Repair**: log `err instanceof Error ? err.name : typeof err` only — `founder-digest/index.ts` `telegramErrorSummary` is the working twin (`supabase/functions/founder-digest/index.ts`, pinned by its `index_test.ts` "carries the error NAME only" test). Redeploy `morning-alert`. Consider hoisting the guarded sender into `_shared/telegram.ts` so a third Telegram caller cannot re-introduce the shape; `supabase/functions/CLAUDE.md` carries the pitfall row.
- **Blast radius**: `supabase/functions/morning-alert/**` — platform (cron EF; PRO push + Telegram delivery).
- **Related**: OI-153 (where the class was found while writing the digest's sender).

## OI-197 — Founder observability gaps: payment-flow alerting dormant, EF auth-outage blind spot, no native-crash summary, no server-side error-rate view

- **Status**: OPEN
- **Blocked on**: none — no schema/migration/payment/auth path touched by the filing itself;
  each of the 4 items below needs its own scoped design before any code lands
- **Verified**: never — this is a gap analysis surfaced while brainstorming the Telegram
  admin-bot design (`docs/superpowers/specs/2026-09-13-telegram-admin-bot-design.md`), not a
  live-reproduced bug. Each sub-item cites where the gap lives; none has been fixed or tested.
- **Identified**: 2026-09-13 · filed via mint_oi.sh from branch `telegram-admin-bot`, per
  founder request during that brainstorm ("what are we not logging that we should be")
- **What**: four separate detection/observability gaps, each requiring new logic (not just a
  new report surface) to close:
  1. **Payment-flow alerting is effectively dormant.** The only existing check
     (`alert_payment_flow_health`, `docs/operations/CRON_REGISTRY.md` row 076) fires on "fewer
     than 3 new subscriptions in 24h" — a weak proxy for "payments are broken," not a check on
     actual Razorpay webhook/signature failures — and the registry itself already notes it is
     "effectively dormant at current scale." No alert exists for a failed/rejected webhook call.
  2. **A total Edge-Function auth outage is invisible.** `alert_edge_function_health`
     (CRON_REGISTRY row 076) computes an error RATE from `cron_call_log`, but a 401 (e.g. the
     Vault service-role-key drift class this repo has hit before) writes no row to that log at
     all — so the check's own `total >= 5` guard never matches during exactly the outage it
     exists to catch. Registry note: "Never fired once."
  3. **Native crashes (Firebase Crashlytics) aren't summarized anywhere day-to-day.** Crashlytics
     is wired client-side (with a `kIsWeb` guard, per the debugging skill's §2.37) but nothing
     pulls a daily/weekly crash count into `founder-digest` or any other founder-facing surface —
     it's fire-and-forget to Firebase's own console, which nobody routinely opens.
  4. **No server-side error-rate view.** `public.client_errors` covers client-side telemetry
     well (op_type/error_code breakdown, per the debugging skill's bug-class catalog), but there
     is no equivalent aggregated "which Edge Function is erroring most, and at what rate" view —
     only the coarse pass/fail signal `alert_edge_function_health` computes (and gap #2 shows
     that signal has its own blind spot).
- **Fix shape (not decided, sketched for whoever picks this up)**: each item needs its own
  scoped design, likely as 4 independent small batches rather than one — they don't share a
  root cause. (1) needs a real Razorpay-webhook-failure signal, not a subscription-count proxy.
  (2) needs `alert_edge_function_health`'s data source widened to see 401s specifically (or a
  parallel check keyed on gateway-level rejection, not `cron_call_log`). (3) needs a scheduled
  pull from Crashlytics (via its API, or a summary written by the client on next launch) into
  the existing digest/alerts pipeline. (4) needs either a `client_errors`-shaped server-side
  telemetry sink, or extending the alert crons' aggregate queries to break down by function.
- **Related**: found during — and referenced in — §8 ("Deferred") of
  `docs/superpowers/specs/2026-09-13-telegram-admin-bot-design.md`. The Telegram admin bot
  reports on top of what these checks already produce; it does not close any of these 4 gaps
  itself.

**UPDATE 2026-09-26 (backlog triage + `ci-green-batch-a`):** OI-234 closed as a duplicate of item 2 here (401s write no `cron_call_log` row, so `alert_edge_function_health`'s `total >= 5` guard never sees them; 0 alerts ever). Live 2026-09-26: `alert_edge_function_health`, `alert_payment_flow_health`, `alert_cron_silence` and `alert_cron_function_dead` have fired 0 alerts between them.

## OI-200 — founder_metrics_ops().client_errors_today counts benign event-coded breadcrumbs, no 087-style reinclusion filter

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-09-14, B-pass on migration 135 (`docs/reviews/5eb09cde42a2-review.md`
  Finding 1) — live query against `dedsavbjuwgarrhphgnl` showed
  `founder_metrics_ops().client_errors_today = 4` on a day with zero real
  errors, all four rows `error_code='event'` (benign `ErrorTelemetry`
  breadcrumbs). `client_errors_today` has counted every `event`-coded row
  since the function was first created (migration 093/101), regardless of
  whether the row is a genuine failure — `ErrorTelemetry.logEvent`
  (`lib/core/services/error_telemetry.dart:332`) hardcodes
  `error_code:'event'` for both benign breadcrumbs and real failures
  (`*_failed`, `widget_error_fallback`, `*_returned_null`,
  `*_unknown_error`), the exact same ambiguity migrations 086/087 resolved
  on the ALERT-SPIKE side (`alert_client_errors_spike`) by re-including any
  `event`-coded row whose `op_type` is failure-shaped
  (`~* '(fail|error|crash|fallback|unknown|exception|timeout|denied|_null)'`).
  `founder_metrics_ops()` has never had the equivalent reinclusion filter —
  it either counts all `event` rows (pre-135) or, after 135, still counts
  all `event` rows (135 only excludes `info`; it does NOT touch `event`).
- **Scope note**: pre-existing since `founder_metrics_ops()`'s creation,
  predates the telegram-admin-bot branch entirely — out of scope for
  migration 135's own fix (R2-10, diagnose `82b018`), which targeted only
  the NEW regression migration 134 introduced (`info`-coded telemetry
  inflating the count). Migration 135's own header comment overclaims
  "mirrors the exclusion pattern migrations 086/087 already established"
  when it only excludes `info`, not `event` — flagged by the B-pass
  (`docs/reviews/5eb09cde42a2-review.md` Finding 1). **The migration file
  itself is NOT corrected**: it was already applied live before the B-pass
  ran, and `supabase/migrations/CLAUDE.md` ("An APPLIED migration is
  IMMUTABLE — including its comments") is explicit that editing an applied
  file's comment silently falsifies its ledger hash with no gate catching
  it. The correction lives here and in diagnose-doc `82b018` instead, per
  that same section's guidance. The eventual fix mirrors 087's exact regex
  reinclusion pattern, applied to `client_errors_today`'s subquery, in a
  NEW migration (136+).

## OI-205 — Already-authenticated user opening a valid /reset link is silently switched to a different account with no consent prompt (/confirm partially guarded — no same-vs-different-account distinction yet)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-09-16, B-pass on the email-confirm-ux batch
  (`docs/reviews/email-confirm-ux-bpass.md` Finding 4). `_authRedirect`
  (`lib/core/router/app_router.dart`) makes both `/reset` (`isOnReset`) and
  `/confirm` (`isOnConfirm`) unconditional passthroughs, returned BEFORE
  `isAuthenticated` is even read. So an already-signed-in user who opens
  EITHER a stale/re-clicked link of their own, or a forwarded/shared link on
  a device someone else is using, gets `verifyOTP`'d against whatever account
  the token resolves to, with the resulting session silently replacing the
  one already active — no prompt, no signal that a switch is about to happen.
  `_ensureLocalUser`'s cross-account guard (`auth_provider.dart:894-951`) is
  correctly reused by both flows, so there is no cross-account Hive DATA
  LEAK — the gap is consent/signal, not data safety.
- **Scope note**: `/reset` has carried this ROUTER-GUARD shape since it
  shipped, and `/confirm` deliberately mirrors it (`app_router.dart`'s own
  comment: "same shape as /reset") rather than introducing a new
  inconsistency — that much is a pre-existing characteristic being
  consistently extended, not a new regression, and remains correct.
  ⚠ **Corrected 2026-09-16, plan-review round 1
  (`docs/plan-reviews/round-reports/email-confirm-ux-round1.md` Finding 1):
  the two are NOT reachability-symmetric in practice, and this note
  previously implied they were.** `/reset` has ZERO Android App Link
  registered anywhere (`AndroidManifest.xml` grepped in full for
  `intent-filter`/`android:host`/`android:path`/`autoVerify` — the only
  `app.icanbefitter.com` App Link in the file is the brand-new one this
  batch adds, scoped to `/confirm` exactly); per diagnose `c9e2b7`, password
  reset was redesigned in 2026-08 to an in-app emailed code, so a `/reset`
  LINK, on the rare occasion one exists at all, only ever opens in a
  **browser** on Android — a separate Flutter-web instance, structurally
  unable to touch the native app's live session. `/confirm`, by contrast,
  is now `autoVerify="true"`: tapping the link from ANY app on a phone with
  AVYA installed hands control DIRECTLY to the already-running Activity via
  `onNewIntent`/`singleTop`, with no "happens to already be in the same
  browser tab" precondition. `/confirm`'s silent-account-switch exposure is
  therefore materially broader and more automatic than `/reset`'s — not
  merely "the same shape, extended to a second entry point." The actual
  remedy is still real UX design (an interstitial, or equivalent) applying
  to both routes, and is still out of scope for a bug-fix batch to design
  unilaterally — but whoever prioritizes this OI should do so from this
  corrected risk picture, not the original symmetric one. Documented as a
  known, corrected-in-place decision (not a silent gap) in
  `lib/features/auth/CLAUDE.md`'s pitfalls table alongside the existing
  `/reset` note.
- **Interim guard SHIPPED 2026-09-16** (same batch, founder-approved via
  AskUserQuestion after the round-1 correction above): `confirmEmail` now
  refuses outright — via the pure, mutation-tested
  `AuthNotifier.confirmEmailAuthGuardState` — and never calls `verifyOTP` at
  all when `SupabaseService.instance.isAuthenticated`, showing "You're
  already signed in. Sign out first to confirm a different account." instead
  of silently switching. This closes the SILENT part of the exposure for
  `/confirm` specifically (no consent-to-switch flow, no same-vs-different-
  account distinction — those still need the real UX decision below).
  `/reset` is UNCHANGED — it was not touched by this batch and its exposure
  is already much lower per the corrected risk picture above.
- **Fix shape (not decided) — the REMAINING gap**: a same-vs-different-
  account distinction (harmlessly re-confirming your OWN already-used link
  should not need a sign-out) needs comparing the verified token's resolved
  user id against the currently-authenticated one — not feasible without
  first calling `verifyOTP`, which itself already mutates the client's
  active session as a side effect, so a clean "reject and restore the prior
  session" implementation needs real session-capture/restore design, not a
  quick guard. Deliberately NOT attempted in this batch (real edge cases:
  restore failure, token expiry mid-round-trip) — tracked here rather than
  rushed under review-response pressure. Also still open: the actual
  confirm-before-switch UX (interstitial or equivalent) for the DIFFERENT-
  account case, applying to both `/reset` and `/confirm`.
- **Identified**: 2026-09-16 · filed via mint_oi.sh from branch `email-confirm-ux`

## OI-207 — sot_registry.yaml: hold-weeks line_range citations (762-847, 890-915) stale, pre-dates OI-53 batch 1/2

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-09-26 — real cause is NOT an incidental mention in a wide window: `method: a / b / c` fails `_bareSymbolRe` (`check_sot_registry_parity.dart:70`), `_extractSymbol` returns null, and the entry is treated as PROSE and never symbol-checked. 417 of 663 dash-form entries are prose-skipped this way. The two hold-weeks methods are now at `workout_schedule_read_service.dart:986-1104`.
  PRIOR (kept verbatim): 2026-09-16, live `Read` of `lib/core/services/workout_schedule_read_service.dart`
  vs `git show HEAD:<path>` at the same lines, cross-checked against `docs/sot_registry.yaml`
- **Identified**: 2026-09-16 · filed via mint_oi.sh from branch `oi53-batch2-flip`
- **How found**: opportunistically, by the OI-53 batch 2 plan-review round-1 subagent, while
  independently re-deriving OTHER `workout_schedule_read_service.dart` citations this batch's own
  comment-only edits had shifted (see the batch's flip commit — 5 more stale citations in the SAME
  file were found and fixed there: `pastPhaseBlocks`, `_scheduleRowsBefore`, `pastPhaseBlocksForDisplay`,
  `holdSnapshotBlock`, `currentWeekColumnProjection`; a B-pass/round-2 follow-up sweep then found and
  fixed 3 more of the same class — a class-level range, a `tool_dispatcher.dart` sibling citation,
  and two inline `file:line` comments in the new test file). These two are DIFFERENT — confirmed
  already wrong at `HEAD`, i.e. before OI-53 batch 1 or batch 2 touched anything, so filed separately
  rather than folded into that batch's diff.
- **Root cause**: `docs/sot_registry.yaml` has two `line_range:` citations against this file for
  hold-weeks (FOB-3 / OI-60) concepts that no longer bound their methods:
  - Line ~6830: `line_range: 890-915`, method `activeHoldWeeks / activeHoldOrdinalFor / weekIdentity
    — the seam + the single flag gate`. Actual: `activeHoldWeeks` at line 1000, `activeHoldOrdinalFor`
    at 1005, `weekIdentity` at 1019-1024. Off by ~110 lines.
  - Line ~6946: `line_range: 762-847`, method `isDeloadHold / _holdDatesByOrdinal / holdOrdinalForDate
    / holdWeeks / holdWeekSessionProgress`. Actual: `isDeloadHold` at line 901, `holdWeekSessionProgress`
    starting at 1092 (body continues past 1103). Off by ~140 lines at the start.
  `check_sot_registry_parity.dart`'s stale-line-range check is a substring search for the method
  name anywhere inside the cited window — both citations are wide enough (25 and 85 lines) that
  they may still coincidentally contain an incidental mention of one of the several method names
  in their multi-method group, which is plausibly why the gate has stayed green through whatever
  intervening edits caused this drift. Not re-derived here: exactly which past commit(s) moved
  these methods without updating the citation.
- **Consequence**: doc-accuracy only — nobody has reported acting on a wrong line number from this
  citation. The registry entries' `notes:`/`semantic:` prose is unaffected; only the `line_range:`
  pointer is stale.
- **Fix shape**: re-derive each method's real current span (multi-method groups may need splitting
  into per-method ranges rather than one shared range, since the two groups' real spans now
  interleave — `activeHoldWeeks`/`activeHoldOrdinalFor`/`weekIdentity` at 1000-1024 sits INSIDE the
  810-line-off `762-847`→real-901+ group's likely corrected span, which needs care, not a
  mechanical shift). Small, isolated YAML-only fix; does not need its own plan-review round.
- **Scope note**: deliberately excluded from OI-53 batch 2 (branch `oi53-batch2-flip`) — unrelated
  SoT concept (hold-weeks/OI-60, not any of the 4 flags that batch flips), pre-dates that batch,
  and the two groups' overlapping real spans need a judgment call this batch's reviewers should not
  have to spend attention on. Fix as part of whatever batch next touches hold-weeks, or as a
  standalone doc-only fix.

**UPDATE 2026-09-26 (backlog triage + `ci-green-batch-a`):** This is a third parity-gate blind spot beside OI-180 (bare single-number ranges). Fix shape: a slash/comma-list extractor checking each identifier, landed `--warn-only` first (§4.11) because the gate hard-fails every commit.

## OI-208 — AuthNotifier._teardown() swallows internal failures with no signal to callers -- a timeout leaves all 3 signOut() call sites unable to react (OI-51 residual)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-09-16, B-pass on the confirm_email_screen OI-51 fix
  (Finding 2). `_teardown()`'s three
  steps (`auth_provider.dart:891-905`) each swallow their own throw in their
  own try/catch, and `_performSignOut`'s own try/catch around
  `_teardown().timeout(signOutTimeout)` (`:871-884`) ALSO does not rethrow —
  it logs + records telemetry and falls through. So a genuine TIMEOUT (not a
  throw) during teardown means `signOut()` returns NORMALLY to every caller.
  All three sites that wrap `AuthNotifier.signOut()` in try/catch specifically
  for OI-51 (`confirm_email_screen.dart`, `settings_screen.dart`,
  `perform_sign_out.dart`) exist to catch a throw and defensively call
  `releaseDeviceSessionIdentity()` on it — none of their catches can fire in
  the timeout case, because nothing throws. If the timeout lands after step 3
  (the real Supabase `signOut()`) but before `unbindSessionIdentity()`
  completes at the end of `_teardown()` (`:907`), the user's cloud session is
  already gone but the device's OneSignal `external_id` / Crashlytics
  `userIdentifier` binding is left stale — the exact OI-51 exposure, reached
  via a fourth path (timeout) that no per-call-site catch can guard against,
  because there is nothing to catch.
- **Scope note**: Identical across all 3 call sites and pre-dates every one
  of them — not introduced or worsened by any of the try/catch guards those
  sites carry (this OI-51 fix included). The actual fix needs `_teardown()`
  itself to expose whether it genuinely completed (not just whether an
  exception escaped it), which changes the shared sign-out contract every
  caller relies on — real design work, not a single call site's guard, and
  deliberately not attempted inline under review-response pressure for a
  12-line diagnose-doc-driven fix.
- **Identified**: 2026-09-16 · filed via mint_oi.sh from branch
  `email-confirm-ux`, during the B-pass on diagnose `d4a8f6`.
- **Note 2026-11-30**: the timeout was seen live on web with two tabs open
  (diagnose `9d5d5e`, OI-526 piece 1, which removes that one cause: the web
  Hive delete waiting for the other tab). Any other cause of the 20 s ceiling
  still returns normally to every caller, so this entry is unchanged.
- **Note 2026-12-03 (piece C2, diagnose `d9c4f1`, branch `oi208-signout-outcome`)**:
  the code half is done: `AuthNotifier.signOut()` returns a `SignOutOutcome`
  (`completed`, `recovered`, `unrecovered`, `superseded`, `notSignedOut`) decided by
  one pure classifier from what is TRUE afterwards; a ceiling is followed by a
  bounded (3 s) second release of the device identity, gated by the OI-526 supersession
  rule; the three callers assign the outcome, show a notice only for `unrecovered`
  and `notSignedOut`, and leave for `/sign-in` only when the user is signed out.
  This entry stays OPEN until the founder's bunched device checks pass (CLAUDE.md
  section 5: runtime verified on a device). The cause of any ceiling other than the
  two-tab web delete is still not established.

## OI-210 — future-prediction Edge Function has no live caller anywhere in the shipped app -- decide: wire it up to replace ai-proxy's predict path, or delete it

- **Status**: OPEN
- **Blocked on**: landing L4 of `docs/superpowers/specs/2026-10-03-progress-review-design.md` (order
  L1 → L2 → L3 → L4 approved by the founder 2026-10-06; see "Founder direction" below). L4 needs
  L3 (OI-299/OI-300) merged first, its own §4.12 ×2 plan review per part, and a founder go for the
  server stub and for deleting the deployed function.
- **Verified**: 2026-09-16, B-pass on the cron-ai-removal batch
  (`docs/reviews/247d945d1ba0-review.md` Finding 1), independently
  re-verified before acting: `grep -rn "futurePredictionFunction" lib/`
  → only the declaration at `app_constants.dart:26` (now `:25`, after `beatMyCoachFunction` above it was dropped, OI-395), never called again
  anywhere in `lib/`; `grep -n "future-prediction"
  docs/operations/CRON_REGISTRY.md` → no match; `grep -rln
  "future-prediction" supabase/migrations/*.sql` → no match (not
  `pg_cron`-scheduled). The prediction card users actually see comes from
  a DIFFERENT, entirely untouched path: `lib/core/services/
  prediction_service.dart`'s `regeneratePrediction()` (manual/PRO-monthly
  refresh) and `lib/features/onboarding/providers/
  onboarding_provider.dart`'s onboarding-completion prediction (fires on
  EVERY new signup) both call `AiService.instance.predict()` →
  `ai-proxy` with `type: 'prediction'` — a separate, still-Gemini-calling
  path this batch never touched (`ai-proxy`'s own prompt: "Be specific
  with numbers but realistic").
- **Why this matters**: this batch's stated motivation was reducing
  Gemini quota pressure after a production 429 exhaustion incident. This
  batch spent ~3 commits + 3 diagnose-docs (`9c3d7a`, `e5c9b2`, `b2f7c4`)
  hardening `future-prediction` — real trend math, a streak-forecast
  fix, a timezone fix, a sanity-clamp fix — none of which currently
  reduces any live Gemini call, because nothing calls this function. The
  highest-frequency actual prediction call in the app (every onboarding
  completion) is on the untouched `ai-proxy` path and remains uncapped.
- **Founder decision so far (2026-09-16)**: presented 4 options (leave
  as-is + file this OI / wire future-prediction in now, expanding this
  batch's scope / delete future-prediction as dead code / investigate
  first). Founder chose "leave as-is, file a follow-up decision" —
  this batch's future-prediction work ships as a real, harmless
  improvement to currently-unreachable code; this OI carries the actual
  wire-up-vs-delete decision for a future batch, not resolved now.
- **Founder direction 2026-10-03, extended 2026-10-06**: the founder agreed ("correct", 2026-10-03) that the
  forecast stops being a separate feature and becomes the coach's job, backed by computed numbers. On
  2026-10-06 the founder approved the landing order L1 → L2 → L3 → L4 and decided the paywall copy
  ("Monthly Progress Review", replacing "Monthly Prediction", which was sold to live subscribers) and the
  server-stub timing (after the flip APK reaches most active users; the founder sets the threshold then).
  The rest of HOW is the spec's **proposal** (landing L4), reviewed per part: one observed-trend forecast
  computed in the athlete state (OI-299) and stored per Progress Review (OI-300);
  `BmrCalculator.projectGoalDate` kept as the plan projection; the `reports_screen.dart` and
  `journey_timeline.dart` first→last computations replaced by the shared function; the LLM prediction path
  retired in three parts (dark build, client flip, then — with its own founder go after the new APK is
  adopted, since no force-update exists — a server stub for old APKs); the `future-prediction` code deleted
  (deleting the *deployed* function is a live action needing its own go). The old path stays verbatim until
  the flip and is deleted in the batch that flips (§4.6.4). L1b (PR #93) fixed the `future-prediction`
  source for parity with the other readers and did not deploy it (it has no caller; the live function is
  v20 from 2026-07-28); deploy-or-decline stays the founder's call.
- **Suggested fix (either direction, not both)**: (1) WIRE UP — redirect
  `prediction_service.dart`'s `regeneratePrediction()` and
  `onboarding_provider.dart`'s onboarding-completion prediction call to
  invoke `future-prediction` instead of `ai-proxy` `type='prediction'`.
  Real scope: two client call sites, a new `functions.invoke('future-
  prediction', ...)` call each, response-shape reconciliation (
  `future-prediction`'s response schema vs `AiChatResponse`'s), and its
  own plan-review round given it changes a live, PRO-relevant user flow.
  Actually closes the 429-mitigation goal for predictions. OR (2) DELETE
  — remove `future-prediction/` (index.ts, trend.ts, index_test.ts,
  `AppConstants.futurePredictionFunction`) entirely; the app keeps using
  `ai-proxy`'s predict path as it does today, unaffected either way.
- **Identified**: 2026-09-16 · filed via mint_oi.sh from branch
  `cron-ai-removal`, during the self-triggered `/code-review` B-pass
  required before merge (CLAUDE.md §4.3).

## OI-211 — Custom exercise equipment field + [] to ['none'] backfill of existing rows (Option B from custom-picker-fix)

- **Status**: OPEN
- **Blocked on**: founder batch scheduling
- **Verified**: never
- **Identified**: 2026-09-17 · filed via mint_oi.sh from branch `custom-picker-fix`
- **Detail** (diagnose `e7b2d4`): the picker-visibility bug was fixed reader-side (canOfferInPicker — customs with unverifiable equipment always offered) because it needs no data migration. The DATA half remains: the creation sheet still stores `equipment_needed: []`, which only works because the picker exempts empty-requirement customs. (**2026-11-28, 81a2dd:** no hand-pick list hides a row any more, so such a custom is visible either way; the exemption now keeps it listed with the user's equipment and lets the injury planner offer it.) Root-cause completion: (1) add an equipment multi-select to CreateCustomExerciseSheet writing normalized `EquipmentVocab` tokens; (2) one-time idempotent repair of existing custom_exercise_ rows `[] → ['none']` in Hive AND cloud `user_custom_exercises` (restore path included); (3) then the L2 append's exclusion-only guard becomes capability-checked for customs too — **2026-10-21: L2 was removed (diagnose d4b8e1), so step (3) now applies to the ONE remaining custom emitter, `ExerciseSelector.buildPinnedDays` → `resolve()` (repeat pins), which re-applies only equipment-EXCLUSION + injury to a pinned name (library or custom), not the OI-89 capability check.** Needs a live cloud apply authorization (§4.3).

## OI-213 — Razorpay auto-renew subscriptions (web): mandates, subscription.charged webhooks, cancel-at-period-end — one-time orders shipped 2026-09-17, renewals deliberately deferred

- **Status**: OPEN
- **Blocked on**: founder product decision on timing (revenue tradeoff: auto-renew reduces lapse churn; requires the revoke path design first — nothing in the codebase takes entitlement away today, and a renewal charge without a revoke path makes refunds unenforceable)
- **Verified**: 2026-09-17 — claims traced from the web-launch batch (spec 2026-09-17-web-razorpay-checkout-design.md, decisions section) and the multi-source billing brainstorm memory
- **Identified**: 2026-09-17 · filed via mint_oi.sh from branch `main`

The web launch (merged `02a7eba8`) ships ONE-TIME orders on the existing
`create-razorpay-order` / `razorpay-webhook` / `verify-payment` pipeline.
Auto-renew needs: Razorpay Subscriptions (plans + mandates), a
`create-razorpay-subscription` EF, new webhook events (`subscription.charged`
etc. — the current webhook's idempotency is keyed on `razorpay_payment_id`
pre-SELECT + 23505, which does not cover subscription cycle events), a
cancel path (note: `delete-account`'s Razorpay-cancel step reads
`razorpay_subscription_id`, which has readers and ZERO writers today — a
live-money no-op the day this ships), and the revoke/entitlement-takedown
design (billing brainstorm "not yet designed" item). The
`update_user_subscription_status()` trigger widening (brainstorm decision 5)
also lands with this work, not before.


## OI-215 — Device verification expansion: Patrol flows for the UI-bug cluster, screenshot tests, canary APK

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-09-18 · filed via mint_oi.sh from branch `discipline-v2`

Follow-up from the discipline-overhead-v2 design (spec:
`docs/superpowers/specs/2026-09-17-discipline-overhead-v2-design.md` §4, "design C"). Evidence:
of 65 fix commits Sept 2026, ~60% are product bugs and the biggest cluster is founder-visible
UI/UX defects (the 5-observation batch of 2026-09-16: toast color, text wrap, double-pop, empty
states, spinner) — every pre-merge review stage is a code reader and CANNOT see these; the
founder is the QA loop. Scope: expand `docs/operations/DEVICE_TESTING.md`'s 4 Patrol flows to
cover the recurring UI-bug classes (toast/error states, text overflow, empty states,
double-pop/navigation), per-screen screenshot comparisons, and a canary APK flow so S-class UI
fixes get device verification before the founder reports them. Real engineering — own batch,
not bundled into discipline-v2.

## OI-216 — snapshot-contract gate: per-entry slack mechanism for shift-sensitive citations

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-09-18 · filed via mint_oi.sh from branch `discipline-v2`

`scripts/check_snapshot_contract.dart:118-119` hardcodes a fixed ±15-line window for every
`file:line` citation in `docs/snapshot_contract.yaml` — no per-entry slack exists. The
`future_prediction`/`morning_alert` reader citations drifted twice (2026-07-26, 2026-09-16) when
code removal ABOVE the cited line pushed them out of the window; the discipline-v2 sweep
(1664b475) added SHIFT-SENSITIVE notes but could not convert the mechanism without globally
weakening every other entry. Fix: per-entry optional `slack: N` field (default 15), consumed by
the gate; entries that have drifted twice get 40.

## OI-217 — telemetry v2: aggregate plan-review findings by class (compile/logic/citation) + explicit M/L counts

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-09-18 · filed via mint_oi.sh from branch `discipline-v2`

Follow-up from discipline-overhead-v2 telemetry (spec §2.8 scope correction). The shipped reader
covers convergence stats, gate failures, escape ledger, and the `tier: s_fix` share; it cannot
aggregate review findings by class because plan-review records carry no structured finding-class
field. Fix: records gain an optional `findings_by_class:` frontmatter map (compile/logic/citation/
material), the telemetry reader sums it across recent records, and M/L counts derive from diagnose
  docs stamped `tier: m_fix`/`tier: l_fix` (extending the `tier: s_fix` stamp from CLAUDE.md
  §4.12.6/rule 22).


## OI-220 — Contract-sweep gate: pre-push targeted SoT contract testing

- **Status**: OPEN — narrowed to the `--warn-only` → hard-fail FLIP; the build shipped 2026-09-19
- **Blocked on**: one clean batch under `--warn-only` (batch B, OI-204, is the baseline batch); the flip removes BOTH tokens of `--warn-only || true` at the `scripts/pre-push.sh` wiring line and takes the full ×2 review (§4.12.4's flip-on rule)
- **Verified**: 2026-09-19 — shipped on `gate-integrity` (`scripts/contract_sweep.dart` + pure `scripts/contract_sweep_lib.dart`; wired in `pre-push.sh` for every tier above `run_full_suite()`; guards `CONTRACT_SWEEP_SKIP=1` / `CONTRACT_SWEEP_NESTED=1`). Real-tree measurement for the flip decision: selection 1.9 s / 17 tests on a 15-file range; 18.5 s / 505 tests on a 366-file range (`origin/main~40...HEAD`) — near full-suite size, so on a ≥account push the sweep is ADDITIVE to the full suite until the flip and can never short-circuit under `|| true`; after the flip a red sweep saves the full run on exactly the pushes that would have failed it. The baseline batch records real seconds per push. **Trust model (replaces this entry's original "rule-24 mutation-proven ledger entry" obligation, which is unsatisfiable by construction):** the sweep is deliberately NOT a `check_*` gate — `pre-commit.sh` and `test.yml` enumerate every `check_*.dart`, and `gate_test_ledger_lib.dart` rejects a ledger key with no `check_*` script on disk — so it carries NO ledger entry; its wiring is pinned by `test/contracts/contract_sweep_wired_test.dart` (+ a behavioural assertion in `pre_push_analyze_always_e2e_test.dart` that the real hook reaches the line) and its proof is rule 21: 6 mutations, 9 reds (+2 for un-wiring the line), one leg re-run by the coordinator. Tests: `test/scripts/contract_sweep_lib_test.dart` (10), `contract_sweep_e2e_test.dart` (7), `contract_sweep_wired_test.dart` (1). Riders (1) and (2) below landed as CLAUDE.md §4.1.5 item 6 and §4.12.7; the riverpod-3 playbook section landed in `docs/playbook/common-pitfalls.md`.
- **Identified**: 2026-09-18 · filed via mint_oi.sh from branch `main`
- **Detail**: From the ai-coach-ux-tool-integrity retro (memory
  `project_ai_coach_ux_tool_integrity_2026_09_18.md`): ~2h of that batch went
  to full-suite runs because a contract regression
  (`phase_adherence_rate_test.dart` — "paused counts to total but is not
  done") was first seen at pre-push, twice. The sweep would have caught it in
  ~2 min. DESIGN (founder-approved):
  `scripts/contract_sweep.dart` selects contract tests from the push range's
  changed-file list (reuse `blast_radius_from_diff.dart`'s input) via THREE
  unioned arms — (a) registry: changed path → `docs/sot_registry.yaml`
  writers/readers → `behavioral_test_path:`; (b) content-reference:
  `git grep` test/ for each changed lib/ file's basename (catches
  cross-contract pins matching no concept); (c) changed test files
  themselves. Wired into `scripts/pre-push.sh` ABOVE the full suite, all
  tiers. Collection error → fall back to running the full `test/contracts/`
  subset (fail-safe to MORE testing, never none — the #47 lesson: uncertainty
  must not look like a clean sweep). `--warn-only` for the first batch to
  baseline mapping recall, then hard-fail (§4.11 baseline-first pattern).
  Rule-24 obligations: mutation-proven ledger entry; fake-runner tests (no
  real flutter spawn — the `safe_push_test` injection pattern); file-level
  `@Timeout` + `library;`. pre-push.sh is pinned `platform` in
  `docs/blast_radius.yaml` → ×2 plan review + B-pass apply.
- **Rides on the same landing** (from the same retro, founder-approved):
  (1) value-semantics grep as a PRE-WORK step — a batch changing a stored
  value's MEANING sweeps `test/` AND `supabase/functions/` for that value
  before coding (codified reactively in code-review SKILL tuning
  2026-09-18; becomes a §4.1.5 sibling); (2) execution-mode decision
  (subagent vs inline) made at batch START, not mid-batch — both land as
  CLAUDE.md §4 amendments in the gate batch. Rider: riverpod-3
  widget-harness pitfalls (GoogleFonts warmup + `runAsync` fake-async +
  `UncontrolledProviderScope` + empty-box seeding) codified into
  `docs/playbook/common-pitfalls.md` — currently living only in
  `test/widgets/compass_redesign_test.dart`'s header.
- **Escalation criterion** (explicit, so the flip is not a judgment call):
  the `--warn-only` → hard-fail flip happens after ONE clean batch; a
  mis-selection during baseline is a mapping bug fixed before the flip,
  never a reason to stay warn-only.

## OI-218 — Restore-recreated terminal schedule rows lose moved_to/moved_via/moved_at/dropped_* metadata (the exlog half closed in L1a-2)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-09-18 · filed via mint_oi.sh from branch `oi-filing-reschedule-followups`

From the `ai-coach-ux-tool-integrity` B-pass (`docs/reviews/2026-09-18-ai-coach-ux-tool-integrity-bpass.md`
finding 3), accepted as a documented-not-fixed residual in
`docs/diagnoses/2026-09-18-reschedule-terminal-rows-e8f4a3.md` (BP-P2b, finding 9 folds in here).
`moveExerciseLogs` (`lib/core/services/workout_write_service.dart`) does not tombstone the
cloud `workout_log_exercises` rows for the moved-OUT date. `_restoreExerciseLogs`
(`lib/core/services/sync_workout.dart` ~666+) re-creates `exlog_<fromDate>_<hash>` rows from
those never-tombstoned cloud rows and calls the union-only `addToExlogIndex` on the from-date
index — so after any move, a restore resurrects the from-date logs while the moved copies live
at `toDate`, double-counting volume across two dates in the AI snapshot's `recent_logs`.
Separately, restore-recreated terminal (`moved`/`dropped`) rows on a fresh device lose their
`moved_to`/`moved_via`/`moved_at`/`dropped_*` audit metadata, because the push payload
(`sync_workout.dart:1634`) sends `status` but not those fields, and a cloud-only row has no local
`existingMap` to inherit them from.

**Exlog half CLOSED 2026-10-09 (L1a-2, branch `coach-history-correctness-client`, diagnose
`c6a9d3`):** both branches of `moveExerciseLogs` now queue the SOURCE day in
`PendingExlogDeletes` and the drain tombstones it with a time-filtered UPDATE (every set count,
the newest action wins); the target day's queued delete is cancelled, so A→B→A leaves A live.
Pre-landing evidence: 0 live `scheduled_workouts` rows with `status='moved'` (read-only,
2026-10-09), so no moved-out cloud row is leftover and no repair migration is needed.
Only moves made on an app build carrying this change queue the delete; installed older builds
keep the old behaviour (tracked under OI-313).

**Remaining defect (this entry stays OPEN, `Blocked on: none`):** restore-recreated terminal
(`moved`/`dropped`) schedule rows on a fresh device lose their `moved_to`/`moved_via`/`moved_at`/
`dropped_*` audit metadata, because the push payload sends `status` but not those fields.
**Fix direction (not designed yet):** extend the push payload with the terminal audit fields so a
cloud-only restore keeps them.

## OI-219 — is_pr not rescanned across moveExerciseLogs — collision merge can drop a true PR flag

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-09-18 · filed via mint_oi.sh from branch `oi-filing-reschedule-followups`

From the `ai-coach-ux-tool-integrity` B-pass (finding 6), accepted as a documented-not-fixed
residual in `docs/diagnoses/2026-09-18-reschedule-terminal-rows-e8f4a3.md` (reviewer-scoped:
readers are display-only and the flag self-heals on the next edit-sheet save). `moveExerciseLogs`
(`lib/core/services/workout_write_service.dart`) — a collision merge keeps the EXISTING row's
`is_pr` (the moved row's is dropped); the non-collision path keeps the moved row's from-date
`is_pr` semantics with no rescan pass. A moved row carrying the TRUE PR merged into an
`is_pr:false` existing row loses the PR from PR surfaces until the next edit-sheet save rescans.
(Double-PR display is NOT reachable — a same-exercise collision always merges into one row.)

**Fix direction:** after the move loop, run the same chronological rescan
`logExercise`/edit-sheet already use for the affected exercise names on `toDate`.

## OI-221 — tool_dispatcher defensive date-parse fallbacks can clobber the wrong date on a malformed schedule key

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-09-18 · filed via mint_oi.sh from branch `oi-filing-reschedule-followups`

From the `ai-coach-ux-tool-integrity` B-pass (finding 8), accepted as a documented-not-fixed
residual in `docs/diagnoses/2026-09-18-reschedule-terminal-rows-e8f4a3.md` (degenerate/defensive
path, reviewer-scoped as a bounded follow-up). `lib/features/ai_coach/services/tool_dispatcher.dart`
has two silent-redirect fallbacks: `:761` (`?? destDate` — a failed from-date parse writes the
TERMINAL row onto the DESTINATION date, clobbering the workout just written there) and `:800`
(`?? DateTime.now()` — could stamp `'dropped'` over today). Currently unreachable while schedule
keys are well-formed (the row was just read from `schedule_<fromDate>`), but a parse fallback that
silently redirects a write is worse than failing the move.

**Fix direction:** the drop path's fallback should be a refusal, not a silent redirect.

## OI-222 — Document versionCode-bump-via-merge CI gap in CLAUDE.md §4.9

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-09-19 · filed via mint_oi.sh from branch `plan-review-record-versionbump44`

`check_plan_review_record_exists.dart`'s version-bump exemption (`isVersionBumpCommit`) only
applies to single-parent direct-to-main commits — every prior versionCode bump
(`1e0f91ce`, `64fc2893`) landed that way. Bumping via the standard §4.13 worktree +
`safe_merge.sh` flow instead produces a `--no-ff` merge commit, which gets NO exemption
("every merge in the range needs a valid record for its own tier") and fails CI's
"Plan-review record" job. Hit live 2026-09-19: merge `0768a0ce` (branch
`aab-versioncode-bump-44`) failed CI on exactly this; fixed by authoring
`docs/plan-reviews/aab-versioncode-bump-44.md` after the fact rather than avoiding the
gap. Also confirmed: `mechanical_only: true` (CLAUDE.md §4.12.6) has ZERO hits in the
gate script — it is not implemented, so declaring it does not reduce the
`review_rounds >= 2` / `bpass: accepted` requirement for a merge that needs one.

**Fix scope:** add a row to CLAUDE.md §4.9 (Common process pitfalls) documenting that a
versionCode bump must be committed DIRECTLY to `main` (single-parent, `ALLOW_MAIN_COMMIT=1`
or equivalent), never via worktree+merge, unless the author is prepared to also author a
plan-review record for the merge. Out of scope for the fix that discovered this (kept
feature-tier deliberately, to avoid the exact recursion this OI describes) — CLAUDE.md is
pinned `platform` tier, so this edit needs its own appropriately-reviewed commit.

## OI-228 — AI coach shortenWorkout tool calls get stuck at status:queued with no resolution; log_workout_sheet shows wrong copy for a completed day

- **Status**: OPEN
- **Blocked on**: none — Bug A is CLOSED; Bug B's "stuck at queued" premise is REFUTED (Batch B, see below) — the real remaining gap is missing client-side confirm/dispatch telemetry, needed before a fix can be proposed with confidence
- **Verified**: 2026-09-22 (Batch B) — live-traced the exact incident row; the cloud `tool_calls` field is a write-once snapshot that never transitions for ANY write tool, so it cannot itself evidence a stuck dispatch (see Update below)
- **Identified**: 2026-09-21 · filed via mint_oi.sh from branch `claude/food-logging-observations-126ab3` (**Bug A is CLOSED by batch `oi-batching-strategy-e5e359`**, see the update at the bottom — Bug B remains open)

Two related but distinct AI-coach tool-dispatch bugs surfaced from founder
screenshots of a completed workout day.

**Bug A — log_workout_sheet shows wrong "no workout" copy for a completed day.**
`lib/features/ai_coach/widgets/log_workout_sheet.dart:99-115` (`_load()`)
treats any `schedule_<date>.status` other than `'planned'`/`'paused'` —
including `'completed'` — as "not loggable" and renders the generic empty
state `'NO WORKOUT SCHEDULED TODAY'` (`:208`). For a day the user actually
completed, this is misleading: the workout WAS scheduled and IS done, not
absent. Needs a distinct completed-state copy branch (e.g. "Today's workout
is already logged.").

**Bug B — shortenWorkout tool call sat at `status: "queued"` and never
resolved, while the model narrated success anyway.**
This is NOT a missing-guard bug — verified live in this session:
`WorkoutScheduleService.shortenDay` (`lib/core/services/swap_service.dart:350-354`)
correctly throws `ShortenDayException('workout_completed', 'Cannot shorten a
completed workout')` for a completed day, and the swap tool's own inline
check (`tool_dispatcher.dart:283-286`, `_executeSwapExercise`) is symmetric
and correct. `_executeShortenWorkout` (`tool_dispatcher.dart:577-595`) has no
inline check of its own but correctly delegates to `shortenDay`, which DOES
guard. **The observed tool call never reached this code at all** — the
founder's `ai_coach_interactions.tool_calls[]` entry for the shorten intent
sat at `status: "queued"` indefinitely, and the model's text reply
prematurely narrated "I have queued... you will see the revised plan
shortly" — directly violating `captain_manual.ts:435`'s hard rule: "Never
narrate what you are about to do. Do it, then report the result in one
line."

**Not yet isolated:** why the tool call got stuck at `queued` and never
actually dispatched. Needs tracing the tool-call lifecycle between the
model's `tool_call` emission (ai-proxy `tool-loop.ts`) and the client's
`ToolDispatcher` intent processing — worth checking live `ai_coach_interactions`
rows for other stuck-`queued` instances to see if this is rare or systemic
before assuming a specific mechanism.

**Recommendation**: (1) Fix log_workout_sheet's copy for the completed-day
case — small, isolated, no root-cause investigation needed first. (2)
Investigate live why the shorten intent stalled at `queued` — reproduce with
a fresh shorten-on-completed-day request, inspect `tool-loop.ts`'s
round-trip and the client dispatch path, before proposing a fix. (3)
Separately: the premature "queued... shortly" narration is a
captain_manual.ts instruction-adherence gap the model should be tightened
against regardless of Bug B's root cause.

**Update 2026-09-22 (Batch A, branch `claude/oi-batching-strategy-e5e359`):**
Bug A CLOSED — `log_workout_sheet.dart` now distinguishes a `'completed'`
schedule row (new `_alreadyCompleted` flag) and shows "WORKOUT ALREADY
LOGGED" / "Today's workout is already logged." instead of the generic empty
state. Behavioral widget-pump test + mutation-proof in
`test/widgets/log_workout_sheet_completed_day_test.dart`. Bug B is
UNCHANGED and still needs the live tracing this entry's own recommendation
(2) describes — not attempted in this batch (investigation-first work,
outside a ready-to-fix batch's scope).

**Update 2026-09-22 (Batch B investigation, branch
`worktree-agent-a8d2441cb81c6553b`):** Bug B's root cause is now
REFRAMED, not fully closed — the "stuck at queued" premise itself does not
describe a broken lifecycle.

**Code-level finding.** `ai_coach_interactions.tool_calls` is written
EXACTLY ONCE, at request-resolve time
(`supabase/functions/ai-proxy/index.ts:1155`), from `loop.toolCallsLog` —
which `tool-loop.ts:505-509` sets to `status: "queued"` the instant a
write-tool's `intentBuilder` succeeds, and never mutates afterward.
Exhaustive grep of `supabase/functions/**` and `lib/**` found no other
write site touching this column (client-side `ai_service.dart:295-297`
only READS the per-request `tool_calls_log` field from the response —
"Server-only diagnostics; never surfaced to the user" — and never writes
it back). So `status: "queued"` is the PERMANENT, by-design value for
every successfully-queued write-tool call, forever — regardless of whether
the client ever renders the confirm card, the user taps APPLY, execution
succeeds, a guard rejects it, or the card is dismissed. This field cannot
itself distinguish "resolved" from "never even seen" and was never meant
to transition; the OI's own title is a misreading of it.

**Live data for the exact incident**
(`ai_coach_interactions.id = 4b2c3bfc-f2af-4395-8f56-32200d890757`,
2026-09-21 12:07:10 UTC, `user_message = "Cut today's workout to 30 min"`,
`user_id = d7a67a37-0b05-4f0a-b13c-388bff3cb59b`):
- This is the ONLY `shortenWorkout` tool call ever recorded, and the only
  successfully-queued write-tool-call entry in the table's entire history
  (16 of 271 interactions carry non-null `tool_calls`; only 2 are real
  tool-loop arrays — this one, and an unrelated `getNutritionHistory`
  `invalid_args` from 2026-08-01). **Rare, not systemic** — settles the
  OI's own open question.
- `public.scheduled_workouts` for this user/date
  (`id = e919fd76-42ff-4f75-9bbe-86284c82e4b1`) shows
  `status: "completed"`, `completed_at: 2026-09-21 04:14:46 UTC` —
  completed ~8h before the shorten request, and UNCHANGED afterward (no
  shortened-workout side effect ever landed, consistent with either "guard
  correctly rejected it" or "it never dispatched at all").
- `_executeShortenWorkout` (`tool_dispatcher.dart:585-604`) logs
  `ErrorTelemetry.logEvent('tool_dispatch_shorten_workout_failed', …)`
  (`:601-602`) whenever `WorkoutScheduleService.shortenDay` throws
  `ShortenDayException` — exactly the completed-day guard case this OI
  already confirmed works correctly. `client_errors` has ZERO rows with
  that op_type for this user, ever. So the guard path was never even
  exercised: the client-side dispatcher branch for this intent never ran
  at all, success or rejection.
- The ONLY `client_errors` activity for this user in the 22 minutes
  spanning the request (12:07:00–12:29:00 UTC) is **54 `restore_op_done`
  events** — the same ~8 sync tables (water_logs, workout_templates,
  streaks, schedule_completions, scheduled_workouts, workout_logs,
  saved_meals, nutrition_logs) completing in repeating waves roughly every
  3 minutes, several taking 10–42s each. The device was in the middle of a
  heavy, repeating background/restore-sync storm exactly when the chat was
  sent and for the following ~20+ minutes.

**Conclusion.** No dispatch-code bug was found — the guard, the
`intentBuilder`, and the queue-for-confirmation architecture all behave as
designed. The best-supported (not proven) explanation for "nothing
visibly happened" is that the user never tapped APPLY on the resulting
confirm card — there is no telemetry either way, because
`ToolConfirmCard`'s confirm/dismiss actions (`tool_confirm_card.dart:39-64`)
leave no cloud trace at all (Hive-only, no cloud write-back). The
concurrent restore storm is circumstantial, not proven causal, but is
itself anomalous (54 restore ops for one user in 22 minutes) and worth its
own look — not attempted here, out of this batch's 3-item scope.

**Batch B2 fix plan (not implemented here):** (1) Add a client-side
lifecycle event — write to `client_errors` (or a new light column) on
confirm-card render, APPLY tap, and dispatch outcome — so a future
incident is diagnosable from data instead of inference. (2) Once that
telemetry exists, reproduce a shorten-on-completed-day request and confirm
whether the card renders/behaves correctly under normal load, then
separately under a concurrent restore storm, to test the sync-storm
correlation directly. (3) Separately (already flagged in this OI):
tighten `captain_manual.ts`'s no-narration instruction so the model stops
describing queued-for-confirmation write tools as already-in-progress
background jobs ("you will see the revised plan shortly") — this is a
real prompt-adherence gap independent of Bug B's root cause. (4) Consider
whether the restore-storm frequency (54 events/22min for one user) is
itself a distinct issue worth its own OI — flagged, not filed, in this
batch (out of scope).

## OI-229 — AI coach chat replies violate captain_manual.ts hard rules: 100-word cap breached, fabricated free-tier message count shown to a PRO user

- **Status**: OPEN
- **Blocked on**: none — both are prompt-adherence gaps in `captain_manual.ts`'s
  existing rules, not missing code; needs a prompt-engineering iteration + live
  re-testing, not a one-line code fix
- **Verified**: 2026-09-21 — both cited captain_manual.ts lines re-read live
  this session and match the founder's observed reply exactly
- **Identified**: 2026-09-21 · filed via mint_oi.sh from branch `claude/food-logging-observations-126ab3`

Founder (confirmed PRO) sent "Hi" to the AI coach. The reply violated two of
`captain_manual.ts`'s own hard rules for the `chat` channel.

**Violation 1 — reply length.** `captain_manual.ts:432-433`: "REPLY LENGTH
(chat) — HARD RULES: Default reply: 100 words or fewer." The actual reply
ran to roughly 230 words — more than double the cap, with no photo attached
(the 60-word photo case doesn't apply).

**Violation 2 — fabricated free-tier cap shown to a PRO user.** The reply
included "You have 10 messages remaining today on the free tier."
`captain_manual.ts:122-124` is the only place in the system prompt resembling
this text: "When free user approaches/hits the 10/day cap: ... 'Free tier —
10 messages today, you're at 8. Want unlimited? PRO is ₹349...'" — an
ILLUSTRATIVE EXAMPLE scoped explicitly to a free user near the cap. No field
in the snapshot sent to the model carries a literal "messages remaining"
count (PRO is unlimited server-side — no counter is even meaningful). The
model appears to have pattern-matched this example phrasing into a reply for
a user its own snapshot should have shown as PRO — i.e. it did not correctly
gate this instruction block on `snapshot.subscription`/PRO status before
using it.

**Not yet investigated:** whether `snapshot.subscription` (or whatever field
carries PRO status) was correctly populated in the actual request that
produced this reply — if the snapshot itself was wrong, this is a data bug,
not a pure model-adherence gap. Needs a live snapshot inspection on a repro.

**Recommendation**: (1) Verify live that the snapshot sent for this request
correctly marked the user PRO — rule out a data bug before assuming pure
prompt drift. (2) If the snapshot was correct, tighten
`captain_manual.ts:122-124`'s instruction to be more explicitly conditional
("ONLY if snapshot.subscription is NOT pro") and/or move the illustrative
example further from ambiguous phrasing a model could echo verbatim
regardless of gating. (3) Consider a server-side deterministic safety net for
both violations — e.g. truncate/warn on replies exceeding the word cap, and
strip/refuse any reply containing free-tier cap language when
`snapshot.subscription == 'pro'` — since prompt-only fixes are probabilistic
and this is exactly the kind of hard, checkable rule a deterministic
post-check can backstop.
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-09-21 · filed via mint_oi.sh from branch `claude/food-logging-observations-126ab3`

**Update 2026-09-22 (Batch B investigation, branch
`worktree-agent-a8d2441cb81c6553b`):** Recommendation (1) — live snapshot
verification — is now DONE. Confirmed: the snapshot WAS correctly PRO at
generation time. **Both violations are pure prompt drift, not a data bug.**

Incident row: `ai_coach_interactions.id =
f6208401-acae-424b-90d5-fd57268d086f` (2026-09-21 11:57:08 UTC,
`user_message = "hi"`, `user_id = d7a67a37-0b05-4f0a-b13c-388bff3cb59b`) —
this is the exact reply text the OI describes (matches both violations
verbatim, including the closing "You have 10 messages remaining today on
the free tier."). Note: `ai_coach_interactions` has no stored
snapshot/context column (confirmed via `information_schema.columns` — only
`id, user_id, snapshot_id, channel, user_message, ai_response, model_used,
tokens_used, was_helpful, created_at, summarized, tool_calls`), so the raw
snapshot payload itself isn't recoverable after the fact; PRO status was
instead cross-checked against the two live sources that feed it:

- `public.subscriptions`: an `active` `yearly` row for this user
  (`id = 448b08ee-c23d-4770-8104-cf0b5da4bc4c`,
  `start_date: 2026-09-14 17:37:49 UTC`,
  `end_date: 2027-09-14 17:37:49 UTC`) — active and unexpired at message
  time.
- `client_errors`: `op_type = "subscription_state_written"`,
  `error_message = "isPro=true plan=yearly"`,
  `created_at: 2026-09-21 11:56:06 UTC` — **62 seconds before** the "hi"
  request — confirms the LOCAL Hive cache that
  `ai_snapshot_builder.dart`'s `_getSubscriptionState()` (`:1367-1378`,
  reading `SubscriptionService.instance.isPro()` at `:1368`) builds
  `snapshot.subscription` from was already `true` at generation time.

Both the server (Postgres) and client (Hive, via telemetry) sources
independently confirm PRO status was correctly known. The model echoed
`captain_manual.ts:122-124`'s illustrative free-tier example verbatim
despite having the correct PRO signal available — this is Violation 2
settled as pure prompt-adherence drift, matching OI-231's parallel finding
for the rank-address violation from the SAME reply (see that OI's Batch B
update — both violations in this single "hi" reply are now confirmed
prompt drift, not data bugs).

**Word count** (Violation 1): the actual reply is ~190 words by a plain
whitespace count (vs. the OI's original "roughly 230" estimate) — either
way, well over double the `captain_manual.ts:432-433` 100-word cap. No
data-bug angle applies here; it is the same class of length/gating
adherence gap as Violation 2.

**Batch B2 fix plan (not implemented here):** (1) Tighten
`captain_manual.ts:122-124`'s free-tier-cap instruction to be explicitly
conditional ("ONLY if snapshot.subscription.tier !== 'pro'") and move the
illustrative example phrasing further from something a model could echo
verbatim regardless of gating — per this OI's own Recommendation (2). (2)
Add a deterministic server-side post-check in `ai-proxy`/`tool-loop.ts`
that strips or refuses any reply containing free-tier-cap language when
`snapshot.subscription.tier === 'pro'` — per Recommendation (3); this is a
hard, checkable rule that shouldn't rely on prompt adherence alone. (3)
Separately, add a reply-length enforcement backstop (truncate/regenerate)
for the 100-word chat cap, since this is the second confirmed instance of
the model ignoring an explicit hard-rule instruction in the same manual —
worth treating length + subscription-gating as one "deterministic
post-check" work item in Batch B2 rather than two.

## OI-231 — AI coach addressed a promoted user by their OLD rank term (Recruit instead of Sailor) — current_rank_code read directly from Hive, bypassing rank_service's canonical reader

- **Status**: OPEN
- **Blocked on**: none — live verification DONE (Batch B, see update below):
  hypothesis 2 (pure model miss) CONFIRMED, hypothesis 1 (stale data)
  REFUTED. Remaining work is a `captain_manual.ts` prompt-tightening pass
  (Batch B2), not more investigation
- **Verified**: 2026-09-22 (Batch B) — settled via the same reply's own
  internal inconsistency (correct SD1 rank name later in the identical
  output that opened with the SD2 address term) — see update below
- **Identified**: 2026-09-21 · filed via mint_oi.sh from branch `claude/food-logging-observations-126ab3` (see the update at the bottom for batch `oi-batching-strategy-e5e359`'s partial progress)

Founder is confirmed rank SD1 (per this session's earlier investigation) but
was addressed "Recruit" — the term for rank SD2 — in the "hi" reply.

**How rank-address is supposed to work:** `captain_manual.ts:27-28`
instructs the model: "RANK-AWARE ADDRESS (use snapshot.current_rank.code):
SD2 → 'Recruit'" (with the SD1 term "Sailor" listed alongside it,
`captain_manual.ts:214-215`). The model is told to derive the address
directly from `snapshot.current_rank.code`, which `ai_snapshot_builder.dart`
builds via `_getCurrentRankFromLadder()` (`:1384-1398`).

**This OI's own title names a mechanism that was checked and ruled out.**
`_getCurrentRankFromLadder()` (`:1386`) and `_getNextRankFromLadder()`
(`:1402`) both read `profile['current_rank_code']` directly off
`_hive.userBox.get('profile')` rather than calling
`rank_service.dart`'s canonical `getCurrentRank()` (`:217-229`, the reader
named in the `rank_monotonic_current_code` SoT registry entry,
`lib/core/services/CLAUDE.md`) — a real code-hygiene violation of this
repo's "always read through the canonical SoT reader" rule, worth fixing
regardless. **But `getCurrentRank()` itself does the exact same read**
(`profile['current_rank_code'] as String? ?? 'SD2'`, `rank_service.dart:220`)
— identical key, identical default. So the duplicate-reader pattern reads
the SAME value either way; it cannot by itself explain a stale rank shown to
the user, and is not confirmed as this bug's cause.

**Not yet isolated — two remaining hypotheses, not distinguished:**
1. **Stale data.** `profile['current_rank_code']` in Hive genuinely still
   held `'SD2'` at the moment this snapshot was built, even though the app's
   own Profile screen (which also ultimately reads this field) showed SD1 —
   meaning the promotion write (`rank_service.dart:140-174`,
   `evaluateAndPromote`) either hadn't run yet, or ran but didn't reach this
   Hive key in time, for this specific request.
2. **Pure model miss.** The snapshot's `current_rank.code` was already
   correctly `'SD1'` and the model simply didn't use it — echoing "Recruit"
   from conversational habit/training bias rather than reading
   `snapshot.current_rank.code` as instructed.

These have different fixes (a data/sync bug vs a prompt-engineering
tightening) and need to be told apart before proposing one.

**Recommendation**: (1) On a repro, inspect the live snapshot payload
actually sent to the model for that request (or the `ai_coach_interactions`
row's stored context, if captured) to see what `current_rank.code` literally
said — this alone settles hypothesis 1 vs 2. (2) Independently of the root
cause: fix `ai_snapshot_builder.dart:1386` and `:1402` to call
`RankService.instance.getCurrentRank()` instead of duplicating its read —
even though it isn't this bug's cause, it's a live SoT-reader duplication
this repo's own conventions forbid, and duplicated reads are exactly the
pattern that silently drifts later (`feedback_writer_reader_field_drift_recurring.md`).

**Update 2026-09-22 (Batch A, branch `claude/oi-batching-strategy-e5e359`):**
Recommendation (2) DONE — both call sites now route through
`RankService.instance.getCurrentRank()`. As this entry's own text already
anticipated, this does NOT close the OI: the live-verification half
(recommendation 1, hypothesis 1 vs 2) is still unresolved and needs a repro
with live snapshot/interaction inspection, which is investigation-first work
outside a ready-to-fix batch's scope. Stays OPEN, blocked on the same live
verification as before. (Side benefit of the hygiene fix, found while
implementing it: `_getCurrentRankFromLadder()` was ALSO reading a second,
dead Hive key — `current_rank_earned_at`, which nothing writes; the real
writer uses `current_rank_achieved_at`. Fixed as part of the same change;
see OI-230's closure note in `docs/audit/closed_issues.md`.)

**Update 2026-09-22 (Batch B investigation, branch
`worktree-agent-a8d2441cb81c6553b`):** Hypothesis 1 vs 2 is now SETTLED —
**confirmed hypothesis 2 (pure model miss). Hypothesis 1 (stale data) is
REFUTED.**

`ai_coach_interactions` has no stored snapshot/context column (confirmed
via `information_schema.columns` — only `id, user_id, snapshot_id, channel,
user_message, ai_response, model_used, tokens_used, was_helpful,
created_at, summarized, tool_calls`), so the raw snapshot payload sent to
the model for this request is not recoverable directly. The stored
`ai_response` TEXT itself settles the question instead, without needing it.

Incident row: `ai_coach_interactions.id =
f6208401-acae-424b-90d5-fd57268d086f` (2026-09-21 11:57:08 UTC,
`user_message = "hi"`, same founder-test user). The SAME reply:
- Opens: "Recruit, stand by for the brief."
- Later, in the identical reply, states: "Your current rank is Seaman 1st
  Class."

Per `captain_manual.ts:162-163`, "Seaman 1st Class" is SD1's RANK NAME
("Seaman 2nd Class" is SD2's). Per `captain_manual.ts:28-29`, "Recruit" is
SD2's ADDRESS TERM and "Sailor" is SD1's. Both values came from ONE
request/generation. Since the rank NAME stated in the body is objectively
correct for SD1, the underlying `current_rank` data available to the model
WAS correct (SD1) at generation time — this directly refutes hypothesis 1
(a stale `profile['current_rank_code']` still holding `'SD2'`). The model
used the wrong (SD2) address term at the greeting while correctly stating
the SD1 rank name moments later in the SAME output — an internal
self-contradiction only explainable as the model not consistently applying
the rank-aware-address instruction (`captain_manual.ts:27-29`, `:214-215`),
i.e. pure prompt-adherence drift. This is the identical incident and root
cause as OI-229's Violation 2 (also settled prompt drift, see that OI's
Batch B update) — both violations came from this one "hi" reply.

**Batch B2 fix plan (not implemented here):** (1) Tighten
`captain_manual.ts:27-29`/`:214-215`'s rank-aware-address instruction to
explicitly require internal consistency within a single reply — e.g. "if
you state the rank NAME anywhere in this reply, the greeting ADDRESS TERM
must match the same rank" — since the failure mode here is specifically
the model using two different rank vocabularies in one output, not simply
picking a wrong rank. (2) Consider a deterministic post-check
cross-referencing the address term actually used against
`snapshot.current_rank.code` server-side, similar to OI-229's proposed
subscription-gating backstop — both are the same class of "hard, checkable
rule the model drifted on despite correct underlying data."

## OI-233 — user_daily_snapshots' 4 cron/client writers are not atomic against each other — residual race left open by the d8a2f6 merge-safe fix

- **Status**: OPEN
- **Blocked on**: none — scope and fix shape are already known, just not
  proportionate to bundle into the fix that surfaced it
- **Verified**: 2026-09-21 — explicitly scoped out in
  `docs/diagnoses/2026-09-21-morning-alert-snapshot-clobber-d8a2f6.md`'s own
  `impact_analysis`, filed here per that doc's own note ("worth its own OI
  if the founder wants the race closed too")
- **Identified**: 2026-09-21 · filed via mint_oi.sh from branch `claude/food-logging-observations-126ab3`

`docs/diagnoses/2026-09-21-morning-alert-snapshot-clobber-d8a2f6.md` fixed
`daily-snapshot/index.ts`'s blind wholesale-replace upsert into
`user_daily_snapshots.snapshot_json` — it now reads the existing row,
merges via `mergeSnapshotJson` (`_shared/snapshot_merge.ts`), and upserts
the merged result. This makes the CLIENT writer safe against a cron having
written earlier.

**What it does NOT do:** make the 4 writers (`daily-snapshot`,
`morning-alert`, `rolling-context`, `future-prediction`)
atomic against EACH OTHER. Each still does its own application-level
read-modify-write (SELECT, merge in application code, then UPSERT) — so two
of them racing the exact same row at the exact same instant could still
lose an update to each other: both read the same pre-race row, both merge
their own key in locally, and whichever UPSERT lands second overwrites the
first's change (the first's key survives only if the second writer's merge
happened to include it too, which it won't for a key it doesn't own).

This is a narrower, lower-probability window than the bug d8a2f6 fixed (that
one was a GUARANTEED clobber on every client sync after any cron write, not
a race requiring near-simultaneous writes) — which is why d8a2f6 deliberately
did not bundle this fix in: the diagnose-doc's own `impact_analysis` names
the proportionate fix (a Postgres RPC doing an atomic `snapshot_json ||
$delta`, the same approach `e4a1b7`/OI-98's final fix used for
`notification_preferences`) but notes it requires a migration touching a
table 4 live Edge Functions read/write — disproportionate to the actual
reported symptom, which the read-modify-write fix already closes completely.

**Recommendation**: if the founder wants this residual race closed too,
follow `e4a1b7`/OI-98's precedent: a SECURITY DEFINER (or INVOKER, per that
migration's own later correction) Postgres RPC that does the merge
atomically inside a single statement (`snapshot_json = snapshot_json ||
$delta`), called by all 4 writers instead of each doing its own
SELECT-then-UPSERT. Needs its own migration + live verification pass per
this repo's migration protocol, not a quick follow-on to d8a2f6.

## OI-236 — 12 of 14 Supabase advisor-flagged unused indexes (idx_scan=0) left unreviewed — idx_users_email_lower and idx_subscriptions_razorpay_payment_id are auth/payment-adjacent, may be low-frequency not dead

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-09-21 · filed via mint_oi.sh from branch `claude/next-aab-decision-d1227b`

## OI-239 — Acknowledging an alert re-arms its dedup window instead of waiting out the original interval — a systemic property shared by all 6 alert_* cron jobs

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-09-22 · filed via mint_oi.sh from branch `claude/strange-merkle-c2d0b9`

Surfaced while fixing migration 140's `alert_cron_failures` stuck-window bug
(`docs/diagnoses/2026-09-21-hermes-pass-migration-138-139-fixes-h1a2b3.md`): every `alert_*` cron
job (`alert_cron_failures`, `alert_client_errors_spike`, `alert_cron_silence`,
`alert_cron_function_dead`, `alert_edge_function_health`, and any future sibling following the
same convention) dedups on `NOT EXISTS (SELECT 1 FROM public.alerts WHERE source = '<job>' AND
acknowledged = false AND detected_at > now() - interval '<window>')`. Acknowledging the alert
(the founder's own normal triage action) sets `acknowledged = true`, which makes that
`NOT EXISTS` check true again on the VERY NEXT cron tick (as soon as 15 minutes later) rather
than waiting out the original dedup window from `detected_at`. So the founder's own act of
reading and dismissing a page can cause a near-immediate re-page for the same underlying,
still-ongoing condition — the opposite of what acknowledging is supposed to signal. Not unique to
`alert_cron_failures`; every job sharing this INSERT-with-`NOT EXISTS`-dedup idiom has the same
property.

**Fix direction:** either dedup on `detected_at` alone regardless of `acknowledged` (so
acknowledging never shortens the window), or add a separate `snoozed_until` concept distinct
from `acknowledged` so triage and re-page timing are decoupled. Needs a design decision, not a
one-line fix, since it touches the shared convention all 6 jobs rely on — a design change here
should update all 6 in the same batch, not just the one that surfaced it.

## OI-240 — _getNextRankFromLadder's remaining/binding_constraint is inaccurate for 3 of 4 constraint types: officer/MCPO completionRateMinimum gate not modeled at all, deployments 'current' hardcoded 0 (intentional, matches RankService)

- **Status**: OPEN
- **Blocked on**: none — bounded work, but a genuinely different/larger unit than OI-230's fix (new requirement type + a fundamentally different, adherence-dependent ETA semantic)
- **Verified**: 2026-09-22 — every claim below re-read live this session (`kRankGates` full literal, `rank_service.dart:439-444`)
- **Identified**: 2026-09-22 · surfaced while fixing OI-230 (`ai_snapshot_builder.dart` `_getNextRankFromLadder`/`_getEtaNextPromotion`) · filed via mint_oi.sh from branch `claude/oi-batching-strategy-e5e359`

Found while making OI-230's ETA fix binding-constraint-aware: the `remaining`
map `_getNextRankFromLadder()` (`lib/features/ai_coach/services/ai_snapshot_builder.dart:1400-1465`)
computes for the AI snapshot is accurate for exactly ONE of the four
constraint types it can select as `binding_constraint`, and the OI-230 fix
had to work around the other three rather than trust them:

**1. Officer/MCPO ranks (`completionRateMinimum` gate) — not modeled at all.**
`kRankGates` (`lib/core/services/rank_ladder_data.dart:196-249`) gates MCPO,
SubLt, Lt, LtCdr, Cdr and Capt primarily by `completionRateMinimum` +
`completionRateWindowWeeks`. `_getNextRankFromLadder`'s `reqs` map
(`:1419-1431`) never reads either field — only `totalWorkoutsAtLeast`,
`streakAtLeast`, `minWeeksSinceSignup`, `deploymentsCompleteAtLeast`. For
these ranks, `binding_constraint` can only ever resolve to `'weeks'` (the
only other requirement most of them carry), even when completion rate is
the REAL blocker — a user could be weeks-eligible and still nowhere near
promotion, with the snapshot claiming weeks is the only gap. OI-230's fix
guards against this specific case (any rank with `completionRateMinimum`
set gets an honest "cannot estimate" ETA regardless of what
`binding_constraint` says), but the `next_rank.remaining`/`binding_constraint`
FIELDS THEMSELVES — read directly by the model, separate from
`eta_next_promotion` — are still silently wrong for these ranks.

**2. `deployments` — `current` hardcoded 0 (NOT fixed by OI-230, and correctly so).**
The `reqs.forEach` loop (`:1437-1456`) never computes `current` for the
`'deployments'` key — it stays 0 regardless of the user's actual deployment
count, so `remaining['deployments']` always shows the FULL requirement.
This is left as-is deliberately: `RankService.getNextRank()`
(`rank_service.dart:439-444`) documents the identical tradeoff for its own,
separate implementation — an accurate deployments-complete count requires a
network call (counting `rank_promotions` rows with
`trigger_type='deployment_complete'`), which a synchronous snapshot-builder
call can't cheaply do, and the comment there explicitly notes staying at 0
avoids flipping the PO/CPO gate prematurely on a stale/wrong signal. Worth
fixing PROPERLY (e.g. a cached/synced local count, or accepting the network
call) but not as a quick mechanical add — same shape of work as item 1.

**3. `streak_days` — FIXED by OI-230's batch, noted here for completeness.**
Same missing-`current` pattern as `deployments`, but `WorkoutRepository.currentStreak()`
is a cheap, synchronous, already-used-in-this-file local reader (no network
call needed) — fixed directly as part of OI-230's fix rather than filed
here. See OI-230's closure note.

**4. `workouts` — dead by construction, not a modeling gap.** No `kRankGate`
entry ever sets `totalWorkoutsAtLeast` (F18, `rank_service.dart:18-19`), so
this key never enters `reqs` at all. Not a bug to fix — see OI-230.

**Why filed separately rather than fixed alongside OI-230:** item 1 needs a
NEW requirement type (`completion_rate`) threaded through `reqs`/`remaining`/
`binding_constraint`, PLUS a materially different ETA semantic for it — you
cannot estimate "N days until your completion rate is 80%" from a count the
way you can for streak/weeks/workouts, since it depends on the user's own
future adherence over a rolling window, not a monotonic count ticking down.
Item 2 needs either new sync plumbing or an accepted network call inside a
snapshot builder that is otherwise entirely synchronous/local. Both are
genuinely larger, riskier units of work than OI-230's binding-constraint
generalization — bundling them would have meant either a much bigger,
harder-to-review diff, or shipping OI-230's real fix later than necessary.

**Recommendation**: (1) For officer/MCPO ranks, thread `completionRateMinimum`/
`completionRateWindowWeeks` into `reqs` as a `'completion_rate'` requirement
type, with its `remaining` value expressed as a rate GAP (e.g. `0.80 -
actualRate`) rather than a count, and design an ETA response that's honest
about being adherence-dependent (likely still "cannot estimate a date," but
at least surfacing the current rate + target so the coach can reference
concrete progress). (2) For deployments, evaluate whether a client-side
cached count (synced periodically, accepting some staleness) is safer than
either the current always-0 or a live network call on every snapshot build.

## OI-241 — Cross-worktree concurrency: no lock prevents multiple sessions running full flutter test simultaneously, causing 3x+ slowdowns

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-09-22 · filed via mint_oi.sh from branch `claude/next-aab-decision-d1227b`

Investigated during this session after the founder asked why a routine commit was taking over an
hour: comparing `Get-Process`/`Get-CimInstance` CPU-time deltas across the machine's active Claude
Code worktrees showed genuine, growing CPU usage in OTHER sessions' `dart`/`flutter test`
processes running concurrently — one command line explicitly referenced a different worktree
(`supabase-outage-check-e79200`). `scripts/_git_lock.sh`'s mutex is keyed on
`$(git rev-parse --git-dir)/.safe_git_op.lock`, which for a linked worktree resolves to that
worktree's own private `.git/worktrees/<name>/` admin directory — structurally per-worktree, so it
cannot and does not prevent two DIFFERENT worktrees from running the full CPU-bound gate loop
(`flutter analyze` + `flutter test`) at the same time. On this 16-core machine with 3 sessions'
worth of contention, a normally ~2-minute `safe_commit.sh`/`safe_push.sh` run measured well over an
hour.

**Fix direction:** a cross-worktree lock (e.g. keyed on the shared `.git/` common dir rather than
the per-worktree admin dir) that limits how many `safe_commit.sh`/`safe_push.sh`/pre-push gate
loops run concurrently across ALL worktrees sharing one repo — the founder's own suggestion was
"at most one or two pushes at a time." Needs its own design pass (queueing vs. hard refusal,
timeout/staleness handling matching `_git_lock.sh`'s existing "no automatic reclaim" philosophy)
before implementation — not a one-line change, since it changes the concurrency model for every
session working in this repo simultaneously.

## OI-244 — Confirm-link tap left auth.one_time_tokens unconsumed — unexplained low email confirmation completion rate

- **Status**: OPEN — both web-path root causes now found + fixed, pending deploy; Android App Links piece still genuinely open
- **Blocked on**: (1) Vercel deploy authorization for BOTH f92d17 and 42a98d (2) founder Play Console check (Android App Links, unaffected by either code fix)
- **Verified**: 2026-09-23 — reproduced live on 2 real devices (see f92d17), then reproduced a SECOND, distinct failure live twice more post-deploy (see 42a98d)
- **Identified**: 2026-09-23 · filed via mint_oi.sh from branch `claude/oi-242-flaky-test-filing`

Founder forwarded a screenshot of `sumitk142003@gmail.com` hitting
"Email not confirmed" on sign-in, and reported having observed Sumit tap
the confirmation link and be shown what looked like a success/confirmed
state. Live SQL against `auth.users` (project `dedsavbjuwgarrhphgnl`)
confirmed `email_confirmed_at` is genuinely NULL, and `auth.one_time_tokens`
still holds the ORIGINAL, unconsumed `confirmation_token` row for this user
— a successful `verifyOTP` deletes/consumes that row, so whatever was shown
on screen, the confirmation call had not actually succeeded against
Supabase. `client_errors` telemetry has zero rows for this user's confirm
attempt (no success AND no failure event), so `AuthNotifier.confirmEmail`
was never observed completing either way.

Widening the query: of the last 9 real external signups (10-day window)
that ever had a confirmation email sent, only 1 (`chintamani78987@gmail.com`,
15 min) ever completed confirmation via email. 6 never confirmed at all,
some over a week old. No hour in the sample exceeded 2 signups (rules out
built-in-mailer burst rate limiting). Founder confirmed custom SMTP (Brevo)
is already configured, ruling out this repo's own documented "no custom
SMTP" cause (`lib/features/auth/CLAUDE.md`'s pitfall table) as the
explanation.

**Candidate causes, not yet distinguished — `auth.audit_log_entries` is
empty project-wide (0 rows), so there is no server-side trail to tell
these apart:**
1. Android App Link auto-verification failing open to a browser instead of
   handing control to the app (`autoVerify` intent-filter / `assetlinks.json`
   — see the existing `web_confirm_link_routing` class, diagnose 9c4e1a,
   which covers the WEB-side redirect once reached, but not why the call
   would fail to complete even there).
2. The founder glimpsing `ConfirmEmailScreen`'s loading state
   ("Confirming your account...") and reading the "CONFIRM ACCOUNT" header
   as a completed confirmation rather than an in-progress one.
3. A second signup/resend attempt invalidating the original link's token
   before it was tapped.

**UPDATE 2026-09-23 — root cause #1 (of two) found and fixed in code, not
yet deployed.** Reproduced live with the founder: signed up a fresh account
(avyaanshfit@gmail.com), tapped the real confirmation email link on an
iPhone (Safari) AND on the Android device with the app installed. BOTH
landed on `ConfirmEmailScreen`'s "This confirmation link is missing its
token" error — including on Android, where the tap opened a browser
instead of the app (App Links did not claim it — see candidate #1 below,
still unresolved). Isolated via direct `curl -D-` against the LIVE
production deployment: `vercel.json`'s `/confirm` redirect issues
`Location: /?token_hash=X&type=signup#/confirm` — the forwarded query lands
BEFORE the `#`, not inside it, so it's invisible to GoRouter's
HashUrlStrategy on every request, unconditionally, regardless of device.
This is the direct, concrete explanation for the 6-of-9 non-confirmation
finding above. Full writeup + fix:
`docs/diagnoses/2026-09-23-confirm-link-token-hash-lost-in-vercel-redirect-f92d17.md`.
Fix is a client-side `ConfirmLinkDetector` (mirrors the existing
`PasswordRecoveryDetector` pattern) — written, mutation-proven,
**NOT YET DEPLOYED** (needs explicit founder go-ahead for the Vercel prod
deploy per CLAUDE.md §4.3).

Candidate #1 above (Android App Links not claiming the URL) is now
CONFIRMED as real and STILL UNRESOLVED — reproduced on Android with the app
installed, link opened a browser. `AndroidManifest.xml`'s intent-filter and
`web/.well-known/assetlinks.json` (live-verified served correctly, 200,
correct fingerprints) both look correctly configured; likely explanation is
Google Play App Signing (this app ships via Play Console internal testing —
`memory/project_launch_blockers_1_inflight.md`) re-signing the APK with a
certificate not present in `assetlinks.json`'s two listed fingerprints —
**needs the founder to check Play Console → Setup → App integrity → App
signing key certificate → SHA-256** against `assetlinks.json`; not
checkable from this session. Candidates #2/#3 are superseded — the web
path failing unconditionally for everyone is sufficient explanation on its
own, so there's no need to separately adjudicate the founder's brief
glimpse or a resend-invalidation race.

A self-service "resend confirmation email" affordance shipped separately
(diagnose f6c2a9) as a mitigation regardless of this root cause — genuinely
useful once (1) is deployed, since a resent link would then actually work.

**UPDATE 2026-09-23 — root cause #2 (of two) found and fixed in code, not
yet deployed.** f92d17's fix went live; the founder immediately
re-tested by tapping a fresh, real confirmation email link — and hit a
DIFFERENT error ("This confirmation link is invalid or has expired."),
reproduced identically a second time from a fresh incognito window
(ruling out stale-cache/service-worker theories). Live `auth_logs` queries
across both reproductions showed the same account's `/resend` calls
succeeding (200) from the founder's device while **zero `/verify` requests
ever reached Supabase's Auth server** in either window — proving the
failure was generated client-side, without the link ever actually being
checked. Root cause: `AuthNotifier.confirmEmail` never called
`ensureSupabaseReady()` before touching Supabase, unlike its sibling
methods (`signInWithEmail`/`checkEmailRegistered`), which have used that
guard since 2026-04-04 — `confirmEmail` was written 2026-09-16, five months
later, and simply never got the same guard. `/confirm` is a top-level route
exempted from `_authRedirect` and NOT nested under `/splash` — the only
place `Supabase.initialize()` runs — so a cold tap on a confirmation link
(the normal case for a real user, not an edge case) races an uninitialized
`Supabase.instance`, whose not-ready guard is a bare `assert()` stripped in
release builds; the underlying `late SupabaseClient client` field then
throws `LateInitializationError`, landing in the generic catch-all and
showing "invalid or has expired" before any network request is attempted.
Full writeup + fix:
`docs/diagnoses/2026-09-23-confirm-email-supabase-not-ready-race-42a98d.md`.
Fix is one guarded line reusing the existing `ensureSupabaseReady()` helper
— written, mutation-proven (the mutated test reproduced the exact live
error string), **NOT YET DEPLOYED**.

Between f92d17 and 42a98d, both identified causes of confirmation calls
silently failing on the WEB path are now fixed in code. Once both are
deployed, the web fallback path (which is what any Android tap ALSO lands
on for as long as App Links fails to claim the URL — see below) should
work end-to-end for every real user, not just the founder's test accounts.
OI-244 stays OPEN because the Android App Links sub-issue is independent
of both fixes and still requires the founder's own Play Console check —
not something resolvable from this session.

## OI-247 — db_maintenance_nightly (jobid 41) fails every run: VACUUM cannot run inside a transaction block

- **Status**: OPEN
- **Blocked on**: the first nightly run after the fix (2026-09-27 03:30/03:40/03:43 UTC) — closes only on observed `succeeded`, never on the apply.
- **Verified**: 2026-09-26 — FIX APPLIED: migration 144 (`ops-alerting-batch-b`, diagnose `d6b2f9`) live at 20260926065733; `cron.job` 41 now holds the 4 cleanups and no VACUUM, new single-statement jobs 44 `jrd_vacuum_daily` (03:40) / 45 `client_errors_vacuum_daily` (03:43). Pending: the next runs' `cron.job_run_details` status.
  PRIOR (kept verbatim): 2026-09-26 — LIVE `cron.job_run_details`: jobid 41 `db_maintenance_nightly` failed every run 2026-09-22 → 09-26 with `VACUUM cannot run inside a transaction block` (pg_cron wraps a multi-statement command in one transaction).
- **Identified**: 2026-09-26 · filed via mint_oi.sh from branch `ci-green-batch-a` (backlog triage)

Fix shape: split the VACUUM into its own single-statement job. Also motivates OI-178 (SQL-job failures raise no alert).

## OI-248 — client_errors_spike trips on one device's offline telemetry-queue replay (alert counts rows, not users)

- **Status**: OPEN
- **Blocked on**: none — scheduled: batch B.
- **Verified**: 2026-09-26 — LIVE: the spike rows came from ONE device replaying its offline telemetry queue on reconnect; the alert threshold counts rows, not distinct users, so one device's backlog reads as an incident.
- **Identified**: 2026-09-26 · filed via mint_oi.sh from branch `ci-green-batch-a` (backlog triage)

Fix shape: count distinct users and/or exclude network-class errors; client side, classify offline errors before they are queued.

## OI-249 — 45 s restore-op timeouts on tiny tables on builds +45 to +47

- **Status**: OPEN
- **Blocked on**: none — P2, unscheduled.
- **Verified**: 2026-09-26 — LIVE client telemetry: restore ops on tiny tables hit the 45 s timeout on builds +45 to +47. Cause not yet investigated.
- **Identified**: 2026-09-26 · filed via mint_oi.sh from branch `ci-green-batch-a` (backlog triage)

Tables are small, so the timeout is not payload size; suspect connection/auth warm-up or serialised awaits.

## OI-250 — pg_cron self/correlated silence has no out-of-band watcher (146 cannot see itself or a whole-scheduler stop; cron.log_run dependency)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-09-26 · filed via mint_oi.sh from branch `ops-alerting-b2a`
- **Problem**: OI-178's two alerts (145 `alert_sql_job_failures`, 146
  `alert_cron_job_silent`) both run INSIDE pg_cron. They cover each other only
  partly: 146 sees 145's job go silent, and 145 sees 146's job fail. Nothing
  sees 146 itself go silent, and nothing sees the case where pg_cron stops
  launching jobs at all (scheduler down, DB saturated as on 2026-09-21 e8b4a1,
  or all jobs stop together). Both alerts also read `cron.job_run_details`,
  which is written only while `cron.log_run = on`, a postmaster-context GUC.
  If it is ever switched off, 145 goes blind, and 146 pages every job, then
  re-pages every 23 h and again at the next :33 after each acknowledgement.
- **Fix shape**: a heartbeat checked from OUTSIDE pg_cron. For example, the
  SessionStart alert hook or an external uptime check reads
  `max(cron.job_run_details.start_time)` plus `cron.log_run` and complains if
  either is stale or wrong.
- **Class**: absence of a row reads as health (same family as OI-178, OI-179).
- **Source**: diagnose `f7a3d2` residual (2); 146 header residuals.

## OI-251 — Retention/vacuum effect is unobserved: return_message '1 row' hides DELETE counts; no retention/disk threshold in alerts/_thresholds.yaml

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-09-26 · filed via mint_oi.sh from branch `ops-alerting-b2a`
- **Problem**: the retention jobs (`db_maintenance_nightly` after 144 B1,
  `cleanup_cron_job_run_details`, and the others) report
  `return_message = '1 row'` whatever they deleted, because the command is one
  SELECT that wraps the DELETEs. So a job that deletes nothing, or everything,
  looks identical. 145 catches a retention job that FAILS, and 146 one that
  stops being LAUNCHED. Nothing catches one that runs "successfully" and deletes
  nothing (the 141→144 shape, where retention was dead for weeks). There is also
  no table-size or disk threshold in `alerts/_thresholds.yaml`.
- **Fix shape**: have each retention job return or log its per-table deleted
  counts (for example into `cron_call_log` or a `retention_runs` table), and
  add a threshold entry that alerts on zero deletions over N days where rows
  older than the retention window exist, plus a table-size growth alert.
- **Source**: OI-178's third aggravation; diagnose `f7a3d2` residual (4) and
  `b4c8e2`.

## OI-252 — Workout templates: one stable identity (delete/rename propagation, unit 2a)

- **Status**: OPEN
- **Blocked on**: founder on-device verification only. Everything else this entry previously
  listed as blocking (B-pass self-review, the merge to `main`) is done — see Verified below. This
  field went stale the same way OI-258's did (board not re-read after the work that closed it);
  corrected 2026-09-29 rather than left for a future session to re-discover.
- **Verified**: 2026-09-28 (superseding the 2026-09-27 note below) — merged to `main` in two
  waves (`82844bfd`, `43b89035`, final `d8832af8`), both self-triggered B-pass reviews on the
  reconciliation merges accepted (`docs/reviews/merge-reconciliation-82844bfd-review.md`: 3
  findings, 2 fixed + 1 false_alarm; `merge-reconciliation-43b89035-review.md`: 0 findings).
  Migration 145 confirmed live via `list_migrations` + `backups/applied_migrations.json`
  (`20260927011446`); migration 146 (same-unit B-pass Finding 1 fix, BEFORE INSERT OR UPDATE)
  also live (`20260927045029`). `restore-user-snapshot` (v7) and `workout-window-closing` (v15)
  confirmed deployed via `list_edge_functions` (`updated_at` matching the local payload-backup
  timestamps) AND a live `get_edge_function` source fetch matching the committed code
  byte-for-byte at the OI-252 markers. Full local suite green (6589 tests) at push time.
  PRIOR (2026-09-27, kept for record): implementation complete and gate-green: client restore
  rework across all three template_id-carrying restore paths, migration 145 applied live to
  dedsavbjuwgarrhphgnl (pg_trigger + information_schema.columns confirmed),
  `restore-user-snapshot` (v7) and `workout-window-closing` (v15) deployed and Deno-tested
  pre-deploy, `backups/applied_migrations.json` + `backups/live_schema_columns.json` updated,
  full `sh scripts/pre-commit.sh` reports OK. 10 new behavioral tests, mutation-proven on 3 legs.
  Diagnose-doc `docs/diagnoses/2026-09-27-deleted-workout-template-resurrects-via-restore-f4a8c2.md`.
- **Identified**: 2026-09-26 · filed via mint_oi.sh from branch `template-stable-identity`

Fix shape: migration 145 (add `deleted_at`, keep `UNIQUE(user_id,name)`, BEFORE UPDATE trigger renames on delete-transition + no-ops any write to an already-deleted row) + `restore-user-snapshot`/`workout-window-closing` EF updates + client rework of template create/push/restore/delete across `sync_workout.dart`, `template_service.dart`, `train_provider.dart`, `workout_write_service.dart`, plus a one-time legacy-key migrator. Saved meals (unit 2b, `reuse-audit-fixes` batch) reuse whatever this proves. Full design + 3 converged review rounds: `docs/superpowers/plans/2026-09-26-template-stable-identity.md`.

## OI-253 — PendingTemplateDeletes queued delete lost on logout/offline sign-out before it drains

- **Status**: OPEN
- **Blocked on**: a durable, cross-session delete queue design (own-scope unit, not part of OI-252)
- **Verified**: never
- **Identified**: 2026-09-27 · filed via mint_oi.sh from branch `template-stable-identity`

Symptom: `PendingTemplateDeletes` (`lib/core/services/pending_template_deletes.dart`) lives in
`userBox`, which is cleared on logout. A template deleted locally but not yet drained to a cloud
tombstone (offline, or the app closed/signed out before the next sync tick) loses its queued
delete entry — the local Hive row is already gone (deleted eagerly in
`WorkoutWriteService.deleteTemplate`), but the cloud row survives untouched and can resurrect on
a later restore, same class of bug OI-252 fixes for the identity-collision case. Fix shape
(not designed): either persist the queue somewhere that survives logout (a small dedicated table
keyed by user id, drained on next login for that user) or drain synchronously/best-effort on
sign-out before `userBox` clears. Surfaced during OI-252's B-pass (finding 7,
`docs/reviews/template-stable-identity-bpass.md`); documented as a known limit in
`pending_template_deletes.dart`'s class doc and the OI-252 diagnose-doc's `cross_account_guard`
field rather than fixed in that batch (narrow, pre-existing gap; not a regression from OI-252's
change, and no evidence it's hit in production yet).

Added 2026-11-12 (OI-479, diagnose 5970aa): a second instance of the class. The AI Coach "Clear conversation" marker
`userBox['coach_chat_cleared_at']` is pushed best-effort (on clear, on every `_syncUserPreferences`, and for 2 s first
in `AuthNotifier._teardown` before `clearAllData`). A clear made OFFLINE and followed by a sign-out before reconnecting
is still lost with the wiped `userBox`, and the next sign-in restores the old thread. The durable cross-session queue
this entry needs would cover it.

## OI-256 — Profile field-level conflict resolution: per-field merge instead of whole-object overwrite (user_profile sync)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-09-27 · filed via mint_oi.sh from branch `single-owner-a2b`
- **Problem**: `_syncUserProfile` (`sync_profile.dart:226-229`) pushes the user's
  WHOLE Hive `user_profile` record to the cloud on every save, from FOUR call
  sites (`profile_write_service.dart:125`, `auth_session_bootstrapper.dart:685,807`,
  `restoring_screen.dart:584`, `induction_service.dart:121,221`). This is a blind
  whole-object overwrite with no per-field timestamp or version, so two writers
  touching the SAME record — two devices editing offline, a background job, a
  restore racing a live edit — can silently clobber each other with no conflict
  detection at all. Found while designing a2b-2 (coach chat extraction writing
  `diet_preference`/`lifestyle_activity`/`injuries`), but the bug is NOT specific
  to that feature — it already existed for plain two-device editing before any AI
  wrote to this table, and will recur for every future writer to `user_profile`
  (a2b-2 is being shipped on a narrower field-specific lock instead of waiting on
  this, per founder decision 2026-09-27).
- **Fix shape**: per-field (or per-row) timestamp/version metadata on
  `user_profile`, and a merge RPC (mirroring migration 123's
  `merge_notification_preferences` — `INSERT ... ON CONFLICT DO UPDATE` keyed on
  `auth.uid()`) that only touches fields that actually changed, instead of the
  current blind whole-object push. This is a genuine architecture change to core
  profile sync (bigger blast radius than any single feature), not a small patch —
  scope it as its own dedicated unit with its own ×2 plan review, not bundled into
  a feature batch.
- **Source**: found during a2b-2 design (single-owner batch, 2026-09-27); the
  underlying whole-object-overwrite pattern is `sync_profile.dart`'s existing,
  pre-AI design, not something a2b-2 introduced.

## OI-259 — check_plan_review_record_exists.dart cannot parse hand-authored reconciliation-merge subjects

- **Status**: OPEN
- **Blocked on**: none (false-positive class, not a missing-review class — see Impact)
- **Verified**: 2026-09-28 — confirmed live on GitHub Actions, both failing commits, both
  underlying plan-review records
- **Identified**: 2026-09-28 · filed via mint_oi.sh from branch `oi-reconciliation-merge-gap`,
  found while verifying CI for an unrelated push (`gate14-migration-collision`)

Symptom: CI run 36339457678 (push of commit `d8832af8` to `main`, 2026-09-27T18:07) FAILED its
"Plan-review record (>=account merge-to-main)" job with:
```
[plan-review-record] FAIL: 43b89035: could not recover merged branch from subject: 'Merge origin/main (ops-alerting-b2a2b) into local main -- second reconciliation, OI-254 client-side fix landed concurrently' (expected "Merge branch 'X'" or "Merge pull request #N from owner/X").
[plan-review-record] FAIL: 82844bfd: could not recover merged branch from subject: 'Merge origin/main (ops-alerting-b2a2a) into local main -- reconciles after template-stable-identity merge' (expected "Merge branch 'X'" or "Merge pull request #N from owner/X").
```
Both commits are hand-authored **reconciliation merges** — `git merge origin/main` run from local
`main` with a custom `-m` message, to fold in commits another concurrent session had pushed to
`origin/main` while this session's `main` had diverged (the exact §4.13/multi-session shape this
repo runs under routinely). `classifyMergeSubject()`'s three recognized shapes
(`scripts/plan_review_record_lib.dart:61,87,92`) all expect a GIT-GENERATED subject —
`Merge branch 'X'`, `Merge branch 'X' of <url>`, or `Merge pull request #N from owner/X` — none of
which match a hand-written "Merge origin/main (X) into local main -- ..." subject, so both fall
through to `MergeSubjectKind.unrecognized` and hard-fail, even though the diff range for each
merge IS correctly classified >= account tier (the gate reaches the parse step at all only after
that check passes).

Impact, checked rather than assumed: **this is a false positive, not a missing review** — both
merged branches, `ops-alerting-b2a2a` and `ops-alerting-b2a2b`, have real, converged plan-review
records (`docs/plan-reviews/ops-alerting-b2a2a.md`: `review_rounds: 3`, `verdict: converged`,
`bpass: accepted`; `docs/plan-reviews/ops-alerting-b2a2b.md`: `review_rounds: 2`,
`verdict: converged`, `bpass: accepted`) — the gate simply cannot recover either branch NAME from
the reconciliation commit's custom subject to go look for them. The existing
`MergeSubjectKind.remoteSyncMerge` case (`check_plan_review_record_exists.dart:606`) already
special-cases exactly this shape for the OTHER direction — "a `git pull` on main with divergent
local history" — but only when `ms.branch == 'main'` (i.e., the STANDARD git-generated
"Merge branch 'main' of <url>" subject from pulling main-into-main); a reconciliation merge that
NAMES the *other* branch it was folding in (as both of these do, in parentheses) does not match
that regex either, so it falls through past the exemption into `unrecognized`.

Practical consequence, checked: because CI evaluates only the PUSHED RANGE (`PUSH_BEFORE..HEAD`)
on each push, a subsequent clean push (this OI's own filing branch, and the preceding
`gate14-migration-collision` push, `70895e15`) does NOT re-encounter these two already-landed
commits and passes independently — so `main`'s LATEST push is not blocked by this. The residue is
narrower but real: (1) that specific historical CI run (`36339457678`) sits permanently red in
Actions history for a review that in fact happened; (2) the NEXT reconciliation merge with a
similarly-shaped hand-written subject will hard-fail its own push's CI the same way, and — unlike
this instance — a future reconciliation might not have every merged branch's plan-review record
already sitting on disk to fall back on if someone tries to work around it by hand.

Fix shape (not designed): widen `classifyMergeSubject()` with a new pattern recognizing
"Merge origin/main ([branch]) into local main" (and close variants of the reconciliation-merge
phrasing this repo's own sessions have now used at least twice) as a `remoteSyncMerge`-like kind
that extracts `[branch]` as the branch to look up, rather than requiring `ms.branch == 'main'`.
Needs care: the extracted name must still go through the same `recordSlug()` normalisation and
Dependabot/foreign-PR checks as `branchMerge`, since a hand-written subject is exactly the kind of
free-text a malicious or careless commit could use to smuggle an arbitrary string past the "branch
merge" trust model this gate is built on (see the gate's own `foreignPullRequest` handling for the
threat model it already defends against).
- **Class**: a keystone gate's merge-subject classifier enumerates GIT-GENERATED subject shapes
  only, and a legitimate, repo-sanctioned hand-authored merge shape (reconciling a diverged `main`
  across concurrent sessions, §4.13) falls outside all of them — the same "enumerated allowlist
  meets a real but unanticipated shape" class as `check_hive_first_pattern.dart`'s alias-set gap
  and `mint_oi.sh`'s original three-shape-only design, just for merge subjects instead of function
  calls or OI reservations.
- **Source**: GitHub Actions run 36339457678 (job 108676553930), discovered while confirming CI
  green for the unrelated `gate14-migration-collision` push (diagnose `d5f1b8`).

## OI-261 — displaced_<date> swap backups are local-only: never in plan_json or any cloud table, so swap-back on a new device silently loses the displaced template link

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-09-28 — `git grep displaced -- lib/core/services/sync/` returns nothing
- **Identified**: 2026-09-28 · filed via mint_oi.sh from branch `day-swapper-sync-load`

Symptom: `displaced_<date>` is the backup `TemplateService.assignTemplateToDate` writes when a
template is assigned over a date that already held a workout, so removing the template later
brings that workout back. It has existed since 2026-04-10 (`708d2910`) and has only ever lived in
local Hive. `git grep -n displaced -- lib/core/services/sync/` finds nothing, no cloud table or
column holds it, and `_syncWorkoutPlan`'s bundle loop collects `schedule_` keys only. On a new
device or a reinstall, the template day restores through `plan_json`, but its backup does not, so
removing the template there brings back nothing. No error is shown. The day-swapper batch
(spec §5.1 row 4, §5.5) made the backup TRAVEL with the template when a day is swapped, which
makes the backup matter more, but did not create the local-only gap.
- **Class**: restore-completeness. A Hive key that carries user-meaningful state but belongs to
  no sync domain, the same class as the historical `_restoreXxx` gaps in
  `test/sync/restore_completeness_test.dart`.
- **Fix shape (not designed)**: carry `displaced_<date>` inside the `plan_json` bundle next to its
  `schedule_<date>` row (the only schedule vehicle that round-trips content), with the same L1/L3
  merge rules as the row it belongs to; or fold it into the row itself as a nested field so it can
  never be separated from it. Either way it needs a restore test in
  `restore_completeness_test.dart`.
- **Source**: Hermes E-pass, day-swapper-sync-load, findings h2F2 and h4F2
  (`docs/audit/2026-09-28-hermes-day-swapper-sync-load.md`).

## OI-262 — check_sot_registry_parity only checks N-M line_ranges: bare :NNNN citations and (push)/(pull)-suffixed ranges are never validated, and a wide range passes while pointing at the wrong span

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-09-28 — measured against the gate's own regexes (below)
- **Identified**: 2026-09-28 · filed via mint_oi.sh from branch `day-swapper-sync-load`

Symptom, measured 2026-09-28 against `scripts/check_sot_registry_parity.dart`:
1. **Single-number ranges are never parsed.** The block regex at `:141` requires
   `line_range:\s*(\d+)-(\d+)`, so a `line_range: 137` entry matches nothing and gets neither the
   bounds check nor the method-location check. `grep -c "line_range: [0-9]\+ *$"
   docs/sot_registry.yaml` → **34** such entries.
2. **A method value with trailing text gets no symbol check.** `_extractSymbol` (`:79-97`)
   accepts only a backticked name or a bare/dotted identifier. `_syncStreaks (push) + restore
   merge`, `_syncSleepLogs (push)` and every `"X (confirmed :NNN; ...)"` prose value fall to
   case 3 ("prose — skip"), so a stale range on those entries is invisible.
3. **Bare `:NNNN` citations inside prose are never checked.** For example, the `sync_epoch`
   entry's "confirmed :1485" and "at :1532 and :1553". The day-swapper-sync-load batch re-derived
   these by hand three times in one day as edits above them shifted the file.
4. **A wide range passes while pointing at the wrong span.** The check only asks whether the
   method's signature falls inside `[start, end]`. On 2026-09-28, `mergeScheduleEntry` was cited
   `72-115` while it sat at `100-143`, and `_restoreScheduledWorkouts` was cited `2000-2296` while
   it sat at `2185-2524`. Both passed.
- **Class**: a green check is only as wide as its input set
  (`feedback_green_check_input_set_width`). The gate reports PASS over the subset it can parse,
  and that looks identical to a PASS over the whole registry.
- **Fix shape (not designed)**: accept `N` as `N-N`; extract the leading identifier from a method
  value before any `(` or space instead of skipping it as prose; add a `:NNNN`-in-prose resolver
  that at least checks bounds and names the nearest symbol; tighten (4) by requiring the cited
  start to be within a small window of the method's doc-comment or signature line. Each leg needs
  a mutation-proven test (the gate already has a rule-24 ledger entry).
- **Source**: founder-queued during the day-swapper-sync-load batch after repeated hand
  re-derivation of shifted citations.
- **Instance 2026-11-12 (OI-479 B-pass, `5970aa`)**: in the 9 files OI-479 touched, a scan that
  compares each cited span's start with the cited method's declaration flagged 58 cites more than
  6 lines away. Some are whole-file `1-9999` or prose cites and not wrong. Three were stale BEFORE
  the batch and passed parity because the name still fell inside the span:
  `_syncUserPreferences` `588-673` (real `663-748`), `_restoreUserPreferences` `1080-1150` (real
  `1083-1153`) and the inline `971-1033` (same method). OI-479's own `+N` shift carried each of
  them along. 13 bare single-number cites (`line_range: 332`, `line: 913`) were not shifted at all,
  because the shift helper, like the gate, read only `N-M`. OI-479 re-derived every cite for a
  method it changed from the code itself (a bare cite is right when the text at the cited line
  equals main's text at main's cited line: 15 of 15 match), and left the other cites as they are.
  The window check in the fix shape above would have caught all three stale ranges.

## OI-260 — 4 sibling reportGeminiExhaustion-wiring tests (weekly-report/assess-body-composition/ai-media-proxy/rolling-context) share e35936's exact literal-string blind spot if any adopts an injectable geminiChatFn seam

- **Status**: OPEN
- **Blocked on**: none — fixable any time by whoever's own batch next touches one of these 4 files, or as a small standalone follow-up
- **Verified**: never
- **Identified**: 2026-09-28 · filed via mint_oi.sh from branch `single-owner-a2b`, surfaced by the B-pass on diagnose `e35936`'s fix (`docs/reviews` — subagent finding, not yet written to a file; see that diagnose-doc's "B-pass findings" section for the exact verification)

**Not a live bug today** — all 4 functions currently call `geminiChat({...})` directly, confirmed via `grep -rn "geminiChat({\|geminiChatFn(" supabase/functions/{weekly-report,assess-body-composition,ai-media-proxy,rolling-context}/index.ts`. This is a latent-recurrence risk, the exact same shape diagnose `e35936` just fixed for `daily-snapshot`'s retry-pinning test, but on the OI-238 `reportGeminiExhaustion`-wiring tests instead:

- `supabase/functions/weekly-report/index_test.ts:44` — `source.indexOf("await geminiChat({")`
- `supabase/functions/assess-body-composition/index_test.ts:39` — `source.indexOf("await geminiChat({")`
- `supabase/functions/ai-media-proxy/index_test.ts:430` — `rawIndexSource.indexOf("await geminiChat({")`
- `supabase/functions/rolling-context/index_test.ts:69` — `source.indexOf("await geminiChat({")`

If ANY of these 4 functions is ever refactored to call Gemini through an injectable `geminiChatFn` parameter (the exact testability seam `daily-snapshot` adopted in unit a2a, `docs/plan-reviews/single-owner-a2.md`), that function's own test above goes blind with `callIdx not found` — but **fails LOUD**, not silently: `assertEquals(callIdx >= 0, ...)` throws, so CI/the full suite catches it immediately. This is why it's `OPEN`/not urgent rather than a P0/P1 — no silent coverage loss is possible, only a noisy, easily-diagnosed failure at the moment the hazard actually fires (which may be never).

**Fix, when picked up:** apply the exact same widening `e35936` did to `_shared/gemini_backoff_retry_test.ts`'s `assertSoleCallSiteHasRetries` — recognize either `geminiChat({` or `geminiChatFn({`, sum occurrences of both — to each of these 4 files' own call-site-finding logic. Four small, independent, mechanical edits; no shared helper currently links them (each function's `index_test.ts` has its own copy of this check, unlike the retries-pinning tests which share `assertSoleCallSiteHasRetries`).

**Reopen when:** one of the 4 functions actually adopts a `geminiChatFn`-style seam (its own test will fail loud at that point regardless of whether this OI was ever picked up first) — or on general principle at the next quarterly tech-debt audit (§4.10).

## OI-264 — docs/sot_registry.yaml is not valid YAML (35 parse errors); every gate reads it line-wise, so a real YAML consumer would fail

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-09-28 — PyYAML safe_load, iterated to 35 errors
- **Identified**: 2026-09-28 · filed via mint_oi.sh from branch `day-swapper-sync-load`; found by the merge-resolution B-pass (`docs/reviews/6e4819de87d7-review.md`)

Measured 2026-09-28: `yaml.safe_load(open('docs/sot_registry.yaml'))` fails; commenting out each
failing line and re-parsing finds **35** errors before the file loads. They are already present at
merge base `7cb4eb78` (the first, a flow sequence `fields_read: [via … at :351, :357, …]`, dates to
`c854332b`). Three shapes account for the samples read:
1. **Double-quoted regex `pattern:` values** with backslash escapes YAML rejects
   (`"workoutBox\.put\('schedule_"` → "unknown escape character").
2. **Flow sequences holding prose** with `[`, `?` or ` :NNN` inside
   (`fields_read: [meals[], meals[].name, …]`).
3. **Unquoted `:` after a space** inside a flow item.

- **Why it has not bitten**: no consumer uses a YAML parser. `grep -l sot_registry` over
  `scripts/` and `test/` finds no file that also imports `package:yaml` or calls `loadYaml`; every
  gate (`check_sot_registry_parity`, `check_writeservice_contracts`, `check_sot_behavioral_test_paths`,
  …) reads it with line regexes.
- **Why it is not a quick quote-everything fix**: shape 1 strings are consumed VERBATIM by
  line-reading gates as regexes. Re-quoting them (single quotes, or doubled backslashes) changes the
  bytes those gates extract, so each gate reading `pattern:` must be checked or updated in the same
  change. That is a gate-semantics change and needs its own mutation-proven tests.
- **Fix shape (not designed)**: either (a) make the file valid YAML and move every gate onto one
  shared parser (removes the line-regex fragility OI-262 also records), or (b) rename it off `.yaml`
  and document it as a line-oriented format, so nobody reaches for a YAML parser. Add a gate that
  parses it, whichever is chosen.
- **Source**: day-swapper-sync-load, second merge of origin/main (2026-09-28).

## OI-265 — Boot-time healer needed for pre-existing exlog rows corrupted by the duration-controller-seeding leak (e8f95e) — reps_completed/duration_seconds duplication predates this fix and is not retroactively healed

- **Status**: OPEN
- **Blocked on**: none — needs its own writer/reader-chain analysis + regression test before pickup
- **Verified**: never
- **Identified**: 2026-09-28 · filed via mint_oi.sh from branch `reps-secs-invalidation-fixes`, surfaced by the B-pass on diagnose `e8f95e`'s fix (`docs/reviews/b6f1837bf486-review.md` P1 — the diagnose-doc had claimed this was already "tracked via mint_oi.sh" when no such entry existed anywhere on either board; this OI is that missing filing, done for real)

Bug `e8f95e` (`docs/diagnoses/2026-09-28-duration-controller-seeding-leak-e8f95e.md`) stopped a
leak that fed a phantom duration into `_resolveLoggingType`'s data-shape fallback, mis-resolving
certain custom bodyweight exercises to `'timed'` and — via the separate pre-normalization-aggregate
bug fixed in the same batch — writing `reps_completed`/`duration_seconds` values that disagree with
the exercise's own `sets[]`. The fix is forward-only: any `exlog_*` row already written before this
fix landed keeps its corrupted aggregate fields.

**Fix, when picked up:** mirror bug `a4c7d1`'s Part 2 pattern (a boot-time or on-read healer) —
detect "this row's top-level `reps_completed`/`duration_seconds` disagrees with what `sets[]`
itself would fold to" and rewrite the aggregate fields to match `sets[]`. Needs its own
false-positive analysis first: a genuinely `'timed'`-resolved exercise SHOULD have
`duration_seconds` populated and `reps_completed` at 0, so the healer must distinguish "aggregate
disagrees with sets[] because of this bug" from "aggregate correctly reflects a timed exercise" —
likely by recomputing the aggregate from `sets[]` directly and comparing, not by pattern-matching
on which fields are non-zero.

**Reopen when:** picked up as a dedicated fix, or resurfaced by a live query on
`workout_log_exercises` showing the same `reps_completed == duration_seconds` duplication shape for
an account that logged before 2026-09-28.

## OI-266 — _resolveLoggingType never consults customBox/user_custom_exercises for a custom exercise's own logging_type — data-shape fallback can misclassify e.g. a custom weighted_bodyweight exercise as weight_reps

- **Status**: OPEN
- **Blocked on**: none — fixable any time by whoever's own batch next touches `_resolveLoggingType` or the custom-exercise creation path
- **Verified**: never
- **Identified**: 2026-09-28 · filed via mint_oi.sh from branch `reps-secs-invalidation-fixes`, surfaced by the B-pass on diagnose `e8f95e`'s fix (`docs/reviews/b6f1837bf486-review.md` P1 — same missing-filing gap as OI-265; see that OI's note)

`WorkoutWriteService._resolveLoggingType` (`workout_write_service.dart`) resolves a custom
exercise's `logging_type` purely from data-shape inference (`hasDur`/`hasWeight` on the logged
sets) — it never consults `HiveService.instance.customBox`/`user_custom_exercises`, where the
exercise's OWN `logging_type` was already stamped at creation time (confirmed live during the
e8f95e investigation: `user_custom_exercises.logging_type = "bodyweight_reps"` for the founder's
"Single Leg Front Lever" exercise, never read here). For bug e8f95e itself this didn't matter — once
the duration-controller leak stops, the data-shape fallback resolves correctly on its own
(`hasDur` becomes `false`). But data-shape inference is structurally unable to distinguish some
type pairs: a custom `weighted_bodyweight` exercise (added weight + reps) has `hasWeight=true` just
like `weight_reps`, so it would resolve to the wrong type even with a perfectly clean input — no
duration-controller leak required.

**Fix, when picked up:** in `_resolveLoggingType`, look up the exercise's own `logging_type` from
`customBox`/`user_custom_exercises` FIRST (mirroring how the seeded library lookup already takes
priority over data-shape inference), falling back to data-shape inference only when the exercise is
in neither the seeded library nor `customBox` (a shape that should be rare/impossible in practice,
but the fallback should stay as the safety net it already is).

**Reopen when:** picked up as a dedicated fix, or resurfaced by a founder report of a custom
`weighted_bodyweight` (or similarly data-shape-ambiguous) exercise logging with the wrong type.

## OI-267 — weeklyReportDataProvider has no write-time invalidation across weight/meal/workout logs (3 domains, 15+ raw call sites) — only day-rollover invalidation was added; the sparkline can still show a just-logged entry's absence until the next unrelated rebuild

- **Status**: OPEN
- **Blocked on**: none — fixable any time; needs a per-domain call-site audit before pickup
- **Verified**: never
- **Identified**: 2026-09-28 · filed via mint_oi.sh from branch `reps-secs-invalidation-fixes`, found during plan-review round 1 of the day-rollover invalidation batch (`docs/plan-reviews/reps-secs-invalidation-fixes.md`) while independently verifying a different (false-positive) finding about `UserStatsNotifier`

`WeeklyReportDataNotifier.build()` (`lib/features/profile/providers/weekly_report_data_provider.dart`)
computes a rolling 7-day window from `DateTime.now()` directly and watches nothing except
`authUserIdTokenProvider` — confirmed via `grep -rn weeklyReportDataProvider lib/ test/` that it has
ZERO `ref.invalidate(weeklyReportDataProvider)` call sites anywhere in `lib/` (the day-rollover leg
added in the same batch that filed this OI is the FIRST invalidation this provider has ever had).
Its own doc comment already names the gap: "invalidate when the user logs a workout or meal if you
want the sparkline to refresh without an app restart" — aspirational, never wired. Since Profile
lives under `StatefulShellRoute.indexedStack` (never disposed on tab switch), once built this
provider can show a stale weight/calorie/protein/workout window for the rest of the app session,
even across new logs in all three domains it aggregates.

Unlike `weeklyNutritionProvider` (bug bae4dd, same batch) — which already had write-time
invalidation via `nutrition_provider.dart`'s `logFood` and was only missing the rollover leg — this
provider had NO invalidation at all until this OI's sibling fix added the rollover leg. The
write-time leg is a materially larger fix than the rollover leg: `HealthWriteService.logWeight`,
`NutritionWriteService.logMeal` and `WorkoutWriteService.markCompleted` are plain service methods
with no `WidgetRef`, so invalidation can't be added inside them — it has to be added at each
Riverpod-layer CALL SITE instead, and there are many: `logWeight` alone has 5 raw call sites
(`weight_log_sheet.dart` → `weightLogNotifierProvider.notifier.logWeight`,
`conversational_log_handler.dart`, `onboarding_provider.dart`, `home_provider.dart`,
`simulation_service.dart`); `logMeal` has 7 (`nutrition_provider.dart` ×2, `search_mode_body.dart`,
`barcode_scan_sheet.dart`, `scan_meal_section.dart`, `tool_dispatcher.dart`,
`simulation_service.dart`); `markCompleted` has 7 more. A fix needs to find EVERY Riverpod-layer
wrapper around each (mirroring how `nutrition_provider.dart:1081` wraps `logMeal` for
`weeklyNutritionProvider`) and add the invalidation there — or, better, audit whether a SINGLE
lower-fan-in wrapper already exists for each domain that all UI paths route through, to avoid
repeating the invalidation call at every one of the 15+ sites (which is itself the kind of
easy-to-miss-one pattern this whole batch's day-rollover 27-provider list already demonstrates).

**Fix, when picked up:** for each domain (weight/meal/workout), find the Riverpod-layer call site(s)
that wrap the raw WriteService call and add `ref.invalidate(weeklyReportDataProvider)` there —
verify with a live grep whether one narrow chokepoint exists per domain before assuming all 5-7
raw call sites need their own edit.

**Reopen when:** picked up as a dedicated fix, or resurfaced by a founder report of the Weekly
Report sparkline not reflecting a just-logged weight/meal/workout entry.

## OI-269 — workout_log_exercises readers don't filter deleted_at (weekly-recalc + pr-detection fixed in 150/151; the other 4 fixed in L1b, future-prediction not deployed)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-09-29 · filed via mint_oi.sh from branch `oi-245-246-restore-fixes`
- **Progress (2026-10-11)**: the four remaining readers (i-see-you-callout, future-prediction, weekly-report, getProgressSummary) exclude tombstoned rows in L1b (PR #93, merge 60724824, code commit 9e8b6d09; closure ledger row T3; test `getProgressSummary_test.ts`). Deployed with the founder's approval on 2026-10-09 at about 18:55 IST: ai-proxy v93 (carries getProgressSummary), weekly-report v35 and i-see-you-callout v13 (live versions read 2026-10-11). future-prediction is NOT deployed (no caller, OI-210; the live function is v20 from 2026-07-28), so it still counts deleted rows. Flip to CLOSED when the deploy check rows D1-D5 are recorded in `docs/audit/coach-history-correctness-tools.closure.yaml` and the future-prediction row D6 (deploy or decline) is decided.

From the `oi-245-246-restore-fixes` batch's own adversarial review rounds 2 and 3 (B-pass).
Migration 150/151 (OI-246) added `workout_log_exercises.deleted_at` so a deleted exercise log
can be told apart from a live one. Two readers were fixed IN THIS SAME BATCH because the
delete-transition trigger's `exercise_id` suffix genuinely NEWLY broke them (not merely a
pre-existing gap):
- `weekly-recalc/index.ts` grouped by `exercise_id ?? exercise_name` for experience-level
  scoring — a deleted log fragmented into its own bogus single-entry "exercise" (inflating
  variety score). Fixed via `supabase/functions/weekly-recalc/live_log_filter.ts`'s
  `excludeDeletedLogs` (round 2 finding).
- `pr-detection/index.ts` (`composeMessage` in `message.ts`) interpolates `exercise_id`
  DIRECTLY into a push-notification body with **no `exercise_name` fallback** (unlike
  `i-see-you-callout`'s `exercise_name ?? exercise_id`), and the query had no `deleted_at`
  filter — so a PR logged and deleted inside the same ~20-min cron window would send a real
  push reading e.g. `"new Bench Press ‹del:a1b2c3d4› 100kg PR"`, leaking an internal id
  fragment + non-ASCII delimiter into user-facing copy. Fixed via
  `supabase/functions/pr-detection/live_pr_filter.ts`'s `excludeDeletedPrs` (round 3 / B-pass
  review A finding 1).

Four OTHER readers of this table still do not filter `deleted_at` at all. Verified
individually (not assumed): none of them render `exercise_id` raw to a user, so none share
pr-detection's display-corruption defect — these are correctness-only gaps (a deleted PR/log
still counted), unchanged by 150/151 relative to their pre-migration behavior:
- `supabase/functions/i-see-you-callout/index.ts:230` (`checkPRAfterBadSleep`) — safe:
  `exName = pr.exercise_name ?? pr.exercise_id ?? "that lift"` (`:264`) prefers the name.
- `supabase/functions/future-prediction/index.ts:68` (`liftPrediction`; uses
  `ilike("exercise_id", "%squat%")` wildcard substring match — a suffixed row's `exercise_id`
  still CONTAINS the searched substring, so this one would match a deleted row both before and
  after 150/151, unchanged either way, but is still worth fixing for correctness)
- `supabase/functions/weekly-report/index.ts:215` (7-day PRO AI report) — safe: selects/renders
  `exercise_name` only (`:246`, `:533`), never `exercise_id`.
- `supabase/functions/_shared/tools/progress/getProgressSummary.ts` (AI coach tool — volume +
  PR count) — safe: aggregates numeric counts, does not read or render `exercise_id`/
  `exercise_name` at all.

Two readers checked and found naturally immune (exact-ish `ilike` match against a known clean
name that a suffixed row can't match): `getPRTimeline.ts`, `getExerciseHistory.ts`.

**Reopen when:** picked up as a dedicated fix, or resurfaced by a founder report of a deleted
exercise log still influencing a PR alert, prediction, or the weekly AI report.

## OI-271 — Edit Profile: emptying the Body fat % box does not clear the stored value (P3)

- **Status**: OPEN
- **Blocked on**: none — nothing external; founder deferred 2026-09-29 as non-critical (P3)
- **Verified**: 2026-09-29 — read `edit_profile_screen.dart:1869-1870` and `ProfileWriteService.patchProfile` (`profile_write_service.dart:86`); NOT reproduced on a device
- **Identified**: 2026-09-29 · filed via mint_oi.sh from branch `oi-154-profile-clear-tombstone` · found while scoping OI-154

**What**: Edit Profile builds its save map with `if (_bodyFatController.text.isNotEmpty) 'body_fat_percent': double.tryParse(...)`
(`edit_profile_screen.dart:1869-1870`). When the user empties the box, the key is simply
absent from the map. `patchProfile` is a MERGE (`profile_write_service.dart:86-96`), so the old
value survives in Hive. The clear never reaches local storage, let alone sync — a different
defect from OI-154, which is about a clear that DOES reach Hive and is lost in the cloud round trip.
`body_fat_assessed_at` has the same `!= null` guard (`:1871`), so the "last assessed" date also stays.

**Not the sync bug**: do not fix this by changing `sync_profile.dart:233` (`_hasNumber`). Nothing
reaches that line for a cleared box.

**Decision needed before coding (product)**: should emptying the box REMOVE the stored body fat
(and its assessed-at date), or keep it? If it removes it, the derived calorie targets
(`recalculateTargets`, Katch-McArdle vs Mifflin fallback — see `lib/features/profile/CLAUDE.md`
"Edit Profile silently recomputes calories" row and diagnose `c3f2d8`) must fall back to Mifflin
for that user, and a cleared `null` must then also reach the cloud, which lands on OI-154's sync
conflation (`_hasNumber(null)` is false, so the cloud keeps the old number and restore
re-hydrates it). So a real fix is either UI-only (keep-on-empty, with a message) or is
coupled to OI-154's design. Pick the first unless the founder wants removal.

**Reopen when**: picked up. Needs a diagnose-doc, a behavioral test on the save map, and a mutation run.

## OI-272 — Reconcile live prod migrations against the applied-migrations ledger (apply-time check; a live apply nobody recorded is invisible to every gate)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-09-29 — data below re-derived by plan-review round 3 and by a live `list_migrations` read; the design is NOT settled (three review rounds each broke the previous round's rules)
- **Identified**: 2026-09-29 · filed via mint_oi.sh from branch `migration-ledger-integrity`; carved out of OI-263 at founder direction

**What is missing.** Every gate goes file → ledger (`check_migration_ledger_paired.dart`, Gate 14).
Nothing goes live prod → `backups/applied_migrations.json`. The ledger is a per-branch copy of a
global fact, so a migration applied live from an unmerged branch (the 148/149 case, 2026-09-28)
is invisible to every other branch until merge. The one gate that compared live to the ledger
(`check_migrations_live.dart`) was retired under OI-223 because it could not pass: 125 of 139
migrations had been applied raw and never registered live.

**Why the first design (an apply-time preflight script, plan
`docs/plan-reviews/migration-ledger-integrity.md` D8) was cut** — three plan-review rounds, each
finding new defects introduced by the previous round's fixes:
- Live names are NOT reliably number-prefixed: 76 of 145 rows are prefixed, 69 are not
  (`alert_sql_job_failures`, `log_table_retention`, `usage_counters`), and prefixed numbers repeat
  (`050_` x2, `068_` x2). "Is N taken live?" cannot be answered from live names alone.
- The ledger is a thin bridge: 65 of 159 entries carry `slug`, 24 carry `cloud_version` and only 21
  of those are 14-digit (3 are prose such as `live-apply-2026-09-29`).
- Raw applies (`.claude/apply_migration_via_api.js`) never register a `schema_migrations` row, so
  a live list is structurally blind to that class.
- The `--live` snapshot is agent-supplied and no hook runs the script, so it is self-attested.
- Round-3 defects: the 145/146 exemption must cover the live-name leg too; a sibling branch that
  applied but has not merged serialises every other branch; "N" is undefined for letter-suffix
  files (`151b_`) across the legs.
- Round-3 measured a rule that IS neither always-red nor always-green on today's data: consider
  only live versions >= the ledger's earliest 14-digit `cloud_version` (20260905071759);
  accounted = version in the `cloud_version` set, OR name (`N_slug` / bare `slug`) equals a ledger
  `slug`, OR its N equals a ledger id. Result: 0 unaccounted rows today, and a live apply with no
  ledger entry still refuses. Starting point, not a decision.

**Framing for the redesign.** Treat this as reconciliation (detect an unrecorded live apply after
the fact, from somewhere the database is reachable) rather than a gate an agent must remember to
run first. A git hook cannot query prod. Needs its own plan and its own x2 review.

## OI-273 — Branch sweep for merged branches that never had a worktree here (retire_worktree --sweep-branches)

- **Status**: OPEN
- **Blocked on**: none — this unit's exclusion from its batch is a REVIEW OUTCOME, not a schedule: plan-review round 1 of the `branch-lifecycle-cleanup` batch (2026-09-29) returned two P0s against this unit and §4.12.1 says split and ship the converged piece. Once GitHub auto-delete is on and `retire_worktree` deletes its own local branch (OI-138), this unit covers only branches that never had a worktree here (cloud `claude/*`), so its value is lower.
- **Verified**: 2026-09-29 — every constraint below was reproduced by the round-1 reviewer in throwaway repos or read from the cited file; not re-run after filing
- **Identified**: 2026-09-29 · filed via mint_oi.sh from branch `branch-lifecycle-cleanup`

**What**: a `--sweep-branches` mode (dry-run default) that repeats the by-hand cleanup done 2026-09-29 (17 local + 55 remote merged branches, name→sha saved, every tip an ancestor of `main`). Outline: `docs/superpowers/specs/2026-09-29-branch-lifecycle-cleanup-design.md` §8 (the original v1 Unit 2 text was replaced by that section; this entry is the authoritative record of its constraints).

**Constraints found by round 1 — a design that ignores any of these is unsound:**
1. **Remote transport must be `gh api -X DELETE repos/<owner>/<repo>/git/refs/heads/<b>`, never `git push --delete` inside the tool.** `scripts/pre-push.sh:39-42` states analyze runs on `git push --delete` "deliberately"; `scripts/mint_oi.sh:316` already refuses git transport for `--prune` for this reason (analyze once PER ref, ~212 s each, and an untracked primary draft fails it). `gh api` has no compare-and-swap: re-read `ls-remote` immediately before each delete.
2. **A "merged + last commit older than 3 days" recency guard is WRONG.** `%(committerdate)` of a branch cut fresh with zero own commits is the date of the main commit it was cut from, and `ls-remote` gives no push time. After a quiet weekend a live cloud branch qualifies. Require positive proof for the exact tip: e.g. `gh pr list --state merged --head <b> --json headRefOid` equals the current remote tip sha, or the tip is the second parent of a merge on `origin/main`. This also covers "merged, then re-used".
3. **`gh pr list` needs `--state open --limit 1000 --json headRefName,headRefOid,headRepositoryOwner`** (default limit 30 truncates and fails open; compare owner, forks collide by name). Follow `scripts/reconcile_ci.dart:216-232`: return null, not an empty list, on missing `gh` / non-zero exit / unparseable output, and skip the remote half loudly.
4. **The e2e harness leaks the real `gh`**: `test/scripts/retire_worktree_e2e_test.dart:34-38` strips `GIT_*`, `GITHUB_*`, `PUSH_BEFORE` but not `GH_TOKEN` / `GH_REPO`, and keeps `HOME` and `PATH`. Tests need a stub `gh` first on `PATH`, `GH_*` stripped, and a private `HOME`. Never let a test reach real GitHub.
5. **`git branch -d` is not the safety guarantee.** It tests "merged into HEAD or upstream": with an upstream that contains the tip it deletes an UNMERGED branch (reproduced). The candidate list is the only guard for the sweep's local half, so it must be derived from `--merged main`, fully-qualified (`refs/heads/`), never `%(refname:short)` (a tag and branch of one name print `heads/T`), and passed after `--`. Protected-prefix matching must be case-insensitive.
6. **Multi-machine gap**: "not held by a worktree" sees only this clone's worktrees, not a laptop's.
7. Protected forever: `main`, `oi/*` (OI reservation refs, CLAUDE.md §7), `rescue/*` (unmerged unique work), `dependabot/*` (open PRs), any open-PR head.

**Reopen when**: picked up as its own plan with its own ×2 review. Needs a diagnose-doc, a bare-origin + stub-`gh` e2e, and a mutation run per guard.

## OI-274 — Vercel Flutter SDK re-clone on every build wastes ~1/3 of build time (no persistent flutter/ cache)

- **Status**: OPEN
- **Blocked on**: none — fixable any time; needs `scripts/vercel_build.sh` migrated to
  emit Build Output API v3 (`.vercel/output/config.json` with `"cache": ["flutter/**"]`)
  instead of the current simple `outputDirectory` config, built and tested against a
  non-`main` deploy before it touches `app.icanbefitter.com`
- **Verified**: 2026-09-30 — confirmed live via Vercel's `list_deployment_events` on two
  consecutive `avya` deployments (`dpl_HD8uzw6u...` main, `dpl_9qgumkdU...` preview)
- **Identified**: 2026-09-30 · filed via mint_oi.sh from branch
  `claude/sync-aab-build-check-408772`, found during a Vercel Pro billing-usage
  investigation (same investigation that shipped the `vercel.json` ignoreCommand fix,
  commit `8113406c`)

`scripts/vercel_build.sh:75-81`'s `if [ -d flutter ]` branch was written to reuse a cached
Flutter SDK checkout across builds "when Vercel's cache persists" — that condition was never
verified until now. Build logs for two back-to-back `avya` deployments both show the FULL
cold-start sequence on every single build: `Cloning into 'flutter'...`, a fresh 218.7 MB
Linux Dart SDK download, `Building flutter tool...`, `Resolving dependencies...`. Each
build's own upload afterward is `Uploading build cache [136.00 kB]` — nowhere near large
enough to hold a Flutter checkout, so whatever Vercel's default cache mechanism persists for
a `"framework": null` project, it is not the `flutter/` directory. The `if [ -d flutter ]`
reuse branch has therefore never fired in production.

Cost, measured directly from the two builds' timestamps: cloning + bootstrapping the Flutter
tool takes ~57-70s of each ~180s (3 min) build — roughly **a third of every single build**,
on top of the compile step (`flutter build web`, ~107-127s) which is inherent to the app's
size and not addressed by this fix.

Corrected the stale assumption in
`docs/superpowers/specs/2026-06-05-vercel-flutter-web-build-fix-design.md:147` (§8, "Out of
scope") in the same investigation — it had claimed the reuse path "already helps when
Vercel's cache persists" with no verification; that doc now records the confirmed finding.

**Fix, when picked up:** switch `scripts/vercel_build.sh` from relying on `vercel.json`'s
`outputDirectory` field to writing the Build Output API v3 format directly — build
`flutter build web --release` into a working dir, copy its output into
`.vercel/output/static`, and write `.vercel/output/config.json` with an explicit
`"cache": ["flutter/**"]` entry so Vercel actually persists the SDK checkout between builds.
This is a real change to how the deploy pipeline produces its output (not a config toggle),
so it needs its own test cycle against a non-`main` branch deploy before landing on `main`.

**Reopen when:** picked up as a dedicated fix, or Vercel build-minute spend becomes a
recurring concern again before this lands.

## OI-276 — Chat video analysis feature: nothing in the client uploads video (no picker, no compression package); design it (on-device key-frame extraction first, then re-encode or Files API) and align the PRO video cap/docs

- **Status**: OPEN
- **Blocked on**: founder prioritisation (`blocked_on_user`) — founder decision 2026-10-01 scheduled video analysis after the limits batch. **reopen_when**: the founder picks it up (no data dependency). This entry is the work item.
- **Verified**: 2026-10-01 — `grep -rn pickVideo lib/` is empty; `lib/features/ai_coach/screens/ai_coach/media_picker.dart` only calls `pickImage` (maxWidth 1920, imageQuality 85, `flutter_image_compress`); `pubspec.yaml` has no video/ffmpeg/compress-video package; the server path `supabase/functions/ai-media-proxy/index.ts` accepts video but applies the shared 5 MB `MAX_IMAGE_BYTES` (a 15 s iPhone 1080p clip is ~15 MB, 4K ~40 MB) so no real video could pass. The stale "client cap pickVideo maxDuration 30s" comment (F15 TODO, index.ts ~672) described a client that does not exist.
- **Identified**: 2026-10-01 · filed via mint_oi.sh from branch `gemini3-limits-caching`

**What:** video analysis is advertised only in internal docs (`business-rules.md` "photo / video analysis"); no client can produce it. Design it as a real feature. Options in order of recommendation: (1) on-device key-frame extraction (6–8 frames sent as compressed photos through the existing image path — no new infra, enough for exercise-form checks); (2) on-device re-encode to ~720p / 1–2 Mbps (new package, APK size gate L19); (3) server-side Gemini Files API upload (large files, Edge memory risk, 48 h retention).

**Acceptance:** a chosen design + plan-review record; the client path exists end to end (pick → reduce → upload → analyse → show); the PRO video cap (5/day after the limits batch) and the 5 MB byte rule are re-derived from the real payload; docs/paywall copy claim video only once it ships.

## OI-277 — Free-tier chat cost exposure after the Gemini 3.1 Flash-Lite move: re-measure real per-message cost and free 7/day worst case once cached-token data exists; revisit the free cap and prompt size

- **Status**: OPEN
- **Blocked on**: no real PRO/volume data yet — PRO only starts consuming `chat_app` ledger units when the gemini3-limits-caching migration is applied. **reopen_when**: 14 days after that migration apply (PRO ledger rows exist) OR sustained > 46 chat messages/day (the measured always-on explicit-cache break-even), whichever comes first. (Cached-token telemetry will read ≈0: the 5.8K prompt is below 3.1-flash-lite's implicit-cache minimum.)
- **Verified**: 2026-10-01 — inputs: measured avg chat `tokens_used` 13,610 over 12 rows (small sample, ~30% of Gemini rows log tokens, mixes primary + Lite-fallback rows); live `system_prompt_size` 24,338–24,420 chars in 13 of 14 recent log lines (~20.3K chars is the static Captain manual); 3.1 Flash-Lite paid price $0.25 in / $1.50 out per 1M (cached $0.025) from Google's pricing page via a summarizing fetch — re-verify. Coordinator arithmetic at ₹86/USD, 13.3K in / 300 out per message: ₹0.325/msg uncached, free 7/day worst case ₹68/user/month, PRO 20/day worst case ₹195.
- **Identified**: 2026-10-01 · filed via mint_oi.sh from branch `gemini3-limits-caching`

**What:** the founder's out-of-scope item (2): free-tier chat cost exposure. Once the free 7/day cap of the gemini3-limits-caching batch is live (Part B), it is bounded (≈₹2,200/month if all 33 free users maxed), but the per-message figure rests on a 12-row sample and an unmeasured cache hit-rate.

**Acceptance:** re-measure per-message cost from ≥ 2 weeks of logged cached/total tokens; state free worst case with a denominator; decide keep/lower the free cap and whether a prompt-size cut is warranted; close with the numbers.

## OI-278 — Telegram bot chat cap parity: bot is disabled; when re-enabled its cap (business-rules says 10/day) must follow the new free 7 / PRO 20 chat caps

- **Status**: OPEN
- **Blocked on**: the Telegram bot (the founder's OpenClaw VPS deployment; the tracked copy is `telegram-bot/`, OI-476) is DISABLED as of 2026-10-01 per the founder; this is `upstream_blocked` until it is re-enabled. **reopen_when**: the founder re-enables the bot.
- **Verified**: 2026-10-01 — `docs/architecture/business-rules.md:26` says the bot has "the same 10/day forever cap"; `enforce_chat_app_daily_limit` (live) counts only `channel='app'`, so a Telegram cap, if any, lives outside this repo.
- **Identified**: 2026-10-01 · filed via mint_oi.sh from branch `gemini3-limits-caching`

**What:** when the bot is re-enabled, its chat cap and its model path must match the app's (free 7 / PRO 20, 3.1 Flash-Lite, shared `usage_counters` key or an explicit separate budget).

**Acceptance:** re-enable checklist run (cap source located, model constants, quota key, copy); business-rules line corrected; reopen_when: the founder re-enables the bot.

## OI-279 — Phase 1b: pull-on-resume - a backgrounded device refreshes itself (7-day window, pull-before-reckon ordering, pending-delete-aware exercise-log restore, per-set fetch must fail the pull, own refresh signal) - split out of resilient-client Phase 1 by 4.12.1

- **Status**: OPEN
- **Blocked on**: Phase 1 (e5b2a9) merged to `main`; needs its own plan and two context-blind review rounds before any code (CLAUDE.md 4.12.1: Unit C failed two plan-review rounds on DESIGN, so it was split out instead of patched a third time).
- **Verified**: 2026-10-02 - read on the branch: the draft `docs/superpowers/plans/2026-10-01-resilient-client-phase1b-resume-pull-DRAFT.md`; `day_rollover_service.dart:174-177` (the streak-decay reckon runs on local data; gated on `restoreCompletedTick > 0` when this was written, since 2026-10-06 (b4e7a1) on the per-account `SyncService.restoreSettledForCurrentUser`); `sync_workout.dart:861` (`_restoreExerciseLogs`) with the per-set fetch failure swallowed at `:890-895`; `pending_exlog_deletes.dart:22`; `sync_service.dart:1838-1841` (`restoreCompletedTick`, `bumpRestoreCompleted`). Not run on a device.
- **Identified**: 2026-10-02 · filed via mint_oi.sh from branch `claude/resilient-client-phase1`

After Phase 1 a failed push reaches the cloud on its own, but a SECOND device (an Android phone that is backgrounded, not closed) still only picks up another device's changes at its next cold start. Phase 1b is the resume-time pull that closes that gap.

Requirements the Phase 1 plan reviews established (all carried in the draft file):
1. Pull BEFORE the streak-decay reckon: `reckonStreakDecayAndPersist` (`workout_repository.dart`, called from `DayRolloverObserver._doRolloverWithRef` in `day_rollover_service.dart`) runs on stale local data today; a pull started after it does not help.
2. Skip rows whose delete is still queued in `PendingExlogDeletes`: a local-wins pull otherwise RESURRECTS an exercise log the user deleted while the backend was down.
3. A failed per-set fetch must FAIL the pull, not write a set-less exercise log that local-wins then never heals (`sync_workout.dart:890-895` swallows it today).
4. Its own refresh signal: `restoreCompletedTick` is bumped only by the background-restore heal (LAST, through `DayRolloverObserver.reckonAndNotifyAfterRestore`, since b4e7a1) so it cannot double as "the pull wrote something". UPDATED 2026-10-06 (b4e7a1): it no longer gates the streak-decay reckon (the per-account marker `restoreSettledForCurrentUser` does). That marker is process-lifetime and NOT freshness-bounded, so a pull-on-resume must call `reckonStreakDecayAndPersist` only AFTER the pull settles (closure ledger `docs/audit/streak-freeze-restore-ownership.closure.yaml`, RESIDUAL-FRESHNESS names this OI as its reopen condition).
5. A failure counter so a failed op aborts the pull, sharing the Phase 1 backoff / paused state.
6. Scope: a recent window (7 days in the draft) via direct RLS queries, no migration, no edit to the catastrophic-tier `restore-user-snapshot` EF; never meals (OI-281; since a6c4e2 meals have their own resume pull, `SyncService.pullNutritionSlots` on `AppLifecycleState.resumed`, 2 min throttle, so this pull still leaves them out) and never the scheduled-workout overlay (it can wipe an unpushed swap).

7. (added 2026-10-04 by swap-title-and-launch-refresh, OI-284) After the pull restores any workout log, call `CompletedTitleHealer.run()` (local-only, no network; makes a completed non-template row's title follow its own `wlog_<date>`) - the heal is hooked into the full-restore entry points, NOT the resume path, so the pull must call it itself. It must NOT bump `restoreCompletedTick` (item 4); the pull's own tick is what refreshes the UI. The restore wrapper in that plan also adds a separate `restoreRefreshTick` for failed/cancelled full restores; the mixin listens to both, so rebase the listener list together.

8. (added 2026-11-04, batch realtime-weight-off) **`weight_logs` is in this OI's scope.** The PRO Realtime `weight_logs` subscription was deleted in that batch (it had no live producer: Telegram is deferred and permanently dropped, founder 2026-11-04). Fact now: a weight another client wrote more than 24 h ago reaches a phone that already holds data only by a full restore (empty or no workout history) — `pullRecentCrossChannelLogs` (`sync_service.dart`, Telegram-labelled, `source: 'telegram'`) covers only a 24 h `created_at` window at cold start, and nothing re-pulls on resume. The founder accepted that gap on 2026-11-04 until this pull ships; the pull adds the weight leg with no weight-specific code beyond the same windowed query. reopen_when: store launch, or the founder wants cross-device weight sooner. Status and Blocked-on are unchanged.

Items 2 and 3 live in the SHARED writer `_restoreExerciseLogs`, so the cold-start restore has the same exposure: Phase 1b VERIFIES that and fixes it at the writer, not only in the pull. Water and a stale device's overwrite stay with OI-280.

## OI-280 — Phase 2 multi-device delta sync: updated_at+deleted_at on every synced table, per-table cursor, conditional push, water as per-drink entries, cold-start restore replaced by a cursor delta (the since=2020-01-01 full-history restore re-runs on every swipe-away); also the fixed 3 s splash floor

- **Status**: OPEN
- **Blocked on**: Phase 1b (OI-279) merged; needs the founder's go on the delta-sync design and per-action authorization for each live migration apply (the `updated_at` / `deleted_at` columns).
- **Verified**: 2026-10-02 - read `backups/live_schema_columns.json` (live-schema snapshot): `water_logs` has `created_at` + `updated_at`; `weight_logs`, `scheduled_workouts`, `streaks`, `nutrition_logs` and `workout_logs` have only `created_at`; none has `deleted_at`. `sync_service.dart:1776` and `:1902` hard-code `since = '2020-01-01T00:00:00Z'` for the cold-start restore; `splash_screen.dart:111-112` waits a fixed 3000 ms. Not measured on a device.
- **Identified**: 2026-10-02 · filed via mint_oi.sh from branch `claude/resilient-client-phase1`

Design (founder-locked 2026-10-01): a server-set `updated_at` + `deleted_at` (tombstones) on every synced table; a per-table cursor and per-row base version on the client; a CONDITIONAL push (`where updated_at = base`) so a stale device's later write cannot silently win - a timestamp alone does NOT fix that; on conflict pull + merge + retry. Water becomes per-drink ENTRIES (summed), not a per-day `total_ml` (an increment cannot be told from an absolute set). Merge rules: add-only entries = union; a per-key value = newer wins; forward-only state (schedule status, rank, phase) keeps its existing field rules; settings = field-level newer wins.

Also owned here, found while building Phase 1 and NOT changed by it:
- The cold-start restore is a full-history restore (`since = '2020-01-01T00:00:00Z'`, `sync_service.dart:1776` and `:1902`) and re-runs on EVERY swipe-away (a swipe-away is a cold start). The fix is a per-table cursor delta; a cold-start cooldown is only safe once Phase 1b's resume-pull exists, otherwise a cooled-down device would never refresh.
- The fixed 3 s splash floor (`splash_screen.dart:112`): Phase 1 evidence-first routing skips the routing-read wait but not this floor.

Out of scope by founder decision: a standby database; backups wait for the Supabase Pro upgrade.

Update 2026-11-23 (OI-348 Landing 1a-ii, diagnose a6c4e2): `nutrition_logs` is the first table built this way (server-set `rev` + `updated_at`, `nutrition_slot_tombstones`, a keyset cursor per device, a compare-and-set push through `nutrition_slot_put` / `nutrition_slot_delete`, conflict = merge + retry), migration 181, applied only on the founder's go. It is the pattern for the remaining tables here; meals are no longer in this OI's scope once 181 is applied.

## OI-281 — Meal deletes never reach the cloud: NutritionWriteService.deleteLog is local-only, so _restoreNutritionLogs resurrects deleted meals at cold start (FIX IMPLEMENTED on branch oi348-slot-sync 2026-11-23, diagnose a6c4e2 - migration 181 applied 2026-11-23; stays OPEN until the founder's device check)

- **Status**: OPEN
- **Blocked on**: migration 181 is live (applied 2026-11-23 on the founder's go, live verify passed A to N); next the merge of branch oi348-slot-sync, a build that carries it, and a two-device check (delete on one, cold start on both: the meal stays gone), with the web app as one of the two devices: a meal logged on the web shows exactly once on the phone after a pull, and the reverse. That web leg is the only check that the meal identity (signature and key) comes out the same on the web; `flutter test --platform chrome` does not run on the founder's Windows machine ("Connection closed before test suite loaded", even for a trivial test, 2026-11-23) and CI runs no web tests. The fix: OI-348 Landing 1a-ii (`docs/plans/nutrition-slot-sync.md`): a delete empties the slot, the push calls `nutrition_slot_delete` (a tombstone keeps the slot's `rev`), and every restore and pull merges three ways against the device's ledger, so a deleted meal is not written back.
- **Verified**: 2026-10-02 - code read, NOT reproduced on a device: `NutritionWriteService.deleteLog` (`nutrition_write_service.dart:493`) removes the Hive key and fires `syncNutritionData()` / `pushSnapshot()`; the only cloud `.delete()` in `sync_nutrition.dart` is the `nutrition_log_items` vacuum for item indexes past a log's current count (`:403-406`), so a deleted LOG never leaves the cloud; `_restoreNutritionLogs` (`:609`) writes back a cloud row whose local key is absent (legacy path `:768-771`).
- **Identified**: 2026-10-02 · filed via mint_oi.sh from branch `claude/resilient-client-phase1`

A meal the user deleted can come back at the next cold start, because the delete is local-only and the full-history restore re-adds every cloud row it does not find locally. Same restore-completeness class as the exercise-log delete. Phase 1b deliberately does NOT pull meals for this reason (a resume pull would resurrect them faster).

Fix shape: a cloud tombstone (or a cloud delete) written by `deleteLog`, and `_restoreNutritionLogs` skipping tombstoned rows. Needs a migration, so it is also part of the OI-280 tombstone work if that lands first.

## OI-283 — Live-DB SQL harness runners (check_onconflict_live_arbiter, check_two_user_cross_account) have no automated runner: CI holds no Management API token

- **Status**: OPEN
- **Blocked on**: founder decision: provision a CI secret holding a Management API token for the fitness project (OI-165, now closed, fixed the LOCAL token resolution; CI is a separate matter)
- **Verified**: 2026-10-02: both runners work by hand (probe via `check_onconflict_live_arbiter.dart` returned OK from a linked worktree); neither has a runner in `pre-commit.sh` or `test.yml`
- **Identified**: 2026-10-02 · filed via mint_oi.sh from branch `deploy-token-path`
- **Why**: `scripts/check_gate_scripts_wired.dart` allowlists both scripts as `manual:` runners; the allowlist needs an OPEN OI. They are the only behavioural proof for Postgres trigger logic (rule 21), and run only when a human remembers.
- **Options**: (a) a CI job with a read-only-scoped Management API secret running the rollback-only SQL files; (b) keep them manual and document the runbook line. Either way this OI names which.

## OI-284 — Completed day-swap row keeps its pre-swap title after a cross-device restore: completed-row merge freeze (FIX IMPLEMENTED on branch swap-title-and-launch-refresh 2026-10-04 - stays OPEN until the founder's device check)

- **Status**: OPEN
- **Blocked on**: the founder's on-device check (an APK built from `main` after the merge). Implemented: `CompletedTitleHealer` (plan `docs/plans/swap-title-and-launch-refresh.md` v3, diagnose `d4a7e1`) heals a completed non-template row's title from its own `wlog_<date>` after a succeeded full restore. UNPROVEN: which `source` the phone's `wlog_2026-10-01` carries - if it is the synthetic `cloud_restore_completion` (copied from the stale completions name) the heal will not fire there and the optional live repair of the Oct 1/2 `plan_json` rows is the fallback. Close this OI only after the check.
- **Verified**: 2026-10-03 - live rows (user d7a67a37): phone row 2026-10-01 completed 'Push + Core' while `wlog_2026-10-01` = 'PULL + CORE'; writer `PlanIntegrityReconciler.mergeScheduleEntry` completed-row early return (`plan_integrity_reconciler.dart:104-106`). How the phone reached completed-before-merge order is unproven; capturing it needs OI-293 (restore outcomes observable on a release device).
- **Identified**: 2026-10-03 · filed via mint_oi.sh from branch `swap-cross-device-reconcile`

## OI-285 — mergeScheduleBundleIntoHive decides snapshot winners once before the loop and puts with no per-date lock: a swap or completion committed mid-restore can be overwritten by an older snapshot row

- **Status**: OPEN
- **Blocked on**: its own plan + review; touches the restore merge (platform tier).
- **Verified**: 2026-10-03 - code read: `mergeScheduleBundleIntoHive` (`plan_integrity_reconciler.dart:~243-300`) computes `snapshotArrangementWinsKeys` once before the loop and awaits a `put` per key with no `_acquireLock(date)`; not reproduced on a device.
- **Identified**: 2026-10-03 · filed via mint_oi.sh from branch `swap-cross-device-reconcile`

## OI-286 — Replaced-swap notice: a device whose local swap loses to a newer cross-device arrangement gets no notice (Wardroom copy; dedupe per week+stamp)

- **Status**: OPEN
- **Blocked on**: OI-285 (the notice needs the per-week re-decide); Wardroom copy review.
- **Verified**: 2026-10-03 - code read: L3 arrangement-wins replaces a local swap silently; no user-visible signal exists.
- **Identified**: 2026-10-03 · filed via mint_oi.sh from branch `swap-cross-device-reconcile`

## OI-287 — Day-swap allowance is per-device: a swap on web leaves the phone showing the full weekly allowance; usage_counters has no client read path (needs EF read mode or RLS policy)

- **Status**: OPEN
- **Blocked on**: founder go on the read path: `usage_counters` has no RLS policy, so the read needs a `consume-day-swap` read-only mode (EF deploy = its own prod go) or a migration adding an owner-SELECT policy (apply = its own go).
- **Verified**: 2026-10-03 - live: phone daily snapshot `swaps_left`=3 after a web swap while `usage_counters` day_swap used=1; `DaySwapAllowance` (`day_swap_allowance.dart:47-62`) reads only the per-device userBox copy, corrected only by its own `consume-day-swap` reply.
- **Identified**: 2026-10-03 · filed via mint_oi.sh from branch `swap-cross-device-reconcile`

## OI-288 — Discipline: accepted-residual wording in tests pinned a defect as correct (restore_merge_invariants R2); narrow residual-text gate + lens L55 + two-device walk row in §5

- **Status**: OPEN
- **Blocked on**: its own L-tier branch (root CLAUDE.md + LENS_REGISTRY count spots); grandfather list decided in its plan.
- **Verified**: 2026-10-03 - `test/sync/restore_merge_invariants_test.dart:539` pins the completed-row freeze as an accepted residual; spec day-swapper-design §5.7 calls it correct; the founder observed it as a bug 2026-10-01.
- **Identified**: 2026-10-03 · filed via mint_oi.sh from branch `swap-cross-device-reconcile`

## OI-289 — Nutrition cross-device probe: verify meal add/edit/delete converge web<->phone after restore (deletes tracked in OI-281); probe only

- **Status**: OPEN
- **Blocked on**: the founder running the two-device walk (web + phone, same account: add / edit / delete a meal on one, then launch the other) - the probe needs the founder's real devices; findings are filed as their own OIs; delete resurrection is already OI-281.
- **Verified**: never - asked by the founder 2026-10-01 ('check nutrition from this perspective'); not yet probed.
- **Identified**: 2026-10-03 · filed via mint_oi.sh from branch `swap-cross-device-reconcile`

## OI-290 — DaySwapRules leaves week_number unclassified (travels as content); hygiene - no observed symptom, week is already identity

- **Status**: OPEN
- **Blocked on**: founder call - close as no-symptom hygiene, or fix with a non-vacuous test; low value: no reader of `week_number` in lib, push reads `entry['week'] ?? entry['week_number']` (`sync_workout.dart:2093`), restore mirrors it from `week` (`:2567-2568`).
- **Verified**: 2026-10-03 - `day_swap_rules.dart:17-28` identity set contains 'week' but not 'week_number'; two round-4 plan reviewers found no observable symptom. A test must use DIFFERENT week/week_number values on the two rows or it passes vacuously.
- **Identified**: 2026-10-03 · filed via mint_oi.sh from branch `swap-cross-device-reconcile`

## OI-292 — morning-alert push names a workout from YESTERDAY's snapshot: the 02:00 IST generate reads user_daily_snapshots for yesterdayIST, whose today_workout_name was built on the upload day; today it is masked by the generic 'workout' fallback, a real name needs a date-correct source (week_lookahead[1] or a dated key)

- **Status**: OPEN
- **Blocked on**: a design decision on the date-correct source (client-side dated key vs `week_lookahead[1]` read in the EF); an EF change ⇒ deno check + its own prod deploy go.
- **Verified**: 2026-10-03 - `supabase/functions/morning-alert/index.ts:236-243` selects `snapshot_date = yesterdayIST`; generate runs 02:00 IST (`docs/operations/CRON_REGISTRY.md` row 015); `supabase/functions/daily-snapshot/index.ts:631` stores under `getTodayIST()`; `ai_snapshot_builder.dart:1103-1114` builds `today_workout_name` for the upload day; `message.ts:19,31-74` interpolates it unsanitised. Coach is NOT affected: it reads `week_lookahead[0].name` (`ai_snapshot_builder.dart:~1307`, `DaySwapCopy.titleOf`). Any push-facing name must also filter status (travel/paused/moved rows keep a workout type, `swap_service.dart:697-698`) and match TS `sanitizeIdentifier` (`_shared/sanitize_for_prompt.ts:156-175`).
- **Identified**: 2026-10-03 · filed via mint_oi.sh from branch `swap-cross-device-reconcile`

## OI-293 — Restore outcomes are unobservable on a release Android device: _restoreWorkoutPlan returns void and swallows errors, a failed launch-path fetch returns [] (same as no data), and any local breadcrumb needs a reader (allowBackup=false, no diagnostics surface)

- **Status**: OPEN
- **Blocked on**: its own plan: the outcome must distinguish fetch failure (`_fetchUserProgressRowForRestore` returns `const []`, `sync_service.dart:1661-1677`) and the record must have a READER the founder can reach on a release build.
- **Verified**: 2026-10-03 - `android/app/src/main/AndroidManifest.xml:25` allowBackup=false; `userBox` exports only `profile` (`export_data.dart:11`); `_deletedTemplateCloudIds` swallows to `const {}` (`sync_workout.dart:1785-1793`) so a template-lookup outcome is unreachable (UPDATED 2026-10-06, b4e7a1: that catch now also notes `RestoreFailureCollector`, an in-memory per-call sink of the streak-critical op failures that drives ONLY the streak-decay marker; it is NOT the plan-level outcome record or the reader this OI asks for); a slow restore outlives `_safeRestoreOp`'s timeout (`sync_service.dart:~2648`) so any per-user write needs a userId guard. Round-5 review of swap-cross-device-reconcile v5 (U6 split out).
- **Identified**: 2026-10-03 · filed via mint_oi.sh from branch `swap-cross-device-reconcile`

## OI-294 — A cold-start restore that never returns (killed or hung mid-restore) leaves the UI on pre-restore rows: the only tick bump is the success-only heal_after_restore (CORRECTED TWICE 2026-10-04: a normal cold start already refreshes on success, and a failed/cancelled RESULT after partial writes is almost unreachable)

- **Status**: OPEN
- **Blocked on**: its own plan (split out of swap-title-and-launch-refresh by plan round 2, CLAUDE.md 4.12.1). Design must: (1) refresh at a step boundary or in a `finally`, not on a returned `RestoreResult` (a wrapper that acts on `!result.succeeded` almost never fires - see Verified); (2) use a SEPARATE tick (UPDATED 2026-10-06, b4e7a1: `restoreCompletedTick` NO LONGER gates streak decay, the per-account `SyncService.restoreSettledForCurrentUser` does, and the tick is bumped last by `DayRolloverObserver.reckonAndNotifyAfterRestore`; a separate tick is now cleaner, not a correctness requirement); (3) skip when the owner changed (a refresh during an account-switch cancel invalidates providers while boxes swap); (4) share ONE generic data-refresh listenable with Phase 1b/OI-279 (its draft wants `resumePullTick`; D7 bumps `restoreCompletedTick`, contradicting its own requirement 4); (5) add a real test seam - `restoreFromCloudForUser` in `SyncHarness` always returns `failed('No authenticated user')` at `sync_service.dart:1886` because `SupabaseClient(url,key)` has no session.
- **Verified**: 2026-10-04 - code read, NOT reproduced on a device. Premise 1 (cold start): `splash_screen.dart:312` routes every authenticated cold start to `/restoring`, which starts a FULL `restoreFromCloudForUser()` and, only `if (result.succeeded)`, runs `_healAfterRestoreInBackground` -> `bumpRestoreCompleted()` (`restoring_screen.dart:327-334`, `heal_after_restore.dart:74`). Premise 2: `_safeRestoreOp` (`sync_service.dart:2681-2714`) swallows every per-op error AND timeout, so a failing step never makes the restore `failed`; single-call faults fall back to the legacy fan-out; the other `failed` returns (`:1886` no user, `:1911` openForUser) are zero-write; `cancelInflightRestore` has two callers, both in `restoring_screen.dart:143,223` for new/mid-onboarding users (nothing to refresh). So the founder's outage mornings (`restore_started` 05:48Z and 06:24Z with no `restore_completed`) were a restore that never RETURNED (process kill or a hang - un-ceilinged candidates: `ensureFreshToken` at `:1925` outside the try, `SubscriptionService.refreshFromSupabase` at `:2052`). Unreproduced; needs OI-293-style evidence.
- **Identified**: 2026-10-03 · filed via mint_oi.sh from branch `swap-cross-device-reconcile`; corrected twice 2026-10-04 from branch `swap-title-and-launch-refresh`

## OI-295 — Schedule writers that pass no WidgetRef (deload_evaluator lift via upsertScheduled; lazy writes in workout_schedule_read_service) can change today's row without invalidating todayWorkoutProvider, leaving Home's Today card and insight stale until another invalidation

- **Status**: OPEN
- **Blocked on**: an audit of every ref-less schedule writer (which can touch TODAY's row, and when they run) and a choice of signal (a ref-free invalidation hook vs `restoreCompletedTick`-style notifier); overlaps OI-294.
- **Verified**: 2026-10-03 - code read, not reproduced: `lib/core/services/deload_evaluator.dart:223` calls `WorkoutWriteService.instance.upsertScheduled(...)` with no `ref`; `upsertScheduled` invalidates only `if (ref != null && onInvalidate != null)` (`lib/core/services/workout_write_service.dart:661`); lazy writes in `lib/core/services/workout_schedule_read_service.dart:~278-577` (round-6 review of swap-cross-device-reconcile v6). The Home insight is now exactly as stale as the Today card in these cases (it watches `todayWorkoutProvider`).
- **Identified**: 2026-10-03 · filed via mint_oi.sh from branch `swap-cross-device-reconcile`

## OI-301 — No gate stops a stray file at the repo root: existsSync (14 bytes of junk) and build_log.txt (a Gradle console capture) were both committed and sat on main

- **Status**: OPEN
- **Blocked on**: its own plan + review (a new `scripts/check_*.dart` gate is platform tier: two plan-review rounds, and CLAUDE.md §4.4 rule 24's mutation-proven test, `docs/audit/gate_test_ledger.yaml` entry and wiring); the plan must first settle what is legitimate at the root, see below. Kept out of the OI-282 batch because adding it there would restart that batch's review (§4.12.1).
- **Verified**: 2026-10-03 - `git ls-files` at the repo root listed both: `existsSync` (14 bytes, content `M1 js isFile-`, added by `987ce09b` / PR #68; the content matches a mutation-log line in `docs/reviews/deploy-token-path-bpass.md`, so most likely an unquoted `->` in an echo) and `build_log.txt` (143 bytes, a `flutter build apk` console capture added by `0b609654` on 2026-03-31, referenced nowhere). A search of `scripts/check_*.dart`, `scripts/pre-commit.sh`, `scripts/pre-push.sh` and `.github/workflows/test.yml` for any root-file check found none (a grep, not an exhaustive proof). Both files are removed by the OI-282 batch (branch `oi282-blast-radius-globs`).
- **Identified**: 2026-10-03 · filed via mint_oi.sh from branch `oi282-blast-radius-globs`

The repo root has no allowlist, so a command that writes a file there (a stray shell redirect, a build log) is committed by the next `git add -A` and nothing objects. Fix shape: a `check_repo_root_allowlist.dart` pre-commit and CI gate that fails when a tracked root-level path is not in a short allowlist, run warn-only first (§4.11). The root FILES are easy (21 today: everything `git ls-files | grep -v /` lists except those two). The open question is the root DIRECTORIES: HEAD tracks 21 (`.claude`, `.github`, `.opencode`, `.preview`, `alerts`, `android`, `assets`, `backups`, `docs`, `integration_test`, `lib`, `memory`, `node_modules` (142 tracked files), `remotion`, `screenshots`, `scripts`, `supabase`, `telegram-bot`, `test`, `testing`, `web`), and whether `node_modules/`, `remotion/`, `screenshots/`, `testing/`, `.preview/` and `.opencode/` belong at the root is a repo-policy question the plan has to answer before an allowlist can name them or exclude them.
## OI-302 — Restore keeps the OLDEST cloud workout_logs row for a date completed twice under different names (orderBy created_at, additive local-wins), so the completed card, receipt and now the heal-aligned row show the older session's name

- **Status**: OPEN
- **Blocked on**: a decision: pick the NEWEST row per date (`logged_at`) or keep the oldest; changes which name/duration the completed card and receipt show for double-completed dates, so it needs its own plan. Not blocking OI-284 (the heal follows the card).
- **Verified**: 2026-10-04 - code read: `_restoreWorkoutLogs` (`lib/core/services/sync/sync_workout.dart:790-841`) fetches `orderBy: 'created_at'` ascending and skips any date whose `wlog_<date>` already exists locally, so the FIRST (oldest) cloud row for a date wins; the push upserts on (user_id, date, workout_name) (`:157-195`) so a re-finish under a new name leaves two cloud rows. Found by round-1 review of swap-title-and-launch-refresh v1.
- **Identified**: 2026-10-04 · filed via mint_oi.sh from branch `swap-title-and-launch-refresh`

## OI-303 — Delete the disable_completed_title_heal kill switch and its closed-path after the founder's on-device check of OI-284 (Section 4.6.4: old path removed in the batch that rolls the gate)

- **Status**: OPEN
- **Blocked on**: the founder's on-device check of OI-284 (APK from main, observe the Oct 1 row title on the Android phone after a restore). Ratified in chat 2026-10-04 ("ok proceed") as the schedule for CLAUDE.md 4.6.4: the opt-out kill switch stays until that check, then the old (heal-off) path is deleted in the batch that rolls the gate.
- **Verified**: 2026-10-04 - code read: the kill switch is `SyncFlags.completedTitleHealEnabled` (`lib/core/services/sync_flags.dart`, configBox `disable_completed_title_heal`), read in `SyncService.shouldHealAfterRestore` and `SyncService.healCompletedTitlesAfterRestore`. The batch that closes OI-284 must delete: the flag getter, both reads, the kill-switch and flag-closed tests in `test/contracts/completed_title_follows_log_test.dart`, the mutation-proof M8/M9 rows, and the flag mentions in the diagnose-doc d4a7e1, `lib/core/services/CLAUDE.md` and the SoT registry notes. If the device check shows the heal did not fire (wlog source `cloud_restore_completion`), do NOT delete: re-plan OI-284 first.
- **Identified**: 2026-10-04 · filed via mint_oi.sh from branch `swap-title-and-launch-refresh`

## OI-318 — A 127 s cold-start restore on 2026-10-06 (per-op 9-41 s, two 45 s ceilings) was never diagnosed: no query_logs or get_advisors evidence was taken inside that window; reopen if a restore over 60 s recurs

- **Status**: OPEN
- **Blocked on**: a recurrence: a restore over 60 s on any device AND `query_logs` / `get_advisors` evidence taken inside that window (the phone's network and Supabase cannot be told apart afterwards). Not a defect with a known cause; the ledger entry F6 in `docs/audit/streak-freeze-restore-ownership.closure.yaml` is `upstream_blocked` on this.
- **Verified**: 2026-10-06 - `client_errors` for the founder's cold start at 06:45 IST: `restore_completed total_ms=127281`, per-op `restore_op_done` 9-41 s with two 45 s ceilings; the same restore's single-call data ops took 0-355 ms, so the time was spent on the legacy per-op reads, not the single-call bundle. `get_advisors` shows current state only. No IO-budget exhaustion was established (see `feedback_mistake_get_project_status_blind_to_io_throttle.md` before reading `get_project` status as health).
- **Identified**: 2026-10-06 · filed via mint_oi.sh from branch `claude/avya-streak-data-check-b506de`

## OI-319 — current_streak_weeks is a lifetime counter that never resets when the daily streak breaks (founder decision A, 2026-10-06): a reset-on-break rule is a new product feature and would have to remove the field from monotonicProgressFields

- **Status**: OPEN
- **Blocked on**: a founder product decision (not scheduled): today `current_streak_weeks` only ever goes up (`completeWorkout`, `lib/features/train/providers/train_provider.dart`, is its only runtime writer; a restore never lowers it since 2026-10-06, `monotonicProgressFields` in `lib/shared/repositories/user_repository.dart`). If a break in the daily streak should reset the weeks, that is a new rule with its own plan, and it must remove the field from `monotonicProgressFields` again.
- **Verified**: 2026-10-06 - code read: no code path resets the field except the debug-only `simulation_service.dart` reset; badge readers (`badge_service.dart` 4/8/12-week badges) and the AI snapshot (`ai_snapshot_builder.dart`) read it as a lifetime count. Founder decision A, 2026-10-06 ("lifetime counter, restore never lowers it").
- **Identified**: 2026-10-06 · filed via mint_oi.sh from branch `claude/avya-streak-data-check-b506de`

## OI-316 — The progress-photos bucket and its SELECT/DELETE/INSERT policies have no repo migration, and no recurring live check detects a dashboard edit of them (the OI-283 class)

- **Status**: OPEN
- **Blocked on**: a plan for a recurring catalog check (a catalog-snapshot test in CI or a nightly cron) and the founder's call on where it runs.
- **Verified**: 2026-10-06 - the B1 live evidence (E10) lists nine INSERT policies on `storage.objects`, three of them duplicates per bucket, none created by a repo migration; the avatars, banners, chat-media and coach-media policies were also made in the dashboard. B1's live-verify file catches a wrong policy once, at apply time; nothing recurring does.
- **Identified**: 2026-10-06 · filed via mint_oi.sh from branch `progress-photos-b0`

Residual (iv) of the B1 plan's D1, the OI-283 class: a dashboard edit of the progress-photos policies (a new permissive INSERT policy, a widened UPDATE policy) would silently reopen the door B1 closes. Propose a scheduled catalog snapshot compared with a committed expectation.

**OI-348 Landing 3c (2026-11-26).** The free weekly cap lives in a trigger on `storage.objects` (`trg_progress_photo_object_cap`): a dashboard edit or a Storage platform migration that drops it leaves every free user UNCAPPED with no alert (migration 154's policy conjunct failed closed; this fails open). The live verify (`test/sql/progress_photos_free_weekly_cap_live_verify.sql`, C3) catches it once, at apply time; the recurring check this OI asks for should include the trigger. The trigger fires on INSERT only, so a bucket UPDATE policy (none exists today) would let a free user MOVE an object into this week (a rename or a bucket change of another object) past the cap: the catalog check this item asks for must flag any UPDATE policy on the bucket too (Hermes seat A, 2026-11-26).

## OI-323 — weekly-report has no server-side per-day cap for PRO: consume_quota runs only for non-PRO (weekly-report/index.ts:716), so the client once-per-IST-day cap is bypassed by a direct API call or a second device and each call is a thinking-on Gemini call - product decision needed on a PRO cap

- **Status**: OPEN
- **Blocked on**: a FOUNDER product decision: cap PRO weekly reports per IST day (and at what number) or accept the client-only cap; PRO is "20 AI messages a day, NOT unlimited" elsewhere, so a server rule is consistent. Then a `consume_quota` call for PRO in `weekly-report/index.ts`.
- **Verified**: 2026-10-08 - read `supabase/functions/weekly-report/index.ts`: the free gate (`!hasPro && !isFirstReport` -> 403) runs before Gemini and `consume_quota('weekly_report_free', 'epoch')` runs only for `!hasPro` (:716); a PRO caller has no ledger row at all. Found by the issue #78 batch (diagnose `d7b2e5`, review `docs/reviews/weekly-report-issue78-review.md`).
- **Identified**: 2026-10-08 · filed via mint_oi.sh from branch `issue78-closeout`

Issue #78 capped the SCREEN (PRO-only silent refresh, at most once per IST day, one call at a time), which is a client rule only: a direct `functions.invoke('weekly-report')`, a second device, or a reinstall each makes another `MODEL_PRO` thinking-on call with `maxTokens: 4096` and `retries: 2` (up to 3 Gemini attempts). Nothing server-side bounds a PRO user. Shape of a fix: `consume_quota('weekly_report_pro', <IST day window>, cap)` for `hasPro`, fail closed on a ledger error like the free meter, 429 with a coach-voice message, plus the client mapping; same pattern as `pro_media_daily_caps` in `supabase/functions/CLAUDE.md`. Owner decision first: the number.

## OI-324 — SupabaseService.callFunction has no timeout of its own (supabase_service.dart:395-441; _invokeRaw is a bare functions.invoke and retryColdStart retries 502/503/504 three times): every Edge Function caller can hang for minutes, only the Weekly Report screen now bounds its call (120s)

- **Status**: OPEN
- **Blocked on**: none - an engineering choice (a default timeout inside `callFunction` / `_invokeRaw`, with a per-call override for the slow AI endpoints), then a behavioral test with a never-completing invoker.
- **Verified**: 2026-10-08 - read `lib/core/services/supabase_service.dart:395-441` (`callFunction`), `:453-458` (`_invokeRaw`, a bare `client.functions.invoke`), `:507-560` (`retryColdStart`: 502/503/504 retried 3 times, 2s/6s/12s) and `functions_client-2.7.1/lib/src/functions_client.dart:118-270`; `grep -n timeout supabase_service.dart` shows timeouts only on the token refresh (20s). Found by the round-3 review of issue #78.
- **Identified**: 2026-10-08 · filed via mint_oi.sh from branch `issue78-closeout`

Every Edge Function call from the client can wait on a stalled socket or a gateway 504 for minutes (an estimate, assuming ~150s per attempt, was NOT measured). Issue #78 bounded only the Weekly Report call (`.timeout(WeeklyReportCallGate.callTimeout)`, 120s); the other callers (ai-proxy chat, food/scan, restore, payments) are unbounded and several hold a spinner or an in-flight flag while they wait. Fix shape: a default timeout in `callFunction` that the slow AI endpoints override, mapped to a friendly error, with the retry loop counted inside the bound. Care: `ai-proxy` has its own retry budget `[2000, 6000, 12000]` (diagnose `c01d57`) and a restore may legitimately run long, so the number is per endpoint, not global.

## OI-325 — Profile weekly-report card still says 'Weekly AI Report' (profile_content.dart:322) and the Profile row title says 'Weekly Report' (wardroom_copy.dart:271) while the screen is now Coach's Weekly Dispatch - one agreed name needed across the Profile entry points, the paywall feature string and notification/inbox text

- **Status**: OPEN
- **Blocked on**: a FOUNDER copy decision: the one name for this feature across Profile, the paywall and notifications (the screen is now "Coach's Weekly Dispatch"; the Profile row says "Weekly Report"; the Profile card says "Weekly AI Report"). Then a `WardroomCopy` constant and a source-grep test.
- **Verified**: 2026-10-08 - `grep -rn "Weekly AI Report\|Weekly Report" lib/` after the issue #78 merge: `profile_content.dart:322` ('Weekly AI Report'), `wardroom_copy.dart:271` (`profileReportsTitle = 'Weekly Report'`), `paywall_sheet.dart:151` (`case 'Weekly AI Report'` subtitle map, which the screen's old and new feature strings never matched). Not re-checked against notification/inbox copy.
- **Identified**: 2026-10-08 · filed via mint_oi.sh from branch `issue78-closeout`

Left out of issue #78 on purpose and then not surfaced: the batch renamed the SCREEN's card title and paywall feature string and I judged the Profile row a navigation label to leave alone; the round-2 reviewer found `profile_content.dart:322` separately and I classed it as "a separate feature label" without asking you. Under CLAUDE.md section 4.2 that should have been fixed in the batch or put to you at the time; it is filed now. Also check `lib/features/profile/screens/profile/profile_content.dart` for the card's tap target and `paywall_sheet.dart:151` so the paywall subtitle matches the renamed feature string (today it matches neither the old nor the new one).

## OI-326 — Restore-after-sign-in cost with the paged Edge Function (v10) is unmeasured: about 13 sequential requests and no client timeout of its own - needs one phone restore, then compare per-request rows with live count(*)

- **Status**: OPEN
- **Blocked on**: the founder: one sign-out/in on the upend account (a fresh restore against Edge Function v10) - I cannot trigger a phone restore. Then read the per-request `rows` log line from the function logs and compare each count with a live `count(*)` for that user, and read `restore_step_done` / `restore_completed` from `client_errors` against the baseline.
- **Verified**: 2026-10-09 - read the closure ledger entry `RESTORE-TRANSPORT-NO-TIMEOUT` in `docs/audit/streak-freeze-restore-ownership.closure.yaml` (baseline read-only 2026-10-06: the last 8 single-call restores took 15,034 to 127,281 ms; the paged function went live 2026-10-07 as v10). NOT re-measured since.
- **Identified**: 2026-10-09 · filed via mint_oi.sh from branch `claude/avya-streak-data-check-b506de`

Priority: MEDIUM, not a go-live blocker. Today the restore is bounded only by the restoring screen's 15 s / 30 s hint and its CONTINUE escape. The paged Edge Function makes about 13 more sequential requests and the client call has no timeout of its own (the general gap is OI-324). This item closes as `verified_clean` with the measured cost once one restore has run against v10; if the numbers are bad, the fix is a timeout plus fewer sequential requests. Moved here from the streak closure ledger so the board shows it.
## OI-327 — Weekly streak never resets when the daily streak breaks: current_streak_weeks only goes up (server GREATEST since migration 156) - product decision whether a broken daily streak should reset the weeks, then a migration plus a monotonicProgressFields change

- **Status**: OPEN
- **Blocked on**: a founder product decision: should a broken daily streak reset `current_streak_weeks`? Today it never goes down.
- **Verified**: 2026-10-09 - read `docs/plans/streak-freeze-restore-ownership-addendum-a.md` ("Not in this addendum": ledger `WEEKS-RESET-FEATURE`, `blocked_on_user`). The server rule is GREATEST since migration 156, merged in PR #90.
- **Identified**: 2026-10-09 · filed via mint_oi.sh from branch `claude/avya-streak-data-check-b506de`

Priority: LOW, not a go-live blocker. Since slice C1 neither the server nor restore can lower `current_streak_weeks`, so a user whose daily streak breaks keeps their weeks. If the product wants a reset, it needs a new migration (the RPC is GREATEST today) AND removing the field from `UserRepository.monotonicProgressFields`, and the dev simulation reset (`simulation_service.dart:134-136`) then works as intended. Until decided, the behaviour is "weeks only go up".
## OI-328 — One-off production credit of the 2026-09-14 week for user d7a67a37 (counted week lost to the first-session marker bug fixed in slice D) - a data correction needing its own explicit go

- **Status**: OPEN
- **Blocked on**: an explicit founder go: it is a live production write to one account. Not a code change.
- **Verified**: 2026-10-09 - read the plan (`docs/plans/streak-freeze-restore-ownership-addendum-a.md` slice D defect: the first session of a week stamps the marker so the qualifying session never counts). NOT re-queried: whether the 2026-09-14 week is actually missing for user d7a67a37-0b05-4f0a-b13c-388bff3cb59b must be read from the live `user_progress` row before any write.
- **Identified**: 2026-10-09 · filed via mint_oi.sh from branch `claude/avya-streak-data-check-b506de`

Priority: LOW, no go-live impact (one account). Slice D fixed the counting rule going forward; it does not back-fill weeks already lost. If the founder wants this week credited, the steps are: read the live row, state the exact UPDATE, run it in a transaction that returns the before/after, and get a separate go (CLAUDE.md section 4.3, live prod needs its own authorization). The value to correct is `user_progress.current_streak_weeks` (with `last_counted_week_key` left alone).

## OI-329 — water_logs still takes about 54 updates per day after the sync-load batch (602 in 11 days on about 50 rows, only a 34% drop): the send-only-changed skip is not holding for water, or older app builds still push it

- **Status**: OPEN
- **Blocked on**: none, fixable now; start by reading `_syncWaterLogs` and the live water rows
- **Verified**: 2026-10-09 - live `pg_stat_user_tables` (snapshot 3, `docs/audit/2026-09-oi237-io-measurements.md`): `water_logs` n_tup_upd went 1765 to 2367 between 2026-09-28 08:26 UTC and 2026-10-09 12:40 UTC, which is 602 updates in 11.18 days (53.9/day), while n_live_tup moved 41 to 50 (13 inserts). The same table ran 81/day in the 31-hour window before the batch.
- **Identified**: 2026-10-09 · filed via mint_oi.sh from branch `oi237-closeout`

The day-swapper + sync-load batch (OI-237) set out to stop re-sending unchanged rows. The headline tables (scheduled_workouts, template_exercises, workout_logs, streaks, weight_logs, workout_templates) fell 97 to 100 percent and workout_schedule_completions fell 81 percent. Water fell 34 percent.

`docs/architecture/sync.md:187` lists water as covered (`sync_water_payload_hash_index`, kill switch `disable_water_hash_skip`, `_syncWaterLogs` at `lib/core/services/sync/sync_nutrition.dart:477` on branch oi348-slot-sync, `:457` before it), and `:208` records that `updated_at` on water defeats SERVER-side suppression, so for water only the client skip can help. Two explanations, and the counters cannot tell them apart:

1. Older app builds (the +46 and +47 AABs and pre-batch APKs) still push every water row on every nutrition pass.
2. The skip fingerprint for water includes something that changes on each pass, so the new code re-sends too.

First moves: read `_syncWaterLogs` and its fingerprint thunk; read the live `water_logs` rows (about 50) grouped by user and by `updated_at` day to see whether the writes come from one or two accounts; confirm `disable_water_hash_skip` is not set on a tester's device. Done when a later snapshot shows water at or below about 10 updates/day with the +48 build on the active devices.

## OI-330 — workout_log_exercises updates rose from about 5 to about 62 per day across the day-swapper window (695 updates, 685 non-HOT so they rewrite indexes): cause unknown, migration 151's insert path and the exercise-log tombstone drain (OI-307, OI-312) are the first suspects

- **Status**: OPEN
- **Blocked on**: none, but it needs a diagnosis first (writers and readers named by file:line) before any fix
- **Verified**: 2026-10-09 - live `pg_stat_user_tables` (snapshot 3, `docs/audit/2026-09-oi237-io-measurements.md`): `workout_log_exercises` n_tup_upd went 533 to 1228 between 2026-09-28 08:26 UTC and 2026-10-09 12:40 UTC, which is 695 updates in 11.18 days (62/day), against 7 in the 31 hours before it (5.4/day). n_tup_hot_upd moved only 532 to 542, so 685 of the 695 were NON-HOT (they rewrite index entries). n_live_tup 207 to 235; inserts 24 to 167.
- **Identified**: 2026-10-09 · filed via mint_oi.sh from branch `oi237-closeout`

Not a target of the day-swapper batch; found while reading snapshot 3. Migration 149 puts the identical-update suppressor on this table (`supabase/migrations/149_sync_noop_suppress_completed_guard_sync_epoch.sql:104-106`), and a counted update is one the trigger let through, so these 695 changed at least one column. The same window contains migrations 150, 151 and 155, which all change this table's insert, upsert or delete path (`150_workout_log_exercises_tombstone_delete.sql`, `151_workout_log_exercises_delete_trigger_insert_path.sql`, `155_wle_single_live_summary.sql`), and the board already records the delete drain missing its arbiter (OI-312) and a second live summary row appearing when a set count changes (OI-307).

Candidates, none verified: the tombstone drain re-sending, the summary row being rewritten whenever its set count changes, or the client exercise-log push not skipping unchanged rows. First moves: name every writer of this table by file:line, then read which columns differ for a bounded sample of recently updated rows (one small query, not a scan). Done when the cause is named and either fixed or shown to be a one-off, and a later snapshot reads at or below about 10 updates/day.

## OI-331 — No detector for leftover background processes: a helper agent's unbounded until-grep wait loop ran 46 hours unnoticed because its regex could never match, and the batch-close hook does not list stray child processes

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-10-09 - found live: two bash process pairs (PIDs 1216/2848 and 21992/19184) had run `until grep -qE "All tests passed|Some tests failed|^Failed to" <task>.output; do sleep 5; done` for about 46 hours. The watched file's last line was `All other tests passed!`, which that pattern cannot match. They were children of a Task-20 implementer agent that stayed "running" 46.4 hours until they were killed. Cost was negligible (a 5-second file read); nothing else was touched.
- **Identified**: 2026-10-09 · filed via mint_oi.sh from branch `oi237-closeout`

Origin of the class: `feedback_mistake_schedulewakeup_misuse_for_background_tasks.md` (12th instance) and `feedback_kill_zombie_processes.md` (the founder's 2026-09-27 decision to build a warn-only detector).

Proposed shape, not designed: a new row in the Stop hook (`scripts/batch_close_hook.dart`, CLAUDE.md section 5) that lists live `bash`/`sh`/`dart`/`flutter` processes older than about 30 minutes whose command line is an `until` or `sleep` loop, or that are children of a finished agent. WARN only, fail open, kill switch like its siblings, `Get-CimInstance Win32_Process` on Windows. Also add to `docs/agent_brief_preamble.md` that a subagent never starts an unbounded wait loop and wraps any wait in `timeout`. Done when the hook row exists with a mutation-proven test (CLAUDE.md section 4.4 rule 21) and the preamble carries the rule.

## OI-332 — weight_logs and sleep_logs pushes send explicit nulls for notes, quality, bed_time and wake_time: the body_measurements blanking class (c8a4d1) is latent there while no second writer sets those columns

- **Status**: OPEN
- **Blocked on**: none today; becomes a defect the day any writer sets `weight_logs.notes` or `sleep_logs.bed_time` / `wake_time` / `notes` on a row another device also pushes
- **Verified**: 2026-10-11 - live read-only counts on project `dedsavbjuwgarrhphgnl`: `sleep_logs` 0 rows; `weight_logs` 69 rows, 0 with a non-null `notes`. Code: `lib/core/services/sync/sync_health.dart:232-233` (the weight payload carries `notes: log['notes']`) and `:337-341` (the sleep payload carries `quality`, `bed_time`, `wake_time`, `notes`); no `lib/` file outside the sync layer sets `bed_time` or `wake_time` (grep).
- **Identified**: 2026-10-11 · filed via mint_oi.sh from branch `coach-measurement-entry` (a finding of both L2a B-pass reviewers, triaged here instead of left as a sentence)

The class is diagnose `c8a4d1` / debugging bug class 2.100: a Map upsert body that carries an explicit null ASSIGNS NULL, while an absent key leaves the column alone (PostgREST merge-duplicates; asserted by repo precedent, never observed live), so a device that does not hold a column blanks the value another device wrote. L2a fixed `body_measurements`, whose day record is a SPARSE accumulation (the coach logs one site per call), so a null there is structural. The two sibling pushes use the same pattern: `_syncWeightLogs` sends `notes`, `_syncSleepLogs` sends `quality`, `bed_time`, `wake_time` and `notes`, nulls included.

Why it is latent and not fixed now: both records are one atomic entry per day (no partial accumulation), no in-repo writer sets `weight_logs.notes` or `sleep_logs.bed_time` / `wake_time`, and the live tables hold no value in those columns, so there is nothing for a null to blank today. Changing two high-traffic sync domains (weight has 69 live rows) with no reachable victim would add risk for no gain. The trigger is a NEW writer: a notes field on the weight or sleep sheet, bed / wake capture, or the Telegram bot (out of repo; `body_measurements` already shows it writes this table family) filling those columns.

Obligation on whoever adds that writer, BEFORE it ships: move the push to the `measurementMergeSafeBody` shape (send only the columns the device holds), keep the skip fingerprint over the legacy-shape payload so an upgrade or a toggle re-pushes nothing, ship a kill switch, and pin it with a stub-cloud-model test like `test/sync/body_measurement_push_merge_safe_test.dart`. Done when the first such writer lands with that change, or when the pattern is removed from both pushes.

## OI-296 — Coach progress tools read long windows unpaginated: getProgressSummary's workout_log_exercises and nutrition_logs selects (and getNutritionHistory's item fetch) silently cap at PostgREST's 1,000 rows

- **Status**: OPEN
- **Blocked on**: founder-owned checks only. The code merged as L1b (PR #93, merge 60724824, code commit 9e8b6d09, 2026-10-09; closure ledger rows T4-T7) and was deployed with the founder's approval on 2026-10-09 at about 18:55 IST (live versions read 2026-10-11: ai-proxy v93, weekly-report v35, weekly-recalc v28, pr-detection v20, i-see-you-callout v13). The deploy check rows D1-D5 in `docs/audit/coach-history-correctness-tools.closure.yaml` are not recorded yet. Flip to CLOSED when they are.
- **Verified**: 2026-10-03 by source read + live SQL: `getProgressSummary.ts:60-64` and `:79-83` are plain `.select()` with no `.range`/`.limit`; `_shared/paged_fetch.ts`'s header documents PostgREST's 1,000-row cap as a silent HTTP 200 (measured 2026-08-01) and no coach tool imports it. **Exposure is latent today**: the heaviest user has 212 `workout_log_exercises` rows.
- **Identified**: 2026-10-03 · filed via mint_oi.sh from branch `coach-progress-review`
- **Why**: with `periodDays` up to 365, a heavy user (≈ 5 days × 8 exercises ≈ 1,000 rows by ~25 weeks) gets silently undercounted workouts, volume and nutrition days — the coach then states them as fact. `getNutritionHistory`'s `.in("log_id", ids)` also grows the request URL with the id list.
- **Fix** (spec v3 L1): page each long read with `.range()` (≤ 1,000 per page, unique order `date, id`, N-page cap, `truncated` only when the last allowed page is full); chunk `getNutritionHistory` item ids (≤ 100 per request, the URL limit); bucket exercise rows by the `wlog_<istDate>` id, not `completed_at` (which is the last-edit time) or UTC slices; verify `getPRTimeline`'s `.limit(50)` ordering. Lands with OI-307 and OI-308. Regression: > 1,000-row, long per_day range, edited-old-log and 00:15-IST fixtures; each mutation-proven.

## OI-297 — Body measurements have no input UI, no history view and no cadence prompt: the only entry is typing to the coach (0 rows live) (the 4-site list was hard-coded in 8 places until L2a made it one registry)

- **Status**: OPEN
- **Blocked on**: none (L2a, the merge-safe push and one site registry, merged 2026-10-11; the remaining landing is L2b — sheet, flag `enable_body_measurements`, entry points — which needs its own §4.12 ×2 plan review before code, and OQ-L2a decided before the flag flips)
- **Verified**: 2026-10-03: `HealthWriteService.logMeasurement` has ONE call site (`conversational_log_handler.dart:163`, fed by the model's `<ICBF_LOG>` tag); `progress_comparison_screen.dart:16-17` says "no measurements UI yet"; the onboarding baseline snapshot stores `measurements: null` (`stat_snapshot_service.dart:213`); live `body_measurements` = 0 rows / 0 users; the site list is hard-coded at `conversational_log_handler.dart:158`, `ai_coach_provider.dart:1616`, `ai_snapshot_builder.dart:1622`, `sync_service.dart:2470`, `sync_health.dart:278-281`, `ai-proxy/index.ts:983`, `ai-media-proxy/index.ts:735` and the DDL.
- **Identified**: 2026-10-03 · filed via mint_oi.sh from branch `coach-progress-review`
- **Why**: the coach cannot judge body-composition change without girth data, and the only way in is a chat message (which, I infer, spends one of the 7/20 daily chat units — untested). A site added in one list but missed in `sync_health.dart:278` would stay device-only (writer/reader drift).
- **Scope (founder, 2026-10-03)**: the existing four sites, **no cloud schema change**. Fix: one site registry (Dart + TS twin + parity test against the sync payload and `live_schema_columns.json`), a batch writer (one fan-out per save), `BodyMeasurementsSheet`, a Home "due" banner in the mounted banner stack (`home_screen.dart:468-470`; NOT `PatternDetector`/`InsightCard`, which render nowhere — OI-304), a link inside the Weight sheet, Progress Comparison "Add measurements" + then-vs-now deltas, an action chip in chat that opens the sheet without sending a message, a week-1 baseline prompt. Not PRO-gated. Round 1 also found the push sends null sites (`sync_health.dart:276-283`), so a second device can blank a first device's values — L2 omits null sites and null `notes` UNGATED (a writer bug fix). **Recorded residual:** old APKs and the Telegram bot writer (dormant `telegram-bot/` code, OI-476) still push nulls, and a same-day edit never reaches a device that already holds that date (restore skips present dates, `sync_health.dart:508`; pull fills only local nulls, `sync_service.dart:2452-2482`). A server-side guard is founder question OQ-L2a (0 measurement rows exist today). Constraints: nothing on the post-workout completion screen; no new push.
- **Progress (2026-10-11)**: **L2a shipped** (PR #99, merge fdd89da6; plan `docs/plans/coach-measurement-entry-l2a.md`, diagnose c8a4d1, bug class 2.100, closure ledger `docs/audit/coach-measurement-entry.closure.yaml`). The push now sends only the sites a device holds (finite numbers; `notes` only when a String) through one builder, `lib/core/services/sync/measurement_push_rules.dart`; the skip fingerprint keeps the legacy-shape content, so an upgrade re-pushes nothing; the hard-coded site lists became one registry `kBodyMeasurementSites` (Dart constant, TS twin `supabase/functions/_shared/body_measurement_sites.ts`, parity and derivation tests); kill switch `disable_measurement_merge_safe_push` (local configBox, default ON, kept permanently on the oi83 precedent). No UI, no migration, no Edge Function change. **Residuals (ledger rows RESIDUAL-OLD-CLIENTS, RESIDUAL-STALE):** (1) old APKs and the Telegram bot writer (dormant `telegram-bot/` code, OI-476) still push nulls, and a blanking heals only on the next local edit of that date; (2) the push still sends every held site, so a stale held value can overwrite a value another device corrected (0 live rows today). **L2b obligations (plan §0):** decide OQ-L2a before the flag flips — a server-side BEFORE UPDATE keep-old-on-NULL guard (platform tier; the only fix for residual 1), a client-side per-site pending set (the push sends only sites edited since the last confirmed upload; fixes residual 2), or accept both; `HealthWriteService.logMeasurements` writes edited sites only (notes: null = leave, String = set); `HealthReadService.measurementHistory` + `latestBySite` with the AI snapshot reader re-routed through it; `kBodyMeasurementSpecs` (label, guide line, min/max, inch threshold) keyed by the registry tokens; bounds enforced at the chat parse, the handler and the writer with a NaN-safe check (superseded 2026-10-11 by plan v3.1: no handler tier, the writer is the backstop, plan A5; see the Landing A note below); the sheet offers no clear (clearing needs tombstones, OI-280); OI-304 rides with L2b (superseded 2026-10-11: the deletion is founder decision D2 and plan v3.1 no longer schedules it). The live PostgREST omit-key probe (ledger row PROBE) is founder-owned.
- **Progress (2026-10-11, L2b Landing A)**: the measurement value bounds are built on branch `coach-measurement-sheet` (plan `docs/plans/coach-measurement-sheet-l2b.md` v3.1, three review rounds, record `docs/plan-reviews/coach-measurement-sheet.md`; diagnose `7c3e9a`; closure ledger `docs/audit/coach-measurement-bounds.closure.yaml`). `kBodyMeasurementSpecs` (chest 60-200, waist 50-200, hips 60-200, arms 20-70 cm) is enforced at the chat parse, the writer (on the value rounded to 0.1 cm) and the reader (`HealthReadService.measurementHistory` / `latestBySite`, which the AI snapshot now uses); a rejection emits `measurement_value_rejected`; no kill switch (founder decision D6). The defects with an evidenced producer: an absurd finite value reached the coach as fact, a wrong-typed model field (a String `value_cm` survives the proxy) threw out of the chat parse and replaced the shown reply with the error bubble, and a future-dated record from a wrong device clock shadowed real values. A stored NaN or Infinity (it makes `buildAiContext` throw, which would stop every chat context build and every snapshot push) is a latent hazard with no in-repo producer today: the proxy turns an Infinity into null and a bare NaN fails its JSON parse; Landing B's sheet parses user text with `double.tryParse` (which accepts `NaN`, `Infinity` and `1e999`), but its input formatter keeps only a leading digit prefix, so the field cannot produce a non-finite value (corrected in Landing B; the guard is defence in depth). B-pass 2026-10-11 (docs/reviews/coach-measurement-sheet-bpass.md): the reader judges and returns the value rounded to 0.1 cm, a wrong-typed value of a registered site emits `side=wrongtype`, `latestBySiteOf` asserts its newest-first input, and `PendingLogAction` ids are unique per action. Landing B (the dark sheet, flag `enable_body_measurements`, Home banner, Weight-sheet link) and Landing C (Progress Comparison card, chat chip) are separate landings of the same plan and each gets its own review round against the merged A. The sync push is NOT bounded here: a finite out-of-range value already held locally is still pushed (ledger row LEGACY-PUSH, decision D8: bounded in L2c with the per-site pending set; L2c exists only if OQ-L2a is decided for that set). The same L2c edit must replace the two casts in `_syncMeasurements` (`log['date'] as String?`, `log['created_at'] as String?`, `sync_health.dart:277,280`): a record whose date is not a String throws there and ends the whole body_measurements push pass at that key (no in-repo writer produces one; platform-tier file, so not touched at account tier). **Progress (2026-10-12, L2b Landing B)**: the dark measurements sheet is built on branch `coach-measurement-sheet-ui` (plan `docs/plans/coach-measurement-sheet-ui.md` v3.1, three review rounds, record `docs/plan-reviews/coach-measurement-sheet-ui.md`, closure ledger `docs/audit/coach-measurement-sheet.closure.yaml`): `HealthWriteService.logMeasurements`, `BodyMeasurementsSheet`, the Home banner (due and baseline variants), the Weight-sheet link, the chat path's history refresh and the debug-only dev toggle, all behind `enable_body_measurements` (default OFF, `docs/ship_dark_pending_review.yaml`). The flag waits for Landing C (E3 Progress Comparison card, E4 chat chip) because the cut leaves no always-visible door, and for OQ-L2a, OI-310 and OI-305. Not device-checked. **Progress (2026-10-12, L2b Landing C)**: the always-visible door is built on branch `coach-measurement-surfaces` (plan `docs/plans/coach-measurement-surfaces.md` v3, record `docs/plan-reviews/coach-measurement-surfaces.md`, closure ledger `docs/audit/coach-measurement-surfaces.closure.yaml`): the "Body measurements" card on Profile -> Progress comparison (E3, a permanent "Add measurements" button, the latest value and the change since the first entry per site) and the AI Coach chip (E4), both behind the same flag. With Landing C merged the flag waits only for OQ-L2a, OI-310 and OI-305 (and its own full x2 review and B-pass). Not device-checked.

## OI-298 — No effort capture (RIR/RPE): workout_logs.rpe is never written (0 rows live) and no table has a per-exercise effort column - founder decides in or out (progress-review spec §8)

- **Status**: OPEN
- **Blocked on**: founder — DECIDED 2026-10-06: left out of the progress-review initiative ("RIR will become too intimidating for beginners"); kept open on the board at the founder's request to be picked up later. The beginner-safe design (plain-language Easy / Solid / Tough / Max per exercise) is preserved in §8 of `docs/superpowers/specs/2026-10-03-progress-review-design.md`.
- **Verified**: 2026-10-03: `workout_write_service.dart:563` forwards an `rpe` only if given and nothing supplies one; live `workout_logs.rpe` non-null = 0; the `workout_log_sets` columns carry no effort field.
- **Identified**: 2026-10-03 · filed via mint_oi.sh from branch `coach-progress-review`
- **Why**: proximity to failure is the missing half of training stimulus — without it neither autoregulation nor an honest stall diagnosis is possible. Until this lands the athlete state reports `effort: "not_collected"`. Beginners misjudge RIR by several reps, so the spec's proposal is a plain-language per-exercise tap (Easy / Solid / Tough / Max) that does not drive loads during a calibration period.
- **Constraints**: capture must live in the set logger (one optional per-exercise tap; the logger has no exercise-complete event, so the trigger is defined in its spec); the post-workout completion screen takes no data collection, ever (readiness spec decision #1). Needs one column on `workout_log_exercises` (platform-tier migration), sync/restore work, and OI-280 coordination. Experience source: `user_progress.detected_experience_level` (the Hive `detected_experience` key has no writer). Founder chose to keep this OI open for later pickup rather than close it.

## OI-299 — No computed athlete-state digest: the coach has no deterministic multi-month view (weight trend, e1RM, sets per muscle, adherence, coverage, safety flags) to reason over

- **Status**: OPEN
- **Blocked on**: OI-296 (landing L1); landing L3 of the 2026-10-03 progress-review spec (v2 reads through one read-only aggregation function), which needs the §4.12 ×2 plan review before code
- **Verified**: 2026-10-03: the coach assembles history from 5 raw-row read tools in ≤ 3 rounds (`tool-loop.ts:70`) on a thinking-off model; weight is reported only as a first→last delta (`getProgressSummary.ts:149-157`); no tool reads sleep, steps, water, readiness or measurements.
- **Identified**: 2026-10-03 · filed via mint_oi.sh from branch `coach-progress-review`
- **Why**: an LLM eyeballing hundreds of rows is the wrong tool. The industry pattern (e.g. Google's Personal Health Agent: a data-science agent computes, a coach agent explains) is to compute trends deterministically and have the model explain them.
- **Fix**: pure-TS `_shared/athlete_state/` (weight trend, e1RM and stall detection, logged sets per muscle (warm-ups are not recorded), adherence, nutrition, recovery, measurements, deterministic `safety_flags`), per-section coverage + confidence, golden persona fixtures; plus a read-only `getAthleteState` coach tool behind the code constant `ATHLETE_STATE_TOOL_ENABLED = false` (env `DISABLE_*` is a kill switch only). Landmark constants via a TS twin with a Dart↔TS parity test. Known data-quality caveat until OI-281 closes: cloud nutrition can hold deleted meals.
- **Note (2026-10-11, L2b Landing A, ledger row L3-BOUNDS)**: the app now hides measurement values outside `kBodyMeasurementSpecs` at read time (`HealthReadService.measurementHistory`), but this function and the Telegram bot read raw `body_measurements` cloud rows. L3's `measurements` section must apply the same table (a TS twin plus a Dart-to-TS parity test, as for the site list), or a value pushed from an older build would reach the athlete state that the app itself hides.

## OI-300 — Progress Review: a grounded, coach-generated multi-month review (new progress-review EF + progress_reviews table + Reports entry) replacing the Predictions row

- **Status**: OPEN
- **Blocked on**: OI-299 (same landing, L3) of the 2026-10-03 progress-review spec, which needs the §4.12 ×2 plan review before code. The `progress_reviews` migration's live apply and every Edge Function deploy need their own explicit founder go (§4.3).
- **Verified**: 2026-10-03: the only multi-period report is `weekly-report` (7-day window, `weekly-report/index.ts:~166`); Reports offers `WeeklyReportCard` + the Predictions row (`profile_content.dart:~299-345`); chat runs thinking off and only `weekly-report` turns it on (`ai.md:114`).
- **Identified**: 2026-10-03 · filed via mint_oi.sh from branch `coach-progress-review`
- **Why**: a user six months in has no way to get a whole-journey verdict whose numbers are traceable to their data.
- **Fix**: new `progress-review` EF (thinking on, `MODEL_PRO`, structured JSON, a deterministic findings engine so the model never writes a number — placeholder-only validator, template fallback), new RLS-bearing `progress_reviews` table that is also the quota ledger via unique `(user_id, period_key)` (own-row select, service-role writes, FK cascade), Reports card + `/profile/progress-review` screen, predicted-vs-actual scoreboard. Gating DECIDED 2026-10-06: one free lifetime review, then PRO one per IST month; paywall copy becomes "Monthly Progress Review". The `progress_reviews` migration apply waits on an app privacy policy (OI-310). Ships dark behind `enable_progress_review` + server code constants (env vars are kill-switches only).

## OI-304 — InsightCard and DeepAnalysisCard are never mounted: PatternDetector's user-facing insights (incl. bodyweight_trend_nudge) reach no screen, and ai_coach CLAUDE.md names a dead reader

- **Status**: OPEN
- **Blocked on**: founder decision D2 (L2b plan v3.1, `docs/plans/coach-measurement-sheet-l2b.md` section 6: the plan no longer schedules the deletion; choose between mounting the cards and deleting the dead widgets). L2a (merged 2026-10-11) touched only the push and the registry, and L2b Landing A touches neither.
- **Verified**: 2026-10-04 by grep at `4fef03a7`: `InsightCard(` and `DeepAnalysisCard(` appear only as their own constructors (`insight_card.dart:25`, `deep_analysis_card.dart:24`) — never instantiated; `topInsightProvider` (`insight_card.dart:13`) is watched only inside `InsightCard`. Home renders `AiInsightCard` (`home_screen.dart:746`) from `aiInsightProvider`, a different source. `lib/features/ai_coach/CLAUDE.md:41` and `docs/architecture/ai-coach-detail.md:45` name "home `insight_card.dart`" as the reader of `bodyweight_trend_nudge`.
- **Identified**: 2026-10-04 · filed via mint_oi.sh from branch `coach-progress-review` (round-1 review of the progress-review spec, finding D-1)
- **Why**: detectors (e.g. W2.6 `bodyweight_trend_nudge`, kill-switch and all) compute insights no user sees, and the docs claim a reader that does not render — writer/reader drift. A design that routes a new nudge through `PatternDetector` would silently ship nothing.
- **Fix (to decide)**: either mount the card where intended, or delete the dead widgets + the user-facing-only detectors and correct both docs. Regression: a widget/source test that pins the chosen reader.

## OI-305 — Date-of-birth floor is inconsistent (onboarding allows age 10, Edit Profile 13) and sits below the 18 that DPDP children's-data rules key on - age policy needs a founder/counsel decision

- **Status**: OPEN
- **Blocked on**: founder — DECIDED 2026-10-06: keep the current age rules (option C, status quo); SUPERSEDED 2026-10-16 by the Decision below (floor 13). Revisit before the DPDP children's-data obligations commence (reported 13 May 2027) or when OI-310's privacy policy is written, whichever is first. The progress-review spec still gives under-18 and no-DOB profiles a template-only review with no forecast.
- **Verified**: 2026-10-04: `identity_screen.dart:82` (onboarding DOB picker floor = age 10), `edit_profile_screen.dart:676` (floor = 13). Live read-only SQL: 31 profiles with a DOB, 0 under 18, youngest 24; one profile has no DOB.
- **Decision (2026-10-16, founder, in chat)**: the age floor becomes 13 in onboarding (`identity_screen.dart:82`, now 10) to match Edit Profile (`edit_profile_screen.dart:676`); the sign-up consent becomes "by continuing you agree" (the tap on the create-account button, with the Terms and Privacy line above it) instead of the unticked box `sign_in_screen.dart:126` introduced for the Play launch. Counsel's DPDP read still applies to both: a floor of 13 does not meet the parental-consent rule for 13 to 17, and commentary on DPDP section 6 treats a "by continuing" banner as weaker than a ticked box. Profiles already registered under 13 are left alone. The code change is a separate plan-reviewed batch in its own worktree (auth and onboarding are L tier); this entry stays OPEN until it merges. The founder's acknowledgement of this age status quo covers body-measurement entry for the `enable_body_measurements` flip.
- **Progress (2026-10-16, branch `age-floor-signup-consent`, plan `docs/plans/age-floor-signup-consent.md`)**: the code for the decision above is written and reviewed (two plan-review rounds, a two-reviewer B-pass): `lib/core/utils/age_floor.dart` (`kMinAgeYears` 13, `latestAllowedDob`) is the one ceiling of the three date-of-birth pickers (they carried 10, 16 and 13); `ScrollDatePicker` clamps to its `lastDate`; the identity step's CONTINUE refuses a carried-in date of birth younger than 13; email sign-up consent is the "By tapping CREATE ACCOUNT" notice with no checkbox; `AppConstants.termsVersion` is `v2` and the Google / phone fallback stamps `v1` for accounts created before IST midnight of 16 October. Still OPEN: it stays open until the branch is merged and the founder's device check (`DEVICE-CHECK-AGE-CONSENT` of `docs/audit/age-floor-signup-consent.closure.yaml`) is recorded; profiles already registered under 13 are left alone by decision (the published policy says such an account is deleted when learned of); a floor of 13 does not meet the DPDP parental-consent rule for 13 to 17 (counsel); existing accounts are not re-asked about the new policy (OI-346).
- **Identified**: 2026-10-04 · filed via mint_oi.sh from branch `coach-progress-review` (round-1 review, finding C-9/A-11)
- **Why**: the DPDP Act §9 and DPDP Rules 2025 (Rule 10) require verifiable parental consent before processing an under-18's data and bar tracking/behavioural monitoring of children (substantive obligations reported as commencing 13 May 2027 — counsel to confirm). The app tracks weight, food and behaviour and sets calorie deficits, which paediatric guidance discourages for adolescents. The two pickers also disagree with each other.
- **Fix (to decide)**: option A (proposal) — 18+ at sign-up, both pickers aligned (this reverses the earlier 13 → 10 lowering noted at `identity_screen.dart:77-81`), existing under-18 profiles get no deficit, no forecast (including `projectGoalDate`), no AI review; option B — 13–17 with verifiable parental consent and a reduced feature set; option C — status quo (not recommended without counsel). Independently of the choice, the progress-review spec treats under-18 and missing DOB as a template-only review with no forecast; a missing DOB removes nothing else.

## OI-306 — primary_goal_updated_at has zero writers and goal_changed_at is Hive-only (tool_dispatcher), so no server-side record of goal changes exists (0 of 286 snapshots carry it)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-10-04: `goal_changed_at` is written only to the Hive profile at `tool_dispatcher.dart:1298` (goal changes made in Edit Profile do not set it); `grep -rn primary_goal_updated_at lib/ supabase/` finds one reader (`ai_snapshot_builder.dart:1605`, the fallback inside `_getGoalChangedAt`) and no writer; live read-only SQL 2026-10-04: `user_daily_snapshots` 292 rows, 140 carry the `goal_changed_at` key, 0 with a non-null value (286 rows at filing time).
- **Identified**: 2026-10-04 · filed via mint_oi.sh from branch `coach-progress-review` (round-1 review, findings A-6/B-6)
- **Why**: any server-side analysis that should split a user's history at a goal change (cut → bulk) cannot, and a reader of `primary_goal_updated_at` always sees null — writer/reader drift.
- **Fix**: pick one field, write it from every goal-change path (Edit Profile, onboarding, coach tool) and sync it; or delete the zero-writer field and its readers. The progress-review spec does not depend on it (it stores `goal_at_review` per review instead).

## OI-307 — workout_log_exercises keeps a second LIVE summary row when a log's set count changes after sync (set_number is in the natural key), so readers that count or sum summary rows double-count - 44 groups / 99 rows live for one user

- **Status**: OPEN
- **Blocked on**: founder-owned checks only. All three code halves have merged and the one live apply is done. L1a-1: migration 155 (PR #92, merge c07e677a) was applied live on 2026-10-07; its cleanup tombstoned the 55 superseded rows (the youngest push per group kept, founder decision "last sync or write wins", 2026-10-06) and a read-only check afterwards found 0 duplicate groups. L1a-2: the defensive restore (PR #96, merge fdf06564, 2026-10-09) takes effect only on an APK built from main at or after that commit. L1b: the readers (PR #93, merge 60724824) were deployed with the founder's approval on 2026-10-09 at about 18:55 IST (live versions read 2026-10-11: ai-proxy v93, weekly-report v35, weekly-recalc v28, pr-detection v20, i-see-you-callout v13). **Flip to CLOSED after both**: the L1b deploy check rows D1-D5 in `docs/audit/coach-history-correctness-tools.closure.yaml` are recorded, and the founder's device restore check (row `DEVICE-CHECK` in `docs/audit/coach-history-correctness-client.closure.yaml`) passes.
- **Verified**: 2026-10-04. Writer: `sync_workout.dart:277-293` builds ONE summary row per exercise per IST day with `set_number = total set count` (`:379`) and upserts it `onConflict: 'user_id,workout_log_id,exercise_id,set_number'` (`:481-484`; unique index `uniq_wle_user_wlog_ex_set`, `082_user_scoped_sync_natural_keys.sql:34`). When the set count changes after a sync, the upsert inserts a NEW row and the old one stays live; the tombstone writer (`:222-229`) targets one exact `set_number`. Live read-only SQL: 44 `(user, workout_log_id, exercise_id)` groups with > 1 live row, 99 rows, 1 user. Server readers that count/sum these rows without dedupe: `getProgressSummary.ts:61,86`, `getExerciseHistory.ts:49`, `getPRTimeline.ts:67`, `weekly-report/index.ts:217`, `i-see-you-callout/index.ts:230`, `pr-detection/index.ts:88` (per-reader impact to be measured in the L1 plan); `restore-user-snapshot/index.ts:197` restores them all.
- **Identified**: 2026-10-04 · filed via mint_oi.sh from branch `coach-progress-review` (round-2 review R2B-1/R2A-2, verified live by the coordinator)
- **Why**: workouts, volume and exercise frequency are over-counted for any user who adds or removes a set after the first sync — the coach and weekly report then state inflated numbers as fact. **Also user-visible on reinstall** (verified 2026-10-06): removed sets stay live in `workout_log_sets` (92 rows / 39 groups live) and `_restoreExerciseLogs` joins every per-set row (`sync_workout.dart:875-887,975-1000`), so removed sets come back after a restore; a delete tombstones only the current-count row, so a surviving duplicate can resurrect a deleted exercise. Still occurring (latest duplicate 2026-09-29). Related class: 3f8a91 (natural-key contract). Plans: `docs/plans/coach-history-correctness-sync.md` (L1a-1 writer: cleanup + single-live trigger), `docs/plans/coach-history-correctness-client.md` (L1a-2: defensive restore) and `docs/plans/coach-history-correctness-tools.md` (L1b: readers dedupe).
- **Fix**: the summary row's natural key must not include a value that changes on edit (key on `(user_id, workout_log_id, exercise_id)` with a migration + live dedupe, or delete the superseded row in the same sync); readers dedupe defensively. Regression: an edit-after-sync fixture that must leave exactly one live summary row; mutation = restore `set_number` in the conflict key.

## OI-308 — getExerciseHistory computes total_volume_kg = weight x reps x sets although reps is cumulative - the triple-count already fixed in getProgressSummary (APK Test 12.6) recurs in the sibling tool

- **Status**: OPEN
- **Blocked on**: founder-owned check only. Fixed in L1b (PR #93, merge 60724824, code commit 9e8b6d09; closure ledger row T2, diagnose b2d8f4) and carried by ai-proxy v93, deployed with the founder's approval on 2026-10-09 at about 18:55 IST (live version read 2026-10-11). The deploy check row D1 in `docs/audit/coach-history-correctness-tools.closure.yaml` (an authenticated coach-tool smoke showing the corrected volume and `total_reps`) is not recorded yet. Flip to CLOSED when it is.
- **Verified**: 2026-10-04: `getExerciseHistory.ts:88` `const s = row.set_number ?? 1` and `:95` `total_volume_kg: Math.round(w * r * s)`; the interface comment at `:21` says "weight * reps * sets". `getProgressSummary.ts:114-123` documents that `reps` is CUMULATIVE across sets (`docs/architecture/ai.md` cloud contract) and dropped the `* sets` term for exactly this reason (APK Test #12.6 / Obs 8), pinned by `get_progress_summary_math_test.dart`.
- **Identified**: 2026-10-04 · filed via mint_oi.sh from branch `coach-progress-review` (round-2 review, R2-C C-4)
- **Why**: the PRO exercise-history tool reports per-session volume 3–4× too high, and `bestVolume` (`:101`) is computed from it — the coach quotes the inflated figure. Recurrence: same bug class as the getProgressSummary fix; the sibling tool was not swept.
- **Fix**: volume = weight × cumulative reps; a math test mirroring `get_progress_summary_math_test.dart`; mutation = restore `* s`. Diagnose-doc FULL template (recurrence).

## OI-310 — App links (sign-up, welcome, Profile) open the icanbefitter.com blog privacy policy and terms, which cover newsletters only - nothing on app health data, Gemini processing, retention, deletion or age; consent has no policy version

- **Status**: OPEN
- **Blocked on**: the code half only — the policy was published 2026-10-16 (see Progress below); storing the accepted policy version with the acceptance and fixing the stale "Pre-checked" docstring ships in the `age-floor-signup-consent` batch (the three in-app links need no change: the policy is at the same URL)
- **Progress (2026-10-16)**: the founder published an app-specific policy at the same link (https://icanbefitter.com/privacy, "Last updated: October 2026"; the app's links need no change). Fetched and read 2026-10-16: it names the app (AVYA Fit), health data including "body weight and body measurements", Google Gemini and the other processors, AI processing / each health source / notifications as separate choices, withdrawal of consent, retention ("until you delete it") and in-app Delete Account, a Grievance Officer, the DPDP rights, and "13 years or older" with a date of birth asked at sign-up. The content half is DONE. Open: the code half (store the accepted policy version with the acceptance, fix the stale "Pre-checked" docstring) ships in the `age-floor-signup-consent` batch; and the policy makes statements the app must keep true (a date-of-birth check, separate AI-processing choices, no behavioural tracking of under-18s, in-app deletion), which that batch's plan verifies against the code.
- **Verified**: 2026-10-06. The app opens `https://icanbefitter.com/privacy` and `/terms` from `welcome_screen.dart:334`, `sign_in_screen.dart:1477` and `profile/privacy_dialog.dart:45,62`. Fetched 2026-10-06 (both "Last updated: June 2026"): the privacy page covers newsletter subscriptions and site analytics only — health/fitness data collected, its use, AI/third-party processors (Google Gemini), profiling, retention and minors are all ABSENT; deletion = "email upendra@icanbefitter.com". The terms cover site access, memberships and services; app data, AI processors, age and retention ABSENT. `icanbefitter.com/avya` links to the same pages and states nothing about health data or AI. Consent mechanics: email sign-up requires an UNCHECKED box to be ticked (`sign_in_screen.dart:1073-1085`, DPDP §6(1) comment; the class docstring at `:1455-1456` still says "Pre-checked" — stale); Google sign-in (`:385-391`) has no box and relies on the welcome footer "By continuing, you agree…" (`welcome_screen.dart:319`); acceptance is stored only as `terms_accepted_at` (`auth_session_bootstrapper.dart:682-717`) with no policy version. `coach_memory.consent_version` is just a column default `'v1'` (`027_create_coach_memory.sql:35`) with no consent text behind it.
- **Identified**: 2026-10-06 · filed via mint_oi.sh from branch `coach-progress-review` (founder asked to check progress-review question OQ-L3d)
- **Why**: the app already sends health data (weight, workouts, food, sleep, photos, chat) to Supabase and Google Gemini, but the policy users agree to describes none of it, so their consent is not "informed" for the data the app actually processes — a pre-existing gap for the whole app, not created by the Progress Review. India's DPDP Act requires a notice describing the personal data and purpose before consent (§5) and consent that is free, specific, informed and unambiguous (§6); counsel to confirm obligations and commencement dates.
- **Fix (to decide)**: founder + counsel publish an app-specific privacy policy (data categories incl. health, purposes incl. AI coaching and reviews, processors incl. Supabase and Google Gemini, retention, deletion route, age policy, grievance contact); then a code change repoints the three links, stores the accepted policy version alongside `terms_accepted_at`, gives Google sign-in the same explicit acceptance step, and fixes the stale "Pre-checked" docstring. The progress-review L3 migration apply waits on this (spec OQ-L3d).

## OI-312 — Exercise-log deletes never reach the cloud: migration 151's BEFORE INSERT branch suffixes exercise_id before the ON CONFLICT arbiter runs, so the drain's tombstone upsert inserts a new row and leaves the live row live (verified live 2026-10-06)

- **Status**: OPEN
- **Blocked on**: founder-owned device check. Fixed server-side by migration 155 (L1a-1, PR #92, merge c07e677a, applied live 2026-10-07): the BEFORE INSERT branch of `workout_log_exercises_delete_final_rename` now tombstones the live row at the same natural key instead of inserting a suffixed duplicate (diagnose bd79b1). Client side, the L1a-2 drain (PR #96, merge fdf06564, 2026-10-09; diagnose c6a9d3) takes effect only on an APK built from main at or after that commit. Flip to CLOSED after the founder's device check (row `DEVICE-CHECK` in `docs/audit/coach-history-correctness-client.closure.yaml`).
- **Verified**: 2026-10-06, live, inside a DO block that ended in RAISE (rolled back, nothing persisted): insert a live `workout_log_exercises` row (set_number 4), then the drain-shaped upsert `INSERT … (deleted_at) ON CONFLICT (user_id, workout_log_id, exercise_id, set_number) DO UPDATE SET deleted_at = excluded.deleted_at` (shape of `_drainPendingExlogDeletes`, `sync_workout.dart:222-229`) ⇒ **live=1, tombstones=1, total=2**: the live row was untouched and a second, suffixed tombstone row was inserted. Cause: `workout_log_exercises_delete_final_rename` (migration 151, BEFORE INSERT OR UPDATE) suffixes `exercise_id` on any row with `deleted_at` set (`151_…sql`, `if new.deleted_at is not null then new.exercise_id := …`), and Postgres applies BEFORE INSERT row triggers before the ON CONFLICT arbiter check, so the suffixed key conflicts with nothing. `test/sql/workout_log_exercises_delete_final_rename_live_verify.sql` tests a plain UPDATE (case 1) and a first-write INSERT (case 4), never an upsert onto an existing live row. Live 0 tombstones exist (no delete has reached the cloud since 150/151 were applied).
- **Identified**: 2026-10-06 · filed via mint_oi.sh from branch `coach-progress-review` (L1 plan review round 1, finding L1B-2, verified live by the coordinator)
- **Why**: OI-246's delete fix does not work for the common case (an exercise log that had already synced): the deleted exercise stays live in the cloud, is counted by every server reader, and comes back on the next restore. Recurrence of the OI-246 class (e1c8b4) — its own fix's test missed the upsert path.
- **Fix**: the INSERT branch must not suffix when a live row holds the same natural key — instead tombstone that row (UPDATE path, which renames it) and skip the insert; plus the missing live-verify case (existing live row + drain-shaped upsert ⇒ 0 live rows), mutation-proven. FULL diagnose template, `related_bugs: [e1c8b4]`.

## OI-313 — Installed-APK residuals of L1a: APKs without the L1a-2 client fixes keep four exercise-log delete/push edge cases (same-count re-log after a failed drain, stale-count delete, always-failing per-set push, stale resend after a sync_epoch bump) and never queue a moved-out day's delete; no force-update exists - reopen when a minimum-version gate ships

- **Status**: OPEN
- **Blocked on**: upstream — no minimum-version / force-update mechanism exists (no min-version check in `lib/` or `supabase/functions/`, progress-review umbrella F27). Reopen when one ships.
- **Scope (re-scoped 2026-10-06, L1a split after plan-review round 3)**: the day drift itself is fixed for every APK on the read side: every reader and restore take the day from `workout_log_id` (L1b B3 selects day windows by `workout_log_id`; L1a-2 U2(c)); `completed_at` stays the write time (the server clamp of earlier drafts was withdrawn in L1a-2 v6). What remains are the installed-APK residuals listed in `docs/plans/coach-history-correctness-sync.md` §5: (R1) delete, failed drain, then re-log at the SAME count before the next sync ⇒ the late drain tombstones the re-log; (R2) a delete queued with a local count that was never pushed (set added offline, then deleted) leaves the last pushed row live; (R3) a per-set push that always fails (duplicate explicit `set_number`s) lets the server trigger drop above-count cloud sets each pass (Hive keeps them); (R4) after a `sync_epoch` bump or skip-index kill switch, a second device's stale count resent last supersedes the newer row. Plus OI-218's exlog half on installed APKs (moves never queue the source-day delete). On new APKs: R2 → L1a-2 U4, R3 → U3, single-device R1 → U4 (`cancelFor`), moved-out day → U4; R4 needs an operator `sync_epoch` bump and is mitigated by the runbook caveat (the per-set rows above the stale count are lost from the cloud — L1a-1 §5). Cross-device R1 on new APKs is settled by the founder's decision "newest action wins" (2026-10-06, L1a-2 §10): the drain removes only versions written before the delete, so a later re-log survives.
- **Verified**: 2026-10-06 — writers: `workout_write_service.dart:204-221` (exlog carries `updated_at_ms`, no string timestamp), `:1136` (`editLog` re-stamps), resolver order `sync_workout.dart:581-612`. Live: 0 of 226 rows drifted (true day recovered from `workout_log_id` = UUID v5 of `workout_<istDate>`). New APKs are fixed by L1a-2 U3 (`docs/plans/coach-history-correctness-client.md`); readers bucket by the day of `workout_log_id` (L1b B3).
- **Progress (2026-10-11)**: L1a-2 merged (PR #96, merge fdf06564, 2026-10-09); its fixes protect only devices running an APK built from main at or after that commit. Installed older APKs keep the residuals R1-R4 until a minimum-version gate exists. Status unchanged.
- **Identified**: 2026-10-06 · filed via mint_oi.sh from branch `coach-progress-review`

## OI-333 — daily-snapshot/index_test.ts leaks DISABLE_GEMINI_FAILURE_ALERT into the whole-tree Deno process, failing 3 gemini_failure_alert tests when the file list is hand-built

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-10-11 - `supabase/functions/daily-snapshot/index_test.ts:32` runs `Deno.env.set("DISABLE_GEMINI_FAILURE_ALERT", "true")` at module scope and never restores it; `Deno.env` is process-wide, and `_shared/gemini_failure_alert.ts:90` returns early on that variable. A `deno test` invocation over a hand-built file list (`find ... | sort`) ran 1105 passed / 3 failed (`reportGeminiExhaustion classifies 429 as quota/billing`, `... classifies 401/403 as key/secret issue`, `... downgrades to warn inside the dedup window`: `client.inserted` empty). The same file alone is 14 of 14, and the directory form CI uses (`deno test --no-check --allow-all supabase/functions/`) is 1108 passed / 0 failed.
- **Identified**: 2026-10-11 · filed via mint_oi.sh from branch `oi321-orphan-media-pro-check`

Found while verifying OI-321; the branch touches neither file. Measured 2026-10-11: `deno test` over just `daily-snapshot/index_test.ts` and `_shared/gemini_failure_alert_test.ts` given as explicit file arguments is 52 passed / 3 failed in EITHER argument order (so the variable is set at module load, before any test runs), while the directory form `deno test supabase/functions/daily-snapshot supabase/functions/_shared` is 669 passed / 0 failed and the whole tree in CI's directory form is 1108 / 0. Why the directory form does not hit it was NOT established here; the risk is that CI's green depends on a Deno discovery detail rather than on the test being isolated.

Fix when picked up: save the variable's prior value at the top of `daily-snapshot/index_test.ts` and restore it in an `unload` listener or after the last test (or set it inside the tests that need it with try/finally, the way `gemini_failure_alert_test.ts:79-95` already does). Regression check: run both files in one `deno test` invocation in BOTH orders and expect 0 failures. Related: `reference_vps_quirks.md` (the separate `:8000` AddrInUse quirk).

## OI-334 — deploy_via_api.js rollback gaps: the pre-deploy cloud snapshot writes 0 files (the live /body is not parseable multipart), so the documented legacy --rollback has nothing to deploy, and the git-SHA rollback leaves verify_jwt undefined, which the script reads as true, silently flipping a verify_jwt=false cron function

- **Status**: OPEN
- **Blocked on**: none - an engineering choice (see the fix shape below); the workaround used for the OI-321 deploy is recorded in the deploy skill §6.12/§6.13.
- **Verified**: 2026-10-11 - two measurements during the live `clean-orphan-media` deploy (v14 to v15, project `dedsavbjuwgarrhphgnl`): (1) both deploy runs printed `[deploy] Snapshot parse produced 0 files - skipping write.` (`.claude/deploy_via_api.js:561-564`, `captureSnapshot` `:533-573`), and no `.claude/_snapshots/` directory exists in the primary checkout or in the worktree, so the legacy `--rollback <project> <fn>` path (`:832-840`, "no snapshots found") has nothing to deploy; the cause of the empty parse is NOT established (skill §6.9 says the default `/body` response is an ESZIP, which `parseMultipartFiles` `:575` would not read; the body was not fetched here). (2) `node .claude/deploy_via_api.js --rollback clean-orphan-media 273d2c1b --dry-run` printed `DRY RUN - verify_jwt=true`: in git-SHA rollback mode `verifyJwtArg` is never assigned (`:214`, `:232-236`) and `const verifyJwt = verifyJwtArg !== 'false'` (`:355`) turns undefined into `true`. The live function is `verify_jwt=false` and authenticates inside the module with the cron secret, so a rollback by that command would silently flip it.
- **Identified**: 2026-10-11 · filed via mint_oi.sh from branch `oi321-deploy-close`
- **Update 2026-10-24**: the second gap (`.claude/_payload_*.json` vs `regenerableIgnoredPaths`) recurred: three payload files from the OI-341 deploys blocked the B2b worktree's retirement (leg 3) until deleted by name. Not yet fixed; folded into OI-405's option A.

Found while deploying the OI-321 fix. Impact: the rollback every deploy skill and plan names ("the pre-deploy snapshot is the rollback") does not exist on this VPS, and the rollback that does exist is unsafe for any `verify_jwt=false` function (every cron-dispatched Edge Function).

Fix shape: (a) in `rollback-git` mode read the live function's `verify_jwt` (`GET /v1/projects/<ref>/functions/<slug>`) and use it, or refuse without an explicit value; (b) make the legacy snapshot either work (decide what `/body` returns and parse it) or stop pretending: print a loud `NO ROLLBACK SNAPSHOT WAS WRITTEN` and drop the legacy `--rollback <project> <fn>` shape. Regression test: a spawn test over `--rollback <fn> <sha> --dry-run` asserting the printed `verify_jwt` equals the live value's stand-in. Workaround that works today: `--dry-run` the git rollback (it writes `.claude/_payload_<fn>_rollback_<sha>.json`), then forward-deploy that file with an explicit `false`.

Same workflow, a second gap (found when retiring the deploy worktree, 2026-10-11): `.claude/emit_payload.js` writes `.claude/_payload_<fn>.json` (and `--dry-run` rollback writes `.claude/_payload_<fn>_rollback_<sha>.json`), all gitignored (`.gitignore:105`), but `regenerableIgnoredPaths` in `scripts/retire_worktree_lib.dart:237` is an EXACT-match list (`isRegenerableIgnored`, `:322-325`, no wildcards), so a worktree that ever ran a deploy reports a non-regenerable ignored file and `retire_worktree.dart --execute` refuses it until the payload is deleted by hand. Hit in this session: two payload files blocked the first retirement dry-run. Fix shape: make `isRegenerableIgnored` accept a small pattern list (`.claude/_payload_*.json`, `.claude/_payload_*.b64`, `.claude/_payload_*.txt`, `.claude/_deploy_payload_*.json`, mirroring `.gitignore:103-108`) with a test that a payload file does NOT block retirement and an unrelated ignored file still does.

## OI-335 — Gate 50 (check_reader_manifest_complete) never evaluates a SoT concept that spells its Hive prefixes with the plural key_prefixes: the health_write_service concept claims reader_manifest_complete: true over six prefixes and nothing checks it

- **Status**: OPEN
- **Blocked on**: none for the registry wording; making the gate evaluate a LIST of prefixes is a `scripts/` edit (platform tier: its own plan review, a mutation-proven test per rule 24)
- **Verified**: 2026-10-11 by reading: `scripts/check_reader_manifest_complete.dart` sets a concept's `keyPrefix` only from a singular `key_prefix:` line inside its `hive:` block (`_readQuoted(line, 'key_prefix:')`) and runs Phase 2 only for a concept with a non-empty prefix. `docs/sot_registry.yaml` concept `health_write_service` has `reader_manifest_complete: true` and `hive.key_prefixes: ['sleep_log_', 'weight_', 'measurement_', 'water_ml_', 'urine_color_', 'hydration_']` (plural, read by nothing), so its completeness claim over six prefixes has never been checked. Registry census at c8bc98e8: 2 plural `key_prefixes:` lines (this one and the L2b Landing A concept, which now uses the singular key), about 75 singular `key_prefix:` lines.
- **Identified**: 2026-10-11 · filed via mint_oi.sh from branch `coach-measurement-sheet` (a finding of the L2b Landing A B-pass, reviewers A and C, fixed for the new concept and triaged here for the old one)

A registry flag that reads "complete" and is never evaluated is worse than no flag: it reads as coverage (compare the note in `lib/CLAUDE.md` about gates that never existed). The readers of those six prefixes outside the concept's `readers:` list, for instance `sync/sync_health.dart`, which scans `weight_` and `measurement_`, would be named the first time the gate looks.

Fix: either split the concept per prefix (one singular `key_prefix` each, then run Gate 50 and list the readers it names in `readers:` or `reader_allow_files:`), or teach the gate a list of prefixes. Until then the claim stays unchecked; a comment above `reader_manifest_complete` in the concept says so. No runtime path is affected.

## OI-336 — Referral reward UX: the referrer's counts surface (friends joined / subscribed / days earned) and the invite copy, now that the referrer is rewarded when the friend pays

- **Status**: OPEN - NARROWED 2026-10-17: the client work (unit C, branch `referral-unit-c-client`, plan `docs/plans/referral-unit-c-client.md`, ledger `docs/audit/referral-unit-c-client.closure.yaml`) is BUILT: the counters block, the new invite copy, the in-app credit notice, `_applyCode` on `ReferralRepository.redeem`, and the friend disclosure line on all four code-entry surfaces. It reaches users only after the merge and a build the founder starts. The entry stays open as the board owner of the aggregates' residual (below) and the privacy-policy sentence.
- **Blocked on**: the founder: (1) the commit/merge go for unit C and a build (`/build-apk`), then the device check (OI-348 rows A10 and B1 (OI-348 is filed on branch `pending-checks-oi` and must land before or with this branch)); (2) the privacy-policy sentence about what the referrer aggregates reveal (it sits outside the repo; draft in chat 2026-10-17); (3) the founder's wording review of `lib/core/copy/referral_copy.dart` (the copy still needs the psychology-pass lens). The copy is a one-file change.
- **Verified**: 2026-10-12 - by reading the repo: `ReferralRepository` has no referrer-side read (`lib/features/profile/repositories/referral_repository.dart`), `invite_friends_sheet.dart` still says "you both get 7 days of PRO free" and `profile_content.dart` "Both get 7 days PRO free", and `referral_redemption_history` (the Hive key the restore path fills from `sync_restore_completeness.dart:677`) has NO reader anywhere in `lib/`.
- **Identified**: 2026-10-11 · filed via mint_oi.sh from branch `oi320-referrer-cap`; re-scoped 2026-10-12 from branch `referral-pay-on-conversion`

What to build (plan section 2.3): `ReferralRepository.referrerSummary(userId)` - ONE call to the server function `referrer_summary()` (migration 160, applied live 2026-10-17), which returns `{joined, subscribed, pending, credited, days_earned}` for the signed-in user as REFERRER and already counts a row credited under migration 158 (credited, not subscribed, its days read from `days_granted_each`); there is no `daysPending` (`pending` is a count). The client can NOT read `converted_at`, `referrer_reward_days`, `referrer_credited_at`, `referrer_rewarded` or `referee_rewarded` from the table any more (column-level SELECT; `select *` fails with 42501), so it must not try; a failed read is "unknown" and the line is hidden, never a wrong number; a line like "FRIENDS JOINED 5 - SUBSCRIBED 2 - DAYS EARNED 14" in the Invite Friends sheet; new description and row-subtitle copy in `WardroomCopy` ("Friends who use this code within 7 days of signing up get 7 days of PRO free. When they subscribe, you get 7 days too (30 if they take the yearly plan)."); `invite_friends_sheet._applyCode` moves onto `ReferralRepository.redeem`, which surfaces the server's message (so a friend who already paid reads the accurate refusal once unit S2 is deployed). Until the next APK carries it, shipped builds still say "you both get 7 days" (recorded in the plan; three redemptions have ever existed).

**The precondition this issue used to carry is WITHDRAWN:** the restore selects (`sync_restore_completeness.dart:677`, `restore-user-snapshot/restore_reads.ts:138`) are NOT to be extended with the reward columns, because `referral_redemption_history` has no reader - adding them would write to a key nothing reads and would force an Edge Function deploy for no consumer. The counts surface calls `referrer_summary()` through the repository; the five payment-status columns are not client-readable since migration 160.

**Residual of the founder-approved fields (migration 160, closure ledger X7, stated plainly):** a referrer's client can still read, per friend row, an opaque `referee_id` UUID and `created_at` (the join time), and the aggregates re-read after each credit step by +7 or +30 days, so for ONE friend the aggregate IS the individual (joined 1, subscribed 1, pending 1, then credited 1 with the days). Two deletion and polling signals follow: a friend who pays and then deletes their account before the vest makes `subscribed` and `pending` drop while `joined` stays (the reconcile voids the row, and the granted `referee_id` column turns NULL on exactly that row), and a referrer who polls `referrer_summary()` sees when a credit lands. That is inherent to the aggregates the founder approved on 2026-10-16; the privacy-policy sentence that describes it sits outside the repo and stays with the founder (ledger X7, `blocked_on_user`). The Unit C copy must not promise that the referrer cannot tell who paid.

## OI-337 — The commit-time gates read staged paths with a plain git diff --cached --name-only, so a rename out of a catastrophic path is graded by its destination and a non-ASCII file name by its C-quoted form: the commit-time review requirement and the Blast-radius trailer miss them, the merge-time keystone does not

- **Status**: OPEN
- **Blocked on**: none - an engineering choice; a platform-tier edit to the one remaining hook-critical script, `scripts/blast_radius_from_diff.dart` (the review gate half landed with OI-413, see Progress below; the edit needs its own plan review x2, a B-pass, and a mutation-proven test, run in isolated temp repos with the `GIT_*` environment scrubbed - see the 2026-07-18 incident in `test/contracts/review_gate_staged_content_not_working_tree_test.dart`).
- **Verified**: 2026-10-12 - by reading and by reproduction. Read: `stagedPaths()` in `scripts/check_code_review_pass_exists.dart:103-104` and in `scripts/blast_radius_from_diff.dart:101-102` both run `git diff --cached --name-only` with no `--no-renames` and no `-z`. Reproduced with a temporary index file (`GIT_INDEX_FILE` under the session scratchpad; nothing committed, the real index and working tree untouched): staging a rename of `supabase/functions/rolling-context/index_test.ts` to `moved_away_test.ts` prints only `moved_away_test.ts`; staging `supabase/functions/rolling-context/résumé.ts` prints `"supabase/functions/rolling-context/r\303\251sum\303\251.ts"` (C-quoted); with `--no-renames --name-only -z` the rename prints both paths and the accented name prints verbatim. The merge-time keystone is NOT affected: `scripts/check_plan_review_record_exists.dart:476,529` read the changed paths through `diffPathsBetween` (NUL-separated, `--no-renames`), and `scripts/version_bump_git_lib.dart:104-122` documents and fixes exactly these two holes for the version-bump exemption.
- **Identified**: 2026-10-12 · filed via mint_oi.sh from branch `blast-radius-data-deleting-paths`
- **Progress 2026-10-25 (landing C1 of the merge-conflict-treadmill plan, OI-413, branch `sync-merge-scope`; diagnose `d1264d`)**: the gate half is DONE. `scripts/check_code_review_pass_exists.dart` now reads its staged paths with `git diff --cached --no-renames --ignore-submodules=none --name-only -z` through one strict UTF-8 parser (`parseNulPaths` in `scripts/merge_scope_lib.dart`; a name that is not valid UTF-8 fails the gate with its own message) and its glob engine has `dotAll: true`; pinned by `test/contracts/merge_scope_gate_e2e_test.dart` G7a-G7e and G9 (a rename out of a catastrophic directory, an accented name, a line terminator in a name, invalid UTF-8, a gitlink under `ignore = all`). REMAINING: `scripts/blast_radius_from_diff.dart:102` (`git diff --cached --name-only`, no `-z`, no `--no-renames`, each line trimmed, `[]` when git fails; its glob lacks `dotAll`, `:89`), which feeds the `Blast-radius:` trailer and the pre-push tier; the fix is the same call through the shared `parseNulPaths`, with a decision on what a malformed name or a git failure does there (it returns `[]` today, which reads as `feature`). About 28 tracked files outside `docs/` mention the classifier script, so re-point any source-grep first.

Found by round 1 of the plan review of `blast-radius-data-deleting-paths` (a registry batch that made `rolling-context/**` and `_shared/purge_user_storage*.ts` catastrophic); not caused or widened by it, and it applies equally to the six earlier catastrophic rules and to every other tier.

Impact: at COMMIT time, a change that renames a file out of a catastrophic path is graded by its DESTINATION, and a change to a non-ASCII-named file under a catastrophic glob is graded by the quoted form, which the `^...$` glob does not match. Two consequences: `check_code_review_pass_exists.dart` does not demand the STAGED accepted review for that commit, and `prepare-commit-msg` prepends a lower `Blast-radius:` line. The merge-time half still demands `hermes: accepted`, so the exposure is the commit-time review file and the trailer, not the merge. A shape that matters: moving `supabase/functions/delete-account/index.ts` (catastrophic) to a non-catastrophic directory shows only the destination.

Fix shape: read the staged paths the way `version_bump_git_lib.dart:104-122` reads a range - `git diff --cached --no-renames --name-only -z`, NUL-split, no trimming - in both scripts, ideally through one shared helper so a third copy cannot drift. Regression tests (rule 21, mutation-proven): in the isolated temp-repo harness of `review_gate_staged_content_not_working_tree_test.dart`, stage a rename out of `rolling-context/` and an accented file name under it and expect the gate to demand the STAGED review; the path-glob loop, the first-match `break` and the max-tier loop of that gate are already covered end to end by the group added in `blast-radius-data-deleting-paths` (commit `8638fe25`).

## OI-338 — delete_account_purges_all_user_buckets_test.dart reads USER_OWNED_BUCKETS by taking every double-quoted token up to the first closing bracket, so a commented-out entry still counts and a post-array .filter is invisible, and its discovery covers lib/**/*.dart only

- **Status**: OPEN
- **Blocked on**: none - a test-only edit (`test/contracts/`, feature tier), with a mutation-proven test per blind spot.
- **Verified**: 2026-10-12 - by reading `test/contracts/delete_account_purges_all_user_buckets_test.dart`: `_ownedBuckets()` (`:108-117`) matches `USER_OWNED_BUCKETS[^=]*=\s*\[([\s\S]*?)\]` against `supabase/functions/_shared/user_owned_buckets.ts` and then takes EVERY `"([a-z0-9_-]+)"` token inside, with no comment stripping; `_clientDiscovery()` (`:98-106`) walks `lib/**/*.dart` only (`:100`); the positive control is the test at `:121` and the subset check the test at `:170`. The Deno test `supabase/functions/_shared/purge_user_storage_test.ts:60-65` asserts the EXACT five names, and the Deno job is a required merge check (`scripts/safe_pr_merge_lib.dart:26`, job `Deno Edge-Function tests`; `.github/workflows/test.yml` runs `deno test supabase/functions/`), so the first two blind spots below are caught before a merge but not by the local test run.
- **Identified**: 2026-10-12 · filed via mint_oi.sh from branch `blast-radius-data-deleting-paths`

Found by round 1 of the plan review of `blast-radius-data-deleting-paths` (question E: can the bucket list be weakened in a way the contract test misses); this test is not touched by that batch.

The account-deletion purge walks `USER_OWNED_BUCKETS` (`_shared/purge_user_storage.ts` is called by `delete-account/index.ts` with that list, DPDP section 17). Three ways the contract test cannot see a weakening of it:
1. **A commented-out entry still counts.** `// "avatars",` inside the array is read as present, because comments are not stripped before the token match. The purge would stop walking `avatars` (a PUBLIC bucket: a deleted user's photo stays reachable) and this test stays green.
2. **A post-array transformation is invisible.** Only the literal array is read, so `export const USER_OWNED_BUCKETS = [...].filter(...)` or a `.slice(...)` that drops entries changes the runtime list and not what the test sees.
3. **Discovery covers `lib/**/*.dart` only.** A writer to a bucket the client never names (a server-side function, the Telegram bot: dormant `telegram-bot/` code, OI-476) is untied from the list. This one is a documented scope limit, not fixable inside the repo for the bot; the fix is to say so in the test header and to grep `supabase/functions` for `.storage.from(` writers as a second discovery source.

Fix shape: strip TypeScript comments before extracting (the file already carries `_stripDartComments` for Dart sources; a TS twin is a few lines), require that the array literal is the whole initialiser (nothing but `;` follows the closing bracket), and add the `supabase/functions` writer scan. Regression tests, mutation-proven (rule 21): comment out one entry; append `.filter(() => true)`; add an Edge Function that uploads to an unlisted bucket.

## OI-339 — A Razorpay refund made only in the dashboard is invisible to the referral reward: neither payment function handles a refund event and nothing updates the subscriptions row, so a refunded friend still earns the referrer 7 or 30 days

- **Status**: OPEN
- **Blocked on**: the founder's decision on how refunds are recorded. Until one is made, the control is a process rule: when a friend is refunded, CANCEL their `subscriptions` row as well (a reward still inside its 7-day vest is then voided by the hourly job; one already credited stays credited, see OI-340).
- **Verified**: 2026-10-13 - by reading. `supabase/functions/razorpay-webhook/index.ts:285-288` answers `{"status":"ignored"}` for every event except `payment.captured` and `payment.authorized`; `grep -in refund` over `razorpay-webhook`, `verify-payment` and `create-razorpay-order` finds two comments and no handler; no function or migration updates a paid `subscriptions` row except the `cancelled_at` trigger. So a Razorpay-dashboard refund never reaches the table the referral reward is read from.
- **Identified**: 2026-10-13 · filed via mint_oi.sh from branch `referral-pay-on-conversion`

Source: unit S1 of `docs/plans/referral-pay-on-conversion.md` (section 6) and `docs/audit/referral-pay-on-conversion.closure.yaml` item X1; filed at the founder's request on 2026-10-13.

Impact: the referrer is rewarded 7 days (monthly) or 30 days (yearly) when the friend's first qualifying payment is 7 days old. The job reads `subscriptions.status`, `cancelled_at` and `razorpay_payment_id`; a refund made only in the Razorpay dashboard changes none of them, so the reward is still credited. Cost per case: 7 or 30 PRO days; it needs a real captured payment first.

Fix options, each a catastrophic-tier change (own plan review x2, B-pass, hermes): (a) handle Razorpay's refund event in `razorpay-webhook` by setting the row `cancelled` (the existing reconcile then voids a pending reward by itself; the dashboard webhook must also be subscribed to the event, a founder action; the exact event name is to be taken from Razorpay's docs when building); (b) a Razorpay-verified vest: a small cron function that asks Razorpay's payments API whether the payment is still captured before the job credits it (a new function, a new secret use). Choose (a) unless refunds can arrive for payments the webhook never saw.

## OI-340 — A chargeback or UPI dispute after the referral reward vested has no clawback: the Razorpay webhook returns ignored for every event except a captured payment, so a disputed payment keeps the referrer's days

- **Status**: OPEN
- **Blocked on**: the founder's decision: accept the loss, or define a clawback rule (what to take back, from which row, never below now).
- **Verified**: 2026-10-13 - by reading. `supabase/functions/razorpay-webhook/index.ts:285-288` ignores every event but `payment.captured` / `payment.authorized`, so a dispute or chargeback event is dropped; the migration 159 job never reverses a credit by design (a credited row keeps `referrer_rewarded = true`, `referrer_reward_days` and `referrer_credited_at`; live-verify case X4b pins it).
- **Identified**: 2026-10-13 · filed via mint_oi.sh from branch `referral-pay-on-conversion`

Source: plan section 6 and closure ledger item X2. Filed at the founder's request.

Impact: a UPI dispute or card chargeback after the reward vested leaves the referrer's days in place. The same dispute also leaves the friend's `subscriptions` row active, so the friend keeps PRO too; this is the existing payment-reversal gap, not new to the referral reward. Bounded: a paying friend is required first.

Fix shape: handle Razorpay's dispute events in `razorpay-webhook` (a catastrophic file): mark the row `cancelled` (stops a pending reward) and, for a credited row, apply the founder's clawback rule. A clawback must choose between subtracting the days from the referrer's current row (which can lapse paid time the referrer bought) or recording a debt; today I would accept the loss. Event names are to be confirmed from Razorpay's docs when building. Its own plan review x2, B-pass and hermes pass.

## OI-341 — A friend on the 7-day referral trial cannot buy: create-razorpay-order answers 409 already_pro for any active subscription row, trial included, so a paid plan cannot be bought until the trial lapses; the founder wants purchase enabled during the trial with the paid cycle starting when the current PRO ends

- **Status**: OPEN · founder decision 2026-10-13: purchase must be enabled during the referral trial, and the paid cycle must start when the current PRO finishes. **Piece A (the server writers) is MERGED (PR #124, 85e8f76a; record repaired by PR #127) and DEPLOYED 2026-10-18 (`verify-payment` v25, `razorpay-webhook` v29), dark**: `verify-payment` and `razorpay-webhook` compute the stored `end_date` through `_shared/subscription_stacking.ts` behind the enabling secret `ENABLE_SUBSCRIPTION_STACKING` (absent = today's value, no extra query before the insert; Piece B2a adds one alarm read after the OFF insert), and `verify-payment` rejects a malformed `payment_id` with 400. **Piece B was split (2026-10-20, after three plan-review rounds each found new P1s): Piece B1 is MERGED (PR #133, b8385b6c) and live, dark (migration 161, `verify-payment` v26, `razorpay-webhook` v30)**: the ON path is now ONE call to `public.record_paid_subscription` (migration 161: per-user lock shared with the referral redeem and job, so concurrent payments and referral grants add up; idempotency; stacked end; insert) and a failed record pages (`payment_record_failed`); with the switch unset nothing changes for anyone. **Piece B2 is not finished, split into B2a (server) and B2b (client)**: until B2a's door flip, `create-razorpay-order` still answers 409 `already_pro` for a trial, so a trial user still cannot buy. B2a (plan `docs/plans/oi341-piece-b2-door.md`) is MERGED (PR #139) and LIVE since 2026-10-23: `create-razorpay-order` v18 (door), `razorpay-webhook` v33, `verify-payment` v29, both secrets `ENABLE_SUBSCRIPTION_STACKING` and `ENABLE_TRIAL_PURCHASE` set to true, so a referral-trial user can now buy; B2b (the client copy and estimate) is MERGED (PR #154, 87a0d8d1) after the door opened. No stacked payment has run yet.
- **Blocked on**: Piece A: nothing (live, switch unset; the next-payment read is OI-348 row C7). Piece B1: DONE (PR #133, b8385b6c; migration 161 live, `verify-payment` v26, `razorpay-webhook` v30, switch unset). Piece B2 is SPLIT: **B2a** (server; plan `docs/plans/oi341-piece-b2-door.md` v4.2) is MERGED (PR #139, d483a800) and DEPLOYED + FLIPPED 2026-10-23 with the founder's go (deploys from 0c10c584, the B2b branch head, run BEFORE its merge 87a0d8d1; `supabase/` is identical in both and equals main's): door v18, webhook v33, verify-payment v29, stacking ON, door OPEN; reconcile R1 (short paid rows) = 0 and R2 (unresolved `payment_record_failed` / `stacking_switch_mismatch`) = 0 read right after. **B2b** (the client) is MERGED (PR #154, 87a0d8d1), after the door. **Still open, all founder-owned with real money, said "later" 2026-10-23:** the proof payments (a free tester on the live key; a trial tester's 409/order; 3(a) webhook ON path; 3(b) verify-payment ON path with the webhook paused; 4b the stacked trial purchase through the new web client) using the dedicated 90% code (ledger row `L0C-PROMO`, 5 never-paid testers + 1 referrer); then deactivate the code, refund each payment, cancel (never delete) the tester rows; the +24 h reconcile (about 2026-10-24, read-only, I can run it); `/build-apk` with the live key ID plus one phone purchase; OI-348 A13 and W1. The OFF-branch alarm drill (`L2-DRILL`) can no longer run as designed because stacking is ON; it only matters for a later writer rollback (unset the secret, redeploy, then it would be reachable). **Rollback if a tester payment misbehaves:** unset `ENABLE_TRIAL_PURCHASE` and redeploy `create-razorpay-order` (door), per the B2a plan section 4.
- **Verified**: 2026-10-13 - by reading. `supabase/functions/create-razorpay-order/index.ts:84-116` returns 409 `already_pro` for the newest row with `status = 'active' AND end_date > now()` of ANY plan, `referral_trial` included; the guard exists because the founder paid four times in 24 h on 2026-05-06 when local `isPro` read false (comment at :84-96). Checkout creates one-off Razorpay Orders (`POST /v1/orders`, `payment_capture: 1`, `create-razorpay-order/index.ts:184`), i.e. prepaid periods, not an autopay mandate. `verify-payment/index.ts:550-562` (and `razorpay-webhook/index.ts:577`) INSERT the paid row with `start_date = now` and `end_date = now + plan length`. The client derives PRO from `status = 'active' AND end_date > now()` and does not read `start_date` (`lib/core/services/subscription_service.dart:651`). Migration 159's job treats `start_date` as the payment time (`converted_at = start_date`, window `start_date >= created_at AND <= created_at + 90 days`).
- **Identified**: 2026-10-13 · filed via mint_oi.sh from branch `referral-pay-on-conversion`

Source: plan section 6 and closure ledger item X3 (where the reward lands about day 14 instead of about day 7 because the friend cannot pay before the trial ends). Filed at the founder's request, with the stacking answer below.

How others handle it (general knowledge, not looked up today): a card-on-file subscription is charged when the trial ends, so subscribing during a trial costs nothing until then (Apple, Google Play, Stripe `trial_end`); prepaid time is appended after the current end date (PlayStation Plus and Xbox Game Pass codes, gift cards, Google Play prepaid top-ups), which is exactly the behaviour asked for here, and it is the model that fits a one-off Razorpay Order.

Design constraint found while filing: do NOT implement "the paid cycle starts later" as a future `start_date`. PRO is read from `status` and `end_date` only, so a future-dated paid row would switch PRO on at once instead of deferring, and migration 159's job would take the later `start_date` as the payment time and shift the reward. The safe shape is `start_date = payment time` and `end_date = max(now, current PRO end) + plan length`, the trial row left untouched: continuity holds, the readers stay valid, the reward reconcile is unchanged and the reward then lands 7 days after the real payment.

Work: (1) `create-razorpay-order`: narrow the 409 so an active `referral_trial` (and any other non-paid plan) no longer blocks, while an active PAID row still does (the 2026-05-06 protection); return the stacked end date for the client to show; (2) `verify-payment` and `razorpay-webhook`: compute `end_date` the same stacked way, byte-identically in both, keeping the existing idempotency against each other; (3) client: paywall copy that says the plan starts after the trial, a PRO-expiry display that matches; (4) grep every reader of `end_date - start_date` (renewal, analytics, display) for the longer-than-plan-length row; (5) tests: stacked end for a trial in progress, the double-pay regression of 2026-05-06, trial with 0 days left, a paid row still blocked, webhook and verify-payment agree; (6) the referral effect: no change to the job, a case in its live verify with a payment made during the trial. Two plan-review rounds, B-pass, hermes pass, then both payment functions and the order function deployed together.

## OI-343 — Referral abuse by throwaway accounts: email confirmation is on but disposable email addresses pass it and phone authentication is disabled on the live project, so the optional phone-verified-friend rule for the referral reward cannot be built without enabling phone auth and an SMS provider

- **Status**: OPEN
- **Blocked on**: the founder's decision: accept the current exposure, add a disposable-email block, or enable phone verification (which needs an SMS provider).
- **Verified**: 2026-10-13 - by reading the live auth config (Management API `GET /config/auth`, ten named keys read, no secret printed) and the code. `mailer_autoconfirm = false` (email confirmation is ON, 6-digit code valid 3600 s), `external_email_enabled = true`, `external_google_enabled = true`, `external_phone_enabled = false`. In the app `lib/features/auth/screens/sign_in_screen.dart:40-41` hard-codes `_kEnablePhoneEnlist = false` ("Phone OTP disabled - Twilio not wired to Supabase Auth (AUTH-04)") although `auth_provider.dart:645-671` carries the phone OTP code. `signUpWithEmail` expects a null session until the email is confirmed (`auth_provider.dart:443`). CLAUDE.md section 2 lists "Phone OTP" in the Auth row; it is not live.
- **Identified**: 2026-10-13 · filed via mint_oi.sh from branch `referral-pay-on-conversion`

Source: plan section 6 and closure ledger item X5; the founder asked whether emails are verified (yes, on this project). Filed at the founder's request.

What the check proves: control of an inbox. Throwaway inbox services pass it. Under the referral rule a throwaway account earns only its own 7 trial days (accepted default 6 of the plan, watched by the `referral_conversions_volume` alert): the referrer earns nothing without a real payment.

Options: (1) keep as is; (2) refuse known disposable-email domains at sign-up (no SMS cost, no friction for real users, needs a maintained list and a sign-up hook or function); (3) phone verification: enable phone auth, wire an SMS provider, and (for India) register for the telecom regulator's DLT sender rules, at a per-SMS cost and with sign-up friction. Also correct the CLAUDE.md section 2 Auth row to say that phone sign-in is not live.

## OI-345 — Remove the enable_body_measurements OFF path (flag checks, kill switch, platform rule) once the founder's device check of the flipped build is recorded

- **Status**: OPEN
- **Blocked on**: founder-owned check of the RELEASE build that carries the default-ON flip (row `FLIPPED-BUILD-CHECK` of `docs/audit/measurements-flag-flip.closure.yaml`; the Landing C rows `AGENT-WEB-CHECK` and `DEVICE-CHECK-C` describe a debug build with the flag toggled and are superseded by it); removal is a code change that starts after that check is recorded. Founder 2026-10-17: the check happens on the next AAB loaded to Play internal testing.
- **Verified**: 2026-10-16: `lib/core/services/measurement_flags.dart` reads `configBox['enable_body_measurements']` and returns ON unless a stored `bool false` is present (the flip batch, branch `measurements-flag-flip`); the readers are `measurementsEnabledProvider` (`lib/features/profile/providers/measurement_flag_provider.dart`), `conversational_log_handler.dart:171`, the Home/AI Coach/Profile slots and the dev panel toggle (`lib/features/dev/dev_panel_screen.dart:274`); the exact-path platform rule is `docs/blast_radius.yaml:535` with its pin `test/contracts/blast_radius_measurement_flags_test.dart`.
- **Identified**: 2026-10-16 · filed via mint_oi.sh from branch `measurements-flag-flip`
- **Why**: CLAUDE.md section 4.6 step 4: the old path is deleted in the batch that rolls the gate, or tracked when the founder schedules the roll. The flip keeps the OFF path as a kill switch for the first build, because a release build has no other way to turn the surfaces off. Left in place it keeps every flag read, two "flag OFF identity" test files and a platform-tier registry rule alive for a path no user reaches.
- **Fix**: after the device check is recorded: delete `MeasurementFlags`, `measurementsEnabledProvider` and every flag read (the slots render their surface directly), the dev-panel toggle, the OFF-identity assertions of `test/contracts/measurement_flag_off_identity_test.dart` and `measurement_chat_path_off_identity_test.dart`, the registry rule and its pin test, and the `ship_dark_pending_review.yaml` entry; plan-reviewed x2 with a B-pass (the flag file is platform tier).

## OI-346 — Existing accounts accepted the v1 (blog) policy; nothing asks them to accept the October 2026 app privacy policy, and the terms version is only stamped, never compared

- **Status**: OPEN
- **Blocked on**: store launch (upstream_blocked; reopen_when: the app is published on Play or the App Store). Founder 2026-10-17: every existing account is a testing account, so nothing asks them now; the notice / re-acceptance call and counsel's DPDP reading are made at launch
- **Verified**: 2026-10-16: `AppConstants.termsVersion` (`lib/core/constants/app_constants.dart`) is written to `userBox['terms_version']` and `users.terms_version` at sign-up (`sign_in_screen.dart`, `auth_provider.dart:1293-1294`) and by the Google / phone fallback (`auth_session_bootstrapper.dart:ensureTermsConsentFallback`); `git grep -n "terms_version\|termsVersion" lib` finds no reader that compares it with anything, and the `TermsModal` its doc comment named no longer exists (removed from the sign-in screen by the OBS-A fix). Accounts that exist today carry `v1` (the icanbefitter.com blog policy, newsletters only, OI-310) or no stamp.
- **Identified**: 2026-10-16 · filed via mint_oi.sh from branch `age-floor-signup-consent`
- **Why**: the founder published an app-specific privacy policy on 2026-10-16 (OI-310) and the sign-up consent now stamps `v2` for new accounts only. Existing users never saw or accepted the new text. DPDP section 5 (notice) and 6 (consent) are the reading counsel confirms.
- **Fix (to decide at store launch; parked, see Blocked on)**: (1) a one-time in-app notice on next launch for accounts whose stored version is not `v2` (informational, a tap to dismiss, stamps `v2` and the time); (2) a blocking re-acceptance screen; (3) nothing. Either of (1) and (2) needs the comparison this OI says does not exist, a regression test of the stamp path, and a plan reviewed twice (auth tier).

## OI-347 — Free-access codes: the founder wants to give out codes that grant PRO for a number of days with no payment (distinct from percent-off promo codes, which cannot reach 100 percent because Razorpay cannot charge zero); no mechanism or entry screen exists

- **Status**: OPEN
- **Blocked on**: none (a plan is the next step; the founder asked for the feature on 2026-10-16)
- **Verified**: 2026-10-16 - by reading `supabase/functions/validate-promo/index.ts` and `lib/shared/widgets/paywall_sheet.dart:198-318` and the live `promo_codes` table (read-only): a promo code is a percent discount typed into the paywall, re-derived server-side by `create-razorpay-order` and charged through Razorpay; there are three codes (30, 20, 15 percent), none used; there is no screen to create codes (a code is a row in `promo_codes`), and no code can reach 100 percent usefully because a zero-rupee Razorpay order is not possible (believed, not tested)
- **Identified**: 2026-10-16 · filed via mint_oi.sh from branch `referral-migration-160`

Source: the founder's answer of 2026-10-16 to the N5 question ("i want to give out codes for people to use pro features"; "yes i want that feature. file it as an OI for now"). The percent-off promo mechanism cannot serve it, so a separate grant path is needed.

Impact: the founder cannot hand out free PRO access (testers, creators, partners, marketing give-aways) without editing `subscriptions` by hand (the live table already holds one `manual_...` admin-grant row).

Fix options (to be planned, not decided): (a) a `free_access_codes` table (code, days, max_uses, valid_until, is_active, per-user once) plus a redeem Edge Function that inserts a `subscriptions` row with a distinct plan value, modelled on `redeem-referral` / `private.grant_referral_days` (which already extends the latest active row); (b) reuse the referral redeem screen for a second code type. Open design points: the plan label and every reader that branches on it (the profile dossier, the expiry banner, the admin revenue tab that must not count a free grant as revenue), abuse limits (per-user once, per-code cap, expiry), whether a free-access user may later buy (see OI-341 Piece A stacking), the admin entry path for creating codes (no screen exists), and tier (catastrophic: it grants entitlement).

## OI-348 — Post-build check list: every founder-owned device, signed-in and live-state check still pending, to run once after the final AAB/APK build

- **Status**: OPEN
- **Blocked on**: the final AAB/APK build (founder-initiated, `/build-apk` from CI-green `main`); no code work. Ticking a row here is the founder's report; the agent then records it in the named ledger row and flips the OIs listed under "Flips".
- **Verified**: 2026-10-17 - by reading every `terminal_state: blocked_on_user` row of `docs/audit/*.closure.yaml` (118 rows) and the OI board, and keeping only the rows that are CHECKS (something to run or observe). Rows that are decisions or go-aheads are not here; they stay on their own OIs. Re-checked 2026-10-20 against `main` 7266ea93: added the shipped Unit C steps (A10, PR #129), the OI-349 look (A11), the OI-341 Piece A payment read (C7, PR #124, deployed v25/v29 with the switch unset), and a note for the dark LOG-per-exercise flag (PR #128), whose device check belongs to its flip.
- **Identified**: 2026-10-17 · filed via mint_oi.sh from branch `pending-checks-oi` (founder request: "create an OI compiling all the checks pending ever ... after a new aab/apk build at the end")

**Before the build (added 2026-10-21, OI-341 B2a):** the VPS `.env` `RAZORPAY_KEY_ID` must hold the LIVE key ID (`rzp_live_...`, the public half of the pair, from the Razorpay dashboard). Today it holds a `rzp_test_` ID while the server's secrets are the live pair, and the client opens checkout with its own build-time key (`AppConstants.razorpayKeyId`, `app_constants.dart:189`), so an AAB built as-is would fail at checkout. After the build, also run one real purchase from the phone (90% code, refunded) as part of the B2b checks.

How to use: build once from the last merged `main`, install on the phone, sign in with one FREE and one PRO account (plus one throwaway or lapsed account where a row says so), then walk the sections in order. Section A needs the phone, B needs a signed-in session or JWT (a dev build or test account), C needs no build and can be run any time with the founder's go for live reads. W runs on the founder's Windows clone, no build.

### A. On the phone (release build)

- A1 `age-floor-signup-consent` DEVICE-CHECK-AGE-CONSENT: sign up on the phone with the 13-plus age floor and the sign-up consent; then read `public.users` for the new row (age/consent stamps, `terms_version` v2).
- A2 `auth-recovery-code-length` U16 (password reset): request a reset code, expect 6 digits, enter it, set a password, sign in. Every shipped APK is 6-only, so the hosted `mailer_otp_length` must stay 6.
- A3 `measurements-flag-flip` FLIPPED-BUILD-CHECK (replaces `coach-measurement-surfaces` AGENT-WEB-CHECK and DEVICE-CHECK-C, and `coach-measurement-sheet` DEVICE-CHECK, `coach-measurement-bounds` DEVICE-CHECK-A): with the body-measurements flag ON by default, (1) open the measurements sheet from the Home banner or the Weight link (an account that measured within 28 days or is under 7 days old has no door; use the dev clock), with the REAL keyboard on a small phone; (2) the Progress comparison card header at 360 dp in the real font; (3) the chat chip's scroll follow, its X, TalkBack and Back-dismiss; (4) enter an out-of-range value and see the rejection.
- A4 `coach-history-correctness-client` DEVICE-CHECK: on a build from `main` at or after fdf06564, restore on a SECOND device and see one live row per exercise-day on its workout day with the right sets; then delete an exercise log, re-log it at a different set count, and see only the re-log.
- A5 `swap-cross-device-reconcile` OI-284 / OI-303: after a restore, the completed Oct 1 day-swap row shows its swapped title (the title healer); then OI-289: the two-device nutrition walk (web and phone, same account).
- A6 `profile-share-grow-order` F1 and F3: Profile tab spacing, SHARE & GROW below AVYA and above SUBSCRIPTION, the REPORTS card ends with ONE Photos row; Progress shows the PRO hint and opens the paywall for FREE, the timeline for PRO; Saved opens saved photos; bottom navigation stays on all three screens; the back arrow and Android system back return destination to hub to Profile; run T10-T15 of that batch's tests on the device if desired.
- A7 `progress-photos-client-b2` X1, X2, X3: a free account's upload shows the paywall for a refusal and "Upload failed" otherwise; a lapsed account sees today's grey tile where a signed URL fails; the screens behave on the device.
- A8 `streak-freeze-restore-ownership` RESTORE-TRANSPORT-NO-TIMEOUT: a fresh install or sign-in on the phone restores against the paged function (v10); then the agent reads the per-request rows line from the function logs, compares each count with a live `count(*)` for the founder's user and reads `restore_step_done` / `restore_completed` from `client_errors` against the 2026-10-06 baseline (single-call `total_ms` 15,034 to 127,281).
- A9 PRO phase ensure, Piece A (PR #120, merged be0d8f89): the founder's device check of the build that carries it (the plan names it before the two kill switches are removed). The exact steps are in `docs/plans/` for that branch and the memory note `project_pro_phase_ensure_piece_a_2026_10_16`; no ledger row spells them out, so write them into this row before the walk.
- A10 `referral-unit-c-client` U2 (Unit C, merged PR #129 7266ea93): (1) as a referrer, Profile > Invite Friends shows the counters block (friends joined, subscribed, PRO days earned, pending) and no friend names; (2) on the first open after an install no credit notice appears (the first run records a silent baseline); after a new credit lands, the next open shows the Home referral credit slot, and a dismissal survives a restart; (3) in "GOT A CODE?", an expired, own or already-redeemed code (and a friend who has paid) shows the server's specific reason, not "Could not apply code"; a valid code shows "+7 days" only once the subscription reads back; (4) the friend disclosure line is on all four code-entry surfaces (welcome, sign-in, the apply sheet, the invite sheet). See PX in section B for the API half.
- A11 `referral-unit-c-client` W2X (OI-349): on a short phone (about 640 dp tall) set the system font to the largest size and open the onboarding welcome screen; note whether the CTA column is clipped. Under the test font it overflowed 28 px BEFORE Unit C; the real font is unmeasured. The founder then decides whether 2x on that screen is supported.
- A12 `log-exercise-flip` FLIPPED-BUILD-CHECK (flip precondition 3, amended by the founder 2026-10-20 to run after the merge on the release build; one LOG per exercise is now the default). Accounts: a NEW account (blank blocks, set 1 mirrors faded, LOG, UNDO, `All exercises logged.`, gold FINISH, receipt) and a RETURNING account (faded weights, normal reps, `· PREFILLED` (does it read as a total or a weight?); a tap selects all on Gboard and on the Samsung keyboard; no keyboard flicker on the first keystroke into a faded field; typing one field turns it normal; a WELCOME BACK prefill is faded). RE-OPEN: after more than 5 s; a double tap on LOGGED; on the last exercise; in a superset during the reveal scroll; while another exercise's UNDO toast shows; then `+`/`−`; then FINISH without re-LOG (the re-opened line names it; COMPLETE, then check the receipt); tap LOG on the last exercise, then again at about 1 s and 2 s. FINISH: `+` after LOG (`Partly logged`); one exercise skipped (calm line); nothing logged (COMPLETE disabled, the block line readable at the largest font with the keyboard up, OFF and LOG; CONTINUE and ✕ CANCEL work); all sets warm-up (0%, no crash); a warm-up flagged (header, percent and dialog agree). Coach chat: a workout draft with no sets cannot be confirmed; DISCARD works. Navigation: leave + RESUME keeps logged, typed-unlogged and fade; scroll far away and back with typed values and with a faded value cleared; typing latency in a faded field on a low-end phone; kill the app (the workout is gone, expected); review mode shows no re-open text. Types: timed, cardio (decimal minutes, then scroll away and back), distance, bodyweight, weighted_bodyweight, custom; swap/add/remove then LOG. Environment: a second account on the same device; the coach mid-workout; TalkBack (double-tap activates LOG, LOGGED and UNDO; the LOG toast is read; RE-OPEN announces `<name> re-opened`; a field announces its unit; a faded field says `Prefilled value`; editing a logged set inside the 5 s toast re-announces it, expected); the FINISH duration row on a 360 dp phone at 1.0 font (one line); the largest font on a 320 dp phone (card and FINISH dialog; also 1.3x on 360 dp); bright-light legibility of faded vs normal; web at phone width and a smoke on app.icanbefitter.com right after the deploy (`vercel.json` builds `main`, so web testers see the flip first). **Web result 2026-10-21 (founder, app.icanbefitter.com, returning account):** set 1 faded prefill, LOG, and RE-OPEN after LOG passed; FINISH with nothing logged not walked (the founder had already logged; covered by `log_exercise_finish_dialog_test.dart`); the coach workout-draft card is reachable only on the legacy path, covered by tests. Found on the way: OI-368, OI-369 (coach claims a log before the tap), OI-370 (Train row stale after a coach log), OI-371 (names cut in the expanded day row). Still open for the phone: everything Android-only (TalkBack, Gboard/Samsung keyboards, font scale, low-end phone latency, kill-the-app).
- A13 `oi341-piece-b2b-client` B2B-DEVICE-CHECK (after the live session's merge and the AAB with the live key ID): as a referral-trial tester with under 7 days left and the Home expiry banner not dismissed today, tap RENEW; the paywall shows "Your paid plan starts when your free days end." under the price cards and the Razorpay checkout description carries the same sentence; buy (90% code); afterwards the Profile PRO card shows the stacked end (trial end + 30) and today's EST date. With the door shut, the same tap shows "Your free PRO days are still running. You can subscribe once they end." and opens no checkout.
- A14 `oi414-promo-no-gateway-retry` PROMO-AND-SWAP-ON-BUILD (on the first build that carries PR #174, `a69a54e0`): signed in on the phone, open the paywall and enter a known active promo code (it shows the discount) and an unknown one (it shows "Invalid promo code"); then, on a PRO account, make one day swap on the Train tab and see the allowance line count it. A gateway error after the handler ran cannot be forced from a device, so this only shows that the two flagged calls (`validate-promo`, `consume-day-swap`) still behave on normal answers. Afterwards the agent reads `client_errors` for `edge_function_no_retry_quota_call`: a row means a gateway 502/503/504 was met and the call was not sent again (LOW priority, so a missing row is not proof of none).
- A15 `sync-storm-first-sweep` PHONE-FRESH-LAUNCH (on the first AAB that carries PR #172, `d1292a79`; ledger row U5, OI-420 and OI-423): force-stop the old app, install the AAB, sign in on the phone as `upendraprasad19@gmail.com` with the server quiet and no other client signed in, and keep the app in front for 10 minutes. Note the seconds from tapping the Google button to a usable Home screen and whether the 'Sync paused' banner appears. Afterwards the agent reads that window from the gateway and `client_errors`: the request count against the web Day-0 result (laptop, 2026-10-25: 381 requests, 0 `workout_log_exercises` upserts), `first_sweep_postponed`, and any `restore_sync_*` timeout. Then cold-start the app once more and note the seconds to Home again: OI-420 has no startup timeline events yet, so these stopwatch times are the only numbers. A day later relaunch once and the agent records the postponed sweep's request count (the phone side of S1).
- A16 `oi358-unique-exercise-names` UNIQUE-NAMES-ON-BUILD (on the first build that carries the OI-358 fix; diagnose `e6a4d9`): on a Push day press START, tap Add Exercise, search a name already in the workout: the row is grey, tagged ALREADY IN WORKOUT, and a tap does nothing; pick a different exercise and it is added. Open Swap on a card: a name held by another card is grey the same way. On the same Swap sheet use + ADD EXERCISE and create a custom exercise named like another card: the message "... is already in this workout." shows, no UNDO, and the custom exercise stays in the library. In the coach, ask to swap one exercise for one already in today's workout: it answers that it is already there and nothing changes. Note the release-build behaviour of anything unexpected: the old crash was only ever reproduced in a test build.
- A17 `telegram-surface-off` TG-DEVICE-CHECK (on the first build that carries the OI-466 PR; added 2026-11-06): (1) open the AI Coach tab and tap the three-dot menu: it lists `Clear conversation` (and `Upgrade to PRO` on a FREE account) and nothing about Telegram; (2) open the paywall (Profile, Go PRO): the perk list reads `Weekly AI nutrition report` with no Telegram wording; (3) on an account that had switched the coach to Telegram before (its saved `coach_channel` is `telegram`), open the AI Coach tab: the chat, quick prompts and input bar are shown, not a "Coming Soon" screen. Step 3 is the only proof of the saved-channel case, because the screen cannot be rendered in a unit test.
- A18 `oi493-nutrition-parity` MEAL-PARITY-CHECK (OI-493, closed 2026-11-12; diagnoses ec6f6c and 4cb58f; ai-proxy v101). Steps 1-4 can run on the live web app at any time (it serves 692cb371); repeat them on the phone, and run 5-6 there, on the first build from `main` at or after 692cb371: (1) tell the coach a meal (for example "had 2 rotis and dal for lunch"): it appears today on the Nutrition screen in the slot you named, or the slot for the current time, with its items, fibre and macros, counted like a screen meal; (2) log the same food twice from the Nutrition screen and once more through the coach: separate entries, each counted in the day's totals; (3) tap a log button twice quickly: one entry is saved; (4) delete a repeated entry and tap UNDO: exactly that entry comes back; delete two entries in a row and tap the FIRST snackbar's UNDO: nothing is restored (only the latest delete can be undone); (5) on the phone with its timezone set east of India (for example Tokyo), log a meal through the coach: it lands on today's India date; (6) on a phone that had meals logged before this build, open Nutrition after the update: every earlier meal is still listed once, with its totals unchanged.
- A19 `voice-input-unified` T8-VOICE-DEVICE-CHECK (on the first build from `main` that carries the voice-input PR; plan `docs/plans/voice-input-unified.md`; added 2026-11-14): (1) Coach tab: tap the mic once, speak, see the words form live with Stop and Send beside them; tap Stop, the words stay in the field and can be edited; tap the mic again, speak, tap Send, the message goes out as if typed. (2) Nutrition tab, Log Food, type tab: the same mic. Say about ten food phrases aloud in Hindi and English mixed (for example 'do roti aur dal', 'ek glass chai', 'paneer sabzi with rice'), tap Send each time and note which are analysed, which come back as an error and what the field holds afterwards (a failed call must keep the words). (3) As a FREE account at the 10-a-day cap, tap the mic: the paywall (or the PRO limit snackbar) shows BEFORE it listens. A server 429 reads as the limit message, not a generic failure. (4) Leave the mic running and switch tab, then lock the screen: it must stop on its own and leave no recording indicator. (5) Read the merged release manifest (`build/app/intermediates/merged_manifests/.../AndroidManifest.xml`, or `aapt dump permissions`): it must carry `INTERNET` and `RECORD_AUDIO`, and a RecognitionService query. (6) Deny the microphone once and confirm the message ('Microphone access is off ...'), then allow it in settings and retry. (7) On a FRESH install, take 10 seconds or more to tap Allow on the very first mic tap: it must start listening, with no 'Could not hear you'. (8) Dictate a long phrase (a full meal, two lines of text) on the Log sheet AND in the Coach composer (amended 2026-11-26, OI-348 Landing 3e, diagnose c7e3a2): the field shows up to six lines, the newest in view while speaking; after Stop the whole text, scrolling past six lines; a Hindi phrase shows uncut; on a small phone with the keyboard open the chat above stays usable. Flip: record in the voice-input closure ledger rows `T8-DEVICE`.
- A20 `generator-killswitch-3a3c` GENERATOR-DEVICE-CHECK (moved here by the founder on 2026-11-17 from board card t308, so the 3A / 3C kill-switch deletion could merge; run on the first build from `main` that carries PR #294, signed in on a PRO account): (1) Strength focus: set the Physique focus to Strength on a build_muscle plan and open a session of 60 minutes or more; the main lifts sit at the floor of their goal rep band and the rest between sets is 30 seconds longer than without the focus. (2) Injury finisher on a Cut or Maintain plan with gym equipment (a Build plan has no finisher by design): save an injury in Edit Profile, then open Train; the finisher on its days is Stationary Bike Sprints only (the 4-minute version under 60 minutes), and with home equipment there is none. (3) Hold weeks (Unit 3D, `docs/plans/2026-11-16-generator-step3d-hold-weeks.md`): the founder's own walk of "Keep training Phase 1" into the Monday-aligned hold week and the NOW marker past week 4. Train and Home showing the same minutes passed on 2026-11-17 and is not owed. There is no kill switch left to flip (OI-514 and OI-516 closed in PR #294); a failure files a new OI against the unit.
- A21 `diet-grams-toggle` DIET-VIEW-DEVICE-CHECK (OI-517, closed 2026-11-19; moved here by the founder on 2026-11-19; run on the first AAB from `main` that carries PRs #298 and #300): (1) Profile an existing account: Diet chart opens on Portions, the switch at the right end of the BMR / TDEE / TARGET card shows PORTIONS selected. (2) Tap GRAMS: every plan row, the swap sheet, the portion sheet, the Search any food rows and the PDF show grams with the count in brackets (for example '60 g (2 idli)'), a food already in grams shows once ('100 g'), liquids show ml; the calorie, protein, carb and fat figures do NOT change; tap PORTIONS and everything returns. (3) Kill the app and reopen it: the chosen view is kept. (4) A fresh account that finishes onboarding opens the Diet chart on Grams. (5) The three figures and the switch fit side by side at 360 dp with the real DM Sans font, at the largest font size too: no clipped digit, no overflow. (6) A phone that already had the app before this build shows ml on the liquids after the first launch (food library seed v9). The switch look (equal chips, active one gold) was approved by the founder on 2026-11-19. There is no kill switch; a failure files a new OI against the unit.
- A22 `weekly-report-maintain-callout` MAINTAIN-CALLOUT-DEVICE-CHECK (OI-518 closed 2026-11-18, PR #301, plus its follow-on 2026-11-19; run on the first AAB / APK from `main` that carries both; use the 1M or All window, the 1W window drops weigh-ins of 7 days or older): (1) A Maintain profile (target 75) with weigh-ins falling inside the 3 kg band: the green line 'Holding the line · 1.0 kg from your 75 kg target', never 'Adjust your nutrition'; rising inside the band: the same line, never a date. (2) A last weigh-in 3.4 kg or more from the target: the orange line '3.4 kg above (or below) your 75 kg target · adjust your nutrition to hold the line'. (3) Two weigh-ins only a day apart still draw the line. (4) A last weigh-in older than 7 days adds ' · as of 3 Nov' (with the year when it is another year); one 7 days old or newer does not. (5) A Cut profile with a whole target looks unchanged: date sentence, no 'as of', and two weigh-ins under half a week apart draw nothing. (6) The line wraps instead of overflowing at the largest font size. A failure files a new OI.
- A23 `oi479-clear-conversation` COACH-CLEAR-DEVICE-CHECK (OI-479, closed 2026-11-19; moved here by the founder on 2026-11-19; PR #257, merge 0b87f5bb, diagnose 5970aa, migration 177 ledgered; run on the first build from `main` that carries it): (1) AI Coach tab, three-dot menu, Clear conversation: a confirm dialog appears; Cancel changes nothing; Confirm empties the thread. (2) Send a new message: the coach answers without referring to the hidden turns (long-term memory is kept). (3) Today's unresolved workout completion tile, if any, stays until the day is done. (4) Sign out and sign in online: the thread stays empty and the new messages are there. (5) On a second device or the web app signed in to the same account, the thread is empty too (the clear time syncs through user_preferences.coach_chat_cleared_at). A failure files a new OI against the unit.
- A24 `release-crash-report` CRASHLYTICS-RELEASE-CHECK (added 2026-12-06 from the external review of `2bba0ee`; founder: "Yes, file the five entries"; run on the first signed release AAB / APK): (1) on the signed build, signed in, cause one crash (a debug-only crash trigger is not in a release build: ask the agent for the way to force one before the session); (2) reopen the app, wait a few minutes, open the Firebase console, project AVYA, Crashlytics: the crash is listed against this build's version, and its stack shows readable names, not scrambled ones. Not listed, or scrambled: report it; that is a finding, not a failed check.

### B. Signed-in session or JWT (dev build, test account or the phone)

- B1 `referral-hardening-migration-160` PX: through the real API with a user JWT, (1) open the Invite Friends sheet as a referrer and confirm it loads; (2) as a referee run a restore; `hasRedeemed` swallows errors, so a silent 42501 would show only in telemetry. The SQL-level equivalent already passed on the live project (R4, R6).
- B2 `coach-measurement-entry` PROBE: a live REST probe of PostgREST omit-key semantics with a test user.
- B3 `gemini3-limits-caching` A5-SMOKE: one FREE and one PRO account chat in the app (or hand over a test account); the agent reads the counters.
- B4 `coach-history-correctness-tools` D1: authenticated coach-tool smoke on ai-proxy v93 showing the corrected volume and `total_reps`.
- B5 `promo-codes-server-only` PROMO-CHECK (migration 163, applied live 2026-10-24): signed in (any build, web is fine), open the paywall and enter a known active promo code; it must show the discount, and an unknown code must show "Invalid promo code". This proves validate-promo's service-role read still works after the client grants were revoked (the database side is proven: live verify P10 and P13). **Result 2026-10-25 (founder, `icanbefitter@gmail.com`, a free account, app.icanbefitter.com on iPhone): PASSED.** A known active code showed its discount and an unknown code showed "Invalid promo code"; this was the last open condition of OI-406, which is closed with this entry.
- B6 `payment-hardening` PROMO-AND-ORDER (after the deploys of `validate-promo` and `create-razorpay-order`): signed in, open the paywall; (1) a known active code shows the discount and checkout opens at that price; (2) a code that is expired or used up shows "This code has expired" / "This code has reached its maximum uses" and NO checkout opens with it (an unusable code used to be dropped silently at order time); (3) the 8th code check within one UTC clock hour (the bucket is the UTC hour, so it ends at :30 IST), counting the checks of steps (1) and (2) and any earlier ones in that hour, shows "Too many attempts. Try again in N minutes. (N = the minutes left in that bucket)", not "Network error"; use an INVALID code such as `NOPE` so the field stays editable (after a VALID answer the paywall shows APPLIED and the button is disabled); if the bucket already holds 7 or more checks the first tap is refused and the counter row is unchanged, so start just after a :30 IST boundary; run (3) after the limit-7 deploy of `validate-promo`. The function logs show `order_abuse_guards=on` for each request. **Result 2026-10-25 (founder, same account): (1) and (2) PASSED; (3) PASSED at the OLD limit of 20.** The 21st check showed "Too many attempts. Try again in 32 minutes." at 9:58 IST (the bucket ended 10:30 IST), and the coordinator's read afterwards showed `promo_validate used = 20` (the 21st was refused and not counted) and `create_order used = 1` (checkout opened at the discounted price). The founder then lowered the limit to 7 per UTC-hour bucket (branch `promo-limit-7`, OI-366 Update 2026-10-25); (3) is re-run at 7 after the deploy. **Re-run 2026-10-25 at 7 (after the `validate-promo` v23 deploy; founder, same account): PASSED.** Seven checks with an invalid code were counted and the 8th showed "Too many attempts. Try again in 30 minutes." (bucket 08:00-09:00Z, the screenshot taken at about 08:31Z); the coordinator's read afterwards showed `promo_validate used = 7` for that bucket, last updated 08:30:42Z (the refusal was not counted).

### C. Live-state reads and dashboard looks (no build; need the founder's go for live reads)

- C1 `coach-history-correctness-tools` D2 (weekly-report v35: a new report row with the 7-date window), D3 (weekly-recalc v28: function log of a run with a deduped progression input), D4 (i-see-you-callout v13: first cron tick log and `cron_call_log` row), D5 (pr-detection v20: first cron tick log, live `cron.job` schedule `0 * * * *`, the read-only row query); D6 future-prediction is a deploy-or-decline decision, not a check.
- C2 `measurements-flag-flip` CLOUD-ROWS-RECHECK: `select count(*) from body_measurements` (0 when the flip was accepted).
- C3 `auth-recovery-code-length` U18: a live Management API read of the hosted `password_min_length` and `password_required_characters` (the forms promise 6).
- C4 `oi_unit1_backlog` OI-54: sign in to `/admin`; if 403, confirm the founder's `auth.users.id` is in the `ADMIN_USER_IDS` secret.
- C5 `referral-pay-on-conversion` N6: look in the Razorpay dashboard for any payment flow where the payer controls the notes (a Payment Page or Button with a custom field, or a website checkout), at one of the plan amounts.
- C6 `coach-measurement-bounds` REJECTION-REVIEW: after the build is in use, read live `client_errors` for the rejection rows and adjust the bounds table (D5) if needed.
- C7 `oi341-purchase-in-trial` (superseded 2026-10-23 by C8: the switch is now ON; `verify-payment` v29, `razorpay-webhook` v33): after the next real payment, read its `subscriptions` row. With stacking ON and no active row the paid cycle is `start_date` = the payment time and `end_date` = `start_date` + 30 or 365 days; with an active trial row `end_date` = trial end + 30 or 365 (C8). The function logs carry `stacking_switch=on`. Needs no build.
- C8 `oi341-live-session` (live 2026-10-23: `create-razorpay-order` v18, `razorpay-webhook` v33, `verify-payment` v29, `ENABLE_SUBSCRIPTION_STACKING` and `ENABLE_TRIAL_PURCHASE` both true; ledger rows `L-TESTER-PROBES`, `L-RECON-24H`, `L-REFUNDS`, `L-PAYMENTS-LIST`, `L0C-PROMO` in `docs/audit/oi341-piece-b2-door.closure.yaml`). Real money, in this order, each its own go: (1) create the one dedicated 90% code; (2) a never-paid free tester buys: the web checkout opens on the live key and the row is start = payment time, end = start + plan days; (3) with the live webhook paused in the Razorpay dashboard, a second never-paid tester pays so `verify-payment` writes the row (the ON path there); (4) a referral-trial tester buys through the new web client: paid end = trial end + plan days, start = payment time, trial row unchanged, the paywall line and checkout notice shown; (5) read-only reconcile R1 (short paid rows = 0) and R2 (unresolved `payment_record_failed` / `stacking_switch_mismatch` = 0) now and again about 24 h after the door opened (2026-10-23 evening); (6) deactivate the code, refund each payment, cancel (never delete) the tester rows. The OFF-branch alarm drill (`L2-DRILL`) cannot run while stacking is ON and is owed only if the writers are ever rolled back. Rollback if a payment misbehaves: unset `ENABLE_TRIAL_PURCHASE` and redeploy `create-razorpay-order`. Needs no build.
- C9 `payment-hardening` LOGS-AND-RECOVERY (after the deploys of `verify-payment`, `razorpay-webhook`, `create-razorpay-order`, `validate-promo`): after the first real payments, read the four functions' logs: no PostgREST error object, Razorpay body, notes or raw promo code appears, only codes, ids and the bounded forms; a refused capture shows either `capture refused, payment already captured; continuing` (the row is recorded) or the summary line and a 502. These are OI-407's two live checks; record them there too.
- C10 `oi410-verify-nonactive-row` REPLAY-REFUSAL-LOGS (`verify-payment` v32 with the OI-410 gate is LIVE since 2026-10-27 14:57 UTC; IF SEEN, else N/A: a missing line proves nothing, because a refusal needs an operator-cancelled row replayed by its owner): read `verify-payment`'s logs for `replay refused, row not active payment_id= status=<token>` (a captured payment whose row is not active) and `replay unconfirmed payment_id= code=<pg code>` (a replay door that could not read the row). Neither line is an alert. A `replay unconfirmed` for a payment whose row is active and readable is a rollback trigger (plan, rollout step 6). OI-410 does not wait on this row.

### W. On the founder's Windows clone (no build)

- W1 `hook-cwd-fail-open` OI-384 WINDOWS-HOOKS: on the Windows clone, after pulling the merge, start a Claude Code session, `cd supabase/functions` in one Bash call, then run `git commit --dry-run -m probe` in the next. PASS = `[git-safety] BLOCKED`. A non-blocking hook error instead means Claude Code fell back to PowerShell (Git Bash not found): install Git for Windows or set `CLAUDE_CODE_GIT_BASH_PATH`. The hook commands need a POSIX shell (`docs/architecture/hooks.md`, diagnose `8f3e35`).

### S. The live web app, in the founder's browser (no build; ledger row U5 of `docs/audit/sync-storm-first-sweep.closure.yaml`, plan section 9)

Use a laptop in a NORMAL browser profile (a guest or private window is discarded when closed, which S1 cannot survive), with the server quiet and no other client signed in, and do not use the phone that is also used to chat with the agent: an iPhone Safari tab freezes when the app is left (OI-439). Day 0 PASSED on 2026-10-25 (laptop, Chrome guest window, Google OAuth, web 1.0.0+48 = `d1292a79`): 381 requests in the session against the 2,228 baseline, 0 `workout_log_exercises` upserts (morning: 633; 281 live rows), `scheduled_workouts` 140 upserts for 140 rows (morning: 280), every other workout table about once per row, 0 responses of 400 or above, `first_sweep_postponed` present, no sweep step, no timeout. The restore took 40 s (morning: 30 s): A1 does not target restore time.

- S1 DAY-PLUS-1 (a relaunch at least 24 h after the first launch in the SAME profile): sign in once in a normal Chrome profile and note the time, then reload the tab at least 24 h later. If the 2026-10-25 21:41 IST guest window is still open and untouched, reloading it at or after 21:45 IST on 2026-10-26 serves as S1. The agent records the postponed sweep's request count per table. Input to OI-417 and OI-425.
- S2 PATH-B (in-app sign-in with email and password on the web): sign in, close the tab and reopen it within the hour, then once more after more than an hour. The agent records which launch swept (the marker is honoured only within the hour).
- S3 RELOAD-MID-RESTORE: on a fresh sign-in reload the tab ONCE while the restore screen shows. The agent records how many exercise rows push afterwards. Input to OI-426 and OI-424.
- S4 OFFLINE-FIRST-LAUNCH: with the network off, open the app on an empty profile and sign in if the screen allows it (the marker is written, the restore fails, nothing is pushed); switch the network on and relaunch. The agent records the next online launch.
- S5 FORCED-FAILURE (a tab killed mid-sweep): on a profile whose sweep is due (after S1), close the tab while the sweep runs and relaunch. The agent records whether the retry re-sends rows the incremental save had already flushed. Input to OI-416.
- S6 `voice-input-unified` T9-VOICE-WEB-CHECK (live web app after the voice-input PR is deployed; plan `docs/plans/voice-input-unified.md`; added 2026-11-14; a normal profile, any signed-in account): (1) Chrome on desktop and Chrome on Android: tap the mic on the Coach composer and on the Log Food type tab; the browser asks for the microphone ONCE, the words form live, Stop keeps them, Send sends. Speak with `en-IN`. (2) Safari (macOS and iPhone): note whether the mic shows and works; if the browser has no recognizer the mic must be hidden or say speech is not available, never a dead button. (3) Firefox: the mic must NOT show (no recognizer). (4) Deny the permission in Chrome and confirm the 'Microphone access is off' message; reload and retry. (5) Switch tabs mid-dictation: it stops. (6) Take about 20 seconds to answer the browser's microphone prompt on the first tap: the budget after the prompt is raised is 15 s, so note whether the session still starts or ends with 'Could not hear you' (what the browser does after our abort is not established), and whether a second tap then works. (7) Tap the mic, stop, and tap again within a second, three times in Chrome: no stuck state and no 'Could not hear you' (a web start exception is retried once). Record the result per browser in the voice-input closure ledger rows `T9-WEB`.

### Walk log 2026-11-22 (AAB 1.0.0+50, Android phone + web, founder-run; accounts Upendra PRO and Chintamani FREE, a brand-new account made for A1)

Checked (result): A1 PASS (under-13 dates greyed; `terms_version` v2 stamped 15:31 UTC). A2 PASS (reset code, new password, sign-in; digit count not stated). A3 PASS (all four). A4 PASS by an edited log read back on a fresh web restore (the literal delete-and-re-log was not run). A6 PASS (order, one Photos row, timeline for PRO, back chain). A8 PASS (restore `status=success`, 12-13 s; the log labels the path `singlecall`, so whether it is the paged v10 path is NOT established). A10 PARTIAL (own code refused with a specific reason; the counters block is hidden by design until a friend joined, `referrer_counters_block.dart:28`, so it cannot be seen without a second account; steps 3-4 not run). A11 PASS (largest font, not clipped). A17 PASS for steps 1-2 (no Telegram wording; step 3, the saved-channel case, needs an account that had Telegram set). A21 PASS (Portions default, Grams toggle, persists a force-close). A23 PASS.

FAILED (each filed as a bug, see the OIs minted from the walk): A5 part 1 (completed Oct 1 row not shown: Phase I week 2 history lists only Sun and Mon of seven days, on web and phone, while the cloud holds Tue-Fri completed); A5 part 2 (every meal and the day total shown at TWICE the cloud value after a restart, reproduced on a new account; cloud correct); A7 untestable (a FREE account has no upload button, Progress Photos is fully locked: product call); A10 REGENERATE (RLS 42501 on `referral_codes`, silent); A18 (coach meal stored as ONE lumped item, 280 kcal against the screen's 360 kcal for the same food, no per-item breakdown, auto-confirms after 5 s).

Still PENDING: A5 OI-289 beyond the nutrition walk, A9 (no written steps), A10 steps 3-4, A12, A13, A14 (promo half belongs on the web, the swap half needs a PRO swappable day), A15, A16, A19 (the mic dropped the start of a long sentence: a bug, steps 2-5 not run), A20, A22, all of B, C, W, S. A12, A16 and A20 need a workout day and were parked to Monday 2026-11-23.

Fix status (2026-11-23): all 12 walk observations diagnosed (board artifact, memory `project_oi348_device_walk_2026_11_22_inflight.md`). A5 part 2 is fixed by Landing 1a-i (diagnose b1d2a8: the dropped chat channel's launch pull wrote item-less copies of every recent meal; leg off, copies removed once) on branch `oi348-device-walk`; RE-CHECK on the next build: log a meal on the phone, force-close and reopen twice, then refresh the web: the meal and the day total show once on both. Until Landing 1a-ii (`docs/plans/nutrition-slot-sync.md`, in review) a meal logged on the web reaches a phone that already holds data only after a sign-out and sign-in there. The free-account PRO chips (coach header and Profile) are grey in the same landing (decision P4): RE-CHECK on Chintamani. Landing 1a-ii (diagnose a6c4e2, migration 181) merged 2026-11-23 (`70add5cf`): the per-meal slot sync replaces the sign-out workaround; RE-CHECK OI-281 on two devices. A5 part 1 (B3/B7, diagnose 5c8e2a) and A19 (B5, diagnose 6d9f3b): fix landed in Landing 1b (branch `oi348-landing1b`); RE-CHECK on the next build: a past Phase week's sheet lists all seven days, a long past phase shows a chip per week, a past receipt's PHASE equals its chip; a long dictated sentence keeps every word. Their kill switches go with OI-524. Landing 2 PR A (branch `oi348-landing2`): the rank message (B8, diagnose 8b1f3d: the floor rank SD2 is never announced; migration 184 + `evaluate-rank-promotions` and `proactive-coach-promotion` deploys), A3 unit sync (B9, diagnose e9a6c1: the Profile Units switch and the sheet unit are per-user profile fields; migration 185) and A8 restore time (B10, diagnose a0d5f7: the function's reads run 3 at a time, the readiness read overlaps the call; `restore-user-snapshot` deploy): fix landed in the branch, RE-CHECK after the applies and deploys on the next build: a new account's first SD2 shows no promotion card or push; inches set on the phone show as inches on the web; a fresh sign-in restore is faster and its `restore_timings` lines are read. Their kill switches go with OI-525. A10 REGENERATE (B2, diagnose c2e8a4): the server makes codes (migration 186 `issue_referral_code()`, branch `oi348-landing2-referral`, PR B); the sheet shows an error with TRY AGAIN instead of doing nothing. RE-CHECK on the next build after the apply: on an expired code REGENERATE shows a new `AVYA-` code valid 7 days; with the network off it shows the error line and TRY AGAIN works once back online. PR C (migration 189: clients can no longer write `referral_codes`) merged 2026-11-25 (`def815d7`). Landing 3a (branch `oi348-landing3a`): A1 email confirm (B6, diagnose 918045) shows "Email confirmed. Setting up your account..." once the link is verified, and every sign-in / confirm sends one `auth_ensure_timing` line naming the slow step; P1 (diagnose a2f144) copy says all phases with no end point, phase numerals run past XII, the Profile journey card shows the block holding the current phase. RE-CHECK on the next build: confirm a new account and read its `auth_ensure_timing` row; the coach manual line goes live with the `ai-proxy` / `weekly-report` redeploy (founder go). A18 (B4+P5), P2 and P3 are Landings 3b-3d. Landing 3d (P3, branch `oi348-landing3d`, plan `docs/plans/oi348-landing3d.md`, diagnose b3f7d2): a missed workout of this week can be swapped into TODAY when today is a rest day (Train ⇅ / drag, Home long-press; spends the weekly swap; never via the coach); the old day shows MOVED and counts as rest; a Streak Freeze spent on it comes back (`refund:<date>` ledger marker). RE-CHECK on the next build: miss a workout, open the app on a rest day the same week, swap the missed day into today: MOVED on both days, the toast says the freeze is back when one was spent, the Profile freeze tile shows it, the streak counts the missed day as rest; from a later day the missed day stays PAST; long-press a past rest day on Home: it says it stays put. Kill switch `disable_missed_day_rescue` is removed after that check (this row). The per-row restore race every swap shares is OI-532.

Observations from the walk that are PRODUCT decisions, not checks: PRO ends at phase 12 in the copy, what happens at 13+; free upload of progress photos; swapping a missed past workout into today; the gold PRO chip reads as a status on a FREE account; the coach card should reuse the Nutrition screen's meal breakdown; body-measurement unit (cm on web, inches on Android) not synced.

### Flips (OIs and rows that close or unblock when their checks are recorded)

OI-312 after A4; OI-307 after A4 and C1/B4 (D1-D5); OI-308 after B4 (D1); OI-296 after C1; OI-269 after C1 and the D6 decision; OI-284 and OI-303 after A5 (OI-303 then deletes the `disable_completed_title_heal` kill switch); OI-345 after A3 (then removes the measurements OFF path); the LOG-per-exercise OFF-path removal OI after A12; OI-336 after A10 and B1; OI-341 after C8, A13 and the AAB purchase (then the OI closes); OI-406 closed 2026-10-25 (B5 passed); OI-349 gets the founder's decision after A11; the `referral-hardening-migration-160` row PX after B1; OI-350, OI-359, OI-360, OI-351 and OI-366 after B6 and C9; OI-407's removal starts after C9 and a week of `order_abuse_guards=on`. OI-423 after S1 to S5 and A15 (then it deletes the three sync-storm kill switches `disable_exlog_migrator_skip_unchanged`, `disable_skip_index_incremental_flush` and `disable_first_sweep_postpone` with their old paths); OI-424 after S3 and A15 (the founder accepts the cost in writing or has the shape made byte-stable; the Day-0 count is at most 1 row in 281); OI-425 and OI-417 after S1; OI-426 after S3; OI-416 after S5; OI-420 after A15. OI-493 closed 2026-11-12 with its check moved here: A18 records the result, and a failure files a new OI against diagnoses ec6f6c / 4cb58f. A20 (the generator device checks) flips nothing, because the 3A / 3C switches were already deleted in PR #294; a failure files a new OI against the unit.

### Decided 2026-10-17, so NOT a check

OI-342: the founder confirmed the 90 percent ceiling stands as a ceiling (permission, not a discount given); the founder chooses each code's percentage, so no floor is built and no check is owed.

## OI-349 — Onboarding welcome screen overflows at 2x system text on a 640-dp phone: the first screen's CTA column does not scroll

- **Status**: OPEN
- **Blocked on**: the founder's call on whether 2x system font on the first screen is a supported case; the fix is a layout restructure of `welcome_screen.dart` (`_cta` is a plain `Column` under an `Expanded` hero that scrolls), not a referral change.
- **Verified**: 2026-10-17 - by running the screen under `flutter test` (360x640, text scale 2.0, Ahem, the widest test face). The UNMODIFIED file already reports `RenderFlex overflowed by 28 pixels on the right`; with unit C's friend disclosure line the CTA column also overflows at the bottom. It fits through 1.5x. Real-font behaviour is not measured (Ahem exaggerates widths), so the real overflow at 2x may be smaller or absent.
- **Identified**: 2026-10-17 · filed via mint_oi.sh from branch `referral-unit-c-client` (ledger row W2X of `docs/audit/referral-unit-c-client.closure.yaml`)

Impact: a user with the largest accessibility font on a short phone may see clipped content on the very first screen. Fix shape (to plan): make the whole body scroll when the CTA does not fit (for example a `LayoutBuilder` with a minimum-height `SingleChildScrollView` over the hero and CTA, keeping the CTA pinned to the bottom when there is room), with a 360x640 test at 2x and a real-font measurement.

## OI-350 — verify-payment captures an authorized payment and echoes its Razorpay status before it checks that the payment belongs to the caller: any signed-in user who knows a pay_ id can trigger the capture or read the status

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-10-17 - by reading `supabase/functions/verify-payment/index.ts` on `origin/main` and on branch `oi341-purchase-in-trial` (found by hermes pass seat 2, L23; the diff does not change it): after the payment-id checks the function calls Razorpay `GET /v1/payments/<id>` with the account credentials, auto-captures an `authorized` payment (POST `.../capture`) and answers `Payment status is '<status>', not 'captured'`, all BEFORE the `payment.notes.user_id !== userId` ownership check (403). Any signed-in user who knows a well-formed `pay_` id can therefore cause the capture of another user's authorized payment or read its Razorpay status. Not exploitable for entitlement (the ownership check still precedes the insert) and ids are not guessable, so impact is low. Fix: move the ownership check above the capture and the status echo (needs the payment fetched first, so fetch, check notes.user_id, then capture). Catastrophic tier (a payment function): plan reviewed twice, B-pass, hermes, own deploy go.
- **Identified**: 2026-10-17 · filed via mint_oi.sh from branch `oi341-purchase-in-trial`
- **Update 2026-10-24 (payment-hardening U1, diagnose b5e8d2)**: OI-359 is the SAME defect; one fix closes both. Fixed in code on branch `payment-hardening`: the 400/403 ownership guards now run directly after the Razorpay GET, before the capture and the status echo (Deno 'U1:' tests, `verify_payment_owner_before_capture_writer_to_reader_test.dart`). Stays OPEN until the verify-payment deploy (founder-gated, plan section 6).

## OI-351 — razorpay-webhook: after a payment.authorized auto-capture, a failed insert (or a failed stacking read) leaves the stale authorized payload retrying a capture that Razorpay refuses as already captured, a 502 loop for up to 24 hours until the separate payment.captured event records the row

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-10-17 - by reading `supabase/functions/razorpay-webhook/index.ts` (found by hermes pass seats 1 and 4, L21 and L29): a `payment.authorized` event with `captured === false` is captured server-side BEFORE the row insert. If the insert then fails (non-23505), or, with `ENABLE_SUBSCRIPTION_STACKING` on, the stacking read fails, the function returns 500; Razorpay re-delivers the stale `authorized` payload, the handler tries to capture again, Razorpay refuses an already-captured payment, and the handler answers 502 (`Capture failed, will retry`) on every retry until Razorpay gives up (up to 24 hours). Only the SEPARATE `payment.captured` event that follows the first capture can insert the row, so the user is not stranded, but the loop is noise and hides a real failure. Fix: treat a 4xx `already captured` answer from the capture call as success and continue to the insert. Catastrophic tier.
- **Identified**: 2026-10-17 · filed via mint_oi.sh from branch `oi341-purchase-in-trial`
- **Update 2026-10-24 (payment-hardening U2, diagnose a9e2f7)**: correction: this runs on the NORMAL flow, not only after a failed insert: `create-razorpay-order` sets `payment_capture: 1`, so Razorpay auto-captures and a later `payment.authorized` delivery has its manual capture refused (502 today) while `payment.captured` records the row. How often is not evidenced (no real payment since the live keys). The 24 h claim holds only if Razorpay re-stamps `created_at` on retries; otherwise retries past 300 s already get 400. Fixed in code: a refused capture re-reads the payment once (1.5 s) and records the row when it is captured for the same id and amount; kill switch `DISABLE_WEBHOOK_CAPTURE_RECOVERY` (removal OI-407). Stays OPEN until the webhook deploy and the first real payment's logs.
- **Update 2026-10-20 (OI-341 Piece B1)**: once `ENABLE_SUBSCRIPTION_STACKING` is set, a failed `record_paid_subscription` call (for example a 5 s lock timeout, 55P03) after an auto-capture enters the same 502 loop as a failed insert does today. It now also writes a `payment_record_failed` alert (critical on the first failure of that payment), so the loop is visible; the fix above is unchanged.

## OI-352 — Active Workout meta line prints hard-coded '0kg' for every scheduled lift

- **Status**: OPEN
- **Blocked on**: none (pick up after the `active-workout-log-exercise` batch, founder 2026-10-18)
- **Verified**: 2026-10-18 - by code read only, NOT on device: `lib/features/train/providers/train_provider.dart` `_parseExerciseMaps` (~:421-435) sets `weight: '0kg'` on every scheduled `ExerciseData`; `lib/features/train/screens/active_workout/exercise_card.dart` `_metaText()` (~:323-338) prints `${widget.exercise.weight}` for weight_reps and weighted_bodyweight. The prefill at `exercise_card.dart:99-109` already treats "0" as "no weight", so only the header label is suspect.
- **Identified**: 2026-10-18 · filed via mint_oi.sh from branch `active-workout-log-exercise`

Source: found while planning the one-LOG-per-exercise Active Workout redesign (`docs/plans/active-workout-log-exercise.md`). That redesign drops the weight from the meta line, which hides but does not fix the hard-coded value; swap flows (`swap_sheets.dart:64,179`) also copy `weight` through.

Impact: the header likely reads "... 0kg ..." for every scheduled weight lift, a meaningless number on the screen used mid-set.

Fix options (to be planned): show the real prescribed or last weight, or drop the weight segment from `_metaText()` for weight lifts. Confirm on device first. Needs a regression test per §4.4 rule 21.

## OI-355 — Active Workout _persistActiveState reads the build-time widget.data, so the coach snapshot completed-set count lags one toggle

- **Status**: OPEN
- **Blocked on**: none (pick up after the `active-workout-log-exercise` batch, founder 2026-10-18)
- **Verified**: 2026-10-18 - by code read (plan review round 2): `lib/features/train/screens/active_workout/exercise_card.dart` `_persistActiveState` (~:234-268) counts completed sets with `widget.data.isSetChecked(...)` (~:239-240), the build-time snapshot, and is called right after `widget.onToggleSet(setIdx)` (~:646-690), so the coach snapshot's `current_set` lags one toggle behind the provider state.
- **Identified**: 2026-10-18 · filed via mint_oi.sh from branch `active-workout-log-exercise`

Source: found by an independent plan reviewer of the one-LOG-per-exercise redesign. Existing behaviour on the per-set path, unrelated to the redesign (the redesign computes its own count from `ref.read`).

Impact: the AI coach's mid-workout snapshot (`ActiveWorkoutPersistence.writeState`, read by `ai_snapshot_builder.dart`) can report one fewer completed set than the user has logged.

Fix options (to be planned): compute the count from `ref.read(activeWorkoutProvider)` inside `_persistActiveState`. Needs a regression test per rule 21 (and check `test/` for source-greps of that function before touching it).

## OI-357 — Active Workout U2: per-set last values, new-user weight mirror, faded prefill and once-only hints

- **Status**: OPEN
- **Blocked on**: the flip batch landing (branch `log-exercise-flip`; OI-356 has landed); founder sequenced this as batch 3 (2026-10-19)
- **Verified**: never
- **Identified**: 2026-10-18 · filed via mint_oi.sh from branch `active-workout-log-exercise`

Source: batch 3 of `docs/plans/active-workout-log-exercise.md` (founder 2-+-1 split, 2026-10-19), pre-decisions in its section 9.

Scope (post-flip polish): each set's own last values for returning users, once-only hints via `MigratedKey` in `UserConfigMigrator.userScopedKeys`, non-superset auto-scroll. The new-user mirror MECHANISM moved to OI-356. The faded prefill moved to the flip batch (`docs/plans/log-exercise-flip.md` §2, 2026-10-20: faded vs normal only, no gold for typed values, founder decision) and shipped there.

Impact: NOT a flip precondition (founder 2026-10-19); polish after the flag is on.

## OI-359 — verify-payment calls Razorpay capture before the payment-owner check (another user's authorized payment id gets captured early)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-10-20 - by code read (hermes pass seat L23 on OI-341 Piece B1, not introduced by it): `supabase/functions/verify-payment/index.ts` runs the `authorized && !captured` capture block (~:404-436) BEFORE the `notes.user_id !== userId` 403 (~:458-482). A signed-in user X who passes user Y's authorized-but-uncaptured payment id makes the service capture Y's payment early; no row is written for X, and the capture amount comes from Razorpay, not the caller. Bounded by the 20-per-10-minute `consume_quota` limit and the strict `pay_` id shape. Impact: only the timing of Y's capture changes.
- **Identified**: 2026-10-20 · filed via mint_oi.sh from branch `oi341-piece-b-door`
- **Update 2026-10-24 (payment-hardening U1, diagnose b5e8d2)**: a duplicate of OI-350 (same defect, found again by a later hermes pass); fixed by the same change. Stays OPEN until the verify-payment deploy.

Fix: move the ownership check above the capture call. Not done in Piece B1 because B1 keeps the OFF path byte-identical to `origin/main` (the golden recordings) as its ship-dark proof; the move changes that path, so it needs its own regression test and golden refresh. Catastrophic tier.

## OI-360 — verify-payment and razorpay-webhook log whole PostgREST error objects and Razorpay notes (row data such as the signature can reach function logs)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-10-20 - by code read (hermes pass seat L40 on OI-341 Piece B1, not introduced by it): `verify-payment/index.ts` (~:663-666) and `razorpay-webhook/index.ts` (~:663) `console.error` the whole PostgREST `insertError`; for a 23502/23503 violation Postgres puts "Failing row contains (...)" in `details`, which carries the user id, order id and `razorpay_signature` (in the webhook, the real HMAC header). `razorpay-webhook` also logs the whole `notes` object when `user_id` is missing (~:484) and the Razorpay capture error body / thrown error (~:442, ~:463); `notes` is free-form. The Piece B1 ON path is clean (it logs only a SQLSTATE or a fixed code).
- **Identified**: 2026-10-20 · filed via mint_oi.sh from branch `oi341-piece-b-door`
- **Update 2026-10-24 (payment-hardening U0, diagnose d1a4f6)**: wording correction: in `verify-payment` the stored signature is a sentinel (`verified_via_api:<12 chars>`); what leaked there is the user, order and payment ids in `details`. The webhook's insert failure carried the REAL HMAC header. Fixed in code for every payment-path log site (`_shared/payment_log_safe.ts`, one built string per console call, pinned by `payment_log_safety_writer_to_reader_test.dart`), plus R-6 (redeemPromo now checks the returned errors). Stays OPEN until the three deploys.

Fix: log `code` / `name` and ids only (same rule as the CLAUDE.md pitfall on Telegram errors carrying the bot token). Not done in Piece B1 because it changes the OFF path that B1 keeps byte-identical to `origin/main`. Catastrophic tier.

## OI-362 — Active Workout: remove the per-set (OFF) path and the enable_log_exercise_button kill switch once A12 passes

- **Status**: OPEN
- **Blocked on**: OI-348 row A12 (the release-build device walk of the flip); founder decision 2026-10-20: keep the OFF path as the kill switch until then
- **Verified**: never
- **Identified**: 2026-10-20 · filed via mint_oi.sh from branch `log-exercise-flip`

The flip batch (`docs/plans/log-exercise-flip.md`, branch `log-exercise-flip`) made one LOG per exercise the default: `LogExerciseFlags.logExerciseButtonEnabled` reads ON unless a stored `false` (written only by the debug dev panel) kills it. The old per-set path stays reachable behind that `false`, so a release build has no switch and a rollback is a revert plus a new build (web: Vercel "promote previous deployment"). `docs/ship_dark_pending_review.yaml` keeps the flag's entry until this closes (§4.6 step 4).

To do once A12 passes: delete the per-set branches in `exercise_card.dart` (`interactiveCheck`, the check-tile `onCheck`, `_captureSetValues` on toggle, the `Tap to edit values` hint), `toggleSet` if no other caller remains, the `logMode` branches in `screen.dart`, `header.dart` and `finish_dialog.dart` (keep the OI-361 block), the flag file and its dev-panel row; repoint the OFF-path tests (`log_exercise_card_test.dart` "flag OFF" group, P6, U-D5, U-E2, the flags test); move the ship-dark entry to `resolved:`.

## OI-363 — Active Workout: the FINISH/CANCEL button row overflows sideways at 320 dp with 2x system text

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `log-exercise-flip`

Found by the flip batch's dialog layout tests (`test/features/train/log_exercise/log_exercise_finish_dialog_test.dart` U-D3 and the blocked-at-320 dp U-E2 case), which lay out the end of the Active Workout list first and take this report so they check only the dialog. Founder confirmed it on screen 2026-10-21 ("the workout finish cancel button overloads sideways"). Pre-existing: not caused by the flip batch.

Mechanism: `WardButton` (`lib/shared/widgets/wardroom/ward_button.dart:96`) lays its label out in a `Row` whose `Text` is neither `Flexible` nor allowed to wrap. At 320 dp with 2.0 system text, the uppercase label with +2.5 letter-spacing is wider than the button. The test reports two overflows (85 px and 174 px) at the Active Workout list end (`lib/features/train/screens/active_workout/screen.dart`: the `+ ADD EXERCISE`, `✓ FINISH WORKOUT` and `✕ CANCEL` `WardButton`s). Which label owns which overflow is not yet pinned. Release builds clip the label silently, and the debug build paints the overflow stripe.

To do:
- Make the label fit inside `WardButton`: `Flexible` + `softWrap`/`textAlign: center` (wrap to two lines), or `FittedBox(fit: BoxFit.scaleDown)`. Pick one with the Wardroom soul (`lib/shared/widgets/wardroom/CLAUDE.md`). It is a shared primitive with about 60 call sites under `lib/`, so check the goldens (`test/widgets/wardroom/`) and the `fullWidth: false` (`MainAxisSize.min`) callers, where `Flexible` needs a bounded parent.
- Regression test: `pumpScreen` + `scrollToFinish` from `test/features/train/log_exercise/card_harness.dart` at 320 dp × 2.0, asserting `tester.takeException()` is null. Then drop the `takeException()` workaround in the two dialog tests above.

## OI-364 — Remove the disable_lapse_gap_policy kill switch (client Hive key + server DISABLE_LAPSE_GAP_POLICY env) and its old code paths after the PRO gap policy passes the device check

- **Status**: OPEN
- **Blocked on**: founder device check of the PRO gap policy (Piece B, PR #126, merge 3c87b362) in a `/build-apk` build; removal also needs the founder's go to redeploy `evaluate-rank-promotions`
- **Verified**: 2026-10-21 - by code read: only READERS of the key exist (`lib/core/utils/gap_policy.dart` `lapseGapPolicyEnabled`; `workout_repository.dart` streak walk ~:407 and completion rate ~:527; `ai_snapshot_builder.dart` ~:1354; `workout_schedule_read_service.dart` ~:2066; `streak_progress_service.dart` ~:324; server `_shared/rank_engine.ts` ~:182 env `DISABLE_LAPSE_GAP_POLICY`). No production writer sets the client key.
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `kill-switch-removal-oi`

Source: CLAUDE.md section 4.6 step 4 - an old code path kept for later removal is tracked on the board, not as an intention. Plan: `docs/plans/2026-10-18-pro-gap-policy-and-streak.md` (Kill switch section).

Fix: once the device check passes, delete the key, the getter, every `policyEnabled` / `lapseGapPolicyEnabled` branch (old paths: start date `max(today, plan_end + 1)`, streak skip-at-zero, completion rate ignoring blank days, no freeze zero, no `plan_status`), the `countBlankDays` opt-in and env check in `rank_engine.ts` / `evaluate-rank-promotions`, and the kill-switch tests (`lapse_gap_policy_behavioral_test.dart`, `lapse_gap_freeze_reset_advance_test.dart`, `gap_policy_test.dart`, `rank_engine_blank_days_test.ts`). Default-live policy, so the full x2 plan review plus B-pass applies to the removal. Redeploy `evaluate-rank-promotions` (founder go); `ai-proxy` does not read the switch.

## OI-365 — Coach tools and app features do the same jobs through separate code (first proven case: exercise swap): map every coach tool to its app twin and consolidate to one implementation per job

- **Status**: OPEN
- **Blocked on**: none (founder 2026-10-21: this audit is NOT part of the active-workout swap/move batch)
- **Verified**: 2026-10-21 - by code read at `origin/main` a909cdb3 (swap-move-design brainstorm and its builder check); not reproduced on device. Facts below are cited file:line; items marked "not traced" are leads, not findings.
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `oi-swap-impl-audit`

Source: found while designing the in-workout `⇄` swap + `⇅` move (spec `docs/superpowers/specs/2026-10-21-active-workout-swap-move-design.md`, on branch `swap-move-design`, not yet on main). The founder's reading: the coach uses another implementation for the same job, so audit it.

**Scope (founder 2026-10-21: "we should not be having multiple tools or functions for the same work"):** every AI coach tool, not only swap. The coach's tools are the 21 files under `supabase/functions/_shared/tools/{exercise,nutrition,plan,progress,workout}/` (excluding `index.ts`, `registry.ts`, `types.ts`, `zodToGemini.ts`, `__tests__/`): `getFormCues`; `getNutritionHistory`, `logMealByText`, `suggestMeal`; `createCustomTemplate`, `pausePlan`, `regeneratePlanBlock`, `scheduleTemplate`, `switchGoal`; `getExerciseHistory`, `getPRTimeline`, `getProgressSummary`, `getPromotionStatus`; `createCustomExercise`, `generateHotelWorkout`, `logSet`, `modifyWorkoutForInjury`, `rescheduleWeek`, `shortenWorkout`, `swapExercise`, `swapWorkoutDays`. For each tool the audit records:
1. its client-side executor, if any (e.g. `SwapService.swapExerciseInDay` for swap) — not yet traced for the other 20;
2. every app feature that does the same job (screen, service, provider), by file:line;
3. whether they share one writer/rules source or are separate code, and every field or rule where they disagree (what is written, which Hive key / cloud row, which telemetry, which plan-learning stamps).
Outcome per job: one implementation that both the coach and the app call (where TS server code and Dart client code must both exist, one of them is the single rules source and the other only delegates or reads its output), plus a test that fails if a second path reappears. Out of scope: read-only display widgets that only render the same data.

**First proven case: exercise swap. The paths (all read):**
- **Coach / plan path:** `SwapService.swapExerciseInDay` (`lib/core/services/swap_service.dart:411`), reached from `tool_dispatcher.dart:324` and `:653` through `WorkoutScheduleService`. Writes the saved schedule row (`upsertScheduled`, source `schedSwap`); equipment gate `canOfferInPicker`; carries `superset_group` from the outgoing row (`:530-531`) and `category` / `exercise_type` / `equipment_needed` / `target_focus` / `priority_tier` / `coaching_cues` from the NEW library row; stamps `swapped_from` and a hard-coded `swapped_via: 'ai_coach'` (read nowhere).
- **In-workout path:** `_showSwapSheet` (`lib/features/train/screens/active_workout/swap_sheets.dart:41`) → `ActiveWorkoutNotifier.swapExercise` (`train_provider.dart:1589`). Session-only. The replacement `ExerciseData` (`swap_sheets.dart:60-83`) takes `category: currentExercise.category` (`:80`) and `equipmentNeeded: currentExercise.equipmentNeeded` (`:81`), i.e. the OUTGOING exercise's; it sets no `exerciseType`, no `supersetGroup`, and writes no `swapped_from`.
- **Custom-exercise auto-swap:** `_openCreateAndAutoSwap` (`swap_sheets.dart:175-183`), a third construction site (category and equipment from the new exercise when present, else the original; no `supersetGroup`).

**Where they disagree:**
1. **Superset:** the coach path keeps the slot's group; the in-workout swap drops it, so the partner keeps its coloured bar with no partner (`exercise_card.dart` draws the bar whenever the group is non-null).
2. **Plan learning:** `TrainingHistoryAnalyzer.demotedExercises` (`training_history_analyzer.dart` ~:330-350) reads only `swapped_from`, which only the coach path writes, so exercises a user swaps away inside a workout never influence plan generation.
3. **Metadata (not traced):** the swapped-in exercise in a workout carries the outgoing exercise's category and equipment and no `exerciseType`; `ActiveWorkoutData` reads `exerciseType == 'compound'` (`train_provider.dart` ~:108). What each missing or wrong field changes downstream is not traced.
4. **Equipment predicate (not traced):** the swap sheet filters library rows with `canPerform` and customs with `canOfferInPicker(isCustom: true)`; the service uses `canOfferInPicker` for both. Equivalence not checked.

**Not read, may be further paths:** `injury_swap_planner.dart`, `hotel_workout_planner.dart`, `regenerate_plan_planner.dart`, `swap_exercise_coach_sheet.dart` (all matched a "swap" grep).

**Audit scope:** (1) enumerate every code path that replaces one exercise with another, including template apply; (2) a writer/reader table per attribute (§4.1, `docs/sot_registry.yaml`); (3) decide whether the in-workout and coach swaps should share one function, and which attributes follow the SLOT (sets, reps, rest, superset group) versus the NEW exercise (category, type, equipment, cues); (4) founder call: should a swap made inside a workout feed plan learning (finding 2)? Output per §4.10: `docs/audit/<date>_audit_closures.yaml`, every finding with a terminal state.

**Relationship:** the swap-move-design Unit 1 carries `supersetGroup` through the in-workout swap (finding 1 only, a minimal fix on a founder-approved direction); findings 2-4 are not fixed there. Related: OI-358 (duplicate exercise names share one GlobalKey), OI-357 (once-only hints in the active workout).

Impact: finding 1 is a visible glitch; finding 2 is a silent product gap (plan learning blind to in-workout swaps); 3-4 unknown until traced.

## OI-366 — create-razorpay-order has no rate limit and honours expired or exhausted promo codes: unlimited live Razorpay orders per account, an unthrottled promo-code oracle, and max_uses / valid_until enforced nowhere (validate-promo checks is_active only)

- **Status**: OPEN
- **Blocked on**: none for the code; the founder's call on the rate (proposed: 30 orders per hour per user, fail closed with 429, plus a tighter counter on unmatched promo codes) and on the promo rule (proposed: an order honours a code only while it is active, unexpired and not exhausted; the two writers keep their tolerant read so a paid amount is never stranded). A new quota key must also be added to `_shared/founder_digest_content.ts` `DIGEST_KEYS`, which `test/contracts/founder_digest_caps_mirror_test.dart` pins both ways, so the fix touches the founder digest and redeploys it too. Must land before store launch.
- **Verified**: 2026-10-21 - by reading (hermes pass seat 4 on branch `oi341-piece-b2-door`, re-read by the coordinator): `create-razorpay-order/index.ts` calls no `consume_quota` after `auth.getUser` and returns `promo_applied` / `discount_pct` for any guessed code; its promo block only LOGS `isExpired || isExhausted` (the order gets the discount); `validate-promo/index.ts` rejects only `!is_active`; `increment_promo_used_count` (migration 012) has no ceiling. So `max_uses` and `valid_until` limit nothing anywhere. Pre-existing; OI-341 Piece B2a did not change it, but its door lets referral-trial users reach the same endpoint.
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `oi341-piece-b2-door`
- **Update 2026-10-24 (payment-hardening U3, diagnose f2c9a8)**: correction: `validate-promo` DID reject inactive, expired and exhausted codes; the gap was `create-razorpay-order`, which honoured expired/exhausted codes and gave a silent full-price order for an unknown or inactive one, and the missing limits. Its 'unthrottled oracle' was real but moot while `promo_codes` was anon-readable (OI-406). Fixed in code: 30 order attempts and 20 promo checks per user per hour, one strict rule (`_shared/promo_rules.ts`, IST day) at both doors; kill switch `DISABLE_ORDER_ABUSE_GUARDS` (removal OI-407). Stays OPEN until the two deploys.
- **Update 2026-10-25 (promo-limit-7, plan `docs/plans/2026-10-25-promo-check-limit-7.md`)**: the six payment-hardening functions were deployed on 2026-10-25 (the founder's go; boot-verified only) and the signed-in B6 walk passed at the old limit (OI-348 B6 result). By founder decision the promo-check limit is lowered from 20 to 7 per UTC-hour bucket (the bucket ends at :30 IST; the order limit stays 30): the code and docs are in branch `promo-limit-7`; `validate-promo` v23 was deployed on 2026-10-25 on the founder's go (the live v22 had been byte-equal to 25fb8a7f in all six files, compared by sha256; v23's `index.ts` equals the merged blob; the anon-key probe answered the module's own 401), and the B6 (3) re-run at 7 PASSED (OI-348 B6 result). Known side effect at 7: a gateway retry spends one unit per attempt, filed as OI-414. Stays OPEN until OI-348 C9 (a real payment) is recorded.

Impact: one signed-in account can create unlimited orders on the shared LIVE Razorpay account (risking Razorpay API throttling that 502s real buyers) and can guess promo codes without limit; an expired or used-up marketing code keeps working until someone flips `is_active`. Testing phase: testers only. Fix shape: see Blocked on. B2a's live steps work around it (one random 90% code, deactivated right after step 4; plan `docs/plans/oi341-piece-b2-door.md` step 0 (c)).

## OI-367 — Referral reward can be farmed once the purchase door is open: no minimum paid amount (a 90%-promo payment earns 7 or 30 days) and no clawback after a refund or chargeback that leaves the row active

- **Status**: OPEN
- **Blocked on**: the founder's product call before store launch (reopen_when: store launch): a minimum net paid amount for a qualifying payment (or non-promo payments only), and/or holding the referrer's credit past the refund and chargeback window, or a clawback on Razorpay refund and dispute events. OI-340's dispute-event handling is the same mechanism.
- **Verified**: 2026-10-21 - by reading (hermes pass seat 4 on branch `oi341-piece-b2-door`): migration 159's reconcile qualifies ANY active `monthly`/`yearly` row with a payment id, with no amount floor, and neither payment writer handles refund events (`razorpay-webhook` answers 200 "ignored" to every non-payment event). Once B2a's door is OPEN a referee can pay on day 1 of the trial, so the referrer is credited at payment + 7 days.
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `oi341-piece-b2-door`

Impact: a ring of throwaway referee accounts, each paying a heavily discounted price (or paying full price and charging back after the vest), earns the referrer 7 days per monthly payment and 30 per yearly one. Testing phase: testers only, so no cost. At launch the cost per farmed day is the promo price, recoverable by chargeback.

## OI-368 — Coach chat: the coach replies 'Roger. Logged.' when nothing was logged (no tool call; it then asks for the sets)

- **Status**: OPEN
- **Blocked on**: the `ai-proxy` + `ai-media-proxy` deploy of `coach-log-truth` (merged via PR #145; the deploy needs the founder's explicit go), then its post-deploy measurement (founder live check + next-day read of `ai_coach_interactions`, plan §5.7)
- **Verified**: never
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `observations-a12-web`

Found in the founder's A12 web walk 2026-10-21 (app.icanbefitter.com, 13:19 IST). The user typed "log bench press"; the coach replied "Roger. Logged." and then asked for the sets. No tool call ran and no card appeared, so nothing was written (confirmed in the chat and workout rows for that minute). The coach claims a write that never happened.

Mechanism: nothing in `ai-proxy` checks the reply against what was actually queued. The prompt's legacy logging block is headed `FITNESS DATA LOGGING — INSTANT:` (`supabase/functions/ai-proxy/index.ts` prompt assembly), which teaches the model that a log is instant, and the reply text is passed through untouched (`cleanReply`).

Fix: plan `docs/plans/coach-log-truth.md` (branch `coach-log-truth`, blast radius platform, tier L). Founder scope decision 2026-10-21, after two review rounds broke a server-side rewrite of the reply (the server cannot see which cards are on the user's screen): (1) the queued tool response tells the model the write is not saved yet; (2) the prompt header says QUEUED instead of INSTANT and a write-claim rule gives the coach the founder-approved lines (`Nothing logged yet. Send the sets and I'll queue it.` when nothing was proposed); (3) a log-only detector records every reply that still claims a save. Behind the `DISABLE_WRITE_CLAIM_RULE` secret.

Stays OPEN after that batch ships: close only when the founder's live check and the next-day read of `ai_coach_interactions` (plan section 5) find no false claim. If one remains, the next step is a client-side guard: the app, which knows the cards on screen, shows "Not saved yet. Tap APPLY below." under the bubble without rewriting the coach's words.

## OI-369 — Coach chat: the coach says 'Logged' while the LOG SET card still waits for APPLY (false if the user taps DISMISS)

- **Status**: OPEN
- **Blocked on**: the `ai-proxy` + `ai-media-proxy` deploy of `coach-log-truth` (merged via PR #145; the deploy needs the founder's explicit go), then its post-deploy measurement (founder live check + next-day read of `ai_coach_interactions`, plan §5.7)
- **Verified**: never
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `observations-a12-web`

Found in the founder's A12 web walk 2026-10-21 (13:21 IST). The coach queued a typed `logSet` intent (the LOG SET card with APPLY/DISMISS) and in the same reply said "Logged." The founder tapped DISMISS, so nothing was written, but the coach had already said it was. Same false claim for the legacy cards: `confirm_workout_log` waits for CONFIRM, and water/weight/food/sleep/measurement cards auto-confirm only after 5 s unless the user taps SKIP (`lib/features/ai_coach/widgets/log_confirm_card.dart:34-37`).

Mechanism: the typed intent's tool response is `status: "queued_for_user_confirmation"` (`supabase/functions/_shared/tool-loop.ts:558-601`) with no instruction about wording, and the reply is not checked.

Fix: same plan and same closing rule as OI-368 (`docs/plans/coach-log-truth.md`). Founder-approved lines the prompt rule gives the coach: `Queued. Tap APPLY to log it.` (typed log), `Queued. Tap CONFIRM to log it.` (legacy workout card), `Queued. Tap APPLY to confirm.` (other typed intents), `Queued. It logs in 5 seconds unless you tap SKIP.` (auto-confirm cards).

## OI-372 — Weekday exercise swap has no UI: the engine takes any date, but only the AI coach reaches it (Unit 2 of the swap/move spec)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-10-21 (code read on `swap-move-design`, merged with origin/main `d483a800`)
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `swap-move-design`
- **Spec**: `docs/superpowers/specs/2026-10-21-active-workout-swap-move-design.md` (Unit 2; Unit 1, the in-workout ⇄/⇅ move, was built on the same branch).

**Problem.** A user cannot replace one exercise on a future planned day (for example, "Thursday's triceps
pushdown → dips, this date only"). The Train tab's week rows and the preview sheet are read-only.

**Facts (file:line on the branch above).**
- Engine: `SwapService.swapExerciseInDay({date, fromExerciseId, toExerciseId})`
  (`lib/core/services/swap_service.dart:411`) takes any date and writes through `upsertScheduled`
  (per-date lock, Hive-first, `updated_at_ms`, background sync).
- Its only callers are coach tools, via `WorkoutScheduleService.swapExerciseInDay`
  (`workout_schedule_service.dart:258`): the exercise-swap tool with `date: today`
  (`tool_dispatcher.dart:324`) and `modify_workout_for_injury` with each planned swap's date
  (`tool_dispatcher.dart:653`).
- It stamps `'swapped_via': 'ai_coach'` unconditionally (`swap_service.dart:543`); a UI caller must
  pass its own source. `swapped_via` has no reader today (`swapped_from` does).
- `ExerciseSwapSheet` hides ADD/REMOVE when `onAdd`/`onDelete` are null, so it can be reused as is.

**Decided with the founder (2026-10-21).** Same glyphs as Unit 1 (⇄ swap); this date only; a separate
build from Unit 1. Relates to OI-365 (one implementation per job): the UI must call the same engine
the coach calls, not a second swap path.

**Done when.** A ⇄ on each planned-day exercise row (Train preview) swaps that exercise for that date
only through `swapExerciseInDay`, with the source stamped correctly, plus a behavioural test that
the stored `schedule_<date>` row changes and other dates do not.

## OI-373 — Coach: one workout request can produce either a typed logSet card (APPLY) or a legacy confirm_workout_log card (CONFIRM), two write paths for the same thing

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `observations-a12-web`

Found in the founder's A12 web walk 2026-10-21: the same text ("Log this workout for today: bench press 3 sets of 8 at 60 kg") produced a typed `logSet` intent at 13:21 (`ToolConfirmCard`, APPLY/DISMISS) and a legacy `<ICBF_LOG>` `confirm_workout_log` tag at 13:29 (`WorkoutLogConfirmCard`, CONFIRM/DISCARD). Two cards, two write paths (`ToolDispatcher._executeLogSet`, `lib/features/ai_coach/services/tool_dispatcher.dart:356`, vs `submitWorkoutDraft`, `lib/features/ai_coach/services/conversational_log_handler.dart:282`), two looks, two refresh behaviours (OI-370) for one user intent. The client already suppresses a legacy draft whose exercises are all covered by `log_set` intents (`TypedLogCoverage`, `lib/features/ai_coach/providers/ai_coach_provider.dart:1530-1545`), but the model picks either path freely because both are taught (the ICBF block in `supabase/functions/ai-proxy/index.ts:975-995` and the `logSet` tool).

To do: decide which path the coach uses for workouts (founder product call), then stop teaching the other (prompt + tool offer), keeping the client renderer for history. Found by `docs/plans/coach-log-truth.md` (out of scope there).

## OI-374 — Coach: remove the DISABLE_WRITE_CLAIM_RULE kill switch once the write-claim rule passes its live check

- **Status**: OPEN
- **Blocked on**: the `coach-log-truth` batch shipping and its live check passing (plan section 5); founder decision on the removal
- **Verified**: never
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `observations-a12-web`

CLAUDE.md section 4.6 step 4: the old path kept behind a kill switch is tracked here, not as an intention. `DISABLE_WRITE_CLAIM_RULE` (server secret, exactly `"true"` disables; default ON) keeps the pre-batch bytes of the ICBF prompt blocks, the queued tool response without its `note`, no write-claim rule and the original `logMealByText` description. Plan: `docs/plans/coach-log-truth.md` section 2.5.

To do once the live check passes: delete `isWriteClaimRuleDisabled`, the `enabled=false` branches of `icbfLogInstructions` / `mediaIcbfLogInstructions` / `writeClaimSuffix` / `applyWriteClaimDescriptions`, the `writeClaimRule` loop option's off branch, the golden fixture `_shared/testdata/icbf_blocks_pre_write_claim.json` and its OFF assertions; remove the secret from `docs/operations/SECRET_INVENTORY.md`; redeploy `ai-proxy` and `ai-media-proxy` (founder go).

## OI-375 — Coach: the FC2 queued acknowledgement hard-codes 'Recruit' instead of the user's rank address

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `observations-a12-web`

`supabase/functions/_shared/tool-loop.ts:645` (FC2, diagnose 7fbe21): when write intents were queued but no terminal text came back, the loop answers "Copy that, Recruit — I've queued that below. Review the details and tap APPLY to confirm." The address is hard-coded: a Lieutenant or Captain is called "Recruit". The coach's normal replies use the user's rank from the snapshot (`current_rank`). Found by the round-1 exposure review of `docs/plans/coach-log-truth.md` (R1B-F9). The same hard-coding sits in `supabase/functions/_shared/day_swap_routing.ts`: the free-user block's canned refusal (`:34`, "…a PRO order, Recruit.") and `PRO_CAPABLE_BLOCK`'s example narration (`:49`, "Aye, Recruit. …"), which the model copies (round-7 exposure review, R7B-P3).

To do: build the FC2 line from the rank in scope (or drop the address), make the two day-swap texts rank-neutral or rank-filled, keep the "queued … tap APPLY" substance, and keep the client's hard-failure apology matcher untouched (this line is not an apology).

## OI-376 — Workout invalidation: WorkoutWriteService.onInvalidate is a dead hook and hand-written copies of the workout invalidation batch remain (edit sheet, completeWorkout, day swap, day rollover, template delete, coach prompt handler)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `observations-a12-web`

`WorkoutWriteService.onInvalidate` (`lib/core/services/workout_write_service.dart:86`) is declared, never assigned anywhere, and checked at 9 sites (`:269, 606, 687, 831, 1116, 1225, 1344, 1414, 1499`); comments in callers claimed it "handles the full batch", which is how OI-370 hid. The coach paths get one helper `invalidateWorkoutSurfaces` in batch `train-coach-log-refresh`; these hand-written copies remain: `edit_workout_log_sheet.dart:293-298`, `train_provider.dart` `completeWorkout` (`:2320-2326`, also invalidates `aiInsightProvider` but never `lastPerformanceProvider`), `day_swap_provider.dart:75-82`, `lib/core/services/day_rollover_service.dart` (~`:274-279`), `TemplatesNotifier` delete (`train_provider.dart:2515-2519`), and the coach completion-prompt handler, which skips every invalidation when unmounted (`lib/features/ai_coach/screens/ai_coach/screen.dart:370`). Also: `exerciseHistoryProvider` (weight sparkline) is refreshed by no coach path; the canonical set differs between `scripts/check_mutation_invalidation_set.dart` (7, with `aiInsightProvider`) and `docs/architecture/sync.md` (6); after the coach path invalidates `lastPerformanceProvider`, an open Active Workout's "LAST" hint re-baselines on today's sets because `logsForExercise` does not exclude today. None of the copies misses `currentPlanProvider`, so no user-visible defect today. Related, same family: the coach chat path (`submitWorkoutDraft`) decides whether to mark the day through `getScheduleForDate`, which hides moved/dropped schedule rows, so a coach log on such a day stamps it completed (class e8f4a3); `_maybeCompleteScheduledDay` (`tool_dispatcher.dart:439-452`) reads the raw row and skips terminal and rest rows. Today's behaviour, unchanged by `train-coach-log-refresh`.

To do: delete the dead hook (platform-tier file), route the copies through the helper (decide `aiInsightProvider` once), and decide what "LAST" means mid-session.

## OI-377 — Train: WorkoutRepository.getExerciseLogsForDate duplicates the canonical exlog reader WorkoutReadService.exerciseLogsForIstDate

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `observations-a12-web`

`WorkoutRepository.getExerciseLogsForDate` (`lib/features/train/repositories/workout_repository.dart:730`, index-first via `formatDateKey == istDateStr`) is a second implementation of the canonical exlog reader `WorkoutReadService.exerciseLogsForIstDate`. It feeds the Train expanded day row (`lib/features/train/screens/train/expanded_exercises.dart:7`). `lib/features/train/CLAUDE.md:55` and `lib/core/services/CLAUDE.md:43` claimed every exlog reader delegates; batch `train-coach-log-refresh` corrects those lines and points here. Same writer/reader-drift class as the SoT concept `exercise_logs_read_path`.

To do: make it delegate (or delete it and call the read service), with a writer-to-reader test.

## OI-378 — Riverpod 3.2.1: debug assertion actualPausedCount == expectedPausedCount when a watched provider is invalidated while its listeners are paused (Train offstage)

- **Status**: OPEN
- **Blocked on**: upstream: riverpod above 3.2.1 (flutter_riverpod 3.3.1 / riverpod 3.2.1 today); reopen_when: a riverpod release fixes it
- **Verified**: never
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `observations-a12-web`

Debug-only Riverpod assertion `actualPausedCount == expectedPausedCount`, raised when a provider watched by an offstage subtree (paused listeners, e.g. the Train tab under `Offstage` + `TickerMode(false)`) is invalidated and the subtree resumes. Reproduced in pure Riverpod with no app code (about 25 lines, round-1 ground-truth review of `docs/plans/train-coach-log-refresh.md`), so it is upstream. Riverpod reports it through `Zone.current.handleUncaughtError` captured when the container is built (`provider_container.dart:679-688,753`). Release builds are unaffected (asserts are stripped). The coach tool path raises it today; the coach chat path will too once it invalidates `currentPlanProvider` (OI-370 fix).

The `train-coach-log-refresh` behavioural test collects exactly this error in a zone and asserts it fires on the offstage tool path: a tripwire that turns red when a Riverpod upgrade fixes it, which is when this OI closes (delete the collector then).

## OI-381 — Set counts read '1 sets' in the remaining renderers (prescriptions, workout receipt, preview screen, tool confirm card)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `observations-a12-web`

Batch `train-coach-log-refresh` adds `setCountLabel` / `repCountLabel` (`1 set` / `N sets`, `1 rep` / `N reps`) and uses them in the Train expanded day row and the exercise preview sheet's logged history. These renderers still print `1 sets` for a single set: `lib/features/train/screens/active_workout/exercise_card.dart:753-772`, `lib/features/train/widgets/workout_receipt_card.dart:813-828`, `lib/features/train/screens/preview_workout_screen.dart:400`, `lib/features/train/widgets/exercise_card.dart:59`, `lib/features/train/screens/train/exercise_preview_sheet.dart:336`, `lib/features/ai_coach/widgets/tool_confirm_card.dart:285`, `lib/features/ai_coach/widgets/diff_preview/custom_template_diff.dart:198`.

To do: route each through the helper; one widget test per renderer family for `1 set`.

## OI-383 — Razorpay Android SDK is pinned (checkout 1.6.41, standard-core 1.7.19) and nothing tells us when Razorpay ships a new or security release: review and bump deliberately with a device payment test

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-10-21 (Maven Central: checkout latest 1.6.41; standard-core latest 1.7.20, published 2026-10-14)
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `build-pin-and-test-closeout`
- **Diagnose**: `docs/diagnoses/2026-10-21-razorpay-sdk-floating-versions-a6c3e9.md`

**Problem.** `android/build.gradle.kts` now pins `com.razorpay:checkout` 1.6.41 and
`com.razorpay:standard-core` 1.7.19. Before the pin, the plugin's `1.6.+` and the POM's `LATEST`
floated, so new SDK releases arrived silently. Now none arrive, and nothing reports when one is
published, security fixes included. Dependabot has no `gradle` ecosystem configured, and
`test/contracts/android_dynamic_dependency_pin_test.dart` only fires when `razorpay_flutter` itself
changes.

**Already pending.** standard-core 1.7.20 (with core 1.0.20) was published 2026-10-14 and has
never been in a built AAB.

**Done when.** Either a check reports a newer `checkout` or `standard-core` on Maven Central (for
example a dated audit row, or Dependabot's gradle ecosystem limited to these coordinates), or the
founder decides the review cadence. Each bump: change the pin map and `_expectedPins`, run a test
payment on a device, and record the new version.

## OI-389 — Cardio logs lose their minutes and distance: logExercise zeroes durationSec for every non-timed type and never writes distance_km

- **Status**: OPEN
- **Blocked on**: Batch 1b (coach paths; plan to be written after 1a lands, D10 2026-10-22), then OI-391 (Batch 2, cloud cap: a live migration apply needs the founder's go) and OI-392 (Batch 3, coach logCardio: an ai-proxy deploy needs the founder's go). Batch 1a (`cardio-duration-distance`) fixed the active workout, the edit sheet, the move merge and every reader; the AI snapshot cardio fields wait on founder D4
- **Verified**: never
- **Identified**: 2026-10-22 · filed via mint_oi.sh from branch `cardio-oi-retros`

Found 2026-10-21 in batch `train-coach-log-refresh`: a cardio fixture ("Rowing Erg") logged through the coach chat card read `0 min` in Train's expanded day row, so that batch's test asserts the cardio format, not the minutes. Confirmed by reading the code on 2026-10-22; not yet checked on a device or against live rows.

Writer: `WorkoutWriteService.logExercise` (`lib/core/services/workout_write_service.dart:92`). `_resolveLoggingType` (`:302`) returns the library type `cardio`. `_normalizeSetsByLoggingType` (`:337`) has two branches: `timed` keeps `durationSec`; every other type (its comment lists `cardio, distance`) rebuilds each set with `durationSec: 0` (`:351-359`). `_stripPhantomFields` (`:374`) leaves `cardio` as it is. The stored row (`entry`, `:222-237`) has no `distance_km`, and `ExerciseSet` (`lib/core/services/write_result.dart:108-112`) has no distance field, so a distance has no path into the row. `lib/features/train/CLAUDE.md` (`hive_field_name_exlog` row) lists `distance_km` among `logExercise`'s fields; that is wrong today.

Callers that pass a real cardio duration and lose it: the active workout `completeWorkout` (`lib/features/train/providers/train_provider.dart:2236`, `durationSec: vals.durationSeconds`), the coach chat card `submitWorkoutDraft` (`lib/features/ai_coach/services/conversational_log_handler.dart:366`; minutes × 60 at `:312`), the coach tool `_executeLogSet` (`lib/features/ai_coach/services/tool_dispatcher.dart:375`), `WorkoutRepository` (`lib/features/train/repositories/workout_repository.dart:1387`).

Readers that then show zero: the Train expanded row (`lib/features/train/screens/train/expanded_exercises.dart:86-89`: `totalDuration ~/ 60` min and `log['distance_km']` km), the best-value formatter and PR value (`workout_repository.dart:49-56`, `:869-885`, whose comment says "writer denormalizes the total"), the exercise preview sheet (`exercise_preview_sheet.dart:154,173`). Only the edit sheet writes `distance_km` (`lib/features/train/widgets/edit_workout_log_sheet.dart:121,164-168`).

History (writer/reader drift class): the zeroing arrived with the `a4c7d1` normalisation (2026-09-22, swap left logged sets in the old format), whose else-branch covers cardio and distance. `d4e7c2` (2026-08-02) is the earlier "receipt shows 0 duration for a timed/cardio exercise" after a restore. Related: OI-380 (distance-type rows read `N sets 0 reps X kg`), OI-382 (negative `durationSec` accepted).

Impact: every cardio exercise saved from the active workout or the coach keeps its set count but loses its minutes and distance; Train, the preview and the cardio PR value read zero. Pre-launch, so test accounts only.

To plan (full diagnose template, recurrence class): keep `durationSec` for `cardio` in the normaliser and decide `distance`; give a set or the row a distance path and write `distance_km` from `logExercise`; a behavioural test that logs a library cardio exercise through `logExercise` and reads minutes and km back from Hive and from the expanded row; a tier-4 audit query on `exercise_logs` for cardio rows with zero duration to size the damage and decide whether stored rows can be repaired (the minutes are not recoverable from the row itself); correct the `train/CLAUDE.md` field list.

## OI-396 — Cardio finisher is generated but no screen shows it

- **Status**: OPEN
- **Blocked on**: the founder's device check (generator board t308): the FINISHER section on Train and the active workout, an injured profile (bike in a gym, none at home), Home minutes == Train minutes. The code shipped with Unit 3C (generator-step3c, diagnose `f3c9a6`); the two model-facing tool descriptions go live with the ai-proxy deploy (founder go).
- **Verified**: 2026-10-23 — `CardioFinisher.attach` (`lib/shared/repositories/plan_engine/cardio_finisher.dart:17`, called from `plan_generator.dart:324`) writes `WorkoutDay.finisher`; `workout_schedule_read_service.dart:301-303` carries it, and no screen renders it (found in the B2 plan review).
- **Identified**: 2026-10-23 · filed via mint_oi.sh from branch `library-batch-b`

**The defect.** Every generated day may carry a cardio finisher that the user never sees. `CardioFinisher.attach` also takes no injuries, so the finisher is not injury-filtered.

**Founder decision (2026-10-22).** Show it after the main lifts, injury-safe: an injured user gets Stationary Bike Sprints in a gym and no finisher at home.

**Done when.** The finisher renders after the main lifts; `CardioFinisher.attach` receives the user's injuries through a `plan_generator.dart` pass-through (needs the rule-14 OK) and applies the rule above; B2's `SessionBudgetContext.finisherSeconds` is set from the finisher it attaches (B2 reserves 0 today, Ruling 6); a behavioural test covers an injured gym user, an injured home user and an uninjured user.

**Unit 3C (2026-11-16, diagnose `f3c9a6`).** Built: `CardioFinisher.plan` decides the finisher before sizing (any injury -> the bike in a gym, none at home, d74; under 60 minutes the 4-minute mini HIIT, d76) and `SessionBudgetContext.finisherSecondsByDay` reserves its time on those days (d61); one read rule `FinisherSafety` behind every screen and minutes reader; a coach injury goes to the profile (d77 / d78); `shortenDay` drops the finisher first (d79). Its kill switch was deleted by generator-killswitch-3a3c (OI-516, 2026-11-17). Tests: `cardio_finisher_reservation_behavioral_test.dart`, `finisher_display_behavioral_test.dart`, `cardio_finisher_shown_pure_test.dart`. Closes after the device check above.

## OI-391 — Cardio duration cap: workout_log_sets duration_secs CHECK widened from 3600 to 21600 and the push clamp aligned (OI-389 Batch 2; needs founder go for the live migration apply)

- **Status**: OPEN
- **Blocked on**: founder go for the live migration apply (Batch 2 of OI-389, order ratified 2026-10-22 D10); after OI-389 Batch 1a and 1b land
- **Verified**: never
- **Identified**: 2026-10-22 · filed via mint_oi.sh from branch `cardio-duration-distance`
- **Notes**: Plan inputs: `docs/plans/cardio-duration-distance.md` §9.2. Until this lands, a single cardio set over 60 min is clamped to 3600 s in the cloud per-set row, so another device reads 60 min (founder accepted, D8).

## OI-392 — Coach logCardio tool: a dedicated AI-coach tool for cardio minutes and km (OI-389 Batch 3; needs founder go for the ai-proxy deploy)

- **Status**: OPEN
- **Blocked on**: founder go for the ai-proxy deploy (Batch 3 of OI-389, order ratified 2026-10-22 D10); after Batch 2
- **Verified**: never
- **Identified**: 2026-10-22 · filed via mint_oi.sh from branch `cardio-duration-distance`
- **Notes**: Plan inputs: `docs/plans/cardio-duration-distance.md` §9.3. Also owns deleting the old snapshot path behind `disable_snapshot_cardio_fields` (§4.6 step 4).

## OI-393 — A set logged or moved on top of a restore-shaped or F5 exlog row resets its totals (set count, reps, weight, volume, duration, km)

- **Status**: OPEN
- **Blocked on**: founder-sequenced follow-on (D10, 2026-10-22); planned on its own branch after OI-389 Batch 1a
- **Verified**: never
- **Identified**: 2026-10-22 · filed via mint_oi.sh from branch `cardio-duration-distance`
- **Notes**: Split out of OI-389 Batch 1a under §4.12.1 (plan rev 6). Today `logExercise` rebuilds the entry from the merged sets, so a restore-shaped row's top-level aggregates reset; the move merge's mixed shape (restore-shaped side with km beside a per-set side with km) loses the restore-shaped side's km; restored per-set entries get `logged_at_ms = now` on first rewrite. 0 live restore-shaped rows (2026-10-22).

## OI-394 — Exlog type heal is dead on disk rows: fix the cast in _healMismatchedExerciseLogs behind kill switch disable_exlog_type_heal, with aggregate recompute, sets_detail, updated_at_ms

- **Status**: OPEN
- **Blocked on**: founder-sequenced follow-on (D10, 2026-10-22); planned on its own branch after OI-389 Batch 1a
- **Verified**: never
- **Identified**: 2026-10-22 · filed via mint_oi.sh from branch `cardio-duration-distance`
- **Notes**: Split out of OI-389 Batch 1a under §4.12.1 (plan rev 6). `.cast<Map<String, dynamic>>()` at `auth_session_bootstrapper.dart:1210` throws on Hive maps, so the heal never runs on disk rows. Making it live needs: kill switch `disable_exlog_type_heal` with a pinned off-state no-op, aggregate recompute, `sets_detail` rewrite, `updated_at_ms`, `keys.toList()`, and a SoT writer entry. Footprint today: 0 cloud-backed mismatched rows.

## OI-397 — Batch B: IST-throughout for workout dates (OI-390 §1 'Not changed' inventory: streak anchor, _earliestUserAnchor, lapseFacts walk, _getPlanStatus, getDaysSinceLastWorkout, generator keys, DateTime.now() sites, blankGapBeforePlan)

- **Status**: OPEN
- **Blocked on**: OI-390 landing first (founder order 2026-10-23: planned and ×2-reviewed on its own, right after OI-390)
- **Verified**: never
- **Identified**: 2026-10-23 · filed via mint_oi.sh from branch `dow-skip-rate`

Class (b) of OI-390: a workout date derived outside IST. Inventory (OI-390 plan `docs/plans/dow-skip-rate.md` §1 "Not changed"): streak anchor stop `workout_repository.dart:387-389`; `_earliestUserAnchor` `wlog_` source parsed as local midnight `:174-186`; `lapseFacts` walk `workout_schedule_read_service.dart:2155-2159`; `_getPlanStatus` `since`/`sinceStart` `ai_snapshot_builder.dart:1361-1376`; `getDaysSinceLastWorkout` `workout_repository.dart:1298-1322`; generator keys local midnights through `istDateStr` `workout_schedule_read_service.dart:238,271-276` → `workout_write_service.dart:1600`; `DateTime.now()` at `workout_repository.dart:1024,1118,1218,1328` and `pattern_detector.dart:84,118,168,359`; `blankGapBeforePlan` local `inDays`. Exposure today: none (users in IST, pre-launch). Acceptance case: DOW notice weekday under `TZ=Asia/Tokyo` with device-generated rows.

Added 2026-11-12 (OI-500 close-out): one more local-midnight site, `train_provider.dart:929` (`parsedDate = DateTime.tryParse(dateStr)` from the schedule key, becomes `WorkoutDayData.date`). On a device east of IST (UTC+8, UTC+9) local midnight of the day is the PREVIOUS IST day, so `formatDateKey(day.date)` names yesterday. `resolveSessionDate` is safe with it (an IST-day mismatch returns `now`, the same IST day); every other reader of `WorkoutDayData.date` that keys by `formatDateKey` belongs to this inventory and was not traced here.

## OI-398 — rolling-context re-embeds the same coach interaction on several nights (no dedupe on original_interaction_id; 31 repeats in the week of 10-12)

- **Status**: OPEN
- **Blocked on**: its own plan + catastrophic-tier review and a separate EF deploy go (§4.3)
- **Verified**: never
- **Identified**: 2026-10-23 · filed via mint_oi.sh from branch `dow-skip-rate`

`rolling-context` re-embeds the same `ai_coach_interactions` row on several nights: no dedupe on `original_interaction_id` (31 repeats in the week of 10-12, found during OI-390). Catastrophic-tier Edge Function; not OI-390's class.

## OI-402 — Delete the stale 'you skip <weekday> 100%' coach claims from live tables (OI-390 D3): 3 ai_coach_interactions rows + 10 memory_embeddings rows, after the fixed build is on device

- **Status**: OPEN
- **Blocked on**: the fixed build (OI-390, merged 2026-10-23 as PR #152) installed on upendra's device AND at least 8 coach exchanges on it (the device replays its own Hive history, which no cloud delete can reach); then a separate founder go for the live deletes (§4.3: every live prod write needs its own go). Founder approved the deletes in principle on 2026-10-23 (OI-390 D3).
- **Verified**: never
- **Identified**: 2026-10-23 · filed via mint_oi.sh from branch `d3-stale-claims`

Split out of OI-390 (diagnose `132315`, plan `docs/plans/dow-skip-rate.md` §0 and §5 D3, ledger `docs/audit/dow-skip-rate.closure.yaml` D3-STALE-CLAIMS). The writer bug is fixed; these live rows still carry the false "you skip <weekday> 100%" claim and can be quoted back by the coach.

**Rows (project `dedsavbjuwgarrhphgnl` only):**
- `memory_embeddings`, exactly 10 rows:
  - upendra Sunday: `abcea8e9-ee4f-420a-a139-c47921da45df` (live-embedded by `ai-proxy` 4 s after the reply);
  - upendra Monday (from interactions that no longer exist): `6a02dd2e-4190-4885-a3e0-63529324cd39`, `39c37011-9d46-4dbf-901a-d8118b1aea21`, `4562997e-d9af-4e09-80fb-92982f989508`, `94816c78-353e-44a0-98d9-616753549789`, `cb5f1afe-e9b3-4a5a-b94b-7e3dba20f762`, `10f082af-45d0-445b-a7a5-3f028515fce5`, `406058e1-37b5-48a7-8404-edcec53cfb7d`, `172b13a7-9e4f-4e19-b7f7-7d197c6f32b3`;
  - shabaaadh: `59038339-fb3d-4f64-8f3f-d9a10e2fa258`.
- `ai_coach_interactions`, exactly 3 rows (claim in `ai_response`): upendra `1dcf5d22…` (his newest at 2026-10-22), shabaaadh `17d62b49…`, shabaaadh `1ecefd07…` (a v5 id an old build could upsert again, OI-204). Resolve the full ids with the read-only SELECT below before deleting.

**Sequence:**
1. The fixed build on upendra's device (until then every Status check recreates the claim: `ai-proxy` embeds each reply live).
2. 8 or more coach exchanges on it, so the old reply leaves the 8-exchange Hive history window (`ai_coach_repository.dart:175-178`).
3. Read-only check first: `SELECT id, user_id, left(ai_response, 120) FROM ai_coach_interactions WHERE ai_response ~* 'skip(s|ping)? .{0,20}(monday|tuesday|wednesday|thursday|friday|saturday|sunday)' AND ai_response ~ '100 ?%';` and the same phrase sweep over `memory_embeddings.content`; confirm the ids above (plus any new hits).
4. With the founder's go: delete those 3 + 10 rows, inside `BEGIN; … COMMIT;` with the exact ids, and record the counts here.
5. A day later, re-run the full phrase sweep (not only these ids); any new hits are deleted under the same go.

Past `user_daily_snapshots` stay (nothing reads a past day's `coach_notices`). Done when the sweep returns 0 rows a day after the delete.

## OI-400 — retire_worktree: a nested dartdev-only .dart_tool/ (native_assets.yaml, no pubspec.yaml beside it) makes a worktree unretirable

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-10-23 — `scripts/retire_worktree_lib.dart:248-256` lists only the root `.dart_tool/` and `supabase/functions/.dart_tool/` as regenerable; its comment keeps every other nested `.dart_tool/` precious on purpose (OI-384). The retire dry-run for `library-batch-b` printed KEEP on `lib/shared/repositories/plan_engine/.dart_tool/native_assets.yaml`.
- **Identified**: 2026-10-23 · filed via mint_oi.sh from branch `library-injury-recheck`

**The defect.** Any `dart run` from a directory without a `pubspec.yaml` writes dartdev's cache (`.dart_tool/native_assets.yaml` plus an empty `native_assets/`) into that directory. Leg 3 of the retire tool then keeps the worktree, and the session has to delete the cache by hand before retiring.

**Fix shape.** Treat a nested `.dart_tool/` as regenerable only when it holds nothing but that dartdev shape and no `pubspec.yaml` sits beside it. `vendor/.dart_tool/` and any nested package's cache stay precious.

**Done when.** `retire_worktree_lib_test.dart` covers both sides: the dartdev-only shape is regenerable, and a `.dart_tool/` with any other file, or one next to a `pubspec.yaml`, is still kept.

## OI-403 — Coach injury swap picks a substitute by muscle only and never reads injury_contraindications, so it can hand an injured user a tagged exercise

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-10-24 - read `lib/features/ai_coach/services/injury_swap_planner.dart` `_findSubstitute` (:211-233): it returns the FIRST library row (Hive key order) whose `category` matches and that does not load the affected muscles. A grep over `lib/` for `injury_contraindications` lists seed_service, injury_vocab, exercise_repository and the plan_engine files only; this planner is not among them.
- **Identified**: 2026-10-24 · filed via mint_oi.sh from branch `library-injury-recheck`

**The defect.** The coach tool `modify_workout_for_injury` (UI: `InjuryModifyDiff`, executed through `tool_dispatcher.dart`, server schema `supabase/functions/_shared/tools/workout/modifyWorkoutForInjury.ts`) swaps upcoming exercises for an injury through `InjurySwapPlanner.plan`. It maps a free-text `bodyPart` to muscles and avoids exercises that load them, then takes the first match. It never consults the exercise's `injury_contraindications`, the one field the generator, the warm-up picker and the curated substitutes all filter on. So a candidate that passes the muscle test is offered even when its tags name the user's injury.

**Reviewer's replay (UNVERIFIED by me; re-run before relying on it).** The d30de7 B-pass replayed the rule over the library: `lower_back` with a `legs` exercise returned Front Squat (tagged `lower_back`), and `shoulder` or `wrist` with a `full_body` exercise returned Surya Namaskar (untagged before the v14 retag, tagged shoulder, wrist and lower_back now). The result depends on Hive key order.

**Why it surfaced now.** The v14 injury re-check (d30de7) made the tags the single source of truth for injury safety (104 rows gained 148 tags, and 33 low-load rows stay untagged on purpose). This planner is the one consumer that still ignores them. It was already this way before v14 and is outside that diff.

**Done when.** `_findSubstitute` skips any candidate whose `injury_contraindications` contains a canonical token for the injury (`InjuryVocab.normalize` of the body part, with the muscle test kept as a second filter). A behavioural test builds a library where the first muscle-safe candidate is tagged for the injury and asserts the planner returns the next untagged row, plus a positive control with no tag. The Edge Function tool's own description of what it swaps is checked for the same claim. Mutation: remove the tag check and the test reddens.

**Equipment check (noted here 2026-11-28): done.** The planner now filters its candidates by equipment and names what it cannot replace (diagnose 81a2dd). The injury-tag defect above is unchanged and still open.

## OI-405 — deploy_via_api.js leaves a dirty tree after EVERY deploy: the payload-archive prune deletes tracked files and adds untracked ones, and the archive policy contradicts itself (disposable per the tool header, deploy record per OI-142)

- **Status**: OPEN
- **Blocked on**: the track-or-ignore choice for the payload archive (founder; recommendation A below). No other blocker.
- **Verified**: 2026-10-24 - by reading and measuring in this session, not inferred. (1) `.claude/deploy_via_api.js` `archivePayload` (`:598-633`, called at `:946-948` BEFORE the POST) writes `backups/edge_function_payloads/<fn>/v<N>_<sha>.json` and then prunes to the 3 newest by mtime with `fs.unlinkSync` (`:630-631`). (2) That directory is TRACKED (91 `.json` files) and deliberately not ignored (`.gitignore:110-112`: "the deploy convention commits them"). So every deploy adds an untracked file AND deletes tracked ones. (3) Today's three deploys (`create-razorpay-order`, `razorpay-webhook`, `verify-payment`, from `0c10c58`) left the B2b worktree with 2 tracked deletions + 4 new files (`create-razorpay-order` got two byte-identical copies, one per deploy of unchanged code), plus 3 `.claude/_payload_<fn>.json` intermediates from `emit_payload.js`. `retire_worktree.dart` returned KEEP twice: leg 2 (uncommitted files) first, then leg 3 (3 non-regenerable ignored files) once the archives were reverted. (4) The primary checkout holds 16 more such entries from earlier deploys (7 deleted, 9 untracked), plus 5 unrelated untracked drafts that are not this OI's. (5) `/build-apk` Gate 1 (`.claude/commands/build-apk.md:48-55`) exits on ANY `git status --porcelain` output, untracked included, so a `/build-apk` from the primary stops at Gate 1 as the tree stands today (21 entries). (6) Nothing reads the archive back: no script or skill opens `backups/edge_function_payloads/` (a repo-wide grep finds only `deploy_via_api.js` writing it, plus docs and plans citing it); the documented rollback is `--rollback <fn> <git-sha>`, which rebuilds from git.
- **Identified**: 2026-10-24 · filed via mint_oi.sh from branch `deploy-tool-worktree-residue` (found while retiring the OI-341 B2b worktree)

**The defect.** A forward deploy cannot leave the checkout it ran from clean, so every deploy session ends with a dirty tree that blocks worktree retirement (legs 2 and 3) and the next `/build-apk` (Gate 1) until a human hand-cleans or hand-commits it. Two writers, one symptom: `archivePayload` (tracked directory: new files + prune deletions) and `emit_payload.js` (`.claude/_payload_<fn>.json`, gitignored but absent from `regenerableIgnoredPaths`, which is OI-334's second gap and recurred here).

**The archive policy contradicts itself, and that is the part that needs a decision.** Three documents say three things: the tool header (`deploy_via_api.js:67-69`) calls the archive "regenerable from git ... a fast-path for redeploy v(N-1)" (disposable); `.gitignore:110-112` and `docs/runbooks/edge-function-rollback.md:155-160` call it a committed record ("the canonical what-was-live-between-dates"); OI-142 treats an uncommitted archive as a defect because the repo then cannot say what is live. History shows both behaviours (`4c3bbffd`, `10076da0` committed archives; OI-142's instances left them uncommitted). The prune step makes "tracked and append-only" impossible as written, because it deletes tracked files by design.

**What happened to today's files (so nothing is claimed that was not done).** The founder chose "discard" on 2026-10-24 after being told the archives were low-value and rebuildable. That description came from the tool header only; the `.gitignore` NOTE and the runbook, which call them a committed record, had not been read. Facts about what was lost: the 4 new files were scanned for key-shaped strings (`rzp_`, `sk-`, JWTs, private-key headers): none; the two `create-razorpay-order` copies were byte-identical; every file is the bundle for commit `0c10c58` (in main), so each can be regenerated with `emit_payload.js --auto` at that commit. What is live is recorded in OI-341 and `docs/audit/oi341-piece-b2-door.closure.yaml` (door v18, `razorpay-webhook` v33, `verify-payment` v29). The 2 deleted tracked files were restored with `git checkout`, so the repo's tracked archive set is unchanged.

**Options.** (A, recommended) Make the archive disposable: `git rm --cached` the 91 files in one commit, ignore `backups/edge_function_payloads/*/*.json` (keep `.gitkeep`), add that path and the `.claude/_payload_*` patterns to `regenerableIgnoredPaths` (this closes OI-334's second gap too), and correct the `.gitignore` NOTE and the runbook lines. The record of what is live becomes the deploy-record docs the batches already write (`docs/plan-reviews/*` deploy records, ledgers, OI text) plus `list_edge_functions` and the git SHA in each deploy log; the cost is that the SHA-pinned files stop being browsable in the repo. (B) Keep them as the committed record: stop pruning tracked files (or prune with `git rm`), and make the tool print a loud `ARCHIVE UNCOMMITTED - commit before /build-apk or retiring` and exit non-zero until staged (OI-142's shape); the cost is 1 to 6 files committed per deploy, forever, plus a PR for each deploy session. (C, rejected) The tool commits by itself: that bypasses `safe_commit.sh` and the founder's commit go (CLAUDE.md 4.3).

**Done when.** The choice is recorded; the chosen option is built; a spawn or temp-repo test shows `git status --porcelain` is EMPTY after a `--dry-run`-free simulated `archivePayload` plus `emit_payload` run (option A) or that the deploy exits non-zero with files unstaged (option B); `retire_worktree.dart` has a test that a `_payload_*.json` and an archive file do NOT block retirement (A) while an unrelated ignored file still does; OI-334's second gap and OI-142 are closed or re-pointed in the same batch. Blast radius estimate: `platform` (`.claude/deploy_via_api.js`, `scripts/retire_worktree_lib.dart`, `.gitignore`); a retire-tool gate change ships mutation-proven (rule 24).

**Related.** OI-142 (uncommitted archives, opposite remedy), OI-334 (deploy rollback gaps; second gap = `_payload_*` vs `regenerableIgnoredPaths`), OI-400 (another path that makes a worktree unretirable), `/build-apk` Gate 1.

## OI-407 — Remove the two payment-hardening kill switches (DISABLE_WEBHOOK_CAPTURE_RECOVERY, DISABLE_ORDER_ABUSE_GUARDS) and their old code paths once their live checks pass

- **Status**: OPEN
- **Blocked on**: the live checks of both switches' new paths (plan `docs/plans/2026-10-24-payment-hardening.md` section 6): the first real payment that meets a refused capture (the recovery line `capture refused, payment already captured; continuing`), and a week of `order_abuse_guards=on` traffic with no wrongly refused order. Both need the founder's deploys first.
- **Verified**: 2026-10-24 - by reading the branch: `razorpay-webhook/index.ts` reads `DISABLE_WEBHOOK_CAPTURE_RECOVERY`, `create-razorpay-order/index.ts` and `validate-promo/index.ts` read `DISABLE_ORDER_ABUSE_GUARDS`, each through `isEnvExactlyTrue`, once per request; the old paths sit behind them verbatim (CLAUDE.md 4.6).
- **Identified**: 2026-10-24 · filed via mint_oi.sh from branch `payment-hardening`

**What.** CLAUDE.md 4.6 step 4: the old path is deleted in the batch that rolls the gate; here the gates default ON (founder decision 2026-10-24), so the "roll" is the live check, and the deletion is tracked here instead of as an intention (the OI-374 precedent). Delete: the switch reads, the `else` / switch-on branches (the 502-without-reread in the webhook; the tolerant promo path in `create-razorpay-order`; the `.single()` path in `validate-promo`), the switch-ON goldens and the frozen `validate_promo_origin_main.ts.txt` fixture if nothing else reads it, the two `SECRET_INVENTORY.md` rows, and the payment.md mentions.

**Done when.** Both live checks above are recorded; the deletion lands with its tests; neither secret is set in the Dashboard. Blast radius: `catastrophic` (payment functions).

## OI-409 — Both payment writers capture an authorized payment before checking that its amount matches a plan, and the webhook cannot tell an app payment from a website payment on the shared Razorpay account

- **Status**: OPEN
- **Blocked on**: the founder: one look in the Razorpay dashboard at a WEBSITE payment (the website's own orders share the live account, per the comment at `create-razorpay-order/index.ts:355-359`) to see what its notes carry (any `user_id`, and in what form). The design of the app-payment test depends on it.
- **Verified**: 2026-10-25 - by reading the branch: `razorpay-webhook/index.ts` captures a `payment.authorized` payment at :556 and derives the plan at :614 (the B2a `amount_no_match` alert at :631); `verify-payment/index.ts` captures at :471 and derives at :522 (alert at :538). The hermes H12 fix (diagnose c7e3b1) moved only the webhook's `notes.user_id` refusals ahead of the capture. The order's `source: "AVYA_app"` tag (`create-razorpay-order/index.ts:360`) is on the ORDER's notes, not the payment's.
- **Identified**: 2026-10-24 · filed via mint_oi.sh from branch `payment-hardening`

**What.** (1) An authorized payment whose amount matches no plan (a promo edited or deleted between order and payment, or a payment that is not the app's) is captured first, and only then refused with the critical `payment_record_failed` / `amount_no_match` alert, so the founder must refund it by hand. Deriving the plan before the capture, in BOTH writers, would leave it authorized and let Razorpay's auto-refund return it; the alert would then mean "refused, refunds itself" rather than "money taken". (2) On the shared live account the webhook receives the website's events too; a website payment with a UUID-shaped `notes.user_id` would pass both refusals. Found by the payment-hardening hermes pass (seat C, L23 finding 1) and the commit-6 B-pass (bfaeb6fb79da finding 4).

**Done when.** The website payment's notes are known; both writers derive the plan before capturing an authorized payment (tests: an unmatched amount gives no capture request, with a frozen-origin positive control); the webhook refuses a payment that is not the app's before any capture; payment.md rule 10/11 updated. Blast radius: `catastrophic` (payment functions).

## OI-411 — verify-payment's ownership proof is notes.user_id, which the client's checkout options also set: check Razorpay's notes precedence live

- **Status**: OPEN
- **Blocked on**: the founder: one test payment in Razorpay's test mode with checkout notes that DIFFER from the order's notes, read back with GET /v1/payments/<id>, to see which notes the payment entity carries.
- **Verified**: 2026-10-25 - by reading the branch: verify-payment's ownership check is `notesUserId !== userId` (`verify-payment/index.ts:438-451`) on the PAYMENT's notes; the app's checkout options set the same keys itself (`razorpay_service.dart:288`, `:292`), alongside the order's notes written by `create-razorpay-order`.
- **Identified**: 2026-10-24 · filed via mint_oi.sh from branch `payment-hardening`

**What.** If checkout notes override the order's notes on the payment entity, the ownership proof is what the payer typed, not who paid. Found by the payment-hardening hermes pass (seat C, L23 finding 2, P3). No entitlement without paying was found (the plan comes from the amount); the harm is a payer gifting PRO to another account, and a promo named in the notes that the order was not priced with (wrong `used_count` and audit attribution).

**Done when.** The precedence is known; if checkout notes win, ownership is proven from the ORDER (its `user_id` note, read with GET /v1/orders/<order_id>) in both writers, with tests. Blast radius: `catastrophic` (payment functions).

## OI-412 — retire_worktree.dart keeps any worktree that ran dart run with cwd scripts/: scripts/.dart_tool/ is missing from regenerableIgnoredPaths

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-10-24, live: the OI-401 session's dry-run printed `KEEP thin-day-topup [1 non-regenerable ignored file(s)]`; the one file was `scripts/.dart_tool/native_assets.yaml` (171 B, header "Generated by dartdev", no `pubspec.yaml` in `scripts/`), written by a `dart run` with cwd `scripts/`. `regenerableIgnoredPaths` (`scripts/retire_worktree_lib.dart:238`) lists `supabase/functions/.dart_tool/` and the root `.dart_tool/` only, and `isRegenerableIgnored` is an exact match, so this sibling is treated as precious. After removing that directory by hand the dry-run said `RETIRE ... [merged + clean ...]` and the retirement ran.
- **Identified**: 2026-10-24 · filed via mint_oi.sh from branch `session-set-budget`

**The defect.** Any worktree whose session ran `dart run scripts/<x>.dart` with `scripts/` as the working directory (the hooks do it from a subdirectory, diagnose `8f3e35`, OI-384) is unretirable until someone deletes a 171-byte tool cache by hand. The same class as the two `.dart_tool/` entries already on the list; this path was missed.

**Fix.** Add `'scripts/.dart_tool/'` to `regenerableIgnoredPaths` with the same "THIS path only" wording, and a test in the retirement suite that this path is regenerable while `scripts/.dart_tool/other` and `vendor/.dart_tool/` stay precious.

**Done when.** The path is on the list, the retirement test pins it and its nested mirror, and a dry-run on a worktree holding only that file says RETIRE.

## OI-415 — Two test files are red on a Windows dev machine and green in CI: gate_index_e2e_test (cp1252 decode of an em dash) and discipline_hook_local_indexes_e2e_test (installed shared hooks)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-10-25 - by running `flutter test test/scripts/gate_index_e2e_test.dart test/scripts/discipline_hook_local_indexes_e2e_test.dart` on a clean checkout of `origin/main` `38f8a064` (a scratch worktree) on the founder's Windows machine: `+28 ~2 -2`, the same two failures the full suite showed on branch `drop-beat-my-coach` (11,157 passed, 35 skipped, 2 failed). CI is green at that SHA (`Test & Analyze`, all four unit-test shards) and on the landing-A2 PR #167, so both are local to this machine. The installed `.git/hooks/pre-commit` is byte-identical to `scripts/pre-commit.sh` (`cmp`).
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `drop-beat-my-coach`

**The defect, two independent ones.**

1. `test/scripts/gate_index_e2e_test.dart:256` expects `PASS — 2 gates, 1 numbered, no collisions.` and the child's stdout arrives as `PASS â€” 2 gates ...`: the em dash (UTF-8 bytes E2 80 94) is decoded as cp1252. `_runBuilder` (`:44`) goes through `runSpawn(..., runInShell: true)` with the default `systemEncoding`. This is the same class as the em-dash `systemEncoding` entries already on this board.
2. `test/scripts/discipline_hook_local_indexes_e2e_test.dart:289` (`from a LINKED worktree the shared hooks are found: the REAL A2 hooks do not warn`): the fixture's seed commit (`linkedWorktreeOf`, `:278`) goes through a copy of the real `scripts/pre-commit.sh`. Its `Gate-index input touched` stage runs `dart run scripts/build_gate_index.dart`, which the fixture does not have (it copies only the closures of `discipline_hook.dart` and `build_local_indexes.dart`), so the stage prints `Could not find file scripts/build_gate_index.dart` / `FAIL: build_gate_index.dart errored` and the commit exits 1 (`Expected: <0> Actual: <1>`). Why Linux CI does not fail (found 2026-10-27, from the failing run's own output and `git ls-files -s`): `scripts/pre-commit.sh` is tracked as mode `100644`, the fixture copies it into the fixture repo's `.git/hooks` with that mode, and git on Linux skips a hook that is not executable, whereas git on Windows runs every hook it finds whatever the mode, so the seed commit goes through the real hook only on a Windows machine (the failing run printed the hook's `[pre-commit] lean path` banner; the skip on Linux is git's documented behaviour and was not run here). So giving the fixture the gate-index builder closure is also what makes the Windows run behave like CI. A third Windows-only red, in another file, is OI-446.

**Impact.** Every full `flutter test` on a Windows machine ends red with these two, which hides a third failure the day one appears; CI is unaffected. A permanently red local suite is the state the "no pre-existing failures" rule exists to prevent.

**Fix shape.** (1) Decode the child's output as UTF-8 in the shared spawn helper (`stdoutEncoding` / `stderrEncoding`), and check the other `test/scripts` e2e tests that compare non-ASCII output. (2) Find which staged path triggers the stage on this machine (re-run the test with the fixture kept), then either give the fixture the gate-index builder closure or make the seed commit stage no gate-index input. Do not weaken either assertion.

**Done when.** `flutter test test/scripts/` is green on the Windows machine, and a mutation shows each assertion still bites (revert the decode fix, and the fixture fix, and the matching test goes red).

## OI-416 — Overlapping live sync passes still duplicate work: no one-pass-at-a-time guard (a retry sweep started while an abandoned 45 s-ceiling loop still walks rows, and any two entry points)

- **Status**: OPEN
- **Blocked on**: blocked_on_user (separate piece named in the scope call)
- **Verified**: 2026-10-25, live: the 09:02 IST gateway log of the founder's private-window session (633 `workout_log_exercises` upserts for 207 bundles); the overlap mechanism is by reading `sync_service.dart` and the plan reviews, not reproduced on a device.
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `sync-storm-first-sweep`

Filed by the sync-storm-first-sweep batch (A1 = W1 migrator fix, W2 save progress every 25 events, W3 postponed first sweep; diagnose `b9e4d7`, plan `docs/plans/2026-10-25-sync-storm-first-sweep.md`, ledger `docs/audit/sync-storm-first-sweep.closure.yaml`).

**Scope.** Founder scope call, 2026-10-25 (AskUserQuestion answer "Smallest piece first (Recommended)"): A1 = the migrator fix + save progress every ~25 rows + skip the first full sweep on a fresh device; this item is outside it.

**Evidence.** 2026-10-25 09:02 IST gateway log: `workout_log_exercises` took 633 upserts for 207 bundles (3 passes of the same rows). A1 removes the largest cause (the migrator) and saves progress every 25 rows, but two passes of the same domain can still be live at once: a retry sweep started while an abandoned loop (the 45 s restore-op ceiling) is still walking rows, and any two entry points (`checkAndSync`, the coalesced fan-out, the retry controller).

**Design notes from the plan reviews.** A fingerprint-carrying in-flight ledger (a row already in flight with the same fingerprint is skipped by the second pass), the `forcePushKeys` bypass, an owner token, a monotonic TTL, a reset seam on account change, and the `kNotSweptOpTypes` domains. Cheapest candidate mitigation: refresh `_stored` from the flushed map at flush time (A1's `_flush` already re-reads the box).

**Done when.** Two overlapping passes of one domain over the same unchanged rows send each row once; a behavioral test with two live `SyncSkipIndex` instances over a stubbed server counts the upserts.


## OI-417 — The restore records push fingerprints only for exercise logs: the other 15 SyncSkipIndex domains re-upload what a fresh device just downloaded (the postponed day+1 sweep pays it)

- **Status**: OPEN
- **Blocked on**: blocked_on_user (separate piece named in the scope call)
- **Verified**: 2026-10-25, by reading: `_restoreExerciseLogs` is the only restore path that records push fingerprints (diagnose `f3d2a7`); the other domains record none. Not measured on a device.
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `sync-storm-first-sweep`

Filed by the sync-storm-first-sweep batch (A1 = W1 migrator fix, W2 save progress every 25 events, W3 postponed first sweep; diagnose `b9e4d7`, plan `docs/plans/2026-10-25-sync-storm-first-sweep.md`, ledger `docs/audit/sync-storm-first-sweep.closure.yaml`).

**Scope.** Founder scope call, 2026-10-25 (AskUserQuestion answer "Smallest piece first (Recommended)"): A1 = the migrator fix + save progress every ~25 rows + skip the first full sweep on a fresh device; this item is outside it.

**Evidence.** Same root cause as A1 for every other domain. `_restoreExerciseLogs` records `SyncSkipIndex.recordConfirmedAll` fingerprints (L1a-3, diagnose `f3d2a7`) via `restoredBundleEqualsCloud`; the other domains (`wlog`, `sched`, `completion`, `template`, `plan`, `streak`, `water`, `steps`, `urine`, `sleep`, `weight`, `measurement`, `readiness`, `savedMeal`, `customItem`, `nlog`) record nothing on restore, so their first push after a restore re-uploads every restored row. W3 postpones the daily sweep by 24 h; the day+1 sweep then pays this cost.

**Fix shape.** A per-domain equality check like `restoredBundleEqualsCloud` (fingerprint built by the SAME function the push uses; recorded only for a row the restore wrote and the cloud row equals what the push would send).

**Done when.** After a restore on a fresh device, the day+1 sweep sends 0 rows per covered domain (measured with the section 9 gateway queries of the plan).


## OI-418 — Sync pushes one request per row and two per exercise: batch the upserts (about 50 rows per request)

- **Status**: OPEN
- **Blocked on**: blocked_on_user (separate piece named in the scope call)
- **Verified**: 2026-10-25, live: the same gateway log (2,228 requests in the session).
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `sync-storm-first-sweep`

Filed by the sync-storm-first-sweep batch (A1 = W1 migrator fix, W2 save progress every 25 events, W3 postponed first sweep; diagnose `b9e4d7`, plan `docs/plans/2026-10-25-sync-storm-first-sweep.md`, ledger `docs/audit/sync-storm-first-sweep.closure.yaml`).

**Scope.** Founder scope call, 2026-10-25 (AskUserQuestion answer "Smallest piece first (Recommended)"): A1 = the migrator fix + save progress every ~25 rows + skip the first full sweep on a fresh device; this item is outside it.

**Evidence.** The 2026-10-25 session sent 2,228 requests; each exercise summary and each set row is its own PostgREST call. A1 reduces how many rows push, not how many requests a push of N rows costs.

**Fix shape.** One upsert request per up-to-50 rows per table, with the per-row confirmation the skip index needs (`pushIfChanged` confirms per row today); the failure of one row in a batch must not forget the others. Touches the G1 gate (`check_sync_hash_skip_atomicity.dart`), which forbids an `.upsert(` outside a `pushIfChanged` closure.

**Done when.** The request count for N changed rows is about N/50 per table, rows are confirmed individually, and G1 still holds.


## OI-419 — Every telemetry event costs one Edge Function call plus one GoTrue /user round trip (82 events, average 3.7 s in the 2026-10-25 session): batch them

- **Status**: OPEN
- **Blocked on**: blocked_on_user (separate piece named in the scope call)
- **Verified**: 2026-10-25, live: the same gateway log (82 `log-client-error` events, average 3.7 s each).
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `sync-storm-first-sweep`

Filed by the sync-storm-first-sweep batch (A1 = W1 migrator fix, W2 save progress every 25 events, W3 postponed first sweep; diagnose `b9e4d7`, plan `docs/plans/2026-10-25-sync-storm-first-sweep.md`, ledger `docs/audit/sync-storm-first-sweep.closure.yaml`).

**Scope.** Founder scope call, 2026-10-25 (AskUserQuestion answer "Smallest piece first (Recommended)"): A1 = the migrator fix + save progress every ~25 rows + skip the first full sweep on a fresh device; this item is outside it.

**Evidence.** 82 telemetry events in the 2026-10-25 session each cost one `log-client-error` Edge Function call plus one GoTrue `/user` round trip, averaging 3.7 s while the backend was slow, and they compete with the sync for the same connection budget.

**Fix shape.** Queue events on the device and post them in one request per interval or per N events (the `drainTelemetryQueue` path already exists for failed posts), with one token validation per batch.

**Done when.** A session that raises N events sends about N/20 requests and the per-event auth round trip is gone.


## OI-420 — Android phone cold start after sign-in is slow and shows Sync paused: add startup timeline events and measure (3 s splash floor, awaited health sync); two causes are NOT established

- **Status**: OPEN
- **Blocked on**: blocked_on_user (found during the A1 investigation; outside the quoted scope call; founder to schedule)
- **Verified**: 2026-10-25: the founder's phone report. The cold start is UNMEASURED and both causes named below are NOT established.
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `sync-storm-first-sweep`

Filed by the sync-storm-first-sweep batch (A1 = W1 migrator fix, W2 save progress every 25 events, W3 postponed first sweep; diagnose `b9e4d7`, plan `docs/plans/2026-10-25-sync-storm-first-sweep.md`, ledger `docs/audit/sync-storm-first-sweep.closure.yaml`).

**Scope.** Founder scope call, 2026-10-25 (AskUserQuestion answer "Smallest piece first (Recommended)"): A1 = the migrator fix + save progress every ~25 rows + skip the first full sweep on a fresh device; this item is outside it.

**Evidence.** The founder's phone report on 2026-10-25 (Sync paused on cold start) is NOT explained by A1, which was measured on web. The phone cold start is UNMEASURED.

**NOT established (kept here so the symptom has a terminal home).** (1) The 8-33 s single-row reads from the phone upstream of the app. (2) The cause of the 28-of-29 HTTP 503 burst at 09:15-09:25 IST: compute tier, or dashboard CPU and IO for that window. Neither was proven to be this app's doing.

**Candidates to measure first.** Startup timeline events (add them before changing anything), the 3 s splash floor, the awaited Android health sync in `checkAndSync` (`HealthSyncService.instance.syncToHive()` runs before the restore).

**Done when.** A cold-start timeline from a real phone names the long pole with numbers.

**Lead, 2026-10-25 (not a measurement of the phone).** The gateway shows `Dart/3.11 (dart:io)` bursts (the HTTP stack of the Flutter app, so most likely the Android app on the OLD build) of 274, 273 and 205 requests at 18:54, 21:22 and 21:55 IST, up to 241 of them writes, with token and logout calls in them. Which device made them is unconfirmed. If it is the phone app, the old build pushes heavily on every launch, which A15 will show on the AAB.


## OI-421 — Google sign-in sends no prompt=select_account (auth_provider.dart:561): the browser silently reuses the last Google account

- **Status**: OPEN
- **Blocked on**: blocked_on_user (found during the A1 investigation; outside the quoted scope call; founder to schedule)
- **Verified**: 2026-10-25, by reading `lib/features/auth/providers/auth_provider.dart:561`: the `signInWithOAuth` call passes `redirectTo` only, no `queryParams`.
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `sync-storm-first-sweep`

Filed by the sync-storm-first-sweep batch (A1 = W1 migrator fix, W2 save progress every 25 events, W3 postponed first sweep; diagnose `b9e4d7`, plan `docs/plans/2026-10-25-sync-storm-first-sweep.md`, ledger `docs/audit/sync-storm-first-sweep.closure.yaml`).

**Scope.** Founder scope call, 2026-10-25 (AskUserQuestion answer "Smallest piece first (Recommended)"): A1 = the migrator fix + save progress every ~25 rows + skip the first full sweep on a fresh device; this item is outside it.

**Evidence.** `lib/features/auth/providers/auth_provider.dart:561` starts the Google OAuth flow without `prompt=select_account`, so a browser that is signed into one Google account reuses it with no chooser; a tester switching accounts on one profile lands in the previous account.

**Fix shape.** Pass `queryParams: {'prompt': 'select_account'}` to the OAuth call and test the URL it builds.

**Done when.** The OAuth URL carries `prompt=select_account` (unit test) and the chooser shows on the web app.


## OI-422 — Two full restores run concurrently on a fresh device by design (checkAndSync -> legacy restoreFromCloud, and restoring_screen.dart:116): confirm they explain the doubled table reads, then choose one

- **Status**: OPEN
- **Blocked on**: blocked_on_user (found during the A1 investigation / removed by plan review; outside the quoted scope call; founder to schedule)
- **Verified**: 2026-10-25, by reading: `restoring_screen.dart:116` and `sync_service.dart` `checkAndSync` (:1063 -> `_restoreIfNeeded` -> `restoreFromCloud` :1660) are two restore entries. That they cause the doubled reads is NOT yet shown.
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `sync-storm-first-sweep`

Filed by the sync-storm-first-sweep batch (A1 = W1 migrator fix, W2 save progress every 25 events, W3 postponed first sweep; diagnose `b9e4d7`, plan `docs/plans/2026-10-25-sync-storm-first-sweep.md`, ledger `docs/audit/sync-storm-first-sweep.closure.yaml`).

**Scope.** Founder scope call, 2026-10-25 (AskUserQuestion answer "Smallest piece first (Recommended)"): A1 = the migrator fix + save progress every ~25 rows + skip the first full sweep on a fresh device; this item is outside it.

**Evidence.** On a fresh device `checkAndSync` calls `_restoreIfNeeded` -> legacy `restoreFromCloud`, while the restoring screen starts its own restore (`restoring_screen.dart:116`). The gateway log showed table reads roughly doubled during the restore.

**Not yet shown.** That these two restores ARE the doubled reads: add a call counter around `restoreFromCloudForUser`/`restoreFromCloud` and record it in a fresh-device run before deciding which restore to drop.

**Done when.** A counter shows one restore per fresh-device launch, or the doubled reads are explained by something else and this item is closed with that evidence.


## OI-423 — Delete the three sync-storm-first-sweep kill switches and their old paths once the runtime check is recorded (disable_exlog_migrator_skip_unchanged, disable_skip_index_incremental_flush, disable_first_sweep_postpone)

- **Status**: OPEN
- **Blocked on**: upstream_blocked: the plan's section 9 device check (reopen when it is recorded)
- **Verified**: 2026-10-25, by reading: the three getters live in `lib/core/services/sync_flags.dart` (added by this batch).
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `sync-storm-first-sweep`

Filed by the sync-storm-first-sweep batch (A1 = W1 migrator fix, W2 save progress every 25 events, W3 postponed first sweep; diagnose `b9e4d7`, plan `docs/plans/2026-10-25-sync-storm-first-sweep.md`, ledger `docs/audit/sync-storm-first-sweep.closure.yaml`).

**Why this exists.** The three switches ship LIVE by default (opt-out), which departs from CLAUDE.md 4.6.1/3 and is stated once in the PR. 4.6.4 requires the old path to be deleted in the batch that rolls the gate; the roll waits for the founder-run check in `docs/plans/2026-10-25-sync-storm-first-sweep.md` section 9. Precedent: OI-303.

**Done when.** The section 9 numbers are recorded, the three `SyncFlags` getters, the `flushEnabledResolver` seam, the old unconditional migrator rewrite and the unconditional sweep path are deleted, and the tests that exercise the switches are removed or repointed.

**Update 2026-10-25 (the Day-0 web check passed; the rest is listed in OI-348 rows A15 and S1 to S5).** Laptop, Chrome guest window, Google OAuth, web 1.0.0+48 = `d1292a79`, signed in 21:39 IST: 381 requests (323 without browser preflights) against the 2,228 baseline; `workout_log_exercises` upserts 0 (morning 633); `scheduled_workouts` 140 for 140 rows (morning 280); `workout_schedule_completions` 37 for 37, `template_exercises` 21 for 21, `streaks` 10 for 10, `workout_templates` 5 for 5, `workout_logs` 37 for 54; no 4xx or 5xx; `first_sweep_postponed` at 21:41:13 and no sweep or retry step afterwards; median response about 135 ms. The switches stay until S1 to S5 and A15 are recorded.


## OI-424 — Residual restored-row re-send shapes after A1: the migrator still rewrites and re-pushes summary-only, NULL-aggregate and mismatched-aggregate rows, and the push sends set_number = 1 for a summary-only row

- **Status**: OPEN
- **Blocked on**: upstream_blocked: needs the section 9 count of rewritten rows (reopen when it is recorded)
- **Verified**: 2026-10-25, by reading and by the A1 tests: the 'residual shapes' section of diagnose `b9e4d7`; shape (1) was measured (it pushes once with or without the migrator).
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `sync-storm-first-sweep`

Filed by the sync-storm-first-sweep batch (A1 = W1 migrator fix, W2 save progress every 25 events, W3 postponed first sweep; diagnose `b9e4d7`, plan `docs/plans/2026-10-25-sync-storm-first-sweep.md`, ledger `docs/audit/sync-storm-first-sweep.closure.yaml`).

**Evidence.** The A1 diagnose-doc lists three shapes the skip does not cover: (1) a timed/cardio row whose cloud `weight_kg`/`reps` are NULL (no restore fingerprint is recorded for it at all, measured: it pushes once with or without the migrator), (2) a canonical-keyed summary-only row with no `sets` (the migrator synthesizes a set and the row differs from what the restore fingerprinted), (3) a row whose stored aggregates disagree with its sets. For (2) the push also sends `set_number = 1` regardless of the cloud value.

**Done when.** The section 9 count says how many rows fall in these shapes on a real account and either they are made byte-stable in the migrator or the cost is accepted in writing.

**Update 2026-10-25 (input for the decision).** One `workout_log_exercises` upsert was sent in the whole evening: in the iPhone's first run (which included a retry sweep) and none in the laptop run, against 281 live rows. So at most 1 row in 281 on this account falls in these shapes; which shape it was is not inspected. The decision (accept the cost in writing, or make the shape byte-stable) waits for S3 and A15.


## OI-425 — W3 consequence: on a fresh device sweep-only pushes wait until the first launch at least 24 h after the first one (unbounded for an inactive user): Health Connect imports, plan_json, profile / progress / preferences / coach pushes

- **Status**: OPEN
- **Blocked on**: blocked_on_user (consequence of W3, accepted under the quoted scope call; the mitigation decision needs the section 9 numbers)
- **Verified**: 2026-10-25, by reading `first_sweep_decision.dart`, `_postponeFirstSweep` and `shouldRunFullSweep`; the B-pass corrected the wording to 'until the first launch at least 24 h after the first one'.
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `sync-storm-first-sweep`

Filed by the sync-storm-first-sweep batch (A1 = W1 migrator fix, W2 save progress every 25 events, W3 postponed first sweep; diagnose `b9e4d7`, plan `docs/plans/2026-10-25-sync-storm-first-sweep.md`, ledger `docs/audit/sync-storm-first-sweep.closure.yaml`).

**What waits.** Anything ONLY the daily sweep pushes reaches the cloud at the first launch at least 24 h after the first one instead of at it: Health Connect imports (steps, weight, sleep), rows whose normal fan-out was rejected, `plan_json`, and the profile / progress / preferences / coach-interaction pushes. A private window closed within that day loses the on-device-only ones, and another device sees first-launch local changes later.

**Decide after section 9.** Whether any of them needs an immediate push (for example a one-row push of `plan_json` at the end of the restore), using the measured request counts.

**Done when.** Each listed push has a decision recorded: immediate, or accepted with the 24 h delay.

**Update 2026-10-25.** On Day 0 the laptop session sent 381 requests and then nothing: no sweep step ran, so the sweep-only pushes (Health Connect imports, `plan_json`, profile / progress / preferences / coach pushes) were not sent that day, as designed. S1 measures the day-plus-1 cost and is the input to the decision.


## OI-426 — The restore records its exercise fingerprints once after its loop: a process killed or reloaded mid-restore leaves restored rows without a fingerprint (they push once)

- **Status**: OPEN
- **Blocked on**: blocked_on_user (removed from A1 by plan review; outside the quoted scope call; founder to schedule)
- **Verified**: 2026-10-25, by reading `_restoreExerciseLogs` (one `recordConfirmedAll` after the write loop).
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `sync-storm-first-sweep`

Filed by the sync-storm-first-sweep batch (A1 = W1 migrator fix, W2 save progress every 25 events, W3 postponed first sweep; diagnose `b9e4d7`, plan `docs/plans/2026-10-25-sync-storm-first-sweep.md`, ledger `docs/audit/sync-storm-first-sweep.closure.yaml`).

**Scope.** Founder scope call, 2026-10-25 (AskUserQuestion answer "Smallest piece first (Recommended)"): A1 = the migrator fix + save progress every ~25 rows + skip the first full sweep on a fresh device; this item is outside it.

**Evidence.** `_restoreExerciseLogs` calls `SyncSkipIndex.recordConfirmedAll` once after its write loop (L1a-3). A tab reloaded or a process killed mid-restore leaves the already-written rows with no fingerprint, so each pushes once. v3 of the A1 plan had chunked recording (W2b) and plan review removed it: weak benefit, no clean test seam.

**Input.** The section 9 reload-mid-restore count (how many exercise rows push after one reload mid-restore).

**Done when.** The count is recorded and either chunked recording lands with a deterministic seam or the cost is accepted in writing.

## OI-427 — The Clean Eater badge (BadgeId.nutritionWeek) has a profile tile but no unlock rule, so it can never be earned

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-10-25 - by reading and a diff of two lists: `lib/core/services/badge_service.dart` has 13 `tryUnlock(BadgeId.<id>, ...)` rules and `BadgeId` has 14 values; the only value with no rule is `nutritionWeek` (`git grep -n nutritionWeek -- lib test supabase` finds only `lib/shared/models/achievement_badge.dart:11` (the enum value) and `:45` (the profile tile, "Clean Eater", description "Log meals every day for a week")). No test, provider or Edge Function mentions it.
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `drop-beat-my-coach`

**The defect.** The Profile badge grid shows a "Clean Eater" tile that promises a reward for logging meals every day for a week, and nothing can ever unlock it: `checkAll()` computes seven inputs for `checkAndUnlock` and none of them is about food logging. It is the same defect class as `challengeWon` ("Coach Slayer"), which OI-395's removal took out in the same batch; that one was found because its only caller passed the literal `hasBeatCoach: false`, this one has no caller at all, so the unlock-rule count (13) is the only thing that shows it. `beat_my_coach_removed_test.dart` (d) pins the enum against the list, not against the unlock rules, so it cannot see this class.

**Impact.** Testing phase: a locked tile that stays locked, and a Profile total (14) that includes a badge nobody can earn. Before the store launch it is a promise the app cannot keep.

**Fix shape.** Either give the tile its rule (the description already defines it: a meal logged on each of 7 consecutive IST days; read it through the nutrition repository with the IST date helper, not from a widget, and decide whether a food log or a saved meal counts), or remove the tile and the enum value the way `challengeWon` was removed. Whichever is chosen, add the invariant that was missing: a contract test that every `BadgeId` value has exactly one `tryUnlock(BadgeId.<id>, ...)` rule in `badge_service.dart`, so the next never-earnable badge fails a test instead of shipping.

**Done when.** The invariant test exists and is green, and (if the rule is built) a behavioural test earns the badge after 7 consecutive IST days of logs and does not earn it after 6 or after a gap.


## OI-428 — ai-proxy scan_meal, cart_auditor and food_text_analysis are re-sent after a gateway 502/503/504 and spend a free-tier unit per send (OI-414 census)

- **Status**: OPEN
- **Blocked on**: none (the founder decided 2026-12-06, see Founder decision)
- **Verified**: 2026-10-25 - by reading (OI-414 census, self-attested): `lib/features/nutrition/providers/nutrition_provider.dart` calls `ai-proxy` for `food_text_analysis` (`:734`, with `retryOn500: true`), `scan_meal` (`:1400`) and `cart_auditor` (`:1511`) through `SupabaseService.callFunction`, which sends a 502/503/504 again after 2 s, 6 s and 12 s; `supabase/functions/ai-proxy/index.ts:385-393` de-duplicates a food-text send only against a `model_used='pending'` row created in the last 60 s, so a re-send after the first one finished is a second insert and a second trigger-counted unit; `supabase/functions/_shared/ai_limits.ts` has scan_meal and cart_auditor on ONE shared budget (free 4 per IST day, PRO 20). NOT observed live: a gateway 502/503/504 after the handler ran (the 30-day `client_errors` read shows `ai-proxy` 502 x9, one user, 2026-10-02, all recovered by the re-send).
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `oi414-promo-no-gateway-retry`
- **Progress (2026-12-06 evening)**: client half, resolver, migration 204 (APPLIED LIVE 2026-12-06, cloud version 20261206165956) and the `ai-proxy` wiring are built on branch `oi-428-gateway-retry` (diagnose `5b1e0a`, bug class 2.193); PR 457 CI-green; `ai-proxy` DEPLOYED as v135 on 2026-12-06; `ENABLE_REQUEST_REPLAY=true` set and PROVEN LIVE the same night (diagnose 5b1e0a tier 12: a re-sent id spends no unit and returns the first bytes; scan and cart not proven live). NOT delivered yet: the merge, the APK (the client half), a device check of a real gateway failure. Follow-ups: OI-633, OI-634, OI-635, OI-636, OI-637. Delivered promise when live: at most one unit per tap with replay on, not the literal sentence below.
- **Founder decision (2026-12-06)**: a request that failed at the gateway (502/503/504) does not use up a daily unit; the retry is sent once and only a send that returned a result counts. Applies to `food_text_analysis`, `scan_meal`, `cart_auditor` and the custom food sheet's estimate. Next: plan with the x2 review (EF + client), then the deploy needs its own go.

**Second `food_text_analysis` client call site (2026-12-04, programme step 6c; the AI tab's mic feeds `analyse`, it is not a site):** the custom food sheet's "Estimate with AI" (`lib/features/nutrition/services/custom_food_estimator.dart`) makes the same call with `retryOn500: true` and without `spendsQuotaPerCall`, like the AI tab; whatever is decided for `food_text_analysis` applies to it too (a one-tap action, a failed estimate shows an inline notice and the next tap is the retry).

**The defect.** The OI-414 fix gives a call an opt-out of the gateway re-send (`spendsQuotaPerCall: true` on `callFunction`). Three `ai-proxy` request types spend a free-tier unit per send through the insert-first trigger and do not use it: `food_text_analysis` (free 10 per day, PRO 200), `scan_meal` and `cart_auditor` (one shared budget, free 4 per day, PRO 20). If the gateway answers 502/503/504 after the handler ran, each re-send spends another unit: one tap can spend up to four, i.e. a free user's whole daily scan budget.

**Why this was not folded into OI-414 (the exact question).** These calls ARE the reason the re-send exists: `ai-proxy` cold starts (c01d57). Opting them out removes the automatic recovery from a cold-start 502/503/504 and trades it for "tap again". That is a product trade-off, not a defect with one answer, so the founder chose (2026-10-25, "Promo + day-swap (Recommended)") to fix promo and day swap now and file this one.

**Options.** (A) pass `spendsQuotaPerCall: true` at all three call sites: a gateway error shows the existing error state and the next tap is the retry; `retryOn500: true` on the food-text call is independent and stays. (B) flag only `scan_meal` and `cart_auditor` (the 4-per-day free budget is the one a single tap can empty) and leave food text, whose placeholder dedupe already absorbs the fast re-send. (C) leave as is. (D) a server-side idempotency key (a request id the function de-duplicates): no recovery lost, but an `ai-proxy` change and deploy.

**Done when.** The founder picks A, B, C or D. For A/B: a behavioural test per flagged call site that a 502 is sent once (the loop and the forwarding are already pinned by `edge_function_cold_start_retry_behavioral_test.dart` and `call_function_spends_quota_per_call_behavioral_test.dart`; each call site owes the source pin pattern of `spends_quota_per_call_source_pins_test.dart`), and the `supabase/functions/CLAUDE.md` rows 143-144 name the rule.

## OI-429 — ai-media-proxy photo and media calls, and the web fallback loop _retryHttpColdStart, are re-sent after a gateway error and spend a unit per send (OI-414 census)

- **Status**: OPEN
- **Blocked on**: the founder's decision on the question below (OI-414 closure ledger: `blocked_on_user`).
- **Verified**: 2026-10-25 - by reading (OI-414 census, self-attested): `lib/core/services/ai_service.dart:676` sends `ai-media-proxy` through `callFunction`; the web direct-HTTP fallback `_retryHttpColdStart` (`:588`, used at `:511` and `:750`) has its OWN 502/503/504 loop that `callFunction`'s flag cannot reach; `supabase/functions/ai-media-proxy/index.ts:816-835` states the cost in a comment (a Gemini timeout/5xx after a successful consume spends a unit; the client retries a 502 up to 3 times, so one photo during an outage can spend up to 4; no decrement RPC; "a daily unit is cheap, the outage rare"). Caps: PRO 10 images / 5 videos per IST day, free 5 lifetime image analyses (`_shared/ai_limits.ts`).
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `oi414-promo-no-gateway-retry`

**The defect.** `ai-media-proxy` spends a unit per send (PRO daily caps consume-first, after the media fetch; the free lifetime meter consume-after). A gateway 502/503/504 that arrives after the handler ran is re-sent by the wrapper and spends another unit. The function's own comment accepts this for its OWN 502.

**What makes it a decision, not a one-line fix.** (1) The call also carries a storage-race 400 retry (CDN propagation after an upload) that must stay: `spendsQuotaPerCall` leaves it alone, but a test must keep proving that. (2) On the web the call can take a second path, `_retryHttpColdStart`, which would keep re-sending after the flagged `callFunction` path was fixed; it needs the same rule or the fix is half-true. (3) Opting out removes cold-start recovery for a photo upload, which is a user-visible regression for a PRO feature. A free user's 5 lifetime analyses are the scarcest unit.

**Options.** (A) flag the `callFunction` site and give `_retryHttpColdStart` the same switch; (B) flag only for free users (the lifetime meter is the scarce one); (C) leave as is, as the function's comment decided; (D) a server idempotency key.

**Done when.** The founder picks an option. For A/B: a behavioural test that the web loop honours the switch, a test that the storage-race 400 is still re-sent, and the source pin for the call site.

## OI-430 — ai-proxy prediction card: 3 per day, never refunded, re-sent after a gateway error; decide cold-start recovery versus units lost (OI-414 census)

- **Status**: OPEN
- **Blocked on**: the founder's call: cold-start recovery versus units lost (OI-414 closure ledger: `blocked_on_user`). The client change is one argument and needs no Edge Function change.
- **Verified**: 2026-10-25 - by reading (OI-414 census, self-attested): `lib/core/services/ai_service.dart:423` `AiService.predict` sends `ai-proxy` with `type: 'prediction'` through `callFunction` (no `retryOn500`); `supabase/functions/_shared/prediction_handler.ts` consumes one unit of `prediction_daily` (3 per user per day) BEFORE Gemini and never refunds it; its header comment argues the handler's own failures answer 500, which the wrapper does not re-send, and that gateway cold starts fail BEFORE the handler so never consume. That does not cover a gateway error AFTER the handler ran.
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `oi414-promo-no-gateway-retry`

**The defect.** With a cap of 3 per day and no refund, four sends from one tap (initial plus re-sends at 2 s, 6 s and 12 s) can spend the whole day's budget when the gateway answers 502/503/504 after the handler ran. The handler's comment is right about its own 500s and about cold starts; the gap is the gateway error that comes after a completed handler.

**Mitigations already there.** Automatic refreshes get ONE attempt per IST day (`PredictionAttemptGate`), so the cost is paid mostly on a manual refresh; a 429 with `code: RATE_LIMITED` reads as the daily limit.

**The question for the founder.** Pass `spendsQuotaPerCall: true` in `AiService.predict`: a cold-start gateway error then shows the prediction card's error state with no automatic retry (the card already allows one attempt per day automatically, so the recovery being lost is small) and the day's 3 units can no longer be spent by one tap. Or leave it: rare, and a cold start is then absorbed. Recommendation: flag it.

**Done when.** The founder decides; if yes, the one-argument change plus a source pin and a mutation, and the `supabase/functions/CLAUDE.md` prediction paragraph names the rule.

## OI-431 — delete-account: a re-send after a gateway error meets a 401 because the account is already gone, which hides the first success (OI-414 census)

- **Status**: OPEN
- **Blocked on**: the Edge Function deploy go (CLAUDE.md 4.3) and the choice below; the code and tests are agent work (OI-414 closure ledger: `blocked_on_user`).
- **Verified**: 2026-10-25 - by reading (OI-414 census, self-attested): `lib/features/profile/screens/delete_account_screen.dart:81` sends `delete-account` through `callFunction`; `supabase/functions/delete-account/index.ts:134-140` answers 401 `unauthenticated` when `getUser(token)` fails, and `:373` deletes the auth user, so a re-send after the first send already deleted the account meets that 401; `:151-187` meters the call (`delete_account`, hourly bucket) and fails OPEN. NOT observed live; the first-send-succeeded-then-gateway-error ordering cannot be forced from a device.
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `oi414-promo-no-gateway-retry`

**The defect.** If the gateway answers 502/503/504 after `delete-account` finished (account and data gone), the wrapper sends the call again. The token no longer belongs to a user, so the second send gets a 401, and the screen reports "Couldn't delete account" for an erasure that has in fact completed (DPDP section 17 flow). The user may retry or contact support about a deletion that happened.

**Fix shape.** On the client: pass `spendsQuotaPerCall: true` (or a dedicated switch) so the call is sent once, and on a gateway error confirm the outcome by asking the auth server whether the session is still valid (a user-not-found or 401 from `getUser` means the account is gone: treat as success and sign out). On the server alternatively: answer a 401 caused by a deleted user with the success body (needs care: it must not turn into an unauthenticated oracle).

**Done when.** A behavioural test that a gateway error followed by a "no such user" answer ends in the signed-out success state, and one that a gateway error with a still-valid session shows the error state; the Edge Function change (if chosen) is deployed with the founder's go and boot-verified.

## OI-432 — weekly-report: a re-send after a gateway error meets 403 NOT_PRO or spends after generation, so a free user's only report becomes a paywall (OI-414 census)

- **Status**: OPEN
- **Blocked on**: the Edge Function deploy go (CLAUDE.md 4.3) and the choice below; the code and tests are agent work (OI-414 closure ledger: `blocked_on_user`).
- **Verified**: 2026-10-25 - by reading (OI-414 census, self-attested): `lib/features/profile/screens/reports_screen.dart:165` sends `weekly-report` through `callFunction` under `WeeklyReportCallGate.callTimeout`; `supabase/functions/weekly-report/index.ts:155-168` answers 403 `NOT_PRO` when a free user already has `used >= 1` on `weekly_report_free`; the free unit is consumed AFTER the report is generated and inserted (`:722-735`, a deliberate under-count). NOT observed live; NOT established: whether the screen can show the already-stored report after the 403.
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `oi414-promo-no-gateway-retry`

**The defect.** A free user has ONE lifetime report. If the gateway answers 502/503/504 after the handler generated and stored it and consumed the unit, the wrapper re-sends; the second send finds `used = 1`, answers 403 `NOT_PRO`, and the screen shows the paywall instead of the report the user just paid a unit for. A PRO user's re-send regenerates the thinking-on Gemini report (cost, a second stored row).

**Fix shape.** Send the call once (`spendsQuotaPerCall: true`) and, on a gateway error, reload the stored report (the row exists because the insert is first) before showing an error; or make the function return the existing report for a repeated call within a short window. Decide whether a 403 from a re-send should ever be shown as the paywall.

**Done when.** A behavioural test of the screen's gateway-error path (the stored report is shown, or the error state with a retry that does not paywall), and the chosen server change deployed with the founder's go.

## OI-433 — assess-body-composition: its own 502s are re-run by callFunction (Gemini up to 4 times per tap) and a lost success makes every replay a 429 for 30 days (OI-414 census)

- **Status**: OPEN
- **Blocked on**: the Edge Function deploy go (CLAUDE.md 4.3) and the choice of what to store (OI-414 closure ledger: `blocked_on_user`).
- **Verified**: 2026-10-25 - by reading (OI-414 census, self-attested; the line numbers re-read): `supabase/functions/assess-body-composition/index.ts:105-115` answers 429 `rate_limited` for 30 days after `coachingNotes.last_bf_assessed_at`; its own failures answer 502 (`:185` AI assessment failed, `:196` unparseable, `:219` unrealistic values); the timestamp is written only AFTER validation (`:223-228`) and the response body is never stored; the caller is `lib/shared/repositories/user_repository.dart:1426` through `callFunction`.
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `oi414-promo-no-gateway-retry`

**Two facets.**

1. **Its own 502s are re-run.** A failed or unparseable Gemini answer, or unrealistic values, is returned as 502 BEFORE the timestamp is written, so `callFunction` sends the photo again after 2 s, 6 s and 12 s: up to four Gemini vision calls per tap (cost, no quota unit). This is the class c7e3b1 H1 fixed for the order endpoint by answering 500, which the wrapper does not re-send.
2. **A lost success locks the user out for 30 days.** If the gateway answers 502/503/504 after the handler stamped `last_bf_assessed_at` and returned the result, the re-send gets the 429, and because only the timestamp (never the result) is stored the user has neither the assessment nor a way to repeat it for 30 days.

**Fix shape.** (1) Answer 500 for the function's own failures. (2) Either store the result with the stamp and return it for a repeat within the window, or stamp only after the client confirmed, or send the call once and say so on a gateway error. A 30-day lock needs the stored-result option.

**Done when.** A Deno test that the three failure shapes answer 500 and that a repeat inside the window returns the stored result; the deploy with the founder's go and a boot check.

## OI-434 — paywall _validatePromoCode has no mounted check after its awaits (found by the OI-414 B-pass, pre-existing)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-10-25 - by reading, found by the OI-414 B-pass (pre-existing, not caused by that change): `lib/shared/widgets/paywall_sheet.dart` `_validatePromoCode` (`:200-250`) calls `setState` after `await SupabaseService.instance.callFunction(...)` in the success path and in the `catch`, with no `if (!mounted) return;`.
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `oi414-promo-no-gateway-retry`

**The defect.** If the user dismisses the paywall sheet while the promo check is in flight, the call returns to a disposed `State` and `setState` runs on it (a Flutter assertion in debug builds, a state change on a defunct element in release).

**Impact.** Low. After OI-414 the wait is one attempt (it used to be up to four with 2 s, 6 s and 12 s waits), which shortens the window; it does not close it.

**Fix shape.** `if (!mounted) return;` after the await and at the top of the `catch`; look at the other awaits in the same file in the same pass.

**Done when.** A widget test that dismisses the sheet while a delayed `validate-promo` answer is pending and sees no exception; mutate the guard and watch it go red.


## OI-437 — Batch C1 held rows: release protocol and owners (13 token, 4 name_collision, 53 low_confidence, 9 picture) and 529 shipped rows that no picture check covers

- **Status**: OPEN
- **Blocked on**: the founder, for two of the four classes (GIF review of the 53 low-confidence and the 9 picture holds); upstream for the other two (the 13 token holds wait for Batch D tokens, the 4 name-collision holds for Batch C2). `reopen_when`: Batch D tokens shipped, Batch C2 merged, or the founder's review is done. The picture check of the 529 shipped rows is also tracked in OI-443 (appended 2026-10-28; the founder parked it until after Batch M2).
- **Note (2026-11-28)**: held picks G1615 (Hammer Grip Preacher Curl, machines) and G1349 (Reverse T-Bar Row, machines) are near-neighbours of the new G0592 Machine Preacher Curl and of E027 T-Bar Row (now machines); compare before releasing either.
- **Note (2026-11-26)**: held source row G0108 (Barbell Standing Leg Calf Raise) maps gif 0108, which E051 now uses; releasing G0108 would add a duplicate of E051 with a shared animation, so merge or keep it held.
- **Verified**: 2026-10-26 - by counting `scripts/data/library_batch_c_source.json` `_meta.derived` and the rows: 708 source rows, 79 held (13 token, 4 name_collision, 53 low_confidence, 9 picture), 629 shipped. The 9 picture holds are G0016 G0555 G0730 G0870 G1352 G1708 G1772 G3221 G3672. The 4 name collisions are G1368 G1489 G2567 G0474. Among the 629 shipped rows, 529 have neither a `picture_checked` nor an `identity_checked` record (130 of them with a doubting word in their source note, by the criterion regex in `_meta.criterion.doubt`); 100 shipped rows were read against their picture or identity (the B-pass added G1432, which showed the same weight-stack machine as G1431 and shipped the wrong equipment). **Reconciled 2026-10-27 (Batch M1, by recounting the source file and the library):** the unrecorded shipped rows are 529, of which 522 have a Wardroom animation and 7 are N rows with none (N01 N02 N03 N04 N05 N07 N08); 130 of the 529 carry a doubting word, 129 of them among the 522 (the 130th is N02). The "530" and "130 / 129" figures elsewhere in this entry are the same quantities counted twice; use 529 and 522.
- **Identified**: 2026-10-26 · filed via mint_oi.sh from branch `library-batch-c`

**What.** Batch C1 ships 629 of the 708 converted rows. The other 79 stay in `scripts/data/library_batch_c_source.json` with a `hold` entry, and the importer skips them. Four classes, four owners: **token** (13, Batch D: the row needs an equipment or tag token that does not exist yet), **name_collision** (4, Batch C2: the row shares a name with a row C2 removes), **low_confidence** (53, the founder's GIF review: the sheet marked the row low-confidence), **picture** (9, the founder: the picture and the row disagree and the fix is not decidable from the name). The shipped residual is separate and has no hold: 529 shipped rows (522 of them with an animation) were never compared with their picture, because the triage criterion only selected 122 reads (100 picture, 22 identity; 126 records exist, the extra four being three equipment-audit reads and the B-pass G1432); a wrong cue or a wrong body part on one of them reaches users.

**Release protocol (the source file is the thing you edit, never the JSON library).** (1) Delete the row's `hold` entry, or for a picture hold add the `picture_checked` record (`seen`, `action`) or flip each `hold` action. (2) `node scripts/library_batch_c_scope.js --write`, then `--check`. (3) `node scripts/build_library_injury_additions_v15.js` (appends the table row of a released id; a row with no tag from any class waits for a founder tag decision). (4) `node scripts/add_library_batch_c_v15.js`, then `--check`. (5) `test/contracts/library_batch_c_source_test.dart`, `library_batch_c_rows_contract_test.dart`, `library_batch_c_injury_coverage_test.dart`. (6) A released row is a library change, so it needs a new seed version and a new upsert-only migration (the C1 migration is immutable once applied). **(7) Media (Batch M1):** after the source edit and the importer run, follow the release recipe of `docs/operations/EXERCISE_MEDIA.md` (rebuild the provenance table with `build_library_media_v16.js --write`, upload the new object with `upload_exercise_media.js`, run the importer again so the row gets its three media keys); the CI legs of `test/contracts/library_media_table_test.dart` are red between those steps by design, and the PR merges only after the second importer run.

**Inputs for the picture check (Batch M1b), recorded by Batch M1:** composite frames with Pillow before tiling (key poses are partial alpha rectangles, not full canvases), with a guard that rejects any still smaller than the canvas and a delta-frame fixture; a node-only test of the sheet manifest order; sheet geometry (a 2-still 6-row sheet is 640 x 1920 px) and the two-still rule for the 93 of 924 files with 3 to 9 key poses; what `seen` holds for an `ok` row; the 104 recorded rows were chosen because they were suspicious, so controls bound reader quality and not the residual miss rate: "unchecked falls to 0" must become "estimated as X from sample Y"; `hold` on a shipped row = record + unmap + a board entry for C2 (the importer drops held rows, `is_active` is derived true, no Dart reader reads `is_active`, the seed prunes only `merged_ids`, OI-438); controls built from the 30 usable known-bad records (21 name or equipment edits plus 9 holds) shown with the FROZEN draft claim; a record test (every shipped row with a gif has a record or an `unreadable` entry); `ACTIONS` has no `remap` / `unreadable`; `remap` edits the media map and re-pins `inputs_sha256`, then rebuilds the table (R13 of the M1 plan); an identity-changing edit re-runs `build_library_injury_additions_v15.js` for the id and re-decides a hand-decided `judgement` row first-hand (123 of 629 are `judgement` rows); goldens, sweeps, scorecard, equipment-audit waivers and the pinned counts 914 / 629 / 285 / 156 / 758 in five test files move; a tuple-content re-seed needs the generator's `BATCH` and rollback text edited (R6 (b) of the M1 plan already guards it).

**Done when.** Each class is released or kept on a stated reason, and the 529 unchecked shipped rows have been compared with their picture by the founder or by a first-hand image read in a session that can actually see images (a read that returns "media removed" is not a viewing). Blast radius: `feature` for each release (a data change behind the seed bump).

## OI-439 — A browser tab frozen during the restore (iPhone Safari app switch) fires the 45 s restore ceilings on wake: Sync paused appears and an owed retry sweep re-sends the non-workout domains

- **Status**: OPEN
- **Blocked on**: blocked_on_user (found while running the A1 device check on 2026-10-25; outside the quoted scope call; founder to schedule)
- **Verified**: 2026-10-25, live: the gateway log and `client_errors` of the founder's iPhone Safari runs (rows listed in the body); the mechanism is inferred from the code cited below and not reproduced.
- **Identified**: 2026-10-26 · filed via mint_oi.sh from branch `sync-storm-checks`

Found by the sync-storm-first-sweep batch while measuring its Day-0 web check (ledger `docs/audit/sync-storm-first-sweep.closure.yaml`, OI-348 section S).

**Evidence (2026-10-25, web 1.0.0+48 = `d1292a79`, iPhone Safari private tab, account `d7a67a37`).** Two freezes while the founder left Safari to read the chat. (1) After the 18:36 sign-in: `realtime_stream_weight_logs` channelError (WebSocket connection failed) at 18:37:32, then `restore_sync_scheduled_workouts` `TimeoutException after 0:00:45` at 18:37:44, then a retry sweep at about 18:38:55 to 18:39:13 (`restore_op_done` rows `sync_steps`, `sync_readiness`, `sync_weight`, `sync_water`, `sync_scheduled_workouts`, `sync_water_logs`, `sync_coach_interactions`) that upserted water 23, weight 20, readiness 19, steps 19 and coach 7 rows. (2) No requests at all from 19:07:38 to 19:50 IST, then `TimeoutException after 0:00:45` on `restore_sync_scheduled_workouts`, `restore_sync_schedule_completions` and `restore_sync_workout_logs` at 19:50:24 to 19:50:28. The uninterrupted laptop run (Chrome, 21:40 IST) produced none of these.

**Mechanism (inferred, not reproduced).** `SyncService.applyRestoreCeiling` (`lib/core/services/sync_service.dart:2860`) is `task.timeout(restoreOpTimeout)` with `restoreOpTimeout` = 45 s (`:2833`), a wall-clock timer. `_safeRestoreOp` (`:2899`) reports the `TimeoutException` through `_reportSyncFailure`, and `SyncRetryController.noteFailure` (`lib/core/services/sync_retry_controller.dart:222`) accepts it (outage-shaped, a `restore_sync_` push op), which raises the banner and sets `sync_sweep_owed`, so the next pass runs the retry sweep. A frozen tab's timers fire on wake, so the ceiling trips although the network was fine.

**Impact.** A web user on a phone who leaves the browser within about a minute of signing in sees "Sync paused" and pays the retry sweep (about 90 extra upserts in the 18:36 run). Testing phase: web testers only; the Android app is not a browser tab.

**Fix shape to evaluate.** Do not report a ceiling that fired across a page-visibility gap (note the hidden time with `visibilitychange` and skip the failure report when the tab was hidden for part of the window), or restart the ceiling on resume. Test it under `fakeAsync`. Keep the 45 s wedge protection for a visible tab (diagnose `b7e4c1`, `restore_op_timeout_behavioral_test.dart`).

**Done when.** A test shows a ceiling that fires after a hidden interval is not reported as an outage failure while a visible-tab wedge still is, and an iPhone Safari run that switches apps mid-restore shows no banner and no retry sweep.

## OI-440 — Batch M2: deliver the exercise animations in the app (private-bucket reads, device cache, web path, Wi-Fi prefetch budget, per-account cap)

- **Status**: OPEN
- **Blocked on**: M1 is merged and its bucket verified (2026-10-28). M2a (on-demand delivery, the still tiles, the animated sheet) is merged (PR #184, `fc7e91ff`, 2026-10-31, from branch `library-batch-m2`; plan `docs/plans/2026-10-28-library-batch-m2-app-delivery.md`; closure ledger `docs/audit/library-batch-m2.closure.yaml`). Its phone and web observations (S1, S2, S3, S3b, S4, S6, S8 of `docs/audit/library-m2-spike-findings.md`) are owed in a post-merge device and web check and need a QA login and a phone. **2026-11-02 update:** the web half is observed (see Verified); the phone half is still owed. **2026-11-03 (M2b Part A):** the focused active-workout card now shows a header tile that loops its animation, so focusing a card FETCHES its file (up to about 1 MB on mobile data, every focus change, whether or not it autoplays). The phone check also owes: `0551` and `3214` loop on a low-end phone without a memory kill, INCLUDING with the plate sheet open over the frozen tile (a second decode); if not, `kHeaderTileAutoplay = false` stops the loop, not the fetch. **2026-10-31 split:** after four plan-review rounds (22, 12, 7 and 8 distinct P1) the Wi-Fi bulk prefetch (spec calls C6, C13, C20 and the plan-window pin) was split out under section 4.12.1 as batch M2c, drafted in `docs/plans/2026-10-31-library-batch-m2c-wifi-prefetch-DRAFT.md`. M2a is merged (above), so the M2c draft is next: it becomes a plan and gets its own two reviews. Until M2c ships nothing downloads in bulk, which is the cost control (OI-444 stays a launch gate).
- **Verified**: 2026-10-27 - by reading `docs/plans/2026-10-27-library-batch-m1-media-data.md` (R7, R14, F17) and checking that `test/contracts/delete_account_purges_all_user_buckets_test.dart` (message at `:181`) and `supabase/functions/_shared/user_owned_buckets.ts` exist and that `grep -rn signInAnonymously lib supabase/functions` finds nothing. Not observed in the app: nothing in `lib/` reads the three media keys until this entry is done. 2026-10-31 - by reading `docs/plans/2026-10-31-library-batch-m2c-wifi-prefetch-DRAFT.md` and the M2a plan r5 status line (the split and its reason); the M2c draft is unreviewed. 2026-10-31 (M2a built) - by the tests of Tasks 2 to 7 and 9 on branch `library-batch-m2` (`test/contracts/exercise_media_*_test.dart`, `exercise_animation_view_test.dart`, `exercise_media_fallback_chain_test.dart`), each new protection mutated once (the mutation evidence is in the closure ledger), and by S7 of `docs/audit/library-m2-spike-findings.md` (924 files, RIFF sizes consistent, loop count 0 on all). NOT observed: the animation playing on a phone or in Chrome, a real user token's read, web CORS, the memory of the 48-frame file `3214` and of `0551-kettlebell-squat-style-turkish-get-up` (E141, 54 frames, 999,800 bytes, added by the OI-443 release of 2026-11-01), web persistence across a reload. The post-merge check for the OI-443 rows is: on the web with a real account, Face Pull, Barbell Curl and Barbell Bench Press show the still on the tile and the animation in the sheet with no START/END; on a low-end phone, `0551` next to `3214`. 2026-11-02 (the web half of that check) - by the founder's report in chat, after the OI-443 release `6f7e8f82` was merged and its web deploy built: in the web app, signed in as his own profile, the sheet animates, for the exercises he opened among Dumbbell Alternate Bicep Curl, Face Pull, Barbell Curl and Barbell Bench Press (which ones was not recorded) and for the 137 newly mapped rows. This is his report in his words; the author saw no screenshot and read no console. The animation files exist only in the private bucket, so a browser fetch of them with his token worked, which the author infers from that report and has not probed separately (a real user token's read, web CORS). Still NOT observed: the animation on a phone, the memory of `3214` and of `0551`, web persistence across a reload, whether the tile shows the still, and whether the sheet shows no START/END.
- **Identified**: 2026-10-27 · filed via mint_oi.sh from branch `library-batch-m`

**What.** M1 puts the data and the storage in place: library v16 rows carry `media_slug`, `media_version` and `media_source` (617 rows at M1; 754 since the OI-443 release of 2026-11-01), and the animations (616 at M1, 753 now) sit in the PRIVATE bucket `exercise-media` under the object name `<media_slug>_v<media_version>.webp`. As of M2a (branch `library-batch-m2`, 2026-10-31) the app reads it on demand; the Wi-Fi bulk prefetch is M2c. M2 builds the reader: a resolver from a library row to its object name with the fallback chain animation, plate, monogram; the 192 px thumbnails bundled with the app (the table records the sha and size of the 753 mapped ones: 3,785,288 bytes, 3.8 MB, which were the 616 and 3,102,690 bytes of M1; the 924 in the founder's folder measure 4,606,034 bytes, 4.6 MB, measured on the folder 2026-10-27 and not recorded in the table); an animated sheet; a copy of each file on the device under its object name; the web path; a kill switch; and a Wi-Fi prefetch budget (one full-library download is 310.03 MB of uncached egress, 253.55 MB at M1, so the budget is the cost control, OI-444).

**The access design M2 inherits.** The founder's rule is that only a person who has installed the app and logged in reaches the files. The bucket is private and has ONE read policy, `exercise_media_authenticated_read` (SELECT, TO authenticated, this bucket, not an anonymous sign-in). The app reads with the user's JWT or with signed URLs (`createSignedUrls` batches client-side). A per-account cap needs something COUNTABLE, and direct reads with a user's JWT are not, so M2 chooses between (1) short-lived signed links issued by an Edge Function that counts LINKS issued per account and day (a signed link is a bearer token: whoever holds it can fetch until it expires, so the cap bounds bytes only with a short lifetime and a bounded batch per call), after which M2 drops `exercise_media_authenticated_read`; and (2) an uncapped logged-in reader. **Chosen for M2a: (2), access design A** (any logged-in, non-anonymous account reads the authenticated route directly through one Dio client; the app has no per-account cap, so OI-444 and OI-445 stay launch gates). The first read of a real object with a real user JWT through the Storage API happens only in M2 (every M1 read uses the service key or a service-signed link); objects-only policies on private buckets work in the repo's precedents (`supabase/migrations/070_coach_media_bucket_and_caps.sql:64`, `lib/features/ai_coach/repositories/coach_media_repository.dart:177`), so the risk is low, not nil.

**A trap.** A `lib/` file that names the bucket through `storage.from` trips `test/contracts/delete_account_purges_all_user_buckets_test.dart` until `supabase/functions/_shared/user_owned_buckets.ts` gets the documented "holds no user-owned objects" treatment (the message at `:181` of that test), or the app reads the bucket without `storage.from`. M2a took the second way and a source-grep test pins it (`test/contracts/exercise_media_reads_without_storage_from_test.dart`).

**Observed at the M1 upload (2026-10-27, live; details in `docs/operations/EXERCISE_MEDIA.md` section 8).** The 616 animations are in the bucket and `--verify` matched all 616. Three things M2 must design around: (1) a signed link answers 200 with `ETag` and `Expires` (the link's own expiry) and NO `Cache-Control`, whichever form the object was uploaded with, so the client caches by object name on the device (the name carries the version, `_v<n>`, so a name never changes content); (2) a forbidden read and an absent object both answer HTTP 400 on the authenticated route (a request with only the public anon key got body `statusCode "404"`, `Object not found`; a HEAD of an absent object got 400 too), so status alone does not tell "no such file" from "not allowed" and a refused read of a mapped row is retry-later, never "this row has no animation"; (3) the batch signing endpoint was not exercised (M1 signs per name), so M2 tests `createSignedUrls` itself. Only three files were opened in a browser; nothing has been decoded on a device.

**Done when.** A signed-in user sees the animation for a mapped row on the device and on the web, a signed-out visitor and an anonymous session do not, and the fallback chain is covered for a row with no media (M2a: tested; the phone and web observation is owed, see Blocked on). The per-account cap was decided as NONE (access design A, above); the egress controls until M2c are on-demand-only delivery, the `exercise_media_session_over_budget` event and OI-444's usage alert. The Wi-Fi bulk prefetch and its budget are M2c. Blast radius: `platform` for M2a (the delivery class reads private storage with the user's token, and the batch edits `pubspec.yaml` and `hive_service.dart`, both platform in `docs/blast_radius.yaml`).

## OI-441 — Batch M1c: intake tool for new exercise animations (x owner slug form, same-slug replacement, media versioning), blocked on the 40 core animations and a replacement candidate

- **Status**: OPEN
- **Blocked on**: upstream: two blockers. (1) The 40 core animations do not exist yet (OI-442), so the intake tool has nothing to take in; (2) no same-slug replacement candidate exists, so the swap and versioning rule can only be tested on fixtures. `reopen_when`: the first of the new animation files exists, or the founder supplies a replacement for a shipped animation.
- **Verified**: 2026-10-27 - by reading `docs/plans/2026-10-27-library-batch-m1-media-data.md` (R1, R3, R11): M1 ships `versions` as a list of exactly one entry (`media_version` 1), the slug form `<4-digit gif number>-<kebab name>` only, and the builder refuses a changed file under an existing slug (objects are immutable). Not built: no intake script exists.
- **Identified**: 2026-10-27 · filed via mint_oi.sh from branch `library-batch-m`

**What.** Batch M1c adds the intake tool for animations that arrive after M1, the `x<owner>` slug form for a row with no gif number, the swap rule for a replacement under an existing slug, and media versioning. The design notes (R11 of the M1 plan, kept here so they survive the plan): the tool is manifest-driven (an `intake.json` of rows `{webp, thumb, row, name}`); the slug is `x<owner>-<kebab name>` for a row with no slug, and a replacement for a row that has one is a NEW `versions` entry of the SAME slug (object `<slug>_v2.webp`); validation is RIFF-only (walk the chunks with the pad byte, `RIFF size + 8 == length`, `VP8X` 720 x 720 with `ANIM`, the thumbnail a lossy `VP8 ` chunk at 192 x 192); the manifest file must lie under `--wardroom-dir` so `versions[].file` can record it; the builder compares each version's `file` with that version's sha; CI legs R10 (e) and (f) count gif-form rows only and gain an x-form leg (the id is a library row, the owner matches, the map has no `_gif`); the flow is intake `--apply`, upload, `--verify`, importer, seed bump, tests; and a composing test runs intake, table legs, upload and verify end to end. A later `media_version` change reaches an installed copy only if `_exerciseLibraryVersion` is bumped again (`lib/core/services/seed_service.dart`).

**Done when.** The tool, its tests (each protection mutated once) and `docs/operations/EXERCISE_MEDIA.md` are merged, one real animation went through intake, upload and verify, and a replacement under an existing slug was exercised on a real pair. Blast radius: `account` (the tool is a storage writer).

## OI-442 — Animations created outside the repository: the 40 core rows and six non-core N rows (N02 N03 N04 N05 N07 N08) have no Wardroom file

- **Status**: OPEN
- **Blocked on**: the founder: the animations are made outside the repository (the Wardroom pipeline). `reopen_when`: the files exist in the founder's folder `assets/exercise animations/forgetrainer_animations/gifs/wardroom customized gifs/`.
- **Verified**: 2026-10-27 - by counting the committed library with a script: 209 core rows (a non-empty `core_levels`), 132 of them without `media_slug` today: 126 old `E` rows (OI-443) and 6 new rows with no Wardroom file, N01 Bird Dog, N09 Clamshell, N10 Backpack Squat, N11 Backpack Romanian Deadlift, N12 Backpack Bent-Over Row, N13 Incline Pike Push Up. In `scripts/data/library_batch_c_media_map.json` the rows with no `_gif` are N01 N02 N03 N04 N05 N07 N08 N09 N10 N11 N12 N13; N06 is mapped and shares gif 3643 with G3643. The figure 40 is the design spec's (`docs/superpowers/specs/2026-10-21-exercise-library-comprehensive-design.md`, §3.1 and Q3); recomputed 2026-10-28 on the founder's 160 picks of OI-443: 209 core rows less 169 animated after the picks is 40 (34 old rows and the 6 N rows above), so the old-row picks of OI-443 are what the 126 old core rows wait on, and the 34 that stay without one are the real gap.
- **Identified**: 2026-10-27 · filed via mint_oi.sh from branch `library-batch-m`

**What.** Some library rows have no animation and none can be made from the repository: the core rows the spec counts as 40, and six non-core new rows (N02 Spanish Squat, N03 Tibialis Raise, N04 Couch Stretch, N05 90/90 Hip Switch, N07 Zottman Curl, N08 Hamstring Walkout). Until a file exists, those rows keep the plate or the monogram; the table and the bucket carry nothing for them.

**Done when.** Each of those rows has an animation in the founder's folder (and a 192 px thumbnail), or is recorded as staying without one on a stated reason; the files then go through the M1c intake (OI-441). The count 40 is reconciled with the library at that time. Blast radius: `feature` (data).

## OI-443 — Old-rows animations: 142 old rows carry an animation from the founder's picks and repicks; 7 pairs are held, and 529 shipped animations were never compared with their picture

- **Status**: OPEN
- **Blocked on**: 2026-12-05 (docs/plans/2026-12-05-media-codex-v32.md, library v32): 7 more old rows take a Codex animation (E132 9105 released from `held`, E090, E246, E270, E080, E181, E208), so 225 old rows carry media and NO pair is held; the Codex set now covers 104 of the 107 rows that had none (the founder left out E282, E263, E283; E282 and E283 are kept from every automatic pick). 2026-12-02 (docs/plans/2026-12-02-media-codex-95.md, library v31): 76 old rows took a Codex animation, among them six held pairs (E095 E121 E124 E152 E166 E214). 2026-11-28 (docs/plans/2026-11-28-media-two-new-two-retag.md): E027 (gif 0606) and E120 (gif 0856) are released into `entries` with a retag (E027 to machines, E120 to dumbbells), so 7 pairs stay held (E095 E121 E124 E132 E152 E166 E214) and 765 rows carry media. The held picks of E095 (0592) and E132 (0979) are now shown by the NEW rows G0592 Machine Preacher Curl and G0979 Band Pallof Press: releasing either held pair would put one picture on two exercises; the founder asked for new artwork for both. Earlier: 2026-11-26 (docs/plans/2026-11-26-media-three-adds.md): on the founder's "Yes, add the 3", E051 (gif 0108 instead of the held 0605), E109 (gif 0228, no earlier pick) and E264 (`table-row-clean`) are APPLIED through `repicks` (table, live upload 3 of 3 verified, library keys, stills, seed v29), so 9 pairs stay held (E027 E095 E120 E121 E124 E132 E152 E166 E214), `left_out` is empty, and the counts below (11 held, 754 rows, 106 plates) are history: today 761 rows carry media and 107 old rows also have a drawing. NOT observed: the three playing on a phone or in the app. Earlier entry, 2026-11-01: the 137 checked pairs are APPLIED (table, live upload, library keys, stills, seed v17; see Verified). What is left: (1) the founder, for the 11 held pairs E027 E051 E095 E120 E121 E124 E132 E146 E152 E166 E214 (gifs in `docs/audit/library-old-rows-media-input.json`, `held`), and for the picture check of the 529 (parked on 2026-10-28, to run after Batch M2); (2) SETTLED 2026-11-05: the 10 pairs on rows that Batch C2 slated for removal (E075 E101 E210 E243 E256 left in Batch C2a, E084 E111 E162 E169 E211 in Batch C2b; every one of the ten is removed, so none is added; the `removal_slated` bucket of the input file is empty; E146 is counted once, under the held pairs); the four twins G1368 G1489 G2567 G0474 carry their own animations, added by Batch C2b; (3) SETTLED 2026-11-06: E230 Standing Single Leg Curl (retag to bodyweight, cue and `pro_tip` rewrite, gif 0795, seed v20, migration 173) landed with Batch C2c (OI-474, closed; PR 226), so its pair is applied and the `retag_waits` bucket of the input file is empty. E264 Table Row keeps the founder's own file `table-row-clean.gif` and is not a Wardroom pair; (4) the founder, a copy call this release widened: the FORM & CUES door's label "VIEW PLATE" (`lib/features/train/screens/active_workout/coaching_content_panel.dart:141`) opens one animated picture, not a plate, for every row that has an animation (754 rows, 106 of them rows that used to open a real plate); rename it or keep it (no test pins the label). `reopen_when`: the founder decides the held pairs and the label; the picture check starts when the founder says so.
- **Verified**: 2026-10-28 - by reading the founder's tab 1 export (`C:\Users\upend\Downloads\gif-review tab 1 on 10-17.json`, exported 2026-10-17T11:37:22Z; a copy sits in the session scratchpad as `export_1017.json`) against `assets/data/exercise_library.json` (914 rows, 285 old) and the Wardroom folder (924 files in `thumbnails-192`, recounted 2026-10-31; this entry first said 923; 616 used by a library row): `use_gif_for_our_exercises` has 163 entries (E id, gif id, `replaces_existing_image: true`) and `marked_none_of_these` has 126. Of today's 285 old rows 160 have a pick (159 of those 160 gifs have a Wardroom file; 3 of the 163 picks name rows Batch A retired), 122 are marked none (40 of them carry a plate, 82 carry neither a plate nor an animation) and 3 are in neither list (160 + 122 + 3 = 285). 2 of the picked gifs are already used by a new row. Applying the picks takes the core rows with an animation from 77 to 169 of 209 (beginner 97 of 129, intermediate 125 of 138, advanced 92 of 98), leaving 40 (34 old rows plus the 6 N rows of OI-442), which is the spec's figure. In the 2026-10-22 pick simulation (`picks_after.json`: the old 285-row library, flag OFF, 19,560 picks) 66.8% of the picks fall on a picked row, 14.6% on a plate only and 18.6% on neither; it predates the new rows, so today's share is a little higher (not re-measured). 116 of the 160 picked rows also carry a plate today. By name alone, with no export: no old row shares a name with any new row; 56 old names equal an animation name that no library row uses, 4 more equal one used by another row (the earlier "60"), and 19 more are near-equal; the picks supersede these. `scripts/data/library_media_v16.json` still has `_meta.old_rows` null and no `E` id in `rows`; the importer test and R10 (f) in `test/contracts/library_media_table_test.dart` hold that state. **An earlier version of this entry said the export had not been received. That came from a search of the repository only; Downloads and the scratchpad were not searched, and it was wrong.** 2026-11-01 (137 pairs applied; the sentence above that says the table has `_meta.old_rows` null is superseded) - by building the table from the cumulative input `docs/audit/library-old-rows-media-input.json` (137 entries, `_meta.old_rows.entries` 137, sha256 recorded; table 754 rows, 753 files, 310,027,946 bytes, 56,477,126 of them new), by the live upload (`scripts/upload_exercise_media.js --only` 137 uploaded, 0 failed; `--verify --only` 137 of 137) and by the tests: `library_media_table_test.dart` (the partition rules P1 to P6, each mutated once), `exercise_stills_bundle_test.dart`, `library_seed_v16_upgrade_behavioral_test.dart`, the importer, plate-sheet and fallback-chain tests. Mutations run on the real files: seven edits of the input file each reddened the real-data test and the hash test (the partition ones also named their rule), the seed constant back to 16 reddened 3 seed tests, one deleted still reddened 3 stills tests, and E050's media keys removed from the library reddened the table-against-library test. Core rows with an animation went from 77 to 162 of 209; 106 of the 137 rows also carry a plate, which the animation now replaces on the tile and in the sheet (the plate returns with `disable_exercise_animations`). NOT observed: any of the 137 animations playing in a browser or on a phone (the check is OI-440's).
- **Identified**: 2026-10-27 · filed via mint_oi.sh from branch `library-batch-m`

**What.** Two parts. **(1) The mapping of the old rows.** The founder's tab 1 export (a review page that showed each old exercise with candidate animations) names a gif id for 160 of today's 285 old rows; the Wardroom file of a gif id carries the same number (`<gif>_<Name>_wardroom_720.webp`). The builder takes `node scripts/build_library_media_v16.js --old-rows <path> --write`, a path argument only (the export lives outside the tracked directories), with the schema `{"entries": [{"id": "E050", "gif": "0103", "equipment_checked": true}]}`; every entry needs `equipment_checked: true` and a `gif` that has a ledger entry. The tab 1 export is not in that schema, so a converted file is written from it only after the equipment check. A name says nothing about equipment, and the founder has corrected a barbell animation on a bodyweight row before (`feedback_mistake_gif_match_ignored_equipment.md`), so each of the 160 pairs is looked at against the row's `equipment_needed` and name (Batch M2, board task t03, 2026-10-28; the session can view images, checked on a thumbnail). The 1 pick with no Wardroom file and the 3 picks on retired rows are listed, not guessed. The builder records the export's sha256, the number of `E` rows it wrote and the number it dropped for a taken-down slug in `_meta.old_rows`; R10 (f) then requires the `E` rows to exist exactly when `_meta.old_rows` is not null. After the builder, follow the release recipe of `docs/operations/EXERCISE_MEDIA.md` (rebuild the table, upload the new objects, run the importer, tests, a library seed bump). A row may then carry both a plate and an animation (116 of the 160 do); the app's order is animation, plate, initials (OI-440). The 122 rows marked none keep their plate or initials until an animation exists (OI-442). **Equipment check result, 2026-10-28** (evidence: `docs/audit/library-old-rows-equipment-check.json`): of the 159 pairs looked at (not among them: the 3 picks on retired rows E225, E240 and E241, and E264 Table Row, whose pick is the founder's own file `table-row-clean.gif`), 141 match, 6 differ only by support kit and are applied (E018 E053 E098 E111 E162 E250: a bench or step, or a straight barbell for an EZ-bar), 9 show different equipment and 3 show a different exercise. E230 Standing Single Leg Curl was decided by the founder on 2026-10-17 (`equipment_retag_decided`: treat as bodyweight; the library still says cables), but the data step did NOT apply it (plan R1: the retag needs the 914-row cloud seed migration, the cue text still says "low cable", and the flag-OFF generator effect is unmeasured), so the pair waits for Batch C2, which retags it with its seed migration. **11 pairs are HELD; for each the founder decides: keep the drawing or initials, accept the picture and retag our equipment, or choose another animation.** E027 T-Bar Row (picture: a plate-loaded T-bar station; ours barbell), E051 Standing Calf Raise (a machine; ours barbell), E095 Preacher Curl (a machine; ours ez-bar and bench), E120 Svend Press (a weight plate; ours barbell; no plate token until Batch D), E121 Renegade Row (kettlebells; ours dumbbells), E124 Inverted Row (a barbell in a rack; ours suspension trainer), E132 Pallof Press (a band; ours cables), E214 Slow Walking (a treadmill; ours bodyweight), and three that show a different exercise: E146 Curtsy Lunge (a lunge with a twist, the file of E198), E152 Squat to Stand (a jump squat, the file of E193) and E166 Hamstring Stretch (Standing) (a lying stretch). A held row keeps today's plate or initials. A retag changes who is offered the exercise (the generator reads `equipment_needed`), so it is the founder's call per row. Six animation files are shared by two or three old rows (0652: E022 E101 E256; 0868: E035 E243; 1368: E084 E211; 1688: E146 E198; 0514: E152 E193; 2567: E162 E169). Two applied pairs have source file names that look swapped: E102 Incline Push Up uses 3785 `box-decline-pushup` and E103 Decline Push Up uses 0279 `incline-pushup`; the pictures match OUR names (`names_vs_pictures` in the equipment-check record), so the pairs are right and a name-against-slug check must not swap them (the input file is hashed, so the note lives here and in `docs/operations/EXERCISE_MEDIA.md` section 6). **(2) The picture check of the 529 shipped rows that no check covers** (appended 2026-10-28 at the founder's request; the count and the recorded inputs are in OI-437, which keeps the held-row classes and the release protocol): 529 shipped new rows were never compared with their picture, 522 of them with an animation, 130 carrying a doubting word in their source note. By name alone they hold up (of the 617 media rows, 535 carry exactly the animation's own name, 65 differ only in a prefix or spelling, 16 of the other 17 carry a recorded picture reading, and N06 Cossack Squat, which shares gif 3643 with G3643, has none), but a matching name does not prove the picture. The founder parked this check until after Batch M2.

**Done when.** (1) The equipment check of the 159 pairs is recorded (done 2026-10-28; 137 pairs built into the table, uploaded, verified, written to the library and the seed bumped to 17 on 2026-11-01); each held pair is decided by the founder (11 at first; E051 was decided on 2026-11-26 and E146 left the held list earlier, and library v30 released E027 and E120 on 2026-11-28, so 7 remain); the 10 pairs on removal-slated rows are settled (all ten rows are removed, Batch C2a and C2b) and E230 is applied (OI-474, closed 2026-11-06: the retag, the cue rewrite and the cloud seed migration); every pair added later goes into the same input file, then the table is rebuilt, the new files are uploaded and verified, the importer runs and the seed is bumped. (2) Each of the 529 shipped rows has a `picture_checked` or `identity_checked` record from a first-hand look at the picture, or a stated reason; where a sample stands in for a full check, "unchecked falls to 0" becomes "estimated as X from sample Y" (OI-437 inputs). Blast radius: `account` (library data).

## OI-444 — Supabase plan before launch: Free to Pro, the Spend Cap choice and a usage alert, because exercise-media shares the Free 1 GB storage and 5 GB egress allowance

- **Status**: OPEN
- **Blocked on**: the founder: dashboard actions (plan change, Spend Cap, alert). `reopen_when`: before the first store launch, or earlier if the storage total approaches 900 MB.
- **Verified**: 2026-10-27 - by reading the Supabase documentation through the docs search (guides `platform/manage-your-usage/egress`, `platform/billing-faq`, `storage/cdn/fundamentals`; recorded as F16 and F17 of `docs/plans/2026-10-27-library-batch-m1-media-data.md`). The live storage total and the plan were not read for this entry.
- **Identified**: 2026-10-27 · filed via mint_oi.sh from branch `library-batch-m`

**What.** The Free plan allows 1 GB of storage and 5 GB of uncached plus 5 GB of cached egress a month, shared by every bucket. `exercise-media` adds 310.03 MB (753 files since the OI-443 release of 2026-11-01; it was 253.55 MB and 616 files at M1). Private objects cache worse on the CDN (each signed URL is its own cache key), so count reads as uncached: one full-library download is 310.03 MB, the Free allowance covers about 16 of them a month and Pro's 250 GB about 806 (19 and 985 at M1). Pro has a Spend Cap, on by default: over the quota with the cap on, the organization gets a notice, a grace period and then restrictions (pausing, read-only or HTTP 402 on API requests) for EVERY user; with it off the overage is billed (about $0.09 per GB uncached, $0.03 cached). The founder chose the Spend Cap OFF (2026-10-27), with a usage alert recommended.

**Done when.** The project is on Pro before the first store launch (design spec D10), the Spend Cap is off, a usage alert exists for egress and storage, and `docs/operations/GO_LIVE_CHECKLIST.md` section 5 records the three rows as done. The app has no per-account cap and, until M2c ships, no prefetch budget: the egress controls are on-demand-only delivery (one file per opened exercise, or per focused card of the active workout since M2b Part A) and the session-counter event, so this alert is the first hard signal. The event is queried with `select * from client_errors where op_type = 'exercise_media_session_over_budget'`; it is a LOW-priority row that a rate-limit cooldown can drop, so an empty result is not proof of low use. Blast radius: none (account settings).

## OI-445 — Auth CAPTCHA at sign-up: the open sign-up is the one way past the exercise-media login gate, and the sign-up screens must send a CAPTCHA token

- **Status**: OPEN
- **Blocked on**: none for the decision; the client change is agent work and the dashboard switch is the founder's. `reopen_when`: before the first store launch.
- **Verified**: 2026-10-27 - by reading the Supabase Auth CAPTCHA guide through the docs search (F17 of `docs/plans/2026-10-27-library-batch-m1-media-data.md`); `grep -rn signInAnonymously lib supabase/functions` finds nothing, so the app never opens an anonymous session. Not tested: whether the live project has CAPTCHA enabled (the Management API config was not read for this entry).
- **Identified**: 2026-10-27 · filed via mint_oi.sh from branch `library-batch-m`

**What.** The `exercise-media` login gate stops a visitor with no account; it does not stop a scraper who signs up, because sign-up is open. Supabase Auth supports CAPTCHA against bot sign-ups, and once it is on the Auth server rejects a sign-up that arrives without a token, so the switch is not only a dashboard setting: the sign-up screens (email and Google) must obtain and send the CAPTCHA token, which is app work. The app has no per-account cap (access design A of OI-440); until M2c the other controls are on-demand-only delivery with its session-counter event, and the usage alert of OI-444.

**Done when.** A provider is chosen, the sign-up and sign-in screens send the token, an automated test covers the path where the token is absent, and the dashboard setting is on. Blast radius: `account` (auth).

## OI-446 — merge_scope_git_test S21 is red on a Windows dev machine and green in CI: its setup asserts that git rev-parse --git-path MERGE_HEAD starts with a slash

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-10-27 - by the complete `flutter test` (TZ=Asia/Kolkata) on branch `library-batch-m` on the founder's Windows machine: 11,967 passed, 35 skipped, 3 failed. The three are the two tests of OI-415 and this one. The branch changes neither `test/scripts/merge_scope_git_test.dart` nor anything it calls, and the failure message prints the value: `a linked worktree reports an absolute path, got C:/Users/upend/AppData/Local/Temp/merge_scope_a148f2ed/repo/.git/worktrees/wt/MERGE_HEAD`. CI is green on `main` (`Test & Analyze`, 43bd8797), so this is local to a Windows machine.
- **Identified**: 2026-10-27 · filed via mint_oi.sh from branch `library-batch-m`

**The defect.** `test/scripts/merge_scope_git_test.dart:484` (S21, a pending merge in a LINKED worktree) asserts `gp.startsWith('/')` on the output of `git rev-parse --git-path MERGE_HEAD` as its setup precondition ("an absolute path"). On Windows git prints a drive-letter path (`C:/…`), so the precondition fails before the scoped-merge assertion at `:485` (`gradedOf(wt.scope())`) ever runs. The two product readers of that path (`scripts/check_oi_numbering_unique.dart:343`, `scripts/check_skill_tuning_history.dart:69`) open it through `File(...)`, which accepts a drive-letter path, so nothing here shows a product bug. NOT established: whether the line-485 assertion holds on Windows, because it has never run there.

**Impact.** The local suite on a Windows machine ends red with three tests, not two, which is how a fourth would hide (the OI-415 impact paragraph).

**Fix shape.** Accept a drive letter in the precondition (`RegExp(r'^([A-Za-z]:)?[\\/]')`), run the test on Windows, and fix whatever sits behind it. Do it together with OI-415, which has the same effect on the same machine.

**Done when.** `flutter test test/scripts/merge_scope_git_test.dart` is green on the Windows machine and on CI, with the precondition still asserting that the path is absolute. Blast radius: `feature` (a test-only change; `test/**` is `feature` in `docs/blast_radius.yaml`).

## OI-448 — First-PRO freeze grant fires on every web cold start (local flag unset, cloud flag true); needs a grant-pending marker plus a settle trigger

- **Status**: OPEN
- **Blocked on**: upstream_blocked, `reopen_when: store launch` (founder, 2026-11-20). Only testers exist, so the effect is cosmetic: the phantom 3 freezes are discarded when the restore succeeds, and it matters only if a restore fails or never settles. It is an L-tier sync + subscription change (plan, two review rounds, B-pass) to build before real users arrive. Open design question for then: a restore that never settles keeps the grant pending until the next boot (recommended) or gives up after N days.
- **Verified**: never
- **Identified**: 2026-11-02 · filed via mint_oi.sh from branch `freeze-refill-sync`

**What happens (verified in code and prod logs 2026-11-02).** On a fresh web boot the local Hive is empty, so `oldIsPro` (`SubscriptionService.writeSubscriptionState`, `subscription_service.dart:345-349`) is false and `StreakProgressService.grantFirstProFreezes` (`streak_progress_service.dart:258`) fires (prod: `streak_freeze_first_pro_grant before=0 after=3`, on 10-25 five times and on 11-02) even though the cloud flag `streak_freezes_first_pro_grant_done` is already TRUE. The grant leaves local `last_refill` null, so the restore merge takes the `cloudWins` branch and discards the phantom 3 (harmless when the restore succeeds; a free refund when it does not). It is NOT causal for the 2026-11-02 cloud `{0, 11-02}` row (batch freeze-refill-sync, diagnose `e5c9b1`, plan `docs/plans/2026-11-02-freeze-refill-sync.md`): split out under CLAUDE.md 4.12.1 after plan-review rounds 1 and 2 found the fix design incomplete.

**Why the obvious fix is not enough (plan-review R2).** "Wait for `restoreSettledForCurrentUser`, then grant" is not implementable inside `writeSubscriptionState`: the grant is one-shot at the free->PRO transition, so after one boot `oldIsPro` is true and nothing calls it again; a restore that never settles would lose the grant forever. Needs a durable "grant pending" marker set instead of granting while the restore is unsettled, a trigger at settle (`_settleRestoreMarker`, `sync_service.dart`), and a decision for a restore that never settles. Also read why web local Hive is empty/unset at each cold start (not established).

**Done when.** A fresh web boot with the cloud flag true never changes `streak_freezes_available` locally or in the cloud; a genuine first upgrade still gets its 3 (also when the restore is slow); a behavioral test covers both and each guard is mutated. Blast radius: `platform` (sync/restore + subscription). Founder scope call pending: fold into a later batch or its own plan (the OI is the tracked item).

## OI-457 — Level is self-reported at onboarding: a 55 kg lifter who picks Intermediate gets heavy barbell squat, deadlift and bench 4x7 (parked: onboarding change)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-03 · filed via mint_oi.sh from branch `exercise-count-band-oi`

**What happens.** `fitness_experience` is a one-tap self-rating on the Details screen (Intermediate is preselected). A tester at 55 kg and 174 cm (BMI 18.2) kept Intermediate and got Barbell Back Squat 4x7, Deadlift 4x7 and Barbell Bench Press 4x7 in week 1. Nothing checks the rating against anything.

**Founder direction (2026-11-03).** Parked: it is an onboarding change and the founder wants to change onboarding later, in a different way. Do NOT change onboarding as part of OI-456. Options noted for then: ask how many months the user has trained; or treat the first phase of a new account as beginner-leaning whatever the rating; or both.

**Done when.** The founder's onboarding redesign decides the safeguard; then a plan reviewed twice. Blast radius: `account` at least (onboarding, plan input).

## OI-455 — Collapsed active-workout card header overflows by 13 px at 360 dp (RenderFlex, exercise_card.dart ~line 1388), seen in Chrome during M2b Part B, present on main

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-04 · filed via mint_oi.sh from branch `library-batch-m2b-viewer`

Found by the M2b Part B Chrome check (360 dp, real fonts, the real card and exercise library with seeded data). The header `Row` of a COLLAPSED active-workout card in `lib/features/train/screens/active_workout/exercise_card.dart` (the `Exercise header row` block of `build`, about line 1388 when it was seen) reports a 13 px `RenderFlex` overflow. It is on `main` and not in the Part B diff: the widget tests run under the Ahem font, whose glyph widths are not the real ones, so no test sees it. The cause is NOT established (the long name, the meta line or the trailing controls are all candidates). Founder go to file it: 2026-11-04.

**Done when.** The overflow is reproduced (Chrome at 360 dp with real fonts, or a widget test at a text scale that reddens it), the row is fixed so no child overflows at 360 dp and at the largest text scale the app supports, and the fix carries a regression test that fails without it (mutated and run, rule 21). UI only: a Train widget.

## OI-463 — workout_log_confirm_card test (f) skips its tap-guard assertion in a run that stalls past 480 ms; a deterministic check needs an injectable guard clock in lib

- **Status**: OPEN
- **Blocked on**: the founder declined the `lib/` seam for OI-450 (option A, 2026-11-03). `reopen_when`: a `lib/` seam for the workout log confirm card is wanted for another reason.
- **Verified**: 2026-11-04 - read `lib/features/ai_coach/widgets/workout_log_confirm_card.dart` (`kHeldCardTapGuard` = 500 ms at line 46, `_sinceMount` is a real `Stopwatch` at line 73, the guard check at line 94) and `test/ai_coach/workout_log_confirm_card_saved_signal_test.dart` test (f) (the skip comment near line 926).
- **Identified**: 2026-11-04 · filed via mint_oi.sh from branch `tz-pin-catalog`

**What.** Test (f) checks that a CONFIRM tap inside the first 500 ms of a held saved card is ignored. The guard runs on a real `Stopwatch`, which a test cannot fake, so the test starts its own stopwatch before the mount and asserts only while that proves the window was still open. In a run that stalls past 480 ms before the tap, the assertion is skipped. It can never fail wrongly, but a run that stalls silently checks less. Split out of OI-459, where it was recorded as a residual of OI-450.

**Done when.** The guard reads an injectable clock (a `lib/` change in the card widget) so test (f) asserts the tap guard on every run, with a mutation (guard removed) that reddens it.

## OI-467 — pullRecentCrossChannelLogs is Telegram-labelled; OI-279 replaces only the weight leg

- **Status**: OPEN
- **Blocked on**: OI-279 (resume pull, weight leg); the NUTRITION leg is off since OI-348 Landing 1a-i (diagnose b1d2a8, 2026-11-22: it doubled every meal; `restore_nutrition_launch_pull` runs it again) and its end state is owned by Landing 1a-ii (`docs/plans/nutrition-slot-sync.md`, which also closes OI-281); measurements are outside all three.
- **Verified**: 2026-11-22, `sync_service.dart` `pullRecentCrossChannelLogs` read on branch of worktree `oi348-device-walk` (earlier: 2026-11-04 on `realtime-weight-off`).
- **Identified**: 2026-11-04 · filed via mint_oi.sh from branch `realtime-weight-off`

**What:** `pullRecentCrossChannelLogs` is Telegram-labelled (`source: 'telegram'`, 24 h `created_at` window at cold start) and is now the only cold-start path for other-client weight, nutrition and measurements on an already-populated phone. With Telegram dropped it should be renamed and relabelled.

**Scope note:** OI-279's pull replaces only the weight leg; nutrition waits on OI-281; measurements are covered by neither. Decide the end state of each leg, then rename/relabel in the same batch that changes it (no UI reader of the `source` value was found in `lib/` on 2026-11-06, OI-466, but sweep `lib/`, `test/` and `supabase/functions/` for it first).

**Acceptance:** each leg has a named owner; the Telegram label is gone. reopen_when: OI-279 ships.

## OI-470 — Post-build check: no Realtime tenant init on a new-build cold start (with a positive control)

- **Status**: OPEN
- **Blocked on**: the founder's next `/build-apk` and a cold start of that build on a device (CLAUDE.md 4.3).
- **Verified**: never
- **Identified**: 2026-11-05 · filed via mint_oi.sh from branch `weight-logs-publication-drop`

**What:** the Realtime removal (PR #214) and the publication drop (migration 168) are verified in code and in the database, but not yet against a device: the claim that a new-build cold start opens no Realtime channel has no log evidence. The incident that started this work (2026-11-04 ~05:03 UTC) showed `Tenant ... is initializing` in the Realtime log on a cold start.

**Do:** after the founder installs the new build and cold-starts it, read the Realtime and PostgREST logs for that minute (24 h retention, so within a day): expect NO Realtime tenant-init line. Run a positive control in the same window (an older build, or a deliberate channel attach) so an empty result means something. Record the lines read and the time window here.

**Acceptance:** log evidence for the new-build cold start plus the positive control is recorded; any init line found reopens the removal. reopen_when: the new build is on a device.

## OI-476 — telegram-bot/ is tracked and dormant: bot.py receive_email links a Telegram chat to any account by typed email with no proof of ownership, and morning-alert still reads telegram_connections

- **Status**: OPEN
- **Blocked on**: the founder: keep or delete `telegram-bot/` and the `morning-alert` Telegram fallback (Telegram is dropped from the app, OI-466). Ledger row `TG-BOT-FATE` in `docs/audit/telegram-surface-off.closure.yaml`.
- **Verified**: 2026-11-06, by reading (nothing run): `git ls-files telegram-bot` lists `bot.py`, `requirements.txt` and `.env.example`; `telegram-bot/bot.py:281-332` (incl. `:295-330`), `supabase/migrations/006_create_monetisation_tables.sql:58` and `supabase/functions/morning-alert/index.ts:456-465` as described below.
- **Identified**: 2026-11-06 · filed via mint_oi.sh from branch `telegram-surface-off`

**What.** Root `CLAUDE.md` and `README.md` said the Telegram bot is "Separate project (OpenClaw VPS, @ICanbeFitterBot) — NOT in this repo". It is in this repo: `telegram-bot/` is tracked. Its `receive_email` handler (`bot.py:281-332`) takes whatever email a Telegram user types and looks the account up with `get_user_by_email`. An unknown email is answered "No ICANBEFITTER account found with that email" (`:295-301`), so anyone can test whether an email has an account. For a known email it upserts `telegram_connections` (`:305-312`: `user_id`, `chat_id`, `is_active: true`, no `on_conflict`), sets `users.telegram_chat_id` and `users.telegram_connected` (`:315-320`) and replies with the account's `full_name`, the email and the PRO or FREE plan (`:322-330`), with no code, link or token that proves the person owns that email. So anyone who knows or guesses an email can (1) plant a link from their own chat to any account that has no `telegram_connections` row (every account today, since the app no longer offers a way to link) and read that account's name and plan, and (2) receive what `morning-alert` sends to `telegram_connections` rows (`morning-alert/index.ts:456-465`, `sendTelegramMessage` at `:168`): a message built from the user's snapshot (name, streak, today's workout, weight, a recent PR, yesterday's calories: `morning-alert/message.ts:17-26`). Whether it could instead REPLACE the chat of an account that already has a row is NOT established: the table has `UNIQUE (user_id)` (`supabase/migrations/006_create_monetisation_tables.sql:58`) and the upsert names no `on_conflict`, so by reading it would hit a unique violation before the `users` update; the live constraint was not checked and nothing was run (the earlier OI-227 text said "probably replace"). The bot also answers as the linked user: the coach context is built from that account's data (`get_user_by_chat_id`, `bot.py:84`). This is the warning OI-227 carried; OI-227 is closed by OI-466 and the text moved here.

**Why it is not live today.** The bot is not deployed (founder, 2026-09-29) and, since OI-466 (2026-11-06), nothing in the app shows or links Telegram. This entry did not check whether `TELEGRAM_BOT_TOKEN` is set in the Edge Function secrets; if it is, `morning-alert` sends to any row that exists.

**Options for the founder (pick one):** (a) delete `telegram-bot/`, the `morning-alert` Telegram branch, the `telegram_connections` table and the dead `users.telegram_connected` / `telegram_chat_id` columns (a migration, Destructive: yes, so a go and a dry run first); (b) delete the code only and leave the tables; (c) keep it dormant, add a `telegram-bot/README.md` saying "do not deploy: receive_email has no proof of ownership", and keep this OI open as the pointer. If the bot ever returns, the handshake must be a one-time token minted by the app and passed as `t.me/<bot>?start=<token>`; the email prompt must be deleted, not kept as a fallback.

**Acceptance:** the decision is recorded here; for (a) or (b) the deletion lands with its own plan, review and closure ledger.

## OI-478 — Kept cron_call_log evidence has no reader past 14 days: telegram-admin-bot /cron window is 7 days, alert_cron_function_dead lookback is 14, and its message text says the rows leave the table (OI-199 residual)

- **Status**: OPEN
- **Blocked on**: part 1 (`/cron`) waits for the Telegram deferral (founder 2026-11-04); reopen_when: `telegram-admin-bot` is back in use. Parts 2 and 3 are not blocked.
- **Verified**: 2026-11-06 (live reads and the two plan-review rounds of migration 172, diagnose b3e7d2)
- **Identified**: 2026-11-06 · filed via mint_oi.sh from branch `cron-log-retention-oi199-oi471`

Residual of OI-199 and OI-471 after migration 172. Migration 172 makes `cleanup_cron_call_log()` keep every function's newest success and newest row for good (at most two rows per `function_name`), so the evidence of a silent function stays in the table. Nothing reads it past 14 days, and two readers or messages are now inexact:

1. **`/cron` window (Edge Function).** `telegram-admin-bot` `cmdCron` (`index.ts`, `sevenDaysAgoIso`, a 7-day `.gte()`; the `gteCol` / `gteVal` assertions in the `cmdCron queries a 7-day time window` test of `index_test.ts`) cannot show a function silent for 7 to 14 days, which is exactly when `alert_cron_function_dead` pages (days 8 to 14), so the founder cannot corroborate the page there. Align the window with the alert's 14-day lookback: `deno check --node-modules-dir=none`, a redeploy with its own go. Split out of OI-199 by the founder's scope call on 2026-11-06: the proposal "I'd do only the migration and leave out the Telegram `/cron` window change, since Telegram is deferred" was answered "Ok".
2. **The alert's own text.** Job 32's singles message ends "If the function was retired on purpose this is the one alert; it stops once its rows leave cron_call_log": the rows no longer leave and a dead function pages up to twice (about day 8 to 9 and day 11 to 13). The summary row says "newly detected, not already alerted", which is inexact on a repeat. The fix is a new `cron.alter_job` migration (a Hermes pass, and updates to the 170 rehearsal-sync contract test and to the roster test's body reader).
3. **Silence beyond 14 days is reported by nothing.** A function whose newest success is older than 14 days is kept in the table (migration 172) and looked for by no per-function alert or command (`alert_cron_silence` reads only the table-wide newest success, which is always kept). A retired function leaves its two rows for good, so any reader must filter against the CRON_REGISTRY roster instead of treating those rows as dead functions.

**Done when.** Something lists the functions whose newest `cron_call_log` success is older than 14 days, filtered against the CRON_REGISTRY roster; `/cron` shows a function silent for 7 to 14 days; the alert text says what really happens (rows stay, up to two pages, silent after the 14-day lookback). Related: OI-194 (a cron tick whose start insert loses a race in a same-minute burst leaves no `cron_call_log` row, which `alert_cron_function_dead` reads as silence: a false critical at day 8, and with the kept row a second one at day 11 to 13; `weekly-recap-ready` fires at 14:30 UTC on Sundays beside `streak-guardian` and `protein-gap-alert`).

## OI-480 — A docs-only or SQL-only batch pays the full local gate loop (about 2 hours here, against about 15 minutes of sharded CI): CLAUDE.md 4.12.8 has no code-free path, and concurrent sessions oversubscribe the 4 cores

- **Status**: OPEN
- **Blocked on**: nothing (a measurement and a plan are the next steps; the founder asked for this OI on 2026-11-06)
- **Verified**: 2026-11-06, read-only, on the live gate loop of branch `cron-log-retention-oi199-oi471` (a migration, its tests, board and doc edits; no `lib/`): `flutter analyze --no-fatal-infos` took **116.2 s** (exit 0, 0 warnings); the full `TZ=Asia/Kolkata flutter test` ended at **139 min 56 s** (about 2 h 22 min with analyze): 13,192 passed, 14 skipped, 4 failed. The failures were the expected `applied_migrations_parity_test.dart` red (migration 172 has no ledger line before the apply), two `golden`-tagged `WardRankPill` pixel diffs (10 px; CI excludes that tag and the diff touched no `lib/`, `assets/` or `pubspec`), and two `test/scripts/land_pr_e2e_test.dart` cases that time out a `gh` stub at 400 ms on a loaded box (a documented load flake; a re-run at load 14 failed the same way, so there is no quiet-box control on this host). The slow step is the test run, not analyze.
- **Identified**: 2026-11-06 · filed via mint_oi.sh from branch `cron-log-retention-oi199-oi471`

**What was measured (and how far to trust it).**
1. *Contention.* The host has 4 cores and 24 GB. Load average was 14.6 / 13.4 / 11.6 and rose to 17.5 during the run. `flutter_tester` processes of three other worktrees (`oi358-unique-exercise-names`, `oi454-quads`, `telegram-surface-off`) ran at the same time as this session's suite. Effective parallelism was about 1.5 (sum of per-file first-to-last event spans 11,156 s over 7,252 s of wall at the time of the read).
2. *Concentration.* Eight files in `test/plan_generator/` carry 7,055 s of the 11,156 s attributed (63 percent), out of 1,282 test files: `injury_sweep_c_pairs46` 1,695 s (14 tests), `injury_sweep_a_pairs` 1,332 s (481 tests), `injury_sweep_d_repeat` 1,038 s, `injury_sweep_b_singles` 1,029 s, `generator_golden` 693 s, `session_set_budget_gate` 610 s, `injury_sweep_e_singles46` 590 s, `core_list_pool_gate` 68 s. Spans include queueing under contention (the OI-106 lesson), so they RANK files; they are not CPU seconds.
3. *Inputs of those files.* `grep` of the eight: they read `assets/data/exercise_library.json`, `scripts/data/library_batch_c2_removals.json`, their own fixtures and reports, and import `lib/`. None reads `docs/`, `supabase/`, `backups/`, or a migration. The other `test/plan_generator/` files are NOT yet scanned.
4. *Uncontended baseline.* CI runs the same suite in 4 shards of 12.8 to 15.4 minutes (run 42155652834 on `main`, 2026-11-06; the whole workflow 15.6 min), about 56 shard-minutes of work. The uncontended time of the full suite on THIS 4-core VPS has never been measured, so the split between "contention" and "the suite is simply that big here" is **NOT established**. OI-106 found local slower than CI per file even when the local box had 16 cores.
5. *Parity gap.* The local loop ran `flutter test` without `--exclude-tags golden`, which CI passes (`.github/workflows/test.yml`); that alone produced two of the four local failures. The same loop also fails the load-sensitive `land_pr_e2e_test.dart` cases that CI passes.
6. *A boolean "reads repo files" classifier is useless.* Traced through imports under `test/` and `scripts/`, 798 of 1,282 test files read some repo file, which is 95 percent of the attributed time, because the heavy sweeps read `assets/`. Any selection has to be path-granular, which is the fragile part ADR-0013 rejected. That is why the fix below does not select tests one by one.
7. Minor: two `flutter_tester` processes of the retired worktree `tz-pin-catalog` (cwd deleted) are 1 day 18 hours old and idle (0 CPU seconds).

**Why the cost lands on every batch.** CLAUDE.md 4.12.8 requires the COMPLETE suite before any review dispatch and again after the LAST edit ("never a hand-picked subset"), whatever the batch touched. ADR-0013 tiered `pre-push` by blast radius and ADR-0018 took the suite off `pre-commit`, but the 4.12.8 loop is not tiered. CLAUDE.md 4.3 says the opposite for a human ("don't manually re-run the full flutter test", CI does). A docs-only merge already skips the plan-review record (`test/scripts/land_pr_replay_test.dart`, "a docs-only change needs no record"), so a docs-only path exists at the merge seam and not at the local loop. The blast-radius TIER cannot key a fast path: a migration containing `SECURITY DEFINER` is catastrophic by content and still cannot reach a test that never reads a migration. A long loop also raises the price of every late edit (this OI's own board entry is one), which is `--no-verify` and skip pressure.

**Prior art, so it is not re-derived.** ADR-0013 alternative 3 (per-test impact selection) was rejected as fragile; OI-106 (OPEN, P3) owns "why local is about 3.9 times slower per file than CI" and wants counterbalanced measurement first, so piece A below feeds it; OI-309 (CLOSED, the 25-minute pre-push suite re-running on every docs-only merge) and OI-461 (CLOSED 2026-11-04: the four CI shards are balanced, medians 13.4 to 14.1 minutes over 13 `main` runs, and the shard limit was raised from 20 to 30 minutes) touched the same cost from other sides and do not cover the 4.12.8 loop. This OI does NOT reopen per-test selection.

**Fix (three independent pieces; plan-reviewed x2 with a B-pass, platform tier: `CLAUDE.md`, `scripts/`).**
- **A. Remove the contention (measure first, per OI-106's protocol).** One host-wide queue around full-suite runs started by the gate-loop script (a `flock` on a lock file in the shared git dir, with the holder and age printed to a waiter), so N sessions do not run N suites on 4 cores; run the loop through `scripts/ci_test_partition.dart` and `--exclude-tags golden` so local and CI cover the same files. Record the uncontended full-suite time before and after, counterbalanced, n of at least 5 per arm.
- **B. A code-free tier of the 4.12.8 loop, chosen by a script and not by judgment.** `scripts/local_gate_loop.sh` classifies the staged diff by path class and prints the class it chose. When every changed path is in {`docs/**`, `*.md`, `supabase/migrations/**`, `backups/**`, `test/sql/**`, test files that are not shared helpers}, the loop is: whole-project analyze, the pre-commit gate loop, every changed or new test, and the full suite MINUS a skip set. The skip set starts as ONE directory, `test/plan_generator/` (63 percent of the attributed time), and a directory enters it only when a scan proves its files read none of the changed classes; the scan is a `check_*.dart` gate shipped mutation-proven (CLAUDE.md 4.4 rule 24) and it fails closed (an unparseable or unknown read keeps the file in). Any `lib/`, `assets/`, `pubspec*`, `scripts/` or `supabase/functions/` change, an unknown path, or an empty diff selects the full loop. CI still runs everything and `safe_pr_merge.sh` still refuses a merge without green Unit Tests, so nothing unverified reaches `main`.
- **C. Alternative to B for the founder to choose (decide in the plan).** For a code-free batch run NO local full suite: analyze, the pre-commit gates and the changed tests, then the PR's CI (about 15 minutes) is the full-suite gate, exactly as ADR-0013 does for a `feature`-tier push. Cheaper and simpler, but a red in an untouched suite appears after the push instead of before.

**Done when.** The uncontended full-suite time on this VPS is measured and recorded; a second session starting a full suite waits instead of oversubscribing; CLAUDE.md 4.12.8 names the code-free tier (and its exact skip set, or option C) so the rule and the script cannot drift; a test proves the classifier selects the full loop for each of `lib/`, `assets/`, `pubspec.yaml`, `scripts/`, `supabase/functions/`, an unknown path and an empty diff; and a code-free batch's measured loop time on a quiet machine is recorded here.

**Not decided here.** The code-free path class list, whether B's skip set may grow past `test/plan_generator/`, and B versus C are the founder's calls at plan time. The exact comment-only Edge Function edits of a batch like this one (which ride with a migration) need their own rule: a comment-only `supabase/functions/` diff is `code` until a gate can prove it is comment-only.

## OI-481 — cron_telemetry.logCronEnd stores error_summary with only a 1000-character cap, and about 19 cron functions pass a raw String(err); since migration 172 the newest non-success row of a dead function is kept indefinitely

- **Status**: OPEN
- **Blocked on**: nothing (a plan is the next step; found by the Hermes security seat of migration 172, 2026-11-06)
- **Verified**: 2026-11-06, read-only, on the tree of branch `cron-log-retention-oi199-oi471`: `supabase/functions/_shared/cron_telemetry.ts:87-90` is `patch.error_summary = opts.errorSummary.slice(0, 1000);` (a length cap and nothing else), and `git grep -l "errorSummary:" -- 'supabase/functions/*/index.ts'` lists 19 functions. Raw error strings go in at, for example, `compute-coach-signals/index.ts:110` and `re-engagement/index.ts:384` (`err.message`), and `morning-alert/index.ts:681`, `evaluate-rank-promotions/index.ts:387`, `weekly-recalc/index.ts:443`, `pr-detection/index.ts:249` (`String(err)`). Only `alert-critical-notify` (`telegramErrorSummary`) and `clean-orphan-media` (`runErrorSummary`, for one of its three sites) run the text through a scrubber first; `founder-digest` caps at 500 characters.
- **Identified**: 2026-11-06 · filed via mint_oi.sh from branch `cron-log-retention-oi199-oi471`

**What.** `public.cron_call_log.error_summary` is free text written by the caller. Nothing at the sink removes an identifier, an address, a token or a health value that an error message happens to carry. The Hermes security seat of migration 172 searched for a path that puts one there and found none: a PostgREST error is a plain object (`String()` gives `[object Object]`), the Gemini key is redacted by `redactSecrets` in `_shared/gemini.ts`, and no cron entry file calls `JSON.parse` on user data. So today the content is clean by habit and by the shape of the errors, not by construction.

**Why it matters now.** Before migration 172 the table kept at most one non-success row past 10 days (the global newest row). From 172 it keeps the newest row of EVERY function, whatever its status, with no age limit, so a dead function's last failed row (and its `error_summary`) outlives the 10-day window for good. That is a small, bounded change (at most one such row per function name), not a leak, but it is the first time this column's content is retained without an age cap, and DPDP data minimisation is the reason to make the sink safe before a caller widens what it passes.

**Fix shape (one place, then a redeploy).** Scrub in `logCronEnd` before the slice: pass the text through the existing `redactSecrets` and a small pattern pass for e-mail addresses, UUID-shaped ids and JWT/long-token shapes, then cap. A `_shared` change reaches each cron function only when that function is next redeployed, so the plan must say which of the 19 are redeployed and when (the host-shell deploy path of `supabase/functions/CLAUDE.md`). Pin it with a Deno test of `logCronEnd` fed an error string that contains each shape and a Dart source pin that `logCronEnd` is the only writer of `error_summary` (`_shared/cron_telemetry.ts:55-56` for the insert and `:92-93` for the update are the only writers in the repo today).

**Done when.** `logCronEnd` removes the listed shapes before the cap, a test proves each one is removed and that a clean message passes through unchanged, and the plan names the redeploy of the cron functions.

## OI-487 — The goal barely changes training: reps follow the phase only, Cut and Maintain give the same plan in 149 of 576 profiles, and the Strength physique focus changes nothing

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-11-08 — same 2,304-plan audit as OI-484, live run; code read on main 0633a121.
- **Identified**: 2026-11-08 · filed via mint_oi.sh from branch `generator-step1-core-list`

**What happens.** Reps come from each exercise's library `rep_range`, and the phase archetype picks its low, middle or high end (`PeriodizationEngine.archetypeForPhase`, `periodization_engine.dart:15-18`; `_applyWave` `:250-260`). The goal never enters. Measured lead-lift reps (week 1 median) are identical for all four goals: 10 / 8 / 12 in phases 1 / 2 / 3, so a Strength user does 12-15 reps in phase 3. Weekly sets differ by 2-4 (`SessionBudget._bands`). `lose_fat` and `general_fitness` share one split and both attach a cardio finisher, so they produce the same exercises, sets and reps in 149 of 576 profiles. `physique_focus = 'strength'` maps to no muscles (`TrainingHistoryAnalyzer.physiqueFocusToBodyFocus`, `training_history_analyzer.dart:127-135`), the same as Balanced, while the coach's muster screen labels it "Strength — heavy compounds" (`muster_screen.dart:63`). Onboarding offers Build / Cut / Maintain only, but Edit Profile (`edit_profile_screen.dart:126-131`) and the coach's switchGoal / regeneratePlanBlock tools still offer `strength` as a goal.

**Founder decisions 2026-11-08.** Build as today. Cut: main lifts 8 / 6 / 8 reps in phases 1 / 2 / 3 for intermediate and advanced, 10 / 8 / 10 for beginners, slightly fewer weekly sets than Build. Maintain: main lifts 10 / 8 / 10, about two-thirds of Build's weekly sets. Accessories 10-15 for all. Strength is removed as a goal from Edit Profile and the coach tools; testers holding it become Build with the Strength focus; the Strength focus makes main compound lifts use the low end of their rep range with longer rest. Edit Profile labels become Cut / Maintain.

**Done when.** Those rules are in the generator, the coach tools and Edit Profile; the re-run audit shows Cut and Maintain differ in every profile and reps match the table. Planned in step 3 of the generator overhaul (with OI-396, OI-166, OI-175 and OI-488). Blast radius: `platform` (plan_engine) plus the ai-proxy tools (an Edge Function deploy, its own go), tier L.

## OI-488 — 90-minute sessions deliver about 52 and 59 minutes for beginners and intermediates under the 5 and 6 exercise limit: offer 90 minutes to advanced users only

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-11-08 — same 2,304-plan audit as OI-484, live run, week 1, per-day medians.
- **Identified**: 2026-11-08 · filed via mint_oi.sh from branch `generator-step1-core-list`

**What happens.** Session length is chosen only in Edit Profile (`edit_profile_screen.dart:1114`, options 30 / 45 / 60 / 90, chips read "Up to N min"; onboarding leaves it empty and the plan uses 60). A day holds at most `SessionBudget.countMax` exercises (beginner 5, intermediate 6, advanced 8) and each muscle group has a per-session set cap, so 90 minutes barely changes the plan: beginner 15 sets and about 48 minutes at 60 against 15 sets and about 52 at 90; intermediate 17 sets, 55 minutes against 18 sets, 59; advanced 19 sets, 59 minutes against 22 sets, 68 (90th percentile 89).

**Founder decision 2026-11-08.** Keep the 5 / 6 / 8 exercise limit (an advanced user adds their own exercises beyond it). Offer 90 minutes to advanced users only; beginners and intermediates see 30 / 45 / 60.

**Done when.** Edit Profile shows 90 only to an advanced user, a stored 90 for a beginner or intermediate is treated as 60, and a test pins both. Planned in step 3 of the generator overhaul. Blast radius: `feature` (profile UI) plus the session-minutes reader, tier M.

## OI-495 — Unit 1B-F2: copy the core-list overlay labels (slot_focus / slot_pattern) into target_focus / movement_pattern, seed and cloud re-seed

- **Status**: OPEN
- **Blocked on**: the founder's device check after the next build (the only leg left). Built by Unit 1B-F2 (branch `generator-step1-1bf2`, diagnose `f2c7a9`, plan `docs/plans/2026-11-12-generator-1bf2-overlay-copy.md`): the 27 rows copied and both keys removed, `CoreListSelector` on the rows' own fields, seed v27, migration 176 applied live 2026-11-12 on the founder's go and ledgered
- **Verified**: 2026-11-12 (data, reader, seed, cloud; not on a device) — `library_overlay_copy_test.dart` (per-row identity with the old reader, planted-overlay guard over every V4 slot's pool), golden 1,010 personas equal, 2,304-plan dump byte-identical, sweep `f_repeat_pairs30 full_gym` 27 -> 21 thin days, live read-back of 176 (the 12 rows at the new values, every other row's md5 unchanged)
- **Identified**: 2026-11-11 · filed via mint_oi.sh from branch `generator-step1-1bf`

**What it is.** Items 1B-7 and 1B-11 of the step-1 plan (`docs/plans/2026-11-08-generator-step1-core-list.md` section 9), split out of Unit 1B-F under §4.12.1 (three review rounds each found overlay pins the previous one missed). B1 Ruling 4 said the flip commit would copy `slot_pattern` into `movement_pattern` (13 rows) and `slot_focus` into `target_focus` (19 rows) and delete both keys; Unit 1B-F (the flip) did NOT, and its `enable_core_list_pool` `resolved:` note in `docs/ship_dark_pending_review.yaml` says so. Until this lands the core-list picker reads the overlay labels while `queryV4` (the thin-day top-up's non-core ladder, injured users only) reads the old ones on those rows: the mixed-label state. Display labels change on the 19 / 13 rows.

**Plan.** Section 11 of `docs/plans/2026-11-10-generator-1bf-flip.md` holds the pins table (every writer and pin of the two keys), the data path (library JSON, importer, seed v27 (v26 went to Unit 1B-R, G0355 at beginner), a cloud re-seed migration minted with `scripts/mint_migration.sh`, rehearsed in the local docker postgres, applied live only on the founder's explicit go) and the runtime check (a second device check after its build).

**Done when.** No library row carries `slot_focus` / `slot_pattern`; the 13 / 19 rows carry the copied values; `CoreListSelector` reads `movement_pattern` / `target_focus` directly; seed v27 and the cloud migration applied and ledgered; the founder's device check after the build. Blast radius `account` (library data) plus the cloud migration; its own plan, x2 review and B-pass.

## OI-498 — Laptop clone: sync main with GitHub and reinstall the git hooks (suite lock, PR #246)

- **Status**: OPEN
- **Blocked on**: the founder's laptop (only the founder can run it there; picked up next time the laptop is opened)
- **Verified**: never
- **Identified**: 2026-11-12 · filed via mint_oi.sh from branch `oi-laptop-hooks-resync`

**What it is.** Git hooks are per-clone, read-only COPIES (`scripts/setup-hooks.sh`); a `git pull` updates the scripts but never the installed hooks. PR #246 (`837f62aa`, 2026-11-12) changed `scripts/pre-push.sh` and `scripts/pre-commit.sh` (the one-local-full-suite lock, `scripts/_suite_lock.sh`) and added `land_pr --ci-only` and `scripts/run_full_suite.sh`. The VPS clone was reinstalled the same day; the founder's laptop clone was not, so its hooks are the pre-#246 copies (they keep working, without the lock).

**Do on the laptop (Git Bash, from the clone's MAIN folder, on `main`).** `git checkout main`, `git fetch origin main`, `git merge --ff-only origin/main`, then `sh scripts/setup-hooks.sh` (it refuses a tree behind or diverged from `origin/main`). A `Permission denied` on a hook file means a stale tree: update it and re-run, never chmod or delete a hook by hand. Expected there: no `flock` on Windows Git Bash / macOS, so the lock prints a WARNING and fails open; nothing blocks.

**Done when.** On the laptop: `grep -c suite_lock_acquire .git/hooks/pre-push .git/hooks/pre-commit` prints a non-zero count for both, and `git log -1 --oneline` on `main` shows `837f62aa` or later. Blast radius `feature` (no code change; a per-clone install step).

## OI-499 — Delete the disable_loaded_wins kill switch and its golden fixture after the 1B-R device check

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-12 · filed via mint_oi.sh from branch `generator-step1-1br`

**What it is.** Unit 1B-R (diagnose `e4b7a2`, plan `docs/plans/2026-11-12-generator-1br-loaded-wins.md` Ruling 4) ships the loaded-wins ranking (OI-497, founder d25) default ON behind the kill switch `disable_loaded_wins` (`PlanEngineFlags.loadedWinsEnabled`, read once per `_pickCoreList` call; `rankedPool(loadedWins:)`). Its OFF world is pinned by `test/fixtures/generator_golden_hashes_loaded_wins_off.json` (1,010 personas) through `test/plan_generator/loaded_wins_kill_switch_golden_test.dart`. CLAUDE.md §4.6 step 4: the old path is deleted once the new one is verified, and it is tracked here until then.

**Done when.** The founder's device check passes (a home-dumbbell plan's leg day shows a loaded lunge or squat; a beginner phase-1 plan's glute hinge is loaded; with the 1B-F check, before 1B-F2 merges), then one commit deletes the flag getter, the `loadedWins` parameter and its OFF branches in `rankedPool` (Ruling 2's compound-only guard and the `loadedWins &&` in `topFit`'s guard), the fixture, the kill-switch test, the T7 unit asserts that call `loadedWins: false`, and the `naming_conventions.md` row. Owner: generator step 2 (its allocator rebuild touches the same ranking). Blast radius `platform` (plan engine).

## OI-501 — Physique focus: glutes_legs lowers Calves (a focus group) and Core, chest_shoulders_arms lifts accessories past the lead and is inert in 977 of 2,304 plans (t108, input to step 2)

- **Status**: OPEN
- **Blocked on**: step 2 of the generator (its plan, task board t201, takes this as an input; founder 2026-11-12: findings from step 1's measurements feed step 2, not new step-1 units)
- **Verified**: 2026-11-12 — measured, not fixed: the 2,304-plan audit run three times on main cf122dd1 (no focus; `PLAN_AUDIT_FOCUS=glutes_legs`; `PLAN_AUDIT_FOCUS=chest_shoulders_arms`), compared key by key; every count below re-counted from the dumps after the review round
- **Identified**: 2026-11-12 · filed via mint_oi.sh from branch `generator-t108-physique`

**What it is.** Task t108 extended the plan audit with the two physique-focus values that change a plan (`glutes_legs`, `chest_shoulders_arms`; `balanced`, `strength` and none add nothing). A focus never changes the no-focus plan (the no-focus dump is byte-identical). Set counts are summed over every (plan, week); "flags" are issue instances, "plans" are plans carrying at least one. What a focus does:
- `glutes_legs` (focus groups Glutes, Quads, Hamstrings, Calves): 1,582 of 2,304 plans change. Glutes / Quads / Hamstrings rise (+27,751 / +10,118 / +7,755 sets), verdicts suitable 513 -> 710, starved-lead flags 2,284 -> 1,274 (plans 1,084 -> 793). But:
  - **Calves, a focus group, fall**: -4,628 sets, lowered in 2,343 plan-weeks and raised in 3. The loss is mostly at 60 and 45 minutes (-2,599 / -1,725; -160 at 30, -144 at 90). 80 plan-weeks reach 0 (20 plans x 4 weeks, all `general_fitness`, 6 days, 30 minutes; beginner on every tier, intermediate on bodyweight, home_dumbbells and basic_gym).
  - Groups outside the focus lose sets too: Core -2,022 (1,380 plan-weeks lowered), Chest -611 (420), Back -124, Triceps -96, Biceps -61, Shoulders -60.
  - Unloaded picks where a loaded row fits: 58 -> 99 flags (46 -> 93 plans).
  - Cause, read from `session_set_allocator.dart`, not yet proven by a probe: a focus group's weekly top is 25 (`BudgetLedger.weeklyTop`), so in pass A (rank-order seating) a second glute slot that the normal top would refuse is now seated first, and the later calf slot is the one refused when the clock or count is full (in `general_fitness|6|beginner|bodyweight|30|1` the Legs + Core day's calf raise becomes a second Glute Kickback, Glutes 10 -> 14). That explains the zero cells. The wider calf and Core loss fits passes B (growth in rank order) and D (`BudgetMuscleGroups.groups` order, Calves last; no calf reservation). The calf rows' muscle names are not the cause (`Calves`, matched by `BudgetMuscleGroups`).
- `chest_shoulders_arms` (Chest, Shoulders, Triceps, Biceps): 1,327 plans change. Shoulders / Chest / Biceps rise (+20,265 / +10,227 / +8,197), Triceps least (+2,506 net, yet lowered in 1,374 plan-weeks). Outside the focus: Back -152 (312 plan-weeks), Core -147 (459), Calves -224 (79). Verdicts suitable 513 -> 484, no-deload 54 -> 57.
  - **Starved-lead flags 2,284 -> 2,690** (plans 1,084 -> 1,118), but the lead is not cut: on week-1 days (the lead exercise is the same on every day), the lead's sets rise on 1,439 days, fall on 118 and hold on 8,811. Of the 990 new flags, 935 have a focus accessory at 5 sets beside a lead at 2-3; 584 old flags are gone. `lead_starved` does not know the focus, so step 2 decides whether a focus accessory above the lead is a defect.
- **Inert plans**: no focus group gains a set in any week in 722 (`glutes_legs`) and 977 (`chest_shoulders_arms`) plans, mostly 30 and 45 minutes (438 + 228; 486 + 382): a short day has no time for the +1.
- Not a finding: days over their minutes rise (3,553 -> 4,776 / 4,455), every one by exactly 1 minute, the estimator's rounding the no-focus run shows too.
- The audit's own `over_top` first counted a focus group against the normal top; t108 made it use `SessionBudget.focusWeeklyTop` (25). The first run flagged 1,296 / 1,339 plans; 886 / 946 of those were false, and 410 / 393 remain (no-focus: 416). Residual: 23 `chest_shoulders_arms` plans have week-1 Shoulders above the top of 25 (26, 28 or 34). `zero_muscle` covers majors only, so the audit does not see Calves at 0; that count came from the dumps.

**Done when.** Step 2's plan decides each point with the founder (a focus group that falls, and the Core / Chest cost outside the focus; whether a focus accessory may sit above the lead, and so whether `lead_starved` should know the focus; whether a short session should honour focus at all) and its build re-runs this audit for both focus values.

**Unit 2A (2026-11-13, the lead-first allocator, diagnose `d4a7e2`).** The lead finding is closed: founder d27 exempts focus exercises from the lead cap (the focus pass and week 2), and the audit's `lead_starved` skips a focus row. Measured (2,304 plans each; main's focus dumps re-audited with the skip, so 793 / 1,118 above read 672 / 1,004): starved-lead plans `glutes_legs` 672 -> 45 (suitable 706 -> 840), `chest_shoulders_arms` 1,004 -> 47 (suitable 531 -> 886). Still open for unit 2C (weekly minimums): extra sets a focus adds over no focus, main -> 2A: Calves -4,628 -> -837 under `glutes_legs`; Core under `glutes_legs` -2,022 -> -2,458; Biceps under `chest_shoulders_arms` +8,197 -> +9,632. The inert-plan and short-session points stand.

**Unit 2C-a (2026-11-14).** build_muscle 5-day plans at 60+ minutes move from the body-part split (with a Chest day) to Push / Pull / Legs / Upper / Lower + Core. Measured cost: a chest focus at 90 minutes gets 13 Chest sets in week 1, where the body-part split gave more than 16 (the ordinary top a focus may pass). `session_set_budget_wiring_test`'s focus check moved to the 6-day split. An input for the focus work here.

**Unit 2C-b (2026-11-14, diagnose `e9b3d7`): NOT fixed (plan round 3 R3-1).** d38 (a focus group gets at least 2 sets a week) closes most focus-group zero weeks at 45 minutes (Biceps 284 -> 1, upper set 608 -> 1, `glutes_legs` 192 -> 0 plan-weeks, five-focus grid of 5,760 plans) and many at 30 (Biceps 486 -> 114, Core 346 -> 54, upper set 1,499 -> 285); the 30-minute residue is days whose row cap the lead and kept holds already hold (d44 over d38). Calves for a focus at 30 minutes stay exempt (founder d49): `glutes_legs` at 30 minutes has Calves at 0 in 1,567 of 1,728 plan-weeks (1,358 before). Against the no-focus twin (2,304 plans), plan-weeks with a focus group below the twin: Glutes / Quads / Hamstrings / Calves 7 / 265 / 1,143 / 2,231 (main 7 / 244 / 968 / 1,816), Core below the twin 981 -> 1,674. This OI stays open with these numbers.

## OI-502 — Coach chat shows message times in UTC, and the daily count and coaching-notes 'today' checks miss 00:00-05:30 IST (created_at is UTC since 2026-09-27)

- **Status**: OPEN
- **Blocked on**: none. The fix is in branch `coach-chat-time-dup`; the device check comes after its merge.
- **Verified**: 2026-11-13. Founder screenshot: a turn sent at 07:00 IST shows `01:30`. Code read:
  - `chat_area.dart:71-72` prints the hour and minute of a UTC DateTime (`ai_coach_provider.dart:276` parses a `Z` string).
  - `getTodayUserMessageCount` (`coach_interaction_repository.dart:268`) and `extractAndAppendCoachingNotes`
    (`coach_memory_service.dart:80`) test `created_at.startsWith(istDateStr(now))`. That misses every 00:00-05:30 IST row.
- **Identified**: 2026-11-13 · filed via mint_oi.sh from branch `coach-chat-time-dup`
- **Cause**: `created_at` has been written as UTC (`Z`) since 2026-09-27 (`80557539`); these readers still read it as a
  local clock or as an IST date string.
- **Plan**: `docs/plans/2026-11-13-coach-chat-time-dup.md` sections 2 and 3. The same batch removes the Home coach tip
  (founder decision 2026-11-13), the fourth reader of this kind.
- **Fix (branch `coach-chat-time-dup`, diagnose `b6d2e8`)**: the bubble uses `chatClockLabel` (device clock); the daily
  count and the coaching-notes loop use `isIsoOnIstDay`; the Home coach tip is removed. Still open after the merge: the
  device check (a turn sent before 05:30 IST counts as today; the bubble shows the device's time).

## OI-503 — A coach chat turn appears twice after a restore: the restore keys the cloud copy by the server created_at, the local copy by the phone clock, and never matches them

- **Status**: OPEN
- **Blocked on**: none. The fix is in branch `coach-chat-time-dup`; the device check comes after its merge.
- **Verified**: 2026-11-13, live, read-only.
  - The founder's screenshot shows one question twice, each with its reply.
  - `ai_coach_interactions` holds ONE row for it (`b5f81db2`, 01:30:50 UTC).
  - The edge logs show one ai-proxy request.
  - `client_errors` shows a full restore running 01:30:34-01:31:17, the same minute.
- **Identified**: 2026-11-13 · filed via mint_oi.sh from branch `coach-chat-time-dup`
- **Cause**: the local row is keyed by the phone's clock (`mintCoachKey`). The restore keys the cloud copy by the server's
  `created_at` (`sync_coach.dart:302-306`) and never reads the cloud id the push stamps into the local row
  (`sync_coach.dart:216-226`, whose comment says it is "so subsequent restores collapse"). Recurrence of the APK Test #12.8
  Bug #1 class (restore key != writer key).
- **Plan**: `docs/plans/2026-11-13-coach-chat-time-dup.md` section 4 (rev 3.3): a shared turn key. Diagnose `d4a7c9`.
- **Fix (branch `coach-chat-time-dup`)**: migration 178 adds `ai_coach_interactions.client_key`; ai-proxy and
  ai-media-proxy store the phone's row key; the restore writes the cloud row back AT that key; the push never sends a
  restored row back. Order: migration 178 live -> both Edge Functions deployed and smoke-tested -> merge. A turn sent
  before the fix heals on sign-out and sign-in.
- **Still open after the merge**: the device check (send a turn, sign out and in, one row), then delete the kill switch
  `configBox['disable_coach_client_key_restore']` and the old restore loop (CLAUDE.md 4.6 step 4). Optional, its own
  go: delete the 90 live same-instant `in_app_orphan` echoes (plan C6).

## OI-504 — Delete the disable_lead_first kill switch and its golden fixture after the 2A device check

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-13 · filed via mint_oi.sh from branch `generator-step2-allocator`

**What it is.** Unit 2A (diagnose `d4a7e2`, plan `docs/plans/2026-11-12-generator-step2-allocator.md`) ships the lead-first allocator (OI-486, founder d26-d29) default ON behind the kill switch `disable_lead_first` (`PlanEngineFlags.leadFirstEnabled`, read by `SessionSetAllocator.allocate` and `PeriodizationEngine.apply` unless their `leadFirst` argument is given). Its OFF world is pinned by `test/fixtures/generator_golden_hashes_lead_first_off.json` (main 9fc3b043's hashes, 1,010 personas) through `test/plan_generator/lead_first_kill_switch_golden_test.dart`.

**Done when.** The founder's device check passes (a gym plan's push day opens with its press at 3 sets or more and no accessory more than 1 set above it; a 30-minute day stays within a few minutes of its length), then one commit deletes the flag getter, the `leadFirst` parameters and the main-world branches they select (`allocate`'s pre-2A body and `_weekTwoGains`' `capToLead: false`; the main world itself stays, R3 needs it), the fixture, the kill-switch test, the `leadFirst: false` / `true` cases in `lead_first_allocator_behavioral_test.dart` group 6 and in the tests that run main's arithmetic (the eviction preconditions, rest-by-type (e)), the `disable_lead_first` probe in `lead_first_gate_test.dart`, and the `naming_conventions.md` row. Blast radius `platform` (plan engine).

## OI-505 — Coach chat: an old turn linked late uploads a second server row, the chat call has no timeout, and a Retry of a turn the server already finished inserts a second row

- **Status**: OPEN
- **Blocked on**: none
- **Identified**: 2026-11-13 · filed via mint_oi.sh from branch `coach-late-link-timeout-retry`
- **Verified**: 2026-11-13, live, read-only, test account (web app on an iPhone):
  - 07:00 IST turn: one real server row (`b5f81db2`) plus a keyed `in_app_orphan` uploaded at 12:31 IST (5.5 h later): the
    push's text lookup asked for rows from the last 5 minutes only.
  - 12:11 IST turn: the request hung through a Supabase outage (12:10:55-12:19:51 IST, restarted with the founder's go) and
    the app showed "Something went wrong" 19 minutes later; the Retry at 12:35 inserted a second row under the same key.
- **Cause**: (a) `_syncCoachInteractions` text lookup anchored to `now - 5 min`; (b) `AiService.chat` has no time limit;
  (c) ai-proxy's text dedup looks back 30 s only and the cap trigger is `BEFORE INSERT`, so a slow Retry reserves a second row
  and spends a unit. (a) is a recurrence of the 2026-05-16 cross-channel dedup class.
- **Plan**: `docs/plans/2026-11-13-coach-late-link-timeout-retry.md` (rev 5, converged after four review rounds). Diagnoses
  `b7e1f3` (late link), `c8f2a4` (no timeout), `d9a3b5` (Retry of a finished turn).
- **Fix (branch `coach-late-link-timeout-retry`)**: (a) step 1 of the push lookup is anchored to the key's instant (-5/+10 min,
  rows with no key, nearest wins), the old query stays as step 2, switch `disable_coach_turn_time_window`; (b) the notifier
  bounds every coach call (chat 75 s, photo 120 s, turn 90 s incl. the one 401 re-send), `CoachCallBudget` stops the abandoned
  call's retry loops, a TimeoutException is classified by type; (c) the Retry button sends `client_retry: true` and ai-proxy
  reuses a finished text-only turn of that key (6 h cap, 503 `in_progress` for a young pending row, env
  `DISABLE_CLIENT_KEY_REPLAY=1`). No migration. Only `ai-proxy` is redeployed.
- **Still open after the merge**: the ai-proxy deploy needs its own go (deploy before or with the client build; an old ai-proxy
  ignores `client_retry`); a data repair of the two surplus rows needs its own go (ids shown first, BEGIN/ROLLBACK rehearsal);
  the live smoke (a finished turn re-sent with the same key and `client_retry: true`: `deduplicated: true`, no new row, no
  unit); a device check; then delete the kill switches `disable_coach_turn_time_window` and `DISABLE_CLIENT_KEY_REPLAY`
  (CLAUDE.md 4.6 step 4). Known limit, not closed: a Retry tapped while the FIRST request is still stuck before ai-proxy's
  reservation insert can spend a second unit (no client cancel of the wire request exists).

## OI-506 — Delete the disable_day_floor kill switch and its fixture after the 2B device check

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-13 · filed via mint_oi.sh from branch `generator-step2b-day-floor`

**What it is.** Unit 2B (diagnose `b3f1d8`, plan `docs/plans/2026-11-13-generator-step2b-day-floor.md`) ships the 3-exercise day floor (OI-452, founder d30-d33) default ON behind the kill switch `disable_day_floor` (`PlanEngineFlags.dayFloorEnabled`, read by `SessionSetAllocator.allocate` unless its `dayFloor` argument is given, in both Unit 2A paths). Its OFF world is pinned by `test/fixtures/day_floor_off_hashes.json` (injured personas, main 8a2e1c5a's hashes, plus the four `disable_lead_first` x `disable_day_floor` combinations on a sample) through `test/plan_generator/day_floor_kill_switch_test.dart`.

**Done when.** The founder's device check passes (an injured plan, e.g. a 6-day beginner with two injuries, shows no day under 3 exercises; a floored day stays usable in the gym), then one commit deletes the flag getter, the `dayFloor` parameter and the floor-off branches (`_allocateLeadFirst`'s floor-off tail and the 6-day re-run's guard; the world choice stays floor-off), the fixture, the kill-switch test, the `dayFloor: false` cases in `day_floor_behavioral_test.dart` (F5 and the floor-off controls) and the three `day_floor_gate_*_test.dart` files and `test/helpers/day_floor_gate_lib.dart` (their OFF leg and its `digest|...` keys; the floor-on checks stay), and the `naming_conventions.md` row. Blast radius `platform` (plan engine).

## OI-508 — Delete the legacy diet plan generator + disable_curated_diet_plan kill switch after the founder device-checks the curated plan

- **Status**: OPEN
- **Blocked on**: the founder's device check of the curated diet plan (diet plan Unit 1, diagnose `83ac8a`)
- **Verified**: never
- **Identified**: 2026-11-14 · filed via mint_oi.sh from branch `diet-food-quality`

CLAUDE.md §4.6 step 4: the curated generator ships ON with the legacy path
kept behind the local kill switch `configBox['disable_curated_diet_plan']`
(`DietPlanFlags`). Once the founder has generated, swapped, saved and
regenerated plans on a device and accepted them, delete in ONE batch:
`DietPlanFlags` + its test, the legacy branch in
`diet_plan_screen._generateFreshPlan`, the legacy `generate` path and its
passes in `diet_plan_generator.dart` (keep `passesDiet`, `DietMealPlan`,
`DietPlanFoodItem`, `DietPlanInputs`, used by the curated path), the
curated generator's legacy fallback (replace with an empty-plan error
state), the legacy-only tests (`diet_plan_generator_test.dart`,
`diet_plan_quality_constraints_test.dart` minus the repointed swap pin,
the legacy archetype parts of `food_database_tagged_test.dart`), and the
d3c7a9 pitfall row in `lib/features/nutrition/CLAUDE.md`.

## OI-510 — Delete the three food-type kill switches (DISABLE_FOOD_TYPE_EXTRACTION_RULES, DISABLE_SUGGESTMEAL_STORED_FOOD_TYPE, DISABLE_FOOD_TYPE_MANUAL_RULES), the diet strategy and diet supplements manual switches, and their old paths after the founder's coach check

- **Status**: OPEN
- **Blocked on**: the founder's coach check after Unit 2b's Edge Functions are live and Unit 2a has merged (the switches are the rollback lever until then)
- **Verified**: 2026-11-14, the three switches exist in `supabase/functions/daily-snapshot/index.ts` (`foodTypeExtractionRulesOff`), `supabase/functions/_shared/tools/nutrition/suggestMeal.ts` (`suggestMealStoredFoodTypeOff`, `legacyHandler`, `NON_VEG_KEYWORDS`) and `supabase/functions/_shared/captain_manual.ts` (`foodTypeManualRulesOff`, `CAPTAIN_MANUAL_LEGACY_FOOD`; weekly-report's legacy diet line)
- **Identified**: 2026-11-14 · filed via mint_oi.sh from branch `diet-food-type-server`

Diet plan Unit 2b (diagnose `c9bc6a`, plan `docs/plans/diet-food-type-server.md`). Removing a switch deletes its old path in the same commit and needs a full x2 plan review again (CLAUDE.md §4.12.4). Also remove the `LEGACY_DIET_PREFERENCE_SCHEMA_LINE` constant, the legacy fixtures in the Deno tests, the `captainManual(` safe marker's legacy note, and the naming-conventions rows. Unit 3b-2 (diet strategy, `docs/plans/diet-strategy-3b.md` §5) added two more switches on the same check: `DISABLE_SUGGESTMEAL_DIET_STRATEGY` (`suggestMealDietStrategyOff`) and `DISABLE_DIET_STRATEGY_MANUAL_RULES` (`dietStrategyManualRulesOff`); delete them too, after the founder's Keto coach check once the strategy flag is on (Unit 3b-3). Unit 4 (docs/plans/diet-supplements.md §6) adds `DISABLE_DIET_SUPPLEMENTS_MANUAL_RULES`: delete the switch, `dietSupplementsManualRulesOff()` and the `.replace(DIET_SUPPLEMENTS_MANUAL_PASSAGE, "")` branch in `captainManual()`, and the switch-composition cases of `supabase/functions/_shared/captain_manual_diet_supplements_test.ts`. KEEP the passage text and the rest of that test: they are the feature, not the switch. Blocked on, for this switch: Unit 4a merged and the founder's supplements coach check.

## OI-509 — Delete the disable_balanced_week kill switch and its fixture after the 2C device check

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-14 · filed via mint_oi.sh from branch `generator-step2c`

**What it is.** Unit 2C-a (diagnose `c7e5a1`, plan `docs/plans/2026-11-14-generator-step2c-balanced-week.md`) ships the balanced build_muscle week (OI-475 L2 / L3, founder d35-d46) default ON behind the kill switch `disable_balanced_week` (`PlanEngineFlags.balancedWeekEnabled`, read by `SplitResolver.balancedWeekApplies`, so by `selectV4`, `quadPrimaryCreditsGlutes` and `WorkoutScheduleReadService.foreignDayNamesFor`, each overridable by a `balancedWeek` argument). Its OFF world is pinned by `test/fixtures/generator_golden_hashes_balanced_week_off.json` (1,010 golden personas, main c6b1ee48's hashes) through `test/plan_generator/balanced_week_kill_switch_golden_test.dart`, and by the OFF digest in `test/plan_generator/balanced_week_gate_test.dart` (288 plans at 60 / 90 minutes). The older switches' OFF tests set it too (`lead_first_kill_switch_golden_test`, `loaded_wins_kill_switch_golden_test`, `day_floor_kill_switch_test`, `test/helpers/day_floor_gate_lib.dart`). Unit 2C-b (the weekly minimum, the under-60 allowance, diagnose `e9b3d7`) reads the same switch through `SessionSetAllocator.allocate(balancedWeek:)`: delete it only after 2C-b's own device check (a 30-minute lose_fat 3-day plan shows a Shoulders exercise and its days run up to about 5 minutes over; the chip reads "About 30 min"). The deletion then also removes `allocate(balancedWeek:)` and `_allocateLeadFirst`'s `balancedWeek` branch condition, `Fx(balancedWeek:)` and the `balancedWeek: false` pins in the crafted allocator tests (which then pin 2C-b's output or move to their own fixture world), the gate's OFF world in `weekly_minimum_gate_test.dart`, and the switch cases in `weekly_minimum_behavioral_test.dart` / `session_allowance_behavioral_test.dart`.

**Done when.** The founder's device check passes (a build_muscle 4-day plan at 60 minutes shows Upper A / Lower A / Upper B / Lower B with quad work on both lower days, and Upper B does not repeat Upper A's exercises; a 30 or 45-minute plan is unchanged), then one commit deletes the flag getter, the `balancedWeek` parameters (the predicate keeps goal, days and minutes), the fixture, the kill-switch golden test, the gate's OFF test, the switch's lines in the four older OFF tests, the S5 group of `balanced_week_behavioral_test.dart`, and the `naming_conventions.md` row. `foreignDayNamesFor` stays (a minutes change still moves a plan between the two families), and so does the repeat-pin day-index refusal (a defect fix that was never behind the switch). Blast radius `platform` (plan engine).

## OI-511 — Delete DietStrategyFlags (kill switch disable_diet_strategy) and its OFF paths after the founder's Unit 3b device check

- **Status**: OPEN
- **Blocked on**: the founder's Unit 3b device check after the build that carries the flip (Unit 3b-3, `docs/plans/diet-strategy-3b3.md`); the switch is the rollback lever until then
- **Verified**: 2026-11-15, `lib/features/nutrition/services/diet_strategy_flags.dart` (`kDietStrategyDefaultOn = true` on branch `diet-strategy-3b3`, `DietStrategyFlags.enabled`, `debugEnabledOverride`); readers of `DietStrategyFlags.enabled` in `sync_profile.dart`, `ai_snapshot_builder.dart`, `home_provider.dart`, `nutrition_provider.dart`, `diet_plan_provider.dart`, `diet_plan_screen.dart`, `diet_strategy_section.dart`, `edit_profile_screen.dart`
- **Identified**: 2026-11-15 · filed via mint_oi.sh from branch `diet-strategy-3b3`

Diet plan Unit 3b-3 turns the diet strategy on (CLAUDE.md §4.6 step 4: the old path stays reachable through the local kill switch `configBox['disable_diet_strategy']` until the device check, so it is tracked here, not as an intention).

**Done when.** The founder's device check passes (plan `docs/plans/diet-strategy-3b3.md` §5: a Keto day on a veg and a non-veg profile, a PRO lapse, an Edit Profile change, Vegan + Keto, the PDF label, the coach on a Keto profile), then one commit deletes `DietStrategyFlags`, `kDietStrategyDefaultOn`, the `enabled` branches in the readers above (each keeps its ON path), `dietStrategyPushEntry`'s `enabled` parameter, the flag-OFF tests (the "2b ship-dark identity" group in `test/contracts/diet_strategy_targets_writer_to_reader_test.dart`, the flag-OFF tests in `test/nutrition/diet_plan_strategy_screen_test.dart` and `test/core/diet_strategy_targets_test.dart`), the `naming_conventions.md` row and the `docs/ship_dark_pending_review.yaml` entry. Full ×2 plan review again (§4.12.4). The server switches (`DISABLE_SUGGESTMEAL_DIET_STRATEGY`, `DISABLE_DIET_STRATEGY_MANUAL_RULES`) are OI-510's.

## OI-512 — Delete DietSupplementsFlags (kill switch disable_diet_supplements) and its OFF paths after the founder's Unit 4 device check

- **Status**: OPEN
- **Blocked on**: the founder's Unit 4 device check after the build that carries Unit 4a (`docs/plans/diet-supplements.md` §9); the switch is the rollback lever until then
- **Verified**: 2026-11-15, `lib/features/nutrition/services/diet_supplements_flags.dart` (`kDietSupplementsDefaultOn = true`, `DietSupplementsFlags.enabled`, `debugEnabledOverride`); readers of `DietSupplementsFlags.enabled` in `sync_profile.dart`, `ai_snapshot_builder.dart`, `diet_supplements_active_provider.dart`, `diet_plan_screen.dart`
- **Identified**: 2026-11-15 · filed via mint_oi.sh from branch `diet-supplements-app`

Diet plan Unit 4a ships Supplements default ON behind the local kill switch `configBox['disable_diet_supplements']` (CLAUDE.md §4.6 step 4: default ON is safe because the per-user opt-in `user_profile.diet_supplements` is off for everyone, so with the switch absent every output is the pre-Unit-4 one). The old path stays reachable until the device check, so it is tracked here, not as an intention.

**Done when.** The founder's device check passes (plan §9: switch on as PRO, the shake in the evening slot with no swap icon, the card for the food type, the PDF card, a PRO lapse showing the paused hint, an under-18 date of birth hiding the section, the coach naming the supplements), then one commit deletes `DietSupplementsFlags`, `kDietSupplementsDefaultOn`, the `enabled` branches in the readers above (each keeps its ON path), `dietSupplementsPushEntry`'s and the rule functions' `enabled` parameter, the flag-OFF tests (the IDENTITY pins in `test/nutrition/diet_plan_supplements_screen_test.dart`, the kill-switch tests in `test/contracts/diet_supplements_writer_to_reader_test.dart` and `test/core/diet_supplements_rule_test.dart`), the `naming_conventions.md` rows and, if one was added, the `docs/ship_dark_pending_review.yaml` entry. Full ×2 plan review again (§4.12.4). The server switch `DISABLE_DIET_SUPPLEMENTS_MANUAL_RULES` is OI-510's.

## OI-513 — Onboarding seeds an unanswered date of birth at 1 Jan 1998, so a minor who taps Next reads as an adult (the Supplements age gate trusts it)

- **Status**: OPEN
- **Blocked on**: upstream, `reopen_when`: store launch (founder 2026-10-17: every existing account is a testing account, so no real minor is affected before the Play internal-testing launch)
- **Verified**: 2026-11-15, the LIVE stepped flow `lib/features/onboarding/screens/identity_screen.dart:85-102` (the picker is seeded at `DateTime(now.year - 25, 1, 1)` and `_dob` is set when the user taps OK on it, so accepting the shown date stores a 25-year-old), and the legacy chat flow (retained for rollback) `lib/features/onboarding/screens/onboarding_chat_screen.dart:447` (`initial ?? DateTime(1998, 1, 1)`) with `lib/shared/widgets/scroll_date_picker.dart:44` (the same default)
- **Identified**: 2026-11-15 · filed via mint_oi.sh from branch `diet-supplements-app`

Diet plan Unit 4a hides Supplements from anyone under 18 (`kSupplementsMinAgeYears`, `lib/core/utils/diet_supplements_rule.dart`), reading `profile['date_of_birth']`. The age is SELF-ATTESTED: the conversational onboarding step seeds an unanswered date at 1 Jan 1998, so a minor who taps Next without scrolling is stored as 28 and reads as an adult. This is an existing hole in every age reader (the coach snapshot's `profile.age`, the age floor of 13 in `age_floor.dart`), not one Unit 4 adds; Unit 4a states it in the rule file's header.

**Done when.** The date step (the live `identity_screen.dart` picker and the legacy chat step) has no default a user can accept by accident (an empty date the user must set, or a required confirm), the stored value is either a date the user chose or absent, and a user with an absent date sees the existing "Add your date of birth in Edit Profile" hint. Check `age_floor.dart`'s 13-year floor against the same default in the same change.

## OI-515 — Delete the legacy goal rows strength / recompose and the engine's strength plan goal once no build that offers them is in use

- **Status**: OPEN
- **Blocked on**: upstream_blocked — every tester's device must run a build from Unit 3B onward (older builds' Edit Profile still offers Strength and writes it); reopen_when: the founder confirms no older build is in use (store launch at the latest)
- **Verified**: never
- **Identified**: 2026-11-16 · filed via mint_oi.sh from branch `generator-step3b`

**What it is.** Unit 3B (diagnose `21da5f`, plan `docs/plans/2026-11-16-generator-step3b-goal-list.md`, founder d4 / d69 / d71 / d72) makes Build, Cut and Maintain the only goals a user or the coach can choose (`FitnessGoals.selectableTokens`) and moves a stored `strength` / `recompose` goal after every successful restore (`LegacyGoalHealer`). The two rows stay in `FitnessGoals._byToken` (and `kLegacyReachableOnlyGoalTokens`) because a STORED value can still hold them while an older build is in use; the engine still serves them: the `strength` plan goal (`split_resolver.dart` the V3 / V4 Squat / Bench / Deadlift splits, `exercise_selector.dart` the `softFor` arm and `:763`, `session_budget.dart` the `strength` rows of `_bands` / `_caps` / `_goalBands`, `goal_reps.dart` comments), `cardio_finisher.dart`'s `recompose` arm, the dead `plan_screen._mapGoal` / `target_weight_check.dart` arms, the label arms in `onboarding_chat_screen.dart`, and the server copy branches (`morning-alert/message.ts`, `future-prediction/index.ts`).

**Done when.** With no older build in use: the two rows, the allowlist entries, the engine paths and the arms above are deleted; the golden persona grid drops `strength` (`test/helpers/generator_golden_personas.dart`, 1,010 -> 770; the audit 2,304 -> 1,728) with every remaining key byte-identical; `LegacyGoalHealer` stays (or is deleted with a stated reason). Round 1 of the 3B plan review measured the test and fixture churn at about 70 files. Blast radius `platform`, its own plan and x2 review.

## OI-519 — Android PRO purchase via RevenueCat + Play Billing (+51): own plan, catastrophic class

- **Status**: OPEN
- **Blocked on**: founder inputs, not code: the Play price (decided later, 2026-11-21), the RevenueCat account and the Console subscription products (Console > Monetize > Subscriptions unlocks once the +50 AAB with the billing permission is uploaded), and whether Google's payments profile needs more than that (unconfirmed). Google's production verdict on +49 does not block the plan, only the release order.
- **Verified**: 2026-11-21, the groundwork on main (PR #306): `lib/core/constants/purchase_mode.dart` has `PurchaseMode.playBilling`, which behaves as `none` until this build exists; `pubspec.yaml` carries a dormant `purchases_flutter: 11.0.4`; the decision is ADR-0022 and the design sketch is section 8 of `docs/plans/2026-11-20-android-play-billing.md`.
- **Identified**: 2026-11-21 · filed via mint_oi.sh from branch `oi-revenuecat-51`

**What it is.** versionCode +51 is the build where Android sells PRO through Play Billing via RevenueCat (ADR-0022); web stays on Razorpay. +50 (the no-purchase build) ships first. Section 8 of the plan is design only: the RevenueCat App User ID must be the Supabase user id, and a RevenueCat webhook Edge Function must mirror entitlements into the `subscriptions` table, which stays the single source the gate reads (CLAUDE.md §4.4 rules 5 and 19). Also in scope: auto-renewing subscriptions, our free-days codes (OI-347) plus an optional Play intro offer, an already-PRO user seeing "PRO until <date>" instead of a buy button, and switching `playBilling` from a stub to the real purchase path in `PaywallSheet` (still the only paywall).

**Why its own plan.** It touches payment, an Edge Function and the `subscriptions` schema, so it is catastrophic class: a fresh plan with the §4.12 ×2 review, a `/hermes-pass`, the feature-flag protocol of §4.6 (old path kept until the flag rolls), and a `bpass: accepted` plus `hermes: accepted` plan-review record before merge. It must not be folded into another batch.

**Done when.** A tester on an internal-testing build buys PRO through Play Billing, the `subscriptions` row appears through the webhook, and the gate unlocks PRO on that account and on the web; renewal, cancellation, refund and restore are each shown to update that row; the +51 AAB is built through `/build-apk` with `--purchase-mode play_billing` (the skill refuses that value today, so the skill changes in the same plan).

## OI-521 — package:test is imported by 53 test files but declared in no pubspec section; it reaches the lock only because riverpod 3.2.1 depends on it

- **Status**: OPEN
- **Blocked on**: `blocked_on_user`: the founder's choice between declaring `test` and moving the imports (options under "Done when"); no upstream dependency
- **Verified**: 2026-11-21: `pubspec.yaml` has no `test:` entry in any section; 53 files under `test/` import `package:test/` (e.g. `test/edge_functions/ai_proxy_hard_failure_lib_test.dart:1`, which the analyzer already reports as info `depend_on_referenced_packages`); the lock committed on `main` has no `test:` entry (only `test_api`), while the lock Flutter 3.41.4 resolves has one because the pub-cache `riverpod-3.2.1/pubspec.yaml:28` declares `test: ^1.0.0`; `riverpod` 3.4.3 depends on `test_api` and not on `test` (pub.dev API, with `sdk: ^3.12.0`: a network fact, not in the repo or the pub cache); `meta` is likewise imported by `lib/features/ai_coach/repositories/ai_coach_repository.dart:32` and declared nowhere
- **Identified**: 2026-11-21 · filed via mint_oi.sh from branch `lock-resolve-3414`

**What it is.** The test suite compiles only because a transitive dependency of a state-management package happens to depend on `test`. The riverpod line this repo is held at (3.2.1: `flutter_riverpod` 3.3.1 pins it exactly, and the 3.4 line declares Dart 3.12 per the pub.dev API while Flutter 3.41.4 bundles Dart 3.11.1) depends on `test`; riverpod 3.4.3 (pub.dev API) does not, so the lock loses `test` as soon as a toolchain upgrade lets riverpod move up, and 53 test files can then no longer resolve `package:test`. The same shape holds for `meta`, which `lib/` imports once (`ai_coach_repository.dart:32`) and which the Flutter SDK pins (`packages/flutter/pubspec.yaml:18`).

**Done when.** The dependency is made explicit one way or the other, with the choice recorded here: (a) `test` (and `meta`) declared in `dev_dependencies` / `dependencies` with constraints that hold under the SDK's own pins (Flutter 3.41.4 pins `test_api` 0.7.10, which `test` 1.30.0 satisfies), accepting that a Flutter upgrade then re-resolves them; or (b) the 53 imports move to `package:flutter_test/flutter_test.dart` where it provides the same names, and `meta` is declared. After either, `flutter pub get --enforce-lockfile` exits 0 and `flutter analyze` shows no `depend_on_referenced_packages` for `test` or `meta`.

## OI-522 — Nutrition slot sync: remove the legacy nutrition push/restore bodies and the disable_nutrition_slot_sync kill switch once no installed app needs them

- **Status**: OPEN
- **Blocked on**: upstream_blocked - reopen_when: store launch, and every installed build is at or past the slot-sync build (no app left that would need the kill switch to fall back). Migration 181 is applied and verified live (2026-11-23).
- **Verified**: 2026-11-23 - code read on branch oi348-slot-sync: `_syncNutritionLogs` routes to `NslotSection.pushBody` or `legacyPass(_syncNutritionLogsLegacy)` (`sync_nutrition.dart:209-218`); `_restoreNutritionLogs` routes the same way (`:620-669`); the switch is `kDisableNutritionSlotSyncKey` (`nutrition_slot_engine.dart`). Not run on a device.
- **Identified**: 2026-11-23 · filed via mint_oi.sh from branch `oi348-slot-sync`

CLAUDE.md 4.6 step 4 tracks an old path kept behind a kill switch on the board. Landing 1a-ii (diagnose a6c4e2) kept the legacy nutrition push (`_syncNutritionLogsLegacy`, with its `nlog` skip index) and the legacy restore (`_restoreNutritionLogsLegacy`) verbatim behind `configBox['disable_nutrition_slot_sync']`, and the engine stays in legacy mode until the RPC probe answers (migration 181 not applied). Remove, in one batch: both legacy bodies, the `legacyPass` path and its FULL `legacy_pass` re-baseline, the switch reads, the `nlog` `SyncSkipDomain` and its index (and the clear in `resetJourney`), the tests that drive legacy mode (`sync_nutrition_log_payload_hash_index_writer_to_reader_test.dart`, `restore_legacy_paging_behavioral_test.dart` setUp, `nutrition_pull_removed_behavioral_test.dart` switch test, `restore_keys_deterministic_test.dart`), and the SoT entry `sync_nutrition_log_payload_hash_index`. Keep the server-side legacy handling (the `trg_zz_nutrition_rev` trigger and the client legacy-seen re-baseline) for as long as an older app can still write.

## OI-524 — Remove the disable_past_phase_display_runs and disable_speech_segment_accumulate kill switches and their old paths after the OI-348 A5 part 1 and A19 device re-check

- **Status**: OPEN
- **Blocked on**: blocked_on_user - the founder's device re-check of OI-348 A5 part 1 (a past Phase week lists all seven days; chips past W4 exist on a long past phase; a past receipt's PHASE matches its chip) and A19 step 8 (a long dictated sentence keeps every word), plus one `speech_segments` row in `client_errors` showing the device's mode.
- **Verified**: 2026-11-23 - code read on branch oi348-landing1b: `pastPhaseDisplayRunsEnabled` (`workout_schedule_read_service.dart:2204`), read by `pastPhaseBlocksForDisplay` (`:1981`), `phaseForDate` (`:2220`) and `WeekSelector.build` (`week_selector.dart:148`); `segmentAccumulateEnabled` (`speech_input_service.dart:361`), read once per session in `SpeechInputController._start` (`speech_input_controller.dart:236`). Not run on a device.
- **Identified**: 2026-11-23 · filed via mint_oi.sh from branch `oi348-landing1b`

CLAUDE.md 4.6 step 4 tracks an old path kept behind a kill switch on the board. Landing 1b (diagnoses 5c8e2a, 6d9f3b) kept two old paths verbatim: the stamp-number past-phase grouping (`bucketPastRows` as the display input, 4 chips, the strict-index `phaseForDatePure` label) behind `configBox['disable_past_phase_display_runs']`, and replace-every-result dictation behind `configBox['disable_speech_segment_accumulate']`. Remove, in one batch after the re-check passes: both switch getters and keys, the `extendWeeks` parameter of `_toPastPhases` (always extend), the switch-off branches of `pastPhaseBlocksForDisplay` and `phaseForDate`, `phaseForDatePure` if nothing else reads it, the `_accumulate` gate's switch half (keep `!isWeb`), the `segmentAccumulateEnabled` constructor override, and the kill-switch tests (`speech_segment_kill_switch_test.dart`, S10, the T-switch tests in `past_phase_display_runs_behavioral_test.dart`). Keep the strict `bucketPastRows` (the reconciler's input). If the telemetry shows a CUMULATIVE device, that changes nothing here; if a device shows `segment_ends=0`, the mapping line never fired there and the B5 fix is inert on it: file a new OI against 6d9f3b instead.

## OI-525 — Remove the OI-348 Landing 2 kill switches disable_unit_pref_sync and disable_restore_overlap after the device re-check

- **Status**: OPEN
- **Blocked on**: blocked_on_user - the founder's device re-check of OI-348 A3 (set inches on the phone, open the sheet on the web: inches; flip the Profile Units switch on one device, the other follows after its next restore) and A8 (a fresh sign-in restore is faster; the `restore_timings` lines show reads, not auth or cold start, dominate). Migration 185 is applied and `restore-user-snapshot` v15 is deployed (2026-11-24). Also owed before closing: (1) after the first `evaluate_rank_promotions` cron run past 2026-11-24 05:52 UTC, no `ai_coach_interactions` row with `channel = 'promotion_ceremony'` created after `2026-11-24 05:52Z` belongs to a user whose only `rank_promotions` rows created after that instant are `rank_code = 'SD2'` (count 0; diagnose 8b1f3d); (2) the first real restore on v15 logs a `restore_timings` line, compared with v14's 4.8-97 s execution_time_ms (diagnose a0d5f7).
- **Verified**: 2026-11-24 - code read on branch oi348-landing2: `UnitPrefFlags.pushEnabled` (`unit_pref_flags.dart:20`), read once by the profile push (`sync_profile.dart:250`); `RestoreReadinessPrefetch.disabled` / `killSwitchKey` (`restore_readiness_prefetch.dart:33-43`), read by `_attemptSingleCallRestore` (`sync_service.dart`, the `RestoreReadinessPrefetch.start(` call). Not run on a device.
- **Identified**: 2026-11-24 · filed via mint_oi.sh from branch `oi348-landing2`

CLAUDE.md 4.6 step 4 tracks an old path kept behind a kill switch on the board. Landing 2 (diagnoses e9a6c1, a0d5f7) kept two: `configBox['disable_unit_pref_sync']` (the profile push without `units_system` / `measurement_unit`, byte-identical to the pre-B9 payload) and `configBox['disable_restore_overlap']` (the readiness read serial in step B again). Remove, in one batch after the re-check passes: `UnitPrefFlags` (and the `enabled:` parameter of `unitPrefsPushEntries`), `RestoreReadinessPrefetch.disabled` / `killSwitchKey` and the `readConfig` parameter of `start`, their naming rows, and the switch tests (`unit_preference_push_restore_test.dart` switch cases, the switch cases in `restore_readiness_prefetch_test.dart`). `RESTORE_READ_CONCURRENCY` STAYS: it is the Edge Function's tuning knob, not a rollback switch. The legacy device-key fallbacks of B9 (`configBox['units_metric']`, `body_measurement_sheet_unit`) are NOT part of this: they serve devices where the adopter has not run yet.

## OI-526 — Per-user box teardown clears the session owner only after every box close, so a provider rebuild in that gap reads a closed box (HiveError: Box not found); the web second-tab sign-out hang is fixed separately (9d5d5e)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-24 · filed via mint_oi.sh from branch `biometric-anon-guard`

`HiveUserSession._closeAllLocked` (`lib/core/services/hive_user_session.dart`) awaits each user box's `close()` BEFORE it nulls `_currentOwnerFullId` and sets `currentOwnerListenable.value = null`. A provider that watches `authUserIdTokenProvider` can rebuild inside that gap: the token still reads the old owner, so the a2d9f4 `'<anon>'` guard does not fire, and the build reads a box that is already closed (`HiveError: Box not found`). Seen as a flaky userStats window-B `HiveError` while writing `test/contracts/signed_out_provider_rebuild_behavioral_test.dart` (diagnose a2d9f4); that test clears errors after the sign-out switch and so does not cover the gap. Writer: `_closeAllLocked` (clears owner last). Readers: every guarded provider's raw box read. Fix direction: clear the owner and the listenable (or flip a "closing" state the token provider reads) BEFORE the first `close()`, with a behavioral test that rebuilds a provider between two box closes. Platform tier (session teardown), so full plan review applies. Separate from a2d9f4, which guards the post-teardown windows only.

**Seen live 2026-11-28 (web, iPhone Safari, build 1.0.0+51, founder's account):** a sign-out then a Google sign-in, then `HiveError: Box not found` from about 30 restore writers and providers (`restore_workout_templates`, `restore_user_profile`, `restore_user_progress`, `migrated_key_read_user_box` x31, `profile_screen_build_failed`), `streak_reckon_withheld failed=[restore_freezes, restore_user_profile, restore_user_progress]`; the restore itself completed (`restore_completed status=success`) but the app stayed on the splash ("This is taking a while"). A fresh tab loaded Home. So the gap is reachable on a real sign-in on web, not only in a test; telemetry rows in `client_errors` 16:48-16:49 UTC.

**Correction 2026-11-30.** This entry named the wrong method for sign-out. Sign-out never calls `closeAll`: it calls `HiveUserSession.deleteAllFilesForCurrentUser` (`AuthNotifier._teardown`; also the ownership-exception handler in `main.dart`). Account deletion calls neither (`delete_account_screen.dart` runs `clearAllData`, a global `signOut` and the device-identity release), so it empties the boxes and leaves them open with the owner set. `closeAll` has the same owner-cleared-last order, which is what the a2d9f4 test saw.

**Piece 1 (2026-11-30, branch `oi526-teardown-gap`, diagnose `9d5d5e`, plan `docs/plans/oi526-teardown-gap.md`).** Reproduced on the live web app 1.0.0+51 with two tabs (17:53 IST): sign-out stopped after `Delete userbox_735fedd3`, then `Box not found`, then the 20 s sign-out ceiling, and tab 1 showed onboarding while still signed in; closing tab 2 released the other six deletes within 90 ms. Cause: on web a Hive delete is IndexedDB `deleteDatabase`, which waits for every other tab. Fix: web sign-out clears and closes each box and never deletes; a tab that loses its sign-in to another tab (or its own expired session) reloads. NOT established: that the 28 November iPhone hang above had this trigger (same `Box not found` family, but no timeout event, and `restore_workout_templates`, which reads only `workoutBox`, also failed).

**Still open under this entry.** (1) The original gap: both teardown methods null the owner only after the close loop. With piece 1 the loop no longer waits on other tabs, so the gap is short again, but a read inside it still throws. "Serve empty" does not hold: production getters use `GuardedBox.rawBox`, which throws on the empty stub; and nulling the owner early lets the router's session gate (`app_router.dart`, before the sign-out guard) and `openForUser` callers reopen the session during sign-out. (2) A sign-out that hits its 20 s ceiling for any other reason still clears the sign-out guard while the user is still signed in (OI-208 stays open). (3) `openForUser`'s same-owner no-op does not check that the boxes are open.

**Piece B (2026-12-02, branch `oi526-teardown-gaps`, diagnose `c4e7a9`, plan `docs/plans/oi526-teardown-gaps.md`; step 9 was split into A = OI-540, B = this, C = the 20 s ceiling / OI-208).** Gap 1: `_deleteAllFilesForCurrentUserLocked` now clears the owner, hash and `currentOwnerListenable` BEFORE its first close and sets `HiveUserSession.isSessionWipeRunning` for the loop (lowered in a `finally`); `wrapUserScopedBox` serves an empty box, `ensureOpenedForCurrentSession` returns null, `MigratedKey.write` returns, and the router's session gate and sign-out redirect honour the flag. Gap 3: a same-owner `openForUser` / `ensureOpenedForCurrentSession` reopens only the closed boxes (never deletes, 60 s rest per failing box); `_closeAllLocked` can no longer leave the owner set over closed boxes. Kill switch `disable_signout_teardown_hardening` (OI-566 removes it). The "in-flight loads at sign-out" question is answered in the diagnose doc: a restore running at sign-out hits a closed box (now the empty stub) in its per-op writes; each op reports and the restore ends `cancelled` at its next check UNLESS its last check lands inside the wipe window (the final check has no await before `success`), then it can end `success` with failed ops; nothing is persisted and nothing reaches another account; no code change. The 28 Nov `success` + ~30 rows shape is therefore NOT ruled out by this window, and a same-uid re-sign-in during an unfinished wipe (piece C) stays the other candidate. **Done in code; device check pending.** Blocked on: the founder's step-9 device checks (OI-526 closes after them, with C).

**Piece C1 (2026-12-02, branch `oi208-signout-ceiling`, diagnose `a8d3f5`, plan `docs/plans/oi208-signout-ceiling.md`, 4 plan-review rounds; piece C was SPLIT into C1 = this and C2 = `oi208-signout-outcome`, OI-208 proper).** Gap 2, the data-safety half: `AuthNotifier.signOut()` abandons its teardown at the 20 s ceiling (`Future.timeout` does not cancel) and the teardown kept running its four destructive steps, possibly after the user signed in again. `_teardown` now captures at its start (`TeardownGate.capture()`: the sign-in counter `AuthSessionEpoch`, the new-session counter `HiveUserSession.sessionOpenGeneration`, the owner, the departing uid) and asks `_stepMayRun` before `clearAllData`, the session wipe, `auth.signOut()` and `unbindSessionIdentity()`; a superseded step is skipped and the others decide for themselves. `clearAllData` and `deleteAllFilesForCurrentUser` take an optional `stillCurrent` callback (the wipe asks INSIDE `_sessionLock`). Residuals stated in the diagnose (web leaves the departing IndexedDB; a spurious `signedIn` skips `auth.signOut`/unbind; shared-box leftovers survive to the next user in the skipped-clear rows; the outcome of a timeout is still invisible to callers: C2). One switch turns B and C1 off together (OI-566). **Done in code; device check pending.** Blocked on: the founder's step-9 device checks and C2.

**Piece C2 (2026-12-03, branch `oi208-signout-outcome`, diagnose `d9c4f1`, plan `docs/plans/oi208-signout-outcome.md`, 4 plan-review rounds; OI-208 proper, the last piece of step 9).** `AuthNotifier.signOut()` returns a `SignOutOutcome` decided by one pure classifier from what is TRUE afterwards; after a ceiling a bounded (3 s) second release of the device identity runs behind the same supersession rule; the three callers show a notice only for `unrecovered` and `notSignedOut` and leave for `/sign-in` only when the user is signed out; the closure ledger `docs/audit/oi526-teardown-gaps.closure.yaml` records every item of step 9. OI-526, OI-208 and OI-540 stay OPEN for the founder's bunched device checks (a ledger row, `blocked_on_user`); the cause of the 28 Nov iPhone shape is still NOT established (`upstream_blocked`).

**Device checks of piece 1, 2026-12-01 (live web 1.0.0+51 with `d59cecaf` deployed; founder-run, two tabs each).** Passed as far as the founder checked. **Laptop:** tab 1 sign-out was quick; tab 2 reached sign-in without a refresh; tab 1's console, which was recording during the sign-out, showed no `Delete` line (tab 2's console was not open); no `Box not found` after signing back in; the founder said the rest of the data was correct "I think" (the one oddity is OI-558 item 1). **iPhone Safari:** both tabs reached sign-in without much delay; signing in again reached Home with no stuck splash, but slowly; later, signed in to a second test account on the same iPhone, the founder confirmed its data (water and meals) correct. **Slowness, cause not established:** `restore_completed status=success total_ms=61564`; the token request took under 1 s; several single-table reads took about 6 s at the server; no 4xx or 5xx in the edge logs 19:39:45-19:41:20 IST; for about 30 s no request reached the server, while the founder had switched to another app (the likely reason for that gap, not proven). A web restore of 119 s on 2026-11-30, before the merge, shows slow restores are not new; the second account's restore took 6 s. Two `HiveUserSession not opened` rows from that session were re-sent reports (OI-559); the code that clears the session owner after the box loop is the same before and after piece 1.

## OI-529 — Remove DISABLE_COACH_MEAL_ITEMS_RULE + disable_coach_meal_items_card and their OFF paths (OI-348 Landing 3b)

- **Status**: OPEN
- **Blocked on**: the founder's device check of the per-food coach meal card on the next AAB (upstream_blocked; reopen_when: that check passes). Pre-launch, testers only.
- **Verified**: never
- **Identified**: 2026-11-26 · filed via mint_oi.sh from branch `oi348-landing3b`

CLAUDE.md 4.6 step 4: OI-348 Landing 3b (plan `docs/plans/oi348-landing3b.md`, diagnose b3f7a1) shipped two kill switches defaulting to the fix ON. Remove, in one batch: the server switch `DISABLE_COACH_MEAL_ITEMS_RULE` (`isCoachMealItemsRuleDisabled`, the `mealItems` option and its OFF branch in `supabase/functions/_shared/write_claim_prompt.ts`, the `mealOn` reads in `ai-proxy/index.ts` and `ai-media-proxy/index.ts`, the golden `_shared/testdata/icbf_blocks_pre_meal_items.json` and the OFF tests in `write_claim_prompt_test.ts`), and the client switch `configBox['disable_coach_meal_items_card']` (`coachMealItemsCardEnabled` / `debugCoachMealItemsCardDisabled` in `lib/features/ai_coach/services/coach_meal_log.dart`, the old one-line branch in `ToolConfirmCard`, the old 5 s food path in `LogConfirmCard`, the switch-OFF arms of `coachItemsFromTag` and `isStaleFood`, tests T4/T6/T9 in `test/contracts/coach_meal_items_card_behavioral_test.dart`). Also the write-claim-OFF copy of `logMealByText.ts` description still says "5-second auto-confirm" (that is OI-368/369's switch, not this one).


## OI-530 — user_progress.plan_json carries every schedule_* row of the user's whole history in one jsonb value: 913 KB at 168 rows, no pruning, re-sent whole on any changed row

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-26 · filed via mint_oi.sh from branch `train-history-sheet-style`

Found while checking what a two-year user costs the Train past-phase strip (batch `train-history-sheet-style`); not part of that batch's scope.

**Measured (read-only SQL on project `dedsavbjuwgarrhphgnl`, 2026-11-26, the founder's test account):** `user_progress.plan_json` is 913,240 bytes: `schedules` 775,194 (168 keys, about 4.6 KB a row, because each row embeds that day's exercise list), `plan` 137,891, three small date/stamp keys 25 bytes each. `scheduled_workouts` for the account runs 2026-04-27 to 2026-12-06 (168 rows, 42 completed): the oldest row is still there after seven months, so nothing prunes.

**Writer:** `lib/core/services/sync/sync_workout.dart` `_syncWorkoutPlan` (about :1459-1519) collects EVERY `schedule_*` key of the box into `schedules` (:1470-1478) and upserts the whole bundle into `user_progress.plan_json` (:1506-1511). `SyncSkipIndex.pushIfChanged` (:1495) skips an UNCHANGED bundle only; its fingerprint covers all schedules, so one changed row (a day completed, a swap) re-sends the whole value.
**Reader:** `_restoreWorkoutPlan` (:1550, `.select('plan_json')`) downloads the whole value on every restore (a new device, a reinstall) and merges it row by row through `PlanIntegrityReconciler.mergeScheduleEntry`. The Train past-phase strip reads the mirrored `schedule_*` Hive rows (`WorkoutScheduleReadService._scheduleRowsBefore`, diagnose `5c8e2a`), so any pruning must keep what that strip needs (date, `phase` stamp, `status`, `type`, `workout_name`).

**Estimate, NOT measured:** about 24 KB of schedule rows a week (775 KB over roughly 32 weeks), so about 2.5 MB at two years in one jsonb value.
**Not known yet:** how often `_syncWorkoutPlan` runs per user action (bytes a day per user), the restore time of a 2.5 MB value on mobile data, and the write cost of rewriting a multi-MB jsonb on each completed day.

**Done when:** (1) bytes per push and pushes per day are measured for a synthetic two-year account (a test or a scripted run, not an estimate); (2) a decision is recorded with that evidence: keep as is, prune rows older than a stated horizon from the bundle (the per-day `scheduled_workouts` rows already hold status and date, and the exercise logs live in their own tables), or split history out of the bundle; (3) whatever is chosen keeps the restore of past phases working (a restore-completeness test over a two-year fixture). Pre-launch: testers only (CLAUDE.md section 1), so priority follows the measurement.

**Progress 2026-11-28 (branch `oi530-plan-json-measure`).** (1) Measured: 927 KB live; a synthetic two-year account (scratch harness over the real writer) = 2.28 MB per bundle; every plan push sends the whole bundle; a restore downloaded it twice (EF `user_progress *` + `select("plan_json")`; the legacy paths read the row twice too). (2) Decision (founder, 2026-11-28): Option C, schedule sync by week row (`docs/plans/oi530-per-day-schedule-sync.md`, converged at review round 8), plus the quick win. (3) Landing A, the quick win: the EF reads the row once and derives the `workout_plan` slot (env `RESTORE_SINGLE_PLAN_READ_OFF`), the legacy restores share one read (`disable_restore_single_plan_fetch`); EF `restore-user-snapshot` v17 LIVE 2026-11-28 on the founder's go (two real restores 200, 240 KB, plan read once). Open: Landing B (week rows, ship-dark) and Landing C (backfill, flip, remove `plan_json`), each with its own founder go for the live steps; then the restore-completeness test over a two-year fixture closes this.

**Progress 2026-11-29.** Landing B merged as PR #366 (main `273b5f06`; migration 192 live; week rows built dark). Landing C merged as PR #367 (main `1cafb25f`, 09:20 IST): week rows are the schedule's only cloud copy, the bundle upload and every bundle reader are gone from the app. **Landing C backfill applied** 2026-11-29 ~09:18 IST via `execute_sql` on the founder's go: sent text sha256 `0c69e7cf987687b56009e7b76ad7f3ea83cd87c3415bf32f57b080110f8d1ac4` = `test/sql/oi530_week_rows_backfill.sql`; check `test/sql/oi530_week_rows_backfill_check.sql` (sha256 `b94cf46673794c6f3860ee9592a52e6f2c12a13bcace2104b3c9ad8ba9d4b683`) c1-c4 all 0; 25 bundles, 1034 entries, 150 week rows, 25 plan rows (every row stamped `updated_at = 2026-11-29 03:49:19.856113+00`). **Reminder loader deployed** 09:54 IST on the founder's go after a fresh delta review (no P0-P2): workout-window-closing v25, streak-guardian v36, every live file hash-equal to `1cafb25f`; rollback = the v24 / v35 payloads (`b4e9c10`). **Landing D code** (PR #368, plan `docs/plans/oi530-landing-d-cleanup.md`, 3 plan rounds, B-pass accepted `docs/reviews/oi530-landing-d-bpass.md`, 13 findings terminal): restore-user-snapshot never reads `plan_json` (not yet deployed: live step L2), `SyncSkipDomain.plan` retired, the gate / top-up / late-write recipe and migration drafts A (back up + null) and B (drop) committed in `test/sql/` and rehearsed locally (every case green, 39/39 mutants killed). Open: the founder's ONE APK (Landing C + D + parallel work), the C3 device check, then live steps L0-L6 each on its own go (plan section 4); then OI-535 (drop the backup table) and the two-year restore-completeness test.

## OI-533 — An unpushed template removal is undone by the schedule restore, and a deleted schedule row is never pushed

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-27 · filed via mint_oi.sh from branch `oi532-sched-restore-swap`

Found in OI-532's plan review round 2 (R2-7, `docs/plans/oi532-sched-restore-unpushed-swap.md` 5.7); split under CLAUDE.md 4.12.1: same class as OI-532 (a restore takes a stale cloud row over a local change not yet pushed), different writer and different semantics (a deletion). Verified by reading the code, not on a device.

**Writer (local):** `TemplateService.unscheduleTemplateFromDate` (`lib/core/services/template_service.dart:242`): with a `displaced_<date>` backup it rewrites the row from the backup through `upsertScheduled` (no `template_id`); without one it DELETES `schedule_<date>`.
**Push:** `_syncScheduledWorkouts` (`lib/core/services/sync/sync_workout.dart`, from :2263) walks EXISTING `schedule_` rows only, so a deleted row is never sent; the backup case sends `template_id: null` once the push runs.
**Reader that undoes it:** `_restoreScheduledWorkouts` (same file): a cloud row still carrying the template resolves its embed (`templateResolved`), forces `type: custom_template`, re-adds `template_id` and hydrates the template's exercises; for a deleted local row the cloud row simply comes back.
**Failure:** remove a template from a day offline (or before the push lands), relaunch: the template is back on that day. In the delete case it comes back even after the push, because nothing ever tells the cloud the row is gone.
**Fix shape (needs its own plan + review x2):** the delete case needs a pushed tombstone or a cloud delete (like `PendingExlogDeletes`); the backup case can reuse the OI-532 marker (`sync/sched_unpushed_swaps.dart`) if `unscheduleTemplateFromDate` marks the date.

## OI-534 — Repeating a phase silently drops a pinned exercise whose equipment the user no longer has (T-Bar Row on basic gym after library v30)

- **Status**: OPEN
- **Blocked on**: upstream_blocked - reopen_when: store launch. Only a plan saved before a library retag can hit it, and every account today is a testing account (CLAUDE.md 1).
- **Verified**: 2026-11-28 - by reading the code on branch `media-two-new-two-retag` (B-pass finding 1); the scenario was not run, and no count of affected saved plans was taken.
- **Identified**: 2026-11-28 · filed via mint_oi.sh from branch `media-two-new-two-retag`

**What.** A repeat phase pins the previous phase's exercise names. `ExerciseSelector.buildPinnedDays` (`lib/shared/repositories/plan_engine/exercise_selector.dart`, `resolve`) drops a pinned name whose current library row needs kit the user does not have (`EquipmentCapability.canOfferInPicker`). The day is filled fresh only when the whole variant empties; the day-floor top-up runs for injured users only. So the day comes out one exercise short.
**First trigger.** Library v30 moved E027 T-Bar Row from barbell to machines (full gym only). A basic_gym plan saved before v30 that holds it loses it on a repeat; G0574 Landmine T-Bar Row is not substituted for a pin. Any later retag that takes a row out of a tier does the same, to real users after launch.
**Done when.** A repeat with a pin the user can no longer do ends with as many exercises on that day as before (a fill, or a refusal of the pins), proved by a test that builds its pins from a pre-retag library; or the founder records that the shorter day is accepted.

## OI-531 — Progress-photo free weekly cap (OI-348 Landing 3c) residuals: two parallel free uploads are designed (advisory lock) but only checked by hand, and a device clock hours behind across Monday makes the client pre-check refuse a free photo the server would accept

- **Status**: OPEN
- **Blocked on**: upstream: no local Supabase image or two-session harness on the founder's machine (MCP execute_sql calls never overlap). reopen_when: a local Supabase container or a two-connection harness exists, or a user reports a refused free photo early on a Monday.
- **Verified**: 2026-11-26 - by design and text only: the storage trigger in `supabase/migrations/193_progress_photos_free_weekly_cap.sql` (applied live 2026-11-29) takes `pg_advisory_xact_lock` per owner before its count (a VOLATILE plpgsql function, so the count after the lock takes a fresh READ COMMITTED snapshot); the client pre-check `progressPhotoFreeSlotOpen` uses the device clock (`nowWall()`).
- **Identified**: 2026-11-26 · filed via mint_oi.sh from branch `oi348-landing3c`

(1) Two uploads by one free user at the same moment (two tabs, two devices) should end with exactly one object: the second waits on the lock and then sees the first. Not measured by a test; the founder's two-tab web check after the apply (plan `docs/plans/oi348-landing3c.md` section 6) is the only check. (2) A device clock several hours behind across Monday 00:00 IST makes `ensureFreeSlotOpen` count last week's photo as this week's and show "This week's free photo is in"; the server would accept. There is no server time on the client to correct it with. (3) The live verify inserts as `authenticated`, `service_role` and postgres, never as Storage's own role on a signed upload (B-pass F5): the real upload path is checked only by the founder's web upload after the apply (first photo in, second refused with the weekly-used snackbar). Done when (1) is measured by a two-connection test, (2) is either accepted by the founder or the pre-check asks the server for the week start, and (3) the founder's web upload has refused a second free photo.

## OI-537 — Nutrition slot restore that gives up waiting can strand the sync it owes until another nutrition sync runs (P3, read from code)

- **Status**: OPEN
- **Blocked on**: the founder's call on whether to change the app code (the batch that found it was approved as tests only)
- **Verified**: 2026-11-29, read from the code only; not reproduced
- **Identified**: 2026-11-29 · filed via mint_oi.sh from branch `nslot-settle-flake`

`NslotSection.restoreBody` (new mode), `lib/core/services/sync/nutrition_slot_section.dart` ~298-305: when the wait for the section ticket passes `kNslotRestoreTicketWait` (15 s), it releases the abandoned ticket with `ticket.release()` when its turn comes, not through `_release`. Preconditions: body A holds the slot and is not this user's running re-baseline (that case returns the run's result without queueing), and A holds it for more than 15 s after the restore queues. When A finishes, `_release` fires what A owes (its own `pullAfter`, or a pull another caller owed); `_owedPull` still sees the abandoned ticket as the tail, so it only sets "owed" again; the abandoned ticket then releases and nothing fires. The owed work waits until another section body finishes. An owed push is read through the same `_release`; whether it strands too depends on the app's `schedulePush` going through an await before it reaches the section (read, not proven). The legacy abandon path (~371-376) is not this case. Found by plan review of diagnose d4f7a2 (`docs/plans/2026-11-29-nslot-settle-flake.md`). Done when a test holds the slot past the restore's wait and shows the owed pull running, or the founder accepts the delay.

## OI-535 — Drop private.oi530_plan_json_backup (the last user_progress.plan_json values) on the founder's go after the OI-530 Landing D column drop has soaked

- **Status**: OPEN
- **Blocked on**: OI-530 Landing D live steps (`docs/plans/oi530-landing-d-cleanup.md` section 4): L3 creates the table, L5 drops the column; reopen_when: L5 applied and soaked, then the founder's own go (founder decision 2026-11-29: removing the backup is its own go).
- **Verified**: never
- **Identified**: 2026-11-29 · filed via mint_oi.sh from branch `oi530-plan-json-measure`

**What.** Landing D's migration A copies every non-null `user_progress.plan_json` (25 bundles, 1811 kB on 2026-11-29, test accounts only) into `private.oi530_plan_json_backup` (keyed `(user_id, backed_up_at)`, FK `users(id) ON DELETE CASCADE`, no API grant, schema `private`), then nulls the column; migration B drops it. The backup is the only rollback of both migrations, so it stays until the drop has soaked, and the founder asked for its removal to be a separate go.
**Done when.** After L5 and a soak with no `plan_json` / `PGRST` failure in `client_errors` or the function logs, and on the founder's go: a migration (`Destructive?: yes`, minted with `scripts/mint_migration.sh`, rehearsed locally) runs `DROP TABLE private.oi530_plan_json_backup`, with the ledger in the same commit, and `docs/naming_conventions.md`'s `oi530_plan_json_backup` row is marked retired.

## OI-543 — App routes: schedule writes whose WriteResult is dropped (markCompleted legacy, markSkipped, superset save, plan generation loops)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-30 · filed via mint_oi.sh from branch `coach-parity-l2`

**What.** `WorkoutWriteService.upsertScheduled` returns a `WriteResult`; these app-side callers drop it, so a write that fails (a thrown Hive error, caught inside the service) is treated as done. Found by the call-site sweep of Landing 2a (plan `docs/plans/2026-11-30-coach-parity-l2a-truthful-results.md` section 1; diagnose `7c2e91` fixed the coach handlers, `template_service.dart` and `swap_service.dart`). Sites at `acb0a297`, read not run:
- `workout_schedule_write_service.dart:93` (`markCompleted`, the legacy void one) and `:108` (`markSkipped`): the day is reported completed / skipped to its caller.
- `train_provider.dart:2427` (superset grouping save, `unawaited`).
- `workout_schedule_read_service.dart:297`, `:329`, `:518`, `:575`, `:608` and `deload_evaluator.dart:188` (plan generation, `WriteSource.planGenerator`): here a refusal of a completed day is intended and no per-day result is reported, so only a thrown Hive error is lost.
**Why not fixed in Landing 2a.** That landing is about a coach action reporting more than it did, and the template routes it shares with Train. These are the app's own routes, each needs its own decision on what the screen should say, and none loses data the way the two paths fixed there did.
**Forcing function available.** `test/contracts/upsert_scheduled_result_not_dropped_test.dart` holds a pure source sweep (`droppedUpsertResults`) with fixtures; adding a file to its list is one line once that file's sites are fixed.
**Done when.** Each site either branches on the result (and its screen says what happened) or is recorded as intended with the reason, and the sweep covers the files fixed.

## OI-544 — assignTemplateToDate: local-midnight date keys the wrong IST day on a device east of IST (coach, Train SCHEDULE, Template Builder)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-30 · filed via mint_oi.sh from branch `coach-parity-l2`

**What.** `TemplateService.assignTemplateToDate(templateId, DateTime date)` keys the row by `formatDateKey(date)` = `istDateStr(date)` (the instant, shifted to IST) and hands the same instant to `upsertScheduled`. All three routes pass a device-LOCAL midnight: the coach (`tool_dispatcher.dart`, `DateTime.tryParse(a.date)` in `_executeScheduleTemplate`), Train SCHEDULE (`schedule_template.dart`, picker dates) and Template Builder (`template_builder_screen.dart`, `weekStart.add(...)`). On a device east of IST, local midnight of day D is still day D-1 in IST, so the template lands one day early. Read from the code, not reproduced (CI and the VPS run in IST; India is the only launch market).
**Why a UTC-midnight instant is not the fix by itself.** The method computes its week number as `date.difference(planStart).inDays ~/ 7 + 1` against a local-midnight `planStart` (`template_service.dart`, `WorkoutScheduleReadService.rawWeekNumberFor`), so a UTC instant shifts the week on a device west of UTC (Landing 2a plan review round 2, finding 1). The date and the week arithmetic have to move together, for all three routes.
**Same class, fixed where it was a one-line change.** Landing 2a (diagnose `7c2e91`) fixed the coach's hotel / regenerate / switch-goal writes and `swapExerciseInDay` / `shortenDay`, which hold an IST date string and do no week arithmetic (`utcDateOfIstDateStr` in `lib/core/utils/ist_date.dart`). The reschedule path was fixed earlier (`e8f4a3` finding 10).
**Done when.** `assignTemplateToDate` takes the IST day (or derives key and week from one IST date string) for all three routes, with a test that runs under a zone east of IST and one west of UTC.

## OI-546 — Template Builder save removes a template's days put there by SCHEDULE or the coach, and re-applies only the weekday pattern (lost at restore)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-30 · filed via mint_oi.sh from branch `coach-parity-l2b`

**What.** Read from the code on 2026-12-01 (Landing 2b build), not run on a device.
1. Every Template Builder save (`template_builder_screen.dart` `_saveTemplate`) first calls
   `cleanSyncTemplateSchedule(templateId)` (`template_service.dart`): from today to `plan_end` it unschedules EVERY
   day that holds this template (completed and `moved` rows are left), whoever put it there, and then re-applies only
   the weekday pattern in the Builder's own `assigned_days` for four weeks. A day the user put on the calendar with
   Train's SCHEDULE, or that the coach's `scheduleTemplate` wrote, is removed by any later edit of the template,
   including a rename or a change of one exercise.
2. `assigned_days` is not a cloud column (the push sends `id, user_id, name, workout_type, source, is_active,
   created_at, last_used_at`), so the restore drops it: after the next launch an edit-and-save unschedules the
   template's days and re-applies nothing.
3. `WorkoutRepository.createTemplate` (the coach's create) stamps `assigned_days: [weekday]` on a day when the model
   sent `assignedDays`, without scheduling anything. Opening such a template in the Builder and saving it then
   schedules four weeks of that weekday, which the user never asked for.
4. The one-name rule added by Landing 2b (`TemplateNames.takenBy`) reads this device's library. A template with the
   same name made on another device and not yet restored here is not seen; the cloud's `UNIQUE (user_id, name)` then
   refuses the second one's push on every pass (the behaviour that existed before the rule for every duplicate).

**Why not fixed in Landing 2b.** Points 1 to 3 are the same for templates from either route, so they are not a
coach/app difference, and the fix is a product decision (is the Builder's weekday pattern a schedule the template
owns, or a one-time convenience?). Point 4 needs a server-side answer at push time.

**Done when.** A save changes only the days the Builder's pattern itself put on the calendar (or the pattern is
removed in favour of SCHEDULE), `assigned_days` either survives a restore or is no longer read after one, the coach's
create no longer stamps a pattern it does not apply, and a name refused by the cloud is shown to the user.

## OI-547 — Reports This Week counts a sliding 7 days while Home's week strip is Monday to Sunday

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-01 · filed via mint_oi.sh from branch `coach-parity-l3a`

**What.** Reports' "This Week" tile and the 4-week bars count completed workouts in sliding 7-day windows (`workout_repository.dart:1036-1066`, `daysAgo < 7` = this week), while Home's week strip and header are the Monday-to-Sunday week (`home_provider.dart`, `calendarWeekProvider`). On a Wednesday, a Saturday workout counts in Reports' "This Week" but sits in last week's strip. App-vs-app, so outside the coach/app initiative's defect class (OI-538 Landing 3a plan section 1); Landing 3b's `this_week_workouts` snapshot key names which of the two it follows.
**Done when.** One week definition backs both screens, with a test that writes a workout on the previous Saturday and reads both counts on a Wednesday.

## OI-549 — Home's Today card reads a rest hybrid as a workout while the week strip and the day title read it as rest

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-01 · filed via mint_oi.sh from branch `coach-parity-l3a`

**What.** A rest hybrid (status `rest`, a workout type, no exercises; `DaySwapRules.isRestHybrid`) is drawn as rest by the week strip (`calendarDayStatusOf`, `lib/core/utils/calendar_day_status.dart`) and titled as rest by `DaySwapCopy.titleOf`, but Home's Today card tests the type only (`home_screen.dart:832`, `PlanEngineFlags.isRestDayConsideringLogged(type)`), so it shows the hybrid as a workout day. App-vs-app (OI-538 Landing 3a plan section 1); the coach snapshot follows the strip.
**Done when.** The Today card reads rest by the same rule as the strip, with a widget or provider test on a hybrid row.

## OI-551 — Remove the DISABLE_COACH_RECENT_ACTIONS_RULE switch once the Landing 3c device checks pass (OI-538)

- **Status**: OPEN
- **Blocked on**: the founder's device checks of Landing 3c on the next APK, after the ai-proxy / ai-media-proxy deploys (upstream_blocked; reopen_when: those checks pass). Pre-launch, testers only.
- **Verified**: never
- **Identified**: 2026-12-01 · filed via mint_oi.sh from branch `coach-parity-l3c`

CLAUDE.md 4.6 step 4: OI-538 Landing 3c (plan `docs/plans/2026-12-01-coach-parity-l3c-recent-actions.md`, diagnose a7e3c9) shipped the recent-actions prompt addendum ON with a server kill switch. Remove, in one batch: `isCoachRecentActionsRuleDisabled` and the `recentActionsRuleDisabled` parameter of `recentActionsAddendum` in `supabase/functions/_shared/write_claim_prompt.ts`, the `recentActionsOff` reads and the `recent_actions_rule=` log field in `ai-proxy/index.ts` and `ai-media-proxy/index.ts`, the switch rows in `supabase/functions/CLAUDE.md` and `docs/naming_conventions.md`, and the switch cases in `write_claim_prompt_test.ts`. The app side has no switch (plan 2.5).

## OI-539 — Supabase auth and database timed out for about 4 minutes on 2026-11-30 (17:44-17:49 IST): restore ops hit the 45 s ceiling, 5xx and 401s; cause not established

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-11-30, from the auth, Postgres and edge logs of that window and the founder's console log.
- **Identified**: 2026-11-30 · filed via mint_oi.sh from branch `oi526-teardown-gap`

Auth `GET /user` ended in `context deadline exceeded` / `unable to fetch records` after 10-34 s, repeatedly (about 12:12-12:19 UTC); Postgres logged `canceling statement due to statement timeout` and one `cron job 31 job startup timeout`; edge logs show 5xx at 12:14-12:16 UTC. In the app: restore ops hit the 45 s ceiling, `user_saved_meals` returned 504, `restore-user-snapshot` 500, `daily-snapshot` 546 `WORKER_RESOURCE_LIMIT`, and `log-client-error` answered 401 for a signed-in user (most likely its own `getUser` timing out: inferred, not traced). At 12:20 UTC: 33 of 60 connections, no lock waits. **Not established:** why it slowed. Same family as diagnose e8b4a1 (capacity) by symptom only.
**Done when.** The cause is established from the compute / IO graphs of that window, or it recurs with those graphs captured.

## OI-540 — Web sign-out leaves two console errors: day rollover runs while signed out (HiveUserSession not opened) and the Crashlytics identity clear throws a TypeError on web

- **Status**: OPEN
- **Blocked on**: the founder's step-9 device check (a web sign-out leaves neither console line; upstream_blocked, reopen_when: the bunched device checks of the sign-out programme pass). Pre-launch, testers only.
- **Verified**: 2026-11-30, console log of a clean one-tab sign-out on web 1.0.0+51.
- **Identified**: 2026-11-30 · filed via mint_oi.sh from branch `oi526-teardown-gap`

(1) After sign-out the day rollover ran with no session and logged `refillIfNewWeek failed` and `streak reckon failed`: `HiveUserSession not opened - cannot wrap user-scoped box` (`userBox`, `workoutBox`). Non-fatal. (2) `releaseDeviceSessionIdentity` (`lib/features/auth/providers/auth_provider.dart`) calls `FirebaseCrashlytics.instance.setUserIdentifier('')` guarded by `!kDebugMode` only, so on web it throws a TypeError (`[auth/releaseIdentity] Crashlytics clear failed`); OneSignal and RevenueCat beside it are guarded by `!kIsWeb`.
**Piece A (2026-12-02, branch `oi540-signed-out-rollover`, diagnose `d5f1c8`, plan `docs/plans/oi540-signed-out-rollover.md`; step 9 was split into A = this, B = OI-526 gaps 1 and 3, merged #393, C = the 20 s ceiling / OI-208).** (1) `DayRolloverObserver._doRolloverWithRef` and `reckonAndNotifyAfterRestore` return before any await while `HiveUserSession.currentOwnerFullId` is null and store nothing (not `last_known_date`), so the next sign-in's cold-launch rollover still runs. (2) One predicate, `crashlyticsAvailable` (`lib/core/utils/crashlytics_guard.dart`), now guards all five `FirebaseCrashlytics.instance` uses outside `main.dart` (`auth_provider.dart` unbind and bind, `error_telemetry.dart`, `app.dart`); the set is derived by `crashlytics_guard_test.dart`; the bind has a `.catchError`. Which trigger produced the founder's two console lines (resume, midnight timer, or something else) is NOT established; the code path is. A rollover already past the guard when a sign-out starts runs two local awaits into the wipe: since piece B the boxes serve empty and `MigratedKey.write` returns, so one non-fatal line at worst. **Done in code; device check pending.**
**Done when.** A web sign-out leaves neither line in the console.

## OI-552 — Remove the DISABLE_COACH_PARITY_TEXT_RULES switch once the Landing 3d-iii device checks pass (OI-538)

- **Status**: OPEN
- **Blocked on**: the founder's device checks 3-5 and 7 of Landing 3d (plan `docs/plans/2026-12-01-coach-parity-l3d.md`) on the next APK, after the ai-proxy / weekly-report deploys (upstream_blocked; reopen_when: those checks pass). Pre-launch, testers only.
- **Verified**: never
- **Identified**: 2026-12-01 · filed via mint_oi.sh from branch `coach-parity-l3d-iii`

CLAUDE.md 4.6 step 4: OI-538 Landing 3d-iii (diagnose e2b7d4) shipped the server texts that name what the app sends ON, with a server kill switch that maps every edited text back to its pre-3d-iii bytes. Remove, in one batch: `_shared/parity_text_legacy.ts` (the OFF strings and `isParityTextRulesDisabled`), `PARITY_MANUAL_OLD` / `withParityManualOff` and the switch read in `captainManual()`, `_shared/parity_declarations.ts` and the `parityTextRules` option of `runToolLoop`, the `antiFabricationRule(parityTextRules)` parameter, the `parityTextOn` read and the `parity_text_rules=` log field in `ai-proxy/index.ts`, the OFF goldens' use in `parity_text_rules_test.ts` and `date_fields_real_day_test.ts` (3d-v reads `isParityTextRulesDisabled()` too, in `captainPrompt("chat")` through `chatSuffixLines`, and added `CHAT_SUFFIX_LINES_OLD` and the `createCustomTemplate.askOnce` pair: remove them in the same batch), and the switch rows in `supabase/functions/CLAUDE.md` and `docs/naming_conventions.md`. Also in that batch: drop or re-point the `kLegacy` price pins in `test/contracts/server_constants_parity_test.dart` (`checkOtherPrices`, the `rupeeScan` list, three mutants), or that test goes red naming the missing file (4f-ii).

## OI-554 — Move the remaining WorkoutScheduleService shim callers to the split services and delete the shim

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-12-01 - by reading: the decoded Gate 50 pattern lists the callers below; the shim forwards each call unchanged (plan review checked the named-parameter defaults of `generateAndSchedule*`).
- **Identified**: 2026-12-01 · filed via mint_oi.sh from branch `gate50-pattern-decode`

`lib/core/services/workout_schedule_service.dart` is a `@Deprecated` re-export shim over the A2 split (read / write / swap / template services); its header leaves the caller migration and the shim deletion to later work, with no tracker until now. Callers (from the decoded Gate 50 patterns, diagnose c4e9a1): `onboarding_provider.dart`, `home_screen.dart`, `edit_profile_screen.dart`, `ai_snapshot_builder.dart`, `train/screens/train/screen.dart`, `train_provider.dart`, `workout_completion_bookkeeping.dart`, `auth_session_bootstrapper.dart` (read methods) and `tool_dispatcher.dart` (`swapExerciseInDay`, `shortenDay`). Those files are `allow_files` of the two `WorkoutScheduleService\.instance\.` patterns in `docs/sot_registry.yaml` until this OI moves them, so a NEW caller inside one of them is not caught (a new file is). **Done when:** no `WorkoutScheduleService.instance` call is left in `lib/`, the two `allow_files` lists are removed, and the shim is deleted (Gate 47's shim check updated).

## OI-555 — Remove the Cart Auditor reply-shape switch DISABLE_CART_REPLY_SHAPE_RULE and cart_reply_legacy.ts once the new reply is device-verified

- **Status**: OPEN
- **Blocked on**: upstream_blocked, reopen_when: the founder's device check of the new Cart Auditor reply (a PRO run shows a score ring, green / amber icons and swap lines)
- **Verified**: 2026-12-01 - by reading: the switch and `_shared/cart_reply_legacy.ts` exist (OI-553, diagnose `e5e737`).
- **Identified**: 2026-12-01 · filed via mint_oi.sh from branch `oi553-cart-reply-shape`

**What to remove.** `isCartReplyShapeRuleDisabled`, `cartPromptFor` / `cartBodyFor`'s OFF arm, `_shared/cart_reply_legacy.ts`
and its golden `_shared/testdata/cart_prompt_pre_oi553.json`, the OFF tests in `_shared/cart_reply_test.ts`, the
naming row and the `supabase/functions/CLAUDE.md` / SoT mentions. Keep `normalizeCartReply` (it guards every model
reply, not only the old shape).

## OI-556 — Remove the DISABLE_COACH_CHAT_SUFFIX switch once the Landing 3d-v device checks pass (OI-538)

- **Status**: OPEN
- **Blocked on**: the founder's device checks 6, 8, 9 and 10 of Landing 3d (plan `docs/plans/2026-12-01-coach-parity-l3d.md`) on the next APK, after the ai-proxy / ai-media-proxy deploys (upstream_blocked; reopen_when: those checks pass). Pre-launch, testers only.
- **Verified**: never
- **Identified**: 2026-12-01 · filed via mint_oi.sh from branch `coach-parity-l3d-v`

CLAUDE.md 4.6 step 4: OI-538 Landing 3d-v (diagnose c5e3a9) wired `captainPrompt("chat")`'s reply rules into every ai-proxy chat turn, made both ICBF workout asks one short question, and gave ai-media-proxy a 60-word lead, ON, with a server kill switch `DISABLE_COACH_CHAT_SUFFIX` (exactly `"true"`) that restores the bytes before 3d-v. Remove, in one batch: `isChatSuffixDisabled` and `MEDIA_REPLY_LEAD_OLD` in `_shared/parity_text_legacy.ts`, the `off` argument of `chatPromptHead` (`_shared/ai_proxy_prompt_parts.ts`; ai-proxy then calls `captainPrompt("chat")` for a chat turn), the `workoutAsk` option of `icbfLogInstructions` / `mediaIcbfLogInstructions` and `WORKOUT_ASK_OLD` (`_shared/write_claim_prompt.ts`; the new sentence becomes the block's own text, and the two `icbf_blocks_pre_*.json` goldens are re-captured or retired with OI-529 / the write-claim switch), `mediaReplyLead`'s `on` argument (`_shared/media_reply_lead.ts`), the `chatSuffixOff` / `mediaSuffixOff` reads and both `chat_suffix=` log fields, the OFF cells of `_shared/chat_suffix_test.ts`, and the switch rows in `supabase/functions/CLAUDE.md` and `docs/naming_conventions.md`. The suffix LINES' own OFF copy (`CHAT_SUFFIX_LINES_OLD`) and the `createCustomTemplate.askOnce` pair follow the text switch and go with OI-552.

## OI-558 — Founder observations 2026-12-01: custom foods cannot be viewed or edited, unknown macros save as zero, grams only, AI log ignores custom foods, no meal picker on food search, moving a logged meal is hard to find

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-01 · filed via mint_oi.sh from branch `food-logging-observations`
- **Sequencing**: founder 2026-12-01: file now, work on it after the present task board's work is done.
- **Evidence**: founder observations on web 2026-12-01; code read at `2c881b4d`. Item 1 matches the founder's report; items 2 to 6 are from the code, not run. The founder's screenshot of item 1 is still to come.
- **(1) Bug: a custom food cannot be viewed or edited.** Tapping a chip under YOUR FOODS calls `showCustomFoodSheet(context)` without the food (`lib/features/nutrition/widgets/your_foods_section.dart`, `_CustomFoodChip`), and the sheet has no edit mode, so a blank "Add Custom Food" form opens (defaults `1 serving`, `100` g, share off). That reads as lost data. Saving from it adds a second entry. The widget's doc comment promises edit, submit and delete; none is reachable from this chip.
- **(2) Unknown macros save as zero.** Only name and calories are required; blank protein, carbs, fat and fiber are stored as 0 and logged as 0 (`custom_food_sheet.dart` `_save`, `FoodLogNotifier.logFood`), so day totals under-count and nothing says "unknown". The form asks for values per 100 g, which is easy to read as per serving. Founder question: how should someone who does not know the macros add a food? Proposal, needs a founder decision: an "estimate with AI" fill from name plus serving, editable before saving (decide whether it spends an AI text-log unit); show unknown as unknown. **Step 6a (2026-12-04, branch `custom-food-values`, diagnose `6a7e2c`, bug class 2.188) FIXED the per-serving entry and the unknown value itself: the sheet takes values for ONE serving, a blank is unknown (a present null through the writer, the push and the restore), the Search row says "some values unknown", the log tap names them, the diet chart hides such foods. Still open under this item: the logged entry still counts an unknown as 0 (6d, OI-587), the "Estimate with AI" fill (6c), an approved food is not locked (4c, OI-588), the live deploy of `promote-community-item` (needs the founder's go).**
- **(3) Serving weight is grams only** (`custom_food_sheet.dart`, fixed `g` suffix and "NUTRITION PER 100g"). A drink such as coffee needs ml. Likely needs a stored unit (local row plus a cloud column). **Step 6b FIXED in code (2026-12-04, diagnose `7d3f9a`, bug class 2.189): a custom food or drink is measured in g or ml (local row key and cloud column `weight_unit`, a `G | ML` toggle in the sheet, the diet chart reads it through `isLiquidFood`, 1 ml = 1 g, no density).** Stated limits with their own rows: a logged ml entry still reads "250g" until step 6d (OI-587, extended to the unit); an ml food could not be shared until step 6e (OI-590; its Part 1, sharing and the review label, is merged, Part 2, the library column, the promotion copy and the coach, waits on the founder's go); the switch removal is OI-589; step 7 (AI food log and Coach) stores NO unit (no reader of a stored item's unit exists, `docs/plans/saved-food-values.md`): a resolved item's `quantity` text names it. The column was applied live 2026-12-04 (migration 200); the `promote-community-item` deploy (the 6a guard plus the 6b ml skip) still needs the founder's own go.
- **(4) AI text log ignores custom foods.** The client sends only the typed text (`AiBreakdownNotifier.analyse`), and the `food_text_analysis` branch of `supabase/functions/ai-proxy/index.ts` reads no user food: the model estimates from general knowledge. No `user_custom_foods` read in `ai-proxy` or `_shared`. Wanted: a typed custom food uses the user's saved values. **Step 7 FIXED in code (2026-12-05, branch `saved-food-values`, diagnose `e7b3d2`, bug class 2.191, plan `docs/plans/saved-food-values.md`): ONE server rule (`_shared/saved_foods.ts`) serves the AI tab (opt-in key `use_saved_foods`) and the coach `logMealByText`; the resolved item carries the saved values, the real grams and the unknown marker. DEPLOYED 2026-12-05 19:44 IST with the founder's go: `ai-proxy` v133 from `6889c887f` (89 of its 90 source files byte-identical to `main`, the 90th a type-only `types.ts` that the API serves empty; it also carries the merged 6d-iii manual sentence; rollback source `f2de6c127`, the commit the previous v132 matched file for file). NOT yet exercised by a user (the post-deploy log holds only the deploy's own probes): the founder's device check (log 'amul shake' on the AI tab and through the Coach) is bunched at the programme's end. No logged-item unit is stored (no reader of one exists). Open children: OI-622 (switch removal), OI-623 (suggestMeal question).**
- **(5) FIXED in programme step 5a (2026-12-03, diagnose `c5a9e3`): the Search tab's All and Recent lists now show a LOGGING TO slot chip.** Original report: no meal picker on food search. SEARCH tab, "All" and "Recent" lists (`log_food_modes/search_mode_body.dart`) log to `mealTypeProvider` with no control: the slot comes from the slot's own + LOG, or from the time of day when opened by LOG FOOD (`log_food_sheet.dart` `initState`). AI, scan and barcode have a picker; saved meals ask.
- **(6) Moving a logged food is hard to find.** It exists: tap the row in today's meals, then EDIT MACROS > MEAL SLOT > SAVE (`moveMealLog`). It moves one whole logged entry, so foods logged together move together. Wanted: an obvious move action, and moving one food out of a combined entry. **FIXED in step 5b (2026-12-04, branch `move-meal-item`, diagnoses `5b2d71`): a MOVE chip on every logged row and a long-press item open a sheet; one food of a combined entry can be moved alone (`moveMealItem`, the day total unchanged). Switch removal OI-584; no re-combine or undo of a split, OI-585 (product call).**
- **Related**: OI-212 (food search and custom foods), OI-557 (the shared food box copy).
- **Done when**: each of (1) to (6) is fixed or closed by a founder decision.

## OI-560 — Remove the telemetry re-send kill switch disable_telemetry_resend_fix and the old queue and drain bodies

- **Status**: OPEN
- **Blocked on**: one week of production telemetry without a `telemetry_resend_pass` / `telemetry_resend_entry` row. The founder skipped the airplane-mode device check of OI-559 on 2026-12-02 ("in real scenario nobody is going to turn their phone on airplane"), so it is no longer a blocker. Status stays OPEN.
- **Verified**: never
- **Identified**: 2026-12-01 · filed via mint_oi.sh from branch `oi559-error-resend`
- **What**: OI-559 shipped its fix behind `configBox['disable_telemetry_resend_fix']` (`SyncFlags.telemetryResendFixEnabled`, opt-out polarity). The switch can only be set from a debug build (OI-95), so it is not a field lever; the field rollback is a revert of the merge. Remove the switch, `SyncService._enqueueTelemetryFailure`'s and `drainTelemetryQueue`'s old bodies (the code after the "Kill switch engaged" comments), the two old-shape tests in `test/sync/telemetry_resend_sync_service_behavioral_test.dart` ('kill switch' group), its row in `docs/naming_conventions.md`, and the pins in `closeout_maintenance_test.dart` that name the old constants only if they are left unused.
- **Done when**: the switch and the old bodies are gone and the full suite is green. Record the ×2 review for the removal (CLAUDE.md 4.12.4 does not apply here, the fix was not shipped dark; 4.6 step 4 does).

## OI-561 — Remove the disable_cold_start_via_splash, disable_splash_container_reads and disable_late_tail_session_guard switches once the OI-545/OI-542/OI-563 device checks pass

- **Status**: OPEN
- **Blocked on**: the founder's device checks of the app-start fix (programme step 2, plan `docs/plans/oi545-web-start.md` section 6: iPhone Safari, Android Chrome and desktop, a saved sign-in opened at `/#/home` and `/#/restoring`, the friend's reopen-several-times flow), plus, for the third switch (OI-563), a start slower than 12 s with a saved sign-in on an empty store (cleared site data): after it, an address-bar navigation to a gated address ends at the restore screen, not onboarding, listed with the programme's other device checks at its end. Status stays OPEN.
- **Verified**: never
- **Identified**: 2026-12-02 · filed via mint_oi.sh from branch `oi545-web-start`
- **What**: OI-545 and OI-542 shipped behind two `configBox` switches (a third, `disable_late_tail_session_guard` read through `SplashScreen.lateTailGuardEnabled`, joined them with OI-563: remove it with the other two, with the `if (mayOpenSession)` wrapper and the `enabled` term of `lateTailMayOpenSession` it guards), both opt-out polarity (fix enabled unless the key is `true`): `disable_cold_start_via_splash` (`AppRouter.coldStartViaSplashEnabled`, read in `_authRedirect`) and `disable_splash_container_reads` (`SplashScreen.splashContainerReadsEnabled`, read once in `_initAndNavigate`). Both can only be set from a debug build (OI-95): they are not field levers, the field rollback is a revert of the merge. Remove, in one batch (CLAUDE.md 4.6 step 4): both switches and their getters, the new block in `_authRedirect` guarded by the first (the original early-return order stays), `_lateInitDisabled` and the `ref.read` arm of `_read` and of the advance call in `splash_screen.dart`, the switch-engaged cases of the tests (T2-5 kill-switch case, T4 case B), their rows in `docs/naming_conventions.md`, and the switch mentions in `lib/features/auth/CLAUDE.md` and `lib/core/services/CLAUDE.md`.
- **Done when**: all three switches and the old arms are gone and the full suite is green. The removal batch gets its own record.

## OI-562 — A refresh on the password-reset address with no recovery flag throws in ResetPasswordScreen.initState because Supabase was never started

- **Status**: OPEN
- **Blocked on**: the founder's device check of both password-recovery link shapes (the implicit-flow fragment and the PKCE `?code=` form) on the live site, listed with the programme's device checks at its end (upstream_blocked; reopen_when: that check is done). Status stays OPEN.
- **Verified**: 2026-12-02 · read from the code, not run: `ResetPasswordScreen.initState` (`lib/features/auth/screens/reset_password_screen.dart:50`) reads `Supabase.instance.client` and `AppRouter._authRedirect` returns null for `/reset` before anything starts the client, so a load or refresh on `/#/reset` with no recovery flag set throws there; the screen would have sent that user to `/sign-in` a frame later anyway (`:43-45`).
- **Identified**: 2026-12-02 · filed via mint_oi.sh from branch `oi545-web-start` while planning OI-545 (found by a plan reviewer)
- **What**: OI-545's fix leaves `/reset` and `/confirm` exempt from the cold-start redirect on purpose (a redirect would drop the `token_hash` of a confirm link, and the recovery link shapes cannot be device-checked in that batch). Fix options once the links can be checked: send a `/reset` with no recovery flag through the splash, or start the client in the screen as `ConfirmEmailScreen` does (`42a98d`).
- **Done when**: a refresh on `/#/reset` neither throws nor strands, and both recovery link shapes still reach the reset screen with a session, shown on the built app.

## OI-565 — user_progress.longest_gap_days: no reader since OI-538 4b-i; drop the push (sync_profile p_longest_gap_days) and the column

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: 2026-12-02 · `grep -rn longest_gap_days lib supabase/functions` on branch `l4b1-rank-rules` finds only the two pushes (`sync_profile.dart` `p_longest_gap_days`, both progress pushes) and comments; no Dart or TS reader.
- **Identified**: 2026-12-02 · filed via mint_oi.sh from branch `l4b1-rank-rules` (OI-538 Landing 4b-i, plan `docs/plans/2026-12-01-coach-parity-l4.md` 4b "Gap", diagnose `4b1e7d`)
- **What**: the MCPO gap gate read `progress.longest_gap_days` in the app and nothing writes it; since 4b-i both the app and the rank cron read `last_workout_date` in whole IST days (ruling e), so the column has no reader. The app still sends `p_longest_gap_days` in both progress pushes and migration 115's RPC GREATESTs it. Removing it touches the sync push (a catastrophic-tier file) and a schema column, so it is its own change: the push key first (an app build), then the RPC parameter and the column (a migration after every build that sends it is gone; pre-launch, so test accounts only).
- **Done when**: no client sends `p_longest_gap_days`, the RPC no longer takes it, the column is dropped, `backups/live_schema_columns.json` is regenerated, and a grep for `longest_gap_days` in `lib/` and `supabase/functions/` finds only history comments.

## OI-566 — Remove the OI-526 teardown kill switch disable_signout_teardown_hardening and its old branch

- **Status**: OPEN
- **Blocked on**: the founder's step-9 device checks (sign-out with a restore running on two tabs and on an iPhone; the web console shows no `Box not found` line during sign-out; signing in again works at once), bunched at the programme's end (blocked_on_user: the founder runs them; reopen_when: those checks are done). Status stays OPEN.
- **Verified**: never
- **Identified**: 2026-12-02 · filed via mint_oi.sh from branch `oi526-teardown-gaps`

CLAUDE.md 4.6 step 4: OI-526 piece B (diagnose `c4e7a9`, plan `docs/plans/oi526-teardown-gaps.md`) shipped one kill switch, `migrationBox['disable_signout_teardown_hardening']`, default OFF (fix ON). It restores the old wipe order (owner cleared after the box loop, `HiveUserSession.isSessionWipeRunning` never true, so every reader term is inert) and the old same-owner no-op (no box repair). Remove in ONE batch, after the founder's device checks of step 9 (the programme bunches them at its end): `HiveUserSession.hardeningSwitchKey`, `_hardeningOff`, `_refreshHardeningSwitch`, `debugResetHardeningCacheForTests`'s cache half, the `ownerFirst` branch's else path in `_deleteAllFilesForCurrentUserLocked`, the `!_hardeningOff` terms in `_openForUserLocked` and `ensureOpenedForCurrentSession`, T7 / T7b / T12 / T15 of `session_wipe_owner_first_behavioral_test.dart` and `hive_session_same_owner_repair_behavioral_test.dart`, the `debugResetHardeningCacheForTests()` calls in both new test tearDowns, the kill-switch sentence in the `hive_deletion_and_session_helpers` registry note, the `reason:` text of T9' in `hive_web_signout_wipe_behavioral_test.dart`, and the switch's rows in `docs/naming_conventions.md` and `lib/core/services/CLAUDE.md`. The `_closeAllLocked` try/catch + `finally` and the `_openRoot` hoist are NOT behind the switch and stay.

**Added by OI-526 piece C1 (the same switch turns the late-teardown gate off; the GATE stays, only its switch goes):** remove `HiveUserSession.isSignOutHardeningOff`, the `gateOff` local in `AuthNotifier._teardown` (the two callbacks are then always passed: `stillCurrent: gate.clearStillCurrent` / `gate.wipeStillCurrent`), the `if (!gate.off)` branch of `AuthNotifier._stepMayRun` (the decisions then always run), the `&& !_hardeningOff` term of the wipe's in-lock check in `_deleteAllFilesForCurrentUserLocked`, the switch cases (`5 the kill switch ENGAGED` in `signout_late_teardown_gate_behavioral_test.dart`, `the kill switch ON` in `session_wipe_superseded_behavioral_test.dart`), the `HiveUserSession.debugResetHardeningCacheForTests()` calls in those two tests' `tearDown`s, and the switch sentences in the `sign_out_late_teardown_gate` registry concept (`class_constraints`), the late-teardown row of `lib/core/services/CLAUDE.md` and the `AuthSessionEpoch / TeardownGate` row of `docs/naming_conventions.md`. `TeardownGate.off` is removed too (the gate then always asks). NOT removed: `AuthSessionEpoch` and its attach (never switch-gated), `sessionOpenGeneration`, `TeardownGate`, `_stepMayRun`, the start capture, the two callback parameters.

**Added by OI-208 piece C2 (the same switch restores the old outcome-less path; the outcome machinery stays):** remove `hardeningOff` from `runSignOutBounded` and its early return, classifier rule 1 (`if (hardeningOff) return SignOutVerdict.completed;`) and the `hardeningOff` argument of `classifySignOut`, the `hardeningOff: gate.off` argument in `AuthNotifier._performSignOut`, the `h) the kill switch restores the old path` test in `signout_outcome_behavioral_test.dart`, the `1 the kill switch` row, the `hardeningOff` loop of the exhaustive test and the `the kill switch: the old path` flow in `sign_out_runner_test.dart`, and the switch sentence in the `sign_out_outcome` registry note. NOT removed: the outcome, the classifier, the runner, the recovery, the run token, `TeardownGate.skippedSteps`.

## OI-567 — Twin exercise-log rows share one cloud row: content and PR flag (legacy-key and case twins, OI-538 4e-i-b2 scope)

- **Status**: OPEN
- **Blocked on**: founder decision (2026-12-03, OI-538 4e-i-b2b-ii): accept the unknown-name residual (a) at launch, or build a server-side canonical cloud key as its own landing (catastrophic tier). Plan section "4e-i-b2b-ii v1.1".
- **Verified**: never
- **Identified**: 2026-12-03 (IST; mint_oi.sh wrote the UTC day 2026-12-02) · filed via mint_oi.sh from branch `l4e1b-app-pr-flag`

OI-538 Landing 4e-i-b1 (diagnose `4e1b1a`, plan `docs/plans/2026-12-01-coach-parity-l4.md` round 7 G1 and round 9 K3/K4/L6). Two device rows of one exercise on one workout day can reach the cloud as ONE row or as two rows the server reads as one:

1. **One exact name under two Hive keys** (a legacy-formula key and the canonical `exlogKey`, same day, same set count): both push to the same natural key `(user_id, workout_log_id, exercise_id, set_number)`, so the last write wins and the cloud holds one twin's CONTENT, whichever pushed last. A different set count is a different natural key; migration 155's `single_live` trigger (exact-case `exercise_id`) then tombstones the other live sibling.
2. **Case twins** ("Bench Press" / "bench press", or a trailing space): two natural keys (exact-case), but `liveSummaryRows` keys `(user, workout_log_id, lower(exercise_id))`, untrimmed, and picks the highest `set_number`, then the highest id, so the server reads one of them.

b1 makes the FLAG agree: `exlogTwinPrFlags` ORs the rule's flag over every row of one reader key, so whichever twin the reader picks carries the day's flag. The CONTENT is still one twin's (the weights, reps and sets the coach and the weekly report read). `ExlogKeyMigrator` (v8) merges legacy-key twins and case / whitespace twins that share a `date` once per device (its group key is `exlogKey(date, name)`, which lowercases and trims the name; corrected in 4e-i-b2a-i, round 4 seat 8); twins written after that run, or with different `date` fields, are not merged.

Scope: carried into 4e-i-b2 (the device readers), where the device side's view of one exercise per day is decided. Pre-launch: every account is a test account.

**4e-i-b2b (2026-12-03, diagnose `b2b6c1`, plan sections "4e-i-b2b v2" to "v2.2").** The case-twin PRODUCER for KNOWN exercises is removed: `logExercise` now stores the canonical spelling (the one library or own custom-exercise name equal under `exerciseNameKey`), so a coach-draft log and a Train log of one exercise keep one stored name and one cloud `exercise_id`, on one device and across devices (switch `disable_exlog_canonical_name`). No cloud delete was built: five plan-review rounds showed that a device-side tombstone of an old spelling reaches rows other devices pushed. Live at the build (2026-12-03): 289 live rows, 8 accounts, 0 twin groups, 0 ids with outer spaces, 0 rows differing only by case from `exercise_library`. Item 1 (legacy-key twins) needs a pre-v8 build: `verified_clean` for real users (no store build was ever pre-v8; CLAUDE.md section 1). **Still OPEN (scope now):** (a) names the library and the user's customs do not know (an unresolved coach id, a retired library name, a custom not yet restored): case variants logged the same day still rename the row and leave the old spelling's cloud row live; (b) a device on an older build logging a case variant the same day; (c) the one-time rename on upgrade of a row stored before the build in a non-canonical spelling (0 such rows live today). Decided on the board's b2b-ii row, before b3: a server-side canonical cloud key for those names, or a founder call to accept.

**4e-i-b2b-ii (2026-12-03, plan section "4e-i-b2b-ii v1.1"):** decided with no build. (b) mixed builds:
`verified_clean` for real users (the first store build carries b2b; stale web tabs are test accounts today). (a)
unknown names: two device-side mechanisms (b2b v1.x, b2b-ii v1 sticky + aliases) failed review because no device can
tell which spelling the other surfaces hold (56 retired library ids have no alias; templates can carry coach text; an
unreadable box hides known names); the remaining fix is a server-side canonical cloud key, a founder decision. Live:
0 twin groups of 289 rows.

## OI-571 — Pin the owner token on the guarded RPC push sinks (merge_target_history, raise_coach_chat_cleared_at, nutrition_slot_put/delete, lock_coach_extraction_fields): getSession window after the owner check (OI-564 sibling)

- **Status**: OPEN
- **Blocked on**: the founder's scheduling, no technical blocker (OI-564 scope call 2026-12-03: asked "Add the notification-preferences fix to this batch?", answered "Yes, add it"; only that one sink joined OI-564)
- **Verified**: 2026-12-03 · read from the code (OI-564 plan section 3b; `grep -rn "\.rpc(" lib/` = 16 lines in 7 files): each SQL function keys the row on `auth.uid()` (latest definitions: migrations 190, 177, 181, 148), and each Dart caller checks the owner right before the send (`ownerChangedSince` in `sync_profile.dart`, `stale()` in `nutrition_slot_engine.dart`; none in `user_repository.dart` `lock_coach_extraction_fields`)
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `oi564-push-snapshot-owner`
- **What**: the owner check passes, then the supabase SDK picks the token inside `AuthHttpClient.send` after `await getSession()` (which can itself refresh). An account swap landing in that await sends user A's payload (target history, chat-clear marker, a nutrition slot, coach lock flags) under user B's token, into B's row. Same class as OI-564 (diagnose `c5e8a2`). Fix: pin A's token on the request with postgrest `setHeader('Authorization', ...)`, read by a helper like `SyncService._ownerBearerFor`; `lock_coach_extraction_fields` also needs an owner check.
- **Done when**: each of the five RPC sends carries the pinned token of the user whose data it holds (or skips), proven per sink by a loopback test that swaps the auth session after the pin and reads the `Authorization` the server received (mutated).

## OI-572 — AI coach chat / chatWithMedia / predict send A's message under B's token and write B's reply into A's chat on a mid-flight account swap (OI-564 sibling)

- **Status**: OPEN
- **Blocked on**: the founder's scheduling, no technical blocker (OI-564 scope call 2026-12-03, as OI-571)
- **Verified**: 2026-12-03 · read from the code (OI-564 plan section 3, rows 4-5): `ai_service.dart` `chat`, `chatWithMedia` and `predict` go through `callFunction`, which takes the token at send time; the coach call can last up to ~75 s
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `oi564-push-snapshot-owner`
- **What**: a swap during a coach call posts A's message and snapshot under B's token (B's quota, B's server-side history) and the reply is then written into whichever chat is open. Fix: pin the sender's token (`callFunction(..., headers: {'Authorization': ...})`, the OI-564 pattern) and re-check the owner before writing the reply.
- **Done when**: a loopback test swaps the session mid-call and shows the request carried A's token and B's chat received nothing (mutated).

## OI-573 — verifyFromServer, Play Billing / paywall promo / referral / onboarding redeem, issue_referral_code and assessBodyComposition act on whichever account's token is current at send (OI-564 sibling)

- **Status**: OPEN
- **Blocked on**: the founder's scheduling, no technical blocker (OI-564 scope call 2026-12-03, as OI-571)
- **Verified**: 2026-12-03 · read from the code (OI-564 plan section 3, rows 7, 8, 10, and 3b `issue_referral_code`)
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `oi564-push-snapshot-owner`
- **What**: `subscription_service.dart` `verifyFromServer` can write A's PRO answer into B's store (or downgrade B); the redeem / promo / referral calls and `assessBodyComposition` (A's photo) spend or act on B's account after a swap. Fix: capture the owner at entry, pin its token on the send, re-check the owner before any write of the answer.
- **Done when**: each call site carries the starting account's token or skips, and `verifyFromServer` never writes into another owner's store, each proven by a swap test (mutated).

## OI-574 — consume-day-swap, the weekly report fetch and delete-account send under the token current at send, not the account that started them (OI-564 sibling)

- **Status**: OPEN
- **Blocked on**: the founder's scheduling, no technical blocker (OI-564 scope call 2026-12-03, as OI-571)
- **Verified**: 2026-12-03 · read from the code (OI-564 plan section 3, rows 3, 11, 12)
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `oi564-push-snapshot-owner`
- **What**: `day_swap_allowance.dart` spends B's swap unit for A's swap; `reports_screen.dart` caches the report under a key in the shared configBox; `delete_account_screen.dart` relies on the server refusing (defence in depth). Fix: the OI-564 pin and an owner re-check before any local write of the answer.
- **Done when**: each sends the starting account's token or skips, proven by a swap test per site (mutated).

## OI-575 — daily-snapshot server owner binding: client sends owner_uid, the Edge Function answers 409 on a token mismatch; make owner_uid required at store launch (OI-564 Part B)

- **Status**: OPEN
- **Blocked on**: an Edge Function deploy needs its own founder go (CLAUDE.md 4.3); the "required" step reopens at store launch (old builds that omit the field are test accounts only until then)
- **Verified**: 2026-12-03 · read from the code: `supabase/functions/daily-snapshot/index.ts` takes the user from `getUser(token)` and nothing in the body names the owner
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `oi564-push-snapshot-owner`
- **What**: the server-side mirror of OI-564's client pin, the only protection against a future client path that omits the pin. Design (OI-564 plan section 2, Part B): the client adds `owner_uid: userId`; a pure exported `ownerMismatch(bodyOwnerUid, tokenUid)` (true only for a non-empty string that differs) runs right after the body parse and before the existing-row read and the upsert, answering `409 {"error":"owner_mismatch"}` with the CORS and JSON headers of the 400/401 branches; absent = accept until launch; env kill switch `DISABLE_SNAPSHOT_OWNER_BINDING`. Client: an `on FunctionException` 409 branch in `pushSnapshotNow` logs the skip and does not report a failure.
- **Done when**: Deno tests of `ownerMismatch` (match, mismatch, absent, empty, non-string) plus a position pin; the client 409 branch tested and mutated; deployed with the founder's go (`deno check --node-modules-dir=none`, emit_payload + deploy_via_api); at store launch the field becomes required.

## OI-576 — Remove the OI-564 kill switch disable_owner_token_pin and its unpinned branches

- **Status**: OPEN
- **Blocked on**: the founder's phone check of OI-564 (with sync running, sign out and sign in as a second account; the second account's coach and notification settings show none of the first account's data); blocked_on_user, reopen_when that check is done. Status stays OPEN.
- **Verified**: never
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `oi564-push-snapshot-owner`
- **What**: CLAUDE.md 4.6 step 4. OI-564 (diagnose `c5e8a2`) shipped `configBox['disable_owner_token_pin']`, default OFF (pin ON). Remove in one batch: `SyncService._ownerTokenPinDisabled`, the `if (!_ownerTokenPinDisabled)` wrapper in `pushSnapshotNow` (the pin always runs, `ownerAuth` non-null), the `if (_ownerTokenPinDisabled) { await rpc; }` branch in `sync_profile.dart` `_syncUserPreferences`, tests T8 and P4 of `test/sync/owner_token_pin_behavioral_test.dart`, and the switch's rows in `docs/naming_conventions.md`, `lib/core/services/CLAUDE.md` and the `owner_token_pin` registry concept.
- **Done when**: `grep -rn disable_owner_token_pin lib/ test/ docs/` finds only history text, and the remaining tests of that file pass.

## OI-569 — Stop hook blocks ending a turn while an approved programme step is still open (no stopping mid-programme, rule 23)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `community-pull-own-rows`, on the founder's request ("Can we enforce this everytime in our discipline? ... i would like an OI for this").
- **Symptom (2026-12-03)**: after step 3 merged, the agent ended its turn with a status message while approved programme steps (3b, 4 to 7) were still open, with no blocker. The founder had to ask "why did you stop". CLAUDE.md section 4.4 rule 23 ("No stopping mid-batch") and 4.2 already forbid it, but nothing checks it: the only Stop hook (`scripts/batch_close_hook.dart`) looks at unpushed commits and the section 5 checklist, never at whether approved work remains. The programme's remaining steps live in prose (`docs/plans/2026-12-01-signout-foodlog-followups.md`, a memory file, the task board), so no script can read them.
- **Fix shape**: (1) a machine-readable queue, `docs/programmes/active.yaml` (or one file per programme), each step `status: todo | doing | done | blocked_on_user | upstream_blocked` with `blocker:` text required for the last two and `approved_by:` / `approved_on:` naming the founder's message; the programme plan doc points at it and a gate (`scripts/check_*.dart`, rule 24: mutation-proven, ledger entry) checks the file's shape and that a `done` step names its merge commit. (2) A second Stop hook (or a second leg of `batch_close_hook.dart`) that, when the queue has an approved `todo` / `doing` step and no `blocked_on_user` ahead of it, BLOCKS the stop with a reason naming the next step, unless the agent's last message ends in a genuine question to the founder (the hook cannot judge that, so the escape is the queue: set the step `blocked_on_user` with a reason, which the hook reads). (3) Same safety contract as `batch_close_hook.dart`: `stop_hook_active` short-circuits (no infinite loop), a consecutive-block cap (3), kill switch `.claude/.programme_stop.disabled`, every error path exits 0.
- **Limits, stated up front**: the queue is self-attested, like the section 5 checklist, so an agent can mark a step `blocked_on_user` to escape; the gate can only require that a blocker text exists and that the founder-approval field names a real message, not that the block is genuine. The hook cannot see a stop caused by context exhaustion or a harness permission wall. It reduces the failure from "silent" to "visible in the queue file and the diff", it does not make it impossible.
- **Done when**: the queue file exists for the sign-out/food-logging programme; the hook blocks a Stop in a fixture session with an open approved step and passes with all steps done or blocked; tests mutate the hook (remove the `stop_hook_active` guard, ignore `blocked_on_user`, ignore the kill switch) and each reddens one; CLAUDE.md section 5 / rule 23 and `docs/architecture/hooks.md` describe it; the founder confirms it on a real session.

## OI-570 — Remove the community pull kill switch disable_community_pull_removal and the old pull body

- **Status**: OPEN
- **Blocked on**: one released build with the removal on and no rollback, and the founder's step-3 / 3b device checks (a second account on one device never sees the first account's food or exercise), listed with the programme's other device checks at its end. Status stays OPEN.
- **Verified**: never
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `community-pull-own-rows`
- **What**: OI-568 shipped its fix behind `configBox['disable_community_pull_removal']` (`SyncFlags.communityPullRemovedEnabled`, opt-out polarity): `SyncService.syncCommunityItems` returns first thing. The switch can only be set from a debug build (OI-95), so it is not a field lever; the field rollback is a revert of the merge. Setting it re-opens the exercise leak. Remove, in one batch (CLAUDE.md 4.6 step 4): the switch, its getter and its row in `docs/naming_conventions.md`; the old body of `syncCommunityItems` (both legs, the paging, the `last_community_sync` stamp, the ceiling event) and the method's call at `sync_service.dart:1189` with its public-API snapshot entry; `EquipmentVocab.normalizedEquipmentRow` (its one caller was the old body) and its tests in `community_equipment_normalize_behavioral_test.dart`, plus `disable_community_equipment_normalize`; the pull's tests in `test/sync/restore_legacy_paging_behavioral_test.dart` (the community group and the setUp key) and the "KILL SWITCH ON" test of `community_pull_own_rows_behavioral_test.dart`; the pull's `community_equipment` and paging notes in `docs/sot_registry.yaml`; the `_declined` entry for `equipment_vocab.dart` in `blast_radius_sync_engine_platform_test.dart` (plan review round 1 did NOT verify how that test reacts to a stale entry: run it); the `isLibraryRow` community branches in the readers become dead code and are removed in the same batch. The one-shot delete in `SeedService` (`_removePulledCommunityCopies`, flag `community_pulled_copies_removed_v1_done`) stays: it is hygiene for devices that updated late.
- **Done when**: the switch and the old body are gone and the full suite is green. The removal batch gets its own record (CLAUDE.md 4.6 step 4 applies; 4.12.4 does not: the fix was not shipped dark).

## OI-578 — Remove the custom-food edit sync switch disable_custom_food_edit_sync and the old projection and restore bodies (programme step 4a)

- **Status**: OPEN
- **Blocked on**: the founder's device check of the custom food view and edit (programme step 4a: tap a custom food, the prefilled sheet opens, a changed value survives an app restart and shows in the Search tab), listed with the programme's device checks at its end. Status stays OPEN.
- **Verified**: never
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `custom-food-manage`
- **What**: programme step 4a shipped two sync-side changes behind `configBox['disable_custom_food_edit_sync']` (`SyncFlags.customFoodEditSyncEnabled`, opt-out polarity): `_projectCustomFood` never sends `approved: false` (the local value is a default nothing writes back, and sending it after an edit overwrote a cloud `approved: true`), and `_restoreCustomFoods` skips a cloud row whose id any local food key already holds and stamps `type: 'food'`. The switch can only be set from a debug build (OI-95), so it is not a field lever; the field rollback is a revert of the merge. Remove, in one batch (CLAUDE.md 4.6 step 4): the switch, its getter and its row in `docs/naming_conventions.md`; the `|| !SyncFlags.customFoodEditSyncEnabled` term in `_projectCustomFood` and the `editSync` locals in `_restoreCustomFoods` (the new behaviour becomes unconditional); the switch-set cases of `test/sync/custom_food_edit_sync_test.dart` and the `disable_custom_food_edit_sync` mutants' proof lines; the registry entry's switch mention.
- **Done when**: the switch and the old arms are gone and the full suite is green. The removal batch gets its own record (CLAUDE.md 4.6 step 4 applies; 4.12.4 does not: the change was not shipped dark).

## OI-580 — Custom food delete does not reach another device: no tombstone, a second device re-pushes the food (step 4b residual)

- **Status**: OPEN
- **Blocked on**: a product call by the founder (whose delete wins across devices; a tombstone column or a server-side signal). Its sibling OI-579 (edits) is built and closed; this one stays a separate decision. Status stays OPEN.
- **Verified**: never
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `custom-food-delete`
- **What**: Programme step 4b deletes a custom food with a real `DELETE` (no tombstone column on `user_custom_foods`). Another device that still holds the food keeps it; it re-pushes it (a whole-row upsert) when its fingerprint changes (an edit), which re-creates the cloud row, and then the deleting device brings the food back at its next restore (its drained-id set is in memory only). A restore never removes a local food. Not a regression: before 4b no delete existed.
- **Done when**: a chosen cross-device delete rule is built (a tombstone or a delete signal that a restore on another device applies), with a two-device test (real Hive, paging stub): delete on device 1, restore and edit on device 2, the food stays gone everywhere.

## OI-581 — A custom food delete leaves its community votes, and a same-name re-create inherits them (step 4b residual)

- **Status**: OPEN
- **Blocked on**: a product call by the founder (whether a delete must also remove the votes, or a re-create must mint a fresh id). Status stays OPEN.
- **Verified**: never
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `custom-food-delete`
- **What**: `community_reviews.item_id` is a plain uuid with no foreign key (live 2026-12-03), so deleting a shared food from `user_custom_foods` leaves its votes; a re-create of the same name mints the SAME v5 id and inherits them. Found in the step 4b plan.
- **Done when**: the founder decides whether a delete should also remove the votes (a server-side cleanup) or a re-create should mint a fresh id; then it is built and tested.

## OI-582 — A failed custom food cloud delete is retried only at the next launch or custom write: no sweep re-sends delete_custom_food (step 4b)

- **Status**: OPEN
- **Blocked on**: the founder decides whether a failed cloud delete retrying only after a relaunch or the next custom write is acceptable for a rare action, or the retry controller must re-send it on reconnect (a platform-tier change to `SyncRetryController` and the sweep). Status stays OPEN.
- **Verified**: never
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `custom-food-delete`
- **What**: A failed cloud delete (`delete_custom_food`) stays queued and is retried only at the next launch or custom write: it is in `kNotSweptOpTypes` (no sweep re-sends it) and `SyncRetryController` does not arm on it. A permanently failing entry reports once per pass and is never dropped (the sibling template and exercise-log drains behave the same). Found in the step 4b plan.
- **Done when**: either the retry controller re-sends `delete_custom_food` (with the sweep forcing test updated) or an attempt/age cap with a user-visible outcome is decided; tested.
- **Also carried here (plan v4, review round 3)**: a bare `.timeout` does not cancel a request (B-pass fold 2026-12-03: every request is now also aborted at the SDK level, so the window is narrowed to a request already on the wire, not eliminated), so a timed-out upsert of a food can still land after its DELETE (the cloud row returns; the next restore after a relaunch brings the food back, the drained-id set being memory-only) and a timed-out DELETE can land after a re-create's upsert (the new food's cloud row is lost; local data stays); a create or edit whose `cancelFor` succeeded but whose put then throws has cancelled a delete the user made (two failures); a dead network holds the custom-items slot up to N x 20 s and `checkAndSync` awaits that pass before `pushSnapshotNow`. None can be tested deterministically (a stuck socket).

## OI-583 — Remove the custom food delete switch disable_custom_food_delete and the old unserialised sync body (programme step 4b)

- **Status**: OPEN
- **Blocked on**: the founder's device check of delete (programme step 4b), listed with the programme's device checks at its end. Status stays OPEN.
- **Verified**: never
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `custom-food-delete`
- **What**: Step 4b ships behind `configBox['disable_custom_food_delete']` (`SyncFlags.customFoodDeleteEnabled`, opt-out polarity, debug builds only, OI-95): no delete action, no drain, no slot (the old unserialised `_syncCustomItems` body), restore and create/edit as before. Remove, in one batch (CLAUDE.md 4.6 step 4): the switch, its getter and its row in `docs/naming_conventions.md`; the old body behind it; the switch-set cases of the tests; the registry mention.
- **Done when**: the switch and the old arm are gone and the full suite is green; the removal batch gets its own record.


## OI-584 — Remove the disable_move_meal_item switch (per-food move) once the step 5b device check passes

- **Status**: OPEN
- **Blocked on**: the founder's device check of programme step 5b (log a two-food meal by AI, tap MOVE, move one food, the day total is exactly unchanged, relaunch unchanged)
- **Verified**: never
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `move-meal-item`
- **What**: step 5b (OI-558 item 6) shipped the per-food Move behind `configBox['disable_move_meal_item']` (`MoveMealFlags.perFoodEnabled`, `lib/features/nutrition/services/move_meal_flags.dart`, opt-out polarity, default ON). Set, the sheet shows no scope list and moves whole entries only through `moveMealLog`. The switch is local only (no remote lever, cleared at sign-out); the field rollback is a build whose getter returns false.
- **Done when**: the switch, the flag class and the scope-list branch in `move_meal_sheet.dart` are gone, `moveMealItem` is the only per-food path, and the full suite is green. CLAUDE.md 4.6 step 4 applies: the removal batch carries its own record.

## OI-585 — A split of a combined meal cannot be re-combined or undone in one step (product call: re-combine action or undo)

- **Status**: OPEN
- **Blocked on**: the founder's product call (a re-combine action, an undo of a split, or leave as is)
- **Verified**: never
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `move-meal-item`
- **What**: step 5b (OI-558 item 6) moves ONE food out of a combined entry into a NEW entry of another slot (its own `entry_id`). Moving the food back creates another entry in the original slot (the OI-493 collision merge is gone, two entries stay two), so the user ends with two entries, not the original combined one. Both are valid and the day total is unchanged. Plan `docs/plans/move-meal-item.md` 3.5: an undo was designed in v2 and removed after plan review round 2 (every rule that made it safe was a new mechanism: compare both post-split rows whole, an expected key, the delete-undo owner pattern, an undo seam, a `clearUndoStash` edit); a design that is simpler than the v2 stash would be a merge of two same-day entries by id.
- **Done when**: the founder decides; if a re-combine or an undo is wanted it gets its own plan with the x2 review.


## OI-586 — Remove the disable_custom_food_unknown_values switch (programme step 6a) and the old blank-saves-as-zero writer and omit-null projection bodies

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `custom-food-values`
- **What**: programme step 6a (`docs/plans/custom-food-values.md`) ships behind `configBox['disable_custom_food_unknown_values']` (`SyncFlags.customFoodUnknownValuesEnabled`, opt-out polarity, debug-set only per OI-95: the field rollback is a revert of the merge). Remove, in one batch (CLAUDE.md 4.6 step 4): the switch and its getter, the writer's coercion of a null macro to 0, the projection's old `!= null` body, the engaged-switch cases of the tests, its row in `docs/naming_conventions.md` and the mentions in `lib/features/nutrition/CLAUDE.md` and `lib/core/services/CLAUDE.md`.
- **Done when**: the switch and the old bodies are gone and the full suite is green; the removal batch gets its own plan-review record. Reopen trigger for starting: the founder's device check of 6a (a blank value reads unknown, survives a restore, clears the cloud column).

## OI-587 — Programme step 6d: a logged meal entry remembers which values were unknown and shows them as unknown (stored marker on the meal item)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `custom-food-values`
- **What**: (PROGRESS 2026-12-05, programme step 6d-i, branch `custom-food-logged-values`: DONE: the entry remembers which values were unknown (`unknown_fields` on the entry, `unknown` on each item, present only when non-empty) through the logger, delete + undo, saved-meal relog, split / move, append, edit and the three Edit Macros save routes; the Edit Macros sheet shows an unknown value with a caption and a blank + hint, an untouched unknown field is never rewritten, a typed value clears it; bug class 2.190; the switch removal is OI-617. 6d-ii DONE (PROGRESS 2026-12-05, programme step 6d-ii, branch `custom-food-slot-carry`: the slot sync carries the markers in BOTH directions as the cloud entry keys `u` and `ui`, both sets are signed, the fake server deep-copies; an older build's slot push still strips them, ledgered `upstream_blocked` until the store launch; bug class 2.190's sync instance). 6d-iii DONE in code (PROGRESS 2026-12-05, programme step 6d-iii, branch `coach-unknown-marker`: `meals_today` rows carry `unknown_fields` (the entry set, only when non-empty), one manual sentence (`PARITY_MANUAL_NEW.unknownValues`, a parity pair with an empty OFF text) says the number counts only the foods with a known value, the `fn:ai-proxy` row in `coach-one-rule.md`; bug class 2.190's reader instance). The live `ai-proxy` deploy of the manual sentence is DONE (2026-12-05 19:44 IST, v133, the founder's go); REMAINING under this OI: the founder's device check. THE UNIT WAS NOT WRITTEN (no screen prints a stored item's unit, so a unit written now has no reader; step 7 reviewed this and stores none either, `docs/plans/saved-food-values.md`). Original text follows.) (EXTENDED by programme step 6b, 2026-12-04: the entry also remembers the UNIT. Until this step a logged ml entry reads "250g" on the entry tile (`food_item_tile.dart:63`) and in the coach's meal view (`coach_meal_items_view.dart:99`) and `meals_today`: the number is right, the unit word is not. The one marker on the meal item carries the unit AND the unknown values, and every reader that copies or shows items keeps it, including the coach readers by the coach-and-app one-rule decision.) founder decision 1 (2026-12-01): "A blank value is shown as unknown, never as zero." Programme step 6a covers the food's own surfaces (sheet, Search row, diet chart exclusion) and warns at the log tap, but `FoodLogNotifier.logFood` still counts an unknown value as 0 in the logged entry and the entry does not remember it. Step 6d: the meal item carries a marker of which values were unknown (written only when non-empty, so every other row stays byte-identical), the card and the entry sheet show those values as unknown, and every writer or reader that copies items keeps it (`splitMealRows` / `moveMealItem`, `editLog`, the slot sync payload and merge, restore, the coach `meals_today`). Own plan, x2 review, B-pass.
- **Done when**: a food logged with an unknown protein shows protein as unknown on its card after a relaunch, a move or split (DONE in 6d-i: the entry key and the Edit Macros sheet; the entry card and tile still show the number, 0, by design), and a restore on a second device (DONE in 6d-ii: `u` / `ui` and the signature); the coach says so (DONE in 6d-iii; live since the `ai-proxy` v133 deploy of 2026-12-05); the day total still counts 0 for it (kept); a food logged in ml reads "250 ml" on its card, in the entry sheet and to the coach (step 7).

## OI-588 — Programme step 4c: lock a community-approved custom food (founder decision 4): cloud approved reaching the device on restore, read-only sheet

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `custom-food-values`
- **Founder decision (2026-12-06)**: asked again whether the owner may delete their own copy of an approved food; the founder answered that it is decided later (`blocked_on_user`, the lock stays as merged; my recommendation above stands: keep the edit lock, let the owner delete their own copy).
- **What**: founder decision 4 (2026-12-01): a community-approved food is locked (it is the same `user_custom_foods` row other users read). Step 4a keeps an approved food approved on an edit (`submittedAfterEdit`) but does not lock it, and the device does not reliably know a food is approved: the local `approved` is only true on a freshly restored row, `_restoreCustomFoods` skips a held id so the cloud `approved` never reaches an existing row, and the push omits `approved: false`. Step 4c also guards the approval itself: the live trigger `trg_auto_approve_community` (AFTER INSERT on `community_reviews`) sets `approved = true` on the 10th approve vote with no `submitted_to_db` or null check (verified live 2026-12-04, B-pass of step 6a), so a withdrawn or blanked food with a stale last vote is approved; the fix is a migration of that SECURITY DEFINER function (catastrophic tier, needs the founder's go to apply). Step 4c: the restore merges the cloud `approved` (true only) into a held id, the sheet opens an approved food read-only (no Save, no blanking), and the writer refuses an edit of an approved row. Own plan, x2 review.
- **PROGRESS 2026-12-05 (branch `custom-food-lock`, plan `docs/plans/custom-food-lock.md` v3, diagnose `a2d7c5`)**: the APP half is built: the writer refuses an edit AND a delete of an approved food (`food_locked`, any key of the id), `_restoreCustomFoods` mirrors the cloud `approved` into a held id both ways (`adoptCloudApprovedFoods`, under the writer lock, bounded), the push never sends `approved` while the lock switch is live, the sheet opens an approved food read-only; switch `disable_custom_food_lock` (removal OI-618). DONE 2026-12-05 21:17 IST (the founder's explicit go): the live apply of the migration that guards the approval, migration 201 (version 20261205154707; it was the draft `test/sql/custom_food_approve_guard_security_definer_draft.sql`, deleted in the apply commit, rehearsed and mutation-proven locally; the SQL B-pass seat is DONE (2026-12-05, `docs/reviews/custom-food-approve-guard-draft-sql-seat.md`: 0 P0, 0 P1, four P2 folded into the rehearsal, now 42 cases, three new SQL mutants all red); the number, the apply and the commit follow on its own branch and PR (`custom-food-approve-guard`) as a catastrophic-by-content migration, whose B-pass and Hermes record are written before its merge; read back live after the apply: function text, SECURITY DEFINER, search_path, ACL, owner and the trigger binding as intended). REMAINING under this OI: the founder's device check of the lock and the delete-lock decision below. The migration is stricter than this OI first said: submitted, the four per-100 g values known and `approved IS NOT TRUE` (the ml term was dropped by step 6e, OI-590: an ml food is approvable). The restore mirrors BOTH ways (cloud false lowers a local true), not 'true only'. Locking DELETE is a founder veto point: an approved food can never be removed from the user's own list. **Founder 2026-12-05: keep the delete lock as merged for now and decide later (`blocked_on_user`).** Recommendation, for that decision: keep the edit lock (it stops a bait-and-switch after approval) and let the owner delete their own copy: a re-created food needs 10 fresh votes, the approved flag reaches no other user today (the select policy is own-only and nothing is copied to the library, OI-620), and a library copy made by promotion is a separate row. Live 2026-12-05: 2 custom foods, 1 shared, 0 approved, 0 community rows in `food_database`.
- **Done when**: an approved food opens read-only on every device after a restore, and the writer refuses its edit.

## OI-589 — Remove the disable_custom_food_unit switch (programme step 6b) and the old fixed-grams writer and projection bodies

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `custom-food-unit`
- **What**: programme step 6b (`docs/plans/custom-food-unit.md`) ships behind `configBox['disable_custom_food_unit']` (`SyncFlags.customFoodUnitEnabled`, opt-out polarity, debug-set only per OI-95: the field rollback is a revert of the merge). Remove, in one batch (CLAUDE.md 4.6 step 4): the switch and its getter, the writer's engaged branch (no key written, stored unit kept), the projection's switch term, the engaged-switch cases of the tests (`custom_food_unit_behavioral_test.dart`, `custom_food_unit_sync_test.dart`), its rows in `docs/naming_conventions.md` and the mentions in `lib/features/nutrition/CLAUDE.md` and `lib/core/services/CLAUDE.md`.
- **Done when**: the switch and the old bodies are gone and the full suite is green; the removal batch gets its own plan-review record. Reopen trigger for starting: the founder's device check of 6b (an ml food reads ml in the sheet and the diet chart, survives a restore on a new device, and an ml food edited back to g reads g in the cloud column).

## OI-590 — Programme step 6e: share an ml custom food (review list, promotion and the coach read the unit)

- **Status**: OPEN
- **Blocked on**: the device check B4 (founder-run, with the bunched device checks): on a phone or the web, ask the coach "what milk drinks can I have?" and see the serving named in ml, and share an ml drink and see it labelled ml in a second account's review list. Everything else is DONE: part 2a (migration 202 applied live 2026-12-06 08:26 IST, 145 ml rows) and part 2b (PR 442, merged as `9c4fcbbaa`); the Edge Functions are deployed with the founder's explicit go on 2026-12-06: `ai-proxy` v134 first, then `promote-community-item` v25 (each live bundle equals main `9c4fcbbaa`, ledger B3b and B3c closed); `get-community-review-items` v14 was deployed 2026-12-05. The first scheduled run of `promote_community_item_daily` on v25 is 2026-12-06 20:30 UTC (02:00 IST 12-07): read its `cron_call_log` row (v24's last run, 2026-12-05 20:30 UTC, is success 200); it is expected to copy nothing until OI-620 is decided. Rollback order if migration 202 is ever rolled back: `ai-proxy` first (v134 selects the column), then the column.
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `custom-food-unit`
- **What**: an ml custom food was NOT shareable in programme step 6b because review and promotion did not carry the unit. **PART 1 DONE in code (2026-12-05, branch `ml-food-share`, plan `docs/plans/custom-food-ml-share.md` v3, 2 review rounds):** `customFoodShareable` has no ml term (an ml row whose unit would not reach the cloud, the engaged `disable_custom_food_unit` edit, is not shareable: `unitSent`), the sheet's share Switch is enabled for ml with one review notice, the review list names the unit through the one rule `customFoodReviewSubtitle` ("kcal/100g", "kcal/100ml", or "kcal per 100 g or ml" while the Edge Function has not been redeployed), `get-community-review-items` selects `weight_unit`, and the 4c guard DRAFT dropped its ml term (the draft was never applied, so it is edited, not replaced by a second migration). While Part 2 is pending (the live v24 function; the source on `ml-food-share-part2` no longer skips an ml food since part 2b) `promote-community-item` keeps skipping an ml food (`isPromotableFood`), so an approved ml food is locked (4c) and never copied into `food_database`, exactly as no approved gram food is today (OI-620).
  **PART 2 (blocked on the founder's go), design:** migration `food_database_weight_unit` (additive, `Destructive?: no`, rollback inline `DROP COLUMN`): `ALTER TABLE public.food_database ADD COLUMN weight_unit text CHECK (weight_unit IS NULL OR weight_unit IN ('g','ml'))`, then `UPDATE ... SET weight_unit = 'ml' WHERE id IN (<the asset's ml ids that exist live>)` generated from `assets/data/food_database.json` (145 ml rows of 1444; live has 1431 rows, so the list is intersected with live ids by SELECT before the apply); `backups/live_schema_columns.json` regenerated in the same commit. Then code: `promoteFoods` copies `weight_unit` (`'g'|'ml'|null`) and `isPromotableFood` loses its ml term (its Deno test flips); `suggestMeal` selects the column and each pick carries `serving_unit` (`'g'|'ml'`, the app's `customFoodServingUnit` rule ported with ONE fixture a Deno test and a Dart test both read), the tool description is NOT changed (the parity golden pins it; a response note says to give an ml pick in ml, corrected 2026-12-06 in `docs/plans/food-database-weight-unit.md` section 6.1 item 2), and `docs/architecture/coach-one-rule.md` gets a `pinned` row. Deploy order: migration, `promote-community-item`, `get-community-review-items` (first, for Part 1), `ai-proxy`. Part 2 is built on one branch (`ml-food-share-part2`, one PR): the apply commit of the migration first, then the code (corrected 2026-12-06: this sentence said code naming the column keeps `Supabase Integration Tests` red, so none of Part 2 could be committed; the job runs `test/supabase/` and `test/edge_functions/` against the deployed backend and no test there reads `food_database`, so only the DEPLOY of the code must follow the apply). Stated, not fixed here (B-pass 6e seat 2): every food approved before OI-620 is fixed, ml or g, is locked but never copied, and the OI-620 fix must also handle those already-approved foods (a `promoted` marker or a `food_database` presence check), since `promoteFoods` reads `approved = true` as already promoted; a reviewer on an older build prints `kcal/100g` for an ml row (`reopen_when: store launch`); OI-620 (the cron skips a trigger-approved food) and OI-621 (a re-shared food is approved on its old votes, g to ml included) apply to ml foods too.
- **Done when**: an ml food can be shared (done, Part 1), reviewed with its unit named (done), promoted with it and read by the coach as ml (Part 2: the column is live, the code is merged with PR 442; this closes when `promote-community-item` and `ai-proxy` are deployed and the device check B4 has passed).

## OI-591 — Coach water table says a bottle is 750 ml; the app's BOTTLE button logs 500 ml (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `fn:ai-proxy`, `fn:ai-media-proxy`

- **Evidence** (4f inventory, verified by reading both sides): Server `supabase/functions/_shared/write_claim_prompt.ts:133` and `:177` ("1 bottle=750ml"); app `lib/features/home/widgets/water_quick_sheet.dart:192-195` (BOTTLE = 500 ml; 750 ml is LARGE, `:199`). Input: "I drank a bottle" -> the coach logs 750 ml, the app's BOTTLE logs 500 ml. Ruling (c): one rule.

## OI-592 — weekly-report derives sessions and adherence itself, invents tdee 2000 / weight 70 defaults, says Sunday 21:00 and bounds promotions in UTC (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `fn:weekly-report`

- **Evidence** (4f inventory, verified by reading both sides): `supabase/functions/weekly-report/index.ts`: sessions / `adherencePct` from a rolling 7 days over `days_per_week`, uncapped (`:350-351`), not `_shared/adherence.ts` (`server_adherence_rule`); `tdee || 2000`, `current_weight_kg || 70` and `days_per_week || 4` (`:341`, `:343`, `:350`), values the app never invents; "Sunday at 21:00 IST" (`:391`) against the 20:00 push; promotions bounded by `weekStart + "T00:00:00Z"` (`:360`), a UTC instant, not the IST Monday.

## OI-593 — Coach quotes scan+cart as one combined budget (free 4 / PRO 20); the app shows a split (3+1 / 10+10): one wording (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `fn:ai-proxy`

- **Evidence** (4f inventory, verified by reading both sides): `supabase/functions/_shared/captain_manual.ts:325` (`free ${FREE_VISION_DAILY_CAP}/day combined`; the caps are the live trigger, migration 153) against `lib/core/constants/app_constants.dart:93-104` (the app shows 3 scans + 1 cart free, 10 + 10 PRO). The totals are already tied: `test/contracts/ai_message_limit_parity_test.dart:101-125` requires the server cap to be >= the sum of the app's per-feature allowances (migration 114). What differs is the wording: the coach tells a free user "4 a day, combined", the app lets them spend 3 scans + 1 cart. Decide one wording (quote the app's split, or state the combined budget with the split as its parts) and make the manual and the app say it.

## OI-594 — consume-day-swap refuses a week more than 8 weeks ahead; the app's day swap has no horizon (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `fn:consume-day-swap`

- **Evidence** (4f inventory, verified by reading both sides): `supabase/functions/consume-day-swap/logic.ts:14` `MAX_WEEKS_AHEAD = 8`, refused at `:82`; the app's `SwapService.swapDays` has no horizon and Train lets the user pick any plan week. A swap > 8 weeks ahead succeeds on the phone, the server answers an error, the phone copy keeps its +1 (server never corrects it).

## OI-595 — i-see-you-callout reads the night one day too early: app stores last night under today's sleep_log key (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `fn:i-see-you-callout`

- **Evidence** (4f inventory, verified by reading both sides): Writer `lib/core/services/health_sync_service.dart:207-216` `syncSleepOnly` stores `fetchSleepHoursLastNight()` under `sleep_log_<IST today>`; app reader `lib/features/train/widgets/readiness_sheet.dart:164` reads today's key. Server `supabase/functions/i-see-you-callout/pr_moment.ts:35-38` `sleepNightOf` reads `istDatePlus(day, -1)`: for a PR on day D it reads the night before D-1. The 4e-i-a B-pass choice (seat C finding 1) misread the key convention.

## OI-597 — expiry-reminder rounds days left up (ceil); the app's daysUntilExpiry rounds down (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `fn:expiry-reminder`

- **Evidence** (4f inventory, verified by reading both sides): `supabase/functions/expiry-reminder/index.ts:127` `Math.ceil((end - now) / day)`; app `lib/core/services/subscription_service.dart:1179` `expiry.difference(DateTime.now()).inDays` (floor). 2.5 days left: the push says 3, the app says 2. (The push window is 3 days, `index.ts:4,61`, and the app's banner turns amber under 7: two different windows, not a stated number.)

## OI-598 — streak-guardian fires at current_streak_weeks >= 2; the app's streak insight needs > 2 (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `fn:streak-guardian`

- **Evidence** (4f inventory, verified by reading both sides): `supabase/functions/streak-guardian/index.ts:178` `.gte("current_streak_weeks", 2)`; app `lib/features/ai_coach/services/pattern_detector.dart:127-128` returns null for `streakWeeks <= 2`. A 2-week streak gets the push and no in-app streak insight. Its own log line says "No users with streak > 2 weeks" (`streak-guardian/index.ts:188`) while the query is `>= 2`.

## OI-599 — suggestMeal filters food type and diet-strategy carbs by its own rules, not the app's passesDiet / keto smallest-portion cap (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `tool:suggestMeal`

- **Evidence** (4f inventory, verified by reading both sides): `supabase/functions/_shared/tools/nutrition/suggestMeal.ts:118-152` (`EGG_RE` / `FISH_RE` / `MEAT_RE`, `VEGAN_ABSOLUTE_RE`; re-cited 2026-12-06 after step 6e part 2b moved them by 4 and 5 lines) and `:185-186`, `:266` (keto 6 g / low carb 25 g of `carbs_std`) against `lib/features/nutrition/services/diet_plan_generator.dart:1339` `passesDiet`, `diet_plan_food_search.dart:52-64` word lists, `curated_diet_plan_generator.dart:147,368` (keto 6 g at the smallest portion; no low-carb item cap). Inputs: `Basa Fillet, Grilled` (`is_veg:false`) offered to a pescatarian by the coach, never by the app; `Pav Bhaji` (`is_vegan:true`) offered to a vegan by the app, dropped by the coach.

## OI-600 — modifyWorkoutForInjury promises mild/moderate/severe behaviours; the app's InjurySwapPlanner ignores severity (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `tool:modifyWorkoutForInjury`

- **Evidence** (4f inventory, verified by reading both sides): `supabase/functions/_shared/tools/workout/modifyWorkoutForInjury.ts:22-24` promises mild / moderate / severe behaviours; `lib/features/ai_coach/services/injury_swap_planner.dart:68` takes `severity` and never reads it. `severity: mild` and `severity: severe` for one body part give the same swap list.

## OI-601 — logMealByText description promises a 5-second auto-confirm card (removed in the app) and says suggestMeal is coming later (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `tool:logMealByText`

- **Evidence** (4f inventory, verified by reading both sides): `supabase/functions/_shared/tools/nutrition/logMealByText.ts:40` ("5-second auto-confirm card", "suggestMeal, coming later in Phase C"); app `lib/features/ai_coach/widgets/tool_confirm_card.dart:41-44` (timer removed, B-4: APPLY is required). The model is told the meal saves itself.

## OI-602 — getProgressSummary pr_count counts PR days; the app counts PR rows (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `tool:getProgressSummary`

- **Evidence** (4f inventory, verified by reading both sides): `supabase/functions/_shared/tools/progress/getProgressSummary.ts:411-413` counts DAYS with a live `is_pr` row; the app counts flagged rows (`lib/core/services/badge_service.dart:101`, `ai_snapshot_builder.dart:1817` `total_prs`). Two PRs on one day: 1 vs 2. `server_pr_value` class constraint 1.

## OI-603 — getPRTimeline / getExerciseHistory progression note compares first vs latest in the window; the app's journey line uses the full series (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `tool:getExerciseHistory`, `tool:getPRTimeline`

- **Evidence** (4f inventory, verified by reading both sides): `supabase/functions/_shared/tools/progress/getPRTimeline.ts:78-88` `progressionNote` (first vs latest valued event in the window, also used by getExerciseHistory); app `lib/features/home/widgets/pr_trend_sheet.dart:44` `prJourneyLine` (first log vs current PR over the whole series). A 4-week window after a dip says "down" where the app says the PR rose.

## OI-604 — Coach write tools refuse inputs the app accepts (logSet 500 kg / 100 reps / 20 sets, name minimum 3, extra categories and logging types, JS trim vs Dart trim) (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `tool:logSet`, `tool:createCustomExercise`, `tool:createCustomTemplate`, `tool:shortenWorkout`, `fn:ai-media-proxy`

- **Evidence** (4f inventory, verified by reading both sides): `supabase/functions/_shared/tools/workout/logSet.ts:8-16` (weight 0-500, reps 1-100, sets 1-20; the app caps characters only, `set_input_row.dart:253-258`); `createCustomExercise.ts:5-38` and `plan/createCustomTemplate.ts:35` (name minimum 3; app 1, `workout_repository.dart:1285-1308`, `:1491-1495`); `createCustomExercise` categories `calisthenics` / `indian_traditional` and logging types `weighted_bodyweight` / `distance` the sheet never offers; `createCustomTemplate.ts:54,59` JS `.trim()` where the app's `exerciseDuplicateKey` uses Dart trim (U+0085; `_shared/exercise_cues.ts` `dartTrim` exists). Also (4f-i build readers): `plan/createCustomTemplate.ts:4-41` sets 1-10, exercises 1-15 per day, days 1-7 that the template builder does not cap; the media prompt's workout logging types (`fn:ai-media-proxy`).

## OI-605 — evaluate-rank-promotions counts total_workouts as distinct workout_logs dates; the app uses stored total_workouts_done (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `fn:evaluate-rank-promotions`

- **Evidence** (4f inventory, verified by reading both sides): `supabase/functions/evaluate-rank-promotions/index.ts:362` `totalWorkouts = countDistinctDates(workout_logs)`, written to the promotion row (`:428`); the app's rank state uses the stored `total_workouts_done` (`lib/core/services/rank_service.dart:365`). No gate reads it today (`rank_service.dart:22`), so it is the stated number only.

## OI-606 — Remove coach_memory.plateau_risk_score: compute-coach-signals writes NULL and the snapshot strips it (OI-538 4f)

- **Status**: OPEN
- **Blocked on**: upstream_blocked: store builds parse the field; reopen_when: store launch (root CLAUDE.md §1)
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `fn:compute-coach-signals`

- **Evidence** (4f inventory, verified by reading both sides): `supabase/functions/compute-coach-signals/index.ts:78` writes it through `upsertCoachMemory` (the value NULL since `:138`; RPC shape `:126-149`) (since OI-538 4d-i, diagnose 65d0a1); the app parses it (`lib/features/ai_coach/models/coach_memory.dart:93,131`) and the snapshot removes it (`ai_snapshot_builder.dart:1091`). Remove the column, the field and the strip together (schema change: migration + `backups/live_schema_columns.json`).

## OI-607 — Push copy states invented statistics (top 5% of users, 99% of people) and milestone numbers with no app rule (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `fn:streak-guardian`, `fn:morning-alert`

- **Evidence** (4f plan review round 1, seat B; re-read by the coordinator): `supabase/functions/streak-guardian/message.ts:34` "You're in the top 5% of users", `supabase/functions/morning-alert/message.ts:79` "top 5% of AVYA users", `:85` "what 99% of people only dream about": no data or app rule backs either number. Milestone pushes at streak days 7/14/30/50/100 (`streak-guardian/message.ts:27-39`, `morning-alert/message.ts:73-86`) and workout counts 10/50/100 (`morning-alert/message.ts:89-95`) have no app counterpart (the app's streak badges are weeks 4/8/12, `lib/core/services/badge_service.dart:55-57`). Also (4f-i B-pass seat B): "you're within 2kg of your goal weight" (`morning-alert/message.ts:105-107`, `streak-guardian/message.ts:42-44`, `Math.abs(weight - targetWeight) < 2`) has no app rule; the app's weight chart counts a goal as reached within 0.2 kg (`lib/shared/widgets/weight_trend_chart.dart:141`).

## OI-608 — Promo discount: server Math.round(paise*(100-pct)/100) and the paywall's _discountedPaise are two copies with no shared fixture (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `fn:validate-promo`, `fn:create-razorpay-order`, `fn:razorpay-webhook`, `fn:verify-payment`

- **Evidence** (4f inventory, verified by reading both sides): `supabase/functions/create-razorpay-order/index.ts:291,327`, `verify-payment/index.ts:127-128` and `razorpay-webhook/index.ts:149-150,214` compute `Math.round(paise * (100 - pct) / 100)`; the paywall's `_discountedPaise` (`lib/shared/widgets/paywall_sheet.dart:317-321`) computes `(basePaise * (100 - pct) / 100).round()`. The same formula today, written twice with no shared fixture (rule 25: never a second copy). JS `Math.round` and Dart `round()` differ at a negative .5 only, so no input differs today; the defect is the second copy.

## OI-610 — A name shared by an approved community row and a bundled compound row: the server never treats it as compound, the app's first-row-in-box-order lookup can (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `fn:plateau-alert`, `fn:weekly-report`

- **Evidence** (4f inventory, verified by reading both sides): App `lib/shared/repositories/exercise_repository.dart:62-76` `getByExactName` returns the FIRST row in box order whose name matches, and the box holds approved community rows (keyed by UUID, no `exercise_type`: `user_custom_exercises` has no such column) beside the bundled rows; server `supabase/functions/_shared/plateau_scan.ts:368-372` `isCompoundByExactName` treats a name any approved community row carries as never compound. A name shared by a community row and a bundled compound row is compound on a device where the bundled row comes first, never on the server (plateau-alert, weekly-report). Possible only for rows older than the one-name guard (f2a6c8) or approved from another user.

## OI-611 — A name shared by an approved community row and a bundled row: the app's first-row lookup can show the community row's empty cues, getFormCues shows the bundled cues (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `tool:getFormCues`

- **Evidence** (4f inventory, verified by reading both sides): Same lookup (`exercise_repository.dart:62-76`): for a name shared by an approved community row and a bundled row the app's exercise sheet can show the community row's cues (none: `user_custom_exercises` has no cue columns), while `supabase/functions/_shared/tools/exercise/getFormCues.ts:11-15,97` reads the library only and states the bundled cues.

## OI-613 — Coach infers adherence from snapshot.cadence (wlog_ rows / 4 over 28 device-clock days, plan_target default 4); the app's adherence is the completion rule (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `fn:ai-proxy`

- **Evidence** (4f inventory, verified by reading both sides): App `lib/features/ai_coach/services/ai_snapshot_builder.dart:281-284` sends `cadence: {workouts_per_week_4w, plan_target}` (wlog_ rows / 4 over 28 device-clock days; `plan_target` defaults to 4); the coach is told to read adherence from it (`supabase/functions/_shared/captain_manual.ts:295` "you can see it in snapshot.cadence"). The app's adherence is the completion rule (`WorkoutRepository.getWorkoutAdherence`, `_shared/adherence.ts`). Closes the carried obligation L3B-CADENCE (`docs/audit/coach-parity-l3b.closure.yaml`).

## OI-614 — assess-body-composition is prompted with an age the app computes without the birthday check, and invented 70 kg / 170 cm / male / 25 fallbacks (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `fn:assess-body-composition`

- **Evidence** (4f inventory, verified by reading both sides): App `lib/features/profile/screens/edit_profile_screen.dart:1922-1928` sends `age = DateTime.now().year - dob.year` (no birthday check) and invents `70.0` kg, `170.0` cm, `'male'` and age `25` when the profile lacks them; the app's own age rule is birthday-aware (`lib/core/utils/diet_supplements_rule.dart:39-52` `ageYearsOn`). Server `supabase/functions/assess-body-composition/index.ts:127-128,146` prompts the estimate with those values (its `_num` already renders an absent field as unknown). A user whose birthday is later this year is prompted one year older; an empty profile is prompted with a stranger's stats.

## OI-615 — proactive-coach-promotion keeps its own copy of the rank display names (congrats.ts RANK_LABELS); the app's names are rank_ladder_data.dart (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `fn:proactive-coach-promotion`

- **Evidence** (4f inventory, verified by reading both sides): `supabase/functions/proactive-coach-promotion/congrats.ts:6-18` `RANK_LABELS` repeats the eleven display names of `lib/core/services/rank_ladder_data.dart:79-180` (`displayName`); the names agree today, but it is a second copy (rule 25) the rank ladder port `_shared/rank_engine.ts` `LADDER` could supply.


## OI-616 — The 8 pm / 9 pm partial-day count (_shared/partial_day_count.ts) is a hand copy of the app's decideCoachDay / loggedPlannedExerciseCount with no shared fixture (one rule, OI-538 4f)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `fn:streak-guardian`, `fn:workout-window-closing`

- **Evidence** (4f-i B-pass seat B, re-read by the coordinator): `supabase/functions/_shared/partial_day_count.ts:1-8` says it is the server's mirror of `decideCoachDay` + `loggedPlannedExerciseCount` (`lib/features/train/services/coach_day_completion.dart:96`); the 9 pm push (`streak-guardian/message.ts:70`) and the 8 pm push (`workout-window-closing/message.ts:21`) state "N exercise(s) left" from it. Only Deno tests read it (`_shared/partial_day_count_test.ts`); no fixture is shared with a Dart test, so a change to the app's rule leaves the pushes on the old count (rule 25: never a second copy). morning-alert uses only `partialDayWorkoutName`, not the count.


## OI-617 — Remove the disable_logged_unknown_marker switch once the logged-unknown marker is verified on a device (programme step 6d-i)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-05 · filed via mint_oi.sh from branch `custom-food-logged-values`
- **What**: Programme step 6d-i added the opt-out switch `configBox['disable_logged_unknown_marker']` (`SyncFlags.loggedUnknownMarkerEnabled`, debug builds only, read in exactly one place, `NutritionWriteService.logMeal`): engaged, a logged own food writes no `unknown_fields` and its item key is stripped (byte-identical to the old row). Once the founder's device check of 6a to 6d-iii has passed (an own food with a blank protein logs, moves, splits and edits with the marker; Edit Macros shows it as unknown), delete the getter, the engaged branch in `logMeal` and the switch test group in `test/contracts/logged_unknown_behavioral_test.dart`, in the same batch (CLAUDE.md 4.6 step 4).
- **Done when**: the getter and the `else` branch of `logMeal` are gone, `grep -rn disable_logged_unknown_marker lib test` returns nothing, and `nutrition_logged_unknown` in `docs/sot_registry.yaml` no longer mentions the switch.


## OI-618 — Remove the disable_custom_food_lock switch (programme step 4c) and the old unlocked edit, delete and push bodies

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-05 · filed via mint_oi.sh from branch `custom-food-lock`
- **What**: Programme step 4c (`docs/plans/custom-food-lock.md`, OI-588) ships behind `configBox['disable_custom_food_lock']` (`SyncFlags.customFoodLockEnabled`, opt-out polarity, debug-set only per OI-95: the field rollback is a revert of the merge), read in exactly FIVE places (`test/contracts/custom_food_lock_switch_reads_test.dart` pins the count): the writer's edit and delete (`nutrition_write_service.dart`), `adoptCloudApprovedFoods` (same file), the push projection (`sync_community.dart` `_projectCustomFood`) and `CustomFoodNotifier.isCustomFoodLocked`. Remove, in one batch (CLAUDE.md 4.6 step 4): the switch and its getter, the five reads, the `enabled:` parameter of `customFoodLocked`, 4a's `approved`-only-when-true push body, the `(approved && wasSubmitted)` arm of the writer's `submitted_to_db` rule and the `approved` branch of `submittedAfterEdit` (both unreachable once the lock is unconditional), the engaged-switch cases of the three lock test files and the four repointed 4a/6a/6b tests, and the rows in `docs/naming_conventions.md` and the nested CLAUDE.md files.
- **Done when**: `grep -rn disable_custom_food_lock lib test` returns nothing and the full suite is green; the removal batch gets its own plan-review record. Reopen trigger for starting: the founder's device check of 4c (an approved food opens read-only on the phone and on the web after a restore, and its Save and DELETE FOOD are gone).

## OI-619 — An owner can PATCH their own user_custom_foods row under RLS update_own: set approved = true or change an approved food (the 4c lock is client-side)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-05 · filed via mint_oi.sh from branch `custom-food-lock`
- **What**: found by the round 1 review of step 4c (verified live 2026-12-05): `user_custom_foods` has the policies `user_custom_foods_update_own` and `user_custom_foods_delete_own` (`auth.uid() = user_id`) and the table grant covers `approved`, so the owner can PATCH their own row to `approved = true` (skipping the 10 votes, so the row other users read is unreviewed) or change the content of a food that WAS approved. Step 4c locks an approved food in the app (the writer, the sheet, the restore's mirror of the cloud value) and guards the trigger that approves it (a migration), but a direct PostgREST call is not stopped. The fix is a server rule: a BEFORE UPDATE trigger (or a column grant, or a view) that lets only the approval function and the service role change `approved`, and refuses a content change once `approved` is true (the SECURITY DEFINER trigger function, `promote-community-item` and `get-community-review-items` must keep working). Catastrophic tier (RLS and a SECURITY DEFINER function), own plan, x2 review, B-pass, Hermes, and the founder's own go to apply. The 4c ledger carries it as `upstream_blocked` with this OI as the owner.
- **Same fix, found by the Hermes L1 seat (2026-12-05)**: `get-community-review-items` lists any `submitted_to_db = true` and `approved = false` food without checking that the four values are known, so an owner PATCH that sets one to NULL leaves a food in reviewers' queue that neither the trigger (migration 201) nor the cron can ever approve; and a PATCH of `approved` to NULL matches the trigger's `IS NOT TRUE` but never the queue's `.eq("approved", false)`. Both are unreachable from the app (the writer cannot produce them; live count 0).
- **Vote integrity (migration 203, OI-624, 2026-12-06)**: the vote trigger and the revoked UPDATE protect the COUNT of votes, nothing here: an owner who can PATCH `approved` to true needs no vote at all, so migration 203's vote integrity is nominal until this OI is fixed. The exercise table has the same `update_own` policy (`user_custom_exercises`, the same PATCH of `approved_for_library`).
- **Done when**: a PATCH of `approved` or of an approved row's content by its owner is refused by the database and the approval function and the cron still work, with a rehearsal in local docker.

## OI-620 — promote-community-item never copies a trigger-approved food to food_database: the cron skips approved = true, so a food approved by the 10th vote is never promoted

- **Status**: OPEN
- **Blocked on**: the founder's schedule: decided 2026-12-07 to build it (the cron copies an approved, not-yet-copied food once, AND the app reads community foods from `food_database` on launch, one new build); not started, `reopen_when`: the founder schedules it
- **Verified**: never
- **Identified**: 2026-12-05 · filed via mint_oi.sh from branch `custom-food-lock`
- **Founder decision (2026-12-06)**: asked what the library should hold; the founder answered that it is decided later (`blocked_on_user`; nothing is copied today, 0 community rows in `food_database`, so nothing is at risk meanwhile). Recommendation: the cron also copies a row that is approved and not yet in `food_database`.
- **Founder decision (2026-12-07)**: yes, a community-approved food is copied into `food_database` (the cron also copies a row that is approved and not yet in the library, once), and the app also reads those rows from the cloud library on launch (option B: the app reads the library only from the bundled asset today, `grep lib` finds no cloud read of `food_database`, the community pull is off since OI-568; B is one new build, after which a copied food reaches every phone without another build, while the coach reads the cloud table directly and sees a copied food at once). **Timing: later; the founder will schedule it, nothing is started.** Live 2026-12-07: 0 approved foods, 0 community rows in `food_database`.
- **What**: found by the round 1 review of step 4c (noted in the 6a plan, `docs/plans/custom-food-values.md:97`, never filed): the trigger `trg_auto_approve_community` sets `user_custom_foods.approved = true` at the 10th approve vote, and the daily cron `promoteFoods` (`supabase/functions/promote-community-item/index.ts:173`) skips every source row with `approved === true`, so a food the community approved is never copied into `food_database` (live 2026-12-05: 0 `food_database` rows with source community). The promotion's own marking (`index.ts:204`, `approved: true` after the copy) is reachable only when the row reaches 10 votes WITHOUT the trigger having fired first (never, with the trigger live). Decide with the founder what the library should hold, then fix one side: the trigger stops setting `approved` (the cron owns it) or the cron promotes a row that is approved and not yet copied (needs a `promoted` marker or a check on `food_database`). A Deno test of the cron and a SQL rehearsal. The step 4c lock's rationale is worded as 'other users read this row' for this reason, not 'the promotion copies it'.
- **Step 6e note (2026-12-05, updated 2026-12-06)**: an approved ml food was not copied either (`isPromotableFood` skipped ml until `food_database` carried the unit). Since migration 202 and part 2b (OI-590) the copy would carry the unit, once `promote-community-item` is deployed; as above, no approved food reaches this loop today, so the copy has no live effect until this OI is decided.
- **Done when**: a food that reaches 10 approve votes is copied to `food_database` once (or the founder decides the library is not fed by the community and the cron is removed), pinned by a test.

## OI-621 — A re-shared custom food is approved on the votes cast for its OLD content, and the 4c lock then makes that permanent (a withdrawn food keeps its community_reviews rows)

- **Status**: OPEN
- **Blocked on**: the founder's decision, parked: an approved food cannot be edited (the 4c lock refuses it), so this concerns only an edit of a shared NOT-approved food; live 2026-12-07 there are 0 approve votes and every account is a testing account; `reopen_when`: before the store launch and before OI-620's copy runs for real users (an approval on stale votes would be copied into the shared library)
- **Verified**: never
- **Identified**: 2026-12-05 · filed via mint_oi.sh from branch `custom-food-lock`
- **Founder decision (2026-12-06)**: asked how votes behave after an edit; the founder answered that it is decided later (`blocked_on_user`; live there are 0 approve votes). Recommendation: delete the food's `community_reviews` rows when `submitted_to_db` goes true to false (reviewers vote again on the new values).
- **Founder note (2026-12-07)**: an approved food cannot be edited, so this is only about editing a shared food that is not approved yet; it is decided later (`blocked_on_user`). The recommendation above stands. Decide it before the store launch and before OI-620's copy is live.
- **What**: found by the B-pass of step 4c (seat 2, P2-2; traced, not reproduced against a live edit). An edit of a shared, not-approved food sets `submitted_to_db = false` (`submittedAfterEdit`, the sheet says "Votes already cast stay."); nothing deletes or versions the food's `community_reviews` rows (only delete-account touches them, and an owner cannot delete other users' rows). When the owner shares the food again, the next approve INSERT of a new reviewer (the trigger counts ALL approve rows, `>= 10`) or the daily cron `promoteFoods` (`approves >= 10`, then `isPromotableFood`) approves the food on votes cast for content the reviewers never saw. Before step 4c that was a stale review; with the lock an approved food can no longer be changed or deleted, so a food approved this way is permanent. The old trigger had the same hole. The fix needs a decision (the founder wrote the copy "Votes already cast stay."): count only the votes cast after the food's last edit (needs an edit-time column or a `reviewed_content_hash`), or clear the food's review rows when `submitted_to_db` goes true to false, or ask the reviewers again by design. Own plan, x2 review, B-pass; a migration (catastrophic by content if it touches the trigger function).
- **Second case (Hermes L1 seat of step 4c, 2026-12-05)**: the vote can also land BEFORE the device pushes an edit. The client withdraws a content-edited submitted food locally (`submittedAfterEdit`) and pushes `submitted_to_db = false` and the new values without `approved` (`sync_community.dart` `_projectCustomFood`); if the 10th vote lands first, the cloud row ends as `approved = true`, `submitted_to_db = false` with values nobody voted on, My Submissions (`eq submitted_to_db true`) hides it and the food chip says APPROVED. Migration 201 narrows the window (a food already withdrawn at vote time is no longer approved) but cannot close this one, because the device only learns `approved` at the next restore (the lock window stated in `docs/plans/custom-food-lock.md` 2.3).
- **Migration 203 (OI-624, 2026-12-06)**: deleting a food and creating it again by name (the app's ids are v5 of user, kind and lower(name), so the id is the same) no longer inherits the old votes: `purge_orphan_community_votes` deletes the votes of an id no item row holds when the row is inserted. Editing a SHARED food and sharing it again keeps its id and its votes (the case this OI describes is unchanged).
- **Done when**: a food whose content changed after its votes cannot be approved on those votes, pinned by a rehearsal in local docker and a test of the cron; or the founder decides the stale-vote rule stays and the sheet copy says what it means.

## OI-622 — Remove the DISABLE_SAVED_FOOD_LOOKUP switch and the use_saved_foods opt-in guard once the step 7 device checks pass (programme step 7)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-05 · filed via mint_oi.sh from branch `saved-food-values`
- **What**: programme step 7 (`docs/plans/saved-food-values.md`) ships the saved-food lookup of the AI food log and the coach with ONE server kill switch, the secret `DISABLE_SAVED_FOOD_LOOKUP` (exactly `"true"`, `isSavedFoodLookupDisabled` in `supabase/functions/_shared/saved_foods.ts`, read in `ai-proxy` and in `buildLogMealIntent`). Off, both surfaces send and read exactly what they did before the step. It is not a field lever the app can pull; the field rollback is the secret. Remove the switch and its two reads once the founder's device checks of the step pass; the opt-in key `use_saved_foods` stays (the custom food sheet's estimate call must never look a food name up).
- **Done when**: the switch and its reads are gone, the whole-tree Deno suite is green, and the ×2 plan review of the removal is recorded (CLAUDE.md §4.6 step 4).

## OI-625 — Library food rows whose serving text and unit disagree: F1228, F1229, F1379 are ml with a gram or bare serving text, F0876 and F0877 are liquid egg whites marked grams (found by the 6e part 2a review seats)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-06 · filed via mint_oi.sh from branch `ml-food-share-part2`
- **Surfaces**: `data:assets/data/food_database.json`
- **What**: found by two review seats of programme step 6e part 2 (2026-12-06, read against `assets/data/food_database.json` and live `food_database`): five library rows read wrongly in their unit. (1) Marked `weight_unit: "ml"` but their serving text is not a volume: F1228 `Maaza Original 600ml` (`standard_serving_desc` `"200"`, `standard_serving_g` 100), F1229 `Red bull sugar free` (`"250 g"`, 250), F1379 `B Natural Guava Juice 1ltr` (`"1 serving"`, 100); the app shows the serving text beside an ml amount, and since 6e part 2b the coach says the amount in ml next to that text. (2) Liquid egg whites marked grams: F0876 `Egg Whites Carton (250ml)` (`"1 cup"`, 240) and F0877 `Liquid Egg Whites` (`"1/2 cup"`, 120), absent from the audited ml set (`test/contracts/food_weight_unit_asset_test.dart`, OI-517, decided row by row). Neither is caused by migration 202, which mirrors the asset; changing any of them is an edit of the asset, the expected list in that test, a `_foodLibraryVersion` bump AND a migration that sets the cloud column (`docs/sot_registry.yaml` concept `food_weight_unit`).
- **Done when**: each of the five rows is decided (the unit or the serving text corrected, or the row confirmed as it is with the reason written in the audit test), with the asset, the test, the seed version and the cloud column kept in step.

## OI-627 — Client roles hold TRUNCATE, TRIGGER and REFERENCES on community_reviews, public.users and the two custom-item tables (platform default ACL); TRUNCATE bypasses every row trigger of the vote integrity rules (found by the migration 203 Hermes security seat)

- **Status**: OPEN
- **Blocked on**: the founder's decision, parked: not critical (the three privileges are not reachable through the app's connection; they matter only if a database credential leaks); `reopen_when`: before the store launch
- **Verified**: never
- **Identified**: 2026-12-06 · filed via mint_oi.sh from branch `oi-624-vote-integrity`
- **Surfaces**: `table:community_reviews`, `table:users`, `table:user_custom_foods`, `table:user_custom_exercises`
- **Founder note (2026-12-07)**: explained in plain terms; not critical, decided later (`blocked_on_user`). Recommendation: revoke `TRUNCATE`, `TRIGGER` and `REFERENCES` from `anon` and `authenticated` on the tables that hold app data (every public table to be measured first), with a live `has_table_privilege` readback and a tripwire; the live apply needs the founder's own go. Before the store launch.
- **What**: found by the security seat of the Hermes pass on migration 203 (2026-12-06, live `relacl` and a local-docker probe at the live ACL): `anon` and `authenticated` hold `TRUNCATE`, `TRIGGER` and `REFERENCES` on `public.community_reviews`, `public.users`, `public.user_custom_foods` and `public.user_custom_exercises` (the platform default grant; no migration line grants them). `TRUNCATE` bypasses row-level security and every row trigger, so it also bypasses the vote integrity rules of migration 203 (the BEFORE INSERT vote trigger, the purge triggers) and the approval trigger; the seat ran `TRUNCATE public.community_reviews` as `authenticated` in the harness and it succeeded (on `public.users` it needs `CASCADE` because of the foreign keys). PostgREST and pg_graphql do not expose `TRUNCATE`, so it is not reachable with the app's API key and a JWT; it matters only if a database credential or direct SQL access ever leaks. Other public tables very likely carry the same default grant (not measured here).
- **Done when**: the founder decides whether the client roles keep these three privileges; if not, a migration (draft first, rehearsal, review, the founder's own go at the live apply, `supabase/migrations/CLAUDE.md`) revokes `TRUNCATE`, `TRIGGER` and `REFERENCES` from `anon` and `authenticated` on the tables that hold app data, with a live `has_table_privilege` readback and a tripwire against a newer re-grant; or the decision to keep the platform default is written here with the reason.

## OI-633 — OI-428 follow-up: a worker that dies leaves a pending ai_coach_interactions row for 150 s then refused: sweep dead-worker pending rows

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: by reading (OI-428 batch, self-attested): `supabase/functions/_shared/request_replay.ts` `IN_PROGRESS_MS = 150_000`; a worker killed between the reservation INSERT and its stamp leaves `model_used = 'pending'`
- **Identified**: 2026-12-06 · filed via mint_oi.sh from branch `oi-428-gateway-retry`
- **Surfaces**: `table:ai_coach_interactions`, `fn:ai-proxy`
- **What**: found by the OI-428 design (limit c): a `pending` row of an id'd request counts as `in_progress` for 150 s and `refused` after that. The row is never closed, so the same tap's re-send is refused for good, and the stale row sits at `pending` (the existing pending rows of other channels have the same shape). A sweep that closes dead-worker `pending` rows of id'd requests (older than the window) to a failure label would let a user re-tap into a clean new request only if the id is also released (OI-634).
- **Done when**: a cron or an in-handler sweep closes `pending` id'd rows older than 150 s, with a test that a closed row is `refused` (not replayed) and that no unit is refunded twice (the refund latch).

## OI-634 — OI-428 follow-up: the client_request_id is not kept across a user re-tap after a gateway failure (a re-tap is a new tap and a new unit)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: by reading (OI-428 batch, self-attested): `GatewayRetryPlan.forTap` mints a new id on every tap
- **Identified**: 2026-12-06 · filed via mint_oi.sh from branch `oi-428-gateway-retry`
- **Surfaces**: `file:lib/core/services/gateway_retry_plan.dart`, `fn:ai-proxy`
- **What**: found by the OI-428 design (limit d): the id lives for ONE tap. After a failure the user sees, a second tap is a NEW request with a new id and a new unit, even when the first tap's gateway error came after the handler finished and stored a result. Keeping the id across a visible retry of the same input (and only then) would let the server answer it from the first run.
- **Done when**: a decision on when a retry reuses the id (same input, within the replay window, same screen), then the client keeps it and a test proves one unit for tap + visible retry; the server `refused` path for a differing input stays.

## OI-635 — OI-428 follow-up: remove the local switch disable_gateway_retry_cap after the device check

- **Status**: OPEN
- **Blocked on**: the device check of the OI-428 build (founder)
- **Verified**: by reading (OI-428 batch, self-attested): `GatewayRetryFlags.disableKey = 'disable_gateway_retry_cap'` (default engaged)
- **Identified**: 2026-12-06 · filed via mint_oi.sh from branch `oi-428-gateway-retry`
- **Surfaces**: `file:lib/core/services/gateway_retry_plan.dart`, `file:lib/core/services/supabase_service.dart`
- **What**: the local switch added by OI-428 so a build can restore today's three re-sends and send no id. It is a rollback for the first device check, not a permanent mode.
- **Done when**: after the device check on the build that carries it, the switch, `GatewayRetryFlags` and the second read in `CustomFoodEstimator._defaultCaller` are deleted in the same batch that records the check, with the tests that exercise the switched path.

## OI-636 — OI-428 follow-up: remove the secret ENABLE_REQUEST_REPLAY (make replay unconditional) after the live proof and device check

- **Status**: OPEN
- **Blocked on**: the founder's go to turn the switch on, then the device check
- **Verified**: by reading (OI-428 batch, self-attested): `isRequestReplayEnabled()` reads the ENABLING secret `ENABLE_REQUEST_REPLAY` (exactly `"true"`, default OFF)
- **Identified**: 2026-12-06 · filed via mint_oi.sh from branch `oi-428-gateway-retry`
- **Surfaces**: `fn:ai-proxy`, `file:supabase/functions/_shared/request_replay_db.ts`
- **What**: the server switch added by OI-428 (ship dark). Once the live proof and the device check pass with it on, the secret and `isRequestReplayEnabled` are removed and the replay is unconditional.
- **Done when**: the live proof (a re-sent tap spends one unit, a replay returns the first bytes) is recorded, the secret is deleted from the dashboard and the code in the same batch (CLAUDE.md 4.6 step 4), and `docs/architecture/ai.md` / `supabase/functions/CLAUDE.md` lose the switch wording.

## OI-637 — OI-428 follow-up: scan and cart answer 409 in_progress with no bounded server wait, so a re-send during the first run shows the in-progress copy

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: by reading (OI-428 batch, self-attested): `ai-proxy/index.ts` scan and cart branches answer `in_progress` straight from `answerFor`
- **Identified**: 2026-12-06 · filed via mint_oi.sh from branch `oi-428-gateway-retry`
- **Surfaces**: `fn:ai-proxy`
- **What**: found by the OI-428 design (limit f): for scan and cart a re-send that arrives while the first run is still working gets 409 `in_progress` at once (copy: wait a minute, then try again). Food falls through to the 60 s pending dedup instead. A bounded server wait (poll the row for up to a few seconds, then answer) would turn most of those into the first run's result.
- **Done when**: a bounded wait (one query per second, at most the first run's remaining worst case under the platform limit) with a test over a fake that finishes the first run mid-wait; or a recorded decision that the copy is enough.

## OI-639 — Remove the DISABLE_SUGGESTMEAL_OWN_FOODS switch once the Coach's suggestMeal offer of saved foods is checked on a device (OI-623 follow-up)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-07 · filed via mint_oi.sh from branch `oi-623-coach-saved-foods`
- **Surfaces**: `tool:suggestMeal`
- **What**: the Coach's `suggestMeal` offers the user's own saved foods (OI-623, plan `docs/plans/coach-suggest-own-foods.md`) behind ONE server kill switch, the secret `DISABLE_SUGGESTMEAL_OWN_FOODS` (exactly `"true"`, `suggestMealOwnFoodsOff` in `supabase/functions/_shared/tools/nutrition/suggestMeal.ts`, read once per call). On, `suggestMeal` never reads `user_custom_foods` and answers byte for byte as before. It is not a field lever the app can pull; the field rollback is the secret. Remove the switch and its one read once the founder has seen on a device that a PRO user's saved food is offered, marked as theirs, with the values the app shows (an unknown macro said to be unknown, an Indian-only request offering none).
- **Done when**: the switch, its read and the OFF-answer tests are gone, the whole-tree Deno suite is green, and the x2 plan review of the removal is recorded (CLAUDE.md section 4.6 step 4).

## OI-640 — Remove the OI-579 switch disable_custom_food_adopt_edit (custom food adopt-edit restore) once the next APK has run on the founder's two devices

- **Status**: OPEN
- **Blocked on**: the founder's two-device check of the next APK (edit a custom food on phone A; after the next sync phone B shows the edit and a later edit on B keeps it). Status stays OPEN.
- **Verified**: never
- **Identified**: 2026-12-07 · filed via mint_oi.sh from branch `oi-579-adopt-cloud-edit`
- **What**: OI-579 (a device that holds a custom food adopts another device's newer edit on restore, never over an edit it has not pushed; plan `docs/plans/custom-food-adopt-cloud-edit.md`) ships behind the opt-out switch `disable_custom_food_adopt_edit` (`SyncFlags.customFoodAdoptEditEnabled`, read in exactly two places: `NutritionWriteService.adoptCloudFoodEdits` and the first-time record in `_restoreCustomFoods`, pinned by `test/contracts/custom_food_adopt_edit_switch_reads_test.dart`). Engaged = the old restore's outcome (the restore still reads the baseline and takes the writer lock for a no-op call). Per CLAUDE.md §4.6 step 4 the old path is deleted in the batch that rolls the gate; the founder schedules the roll after the device check, so it is tracked here.
- **Done when**: after the founder's device check passes, the switch getter, its two reads, the engaged-path tests (T15 in `test/sync/custom_food_adopt_edit_test.dart`) and the switch-reads pin are deleted in one batch, and the restore always adopts.

## OI-641 — Library food serving text contradicts the serving weight: 8 openfoodfacts_india_v2 rows with a bare-number serving text (F1211 180, F1217 25, F1218 22, F1228 200, F1245 52.3, F1349 19, F1374 16.5, F1375 48), 76 rows with 1 serving at 100 g (F1388 is one: the pack serving is 19 g or 17 g), two rounding rows (F1354, F1376); and 148 of 225 import rows with fibre 0 (F1219 manufacturer 4.9 g)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-07 · filed via mint_oi.sh from branch `oi-626-food-calories`
- **Surfaces**: `data:assets/data/food_database.json`
- **What**: found 2026-12-07 by the OI-626 plan review (round 2, seat D re-counted every figure on the asset). Class of `openfoodfacts_india_v2` import rows whose serving fields contradict each other. (1) Eight rows whose `standard_serving_desc` is a bare number that does not equal `standard_serving_g` (100): F1211 "180", F1217 "25", F1218 "22", F1228 "200" (also named in OI-590), F1245 "52.3", F1349 "19", F1374 "16.5", F1375 "48". (2) 76 rows with `standard_serving_desc` "1 serving" at `standard_serving_g` 100; F1388 Cadbury CHOCOBAKES is one (the pack serving is 19 g or 17 g, so one logged serving reads about 466 kcal). (3) Two "g"-suffixed rows that differ only by rounding: F1354 "13.65g" against 13.7, F1376 "18.75 g" against 18.8. (4) The import left `fiber_per_100g` 0 on 148 of its 225 rows; F1219 Balaji wheels has the manufacturer's 4.9 g against 0 in the asset. **Writer:** the import, then the seed asset and the cloud `food_database` rows (migration 041 and chunks). **Readers:** the diet plan food search and portion arithmetic (`standard_serving_g`, `*_std`), the coach `suggestMeal` (`*_std`).
- **Done when**: each class is decided with label evidence (the serving text and grams corrected per product, or the row left with a stated reason), the asset, a seed version bump and a cloud UPDATE migration for the live rows (the founder's own go at the live apply), and a contract test that scans for a serving text that contradicts the serving weight; the fibre class is decided separately (re-import from the source records or leave it).

## OI-642 — Library food rows inside the calorie band but suspect, to audit against labels: F1315 Happydent Gum (ratio 0.61), F1384 Sour belt (0.67), F1436 Soy Flour (446 kcal against 330, 1.35), F1237 Farali Chivda (1.33); manual rows F0272 Cluster Beans (0.66) and F0435 Lemon (0.65) seen and judged benign

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-07 · filed via mint_oi.sh from branch `oi-626-food-calories`
- **Surfaces**: `data:assets/data/food_database.json`
- **What**: found 2026-12-07 by the OI-626 plan review. Rows inside the calorie band of the OI-626 scan (calories between 0.5 and 1.6 times the Atwater estimate of their own macros) but near its edge, so a wrong column is plausible: F1315 Happydent Gum (ratio 0.61), F1384 Sour belt (0.67), F1436 Soy Flour (446 kcal against an estimate of 330, 1.35), F1237 Farali Chivda (1.33). Two manual rows in the same range were read and judged benign, not filed: F0272 Cluster Beans (0.66) and F0435 Lemon (0.65). No label was read for the four, so none is claimed wrong.
- **Done when**: each of the four is checked against a product record or label and either corrected (asset, seed version bump, cloud UPDATE with the founder's own go) or left with the reason written here.

## OI-645 — Three different weight graphs (Home, Reports, photo viewer): overlapping axis labels, averaged points and 'avg' tooltips, gold rings; founder wants one shared graph with every real weigh-in, a gold dot for a weigh-in and a green dot for one with a photo

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-07 · filed via mint_oi.sh from branch `web-obs-1207`
- **Surfaces**: `lib/shared/widgets/weight_trend_chart.dart`, `lib/shared/widgets/weight_trend_photo_markers.dart`, `lib/features/profile/screens/reports_screen.dart`, `lib/features/profile/widgets/photo_timeline_graph_view.dart`, `lib/features/profile/services/photo_timeline_graph.dart`, `lib/features/profile/services/report_photo_rings.dart`
- **What**: founder web observations 3 and 5 to 10 of 2026-12-07 (board `docs/plans/web-observations-2026-12-07.md`, unit A). The weight graph is built three times: Home (`WeightTrendChart`: date-proportional, weekly or monthly AVERAGE points on longer ranges, tooltip "avg 78.0 kg Aug 2026", weight labels printed on top of each other at the axis ends), Reports (`_buildLineChart`: every stored row at equal spacing, "3/5" date labels, a large default touch circle) and the photo viewer (`PhotoTimelineGraphView`). Photo days are gold rings on all three. Founder decisions W1 to W3: ONE shared graph; every range shows every real weigh-in (no averages; reverses D7 of `docs/plans/weight-photo-timeline.md`); a gold dot for a weigh-in and a green dot (`AppColors.ok`) for a weigh-in with a photo, no rings; clear axes; a tap on a green dot on Home still opens the photo, Reports dots are display-only.
- **Done when**: Home, Reports and the photo viewer draw the weight line through one shared widget with the same points, dots, axes and touch behaviour; no averaged point or "avg" text is left; the axis labels cannot overlap (tested at the sizes the founder saw); the nested CLAUDE.md files and `docs/plans/weight-photo-timeline.md` say what changed.
- **Progress 2026-12-07**: PR A1 (branch `web-obs-weight-graph`) moves Home and the photo viewer onto one widget, `WeightTrendGraph` (`lib/shared/widgets/weight_trend_graph.dart`): every real weigh-in day, gold and green dots, no averaged point, axis ends on step multiples (diagnose `12df59`). STILL OPEN: Reports (`_buildLineChart`, `report_weight_chart_rings.dart`, `report_photo_rings.dart`) moves in PR A2, which waits on two founder answers (plan `docs/plans/web-obs-shared-weight-graph.md`, Q1 and Q2). A2 also rewords the one comment that still says "gold ring" (`lib/core/copy/progress_photo_copy.dart:66`, an account-tier file, left out of A1 so a comment did not change A1's review tier) and the Reports ring caption.

## OI-647 — Phase build: what OI-646 leaves open (Train during a build, a build that fails after the window write, a declined commit, Home during an unsettled restore, the unlocked plan repair)

- **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-07 · filed via mint_oi.sh from branch `web-obs-home-preparing`
- **Surfaces**: `lib/features/train/screens/train/screen.dart`, `lib/features/train/widgets/plan_header.dart`, `lib/features/train/providers/train_provider.dart`, `lib/shared/services/pro_phase_advance.dart`, `lib/features/auth/screens/restoring_screen.dart`, `lib/features/home/providers/home_provider.dart`
- **What**: OI-646 (diagnose `a7c3d1`, plan `docs/plans/web-obs-home-preparing-phase.md`) gave Home a "preparing your next phase" state driven by a per-user signal (`phaseBuildRunningFor`, `phaseBuildRunningProvider`). Its four plan review rounds found these states that the unit does NOT change; each is pre-existing unless marked. (1) **Train during a build**: the hero slot (`train/screen.dart`, shown only under `isPhaseExpired()`, which turns false once the new window is written), `emptyWeekUnlockCopy` (`screen.dart:342`, can print "Complete Phase III to unlock Phase IV" on the W5+ chip for the seconds of a build) and the header's phase number (`plan_header.dart`, old phase beside the new week) do not read the signal. Two plan drafts tried and were withdrawn: a card that follows the signal must stay mounted through its own tap, and a rebuild of `currentPlanProvider` on the signal's true edge reads a window whose rows are not written yet. (2) **A build that throws after the window write** (`generateAndSchedule` writes `plan_start` / `plan_end` at `workout_schedule_read_service.dart:254-255`, then the rows): `isPhaseExpired()` is false with rows missing, no ensure retries, Home can show a rest day. NEW with OI-646: when `currentPlanProvider` is alive it now re-reads at the end of every build, finds week 1 without workout rows and starts Train's repair (`_autoGeneratePlan`) at once, which regenerates the OLD phase from today; before, that repair ran only when something else rebuilt the provider. (3) **A declined commit** (the account changes mid-build): the rows of the new phase stay under the old phase number; `reportDeclinedAdvanceLeftStaleRows` reports it, nothing repairs it on screen. (4) **Home during an unsettled restore** (the returning-user path `_goHome`): Home draws from the device's Hive while the cloud restore is still writing; each restore path runs `user_progress` before `scheduled_workouts` (`sync_service.dart:2049` / `2056`, `2336` / `2377`), so a device whose local plan is older than the cloud's can show a null today as a rest day in between. A different signal (the restore, not an advance) and a different honest message. (5) **Train's plan repair takes no lock** (`CurrentPlanNotifier._autoGeneratePlan`, `train_provider.dart`): it only waits for an advance that is ALREADY running; a repair that starts first and an ensure that starts next generate at once, and the signal does not cover the repair's writes. (6) Smaller: during a build the weekly strip keeps the pre-build week; an unrelated invalidation mid-build can redraw it from the half-written week; `phaseRepeatNudgeProvider` is not invalidated after an advance on the ensure and splash paths; the coach snapshot's `progress.week_label` is not changed by the header's `NEXT PHASE`. On the ensure path the signal ends BEFORE the streak reckon and the restore-tick bump that follow the build, so Home repaints once at the end of the build and once more from the tick, and the streak chip can show the pre-reckon value for that moment (code review of OI-646, P3).
- **Done when**: the founder has decided which of (1) to (5) to build (each is a product or risk call, none blocks OI-646's fix); for each one built, a behavioural test holds a build (or a restore) open and reads the surface.

## OI-628 — Deleted-user Storage sweep (unit a4, founder-approved 2026-09-26, never built): a failed or raced delete-account purge leaves files that nothing removes, and account_deletion_log.storage_purge_status has no reader

- **Status**: OPEN
- **Blocked on**: the founder's scheduling, no technical blocker. The build was approved on 2026-09-26 ("Approve a4, sweep the 12") and putting it on the board on 2026-12-06 ("ok"); a start still needs the founder's word. Catastrophic class (it deletes Storage objects): own plan, x2 review, Hermes.
- **Verified**: 2026-12-06 · read from the code at `main` `2bba0ee`: the header of `supabase/functions/_shared/purge_user_storage.ts` says the purge errors land in a column "which nothing reads"; `git grep storage_purge_status` over `supabase/`, `lib/`, `scripts/` and `docs/operations/` returns the writer (`delete-account/index.ts`), the column (migration 049) and that comment, no reader; `clean-orphan-media` removes from `chat-media` only (`supabase/functions/CLAUDE.md`, row `clean_orphan_media_pro_recheck`). No sweep function exists.
- **Identified**: 2026-12-06 · filed via mint_oi.sh from branch `review-board-filings` (found 2026-09-26 by the Hermes pass on single-owner unit a1, findings L23-F1 and the L37-F1 residual; planned as unit a4 of `docs/plans/2026-09-26-single-owner-batch-a.md`; it was never on this board, which is how it stayed unbuilt for ten weeks; raised again by the external review of `2bba0ee` on 2026-12-06)
- **What**: `delete-account` purges the user's Storage objects best-effort and deletes the account whatever the purge returned (correct: an erasure must not wait on Storage). Two leaks follow. (1) An object the purge could not list or remove stays; the failure is written to `account_deletion_log.storage_purge_status`, which nothing reads, retries or alerts on. (2) An upload already in flight under the deleted user's still-valid token can land after the purge. Either way a deleted user's files (progress photos, avatar, banner, chat media) stay until someone removes them by hand. The plan file says 12 such objects from deleted test accounts already exist and wait for this sweep (not re-counted on 2026-12-06). Pre-launch every account is a test account; after the store launch this is an erasure promise the privacy policy makes.
- **Done when**: a scheduled sweep removes every object under a user id that no longer exists in `auth.users`, in every bucket of `USER_OWNED_BUCKETS`, through `_shared/cron_telemetry.ts`; an object it cannot remove raises an alert instead of a log line; the existing orphans are gone; the sweep can never remove a LIVE user's object, proven by a test with a positive control (a live user's object survives, a deleted user's object goes) that was mutated.

## OI-629 — No live-server proof that a signed-in user cannot read another user's workout, food or photo rows: a two-account cross-user read test against the real API and Storage has never been run

- **Status**: OPEN
- **Blocked on**: none (two disposable test accounts on the live project; a read-only probe plus its own seed rows, which it removes)
- **Verified**: 2026-12-06 · read from the code at `main` `2bba0ee`: `test/sql/two_user_cross_account.sql` proves that two users' rows with identical natural keys COEXIST (no overwrite), which is not a read test, and it runs at `/build-apk` only (OI-283); `integration_test/flows/cross_account_isolation_e2e_test.dart` cases T1 to T3 are skipped scaffolds ("needs 2 test user accounts"); the `test/safety/` and `test/auth/` isolation tests cover the on-device Hive separation. No test signs in as user B and asks the live API for user A's rows.
- **Identified**: 2026-12-06 · filed via mint_oi.sh from branch `review-board-filings` (the external review of `2bba0ee`, privacy section; founder: "Yes, file the five entries")
- **What**: row-level security is the only thing between one signed-in user and another user's workouts, meals, weight and photos, and its proof today is reading policies, not trying the lock. A policy that is missing, permissive, or bypassed by a `SECURITY DEFINER` function or a public bucket would show in no current test. Sibling of OI-571 to OI-575 (a request leaving under the wrong account): those close the client side, this proves the server side.
- **Done when**: a repeatable probe with two disposable accounts: A writes one row in every per-user table (the list derived from the tables that carry `user_id` in `backups/live_schema_columns.json`, not typed by hand) and one object in every bucket of `USER_OWNED_BUCKETS`; B, with B's own token, asks for each by A's `user_id` and by A's row id, and tries to list and download A's Storage path; every answer is empty or refused. A positive control (A reads A's own rows with the same query) makes an empty answer mean "refused", not "broken query". A table the probe cannot seed is listed as not covered, never counted as passed.

## OI-630 — delete-account: a failed Razorpay cancel is recorded only in account_deletion_log.razorpay_cancel_status (no reader) and an ORPHAN_BILLING log line; nothing alerts the founder, unlike the Play leg, which writes a critical alerts row

- **Status**: OPEN
- **Blocked on**: none. Latent today: the web sells one-time orders, so there is no recurring Razorpay charge to orphan until auto-renew ships (OI-213); do it with or before OI-213.
- **Verified**: 2026-12-06 · read from the code at `main` `2bba0ee`: `supabase/functions/delete-account/index.ts` section 4 records a failed Razorpay cancel as `razorpay_cancel_status = cancel_failed:...` and proceeds; section 8 prints `ORPHAN_BILLING` when the audit insert also fails; `git grep razorpay_cancel_status` over `supabase/`, `lib/`, `scripts/` and `docs/operations/` returns the writer and the column (migration 049), no reader. Section 4b (Google Play, OI-519 U4) writes a critical `alerts` row for the same failure.
- **Identified**: 2026-12-06 · filed via mint_oi.sh from branch `review-board-filings` (the external review of `2bba0ee`, billing section; founder: "Yes, file the five entries"). The title first said "Razorpay or Play"; reading section 4b showed the Play leg already alerts, so the gap is the Razorpay leg only.
- **What**: when a user deletes their account and the Razorpay cancel fails, the only record is a column nobody reads, or a function log line when the insert fails too. Once Razorpay auto-renew exists, that is a deleted user who keeps being charged and has no account left to complain from. The two legs of one function report the same failure in two different ways.
- **Done when**: a failed or unconfirmed Razorpay cancel in `delete-account` raises the same critical `alerts` row the Play leg raises, naming the subscription to cancel by hand, proven by a Deno test that fails the cancel and reads the alert (mutated); the `ORPHAN_BILLING` line stays as the last resort.

## OI-631 — Accessibility pass never run: TalkBack and the largest system font size across the five tabs, the paywall and the active workout

- **Status**: OPEN
- **Blocked on**: none (a phone or an emulator with TalkBack; no build newer than the current one is needed for the first look)
- **Verified**: 2026-12-06 · counted by grep at `main` `2bba0ee`, approximate: 80 `Semantics(` in `lib/`; 28 test files mention `textScaler` or `textScaleFactor`; 17 mention a semantics finder or guideline. No entry on this board names TalkBack, a screen reader or large text.
- **Identified**: 2026-12-06 · filed via mint_oi.sh from branch `review-board-filings` (the external review of `2bba0ee`, tests section; founder: "Yes, file the five entries")
- **What**: nobody has used the app with Android's screen reader on, or with the system font size at its largest. The dark theme, gold-on-dark text and fixed-size Wardroom cards are where a large font clips or overflows and where an icon-only button has no spoken name. This entry is the MEASUREMENT; what it finds becomes its own entries (founder rule 2026-11-12).
- **Done when**: one pass with TalkBack on, and one with the font size at maximum, over the five tabs, onboarding, the paywall and the active workout; every control that is not announced, every clipped or overflowing text and every unreachable action is listed with its screen; each finding is fixed or filed.

## OI-632 — CI integration job runs against the live deployed backend, never the pull request's own migrations and Edge Functions: a disposable Supabase per backend-changing pull request

- **Status**: OPEN
- **Blocked on**: none technical; a founder scheduling call (the largest of the 2026-12-06 filings, ranked after the launch blockers)
- **Verified**: 2026-12-06 · read at `main` `2bba0ee`: the `Supabase Integration Tests` job in `.github/workflows/test.yml` signs in as ONE shared QA account against the project in the `SUPABASE_URL` secret (the live project) and ran both test steps green on run 47664192678; the Deno job tests function code with no backend; 23 `test/sql/*_local.sh` scripts rehearse single migrations in a throwaway `supabase/postgres` container, by hand, and none is called from the workflow; `supabase/config.toml` exists.
- **Identified**: 2026-12-06 · filed via mint_oi.sh from branch `review-board-filings` (the external review of `2bba0ee`, tests section; founder: "Yes, file the five entries")
- **What**: a pull request that changes a migration or an Edge Function is tested against the backend that is ALREADY deployed, so CI proves the new app still works with the old server, never that the new app, the new functions and the new migration work together. That is first seen after the live apply. The per-migration docker rehearsals cover one migration's SQL, not the app against it.
- **Done when**: a pull request that touches `supabase/migrations/` or `supabase/functions/` runs the integration tests against a backend built from THAT pull request (migrations replayed from zero, its functions served), with no live secret; a pull request that touches neither says "skipped", not green; the first step is a measurement, whether the migrations replay from zero at all, and what it finds becomes its own entries. The `supabase` CLI is signed in to the wrong account on the founder's machines (CLAUDE.md 2a): the job must not need a login.
