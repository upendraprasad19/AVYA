---
bug_id: 7b2e5d
date: 2026-12-25
batch: large-text-rows (OI-363, OI-455, OI-687, OI-715, OI-716)
status: fixed
blast_radius: account
related_bugs: [c9e0a4, 7e3c91, e5c1a2, 4d9a2f, 4d7b13, b76754]
recurrence: "Yes, the sixth instance of the class: a Row whose texts cannot give way. Each earlier fix answered the one row that was reported. This one measures every row a widget test draws, and a test now refuses a new row of that shape."
symptom: |
  With large system text on a narrow phone, parts of about 90 rows and boxes run past the screen's or the card's edge. A release build cuts them without a word: the price on the PRO sheet, a meal's calories, the week of a deployment, a chip's label. Found by reviews and by measuring (OI-363, 455, 687, 715, 716), never reported from a phone. At the normal text size no row of the phone app overflows at 360 points of width and one does at 320 ('change' in the LOG HYDRATION sheet, 5 points); on such a phone a badge's date was too wide by the fonts' widths, 'Breakfast' broke in two in the barcode sheet, a macro's numbers cut its label and today's IN PROGRESS row had no room for the workout's name.
concept: large_text_rows
sot_registry_entry: not_applicable
writers:
  - { file: lib/shared/widgets/wardroom/ward_two_ends.dart, method_or_widget: "WardTwoEnds: the one answer for a label and its value at the two ends of a line", line: 14 }
  - { file: lib/core/utils/text_room.dart, method_or_widget: "textRoomIsTight: the one question of the rows with more than two fixed parts", line: 25 }
  - { file: lib/shared/widgets/wardroom/ward_title_with_badge.dart, method_or_widget: "WardTitleWithBadge: a tab's title and the streak", line: 8 }
readers:
  - { file: lib/features/train/screens/train/week_rows.dart, method_or_widget: "a day of the week list", line: 204 }
  - { file: lib/features/nutrition/widgets/ai_breakdown_card.dart, method_or_widget: "a food with its five numbers; LoggingToLine, used by the scan and the search too", line: 225 }
hive_key_prefix: not_applicable
hive_key_formula: "not applicable"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/two_ended_rows_guard_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not applicable: layout only."
forbidden_patterns_checked:
  - { pattern: "a clamp of the user's text size", absent: true, scope: "lib" }
  - { pattern: "a sentence that shrinks or is cut to fit", absent: true, scope: "the rows of this batch" }
proposed_fix: |
  By kind of row (plan docs/plans/large-text-rows.md, section 2): two ends of a line = WardTwoEnds; a sentence or a name = it wraps; one word or number in a box of fixed size = it shrinks to the box; several chips = Wrap; more than two fixed parts = textRoomIsTight decides whether the numbers go under the name; a tab's title with the streak = WardTitleWithBadge; a button, a banner or a header of fixed height = at least that height.
regression_test_planned: |
  One case per row on a 320-wide phone at the smallest of three text sizes at which the old code overflowed, each red on the old code and green on the new; unit tests for WardTwoEnds, WardShrinkToBox, WardChip, DiffDayHeader, textRoomIsTight, LoggingToLine, WardTitleWithBadge, the bottom bar and ownItemsStripHeight; and the guard test/contracts/two_ended_rows_guard_test.dart, which reads lib/ for a Row that pushes two texts apart and lets neither give way, with fixed_height_button_guard_test.dart for a button in a box of fixed height.
mutation_proof: |
  34 breaks of the fixes, each one alone, run on GitHub against 21 test files (scripts/remote_mutants.sh, run 51688573908, on 223f35c77): 31 reddened at least one test. Three reddened none: the second line of a settings title, the words of the seal and the Roman number on a phase card. For those test/widgets/large_text_fixed_boxes_test.dart got two new cases and a line count that a box of fixed height cannot hide; the three breaks were run again in a copy and all three reddened it. The code review took back 14 more places and eight stayed green: each has a case now. 21 breaks of those cases, of the review's fixes and of the two guards, in a copy: all 21 reddened a test.
