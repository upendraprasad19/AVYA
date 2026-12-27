---
name: edge-function-deploy-rollback
description: Apply this skill when deploying, redeploying, or rolling back a Supabase Edge Function on the fitness-app project. Enforces emit-payload → byte-identical-deploy → smoke flow + SHA-pinned rollback path. Self-evolving — append learnings.
type: process
priority: medium
self-evolving: true
---

# Edge Function Deploy + Rollback Skill — ICANBEFITTER

> Project-local skill. Codifies the host-shell deploy flow established Phase C.5 (ai-proxy v43) and adopted as standard since. Replaces the legacy `mcp__ba7b5e8e__deploy_edge_function` tool for any function with nested `_shared/` imports or payload >100KB.

---

## 0. When to invoke

Trigger phrases / contexts:
- "deploy ai-proxy", "redeploy <fn>", "ship the new <fn>"
- "ai-proxy version", "what version of <fn> is live?"
- "rollback <fn>", "revert <fn> to v<N>"
- Any Edge Function code change merging to main that hasn't yet shipped
- Cron-failure debugging where the Edge Function code on disk diverges from production

Do NOT invoke for: pure SQL migrations (those go through Supabase MCP `apply_migration`); client-only fixes; documentation-only edits.

---

## 1. Pre-flight checks (5 minutes)

### 1.1 Confirm project ID
ALWAYS verify `project_id = dedsavbjuwgarrhphgnl` BEFORE any deploy. There are two projects on the account — the OTHER one (`krcrkntuwutvnmdnkfqf`) is the blog/website. Deploying to the wrong project corrupts a different app. Per CLAUDE.md §2a.

### 1.2 Check git tree is clean
```bash
git status
```
The deploy ships whatever is in `supabase/functions/<fn>/` on disk. Uncommitted local changes WILL ship if you proceed. If unsure: `git stash` or commit first.

### 1.3 Confirm token presence
TWO token files exist on the VPS and ONE works (verified 2026-10-02, after a deploy session lost its time to a 401):
- **WORKS (HTTP 200):** `<primary repo>/.supabase/supabase access token.txt`, dated 2026-09-23. `.claude/token_path.js` resolves it by default, including from a linked worktree (which has neither file, both are gitignored).
- **REVOKED (HTTP 401):** `<primary repo>/supabase/.supabase/supabase access token.txt`, dated 2026-08-08: the token in it was revoked. On the VPS never use it, never debug it.
- **The founder's Windows clone is different (measured 2026-11-25, ai-proxy v114 / weekly-report v45 deploys):** it has NO root `.supabase/` file, so `resolveTokenFile` returns the `supabase/.supabase/` file with `legacy: true`, and that copy holds a WORKING token (read-only `GET /v1/projects/dedsavbjuwgarrhphgnl/functions/ai-proxy` answered 200). On Windows, run that one GET first and deploy only on a 200; "legacy" there names the path, not a dead token.
```bash
# one-shot check of whichever file the tools would use (prints only the HTTP code)
curl -s -o /dev/null -w '%{http_code}\n' -H "Authorization: Bearer $(cat '<token file>')" \
  https://api.supabase.com/v1/projects/dedsavbjuwgarrhphgnl/functions
```
A 401 on the root file means that token expired or belongs to the wrong account: do NOT fall back to the revoked `supabase/.supabase/` file on the VPS. Regenerate via the dashboard logged in as `myfitnessjourney1988@gmail.com` (NOT the personal account), write it to the repo-root path (or pass `--token-file` for a one-off).

### 1.4 Check secrets required by the function
Every Edge Function reads from Vault via `Deno.env.get()`. If you're deploying a NEW function or one that references a NEW secret:
```sql
SELECT name FROM vault.decrypted_secrets WHERE name LIKE '%<your-pattern>%';
```
Missing secrets → 500 at runtime, no clue in deploy logs.

---

## 2. Standard deploy (existing function, byte-identical from git)

```bash
cd "C:/Upendra/Claude Code/Fitness App"

# Step 1 — emit the payload from disk
node .claude/emit_payload.js <fn> --auto --functions-dir "$PWD/supabase/functions"

# Step 2 — deploy via REST
node .claude/deploy_via_api.js dedsavbjuwgarrhphgnl <fn> .claude/_payload_<fn>.json <verify_jwt>
```

Where:
- `<fn>` = function slug (e.g. `ai-proxy`, `morning-alert`, `verify-payment`)
- `<verify_jwt>` = `true` (most functions — requires Supabase auth on caller) or `false` (cron-triggered functions with their own auth)

### 2.1 Path convention (NON-NEGOTIABLE)

ALL shared imports MUST use parent-dir relative paths:

```typescript
// CORRECT
import { fooHelper } from "../_shared/foo.ts";

// WRONG — the old MCP path silently mangled this
import { fooHelper } from "./_shared/foo.ts";
```

