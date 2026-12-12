---
reviewed_at: 2026-12-04T08:42:44+05:30
staged_against: c883e6bd0
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, secrets_in_tree]
findings_count: 22
verdict: accepted
verdict_note: three seats (A the checker, B the rows, C the records), no P0/P1; all findings folded or verified clean
---

# Code Review — l4f-one-rule (OI-538 4f-i), PR 428

## Finding 1 — P2 — A-F1
- **claim:** deleted-row mutants mostly skipped; tool-without-row never mutated
- **status:** fixed: sole-row tool: and fn: deletions, an OI row of a multi-row surface (T7), a pinned row whose fixture only it names (T6); new tool zzNew without a row reports "tool zzNew has no row"; neutering that loop reds 2 tests

## Finding 2 — P2 — A-F2
- **claim:** T1 is surface level; OI citations one-way
- **status:** fixed: T7: every OPEN "(one rule, OI-538 4f)" entry Surfaces line matched by an OI row per surface; T1 surface-level limit stated in the header and doc; neutering T7 reds 1 test

## Finding 3 — P2 — A-F3
- **claim:** _red asserted only non-empty: duplicate and .. stayed red without their rule
- **status:** fixed: _redWith(expected substring); the duplicate mutant duplicates a pinned row and expects "duplicate (Surface, States)"; the .. mutant expects "has a `..` segment"

## Finding 4 — P2 — A-F4
- **claim:** ALL_TOOLS parse had no residue check
- **status:** fixed: residue after the one-per-line matches must be empty; mutant "logSetTool, zzExtraTool," red; neutering reds 1 test

## Finding 5 — P2 — A-F5
- **claim:** parseDoc stopped at the first non-| line silently
- **status:** fixed: a table line after the table ended is a problem; blank-line mutant red; neutering reds 1 test

## Finding 6 — P3 — A-F6
- **claim:** an import line counted as a Dart use
- **status:** fixed: import/export lines never count (dartHasWord, dartWordCount); helper cases both ways; neutering reds 1 test

## Finding 7 — P3 — A-F7
- **claim:** a ref symbol was not checked in its own file
- **status:** fixed: T2: every App / Port symbol on a code line of its cited file; mutant (cues row on weight_change.dart) red; neutering reds 1 test

## Finding 8 — P3 — A-F8
- **claim:** own: proves the doc names the surface, not the decision
- **status:** fixed: stated limit in the test header and the doc; the reason stays self-attested (T5 prints it)

## Finding 9 — P3 — A-F9
- **claim:** hasSegment comment overstated the split
- **status:** fixed: comment corrected (split on / and U+0000; a Dart ${root}x.json is a red, never a false pass)

## Finding 10 — P3 — A-F10
- **claim:** mutant anchors coupled to a registry comment
- **status:** fixed: _inAllTools replaces the ALL_TOOLS logSetTool line by position, comment-agnostic

## Finding 11 — P3 — A-F11
- **claim:** one-sided exemptions are blanket patterns
- **status:** fixed: new test: every exempt fixture is one-sided today

## Finding 12 — P2 — B-F1
- **claim:** partial-day count rows missing
- **status:** fixed: OI-616 filed (hand copy of decideCoachDay, no shared fixture); rows fn:streak-guardian, fn:workout-window-closing; morning-alert uses only the name helper

## Finding 13 — P2 — B-F2
- **claim:** within 2 kg of goal rows missing
- **status:** fixed: OI-607 evidence extended (app counts reached at 0.2 kg); rows on fn:morning-alert, fn:streak-guardian

## Finding 14 — P2 — B-F3
- **claim:** morning-alert PR line row missing
- **status:** fixed: test: row supabase/functions/morning-alert/index_test.ts, Port recentPrLine

## Finding 15 — P2 — B-F4
- **claim:** weekly-report stored streak weeks and total rows missing
- **status:** fixed: own: row (the app's stored values; only the cloud copy can lag), decided in the plan's build-time paragraph

## Finding 16 — P3 — B-F5
- **claim:** assess-body-composition own: reason ignored the app's 30-day fallback text
- **status:** fixed: OI-609 row and evidence for the app literal

## Finding 17 — P3 — B-F6
- **claim:** delete-account none: wording
- **status:** verified_clean: the server states no number; the app-only 30-day backup text is not a server statement

## Finding 18 — P2 — C-F1
- **claim:** OI-596 Week 1 claim false for the cloud column
- **status:** fixed: sync projects the program week (sync_profile.dart:406-424, currentWeekColumnProjection); live current_week holds weeks 1-9; OI-596 archived verified_clean; rows test: program_week_projection_behavioral_test.dart

## Finding 19 — P3 — C-F2
- **claim:** OI-596 cite imprecise
- **status:** fixed: moot: OI-596 archived verified_clean with corrected cites

## Finding 20 — P3 — C-F3
- **claim:** plan OI list omitted OI-614/615
- **status:** fixed: plan ## OIs list now includes OI-614, 615, 616 and the two verified_clean archives

## Finding 21 — P3 — C-F4
- **claim:** plan-review record absent
- **status:** fixed: docs/plan-reviews/l4f-one-rule.md added in the fold commit

## Finding 22 — P3 — C-F5
- **claim:** rule 25 text differs by a pointer suffix between the two files
- **status:** verified_clean: by design: the root file stays thin; the detail file adds the plan pointer

## Founder triage notes
Autonomous run under the founder's standing go (pushes, merges, deploys authorised). C-F1 was checked live (read-only SQL: `user_progress.current_week` holds weeks 1 to 9) before OI-596 was archived.

## Tuning entry
- **2026-12-04** - blast-radius platform - 22 findings; 0 false_alarm; tuning: a registry-style checker's `_red` must assert WHICH problem fired (two mutants stayed red with their rule removed), and an inventory OI must be checked against the CLOUD column's writer (the sync projection), not only the Hive writers (OI-596).
