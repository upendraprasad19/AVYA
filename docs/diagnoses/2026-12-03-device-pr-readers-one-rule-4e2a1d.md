---
bug_id: 4e2a1d
date: 2026-12-03
batch: coach-parity-l4e-i-b2a-i
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative), not reported by a user. On the device, the workout
  receipt's PR lines (Home's View Card, the calendar day sheet's View Workout Card, the Active Workout completion
  sheet's SHARE YOUR SESSION), the Train rows' PR trophy (a done day, a logged rest day, today's LOGGED SO FAR) and
  the exercise preview sheet's logged rows read the stored `log['is_pr']`. That flag is written by
  WorkoutWriteService._rescanPrFor: weight only, dated by `date` only. The app's own PR card (loadAllExercisePRs) and,
  since 4e-i-b1, the cloud flag use the one rule (prFlagsOf): a first push-up, plank or run log showed no trophy, a
  later lower log could keep one, and the receipt priced a PR by top-level weight or the SUM of reps.
concept: >
  A second derivation of what the app already decides (the initiative's class, founder ruling (c)). The fix makes
  every device reader of a row's PR state read the app's rule through ONE provider (devicePrFlagsProvider), with the
  stored flag kept only where the provider cannot know better (a key it has not seen, a row written after it built,
  the rule switched off or unreadable).
sot_registry_entry: >
  device_pr_rule_readers (new concept): writer the rule prFlagDetailsOf and the provider devicePrFlagsProvider;
  readers the receipt (fromExerciseLogs with prFlags), the Train rows (expanded_exercises.dart) and the preview sheet.
  exercise_personal_records: class_constraints amended (the PR LIST's only UI read path stays allExercisePRsProvider;
  per-row flags come from devicePrFlagsProvider) and its provider_invalidation_set gains devicePrFlagsProvider.
writers:
  - { file: lib/features/train/services/exercise_pr_flags.dart, method: "prFlagDetailsOf — the rule's per-row details (one walk with prFlagsOf)", line: 105 }
  - { file: lib/features/home/providers/device_pr_flags_provider.dart, method: "DevicePrFlagsNotifier.build — the rule for every exlog key, builtAtMs", line: 79 }
  - { file: lib/core/services/workout_write_service.dart, method: "_rescanPrFor — the stored flag (the fallback; unchanged)", line: 479 }
readers:
  - { file: lib/features/train/widgets/workout_receipt_card.dart, method: "WorkoutReceiptData.fromExerciseLogs — PR lines", line: 331 }
  - { file: lib/features/train/screens/train/expanded_exercises.dart, method: "_buildExpandedExercises / _loggedExerciseRows", line: 6 }
  - { file: lib/features/train/screens/train/exercise_preview_sheet.dart, method: "_showExercisePreviewSheet — not-done rows and the done chip", line: 6 }
  - { file: lib/features/home/screens/home_screen.dart, method: "_buildTodayRow (watch) and the DayDetailSheet getter", line: 805 }
  - { file: lib/features/home/widgets/day_detail_sheet.dart, method: "View Workout Card tap", line: 404 }
  - { file: lib/features/train/screens/active_workout/completion_sheet.dart, method: "_showWorkoutReceipt", line: 120 }
hive_key_prefix: exlog_ (read only)
hive_key_formula: unchanged (WorkoutWriteService.exlogKey); readers key a row by its Hive key (getExerciseLogsForDate's `id`, the receipt's logId, exerciseLogEntriesForIstDate's key).
sync_methods: []
restore_methods: [_restoreExerciseLogs (unchanged; its tick reaches the provider through allExercisePRsProvider)]
cloud_table: none (device readers only)
cloud_columns: []
contract_test_path: test/contracts/device_pr_rule_readers_behavioral_test.dart
related_bugs: [4e1b1a, 4e1a7c, 83e031]
recurrence: >
  The initiative's class, not a recurrence of a fixed bug. 4e1b1a (b1) made the cloud flag the app's rule; this piece
  makes the device's UI readers the same rule. 83e031 (one PR card) is the same "one reader" move for the PR LIST.
ist_handling: >
  The rule's day is exercisePrDayOfRow (the app's IST day rule). The keyed day read keeps exerciseLogsForIstDate's
  index-then-scan order and its IST date match (istDateForExlogRow).
cross_account_guard: >
  The provider watches authUserIdTokenProvider first: '<anon>' gives `unavailable`; the wipe flag
  (HiveUserSession.isSessionWipeRunning), the kill switch and any throw (a closed or guarded box) give `unavailable`,
  so every reader falls back to the stored flag, never to "no PR anywhere". The tripwire
  signed_out_provider_rebuild_behavioral_test has the new file's row and a case over the three sign-out windows.
provider_invalidations: >
  devicePrFlagsProvider watches allExercisePRsProvider, so every existing PR-list invalidation rebuilds it. New or
  moved invalidations: the edit sheet (through a container captured before the first await), _persistCompletion (a
  finally with its own try), a failed coach log_set, and a chat draft that stops early after a saved row.
telemetry_op_types: >
  New non-fatal reason persist_completion_pr_invalidate (the finally's invalidate threw on a disposed notifier).
forbidden_patterns_checked: >
  Gate 50's `is_pr.*>=` (the compare and the stored read sit on different lines); no `Hive.box(` in a widget; no
  `ref` use after an await in the edit sheet's save; no user id or score in the repo (public).
proposed_fix: >
  (1) prFlagDetailsOf: a details sink in the one walk (PrFlag {isPr, value, text}). (2) devicePrFlagsProvider in its
  own file, identity equality, builtAtMs. (3) DevicePrFlags.isPrOf / ruleFlagOf: the rule for a seen key written
  before the build, else the stored flag. (4) The keyed sibling exerciseLogEntriesForIstDate. (5) The readers. (6)
  The freshness writers. (7) Kill switch disable_device_pr_rule (SyncFlags.devicePrRuleEnabled).
regression_test_planned: >
  test/contracts/device_pr_rule_readers_behavioral_test.dart; test/contracts/device_pr_rule_widget_readers_behavioral_test.dart;
  test/contracts/device_pr_rule_freshness_writers_behavioral_test.dart; test/contracts/device_pr_rule_coach_refresh_behavioral_test.dart;
  test/contracts/device_pr_rule_caller_wiring_test.dart (presence only); test/train/exercise_pr_flag_details_test.dart;
  test/features/train/edit_sheet_dismissed_mid_save_test.dart; test/contracts/pr_flag_one_rule_behavioral_test.dart (oracle clauses).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "The rule's details, the provider, six readers, four freshness writers, the keyed day read, the switch; flutter analyze clean; the targeted suites green." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "No Hive write added; the stored is_pr is still written by the rescans (removed by b3) and is the readers' fallback." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No server read or write." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "None." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No Edge Function." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "None." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "None." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "The device now shows the flag b1 pushes: the same rule over the same rows (the oracle pins the details' isPr equal to prFlagsOf on 300 histories)." }
impact_analysis: >
  Platform tier (exercise_pr_flags.dart, sync_flags.dart). The UI readers of a row's PR state now agree with the PR
  card and the cloud. The coach snapshot still reads the stored flag (b2a-ii). OFF (configBox disable_device_pr_rule)
  runs today's readers byte for byte. Rollback: the switch, or revert the merge.
---

# Every device reader of a row's PR state reads the one rule (OI-538 Landing 4e-i-b2a-i)

## What was wrong
See the symptom. In one line: the trophy and the receipt's PR lines came from a weight-only write-time rescan, while
the PR card and (since b1) the cloud use the app's rule.

## The fix
- **The rule's details** (`prFlagDetailsOf`): the SAME walk as `prFlagsOf` with a sink for each valued row's value;
  `PrFlag.text` is the PR list's `ExercisePR.formattedValue` (one formatter).
- **The provider** (`device_pr_flags_provider.dart`): watches the token (`'<anon>'` gives `unavailable`) and the PR
  list (so every PR-list invalidation rebuilds it), records `builtAtMs` before the box read, and gives `unavailable`
  for the switch, the wipe flag or any throw. Identity equality: every rebuild notifies (round 5 seat 9 F1).
- **Freshness by construction** (`DevicePrFlags.isPrOf`): a seen key whose `updated_at_ms` is before the build reads
  the rule; a row written at or after the build, or a key the provider has not seen, reads its stored flag, which its
  writer set at write time (today's answer). The rule takes over at the next PR-list invalidation.
- **The readers.** The receipt takes `DevicePrFlags? prFlags` (null or off = today's lines): ON, a name gets ONE line,
  from its first PR row in the receipt's order, printed `<stored name, trimmed> — <PrFlag.text>` (the name alone when
  the text is empty), or today's line when the stored flag decided. Home's Today row WATCHES the provider; the day
  sheet takes a getter called at each tap (null once Home is gone); the completion sheet reads it at the tap. The
  Train rows watch it in the build chain; the preview sheet reads it once when it opens.
- **The writers that could leave a seen key stale** now invalidate the PR list: the edit sheet (a container captured
  before the first await; its `ref` throws once the sheet is dismissed), `_persistCompletion` (a `finally` with its
  own try), a failed coach `log_set` (`logExercise` can write and still fail), and a chat draft stopped early after a
  saved row.
- **Kill switch** `disable_device_pr_rule`.

## Stated
- **Intended output changes, ON:** the receipt's PR line text is the PR list's (`82 kg`, `82.5 kg`, the best set's
  reps, `2m 30s`, a distance or duration), where today it was `82kg` (rounded), the row's TOTAL reps, or the name
  alone for timed and cardio; and twins (two rows of one name in one receipt) show one line, where today each flagged
  twin showed its own. The line comes from the first PR row of the name in index order, so a lower twin can be the one
  shown (twins are OI-567; b2b merges them).
- **Until b3:** the completion sheet's "NEW PERSONAL RECORDS!" banner (`detectedPRs`) and the in-memory
  `fromActiveWorkout` fallback receipt stay on today's path, so the banner and the receipt in one sheet can differ.
  (2026-12-03, OI-538 4e-i-b3-i, diagnose `b3e1a7`: the banner now reads the same rule; it lists the records the
  session RAISED (`beaten`), the receipt lists the rows that ARE a PR (`isPr`), one rule and two questions.)
- **NaN:** the rule never flags a NaN-valued row (a NaN value comes only from a top-level weight on a type with no
  per-set read; a per-set NaN is skipped by the per-set max). The PR LIST can pick a NaN row
  (`exercisePrRowReplaces` falls through to the day when both comparisons are false). +Infinity can be flagged; its
  text is empty and the receipt prints the name alone.
- **Residue (no reader is wrong for the row written):** a row whose rule result moves WITHOUT its own write and with no
  invalidation yet (a sibling of an edited row) keeps the provider's last answer until the next invalidation.
  Writers with no invalidation: `_healMismatchedExerciseLogs` (session start; changes `sets`, not the stored flag) and
  the dev simulation. A row stamped in the future (a device clock moved forward, then back) reads its stored flag until
  its next write.
- **The preview sheet's done chip** (`exercise_preview_sheet.dart`, the `day.isDone` branch) is converted but not
  reachable today: the only caller (`week_rows.dart`) opens the sheet for not-done, not-rest, not-today days only (a
  done day expands inline). Pinned by the shared `isPrOf` cases, not by a widget case.
- **The failed `log_set` refresh** is pinned on a failure that wrote nothing (a refused payload): no seam reaches the
  inner throw after `logExercise`'s put. The branch is what the test kills.
- **Cost:** one whole-box pass per PR-list rebuild, measured 72 ms (warm, in the file's run) to 341 ms (a cold solo
  run, B-pass seat C) over 2,000 rows on the VPS; the test's budget is 2,000 ms, absolute. It runs on invalidation,
  never per frame.
- **`_persistCompletion`'s order, as built:** the PR list is invalidated LAST, in the `finally`, after the writes,
  `isComplete` and the four other invalidations (plan v5.1 said "before `isComplete`"; the wrapper keeps the original
  order instead). No frame can fall between: the `finally` runs in the microtask right after the writes return.
- **A failed build is cached as `unavailable`** (the box not yet open at sign-in, a wipe running while the token is
  still set): every reader shows the stored flag until the next PR-list invalidation or token change; the sign-in
  restore's tick usually comes next (B-pass seat A F1). Never "no PR".
- **The flip** reaches the readers at the provider's next rebuild (a PR-list invalidation or a restart); configBox is
  per account, so the switch is per account.

## Mutations
Mutation script (scratch `b2ai_mut.py`): each mutant is ONE replacement that must match exactly once, the target test
run, then the file restored from a pre-mutation copy with a sha256 check (never `git checkout`). 19 mutants, all red;
none was a compile or load failure (M6's `HiveError` is the throw the mutant lets out of the provider):
- **Receipt:** M1 the rule branch reads the stored flag (5 red); M2 one line per name dropped (the twins case).
- **The reader rule:** M3 `>=` to `>` (the at-build stamp case); M4 an unseen key reads "no PR" (3 red); M5 the
  freshness arm removed (2 red).
- **The provider:** M6 the catch narrowed (the closed-box case throws); M7 the v5 equality restored (the identity /
  notify case); M19 the kill switch ignored (4 widget cases red).
- **The rule's details:** M8 the sink not filled (2 red in the details file).
- **Widget readers:** M9 the DONE row reads the stored flag; M10 the logged rows (rest, today; 2 red); M11 the preview's
  not-done rows; M12 the day sheet drops the getter.
- **Freshness writers:** M13 the edit sheet's invalidations back behind the mounted check (red after the 60 s wait:
  nothing invalidated); M14 the completion's `finally` invalidation removed (2 red); M15 the failed `log_set` refresh
  removed; M16 the draft's early-stop refresh removed.
- **Presence pins (no HomeScreen widget harness exists):** M17 Home stops watching; M18 the completion sheet stops
  passing the flags. The Home getter's `mounted` guard is presence-pinned only (the plan's "disposed host" widget case
  needs a HomeScreen harness).

M16 replaced the helper's body, so it killed all three early-stop sites at once; the behavioral case reaches the
owner-change site. Since the B-pass the three sites share one local tail (`stopEarly()`), pinned by a source count
(three `return stopEarly();`, one direct `DraftSubmitOutcome(...)` inside the tail).

## B-pass mutation sweep (seat B) and its fold

Seat B (the mutation adversary, its own detached worktree of `feab81c06`) ran 49 mutants of its own against the 11 test
files of this landing: 23 red and 26 green (its summary line swapped the two counts; its table is right). N46 (the
kill switch's catch) was not run (its text matched 23 places). The fold added a pin for every green mutant that changes
behaviour, and the re-run against the fold tree turned 21 of the 26 red, plus N46:

- **Provider:** N4 (`stamp is int`: a double stamp at or after the build is a stamp), N46 (a closed config box leaves
  the rule ON).
- **Receipt:** N10 / N11 (the twin key's case and padding: three flagged twins the rule has not seen print one line),
  N13 (a rule PR with no printable value prints the bare name), N14 / N15 / N17 (null and OFF print today's reps line,
  a name-only line and BOTH flagged twins, also for an OFF flags object that holds answers).
- **The keyed day read:** N21 (index order kept, not the key order), N23 (the plain list in the same order), N24 (a
  returned row is a copy), N25 (the scan keys by the Hive key, never a stored `id`).
- **Widget readers:** N26 (the day sheet's getter is not read when the sheet opens), N33 / N34 (an open DONE or REST
  expansion re-renders after a PR-list invalidation, no reopen).
- **Coach:** N36 (a failed intent that is not `log_set` leaves the PR list alone), N38 (a card replaced before any save
  does not refresh), N40 (a card replaced between two exercises after a save refreshes; reached through the new test
  hook `DraftSubmitDebug.debugAfterExercise`), N39 in its `stopEarly` form.
- **Completion and edit sheet:** N42 (a notifier disposed mid-completion rethrows the ORIGINAL error), N45 (the dismissed
  sheet refreshes Home's today card too).
- **Details:** N49 (an undated row keeps its value), N50 (no value prints nothing).

Argued equivalent (green by design, stated):
- **N2** (the wipe arm dropped): during a wipe the guarded box serves `GuardedBox.empty`, whose read throws ("rawBox
  unavailable during auth/Hive disagreement", probed with the auth uid set as on a device), so the build's catch gives
  `unavailable` either way. The new case pins that outcome.
- **N3** (`builtAtMs` read after the box): the build is synchronous; the instant moves by under a millisecond.
- **N30 / N31** (the preview sheet's done rows): the preview sheet opens only for a day that is NOT done
  (`week_rows.dart:230`, the `else` after `day.isDone` expands inline), so its done-row branch has no caller; N30's
  closure is still called before the sheet opens for the not-done rows.
- **N37** (a refresh on a successful `log_set` too): the success path invalidates the same providers, and an
  invalidation is lazy, so a second one builds nothing more.

## Found while folding

`WorkoutReceiptData._taglineSeed` called `volume.round()`, which throws on a non-finite volume: a weight past double
range (the edit and log fields take digits and a dot, so a 309-digit number; or a coach `1e999`) made the receipt fail
to build. The seed now uses 0 for a non-finite volume. Pinned by the +Infinity receipt case (mutant T1 red).
