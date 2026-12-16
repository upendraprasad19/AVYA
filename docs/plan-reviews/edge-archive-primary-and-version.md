---
branch: edge-archive-primary-and-version
date: 2026-12-16
blast_radius: account
review_rounds: 5
ground_truth_verified: true
verdict: converged
---

# Plan-review record: deploy payload archive named by Supabase version

Tooling change to `.claude/deploy_via_api.js` (new `.claude/deploy_archive_lib.js`), account tier by `blast_radius_from_diff.dart`. Not a bug fix on the app: no `fix:` commit, no migration, no Edge Function deployed. B-pass is not required below `platform`.

## What was reviewed

The archive `v<N>_<sha>.json` used `N` = files-in-dir + 1 (pinned at 4 by the 3-file prune), so it meant nothing. It is now the Supabase version the deploy returned; the pre-POST copy is `vpending_<sha>_<pid>.json`, settled to `v<version>_<sha>.json`, `vunknown_<sha>_<pid>.json`, or deleted (definite 4xx rejection only).

## Rounds (each by a fresh, context-blind Sonnet reviewer; the author fixed and re-committed between rounds)

| Round | Commit reviewed | Verdict | What it found |
|---|---|---|---|
| 1 | `cc2bdcc43` | not converged | P1: the archive root moved to the PRIMARY checkout, which breaks the documented flow (a worktree commits its archive on its own branch; the primary is integration-only, CLAUDE.md §4.13). P2s: overlapping deploys deleted each other's pending file; prune ranked by mtime; a failed deploy left a pending file; test never exercised the call site. Fixed: root reverted to the script's own checkout, pid in the pending name, prune by numeric version, wiring pin. |
| 2 | `a5113fb09` | not converged | P1: the prune could delete the archive just finalized (a rollback recreates the function at version 1 beside legacy `v4_*`). P2s: a thrown fetch or 5xx discarded the only copy; the stale sweep could delete a successful deploy's archive; the GET fallback could name a concurrent deploy's version. Fixed in `6b36e9030`. |
| 3 | `6b36e9030` | not converged | P1: the stale sweep undid the keep-on-unknown fix an hour later. Rounds 1-3 had each found a defect in the pending/sweep/pid machinery, so the mechanism was REMOVED, not patched (`deb974155`). `updated_at` read live from the Management API: an epoch-ms number. |
| 4 | `deb974155` | not converged | P1: a successful deploy whose fallback GET threw stayed `vpending_`. P2s: unreadable response body, prune error reported as a failed finalize, truncated pending file on a full disk, unlogged discard failure. All came from error handling living in the script where no test runs it. Fixed in `f90f08587`: `settleSuccess` / `settleFailure` in the lib with the network call injected. |
| 5 | `f90f08587` | CONVERGED (no P0/P1) | P2s: one stale sentence in `SKILL.md`; `readdirSync` outside the per-entry try in `finalize`; no pin that the original error is rethrown. All three fixed in the commit that adds this record. |

Four of five rounds found a P1, so the unit was close to "too large" under §4.12.1. It converged because the mechanism that kept producing findings (the stale sweep) was deleted and the error handling moved into a testable lib. The reviews are the reviewers' own findings; this record only transcribes them.

## Ground truth verified

- Deploy response `version` and function GET `version` / `updated_at` are numbers: read live (read-only GET, `ai-proxy`: `version` 140, `updated_at` 1797332894918).
- No other gate, test or doc reads the old `v<N>` naming: `check_edge_function_rollback_script.dart` only checks the directory exists (comment updated); the OI-153 closure ledger cites two files that this branch's earlier PR (#534) kept.
- `deploy_via_api.js` rollback paths use `git show`, never the archive.

## Tests and mutations (rule 21)

`test/scripts/deploy_archive_lib_test.dart`: 18 tests (lib run by node in a temp dir; real `/dev/full` ENOSPC; call-site source pins). Mutations applied, confirmed applied, each reddened at least one test: prune by mtime; prune the finalized file; discard on any failure; pid dropped from the unknown name; thrown fetch discarding; a sweep reintroduced; 408/500 as rejection; `updated_at` ignored; GET error escaping `settleSuccess`; prune error escaping; unknown name overwriting; truncated pending file left (this one survived its first fixture, a directory target where cleanup fails either way, and was caught only after the fixture was replaced by `/dev/full`).

## Self-attested residue

The deploy script's POST path is never executed by a test (it deploys to production); the wiring is source-pinned and the lib is behaviour-tested. The first real deploy after this lands is the live check: expect `Archive named backups/edge_function_payloads/<fn>/v<N>_<sha>.json` with `<N>` equal to the version in the response.