Per CLAUDE.md §0. Pre-deploy: run `grep -rn 'from "./\\_shared' supabase/functions/<fn>/` and verify empty.

### 2.2 Verify deploy succeeded

```bash
# 1) Check version bumped (MCP `list_edge_functions` / `get_edge_function`)
# 2) Smoke test: the deploy script ALREADY ran it; read its output. There is NO `--smoke` flag
#    (an unknown flag on a deploy call is not a smoke run). `--no-smoke` skips it; `--dry-run` skips it too.
```

Every successful forward deploy posts `{ smoke: true }` to the deployed function (`deploy_via_api.js`, section "I3: post-deploy smoke step") and tolerates any 2xx, plus the codes in its `SMOKE_TOLERATED_CODES` map (for example 401 and 400 for `verify-payment`, whose gateway or module rejects the synthetic body). A non-tolerated answer logs a WARN with the rollback command pre-baked; there is no auto-rollback. A tolerated 401 proves only that the function booted: boot-verify and auth-verify as in 6.7.

If smoke fails:
1. Read deploy logs via MCP `get_logs` (service: `edge-function`).
2. If `Module not found` → check parent-dir path convention.
3. If 500 with no clue → likely missing Vault secret.
4. If 403 → `verify_jwt` mismatch for the caller pattern.

---

## 3. Rollback (revert to prior version)

### 3.1 Find prior version

```bash
git log --all --oneline -- supabase/functions/<fn>/index.ts | head -10
```

Pick the SHA you want to roll back to. Production version on disk is whatever shipped last; rollback re-emits the payload from that prior SHA.

### 3.2 Execute rollback

```bash
node .claude/deploy_via_api.js --rollback <fn> <sha>
```

The script (B3 deliverable from audit 2026-05-20), read from `deploy_via_api.js` (`gitShowAtSha`, `emitPayloadAtSha`):
1. Resolves `<sha>` with `git rev-parse` and reads `supabase/functions/<fn>/index.ts` and its relative imports at that sha with `git show` (no checkout, no temp dir: HEAD and your working tree are never touched). The repo you run it in therefore needs the full history; a `--depth 1` clone cannot resolve an older sha
2. Re-emits the payload from those blobs, byte-identical to `emit_payload.js` at that sha
3. Diffs it against HEAD and asks for confirmation (`--yes` skips the prompt; `--dry-run` stops after the diff and needs no token)
4. Deploys, then runs the smoke step (unless `--no-smoke`)

The deployed payload is also archived under `backups/edge_function_payloads/<fn>/v<version>_<short-sha>.json`, in the checkout the script runs from, so a worktree commits it on its own branch (`<version>` is the Supabase function version the deploy returned; last 3 retained per function). If the version could not be learned, or the deploy's outcome is unknown (a thrown request, an unreadable body, a 5xx), the copy is kept as `vunknown_<sha>_<pid>.json` for manual triage; only a definite rejection (400/401/403/404/409/413/422/429) deletes it. A `vpending_*` file is left only when the deploy process was killed mid-run. Nothing is swept automatically.

**`--rollback` always sends `verify_jwt=true`** (the flag has no place for it). For a function that runs with `false` (`ai-proxy`, the cron functions: read the live value with `list_edge_functions`) deploy the archived payload instead: `node .claude/deploy_via_api.js dedsavbjuwgarrhphgnl <fn> backups/edge_function_payloads/<fn>/v<N>_<sha>.json false --yes` (found 2026-12-23, scale 2c).

### 3.3 Communicate rollback

Rollback is a production-state change. Document immediately:
1. Diagnose-doc at `docs/diagnoses/<date>-<fn>-rollback-<bug-id>.md` per CLAUDE.md rule 22.
2. Update `applied_migrations.json` if the function depends on a not-yet-applied migration (rare, but verify).
3. If the rollback was due to a runtime bug, the forward-fix MUST land + redeploy before the next batch closes. No "rollback and forget".

### 3.4 Delete a retired function (worked example: `beat-my-coach`, OI-395; there is NO helper script)

A live delete needs its own explicit founder go (CLAUDE.md §4.3). Everything before the DELETE is read-only and its results go into the go-ask:

