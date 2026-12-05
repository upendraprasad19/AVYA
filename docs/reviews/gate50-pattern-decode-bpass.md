---
reviewed_at: 2026-12-01T16:33:52+05:30
branch: gate50-pattern-decode
review_type: b-pass
staged_against: c6bb145e
blast_radius: feature
reviewer: claude-sonnet-via-agent (one fresh context-blind seat on origin/main...c6bb145e, the CI-green head of PR #382; one delta seat on the fold commit)
lens_set: [test_passes_for_wrong_reason, guard_without_its_mirror, record]
findings_count: 7
verdict: accepted
verdict_note: no P0/P1 from the seat or the delta seat; 4 P2 test gaps and 3 P3s, all folded (DF3 stated) and mutated red
---

# B-pass review - Gate 50 / Gate 8 read their forbidden patterns decoded; the Profile water dot

Scope: PR #382 at `c6bb145e` (CI green, sweeps ran). Plan `docs/plans/gate50-pattern-decode.md`; record
`docs/plan-reviews/gate50-pattern-decode.md`; closure `docs/audit/gate50-pattern-decode.closure.yaml`; diagnoses
`c4e9a1`, `d2f7b8`.

Seat (fresh, context-blind Sonnet, detached worktree at `c6bb145e`, discipline preamble, exhaustive command list,
copy-restore mutants): 16 mutants, 8 survived. Report saved on arrival (`gate50/bpass_report.md`).

## Findings

| # | Sev | Finding | Outcome |
|---|---|---|---|
| F1 | P2 | Gate 8's allow_files skip and its FormatException exit had no test (the mirror test was a hand copy of the loop) | FIXED: one scan `scanForbiddenPatterns` in the lib, called by the script and the mirror; spawn test `test/scripts/check_naming_audit_spawn_test.dart`; Gate 8 off `grandfathered` |
| F2 | P2 | the line reader's escape skip, `''` and an entry with no quoted pattern (skipped silently) were untested; the real count only `>= 30` | FIXED: no quoted pattern throws naming the line; tests for each branch, empty allow items, comments at indent 0/2; exact count |
| F3 | P2 | the signed-out water test passed without its `<anon>` branch | FIXED: a 3500 ml override seeded first |
| F4 | P3 | line numbers 4765/4766 are pre-change (now 4779/4780) | FIXED: stated as pre-change in the diagnose and the closure |

Checked clean by the seat: both gates read 33 entries (`^      - { pattern` = 33); no other raw reader of the block;
allow_files is an exact path per pattern and every other pattern still checks the file; `waterGoalMetProvider` is the
same `>=` Home used; no other fixed 3000 in `lib/`; the ledger, GATE_INDEX and SKILL rows match the code.

## Delta seat (fresh Sonnet, detached worktree at `af456ea0`)

12 mutants: 10 killed, 2 survived. Verdict CONVERGED. Report saved on arrival (`gate50/bpass_d/report.md`).

| # | Sev | Finding | Outcome |
|---|---|---|---|
| DF1 | P2 | the report format (PASS counts, the 20-hit cap) was unpinned | FIXED: spawn test asserts the PASS counts and a 21-hit report; mutants M14, M15 red |
| DF2 | P3 | the path allow-list was still two hand lists | FIXED: `gate8AllowedPathFragments` / `gate8PathAllowed` in the lib; mutant red |
| DF3 | P3 | Gate 50 keeps its own loop with different rules | VERIFIED and stated in diagnose c4e9a1 (pre-existing, deliberate; only allow_files is shared) |

## Mutants after the folds

See the diagnose `c4e9a1`, section "B-pass folds": all ten red.

## Tuning entry
- **2026-12-01 (delta)** - a spawn test that checks only exit codes leaves the script's output unpinned; pin the
  summary line and the truncation of a long report.
- **2026-12-01** - blast-radius feature - 4 findings; 0 false_alarm; tuning: a "mirror" test that re-implements a
  gate's loop protects the copy, not the gate; a brief for a gate change should ask the seat to delete each guard
  line in the SCRIPT itself (not the mirror) and report which test reddens.
