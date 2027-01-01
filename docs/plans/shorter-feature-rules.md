# Plan: per-feature rules load by topic (OI-742)

Founder go 2026-12-24 (chat): all free files, split by topic, words moved unchanged, merge each pull request once reviews and CI are green. Tier L (rule files), no app code.
Execution mode: inline; the coordinator writes every file; read-only Sonnet subagents (at most 4 at once, no worktree of their own) review.
One branch, worktree (`scripts/new-worktree.sh`) and pull request for core services (`shorter-services-rules`, 649), one for the three features, one for the files that wait. Each worktree is retired after its merge (CLAUDE.md 4.13.6, 4.13.8).
Board for the founder: https://claude.ai/artifact/HZLALXDvqoBKMWjtcJQaJA

## Why

`lib/core/services/CLAUDE.md` is 100,457 bytes (recorded 70,971: +41.5%; every commit is blocked at +50%, 106,456). A session that opens one file there loads all of it.
A trial that shortened every row and kept every rule came to 94 KB: the file is rules, not history. So the text is not shortened, it is loaded by topic.
Measured after the split: a code file of the folder loads 33 KB in the median (was 100). The hubs gain nothing: `sync_service.dart` 107 KB, `sync_flags.dart` 98, `sync/sync_workout.dart` 69;
nearly every topic governs them.

## Mechanism

Claude Code loads `<folder>/.claude/rules/<topic>.md` when a file that matches the `paths:` list in its frontmatter is read, written or edited (globs relative to the folder that
holds `.claude`). Tested here on 2026-12-24 with dummy rules, Claude Code 2.1.354: the matching topic loaded, another did not, in a session started in the worktree, in a
subagent, and in a session started in the main folder that reads a worktree file. A rule file in the repository ROOT `.claude/rules` did not load in the last case, so topics live in the folder itself.
Files that load on demand are cut at 40,000 characters for a model with a 200K window (code.claude.com/docs/en/memory.md): every rule file stays below that.

## Core services: the split

Every row, bullet and paragraph moves WHOLE and word for word. Line numbers are those of the old file.

| Topic file | Old lines |
|---|---|
| `food.md` | 45-50, 53-58, 77-79 |
| `custom-exercises.md` | 51, 52 |
| `exercise-log.md` | 43, 44, 71, 72, 76, 80 |
| `schedule.md` | 90-94, 102, 126-129, 151, 158-160, 163 |
| `streak-rank-phase.md` | 87, 89, 95-98, 149 |
| `health.md` | 59-61, 64, 152 |
| `target-history.md` | 104 |
| `payments.md` | 62, 63 |
| `exercise-media.md`, `progress-photos.md`, `speech.md` | 99; 100; 101 |
| `sign-out.md` | 137, 139 |
| `sync-restore.md` | 66, 70, 73-75, 81-84, 103, 146, 154-156, 161, 164-166, 168 |
| `telemetry.md` | 68 |
| `coach.md` | 69, 147 |
| stays in `CLAUDE.md` | everything else: the write pattern, push timing, coalescing, `SyncSkipIndex`, owner agreement, telemetry names (67), the wipe flag every reader consults (138), lifetime fields (150), sparse jsonb maps and shared PostgREST reads (153, 157), `callFunction`, request gate, timeouts, redaction, Hive basics |

The code files of a topic are the `paths:` list in the topic file itself: literal paths or `dir/**`, no other wildcard, so there is one reading of a pattern.

`CLAUDE.md` gets one new section, "Rules by topic": topic file, its concept names, so a reader who is not Claude Code, or who searches a concept, finds it. In doubt a row stays in `CLAUDE.md`.
The only text merged is at 126-129: the end of 126 is said again, with its reason, by 127-129, which start in mid-sentence. The first part of 126 now runs into 127-129, so the longer form with the reason stays; the
old lines stand verbatim in `docs/architecture/services-detail.md`.
Documents that cite "services CLAUDE.md, row x" still land: the index in that file names every row and pitfall that moved.

## What keeps it right: `test/scripts/rule_topic_files_test.dart`

