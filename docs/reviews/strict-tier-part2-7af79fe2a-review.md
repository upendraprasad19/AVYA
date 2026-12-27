---
reviewed_at: 2026-12-27T20:56:20+05:30
staged_against: 7af79fe2a (6609fee34..7af79fe2a, PR 710, CI green)
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [fail_open, workflow_and_injection, tests_that_stay_green, mirrors_and_texts, wrongly_refused_flows, side_effects]
findings_count: 6
verdict: accepted
---

# Code review: catastrophic changes go to GitHub before their review (PR 710)

A context-blind seat probed git's configuration and HEAD states in scratch repositories and read the rest. No P0, P1 or P2; 6 P3.
It found no state of git in which main, develop or a branch that did not choose passes.

## Finding 1 - P3 - workflow_and_injection
- **file:line:** scripts/ci/live_run_decision.sh:16-20
- **claim:** only stdout is defused; a crash prints pull-request text on stderr, where `::` at the start of a line is a command.
- **status:** accepted, fixed: stderr goes to a second file, printed the same way, never parsed. Test with a crash; red without the fix.

## Finding 2 - P3 - mirrors_and_texts
- **claim:** the nudge at the end of scripts/pre-commit.sh says "before pushing".
- **status:** accepted as a stated limit (plan section 7): the file is the installed hook every session shares; hooks.md says what the line means now.

## Finding 3 - P3 - side_effects
- **claim:** the reminder of safe_commit.sh also prints on a `reviewFirst true` branch.
- **status:** accepted, no change: it is true there too, the merge still needs `reviewed_commit`.

## Finding 4 - P3 - tests_that_stay_green
- **claim:** a `permissions:` key or one more action in the job `decide` reddens nothing.
- **status:** accepted, fixed: both are pinned, each with a broken copy.

## Finding 5 - P3 - tests_that_stay_green
- **claim:** removing `--local` from the configuration read would redden no test.
- **status:** false_alarm: break `global-ok` does exactly that and was caught (GitHub run 52126914355).

## Finding 6 - P3 - fail_open
- **claim:** on a case-insensitive disk `refs/heads/Main` is the branch file of `main`, but counted as a feature branch.
- **status:** accepted, fixed: compared in lower case. Red without the fix.

## Tuning entry
- **2026-12-27** - blast-radius platform - 6 findings; 1 false_alarm; tuning: give the reviewer the list of breaks already run, so a claim "no test covers X" can be checked before it is reported.
