---
reviewed_at: 2026-12-24T17:13:36+05:30
staged_against: 42c16030d4ec4236b451c858c9e0f3a8e696dbc9
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [doc_vs_code, guard_without_its_mirror, function_exception_swallow, ci_semantics, silent_reader_of_moved_text]
findings_count: 7
verdict: accepted
---

# Code Review - shorter-rules (pull request 646, head 42c16030d)

Summary: no P0, no P1. Every command, flag, exit code and file name I read against the scripts exists and behaves as the new
text says (safe_push 0/1/2, land_pr `--ci-only` / `result: ci-green` / `sweeps:`, pre-push branch-push class, PRE_* switches,
retire_worktree dry-run default and bare `--execute` refusal, sync_with_main `--commit`, deploy_via_api `--token-file`, ALLOW_* switches).
What I found: one rule that contradicts the file it sits in, one rule that cannot be followed once the repository goes private,
one list that was already false and was carried over, and four wording and header gaps. Per the coordinator's note, the
`one_clean_round` / `pathNeedingTwoRounds` sentences (section 4.12 points 1, 3, 4) are out of scope and not reported.

## Finding 1 - P2 - doc_vs_code
- **file:line:** CLAUDE.md:52 (section 1, public repository rule) vs CLAUDE.md:46, 76, 78
- **claim:** section 1 says no real person's address may be in a tracked file. The same file names the founder's Supabase account address three times (the token paragraph in section 0, the section 2a banner and the first section 2a bullet). A session that obeys line 52 literally strips them and breaks the account-identity rule of 2a; a session that sees them concludes the rule is not meant. The rule forbids what the file does.
- **verification:** read lines 46, 52, 76, 78; `grep -n "@" CLAUDE.md`. Not new text (the old file had them), but the new sentence is what makes it a contradiction.
- **suggested-fix:** line 52: "no NEW real person's address ...", or name the exception: "except the Supabase account label in sections 0 and 2a (an account name the rules need)". Or replace the address by "the fitness-app Supabase account (dashboard owner)" in all three places and say so.
- **status:** fixed: it says no NEW address; the founder's own account address stays where a session must recognise the account.

## Finding 2 - P2 - function_exception_swallow
- **file:line:** CLAUDE.md:146 (section 4.4 rule 21, last sentence) with CLAUDE.md:52
- **claim:** "More than 5 breaks: run them on GitHub, `sh scripts/remote_mutants.sh <spec.json>`" is stated without its two conditions. The command refuses when the repository is not PUBLIC (scripts/remote_mutants.dart:108-110), and section 1 says the repository is public only "until just before launch": after that the rule cannot be obeyed and says nothing to do instead. It also needs the branch committed and pushed (script header), and the spec and the log are public (hooks.md "Deliberate breaks on GitHub"), so a spec that breaks a security guard publishes the guard. The threshold "5" is not stated anywhere else (hooks.md says "up to 90", 15 per job), so the number has no second source.
- **verification:** read remote_mutants.sh header, remote_mutants.dart:105-111, hooks.md lines 412-424, `grep -rn "more than 5" docs/architecture` (none; only docs/plans/remote-tests.md:77).
- **suggested-fix:** "More than 5 breaks: while the repository is public, run them on GitHub (`sh scripts/remote_mutants.sh <spec.json>` on the pushed branch; spec and log are public, so never for an unfixed weakness, section 1); once it is private, break a copy of your own." Add the threshold sentence to hooks.md.
- **status:** fixed: "while the repo is public", afterwards a copy of your own; the threshold is explained in hooks.md.

## Finding 3 - P2 - doc_vs_code
- **file:line:** CLAUDE.md:120 (section 4.3, merge wrapper bullet)
- **claim:** "refuses unless Analyze / Unit Tests / Deno / Audit Gates / Build Check are green". The wrapper's required list has six jobs: `Supabase Integration Tests` was added (OI-632). A session that reasons from the sentence thinks that job does not gate a merge. Carried over from the old text, but this is the line the whole "no required checks on main" argument rests on.
- **verification:** scripts/safe_pr_merge_lib.dart:23-31 (`requiredSuccessJobs`); hooks.md:443 names the job.
- **suggested-fix:** drop the list: "this wrapper (refuses unless every job in `requiredSuccessJobs`, scripts/safe_pr_merge_lib.dart, is green on the head commit)".
- **status:** fixed: the sentence points to `requiredSuccessJobs` instead of copying the list.

## Finding 4 - P3 - doc_vs_code
- **file:line:** CLAUDE.md:115 (section 4.3, APK bullet) vs CLAUDE.md:196 (4.13 point 1)
- **claim:** "New worktrees need .env copied from main." `scripts/new-worktree.sh` copies it itself (lines 96-99); the old 4.13.1 said so and the new one dropped it. A session reads a manual step that already happened.
- **verification:** scripts/new-worktree.sh:96-99.
- **suggested-fix:** "`new-worktree.sh` copies `.env`; a worktree made any other way needs it copied from main."
- **status:** fixed: the wrong half-sentence is gone; 4.13.1 says that the script copies `.env`.

