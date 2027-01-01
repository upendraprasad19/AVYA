# Plan: a shorter root CLAUDE.md

Branch / worktree `shorter-rules`. Founder decision 2026-12-24 (chat): change 4 of the CI offload list. Tier L (CLAUDE.md), blast radius platform.
Execution mode: inline. Type `docs(process)`.

**Why.** Root CLAUDE.md is loaded in full by every session AND every subagent: 51 KB, about 13,000 tokens each time. Much of it is history (dates, incidents,
measurements) whose full text already sits in `docs/architecture/process-invariants-detail.md`, `hooks.md` and `docs/playbook/common-pitfalls.md`.

**What.** The same rules in one short sentence each: about 35 KB. Not one rule is dropped or weakened; section and rule numbers stay, because the repo
cites them about 1,500 times. A binding detail that exists nowhere else moves into the matching detail document, verbatim.
Two additions: more than 5 deliberate breaks run on GitHub (§4.4 rule 21, promised by change 2); and the founder's decision of the same day that
the repository stays public until just before launch, with what that forbids in a tracked file (§1).

The brief preamble and the code-review skill say the same for reviewers: a reviewer hands over a list of breaks, or works in its own copy.

**Not now.** The nested files (`lib/core/services`, `supabase/functions`, `lib/features/*`) are up to 105 KB, and load only when a file of their folder is touched. Two other
sessions have open pull requests on several of them, so they are asked first.

**Checks.** Two reviews that compare old and new rule by rule; every gate and every test that reads the file; the context budget re-recorded; `scripts/check_claude_md_citations.dart`.

**Review log.** Round 1 (comparison, 2026-12-24): 0 P0, 0 P1, 4 P2, rest P3; the binding details went back in. Round 2 (fresh reviewer, whole file again): 0 P0, 1 P1 (retiring without
asking had lost "only this session's own worktree"), 5 P2, 24 P3; the P1, all P2 and the P3 that change what a session does went back in. The other P3 are history or detail that
`hooks.md`, `process-invariants-detail.md` or `coach-one-rule.md` holds.
