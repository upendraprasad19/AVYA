---
reviewed_at: 2026-12-01T16:21:43+05:30
branch: coach-parity-l3d-iii
review_type: b-pass
staged_against: 8cba5d44
blast_radius: platform
reviewer: claude-sonnet-via-agent (three fresh context-blind seats on origin/main...8cba5d44, the CI-green head of PR #381; one delta seat on the fold commit)
lens_set: [test_passes_for_wrong_reason, guard_without_its_mirror, writer_reader_drift, record]
findings_count: 22
verdict: accepted
verdict_note: three seats, 1 P1 (a text called today_workout_name the day's title) and 10 P2, all folded; the delta seat found no P0/P1, one test gap (the declared-key check) and three P3s, folded and mutated red (two equivalents recorded)
---

# B-pass review - coach/app one rule, Landing 3d-iii (the coach's server texts name only what the app sends)

Scope: PR #381 at `8cba5d44` (CI green). Plan `docs/plans/2026-12-01-coach-parity-l3d.md` (3d-iii); record
`docs/plan-reviews/coach-parity-l3d-iii.md`; closure `docs/audit/coach-parity-l3d-iii.closure.yaml`; diagnose `e2b7d4`.

Seats (fresh, context-blind Sonnet, each in its own detached worktree at `8cba5d44`; each brief carried the discipline
preamble, the author's mutants and an exhaustive command list). Reports saved to the scratchpad as they arrived
(`l3d_iii/bpass/report_{a,b,c}.md`).
- **Seat A (the switch machinery):** 6 mutants, 4 survived (2 equivalent).
- **Seat B (the forcing test and its lexer):** 12 mutants, 8 survived.
- **Seat C (are the new texts true):** 5 mutants, 2 survived.

## Findings

| # | Seat | Sev | Finding | Outcome |
|---|---|---|---|---|
| A1 | A | P2 | the ON manual was only substring-checked: the play_billing "never name a figure" could become "name a figure" | FIXED: an ON golden (`_shared/testdata/parity_texts_on_3d_iii.json`, captured by `capture_on_3d_iii_golden.ts`) compares the whole ON manual, the ON anti-fabrication rule and every ON tool text |
| A2 | A | P2 | dropping `coach_notices` from the ON anti-fabrication rule survived | FIXED: the same ON golden |
| A3 | A | P2 | the `runToolLoop` hand-off was tested with write-claim ON, meal items OFF and PRO only (`parityTextRules !== false \|\| !writeClaimRule` survived) | FIXED: test "parityTextRules false is the golden with write-claim OFF and meal items ON, and for a free user" |
| A4 | A | P3 | the chat suffix still said "Resolve names to IDs yourself from snapshot.today_workout.exercises[]" | FIXED: "Use exercise names exactly as the snapshot shows them (current_plan_summary.weekly_sessions[].exercises[].name, custom_exercises[].name); the app matches a name to its library."; `captain_manual_chat_test.ts` repointed |
| A5 | A | P3 | a comment claimed the switch order is "asserted in the test" (it cannot be: equivalent) | FIXED: the comment says the no-overlap test is the guard |
| B1 | B | P2 | the lexer did not skip comments inside `${...}`: weekly-report's template comment ("daily-snapshot's") opened a string, a runaway literal hid real ones and six allow-list entries were "seen" only through it; the runaway cap (40000) was too loose | FIXED: `_skipExpression` skips `//` and `/* */`; unit tests with an apostrophe in each comment kind; the six entries removed (stale once the lexer is right); the cap is 8000 with the manual exempt, plus a canary (a raw newline inside a `"..."` or `'...'` literal fails) |
| B2 | B | P2 | the `tool_field` check kept comments, so five words passed on comments | FIXED: `tsCodeOnly` (literal bodies and comments blanked); `food_text_analysis`, `swap_workout_days`, `non_veg` (now `food_types.ts`), `per_day` are `value`; `log_food` is `icbf_action` with its reader |
| B3 | B | P2 | the declared `hold` key passed on a `///` comment; nested keys were checked anywhere in the file | FIXED: a declared key must be a key literal in the builder file (`ai_snapshot_builder.dart`); nested keys must be key literals inside the builder method's own body (`holdSnapshotBlock`, `_getPlanStatus`); unit test incl. a key of the same file outside the block |
| B4 | B | P2 | the word-entry checks (value, db, stale, the call itself) had no test of their own | FIXED: unit tests for value (whole literal, not a substring, not a comment) and db; the loop asserts it visited every entry (and more than 50) |
| B5 | B | P3 | `parity_declarations.ts` and `diet_strategies.ts` were not scanned | FIXED: added to the scanned set, pinned by name |
| B6 | B | P3 | the lexer's regex-after-`return` branch was untested | FIXED: unit test `return /"/.test(x)` |
| C1 | C | P1 | the manual said `today_workout_name` is the day's title (null for a moved or dropped day); the builder sends the stored type ("workout"), never null for those days | FIXED in the TEXT (the builder is unchanged: morning-alert reads that key): "today_workout_name is the stored day type (for example \"workout\"), never the title: name the day from today_workout.name" |
| C2 | C | P2 | `saved_templates[].days_count` is the number of weekdays assigned (1 when none), not the session count | FIXED: the text says so |
| C3 | C | P2 | the reviewed head lacked 3d-ii's app side (`b9afcdc4`), which the texts rely on | VERIFIED: the branch was synced (`434a688f`); `git merge-base --is-ancestor b9afcdc4 HEAD` true; the deploy is from main after the merge |
| C4 | C | P3 | `personal_records` holds up to 8 (not 5); `today_exercises` up to 5 names | FIXED: the manual says "up to 8 records, one per exercise" and "up to 5 of the names logged today"; `getExerciseHistory`'s description "up to 8 PRs, one value each" (a 13th parity tool text; its OFF string in `parity_text_legacy.ts`) |
| C5 | C | P3 | a rest day can be type workout with status rest; `today_workout` null had no meaning in any text | FIXED: the day-names line states both |
| C6 | C | P3 | `createCustomExercise` told the model to check the library it cannot see; `suggestMeal` gave no instruction when the remainder is under 50 | FIXED: "the app does not have (a swap or log by that name was refused as not in the exercise library, or the user says the app lacks it)"; "If the result is under 50, the user has reached the target: say so instead of calling this tool." |
| C7 | C | P2 | semantic mutants with valid paths survived ("lists today's whole plan", the price labels swapped) | FIXED: the ON golden |

Noted by the seats, checked clean: no overlap between the four switches' substrings; the 8-combination OFF golden;
`captainManual()` callers (ai-proxy, weekly-report); `runToolLoop`'s one production caller; old keys only in the legacy
and golden files; the switch is exactly `"true"`; importers pinned; `targets_are_default` and `daily_targets` null
together; `purchase_mode` and `list_price_inr` only for razorpay; logSet and swap by name on main.

## Delta seat (fresh Sonnet, detached worktree at `befd868f`)

14 mutants: 11 killed, 3 survived. Report saved on arrival (`l3d_iii/bpass_d/report.md`). It checked every new manual
sentence against `ai_snapshot_builder.dart` (today_workout_name 1083-1089, name / null 1121-1173, rest hybrid
`day_swap_rules.dart` 188-203, days_count 742-748, PRs `take(8)` 948, today_exercises `take(5)` 802): all true. The ON
golden is generated from the code, not a hand copy; the 13th OFF string equals `db5ca20c` byte for byte.

| # | Sev | Finding | Outcome |
|---|---|---|---|
| D1 | P2 | the declared key's "key literal in the builder file" check survived `any((l) => true)` | FIXED: `_checkDeclared` takes a declaration; temp-file test (a key named only in a comment, other keys present); mutant red |
| D2 | P3 | the canary and the cap were never shown to fire; the cap exempted the whole manual file | FIXED: `_quoteRunaways` with a unit test; the cap exempts only the manual's one template; the cap itself stays equivalent on today's tree |
| D3 | P3 | the block end was a fixed-indent search | FIXED: `tsMatchingBrace` (outside literals and comments), unit-tested; mutants red |
| D4 | P3 | a regex holding `//` inside `${...}` would read as a comment | VERIFIED: none in any scanned file; the cap and canary catch the runaway |

## Mutants after the folds

See the diagnose `e2b7d4`, section "B-pass folds".

## Tuning entry
- **2026-12-01 (delta)** - a guard test whose fixture holds NO candidates cannot see an always-true predicate
  (`any` over an empty list is false either way); a fixture for a "must contain X" check needs other entries that are
  not X.
- **2026-12-01** - blast-radius platform - 18 findings; 0 false_alarm; tuning: the forcing test was a new checker with
  its own lexer, and the author mutated the TEXTS it guards but not the CHECKER (seat B's survivors were all in
  `_checkWordEntry`, `_declared` and the lexer). A new test that is itself a parser owes mutants on its own clauses,
  and a word list that passes on comments is a parser bug, not a data bug; a seat brief should name the checker's
  branches as mutation targets separately from the code under test.
