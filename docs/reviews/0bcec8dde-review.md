---
reviewed_at: 2026-12-31T18:50:00+05:30
staged_against: 0bcec8dde
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 5
verdict: accepted
---

# Code Review — 0bcec8dde (branch sheet-close, `origin/main...HEAD`)

Probes and mutants ran in a copy of the worktree under the session scratchpad. Nothing in the worktree changed except this file.

## Finding 1 — P2 — guard_without_its_mirror (five mutants stay green)
- **file:line:** test/contracts/sheet_close_bar_test.dart:200-240 (opener test) and the widget tests below it
- **claim:** Each of these breaks was applied and run, and every test run passed:
  1. `edit_macros_sheet.dart:305`: the new keyboard padding replaced by `EdgeInsets.zero` (with `edit_macros_unknown_test` and `edit_macros_sheet_retag_test`). The opener no longer pads, so SAVE would sit under the keyboard.
  2. `ai_breakdown_card.dart:366`: the sheet's inset set to 0 (with `ai_breakdown_save_confirmation_test`).
  3. `create_custom_exercise_sheet.dart:302`: `_save`'s `setState(() => _saving = true)` changed to `_saving = true`, so ✕ stays on during SAVE. Only DELETE is held by a test; the plan promised a held save.
  4. `your_exercises_section.dart`: the opener pads with its builder context `c` while the sheet pads too (double keyboard padding). The test only rejects the literal `MediaQuery.of(context).viewInsets`.
  5. `weight_log_sheet.dart`: the `catch` that sets `_saving = false` emptied, so a failed save leaves ✕ and SAVE off for good.
  Also from the plan's test list: "the four sheets of item 5 through their real openers, no overflow" exists for log sleep only, and that test builds its own `showModalBottomSheet`, not the card's opener. Coach edit sets, save as template and AI result edit food have none.
- **verification:** apply break 1 or 3, then `flutter test test/contracts/sheet_close_bar_test.dart`
- **suggested-fix:** a keyboard-inset widget test for each sheet whose padding moved (edit macros, AI result edit); a held SAVE on the exercise form; a throwing `logWeight`; in the opener test reject any `viewInsets` in openers of sheets that pad themselves (the portion, food search and save-as-template openers pad on purpose and need to be named).
- **status:** pending

## Finding 2 — P2 — missing_input (two of the fifteen sheets still ignore the keyboard)
- **file:line:** lib/features/train/screens/active_workout/exercise_picker_sheet.dart:74-85; lib/features/train/screens/template_builder_screen.dart:668-676
- **claim:** Both have a search field and neither file reads `viewInsets` (grep count 0); their openers do not pad either. The diagnose a41f7b says "each sheet reads the keyboard height from its own context". The keyboard covers the result list. The new 44 px bar replaces a 20 px handle (picker) and a 28 px one (template builder), so less of the list is visible than before. By arithmetic, not measured: 640 px screen, 300 px keyboard, picker capped at 480 px leaves 180 px visible, of which bar, title row, search and chips take about 166 px. The fault is older than this branch; the claim that it is fixed is new.
- **verification:** `grep -c viewInsets lib/features/train/screens/active_workout/exercise_picker_sheet.dart lib/features/train/screens/template_builder_screen.dart`
- **suggested-fix:** pad both by their own context's inset as the other sheets do (and check the 0.75-height box shrinks), or correct the diagnose and put the two on the part 2 list.
- **status:** pending

## Finding 3 — P2 — guard_without_its_mirror (one typed-input sheet is in neither part)
- **file:line:** lib/features/ai_coach/widgets/swap_exercise_coach_sheet.dart:45-55 (opener), :208-240 (drawn handle), :376 (search field)
- **claim:** The coach SWAP sheet has a search field, a hand-drawn 36 px handle, no ✕ and no `useSafeArea`. It is not in part 1's list and not in part 2's. Step 1 has a CLOSE button. Step 2 ("REPLACE WITH…", the step with typing and the whole exercise list) offers only SWAP and BACK, and its full-height sheet can start under the status bar.
- **verification:** `grep -n "useSafeArea\|SheetTopBar" lib/features/ai_coach/widgets/swap_exercise_coach_sheet.dart` returns nothing
- **suggested-fix:** add `SheetTopBar` and `useSafeArea: true` and add it to the table test, or name it in part 2.
- **status:** pending