impact_analysis: |
  Measured with the real fonts, old code against new, at the normal text size, on every place of the change: 27,799 texts in 1,006 widget tests at 360 points of width and 23,144 texts in 768 tests at 320. At 360 no text moved by more than 1.2 points (the time of a meal); at 320 the places of the plan's section 5 did. Also the width of some boxes around a text changed, which draws nothing, and the sync banner grew in the tests that draw it in the stand-in font, whose letters are twice as wide: in the app's font its three sentences measure at most 215 points, stand on one line at 320 and leave the banner 32 high. (An earlier state of the change was compared over the whole suite at 360: 40,225 texts in 2,364 tests, at most 1.2 points, in Today's Meals.) No row of the new code runs past an edge at 320 or 360 at the normal size. The fixes of the code review were compared the same way against the reviewed code on the screens they touch: 10,586 texts at 320 and 10,606 at 360, none moved at the normal size.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "flutter analyze on the whole project shows no warning; the cases per row are red on the old code and green on the new one." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "No data." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "No change." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "No change." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# Rows ran past the edge with large system text

A `Row` never wraps, and a `Text` in it that is not `Expanded` or `Flexible` never gets narrower. With large system text the parts of such a row are together wider than the phone, and what does not fit is cut in a release build.

## How it was found and measured
1. **What the tests draw.** The app's own widget tests (279 files) were run with the app's real font files at a forced width and text size, and every overflow report was kept with the file and line that drew it. Table in the plan, section 1.
2. **What no test draws.** The source has 421 rows with a text or a widget that cannot give way; 170 of them were on no screen when a test ended. Each was read, and its texts were worked out from the fonts' widths (JetBrains Mono: 0.6 of the size a letter, plus the letter spacing, which does not grow with the text size; DM Sans about 0.52; Fraunces about 0.55) against the width it has on a 320-wide phone at double size. 26 were too wide and are fixed. One of them was too wide at the NORMAL size on such a phone: the date on a badge of Profile, 67 points in 57. The first plan review read the list again and found one more (the preview of the next DELOAD hold), two places whose words broke inside a word, and the boxes and buttons of fixed HEIGHT that cut a second line: the buttons to the PRO sheet, Delete Account, the letter and the FREE mark in their circles. The second review found the Roman number of a phase and the sync banner. The per-screen tests, the first to draw Profile and Reports whole, found five more: the units control, the badges row, the seal, the head of Reports and a saved meal. The code review found one card (Nutrition on target), the title of three tabs beside a grown streak, and "Nutrition" in the bottom bar.
3. **The rest of the 170**, and why they stay:
   - an `Expanded` or `Flexible` takes what is left, and the fixed parts beside it are small (about 75 rows);
   - short fixed words that fit at double size: RETRY, AMEND LOG, Change number, APPLY and SKIP, THE BRIDGE · 24/7 (244 of 276 points), HOLDING, "20% off applied", Generating..., the emoji and name of a meal slot, the weeks of a streak on the receipt;
   - rows inside a sideways scroller (the week chips and their headings, the quick prompts);
   - widgets no screen builds (named in the plan, "Not changed"), the web dashboard and the debug panel.

4. **What stays as it was:** on a 320-wide phone at the normal text size the rows TODAY, DONE and LOGGED of the week list cut a workout's name to about five letters and an ellipsis; from x1.18 on the name has a line of its own.

## What a user sees now
At the normal text size the same picture as before but for six places named in the plan, section 5, five of them only on a phone narrower than 360 (measured, see `impact_analysis`). With large text on a narrow phone nothing is cut: the second part of a line stands under the first, a sentence takes two lines, a price or a label in a box of fixed size gets a little smaller.

## What the guard cannot see
It reads the source, so it knows the shape of a row and not its width: a row of fixed parts without a gap between them, children that come from a variable or a helper, a text built by a helper inside a box, an alignment held in a constant, an `Expanded` whose box holds a drawing and no text (progress lines of onboarding, with labels of two digits), and a box of fixed height around anything but a button (or around a button one level further in) pass. For those there are the cases per row.
