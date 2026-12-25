---
branch: last-rules-by-topic
date: 2026-12-26
plan: docs/plans/shorter-feature-rules.md
blast_radius: platform
review_rounds: 1
ground_truth_verified: true
verdict: pending
---

# Plan-review record: the last four rule files load by topic

The plan is the one of the first seven files, with its last section for these four. The founder's go for all of them, merging included: 2026-12-24.

**Ground truth.** The script of "Nothing lost" ran over each of the four: every non-empty old line stands word for word in exactly one new file, except the lines whose wrong names the plan lists. Each wrong name was looked up in the code before it was changed.

## Round 1 (2026-12-26, context-blind seat, on 2d0b9af49)

Verdict needs-changes: P0 0, P1 0, P2 3, P3 8. No rule was lost; one was torn. The seat read all 43 changed lines against the code: true.

| # | Point | Answer |
|---|---|---|
| P2-1 | `ai-proxy.md`: a table head twice, one of another table, a sentence without its middle line; an empty section in the general file | Fixed at the source: the script takes a table's head by itself, refuses to tear a paragraph, drops an empty table or heading. The guard test knows both faults now; put back into the real file, the empty table turns it red |
| P2-2 | The guard test does not see a name with a hyphen, so no `function/file.ts` was checked | Fixed, with a fixture that has one; also names written from the root of the repository. The eight folders needed no new entry |
| P2-3 | `plan_engine_flags.dart` declares the switches of six topics and loads one | It loads all six; the excuse is gone |
| P3-1 | The index names no functions | Each topic's functions stand in its row |
| P3-2 | Rules that govern a file and do not load for it | `ai-proxy/index.ts` loads `coach-memory`; `plan_generator.dart` `selection`; `models.dart` `selection`, `allocator`, `finishers`; `session_length.dart` `active-session`; `notification_prefs.ts` `push`, with a line that names its rule; signing out has a pointer |
| P3-3 | A bullet names words that stand nowhere | Corrected |
| P3-4 | Empty shells, a numbered list with holes, a reader's old name | Fixed |
| P3-5 | Pointers in other files to the old place | Fourteen repointed; the missing test in `functionality-flow.md` is `generator_golden_test.dart` in three places: its 1,010 personas are goal, equipment and days, each with its recorded plan |
| P3-6 | A last row without a line end slips | Fixed |
| P3-7 | Ledger and three closed issues that the plan does not name | Both corrected |
| P3-8 | The general file holds rules of a few functions | One moved (`food_text_analysis` 429), one has a heading of its own; the others bind several functions and stay |

Eleven breaks of the guard test in a copy, the unbroken copy first: ten red at once, one after its fixture was sharpened.