## Finding 5 - P3 - function_exception_swallow
- **file:line:** CLAUDE.md:225 (section 4.9, Postgres function row)
- **claim:** "New migration number: `sh scripts/mint_migration.sh`" dropped the old `--next` / `<slug>`. Bare, the script is a usage error (exit 64); with `<slug>` it RESERVES a number by writing a remote ref (a write, with its own exit codes 2/3); `--next` is read-only. A session asked only "what is the next number" can reserve one.
- **verification:** scripts/mint_migration.sh header lines 21-46.
- **suggested-fix:** "to look: `sh scripts/mint_migration.sh --next` (read-only); to take one: `sh scripts/mint_migration.sh <slug>`".
- **status:** fixed: `<slug>` reserves, `--next` only shows.

## Finding 6 - P3 - doc_vs_code
- **file:line:** CLAUDE.md:5 (header: reasons and incidents live in the named detail documents)
- **claim:** ten dropped facts spot-checked in the three named documents plus their neighbours: present are the Gate 42 backlog note, the revoked-token and `token_path.js` rule, the 401 recipe, `--allow-stale`/`--allow-unmerged`, `--force-record`, KEPT-BRANCH and protected names, the one-suite lock, ADR-0018, `--from-green`, the EF auth gates, the pitfall pointer ids (e8b4a1, e7c4b2, f4a9c2, 8f3e35, a4f7c2, f0c2d5). Not present in any of them: "a local full suite took 77-116 min vs about 16 on CI" (only in the header of scripts/run_full_suite.sh), "Gate 42 `--warn-only` never reaches main", "the founder's Windows clone is unverified", "Play internal testing comes first", and the threshold in finding 2. None binds behaviour; the header's "reasons are in" is slightly too strong.
- **verification:** `grep -rE` of each phrase over docs/architecture, docs/playbook, docs/handbook, supabase/functions/CLAUDE.md.
- **suggested-fix:** weaken the header to "most reasons", or append the four lines verbatim to process-invariants-detail.md.
- **status:** fixed: the header says "mostly"; none of the four facts binds.

## Finding 7 - P3 - doc_vs_code
- **file:line:** CLAUDE.md:38 (CI bullet), CLAUDE.md:198 (4.13 point 3)
- **claim:** (a) "a `main` push runs them and the unit tests unless its PR proved them green on the same content": "unless" can be read to skip the sweeps whenever the unit tests are skipped; the earlier review of the `Already tested?` job (docs/reviews/main-tested-once-bpass.md) records that the sweeps are skipped only when every sweep leg also ran green on the PR. (b) "BLOCKS other commits there": "there" and "other" have no antecedent after the sentence was cut from 4.13.2; it means non-integration commits in the primary worktree.
- **verification:** read both lines against hooks.md and scripts/check_commit_from_worktree.dart.
- **suggested-fix:** (a) "... unless its PR proved them green on the same content (the sweeps only if every sweep leg ran too)". (b) "BLOCKS a non-integration commit in the primary worktree (exempt: ...)".
- **status:** fixed: both sentences reworded.

## What was clean (no finding)
- Silent readers: grep of scripts/ test/ .claude/ .opencode/ docs/ for readers of the root file. Real content readers are only `check_doc_internal_consistency.dart` (the Tech Stack "Database ... (47 tables" row, kept), `referral_unit_c_lifecycle_and_pins_test.dart:142` (the Auth row, kept), `check_no_deferral_euphemism.dart` and its test (three `deu-quote` markers kept), `check_claude_md_citations.dart` (headings; all numbers kept), the budget gate and `validate_markdown_links.dart`. `batch_close_lib.dart` builds its own row list and does not parse section 5, so the merged rows change nothing. Skills and commands cite only section and rule numbers, which still exist.
- I extracted every bold phrase of the old file that is gone from the new one and searched the repo for it: the only hits are the detail documents that hold the old text, no reader.
- Paths named in the new text exist: `.claude/token_path.js`, `scripts/push_result_lib.dart`, `check_commit_from_worktree.dart`, `migrations-detail.md`, `run_full_suite.sh`, `remote_mutants.sh`, `coach-one-rule.md` (and its `DISABLE_COACH_PARITY_TEXT_RULES` note).
- Rule 24 "the `grandfathered:` list is closed": the ledger gate prints it as closed (check_gate_test_ledger.dart:165). Retirement text (4.13.6 and 8) matches retire_worktree.dart: dry-run default, bare `--execute` refused, `--all` exclusive of a slug.
- The skill line and the preamble paragraph agree with each other and with hooks.md (spec shape `tests` + `mutants[{name,file,from,to}]`).

## What I did NOT check
- No script, test or hook was run; CI green on this head is taken as given. Warn-only gates were read, not executed.
- The nested CLAUDE.md files were checked only for citations of root rule text by grep, not read line by line against the new root.
- I did not re-compare old and new sentence by sentence (two reviewers did).
- The 47-table count, model names, caps and Supabase identifiers in sections 2 and 2a were not verified against live state (no database access).
- The one-review tier text of section 4.12 (withdrawn by the coordinator).

## Triage
All seven fixed in the commit that adds this file. The sentences on the withdrawn one-review rule are removed.

## Tuning entry
- **2026-12-24** - blast-radius platform - 7 findings (0 P0, 0 P1, 3 P2, 4 P3); 0 false_alarm; tuning: a rewrite that only shortens prose still needs a pass that reads each rule against the script that enforces it, because a shortening copies stale lists (the required-jobs list) and drops the arguments that made a command safe (`--next` versus `<slug>`).
