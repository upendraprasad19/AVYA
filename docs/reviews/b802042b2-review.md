---
reviewed_at: 2027-01-02T00:56:31+05:30
staged_against: b802042b2391f59aeac4f3c89eb2cfed58bd479c
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, secrets_in_tree, claims_in_docs, tests_green_without_the_protection, other_open_branches]
findings_count: 8
verdict: accepted
---

# Code review: reuse before you write (rule 26), PR 777

No P0 or P1. All eight were confirmed and fixed in the next commit, each with a case in the tests where it is code; six breaks of the new parts were run in a copy, each turned one test red.

## Finding 1 — P2 — guard_without_its_mirror
`existing_code_checked: ""`, `null`, `~`, `[]`, `-` and a comment passed as an answer. **Fixed:** `_isAnswered` in `scripts/validate_diagnose_doc_lib.dart` wants a word, and the template's own `<...>` text is none.

## Finding 2 — P3 — guard_without_its_mirror
`|` with a blank line, `|2` and `| # comment` were refused. **Fixed**, same function.

## Finding 3 — P3 — guard_without_its_mirror
Two space groups beside each other: 200,000 spaces took 94 s. **Fixed:** read line by line.

## Finding 4 — P3 — guard_without_its_mirror
The build reminder fired on "make sure the button is gold" and missed snackbar, toast, chip. **Fixed:** a verb needs an article, and the list of things is longer. "create a service account key" still fires; one sentence, accepted.

## Finding 5 — P3 — writer_reader_drift
`.opencode/command/diagnose-bug.md`, `docs/discipline.md` and the question list of `.claude/commands/diagnose-bug.md` did not know the field. **Fixed.**

## Finding 6 — P3 — guard_without_its_mirror
Plan and hook differed on the index nudge for a build prompt. **Fixed in the plan:** that prompt never had it.

## Finding 7 — P3 — claims_in_docs
`ProPillButton` is the PRO or FREE pill, not a small button; the pickers were named by file. **Fixed.**

## Finding 8 — P3 — other_open_branches
Two more remote branches carry records (`oi410-verify-nonactive-row`, `claude/debugging-stuck-issue-89b2e9`). They have no open PR and need the line if they ever land. Named here and in the PR.

## Tuning entry

- **2027-01-02** - blast-radius platform - 8 findings; 0 false_alarm; tuning: for a check that a field is filled, feed it the empty values of the format (empty quotes, null, a dash, a comment, the template's own text), and time it on a very long line.
