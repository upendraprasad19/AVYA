---
branch: shorter-services-rules
date: 2026-12-24
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/shorter-services-rules-bpass.md
---

# Plan-review record: the core services rules load by topic

Plan: `docs/plans/shorter-feature-rules.md` (OI-742). Tier L (rule files), blast radius platform. Execution mode: inline. Founder go 2026-12-24 (chat).

Two context-blind Sonnet rounds on this method (two earlier rounds judged the dropped first method, shortening the text):
- Round 1, on the plan: 2 P1, 4 P2, 3 P3. Function names are checked and not only file names, topics have a size limit, three rows every file needs stay in `CLAUDE.md`, `paths` completed from its table of callers.
- Round 2, on the split at 6b768805d with CI green: 0 P0, 0 P1, 0 P2, 5 P3; converged. Two paths added, two PostgREST rows back in `CLAUDE.md`, more search words in the index. The dropped result at `deload_evaluator.dart:188` is OI-543.

Ground truth, on the final text:
- 158 non-empty old lines: 154 stand byte for byte in exactly one new file. The four others: the `updated:` date; old 126 and 127, merged (`services-detail.md` keeps them); one row where the function `setPro`, which does not exist, became `writeSubscriptionState`.
- All 15 topics loaded in a real session, each by one of its code files (`InstructionsLoaded` log, reason `path_glob_match`, Claude Code 2.1.354).
- Load per code file: median 33 KB (was 100), `sync_service.dart` 107 KB.
- Breaks run on the real tree, each red: a path dropped, a new file, a misspelt path, an index line removed, a topic too large, the citation scan without topic files.