1. **Zero dependents.** No `cron.job`, `pg_proc.prosrc`, `pg_trigger`, `pg_policies` or `pg_views` row names the slug; the app has no `callFunction` site; a per-day `function_edge_logs` sweep (table `logs`, `source = 'function_edge_logs'`, path in `log_attributes['request.pathname']`) with a TOTAL and a DISTINCT-PATH column on each day, proving the filter sees other functions. `query_logs` windows are capped at 24 h and retention is a rolling window (probe the oldest day that still has rows first; anything older is invisible), so say "sampled" and cover a contiguous window at least as long as the function's own interval.
2. **Which commit IS the live artifact.** MCP `get_edge_function` (read-only, no token), then compare `index.ts` against `git show <sha>:supabase/functions/<fn>/index.ts` by sha256 (§6.9: the REST `/body` is an ESZIP and never hashes to git; the MCP read comes back as chat text, so write the returned file text to a scratch file byte for byte and `sha256sum` that, rather than eyeballing it). A shared helper may differ only by line endings. That sha is the rollback source.
3. **Dry-run the rollback from a scratch clone, not a worktree:** `node .claude/deploy_via_api.js --rollback <fn> <sha> --yes --dry-run`. It writes a gitignored `.claude/_payload_*` file that is NOT in `regenerableIgnoredPaths`, which makes a worktree unretirable; a real rollback also writes an untracked `backups/edge_function_payloads/<fn>/` file.
4. **Token.** `resolveTokenFile` in `.claude/token_path.js`. If it answers `legacy: true` (the primary `.supabase/` file is absent, §6.11), only a read-only `GET /v1/projects/dedsavbjuwgarrhphgnl/functions/<fn>` answering 200 with the expected function id and version proves the token is valid for this project; any other answer stops the delete.

**Delete:** a one-off node `fetch` written under the session scratchpad (never in the worktree; never the `supabase` CLI, wrong account): `DELETE https://api.supabase.com/v1/projects/dedsavbjuwgarrhphgnl/functions/<fn>` with the bearer token (scope `edge_functions_write`; answers 200 `{}`, 401, 403, 429, 500). Guard first: GET the function and abort unless its id and version equal what the go-ask named, and assert the project ref string is `dedsavbjuwgarrhphgnl` (NEVER `krcrkntuwutvnmdnkfqf`). Never print the token. On a timeout or 5xx run `list_edge_functions` BEFORE any retry.

**Verify:** `list_edge_functions` no longer lists the slug (that is the verifier); an unauthenticated POST should answer 404 (an expectation, not a measurement). Write the timestamp and the new function count into the in-flight memory and the closure ledger at once.

**Rollback** (from the primary or a scratch clone, no tree with the directory needed): `node .claude/deploy_via_api.js --rollback <fn> <exact-live-sha> --yes`. `verify_jwt` is read as true when unset (§6.13), which is right only if the live value was true. If the slug's smoke-map entry was removed, expect a "Smoke FAIL - HTTP 401" warning for a healthy `verify_jwt=true` function; the exit code is 0.

---

## 4. New function (first deploy)

```bash
# Create function directory + index.ts under supabase/functions/<new-fn>/
# Header comment block REQUIRED per Doc4 audit (2026-05-20):
#   /**
#    * <fn> — <one-line purpose>
#    *
#    * Triggers: <pg_cron job N | client RPC | webhook URL>
#    * Vault secrets: <SECRET_NAME>, <SECRET_NAME>
#    * Owner: <founder>
#    * Created: <YYYY-MM-DD>
#    */

# Add to docs/operations/CRON_REGISTRY.md if cron-triggered
# Add to import_map.json if new external dependency

# Then standard deploy:
node .claude/emit_payload.js <new-fn> --auto --functions-dir "$PWD/supabase/functions"
node .claude/deploy_via_api.js dedsavbjuwgarrhphgnl <new-fn> .claude/_payload_<new-fn>.json <verify_jwt>
```

Per CLAUDE.md naming conventions (§4.7) — function slug uses kebab-case; matches the directory name; reserved-domain prefix where applicable (`ai-`, `morning-`, `cron-`, `webhook-`).

---

## 5. Cron-triggered functions

Cron Edge Functions MUST use `_shared/cron_telemetry.ts` (adoption gate test exists). Pattern:

```typescript
import { withCronTelemetry } from "../_shared/cron_telemetry.ts";

Deno.serve(withCronTelemetry("my-fn", async (req) => {
  // your handler
  return new Response(JSON.stringify({ ok: true }), {
    headers: { "Content-Type": "application/json" },
  });
}));
```

The wrapper:
- Verifies the cron auth header (uses `CRON_SHARED_SECRET` Vault key)
- Emits `cron_call_log` row with status / duration / error
- Returns 401 cleanly on auth mismatch (cron jobs retry)

