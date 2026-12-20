---
bug_id: 4d9a2f
date: 2026-12-20
batch: oi714-your-foods-row-overflow (OI-714)
status: fixed
blast_radius: feature
symptom: >-
  With no food, exercise or template of the user's own, the one-sentence helper line of the section ("No custom foods yet — tap + ADD CUSTOM to add one."
  under YOUR FOODS on Nutrition; "No custom exercises yet — tap + CREATE to add one." under YOUR EXERCISES and "No templates yet — tap + CREATE to build
  one." under MY TEMPLATES on Train) ran past the right edge of a narrow phone: clipped text in a release build, yellow and black stripes in a debug build.
  In DM Sans 12 the three sentences are 310, 299 and 263 px wide; the line has 276 px on a 320 dp phone and 316 px on a 360 dp phone, so the first two
  overflowed a 320 dp phone at the normal text size and all three overflowed once the system text size was raised a little (from about x1.02, x1.06 and
  x1.05 / x1.20). Each section's header row (title left, gold pill right) overflowed the same way from about x1.7 to x1.9 on a 320 dp phone. Not seen on
  a device: derived from the font file and the layout, and reproduced by widget tests.
concept: own_items_section_layout (a layout fix; no stored value, no registry concept)
sot_registry_entry: not_applicable (two line cites of edited files re-mapped; no concept added)
writers:
  - { file: lib/shared/widgets/own_items_section.dart, method: "OwnItemsEmptyHint (the one paragraph that wraps; the state owns the tap recogniser)", line: 77 }
  - { file: lib/shared/widgets/own_items_section.dart, method: "OwnItemsHeader (the title gives way, the pill never shrinks)", line: 30 }
  - { file: lib/features/nutrition/widgets/your_foods_section.dart, method: "YourFoodsSection.build (was a Row of three Texts at :68-96 and a header Row at :44-62 of 419fd866c)", line: 47 }
  - { file: lib/features/train/screens/train/your_exercises_section.dart, method: "_buildYourExercisesSection (was the same two Rows at :48-76 and :22-40)", line: 21 }
  - { file: lib/features/train/screens/train/templates_section.dart, method: "_buildMyTemplatesSection (was the same two Rows at :37-63 and :15-33)", line: 15 }
readers:
  - { file: lib/features/nutrition/screens/nutrition_screen.dart, method_or_widget: "mounts YourFoodsSection inside the screen's 430 px content cap (:81)", line: 317 }
  - { file: lib/features/train/screens/train/screen.dart, method_or_widget: "calls _buildMyTemplatesSection (no width cap)", line: 421 }
  - { file: lib/features/train/screens/train/screen.dart, method_or_widget: "calls _buildYourExercisesSection (no width cap)", line: 431 }
hive_key_prefix: not_applicable
hive_key_formula: not_applicable
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: not_applicable
contract_test_path: test/contracts/your_foods_empty_line_no_overflow_test.dart
ist_handling: not_applicable
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "n/a (no data is read or written by the change; the sections' reads are untouched)"
forbidden_patterns_checked:
  - { pattern: "Row\\(", absent: true, scope: "your_foods_section.dart and your_exercises_section.dart (comment-stripped); templates_section.dart keeps exactly one, the template card's own row in the else branch" }
  - { pattern: "Spacer\\(|Wrap\\(|Flex\\(", absent: true, scope: "the three section files" }
  - { pattern: "WidgetSpan", absent: true, scope: "lib/shared/widgets/own_items_section.dart (a WidgetSpan child is scaled by the system text size and a Text inside it scales again)" }
  - { pattern: "a typed U+00A0", absent: true, scope: "lib/shared/widgets/own_items_section.dart (the no-break space is String.fromCharCode(0xA0))" }