It walks every `.claude/rules` folder under `lib/` and `supabase/`, so the later files get it free. Pure functions, fixtures, and for each rule a fixture that fails:
1. every code file of the folder matches a topic, or is on the test's list "general rules only" with a reason: a NEW code file fails until somebody decides;
2. every code file that a topic's text NAMES, by file name or by a type, function, getter or constant declared only in that file, matches the topic's `paths`. Exceptions (a helper every topic calls, a passing mention)
   are listed with a reason, and an exception nobody needs fails;
3. every path is a literal path or `dir/**` and matches something (a rename fails); every topic has at least one;
4. the index in the folder's `CLAUDE.md` and the topic files agree, both ways, and the row of each topic names every row, listed item and bold paragraph of that topic (as a whole word, not as a piece of another name); and each name in the row, in code or in words, must be the beginning of a row, an item, a paragraph or a heading there, so a rule that is cut out of its topic fails. The index also says to read the topic BEFORE writing a new file, which belongs to no topic yet;
5. size: a topic at most 25,000 characters (then split it by code files), `CLAUDE.md` at most 40,000. A band per topic like the budget gate's would block one new row in a 1 KB file; `CLAUDE.md` itself stays in that gate.

What it cannot see: a caller that a rule governs without naming it (review 1 listed the callers of every named function; the `paths` lists include them); what a rule SAYS (a number, ON for OFF, a line of code that moved); and a line taken out of a folder's `CLAUDE.md`. That nothing was lost or changed in the split is proven by the script below and by the reviews, not by this test.

A test or a fixture beside its code (server functions) loads the general part only; the topics name the code. The general part says to open that code first.

Mutations, each run once on the real tree (2026-12-24), all red: a path dropped (2 problems), an unassigned new file, a misspelt path (3), an index line removed, a topic over its size.

## Nothing lost

1. A scratchpad script (never committed) proves: every non-empty old line is, byte for byte, in exactly one new file, except the listed duplicate; no new line exists besides
   frontmatter, headings, table heads and the index. Its counts go into the plan-review record. It runs again on the final text after the last sync with `main`.
2. Review of the diff by a context-blind reviewer: does each rule load for the files it governs; which file needs a rule it does not get. A second, fresh reviewer after the fixes.
3. A live check in new sessions with an `InstructionsLoaded` hook as the log (what the model says it received is not reliable: it once denied files the log shows).

## Other files the services pull request touches

`scripts/check_claude_md_citations.dart` and `scripts/validate_markdown_links.dart` scan nested `CLAUDE.md` only: they also take `.claude/rules/*.md`. `path-mappings.md` of the update-docs
skill names the topic folder. Root `CLAUDE.md` section 7 names it in the services row. `docs/audit/open_issues.md:5502` cites an old line number inside a past-tense account: left as history. `backups/context_artifact_sizes.json`: the one services entry by hand, after the last edit (`--record` would rewrite every baseline). `lib/core/**` classifies the topic files as account;
root `CLAUDE.md` and the scripts make the pull request platform.

## The other files

Split the same way, together in one pull request (branch `nutrition-rules-by-topic`; they share the test, the baseline and the mapping, so three requests would only conflict). Bytes, before and after:

| Folder | Before | `CLAUDE.md` now | Topics | Median load per code file | Largest load |
|---|---|---|---|---|---|
| `nutrition` | 78,314 | 10,006 | 8 | 30 KB | 87 KB (`nutrition_provider.dart`, every topic but `portions`) |
| `ai_coach` | 67,177 | 15,293 | 9 | 28 KB | 74 KB (`ai_coach_provider.dart`) |
| `home` | 42,688 | 9,840 | 6 | 14 KB | 48 KB (`home_provider.dart`) |

The last four, together in one pull request (branch `last-rules-by-topic`, 2026-12-26), once 635, 643 and 648 were merged:

| Folder | Before | `CLAUDE.md` now | Topics | Median load per code file | Largest load |
|---|---|---|---|---|---|
| `supabase/functions` | 107,635 | 18,901 | 16 | 30 KB | 66 KB (`weekly-report/index.ts`), 66 KB (`ai-proxy/index.ts`) |
| `profile` | 86,576 | 6,601 | 13 | 12 KB | 49 KB (`profile_provider.dart`) |
| `train` | 56,787 | 7,072 | 10 | 14 KB | 66 KB (`train_provider.dart`, every topic but `receipt-and-edit`) |
| `plan_engine` | 50,774 | 7,574 | 6 | 23 KB | 56 KB (`plan_generator.dart`, `plan_engine_flags.dart`: every topic) |

Four agents proposed the split, one per file, each checked by the script of "Nothing lost"; the coordinator read them, checked every claimed wrong name in the code and wrote the files.
Three changes to the test: `index.ts` and `logic.ts` name a file only with their folder (every function has one); a Deno test beside its code needs no topic; the head of a table is known by the line under it.
After its first review: a name with a hyphen (every function has one) or written from the root of the repository counts; the last row counts without a line end; a table without a row and a heading without a word are faults.
"Every old line in exactly one new file" had not seen that a table head stood twice and that one sentence had lost its middle line to the general file. The split script now refuses a table head as a line of a topic, a paragraph that goes to
two files, and leaves no empty table or heading behind.
After its second review: an item that is indented or numbered counts, also after the section about tests; a name in the index must stand there whole; a concept in the index that its topic no longer has is a fault, as are rows without
their head; a path written in part (`tools/index.ts`) counts; what stands in a block of code is no list. This found eight rules of `plan_engine` and `coach-tools` that no index named.
The index names the functions of each topic beside its concepts. It names no switches: a switch is declared in a code file, and opening that file loads its topic; to find one from outside, `grep` the folder's `.claude/rules`.
No product code changes: the one Edge Function file in the diff (`_shared/cart_reply_legacy.ts`) has a pointer in a comment repointed. No deploy is owed for it; the next one of `ai-proxy` takes it along.

The same pull request closes three issues whose work is switched on, read again on 2026-12-26: OI-705 (the suggestion cards), OI-706 (the calorie and water loop), OI-707 (the training loop); OI-709 says what it still waits for.

The `paths` are the files a topic's text names (by the test's own rule) plus the files that use two or more of the names it explains, each looked at once.
`nutrition` and `home` join the size check (`kTrackedArtifacts`, the pinned list of its test, a baseline), and with the last four also `profile`.

Measured and left whole: `supabase/migrations` (33 KB; its rules bind every migration, no code file separates them), `auth` (28 KB, 16 code files, one sign-in flow), `onboarding` (25 KB, 13 code files, one flow).
All three are below the 40,000 characters at which an on-demand file is cut. Unchanged: `wardroom`, `admin`, `lib` (30 KB).

## Per pull request

1. Split, script, the tests that name the file, `flutter analyze --no-fatal-infos`, pre-commit gates; commit; pull request; `land_pr.sh <pr> --ci-only` green.
2. Review, fixes, second review, code review pass (B-pass).
3. `docs/plan-reviews/<branch>.md` (`branch:`, `review_rounds: 2`, `bpass: accepted`, `bpass_review:`), `docs/reviews/<branch>-bpass.md` (line `verdict: accepted`, a dated `## Tuning entry`), `land_pr.sh`.
   A sentence that another session adds to the old file meanwhile is carried into its topic; the script runs again.
4. OI-742 on the board says which files are done. No `closes-oi` trailer before the last of the eleven. `docs/audit/shorter-feature-rules.closure.yaml` lands with the features pull request: 14 entries
   (done `closed_in_commit`, six `verified_clean`, the waiting ones `upstream_blocked` with `reopen_when: the pull request is merged`; each later pull request flips its own).

## Rollback

Text and one test: revert the pull request.

## Review log

First method (shorten each row): two rounds on 2026-12-24, 1 P1 and 10 P2 folded in; dropped when the trial saved 6%. What still applies is above.

