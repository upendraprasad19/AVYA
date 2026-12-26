---
reviewed_at: 2026-12-24T21:14:08+05:30
staged_against: 6b768805d1cc1133271a5f4bc0afc081240685f8
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [doc_vs_code, guard_without_its_mirror, silent_reader_of_moved_text, test_power, writer_reader_drift]
findings_count: 7
verdict: accepted
---

# Code Review - shorter-services-rules (pull request 649, head 6b768805d)

Summary: no P0, no P1. The move is clean: every non-empty line of the old `lib/core/services/CLAUDE.md` (100,457 bytes on origin/main) is, with its multiplicity, in the new
CLAUDE.md or exactly one topic file, except the three lines of the documented merge at old 126-129 (and the `updated:` date); the new lines are only frontmatter, headings, table heads, the
index and the merged sentence. The index names every table row and pitfall of every topic. The test is green (15 s, almost all of it compile) and I could not find a live case it misses.
What I found: the script edits have no test of their own, the test's name-finder has blind spots that are latent today, the size budget no longer sees the topic files, one rule that is
false (carried over), and three stale pointers. Per the brief I read 40+ moved claims against code (list under "What was clean").

## Finding 1 - P2 - guard_without_its_mirror
- **file:line:** scripts/check_claude_md_citations.dart:89-93, 118, 121 and scripts/validate_markdown_links.dart:12-16, 28, 31 (the new `_isRuleFile`)
- **claim:** the enforcement was widened (Gate 26 now reads 15 more files), but nothing proves the widening. The only test of the gate, `test/scripts/claude_md_citations_letter_suffix_test.dart`, builds a fixture with `lib/` and `supabase/` holding no `.claude/rules` folder (its header, lines 23-53; `grep -n rules` finds nothing). Put `_isRuleFile` back to `endsWith('CLAUDE.md')` and no test reddens: a dead `§N` in a topic file passes unseen, the exact silence OI-742 is about. `validate_markdown_links.dart` is advisory and unwired (`check_gate_scripts_wired.dart:162`), so that half is low stakes. CLAUDE.md rule 21 asks a regression test for a fix, and this is a coverage change of a live gate.
- **verification:** I ran the CURRENT script in a scratch fixture (`lib/a/.claude/rules/t.md` containing `see §99`, root CLAUDE.md with only `## 4. X`): `[Gate 26] FAIL: 1 broken §N citation(s): lib/a/.claude/rules/t.md:1 → §99`. So the new code works; the old script from origin/main on the same fixture prints PASS (it only matched `CLAUDE.md`). A test that writes this fixture would fail without the edit. Windows: `_rel`/`replaceAll(r'\\','/')` is applied before the `contains`, hidden folders are listed by `listSync` on both systems: no defect found.
- **suggested-fix:** add one case to `claude_md_citations_letter_suffix_test.dart` (a `§99` in `lib/x/.claude/rules/t.md` fails, a valid `§4` passes), run it once with the edit reverted and write the number of reds in the diagnose note.
- **status:** fixed: a fixture with a dead citation in a topic file; it went red when the scan was put back to `CLAUDE.md` only.

## Finding 2 - P3 - doc_vs_code
- **file:line:** test/scripts/rule_topic_files_test.dart:84-100 (`declaredNames`), 141-146 (use)
- **claim:** the check "a rule that names a function loads the file that declares it" only sees names that match four regexes. I fed the function samples: NOT found are a top-level or `static` `final` / `late` value (`final bazQuxBox = 3;`, `static final fooBarMap = ...`, so every Riverpod provider: 49 such lines in the folder, e.g. `hiveSessionOwnerProvider`, `subscriptionServiceProvider`), a signature whose name sits on its own line (`Future<void>\n  fooBarBaz(`), a record return type (`(int, String) pairOf(...)`, `({int a}) recordOf()`), a function-typed return (`static Future<void> Function(int)? hookFor(`), `mixin class`, an operator, a member 4 spaces deep, and a `void Function() hook = ...` field. For `.ts` / `.sql` (the loop reads both, line 182) `export const x =` and `CREATE FUNCTION public.x(` are never found, which matters when `supabase/migrations` joins. A name declared in two files (a stub and a web pair) is skipped on purpose by `where.length == 1`, and so is any name shorter than 6 characters or without a capital.
- **verification:** probe script over the test's own regexes (scratchpad, 36 sample lines). I then looked for a LIVE miss: for every top-level / `static` final and constructor name of the folder that a topic backticks, whether the topic loads its file: none today. Also a wider scan of every backticked identifier of each topic that occurs in exactly one folder file the topic does not load: the hits are all helpers on the exception list, `food_database` / `current_rank` (strings) or code OUTSIDE the folder (finding 7). So latent, not live.
- **suggested-fix:** add `final|late final|var` top-level, `static final|late` and `export const|function` forms and a note in the header "functions, types, constants and getters only; values and providers are not seen", or list the limit in the plan. The unit under test has fixtures for the forms it does cover; add one per added form.
- **status:** fixed for providers, static finals, `mixin class`, `export const` and SQL functions, with a fixture. Accepted: a name declared in two files points to no single file; a word without a capital or underscore is a word.