proposed_fix: >-
  One shared file, lib/shared/widgets/own_items_section.dart, with the two parts all three sections draw the same way. OwnItemsEmptyHint is ONE Text.rich
  (a paragraph wraps; a Row cannot): the sentence style is the Text's own style argument (so DefaultTextStyle and the system Bold-text merge apply as they
  did to the old Texts), the action is a child TextSpan in the accent colour whose weight follows the Bold-text setting as the old Text's did, with a
  TapGestureRecognizer owned and disposed by the state (the app's existing pattern, the consent lines of welcome_screen.dart and sign_in_screen.dart),
  its spaces replaced by no-break spaces so the words are never split, and its ordinary-space words as the semantics label. OwnItemsHeader is the header
  Row with the title in Expanded on one line with an ellipsis and the unchanged GestureDetector + WardChip. The three sections call both with their own
  words and actions. No copy, colour, font or size changes.
regression_test_planned:
  - test/contracts/your_foods_empty_line_no_overflow_test.dart (the REAL YourFoodsSection on real Hive; 7 width and text-size cells; the picture before the fix in measured numbers; the taps)
  - test/contracts/train_own_items_empty_lines_no_overflow_test.dart (the REAL TrainScreen on real Hive under a GoRouter, at the three cells where only these lines overflowed before the fix)
  - test/widgets/own_items_section_test.dart (the two parts alone, with each section's strings, against a reference copy of the old Rows; Bold text; one recogniser, disposed; semantics)
  - test/contracts/own_items_section_wiring_test.dart (source pins, presence only: each section calls the shared parts with its own words and action and keeps no Row for them)
  - test/helpers/paragraph_line.dart (the helper the three behavioural files share)
related_bugs:
  - c9e0a4  # Home Today macro row: unflexed Row, right overflow
  - 7e3c91  # Nutrition summary macro row: the same
  - e5c1a2  # the Home macro row again at about 390 px (OBS-1 of that sweep)
  - b76754  # OI-655: a caption made to WRAP instead of being cut; the precedent for the decision and for the test style
recurrence: |
  Fourth batch of the class "a Row whose children cannot shrink or wrap runs off the right edge" (c9e0a4, 7e3c91, e5c1a2). The known-good fix of those
  three (Flexible / Expanded, one line, an ellipsis on the LABEL) is applied as it is to the three header titles. It is deliberately NOT applied to the
  sentence: an ellipsis would cut the instruction itself, so the sentence wraps (precedent b76754). The class had no entry in the bug-class file; this
  batch adds 2.207 with the rule "a label gives way, a sentence wraps, an action never shrinks". The same Row had been typed THREE times (the Train
  sections were copied from each other and the Nutrition one from Train). The third copy, MY TEMPLATES, was missed by my own grep (piped through head,
  which cut it at ten lines) and by a reviewer's, and was found only by pumping the real Train screen narrow; the write-up of that is in the memory note
  on input-set width. Still open in the same class, filed with measurements: OI-715 (about 12 other header rows of the eyebrow + Spacer + action shape)
  and OI-716 (the PR card's empty line, a plain sentence in a Row).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "own_items_section.dart (new), your_foods_section.dart, your_exercises_section.dart, templates_section.dart, train/screen.dart (one import); flutter analyze --no-fatal-infos on the whole project: no warning or error." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "No stored value is read or written differently; the sections' reads (FoodRepository.getCustomFoods, customBox, templatesProvider) are untouched. The tests run on real Hive only to boot the real section and screen." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No data." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No Edge Function." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "No policy." }
  - { tier: 9, name: storage_buckets_and_objects, status: not_applicable, evidence: "No storage." }
  - { tier: 10, name: secrets_and_api_keys, status: not_applicable, evidence: "No secret." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "No external service." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "The user flow is traced end to end in widget tests: the real YourFoodsSection (tap on the words and on the pill opens the add-food sheet) and the real TrainScreen under a GoRouter (the exercises action opens the create-exercise sheet, the templates action lands on /train/template-builder). Nothing reaches a server." }
impact_analysis: >-
  Who sees a change: a user with no custom food, custom exercise or template, on a phone where the sentence did not fit (a 320 dp phone at the normal text
  size for two of the three lines; any phone once the system text size is raised enough), now reads the whole sentence on two lines instead of a clipped
  one; and a user with very large system text on a narrow phone sees the section title shortened with an ellipsis instead of the gold pill pushed off the
  edge. Where the sentence already fitted, every word, the title and the pill are where they were, in the same style, with Bold text off and on (held by
  positions measured on the base commit and by a reference copy of the old Rows). Stated differences: a screen reader now announces the action as a link
  (it was a tappable text); the tap area is per glyph, the font's ascent to descent, which in DM Sans with no line-height multiplier is the whole line as
  before; the hint's own box, which nothing draws, is as wide as the sentence when it is one line. No data, sync, price, target or count is touched. A
  user who has items of their own is affected only through the header (the same picture where it fits). Limit: the pill itself never shrinks; from the
  font's widths "+ ADD CUSTOM" alone reaches a 320 dp phone's 276 px at about x3.6 text size (Android's largest setting is x2.0). Not checked on a device.
---

# The empty "own items" line was a `Row` of three `Text`s, typed three times, and ran off a narrow phone (OI-714, 4d9a2f)

## Symptom

On the Nutrition tab, a user with no food of their own reads one helper sentence under YOUR FOODS: "No custom foods yet — tap + ADD CUSTOM to add one."
On a 320 dp phone its right end was cut off. The Train tab had the same sentence twice, under YOUR EXERCISES and under MY TEMPLATES. Found while writing
the first widget test that pumps the real `NutritionScreen` (AS1b3): the test font is wider than DM Sans and the row overflowed at every width.

## Root cause

A `Row` lays out children that are not `Flexible` at their natural width and never wraps. The sentence was three children: `Text(lead)`,
`GestureDetector(Text(action))`, `Text(tail)`. The header above it was `Text(title)`, `Spacer()`, `GestureDetector(WardChip)`: a `Spacer` gives away only
spare room, so neither side could shrink.

Measured, not assumed (the font file is DM Sans, regular, 12 px; the line has the screen width minus 2 x 22 px, and on Nutrition at most 430 - 44):

| Line | Width | 320 dp (276 px) | 360 dp (316 px) |
|---|---|---|---|
| No custom foods yet — tap + ADD CUSTOM to add one. | 25.831 em = 310 px | 34 px over | fits until about x1.02 |
| No custom exercises yet — tap + CREATE to add one. | 24.889 em = 299 px | 23 px over | fits until about x1.06 |
| No templates yet — tap + CREATE to build one. | 21.885 em = 263 px | fits until about x1.05 | fits until about x1.20 |

The app does not clamp the system text size. On the web the `MobileFrame` is as narrow as 300 px (the line 251 px), narrower than any phone here.

The three headers (JetBrains Mono, 0.6 em a glyph, letter spacing not scaled): about 185 px at x1.0 for YOUR FOODS; on a 320 dp phone they overflow
from about x1.73 (YOUR FOODS), x1.68 (YOUR EXERCISES) and x1.89 (MY TEMPLATES).

## Fix

One shared file, `lib/shared/widgets/own_items_section.dart`:

- `OwnItemsEmptyHint(lead, action, tail, onAction)`: `Padding(top 4, bottom 8)` around ONE `Text.rich`. The sentence style is the `Text`'s own `style:`
  (`bodySm` in `textDim`). The action is a child `TextSpan` (accent; `FontWeight.bold` when the system Bold-text setting is on, else w800: what the old
  action `Text` resolved to in each case) with a `TapGestureRecognizer` created in `initState` (it calls `widget.onAction()` at tap time) and disposed in
  `dispose`. Its spaces are no-break spaces, `String.fromCharCode(0xA0)`, so a line breaks before the action and never inside it; `semanticsLabel` keeps
  the ordinary-space words.
- `OwnItemsHeader(title, actionLabel, onAction)`: the `Row` with the title in `Expanded`, `maxLines: 1`, `TextOverflow.ellipsis`, and the unchanged
  `GestureDetector` + `WardChip`.

The three sections call both. `your_foods_section.dart` loses its `wardroom.dart` import (its only use was the pill); the Train sections are `part`s of
`train/screen.dart`, which gains the one import.

### Two designs dropped before any code

- A `WidgetSpan` holding the old `GestureDetector(Text)`. In this Flutter (3.41.4) `Text` / `RichText` wrap every `WidgetSpan` child in
  `_AutoScaleInlineWidget` (`widgets/widget_span.dart:96-125, 304`), which scales it by the text scale factor, and the inner `Text` reads the same scale
  again: the action would have been drawn at the scale squared.
- The sentence style on the root `TextSpan`. `Text.build` merges the Bold-text setting into the `Text`'s OWN `style:` (`widgets/text.dart:716-724`);
  `bodySm`'s explicit w400 on a span would have overridden it, so the sentence would have stayed regular with Bold text on (plan review round 1).

`WardEyebrow(trailing:)` was weighed for the header and not used: it draws the label in `monoXs` 9 px, and every section title on these two screens is
`mono` 10 px. Whether that primitive should take a size is left to OI-715, which owns the other rows of this shape.

### Stated differences

- A screen reader gets the same three items; the middle one is now a link with a tap action (label "+ ADD CUSTOM", ordinary spaces).
- The tap area is per glyph (the font's ascent to descent). In DM Sans with no line-height multiplier (hhea 992 / -310 / 0 of 1000; `bodySm` sets no
  `height`) that is the whole 15.6 px line, the box the old `Text` had. In the test font it is 12 px of a 17 px line, which is why the tests tap the
  glyphs' box. When the action is wider than a line and is broken, both pieces take the tap.
- The hint's own box, which nothing draws, is as wide as the sentence when it is one line (a `Row` always spanned the width).

## Tests

The two real-screen files were written first and run on the base commit `419fd866c`: all 22 of their behavioural cases failed there (only the two
font warm-ups passed). The other two files cannot compile without the shared file. On the fix all four are green: 106 tests.

- `test/contracts/your_foods_empty_line_no_overflow_test.dart`: the REAL `YourFoodsSection` on real Hive at 320 / 360 / 412 / 800 px (inside the 430 px
  cap) and text size x1.0, x1.3, x2.0. No exception; the sentence is one paragraph; every word inside the padded section; every line starts at the left
  edge; the action on one line wherever it fits one (the cells 412 px x1.0, 320 px x1.3 and 800 px x1.0 in the cap are the ones where ordinary spaces
  would split it); the pill whole at the right edge. **The picture before the fix, in numbers measured on the base commit** (800 px x1.0: title
  `(22,4)-(142,18)`, pill `(630,0)-(778,22)`, lead `(22,36)-(334,53)`, action `(334,36)-(478,53)`, tail `(478,36)-(622,53)`, the hint's box top 32 and
  bottom 61; also 800 px x1.2 and 1400 px x2.0): equal to 0.011 px. Taps on the action (middle, both ends, top and bottom of the glyphs) open the
  add-food sheet at 320 px x1.3; taps on the dim words open nothing.
- `test/contracts/train_own_items_empty_lines_no_overflow_test.dart`: the REAL `TrainScreen` on real Hive under a `GoRouter`, at the cells measured on
  the base commit where these lines overflow and nothing else does: 560 px x1.0 (exercises 84 px over, templates 24 px), 700 px x1.3 (124 and 46 px),
  800 px x1.3 (exercises 24 px). No exception; both sentences whole inside the padding, each under its own title; the exercises action opens the
  create-exercise sheet, the templates action lands on `/train/template-builder`, the pills do the same, the dim words nothing. Its header says what a
  green run does not say: at 412 px and 320 px the PR card's line overflows in the test font (OI-716).
- `test/widgets/own_items_section_test.dart`: the two parts alone with each section's strings, against a REFERENCE COPY of the old `Row`s kept in the
  test: where the sentence fits one line, each piece's box and the padded box equal the reference's, and each piece's resolved style (colour, weight,
  size, family, height, letter spacing) equals the reference's and the values the design names, with Bold text off and on, at x1.0 and x1.3. Wrapping at
  276 and 316 px up to x2.0; narrower than the action (100 px; 276 px at x2.0) it is broken by character with no exception and nothing lost; a line at
  x2.0 is twice a line at x1.0; a new callback after a rebuild is the one called; exactly ONE recogniser owned by the hint is created across four builds
  and disposed with it (counted through `FlutterMemoryAllocations` by `debugOwner`); a semantics node labelled "+ ADD CUSTOM" is a link with a tap
  action that calls `onAction`. Header: the pill at its natural size at the right edge in every cell, an ellipsis exactly when the title does not fit.
- `test/contracts/own_items_section_wiring_test.dart`: source pins (presence only): each section's two calls, whole; no `Row(` / `Spacer(` / `Wrap(` /
  `Flex(` left for them; the shared file alone declares the parts, and only the three sections call them; no `WidgetSpan`, no typed U+00A0.
- Existing tests around the change: 167 files, 1,716 tests, all green (`test/nutrition`, `test/features/nutrition`, `test/widgets`,
  `test/features/train`, `test/train` and every `test/` file that names a section file, `YourFoodsSection` or `TrainScreen`). One existing test was
  edited, in a comment only (`test/nutrition/one_forecast_nutrition_screen_test.dart`).

### What the test font does and does not show

Every glyph is a square of the font size, so the sentences are 600, 600 and 540 px at x1.0 there, about twice their width on a device, and the font has
one weight. Widths in the tests are therefore stricter than a phone's; a weight is checked on the resolved style, never on a width. The no-break space
was checked in the real font file too: U+00A0 has its own glyph (322; the space is 321) with the space's advance (0.269 em), so the action is 7.165 em
with either space.

### Mutation proof (self-attested, root CLAUDE.md 4.4 rule 21)

Driver in the session scratchpad (`oi714/mutate_oi714.py`), run in a scratch worktree (`_mut_oi714`) holding the same files: each mutant applied alone,
every replacement required to match exactly once, the four new test files run with the JSON reporter, the files restored from memory; a compile failure
counts as no proof. 48 mutants, 48 red, none survived, none failed to compile or to apply. The 27
of the plan (several split into variants) and three more:

- the hint back to a `Row` of three `Text`s (65 tests red across all four files);
- the tap: the action's recogniser removed; the recogniser on the root span (it never fires there); also on the lead span; also on the tail span; a
  `GestureDetector` round the whole line; `onTap` captured once in `initState`; `dispose` not disposing; a recogniser created in `build`;
- the text: the no-break spaces dropped; `maxLines: 1`; `softWrap: false`; `overflow: ellipsis`; `textAlign: center`; the hint right-aligned through an
  `Align`; the tail dropped;
- the look: the sentence style moved to the root span and the action weight fixed at w800 (both seen only with Bold text on, by the resolved-style
  comparison); `semanticsLabel` dropped; the action's colour, its weight, its size; the sentence's dim colour; a line height of 1.4; padding top 6 and
  padding bottom 6;
- the header: `Expanded` back to `Spacer`; `maxLines` and the ellipsis removed; the ellipsis alone removed; the pill in a `Flexible`; `onAction` not
  wired; the title's letter spacing, its size (`monoXs`) and its colour; `crossAxisAlignment: start`;
- the sections: another section's lead, tail, title or action passed (four variants); a `Row` kept beside the call (three); each section's hint and
  header callback emptied (six: each red in the source pins AND in a behavioural test through the real section or screen).

Mutants seen by one file only, which is the stated reach of that file: the Bold-text pair, `onTap` captured once, `semanticsLabel`, the header's
ellipsis and its title colour (the shared-parts file); a `Row` kept beside the call (the source pins). After the run one assertion was added to the
Train file (each line under its own title) and three mutants were re-run on the final files: red.

Three findings came from running the tests against the fix, not from review: a paragraph's selection boxes are not a `Text` widget's box (tight boxes
are the glyphs, `max` boxes the unrounded line, and with letter spacing the first glyph starts half a space in); a space that ends a wrapped line hangs
past the edge and draws nothing; and the glyphs' tap box is shorter than the line in the test font (a reviewer's "as tall as the line" is true for DM
Sans, not for every font). The helper `test/helpers/paragraph_line.dart` carries all three.

## Not done here, with its owner

- OI-715: about 12 other header rows of the eyebrow + `Spacer` + action shape; each is to be read and measured before it is changed.
- OI-716: the PR card's empty line ("Log workouts to see your PRs here") on Home and Train, a plain sentence in a `Row`; measured in the real font it
  overflows from about x1.11 on a 320 dp phone.
- A device check: the line is derived and tested, not seen on a phone.