Topic split, round 1 (2026-12-24, context-blind Sonnet): 2 P1, 4 P2, 3 P3. Folded in: names of functions checked and not only file names, a size limit for topics, rows 67, 138 and 150 stay in `CLAUDE.md`, literal paths
instead of wildcards, the `paths` lists completed from the reviewer's table of callers, 126-129 described correctly, the hubs named.
Topic split, round 2 (on the split itself): 5 P3, converged; code review pass: 1 P2, 6 P3. See the record and the review file.
Features, round 1 (2026-12-24, on the split at ec60ff914, CI green): 4 P2, 7 P3. Fixed: `tool_dispatcher.dart` loads `cards`, the index names moved bullets, the sentence on new files. One P2 was wrong (`meals` loads the search tab through `widgets/log_food_modes/**`).
Features, round 2 (a18c3a5d6, CI green): 5 P3, converged. Fixed: four `paths` entries, "below" and "above" that crossed files. Code review pass: 1 P2, 9 P3. Fixed: the index check reads the topic's own row (proved by
a break on the real tree), and names that were false before the move, the only words changed in a rule:

- `ai_coach`: `appendInteraction` is `saveInteraction`; `ToolResult` is `ToolExecutionResult`; `syncDomain()` is the `SyncService` call; `ai_coach_screen.dart` and `food_search_sheet.dart` are the files that exist.
- `home`: the widget list and `homeNutritionProvider` (`nutritionSummaryProvider`); the count of invalidated providers left out.
- `nutrition`: five ways to log food, not two; `TodayMacrosCard`, `_buildNutritionTargets`, `_buildProjectionSubtitle` have their real names; the scan and cart limits per feature beside the shared ceiling.

The last four files: words changed where a sentence crossed files ("above", "below", which stages of the pipeline stand where, a line over a list that lost its heading), and names that were false before the move:

- `supabase/functions`: `validate-referral` is `redeem-referral`; `evening-alert` is no function; the routing table stands in lines 13-21 of `ai-proxy/index.ts`.
- `profile`: `profile_screen.dart` is `screens/profile/screen.dart`; `_ownLogsAreBack` is `ownLogsAreBack`; the write service calls `syncProfileNow`; the equipment lines of `sync_profile.dart`; `SubmissionsRepository`;
  what is refreshed after Edit Profile (`invalidateProfileDerivedSurfaces`; the row named two providers that do not exist and one that is not refreshed); the name of the sign-up date test.
- `train`: `train_screen.dart`, `active_workout_screen.dart`, `roadmap_screen.dart`, `preview_screen.dart` and `exercise_set_row.dart` are the files that exist; the line of `upsertScheduled`; the name of the completion test.
  Since the first review also: the reader `train_screen` in three rows is `screens/train/screen.dart`.
- `plan_engine`: the file of `detrainingFactorForGap`; two line numbers; the switches of the triggered deload are `disable_*`; the test of the goal, equipment and days contract is `generator_golden_test.dart`.
- `supabase/functions` also: the words that `vision_analysis_daily_cap_test` pins; a heading of its own for the rule about who is PRO, which stood under `consume-day-swap`. New: one line in `push` that points to the rule of `notification_preferences`.

The last four, round 1 (2026-12-26, on 2d0b9af49, CI green): 3 P2, 8 P3. Fixed: the torn table and sentence of `ai-proxy`; the test's blindness for a hyphen; `plan_engine_flags.dart` loads every topic whose switches it declares, `plan_generator.dart`
and `models.dart` the topics whose fields they hold, `ai-proxy/index.ts` the chat archive; fourteen pointers in other files; a test named in `functionality-flow.md` that does not exist. Not taken: splitting `progress-ports` and `photo-timeline` further
(both under the limit; each port is used by several of the others), moving four short pitfalls out of the general file (each binds more than one function: the cron key, the bot token, the client's error on a 409, the tier).
The last four, round 2 (2026-12-26, on a3da12859, CI green): 1 P2, 9 P3; no rule lost or torn, by a script of the reviewer's own. Fixed: the guard's check of the index (above), eight index names, four guiding lines for a reader who sees only the topic,
the sentences of this plan that said more than was done. Not taken: switches in the index (reason above); a check that a section keeps its heading (a topic has its title, and the index does not hang on sections).