## Finding 3 - P3 - blast_radius_mismatch
- **file:line:** scripts/check_context_artifact_budget.dart:59 (`kTrackedArtifacts`), test/scripts/rule_topic_files_test.dart:54-57, backups/context_artifact_sizes.json:22-24
- **claim:** the size budget (+50% blocks every commit) followed only `lib/core/services/CLAUDE.md`, and the baseline for it was rewritten by hand from 70,971 to 20,059 (the byte count is right, `wc -c`). The 80 KB of rules it used to hold are now in 15 files that no budget gate tracks. The only bound is the test's 25,000 characters per topic: a topic can grow from 17.9 KB (food) to 25 KB, sync-restore from 12.5 KB, and no number ever says the whole folder grew. Measured: a session that edits `sync_service.dart` now loads 106,085 bytes (CLAUDE.md + 12 topics), MORE than the 100,457 it replaced; `sync_flags.dart` 96,908; `sync/sync_workout.dart` 68,366; the median code file 31,786 (the plan's figure of 32 KB is right). The plan states the hubs gain nothing, but nothing watches them either.
- **verification:** per-file sum of CLAUDE.md bytes and the matching topic sizes (script in scratchpad); `dart run scripts/check_context_artifact_budget.dart` reads only the list above.
- **suggested-fix:** either add a "largest loaded size of any code file" assertion to the new test (a number near today's 106 KB, so growth of a hub needs a decision), or track the topic files through a glob in the budget gate. State in the plan which one.
- **status:** accepted, stated in the plan: a percentage band would block one new row in a 1 KB topic, the 25,000 limit bounds each topic; the hubs gain nothing.

## Finding 4 - P3 - test_power
- **file:line:** test/scripts/rule_topic_files_test.dart:212-216 (the first test), 160-162
- **claim:** two limits of the test that the header does not say. (a) I removed every `paths:` entry of the real tree, one at a time (199 mutants): 39 leave the test green (listed: `health.md -sync_service.dart`, `payments.md -sync_service.dart`, `sign-out.md -sync_service.dart`, `streak-rank-phase.md -swap_service.dart`, `-workout_schedule_write_service.dart`, `-phase_progress_reconciler.dart`, `schedule.md -plan_window_reanchor.dart`, `-workout_schedule_read_service.dart`, `target-history.md -sync_flags.dart`, `coach.md -supabase_service.dart`, and 29 more). By the plan these are callers the text does not name, so they cannot be seen; a mutant that drops a caller path is the way this list rots, and review 1's caller table is the only proof. (b) Only `lib/core/services` is asserted to exist (line 213); the later features (nutrition, ai_coach, home, migrations, auth, onboarding) join "free", so deleting or renaming a future `.claude/rules` folder removes its checks and every later test stays green.
- **verification:** mutation harness over `problemsOf` and the real files (scratchpad `mut.dart`): 199 mutants, 39 survivors. Rest of the run: `dart run` printed `base: []`.
- **suggested-fix:** (a) write the survivors' caller list into the plan-review record as the unproven part, and keep review 1's table in the repository (the plan names it only in prose); (b) a roster constant `_expectedFolders` that each later pull request extends.
- **status:** fixed for the folder (a folder with an entry in the test must still have topics). Accepted for the 39 paths of callers: the `paths:` list is itself the record, a removal shows in the diff.

## Finding 5 - P3 - doc_vs_code (pre-existing, carried over)
- **file:line:** lib/core/services/.claude/rules/payments.md:21 (was CLAUDE.md:62 on origin/main)
- **claim:** the concept `subscription_state` names `subscription_service.dart` `setPro` as the writer. No `setPro` exists in `lib/` (only a test helper `_setPro` in a contract test). The writer today is `writeSubscriptionState` (lib/core/services/subscription_service.dart:317), with `markPaymentInFlight` / `clearPaymentInFlight` (258, 279). A session that greps the writer from the rule finds nothing, in the file that is the platform-tier `subscription_service.dart` rule.
- **verification:** `grep -rn "setPro\b" lib` (only the rule); `grep -nE "Future<[^>]*> \w+\(" subscription_service.dart`.
- **suggested-fix:** change `setPro` to `writeSubscriptionState` (a word change in a moved row: say so in the plan, it is the one place the move is not verbatim besides 126-129).
- **status:** fixed: the row names `writeSubscriptionState` (`subscription_service.dart:317`).

## Finding 6 - P3 - silent_reader_of_moved_text
- **file:line:** docs/architecture/hooks.md:878, docs/architecture/sync.md:812, docs/architecture/services-detail.md:296 (also line 3), CLAUDE.md:2 header
- **claim:** four statements point at text that is no longer where they say. hooks.md:878 is a copy of the root section 7 row and still reads `lib/core/services/CLAUDE.md` only (the root row was changed in this PR; the copy was not). sync.md:812 says "device row in `lib/core/services/CLAUDE.md`": the row is in `.claude/rules/streak-rank-phase.md` (the index names it, so a reader still lands, but not from that sentence). services-detail.md:296 "the condensed row in `lib/core/services/CLAUDE.md` (fix b2baab45, diagnose f7b2c9)": that row is in `.claude/rules/sync-restore.md`. The root header (CLAUDE.md line 5) says per-feature rules are "nested `lib/.../CLAUDE.md`".
- **verification:** `grep -rn "services/CLAUDE.md" docs lib supabase`, `grep -l f7b2c9 lib/core/services/.claude/rules/*.md` (sync-restore.md only). No test or script reads any of the four (grep of `test/`, `scripts/`, `.claude/`: the only readers of the file name are the budget list, its list test, two comments in `check_cqrs_query_naming.dart:26` and `check_hive_first_pattern.dart:47`, both true after the move).
- **suggested-fix:** change the three docs to "the topic file named in the index of `lib/core/services/CLAUDE.md`"; add "or `<folder>/.claude/rules/<topic>.md`" to the root header and to the `update-docs` skill's batch row if there is one (the path mapping is done).
- **status:** fixed: hooks.md, sync.md, services-detail.md and the root header.

## Finding 7 - P3 - doc_vs_code (limit, pre-existing)
- **file:line:** lib/core/services/.claude/rules/sign-out.md (row "A late sign-out teardown ... (a8d3f5)"), target-history.md (`mergeCloudProfileWithTargets`), exercise-media.md, streak-rank-phase.md
- **claim:** topics govern code that lives outside `lib/core/services` and therefore can never load for it: `AuthNotifier._teardown` / `_stepMayRun` / `_performSignOut` (lib/features/auth/providers/auth_provider.dart), `mergeCloudProfileWithTargets` (lib/features/profile/services/profile_cloud_merge.dart:37), `ExerciseMediaRepository` callers in `lib/shared`, `RestoringScreen._ensureOwnershipBeforeHome`. Editing `auth_provider.dart` to add a destructive teardown step is exactly the case the rule says "joins `_stepMayRun`", and it loads neither the topic nor (before) the services file, so nothing regressed; but the test's "a rule names a file that does not load it" cannot see it (code outside the folder is not in `code`), and the plan's claim "what it cannot see: a caller a rule governs without naming it" understates this named case.
- **verification:** `grep -rn "_stepMayRun" lib` (auth_provider.dart, auth_session_epoch.dart); `grep -c "TeardownGate" lib/features/auth/CLAUDE.md` = 1 (a pointer, not the rule).
- **suggested-fix:** a one-line pointer in `lib/features/auth/CLAUDE.md` and `lib/features/profile/CLAUDE.md` ("the teardown gate rule is `lib/core/services/.claude/rules/sign-out.md`"), and a sentence in the test header about the folder boundary.
- **status:** accepted: code outside the folder never loaded the old file either; its own feature rule file cites the row by name.

## What was clean (no finding)
- Move: every non-empty old line is present with its multiplicity; the three missing lines are the old 126-129 merge, which services-detail.md keeps verbatim (docs/architecture/services-detail.md:316-321) and the longer form in schedule.md:49 reads correctly. Every topic table row and pitfall appears in the index row of its topic.
- Claims read against code (all true today): hive_service compacts 8 boxes (`_compactableBoxNames`) every 7 days via `last_compact_at`; `TargetHistoryService.maxEntries = 400`; `pushIdle` 30 s, `pushCap` 60 s, `summaryIdle` 5 min (sync_service.dart:463-465); `DaySwapRules.maxWeeksAhead = 8`; `disable_cqrs_pure_pro_read` and the three subscription entry points; `ErrorTelemetry.highPriorityOpTypes`; `check_sync_hash_skip_atomicity.dart`, `ClearAllResult`, `_passGaps`, `UnsentPushes`; the five `*Now()` callers (migrator, simulation x2, onboarding, coach_memory_service); `RequestGate.maxRetries = 2`, `disable_request_gate`; `kProviderRetryBaseDelay` 500 ms and `kDefaultFunctionTimeout` 120 s, delete-account 150 s; `isSessionWipeRunning` readers (guarded_box, migrated_key, app_router `ownerOpenForGate`), `hardeningSwitchKey`, the 60 s repair cooldown; `signOutTimeout` 20 s; speech `settle` 150 ms, `startTimeoutFirstUse` 45 s, `initializeTimeout` 60 s; the water range (ownFloor 2000, floor 2500, ceiling 5000, `setUserOverride` clamp, `WardNumberInput` in the sheet); `steps_reread` 14 days; `measurement_flags` key; migrations 149 and 190 and `merge_target_history`; `coldStartRedirectFor` / `initStarted`; `telemetry_event_kinds.dart`; `PaymentCopy.trialUpgradeUnavailable`. A scan of every backticked file name, `Class.method` and camelCase name of CLAUDE.md and the 15 topics against lib/ and supabase/functions: the only unmatched ones are test helpers (they exist under test/), names the text says are gone (`countBlankDays`, `op_types_canonical.dart`, `deleteWithUndo`: stated as the old name) and `setPro` (finding 5).
- Kill switches: for every `disable_*` name in a topic, every non-test file of the folder that holds it is loaded by that topic (none missing).
- Silent readers: no test, script, skill, command, hook or yaml reads `lib/core/services/CLAUDE.md` by content; the budget list and its test (`context_artifact_tracked_list_test.dart:39`) read the name and size only; `check_no_deferral_euphemism.dart`'s staged half scans every added `*.md` line, so the topic files were swept at add; Gate 44 matches `/CLAUDE.md` and has no rule-file input. `blast_radius_from_diff.dart` classifies the topic files `account` (lib/core/**), the old file's tier. Gate 26 passes on the real tree (31 files, 4146 sources).
- Test regexes: front matter parse, pattern shape (`[\w./-]+(/\*\*)?`), CRLF handled for topics, Windows paths slashed in both reader and test, walks `.claude/rules` under hidden directories, 15 s run (compile), no I/O besides reading. Each of the 10 fixtures fails when its check is neutered (I read them; the plan records the 5 real-tree mutations).
- Plan: the table of old lines, the 32 KB median and the hub figures hold (31,786 / 106,085 / 96,908 / 68,366).

## What I did NOT check
- Claude Code's own loading: that a literal `paths:` entry such as `sync_service.dart` or `sync/sync_coach.dart` and `dir/**` load in a NESTED `.claude/rules` for every form used. The plan cites a dummy-rule test and plans a live `InstructionsLoaded` check (section "Nothing lost" 3); neither is in the diff, so it is still unproven for the real lists.
- The other roughly 150 moved rules (only a sample, about 40 claims, was read against code); `schedule.md`, `food.md` and `sync-restore.md` were sampled lightly.
- No full test suite or gate loop was run (CI green is taken as given); only the new test, Gate 26 and `validate_markdown_links.dart` were run, the last prints many pre-existing broken links under docs/ and exits 1 (unwired, advisory).
- Whether the plan-review record and the `## Triage
Three fixed (1, 5, 6), two fixed in part (2, 4), two accepted with the reason (3, 7); no P0 or P1. Coordinator, 2026-12-24.

## Tuning entry` of this review satisfy the merge gate: the record `docs/plan-reviews/shorter-services-rules.md` does not exist yet on this head.
- `origin/main` movement after this head (a new sentence added to the old file by another session would be lost: the plan says the script runs again).

## Founder triage notes
<filled in by founder during triage>

## Tuning entry
- **2026-12-24** - blast-radius platform - 7 findings (0 P0, 0 P1, 1 P2, 6 P3); 0 false_alarm; tuning: when a pull request widens what an existing gate reads (a new folder pattern), ask for a fixture of the new input in the gate's own test; and when a split loads rules by path, measure the largest per-file load and the survivors of dropping each path before trusting a "no gap" test.
