---
reviewed_at: 2026-12-03T11:53:48+05:30
staged_against: feab81c06 (three-dot diff origin/main...HEAD) plus the uncommitted fold round
blast_radius: platform
reviewer: claude-sonnet-via-skill (three fresh seats, context-blind: seat A the code lenses, seat B mutation and tests in its own detached worktree of feab81c06, seat C records, cites and tests-as-documented)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 22
verdict: accepted
verdict_note: no P0 from any seat; seat B's one P1 (the Train rows' watches unpinned) and every P2/P3 folded or answered in the diagnose doc (docs/diagnoses/2026-12-03-device-pr-readers-one-rule-4e2a1d.md, sections Stated, B-pass mutation sweep, Found while folding); founder standing authorisation for the coach-parity board (pushes, merges, deploys)
---

# Code Review (B-pass) - OI-538 Landing 4e-i-b2a-i, PR #407

CI on PR #407 was green on `feab81c06` (full suite, sweeps ran) before the seats were dispatched. No seat found a P0:
no wrong trophy on a seen row, no lost refresh on the success paths, no broken reader. Seat B's mutation sweep left 26
of its 49 mutants green; the fold pinned 21 of them, plus N46 (not run by the seat) and T1 (the tagline fix), and
argues the other 5 equivalent. The fold re-ran the 11 test files of this landing (282 tests), whole-project analyze
and the gate loop.

## Seat A (code)

### Finding A1 - P3 - function_exception_swallow
- **file:line:** `lib/features/home/providers/device_pr_flags_provider.dart` build catch
- **claim:** a failed build (the box not open yet at sign-in) is cached as `unavailable` until the next PR-list invalidation or token change.
- **status:** answered. The fallback is the stored flag, never "no PR"; the sign-in restore's tick usually rebuilds it. Stated in the diagnose doc.

### Finding A2 - P3 - writer_reader_drift (intended)
- **file:line:** `workout_receipt_card.dart` PR lines
- **claim:** rule ON changes the line text (PR list's formatter) and gives one line per name.
- **status:** no action; stated as intended in the plan v5.1 and the diagnose doc.

### Finding A3 - P3 - blast_radius_mismatch
- **file:line:** `train_provider.dart` `_persistCompletion`
- **claim:** the invalidation moved into a `finally` after the whole tail.
- **status:** no action (the seat found no problem); the order is stated (C1).

## Seat B (mutation and tests)

### Finding B1 - P1 - guard_without_its_mirror
- **file:line:** `expanded_exercises.dart:36`, `:119` (`ref.watch(devicePrFlagsProvider)`)
- **claim:** both watches could become `ref.read` with every test green (N33, N34).
- **status:** fixed. An open DONE / REST expansion re-renders after a PR-list invalidation (two widget cases); N33, N34 red.

### Finding B2 - P2 - the preview sheet's done rows (N30, N31)
- **status:** equivalent. The preview sheet opens only for a not-done day (`week_rows.dart:230`), so its done-row branch has no caller; N30's closure still runs before the sheet opens.

### Finding B3 - P2 - the day sheet's getter timing (N26)
- **status:** fixed. The getter is not read when the sheet opens (a case asserts 0 calls before the tap and answers OFF until then); N26 red.

### Finding B4 - P2 - the receipt's twin key and empty text (N10, N11, N13)
- **status:** fixed. Three flagged twins the rule has not seen print one line; a +Infinity rule PR prints the bare name. Red.

### Finding B5 - P2 - today's lines when OFF (N14, N15, N17)
- **status:** fixed. A reps line, a name-only line and two flagged twins, for null, `unavailable` and an OFF flags object holding answers. Red.

### Finding B6 - P2 - the keyed day read (N23, N24, N25; N21 in P3)
- **status:** fixed. Index order kept, the plain list in the same order, a returned row is a copy, the scan keys by the Hive key. All four red.

### Finding B7 - P2 - the in-loop early stop (N40)
- **status:** fixed through the new test hook `DraftSubmitDebug.debugAfterExercise`: a card replaced between two exercises after a save refreshes. Red (and N39 in its `stopEarly` form).

### Finding B8 - P2 - the original exception (N42)
- **status:** fixed. A notifier disposed mid-completion rethrows the original error, by message. Red.

### Finding B9 - P2 - the wipe arm (N2)
- **status:** equivalent, measured: the guarded box serves `GuardedBox.empty` during a wipe, and its read throws, so the catch gives `unavailable` either way (probed with the auth uid set). The new case pins the outcome.

### Finding B10 - P3 - the rest
- N4 (double stamp): fixed, red. N36 (a failed non-`log_set` intent): fixed, red. N38 (nothing saved, no refresh): fixed, red. N45 (Home's today card after a dismissed save): fixed, red. N49, N50 (details): fixed, red. N37 and N3: equivalent (a lazy second invalidation; a synchronous build). N46 (not run): fixed (a closed config box leaves the rule ON), red.

## Seat C (records)

### Finding C1 - P2 - `_persistCompletion` order
- **status:** fixed in the records: the PR list is invalidated LAST, in the `finally`; the diagnose doc "Stated" section and a plan "as built" note say so.

### Finding C2 - P2 - the three early-stop sites
- **status:** fixed: one local tail `stopEarly()`, a source count of three, and behavioral cases now reach all three sites (B7, N39, M16).

### Finding C3 - P2 - the cardio strings and the disposed host
- **status:** fixed: exact `5.0 km` / `20 min` and the receipt lines; the Home disposed-host guard is stated presence-only (no HomeScreen harness).

### Finding C4 - P3 - the cost figure
- **status:** fixed: 72 ms (warm) to 341 ms (cold) over 2,000 rows, stated.

### Finding C5 - P3 - a test name
- **status:** fixed: "a logExercise write to a new key reads the stored flag (an unseen key)".

### Finding C6 - P3 - the helper's place
- **status:** fixed: `_refreshAfterEarlyStop` sits above `submitWorkoutDraft`'s doc comment.

### Finding C7 - P2 - registry readers and writers
- **status:** fixed: readers home_screen, day_detail_sheet, completion_sheet and writers edit sheet, `_persistCompletion`, dispatcher, draft helper added; the `exercise_pr_flags` cite the seat questioned is correct.

### Finding C8 - P3 - naming and prose
- **status:** fixed: naming rows for `debugSaveGate`, `_refreshAfterEarlyStop`, `stopEarly`, `debugAfterExercise`; the b1 row's "b2/b3 move its readers"; the train CLAUDE.md edit-surface row; the blast-radius comment.

## Found while folding

### Finding F1 - P2 - the receipt fails to build on a non-finite volume
- **file:line:** `workout_receipt_card.dart` `_taglineSeed`
- **claim:** `volume.round()` throws on Infinity (a weight past double range).
- **status:** fixed: 0 for a non-finite volume; mutant T1 red.

## Founder triage notes
Standing authorisation (coach-parity board): the fold is self-triaged; nothing needs a founder call.

## Tuning entry
- **2026-12-03** - blast-radius platform - 22 findings; 0 false_alarm; tuning: none to the lens set. Instance for guard_without_its_mirror: a `ref.watch` that only decides WHEN a widget re-renders is invisible to every test that pumps once and asserts; a mutation seat found both Train watches unpinned after 19 author mutants and five plan rounds. For a new watch, write one case that changes the watched value while the widget is on screen. Also: a mutation seat's summary counts can be swapped (23 red / 26 green reported as 26 / 23); recount from its table.