## Finding 4 — P3 — short screen with large text overflows more than before
- **file:line:** lib/features/ai_coach/widgets/compass_form_sheet.dart:143-150; lib/features/nutrition/widgets/diet_plan_food_search_sheet.dart:104-112
- **claim:** Measured with the app fonts, 360x568, top inset 24, keyboard 300, text scale 2.0, branch against `origin/main`: injury form 35 px overflow (main: none), schedule and switch forms 1 px (main: none), food search 44 px (main: 22 px). No overflow at 360x640 or 360x740, nor at scale 1.5 or lower.
- **verification:** pump `showCompassFormSheet(..., CompassAction.injuryForm, ...)` at that size with fonts loaded
- **suggested-fix:** the measurements sheet's rule (`kPinnedSheetBarMinHeight`), or put header and bar inside the scroll view on short sheets.
- **status:** pending

## Finding 5 — P3 — the landing tint is hidden behind opaque spots
- **file:line:** lib/shared/widgets/landing_anchor.dart:50-52, :164-171
- **claim:** `CustomPaint(painter:)` paints BEHIND the child. For a spot that is an opaque card (`Spot.aiReport`, `reports_screen.dart:647-655`, `color: AppColors.card`) only the 8 px margin at 16% gold shows, where `main` drew a full-strength outline on top. The new test reads `strength`, not what is visible.
- **verification:** tap a card that lands on the AI report and watch it; or a golden of the spot at `strength == 1`
- **suggested-fix:** none needed if the founder has seen the halo on a card spot; otherwise `foregroundPainter:` at a lower alpha.
- **status:** pending

## Checked and found clean
- **Re-nesting:** read the `-w` diff of every `lib/` file. No child dropped besides the drawn handles and the duplicate CLOSE in the log-workout empty state. Autofocus and controllers are unchanged; the weight sheet keeps its conditional scroll view.
- **`_saving`:** measurements and exercise form reset it in `finally` with a `mounted` check; refusal and early returns run through it. Weight: range and re-entry guards return before it is set; `!mounted` after success needs no reset; a throw resets it (untested, finding 1).
- **Close against swipe:** every opener's result is `void` or treats null as "nothing" (water target, food search, portion, save as template). None of the fifteen has a `PopScope`, and none of these sheet widgets is embedded outside a modal route.
- **Double keyboard padding:** none found in the current openers.
- **Advance choice:** one caller; the null return comes before `_isGenerating = true`, so the button does not stay spinning.
- **Not new:** swipe, barrier and back still close a sheet while a save is in flight, and the later `Navigator.pop` can then run during the exit animation. This is so on `main` too.
- **Lenses 1, 2, 4, 5:** no Hive or cloud write added or renamed, no `functions.invoke`, no credential-shaped literal, no new `unawaited(` without a sink.

## Founder triage notes

Accepted by the author under the founder's delegation. All five fixed on the branch.

- F1: tests added for edit macros keyboard, AI edit keyboard, the exercise form's SAVE flag (presence pin: a held save hangs the harness), double padding, the weight reset after a failed save. Each of those five breaks now reddens one test.
- F2: both exercise search sheets pad for the keyboard from their own context and scroll as a whole when short.
- F3: the coach swap sheet has the bar, a safe area and is in the test's table; it scrolls as a whole when short.
- F4: the coach form's header scrolls with its fields (the injury test fails on the old layout by 11 px); food search scrolls as a whole when short.
- F5: the tint is painted over the spot.

## Tuning entry
- **2026-12-31** - blast-radius account - 5 findings; 0 false_alarm (triage pending); tuning: for a change that moves a duty from openers into sheets (here keyboard padding), mutate each sheet's new copy separately; a shared source-text opener test caught none of them.