Skipping this wrapper = silent cron failure (precedent: morning-alert 401 series, Tests #12.9 / #15.4 / #16.1).

---

## 6. Bug classes (self-evolving)

### 6.1 Mangled path — `Module not found` after deploy
**Telltale:** Function returns 500 / cron logs show `Cannot find module './_shared/foo'`
**Root cause:** Used `./` instead of `../` for shared imports. The legacy MCP tool tolerated this; the host-shell flow doesn't.
**Fix:** `grep -rn 'from "./\\_shared' supabase/functions/<fn>/` → fix imports → redeploy.
**Prior:** Phase C.5 (ai-proxy v43 cutover).

### 6.2 Cron 401 after deploy — silent loop
**Telltale:** `cron.job_run_details` shows non-2xx for the function for hours.
**Root cause:** `CRON_SHARED_SECRET` Vault entry not refreshed OR `_shared/cron_telemetry.ts` wrapper missing.
**Fix:** Refresh Vault secret OR wrap handler. Audit Test #15.4 / 16.1 prior incidents.

### 6.3 Wrong account deploy
**Telltale:** Deploy command authenticates against `Upendra-Prasad's Project` not fitness-app.
**Root cause:** `supabase` CLI logged in as personal account; user invoked it instead of the host-shell flow.
**Fix:** ALWAYS use `node .claude/deploy_via_api.js` (auto-resolves the fitness-app token); NEVER `supabase functions deploy`.
**Prior:** CLAUDE.md §2a documents the dual-account split.

### 6.4 Payload too large / nested files dropped
**Telltale:** Function deploys but new files under `_shared/tools/` aren't present at runtime.
**Root cause:** Used MCP `deploy_edge_function` for a function with nested `_shared/tools/` — the MCP tool flattens paths.
**Fix:** Use host-shell `emit_payload.js` (preserves nested structure exactly).
**Prior:** AI coach tools bundle work (Phase 7).

### 6.5 `verify_jwt=true` smoke is GATEWAY-MASKED — a 401 does NOT confirm the module booted
**Telltale:** Deploy smoke returns 401 for a `verify_jwt=true` function (verify-payment, ai-media-proxy, weekly-report …) and you read "reachable = healthy" — but every AUTHENTICATED call 500s.
**Root cause:** For `verify_jwt=true` the Supabase gateway validates the JWT and rejects an UNAUTHENTICATED smoke with 401 **before the function module loads**. A module that fails to BOOT (parse / import error) is therefore invisible to the unauth smoke — the 401 is the gateway, not the function.
**Fix:** Boot-verify with an ANON-key Bearer (passes the gateway → reaches the module): `ANON=$(grep -oE "SUPABASE_ANON_KEY=[^[:space:]]+" .env | cut -d= -f2); curl -X POST <url> -H "Authorization: Bearer $ANON" -d '{}'`. A **503 BOOT_ERROR = broken**; the module's OWN 4xx (e.g. `{"error":"Invalid or expired token"}`) = booted. The unauth `--smoke` only proves the gateway is up.
**Prior:** 2026-06-08 — verify-payment v14 shipped with a duplicate `const existingSub` (module-load SyntaxError); the unauth smoke 401'd (gateway) so it read "healthy". Caught by the Hermes E-pass, not the deploy. Diagnose f5d8c3.

### 6.6 std encoding dead-export / latent dep-rot — boot fails only on the NEXT deploy
**Telltale:** A function that's served fine for weeks returns 503 BOOT_ERROR the first time you redeploy it — and your diff didn't touch imports.
**Root cause:** A prior commit bumped a `deno.land/std@X/encoding/(hex|base64).ts` import past 0.210 while keeping `{ encode }` (REMOVED at std 0.210) — a dead export. The function kept serving its pre-bump bundle, so the broken import stayed latent until the redeploy re-fetched it. (Same class as a `deno.land/x` URL 404'ing upstream — `feedback_mistake_remote_dep_rot.md`.)
**Fix:** `git log -S "<import>"` finds the bump commit; a code rollback does NOT help (the bad import predates your edit). Revert to a std version that still exports it (≤0.208) OR use `encodeHex`/`encodeBase64`. Gate `scripts/check_std_encoding_import_rot.dart` blocks `{ encode | decode }` from std≥0.210/encoding. Deploy per-function (not "all N blind") so the blast is one function at a time.
**Prior:** 2026-06-08 — razorpay-webhook (the live payment webhook) went DOWN on redeploy. Diagnose d4c8e1.

### 6.7 anon-Bearer boot-verify confirms the module BOOTED, not that its AUTH is CORRECT (NEW 2026-06-13)
**Telltale:** a `verify_jwt=true` EF passes boot-verify (anon-Bearer POST → the module's own sanitized 401 `{error,request_id}`, per §6.5) on every deploy — yet EVERY authenticated user gets 401. The feature is 100% broken for all users and the deploy "looked healthy".
**Root cause:** boot-verify only proves the module loaded + answered. An EF whose AUTH LOGIC is broken (the §2.35 jwt-as-apikey class) returns the module's own 401 to the anon-Bearer check AND to every valid user token — the two are INDISTINGUISHABLE. §6.5's "the module's own 4xx = booted" is necessary but NOT sufficient: booted ≠ auth-correct.
**Fix:** for ANY auth-touching EF change, smoke with a REAL USER TOKEN and assert 200 (or the expected authed response), not just the anon 401. Mint a token: read `SUPABASE_ANON_KEY` from `.env` + a known test user's session (or call `/auth/v1/token?grant_type=password`), then `POST <fn-url> -H "Authorization: Bearer <USER_TOKEN>"` and assert NOT 401. If it 401s a token that `/auth/v1/user` accepts, the EF's auth is broken (jwt-as-apikey). The new gate `scripts/check_edge_function_auth_pattern.dart` catches the dominant signature at commit-time, but the real-token smoke is the runtime backstop.
**Prior:** 2026-06-13 — delete-account v1→v4 (incl. the a2c8e6 redeploy) all passed anon-Bearer boot-verify while rejecting every valid user token; the DPDP §17 erasure was unreachable for ALL users and was caught ONLY by the live real-token E2E. Diagnose `e8a1c3`; debugging §2.35; `feedback_edge_function_auth_jwt_as_apikey.md`.

---

### 6.8 An unescaped backtick in a template literal — the boot failure you WROTE, before you deployed it (NEW 2026-08-21)

**Telltale:** none, until the deploy. The function 503s at boot and the previous bundle keeps
serving, so nothing looks wrong until a request happens to miss the old pool.
**Root cause:** several `_shared/*.ts` modules hold large prompts as ONE template literal —
`export const CAPTAIN_MANUAL = ` + backtick + `...` + backtick. Any edit that mentions a snapshot
key in prose (`` `snapshot.hold` ``, `` `hold.label` ``) TERMINATES the literal at that point and
the module stops parsing. Live 2026-08-21 (FOB-3, `b6e1f4`): 20 unescaped backticks written into
`captain_manual.ts`, caught only by reading the file's OWN existing escapes at lines 403-410.
`${` is the same hazard for a different reason — it interpolates instead of failing.
**Fix:** escape as `` \` `` and `\$`. Then PROVE it rather than eyeballing it:

```bash
# extract the declaration and let a real JS engine parse it
python3 -c "import io;s=io.open('supabase/functions/_shared/captain_manual.ts',encoding='utf-8').read();i=s.index('export const CAPTAIN_MANUAL = ');io.open('/tmp/probe.mjs','w',encoding='utf-8').write(s[i:s.index(chr(96)+';',i)+2]+'\nconsole.log(CAPTAIN_MANUAL.length)')"
node /tmp/probe.mjs      # throws on an unterminated literal
```

A grep for `` ` `` also works as a fast check: the file should contain exactly TWO unescaped
backticks, the opener and the closer. CI's `deno-edge-functions` type-check is the real gate, so
never merge a `_shared/*.ts` prompt edit without it going green — and note it runs on the PUSH,
which is after the point where a local `--no-verify` would have let it through.

### 6.9 "Byte-identical to git" cannot be proven from the default `/body` response — it is an ESZIP whose stored module is whitespace-transformed (NEW 2026-09-12)

**Telltale:** you `GET /v1/projects/<ref>/functions/<fn>/body`, hash what comes back (or search it
for the git blob), and it never matches — while the deployed code is in fact exactly what you shipped.
**Root cause:** the default response (`application/octet-stream`, 600 KB+) is the ESZIP2 bundle:
the entrypoint PLUS every `deno.land`/`esm.sh` dependency, and the module inside it is stored
after a whitespace transform (blank lines dropped, multi-line expressions joined). Measured on
`delete-account` v9: git blob 23,387 B vs. 21,986 B for the same module inside the eszip, first
divergence at byte 1,591 on a blank line. A hash of that container answers nothing, and reading
"not found" as "wrong code deployed" would trigger a needless rollback.
**Fix:** ask for the decoded files — `-H "Accept: multipart/form-data"` on the same endpoint returns
a `metadata` part (`deployment_id`, `module_count`, `deno2_entrypoint_path`) plus one `file` part
per source file with the ORIGINAL bytes. Extract the part body (strip the trailing CRLF before the
boundary) and compare its SHA-256 to `git show HEAD:supabase/functions/<fn>/index.ts`. Proven
2026-09-12: `delete-account` v9 `63f08f97…` and `verify-payment` v18 `bc6c3925…`, both equal to
`main` `f95cae45`. The MCP `get_edge_function` tool returns the same decoded content, but into the
chat — use the multipart fetch when you need a mechanical hash rather than a read-through.
**Prior:** OI-162 slice 4 deploys (retrospective `project_oi162_slice4_windowed_counters`). The
older "decoded-bundle hash" verifications (streak-guardian v23, ai-media-proxy v22) used this same
decoded path; this entry exists because the default body looked like the obvious input and cost a
detour.

### 6.10 A merged Edge Function fix is not a fixed bug until it is DEPLOYED and the LIVE output shape is checked (NEW 2026-09-30)

**Telltale:** the diagnose-doc says "changed in this worktree but NOT yet deployed", the commit is in
`main`, tests are green, and the symptom is still on the founder's phone. The stored rows are the proof:
`proactive-coach-promotion` rows kept `model_used = 'gemini-2.5-flash'` and 29-59 char truncated
`ai_response` for 14 days after `f4d771d2` (which writes `congrats_template`) merged.
**Root cause:** an EF's runtime source comes from the last deploy, not from git; source-shape tests
(Deno / Flutter contract) pass on the repo and cannot see production.
**Fix:** for any EF fix, the batch is not closed until (1) a deploy is authorised and run, and (2) a
live query shows a row created AFTER the deploy with the new shape (here: `model_used =
'congrats_template'`). If the deploy is deferred to the founder, put it on the OI board, not in prose.
Diagnose `e3a7c1`. Self-attested; no gate.

## 7. Verification gates

After every deploy:
1. `scripts/check_edge_function_smoke_step.dart` — assert deploy script includes smoke step
2. `scripts/check_edge_function_rollback_script.dart` (Gate 38) — assert `--rollback` flag present in deploy_via_api.js
3. `scripts/check_cron_registry.dart` (Gate 31) — assert cron-triggered functions registered

If a deploy script change adds a new function, all 3 gates must pass before merge.

---

## 8. Documentation requirements

Every deploy commit message must reference:
- The function slug + version (e.g. `feat(ai-proxy): bump to v66 — placeholder resolution`)
- If it's a rollback: `revert(ai-proxy): rollback to v65 — closes-diagnose <id>`
- Vault secrets added/changed (list explicitly)

If deploy is part of a multi-fn batch (e.g. test #15.4 fixed pr-detection + morning-alert + 2 others together), one diagnose-doc per function with their own `bug-id`.

---

## 9. Anti-patterns

- ❌ Using `supabase functions deploy` CLI (wrong account)
- ❌ Using `./` for shared imports (path mangle)
- ❌ Deploying without git status clean (uncommitted state ships)
- ❌ Passing `--no-smoke`, or not reading the smoke result, after a deploy
- ❌ Cron function without `_shared/cron_telemetry.ts` wrapper
- ❌ Rollback without diagnose-doc
- ❌ Adding a Vault secret in dashboard but not documenting in CLAUDE.md §2a credential table

---

## Self-evolution

Append a new bug-class section under §6 the SAME commit that introduces the fix. Cite: bug ID + trigger phrase + regression test path. New skills under `.claude/skills/<related>/SKILL.md` when 3+ batches share a non-deploy pattern.

Last evolved: B5 D1 of tech-debt audit 2026-05-20 (initial creation; codifies host-shell flow shipped Phase C.5).

### 6.11 HTTP 401 from `api.supabase.com` on a host-shell deploy = you are holding the DEAD token file (NEW 2026-10-02)
**Telltale:** `[deploy] Snapshot HTTP 401 (non-fatal)` then `HTTP 401 ... {"message":"Unauthorized"}` on the deploy POST, with `Token preview: sbp_edec07...`.
**Root cause:** two token files on the VPS, only `<primary repo>/.supabase/supabase access token.txt` works; `supabase/.supabase/supabase access token.txt` returns 401 and was the tools' default. A linked worktree has neither file (both gitignored).
**Fix:** use `--token-file "<primary repo>/.supabase/supabase access token.txt"` (or the resolver in `.claude/token_path.js` once merged). Check with one `curl -s -o /dev/null -w '%{http_code}'` against `GET /v1/projects/dedsavbjuwgarrhphgnl/functions`. Never print a token. Also note: a 401 from the FUNCTION itself on an unauthenticated smoke is a booted function, not this bug.
**Prior:** Gemini 3 deploy 2026-10-02 (lost a round trip); CLAUDE.md §0 now names the dead file.


### 6.12 A cron Edge Function that DELETES data: smoke it UNAUTHENTICATED only, an authenticated invoke runs the real job (NEW 2026-10-11)
**Telltale:** `clean-orphan-media` (OI-321; `verify_jwt=false`, authenticates with the shared cron secret inside the module) is the one bulk-delete job over user files. Any authenticated call is not a smoke: it runs the real sweep against live Storage.
**Root cause:** the usual "boot-verify with a real token" advice (§6.5, §6.7) assumes the endpoint is read-only or idempotent; a cron that removes objects is neither, and there is no dry-run flag to ask for.
**Fix:** prepare the rollback BEFORE the deploy (§6.13: the pre-deploy cloud snapshot is NOT a rollback on this VPS, it wrote 0 files), pass `--yes` (the confirmation prompt aborts without a TTY, exit 2, nothing deployed), smoke with NO credentials and expect the function's own 401 (`isAuthorizedCronCall` runs before the method check, so this also proves the new import graph boots), then confirm the real behaviour from the next scheduled run: `cron_call_log` status and the counts in the function log. Never invoke it with the cron secret or a service-role key to "check".
**Prior:** OI-321 plan section 4 (`docs/plans/oi321-orphan-media-pro-check.md`); regression for the sweep itself: `supabase/functions/clean-orphan-media/logic_test.ts`.

### 6.13 The documented rollback did not exist: the pre-deploy snapshot writes 0 files, and a git-SHA rollback silently sets `verify_jwt=true` (NEW 2026-10-11, OI-334)
**Telltale:** `[deploy] Snapshot parse produced 0 files - skipping write.` on a forward deploy; `ls .claude/_snapshots` is empty or absent (so `--rollback <project> <fn>` fails with "no snapshots found"); and `node .claude/deploy_via_api.js --rollback <fn> <sha> --dry-run` prints `verify_jwt=true` for a function that is live at `verify_jwt=false`.
**Root cause:** (1) `captureSnapshot` (`deploy_via_api.js:533-573`) cannot parse the live `/body` response (§6.9 says the default body is an ESZIP; the body itself was not fetched on 2026-10-11, so the cause of the empty parse is not established). (2) In `rollback-git` mode `verifyJwtArg` is never assigned (`:214`, `:232-236`) and `const verifyJwt = verifyJwtArg !== 'false'` (`:355`) reads undefined as `true`. For a cron-dispatched function that authenticates inside the module with `verify_jwt=false`, that flip changes its auth path. I wrote "the snapshot is the rollback" into the OI-321 plan, ledger and §6.12 by reading the script's header, not by running the path; it was wrong in all three.
**Fix (works today):** BEFORE the deploy, `node .claude/deploy_via_api.js --rollback <fn> <last-good-sha> --dry-run` (no POST). It writes `.claude/_payload_<fn>_rollback_<sha>.json` rebuilt from git, imports included. To roll back, forward-deploy THAT file with the live flag stated explicitly: `node .claude/deploy_via_api.js dedsavbjuwgarrhphgnl <fn> .claude/_payload_<fn>_rollback_<sha>.json false --yes`. Copy the payload out of `.claude/` (gitignored, regenerable but cheap to keep) before you deploy. Read the live `verify_jwt` first with `GET /v1/projects/dedsavbjuwgarrhphgnl/functions/<fn>`. Never run `--rollback <fn> <sha>` without `--dry-run` on a `verify_jwt=false` function until OI-334 is fixed.
**Prior:** OI-321 deploy 2026-10-11 (clean-orphan-media v14 to v15; rollback payload rebuilt from `273d2c1b`, 4 files, never needed). Tracked as OI-334.

### 6.14 A committed `.md`/`.yaml` that quotes the 4-positional deploy command for a slug is SCANNED, and reddens a test once the slug leaves the map (NEW 2026-10-25)
**Telltale:** `test/contracts/runbook_deploy_verify_jwt_test.dart` "map coverage" fails with "slugs referenced by a runnable deploy command but absent from expectedVerifyJwt: <slug>" after you removed a retired function from `expectedVerifyJwt`, and the only mention left is a rollback line in your own plan, ledger, plan-review record or skill.
**Root cause:** the test scans every `.md` and `.yaml` under `docs/`, `.claude/skills` and `supabase/` with `deploy_via_api\.js\s+(\S+)\s+"?([A-Za-z0-9_-]+)"?\s+\S+\s+(true|false)\b`, i.e. the forward form `deploy_via_api.js <project> <slug> <payload> <true|false>`. A retired slug is no longer a key, so any document that quotes the forward form for it fails.
**Fix:** quote rollbacks in the `--rollback <fn> <sha>` form (it does not match: the token after the slug is the sha, then no `true|false`), and run the regex over your own new documents with node before committing. A placeholder such as `<fn>` never matches either.
**Prior:** `drop-beat-my-coach` plan review round 1 (reviewer B, confirmed by running the regex over the plan); regression: that test's map-coverage group plus `test/contracts/beat_my_coach_removed_test.dart` (c).

### 6.15 A deploy from a THROWAWAY CLONE finds no token: `.claude/token_path.js` takes the clone itself as "primary" (NEW 2026-10-26, OI-410 plan; read from the code, not yet exercised)
**Telltale:** in a fresh `git clone` of the repo (the recommended place to deploy from, because the deploy tool rewrites tracked backup files and leaves untracked payloads, OI-405) `node .claude/deploy_via_api.js ...` reports that no token file was found: both token files are gitignored, so a clone has neither.
**Root cause:** `.claude/token_path.js` `primaryRoot` (`:41-55`) takes the FIRST entry of `git worktree list` as the primary checkout and `candidateEntries` (`:63-74`) adds the primary's paths only when that differs from the clone itself; in a standalone clone the first entry IS the clone, so the candidate list is the clone's own two paths (both absent) and `resolveTokenFile` finds nothing.
**Fix:** pass the working token explicitly on EVERY `deploy_via_api.js` call that talks to the API (a `--dry-run`, with or without `--rollback`, needs no token, `deploy_via_api.js:318-346`), `--token-file "<primary repo>/.supabase/supabase access token.txt"`; `emit_payload.js` does NOT take that flag (it rejects unknown arguments, `:86`). The forward deploy also needs `--yes` when there is no TTY (`confirmOrAbort` aborts with exit 2), added only after the founder's go.

### 6.16 Which commit IS the live bundle: hash every decoded file, and a type-only module comes back EMPTY (NEW 2026-11-16, generator step 3D deploys)
**Telltale:** you need a rollback source for a function last deployed weeks ago (weekly-recap-ready v28 was from 2026-08-26) and "the commit before my change" is not it: five `_shared` files on main had moved on since. Or a live bundle that matches a commit in every file but one, and that one is a `_shared/tools/types.ts`-style file that holds only `type` / `interface` exports.
**Root cause:** a function's live code is whatever its last deploy shipped, and `_shared/` changes reach a function only when that function is redeployed, so main's tree is not the live tree. The multipart `/body` (§6.9) serves each source file, but a module with no runtime code is served as a 0-byte part, so it never hash-matches its git blob.
**Fix:** before the deploy, fetch the decoded files (`Accept: multipart/form-data`), map each part name `user_fn_<ref>_<id>_<v>/source/<f>` -> `supabase/functions/<fn>/<f>` and `.../_shared/<f>` -> `supabase/functions/_shared/<f>`, and compare EVERY file (CRLF-normalised) with `git show <sha>:<path>` for candidate commits from `git log -- <every path in the bundle>` up to the deploy date. The newest commit where all files match is the rollback source; feed it to `--rollback <fn> <sha> --dry-run` (§6.13) and keep the payload. A lone 0-byte mismatch on a file with no runtime export (`grep -E '^export (const|function|class|let|enum)'` returns nothing) is the type-only case, not a different build. Run the same comparison after the deploy against the deployed sha: that is the "byte-identical" proof.
**Part names (measured 2026-11-29, workout-window-closing v25 / streak-guardian v36):** a function's own files come
back as `user_fn_<ref>_<id>_<v>/source/<f>`, but the shared files as `user_fn_<ref>_<id>_<v>/_shared/<f>` with NO
`/source/` segment. A filter on `/source/` silently skips every `_shared` file and reports a 3/3 "match" for a
15-file bundle: map any part whose name starts with `user_fn_`, and check the matched count equals the payload's
FILE COUNT.
**Prior:** 2026-11-16, weekly-recap-ready v28 = `1040800f` (10/10), weekly-report v40 = `c760037e` (16/16), ai-proxy v108 = `862f0bc2` (66/67, types.ts empty); after: v29 / v41 / v109 equal `63af8c63`

### 6.17 A cron function's own 401 prints "Smoke FAIL" when its slug has no tolerated-codes row, and the primary tree may be too dirty to deploy from (NEW 2026-12-05, step 7 deploys)
**Telltale:** after a forward deploy of `promote-community-item` (`verify_jwt=false`): `Smoke FAIL - HTTP 401 (not in tolerated set [])` with body `{"error":"Missing authorization header"}`, and `WARN: ... NOT auto-rolling back`. Separately, `git status` in the primary shows dozens of ` D backups/edge_function_payloads/...` lines that are not yours.
**Root cause:** the unauthenticated smoke POST reaches the module, whose own cron-auth refusal answers first (`promote-community-item/index.ts:57`); the smoke map has no row for the slug, so the script flags a healthy function. The dirty primary is the deploy tool's own rewrite of tracked backup files (OI-405).
**Fix:** grep the 401 body's string in the function source to prove it is the module's own (a gateway 401 would not carry it), repeat one unauthenticated POST, and read the real behaviour from the next scheduled `cron_call_log` row (never invoke it with the cron secret, 6.12). Deploy from a throwaway clone of the primary (`git clone <primary> <scratch>`) with `--token-file` and `--yes` (6.15) so the primary's dirty files are neither touched nor shipped; keep the dry-run rollback payloads outside the clone before the first deploy.
**Prior:** 2026-12-05, `ai-proxy` v133, `get-community-review-items` v14, `promote-community-item` v24 from `6889c887f`; rollback sources `f2de6c127`, `7085f76cb`, `337bf6ebd` (the commits the previous live versions matched file for file, found with the 6.16 comparison). Self-attested; no gate.. Record: `docs/audit/generator-step3d.closure.yaml` FOB-4-DEPLOY.

### 6.18 An instruction to the model was tried on the LIVE coach: four deploys and three rollbacks in a day (NEW 2026-12-27, c18d3f and 7b41d9)
- **Trigger:** a change to a prompt, or to which text a message gets, whose effect on the model's answers nobody has seen. The tests are green: they pin the text, not what the model does with it. The deploy then IS the first measurement, on users, and each wrong wording costs a deploy, throwaway accounts and a rollback.
- **Do instead:** measure before the deploy, on the code that will be deployed. The function's own `index.ts` runs on this machine against a local database; only its calls to the model go through a temporary relay function (founder's go, a small total of requests named beforehand, deleted afterwards). Several answers per kind of message, and the messages must include the harm next door: a prompt that opens the card for a sore knee is also asked about a knee with a warning sign.
- **Then** one deploy and one small live check, whose bars are written in the plan before it.
- **Regression:** none can be automatic (the model answers differently each time); what the prompt says is pinned in `supabase/functions/_shared/emergency_line_test.ts`.
