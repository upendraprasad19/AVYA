# Weight graph: fit the left axis to the weigh-ins (founder 2026-12-14)

Status: CONVERGED at round 7 (no P0/P1; its two P2s applied: the legend
key sits on a nested legend `Row` inside the `FittedBox` row, so a note-only
row has no `weight_trend_legend`; the 18 px test reads the `SizedBox`, not
the unscaled legend). Plan v7 (v6 + round 6: the legend row is one `FittedBox` row, no flex
split; placement only with a drawn graph; semantics test). v6 = v5 + round 5
(corrected widths; test list fixes). v5 = v4 + round 4
(legend width decision, legend-absent and single-point cases). v4: v3's pixel "room" rule drew two P1s in round 3 (placement
decided before the room changed the axis; division by `H - px` on small
plots) after round 2's P1s on the same mechanism. v4 REMOVES the mechanism:
the off-range goal note moves out of the plot into the card's legend row, so
nothing is measured in pixels. Founder approved the recommendation in chat,
2026-12-14. Task board: https://claude.ai/artifact/XyRQrAHEa9GVQVi9rg3qP3
Execution mode: inline, one worktree (`weight-graph-fit-axis`), one branch, one PR.
Tier: M (shared widget, blast radius `feature`). Committed as `feat(home):`
(a founder-asked design change; rule 22's diagnose-doc binds `fix:`);
tests and mutations as for a fix.

## Observation

Home weight card, range All: weigh-ins span about 72.5 to 80.3 kg, goal 70 kg,
the axis is drawn 65 to 85. The line uses about 40% of the plot height.

## Root cause (rule + reader by file:line)

- Rule: `weightTrendYAxis` (`lib/shared/widgets/weight_trend_axis.dart:25-47`)
  snaps both ends out to a step multiple with at most 5 steps: padded
  69.2..81.1 -> step 5 -> 65..85 (data alone 71.9..80.9 -> 70..85).
- Input: `WeightTrendGraph._chart` (`weight_trend_graph.dart:129-143`) widens
  the range with the goal (:142).
- Readers: `_chart` passes the axis to `LineChartData` (:167-168, :206-207,
  grid :211, left titles :220) and to `markerPx` (:163-169) and `px()`
  (:416-426).
- The ends were snapped for OI-645 (diagnoses e5b9d1 / 12df59): fl_chart 1.2.0
  draws end labels on top of step labels when `minIncluded` / `maxIncluded`
  are true (default). Change 2 keeps that protection another way.

## Change

1. `weightTrendYAxis(lo, hi, {maxIntervals = 5})`, same signature and record:
   pad = max(0.3, 8% of range) both sides (unchanged); minimum span 2.0 kg,
   widened equally both sides; min / max NOT snapped; step = smallest of
   `kWeightTrendYSteps` with `(max-min)/step <= maxIntervals + 1e-9`, else the
   largest. It never shrinks a range and never depends on pixels.
   Accepted: a flat series in a 3-interval viewer has one left label (span
   2.0, step 1, both ends multiples and skipped); 2-label axes are possible
   (span just over two steps); the grid shows the scale.
2. Left titles: `minIncluded: false, maxIncluded: false`
   (`side_titles_widget.dart:161` -> `iterateThroughAxis`,
   `axis_chart_helper.dart:23-58`): labels only at step multiples, as the grid
   (`axis_chart_painter.dart:108-120`). Accepted (pre-existing): a label can sit
   at or near the plot edge, half outside, as today's end labels do; the
   library's exact `==` on the ends means float noise can show the end label.
3. One pure range helper, shared by graph and card:
   `weightTrendDataRange(days, markers)` -> (lo, hi) of the weigh-ins and the
   photo marker y values (today's loop at :129-141, moved). And
   `weightTrendGoalPlacement(target, axis)` -> `none` (target <= 0), `inside`
   (min <= target <= max), `below`, `above`.
4. New constructor flag `WeightTrendGraph.goalInRange` (default false).
   - true (photo viewer, `photo_timeline_graph_view.dart:71`, its only
     constructor): the target widens the range as today and the goal line is
     always drawn. Viewer behaviour unchanged apart from 1, 2 and 5.
   - false (Home / Reports via `weight_trend_chart.dart:462`): the range is the
     data's only; the goal line is drawn only when `inside`; otherwise no line
     (the note is in the card, change 6).
5. Goal line label side when `progress` is null (Home, Reports, viewer
   Maintain / not set): above the line (topLeft) when the target is in the
   lower half of the axis, below it (bottomLeft) in the upper half, so the
   label always points into the plot. With `progress` the viewer's own rule
   stays (Build bottomLeft, Cut topLeft); its label can still leave the plot
   in rare overshoot cases, as it can today (pre-existing, not changed here). Pure `weightTrendGoalLabelAbove(
   target, axis)` = `target <= (min+max)/2`.
6. `WeightTrendChart` (Home / Reports card): the 18 px legend row (always
   reserved, :323-341) becomes legend on the left and, when the placement on
   the graph's axis is `below` / `above`, a goal note on the right:
   `GOAL 70 KG ↓` / `GOAL 85 KG ↑` (key `weight_trend_goal_note`, monoXs,
   `AppColors.ok`, the legend's letter spacing; text from pure
   `weightTrendGoalNote(target, below:)`, whole kg like the line's
   `Goal: 70kg`). The card computes the placement with the SAME two helpers
   and `weightTrendYAxis` on the same days and markers it hands the graph, so
   card and graph cannot disagree (pinned by a test that reads both). The
   row height does not change.
   - Width (round 4 P1): monoXs is JetBrains Mono 9 px, advance 0.6 em + 1.5
     letter spacing = 6.9 px a character. `WEIGH-IN` entry ~67 + gap 12 +
     `PHOTO · TAP TO VIEW` entry ~148 + note ~83-90 = ~310 px, over a 288 px
     card (360 viewport). Decision: while the note shows, the photo entry uses
     its existing short form `PHOTO` (what it shows today without a tap
     handler), ~52 px: total ~237 px with gaps, inside 246 px (a 320 viewport).
     The lane's camera chips stay visibly tappable buttons. Pure
     `weightTrendLegendWidthPx(...)` is NOT added; a pure test pins the
     arithmetic above with the font's monospace advance, and the widget test
     asserts the short form whenever the note shows.
   - Layout (rounds 5 and 6; v7 removes the flex split that both rounds
     found faults in): the 18 px `SizedBox` keeps its `Align(centerLeft)`,
     whose child is ONE `FittedBox(fit: BoxFit.scaleDown, alignment:
     Alignment.centerLeft)` around ONE `Row(mainAxisSize: min)` =
     `[gold entry?, 12, photo entry?, 16, note?]` (gaps only between present
     items). The `FittedBox` lays the row out at its natural size and scales
     the whole row down when it is wider than the card or taller than 18 px,
     so it can never overflow and the row stays 18 px at any text scale and
     in any font. Consequence: no flex child may sit inside it, so the photo
     entry's `Flexible` + ellipsis (:427-434) is removed; a legend too wide
     now shrinks as a whole instead of ellipsising its last word (today the
     full legend, 227 px, fits the 246 px card at scale 1.0 anyway).
     Natural width at scale 1.0 with the note: 67 + 12 + 52 + 16 + 90 = 237 <
     246, so no shrink on a 320 viewport. Widget tests (in the default test
     font, Ahem, which is wider: the test asserts no overflow and the row's
     rendered height, never a pixel width): 320 px x text scale 1.0 / 1.5 /
     2.0, with photos + note, with note only, with legend only: no
     `FlutterError`, the row's size is (card width or less, 18), the note
     text is found. Mutation (i): the `FittedBox` removed reddens the scale
     2.0 case.
   - Placement and the note are computed only when the card draws a graph
     (`shown.length >= 2`); a pure test feeds empty and one-point input to
     `weightTrendDataRange` (callers guard; the helper returns null for
     fewer than one value and the guard is pinned).
   - Accepted: `targetReached` has a 0.5 kg tolerance, so a goal just below
     the axis can show the "reached your goal weight" footer AND the note
     `GOAL 72 KG ↓` at once; both are true statements.
   - Real widths are 286 (360 viewport) and 246 (320): card padding 14 and a
     1 px border (`weight_trend_chart.dart:405-414`), screen gutter 22
     (`home_screen.dart:586`, `reports_screen.dart:427`).
   - The placement code in `weight_trend_chart.dart` compares the target only
     with the axis (`target <= mid`, `target < axis.min`), never `latest` with
     `target`, and never `target).abs()`: `target_reached_one_rule_test.dart
     :259-260` source-greps that file for those shapes.
   - The note shows even when the legend side is empty (more than 120 drawn
     days and no photo: `!(showGold || showGreen)`, :325-341): the same
     `FittedBox` row then holds the note alone, left-aligned.
   - No note when the card draws no graph (`shown.length < 2`, :442-460).
   - The key `weight_trend_legend` stays on the legend `Row` only (markers
     test :203 expects it absent with no dots); the note has its own key.
   - Semantics: the note reads "Goal 70 kilograms, below this range" /
     "above this range" (`Semantics(label:, excludeSemantics: true)`).
7. Unchanged: x axis, dots, lane, touch, tooltip, footer ("reached your goal"
   asks `targetReached` on the latest weigh-in). The underlay's `goalY =
   px(0, target)` (:426) is used only with `progress`, i.e. `goalInRange`
   true, so the target is always in range there; with `lane` and no
   `progress` it is computed and unused (pinned: builds).

## Docs and comments in the same commit

- `weight_trend_axis.dart` header + doc; `weight_trend_graph.dart:53` and the
  flag's doc; `weight_trend_chart.dart:136` ("a dashed goal line").
- `lib/features/home/CLAUDE.md:70` Axes sentence, `:40` layout row 7.
- `lib/features/profile/CLAUDE.md` viewer paragraph: `goalInRange: true`.
- `docs/architecture/functionality-flow.md:116` HOME-16.
- `docs/naming_conventions.md` (§4.7): new rows **goal note** (the legend-row
  text) and the flag `goalInRange`, beside "goal drawing".
- `docs/sot_registry.yaml` (~:13250): no axis wording there, no change.
- Then: `check_context_artifact_budget.dart`, the nested CLAUDE.md gate, and a
  re-grep of `test/` for each changed phrase.

## Tests

Pure (`test/contracts/weight_trend_axis_test.dart`; `closeTo(…, 1e-9)`, never
record equality; the Y sweep title at :57 is rewritten):
- 72.5..80.3 -> 71.876..80.924, step 2, library labels 72,74,76,78,80.
- 68.4..80.6 -> 67.424..81.576, step 5, labels 70,75,80.
- flat 75 -> 74..76, step 0.5, labels 74.5,75,75.5.
- 79.6..81.2 -> 79.3..81.5, step 0.5.
- padded spans 1.9 / 2.0 / 2.1 continuous.
- sweep (2,000 ranges x maxIntervals 3/5/6): data inside with headroom, span
  >= 2.0, span/step <= maxIntervals, no smaller step fits, every library label
  (`iterateThroughAxis(minIncluded:false,maxIncluded:false)`) within 1e-6 of a
  step multiple, label count >= 1 (the accepted floor).
- `weightTrendGoalPlacement` table: 0 -> none, exactly min / max -> inside,
  min-0.01 -> below, max+0.01 -> above.
- `weightTrendGoalLabelAbove` at the midpoint and either side.
- `weightTrendGoalNote` (70 below -> `GOAL 70 KG ↓`, 75.5 above ->
  `GOAL 76 KG ↑`).
- `weightTrendDataRange` contract: weigh-ins and marker y only; a fixture with
  `target > 0` outside the data proves the target is NOT in the range.
- Existing pure cases rewritten, all named: :23 founder case, :28 79.6..81.2,
  :33 flat, :38 float noise (closeTo, not record equality), :43 70..90 with 3
  intervals (now 68.4..91.6, step 10), :48 fallback (30..430, step 50),
  :54 argument order, the sweep at :57-75 (title, `_isMultiple` on the ends,
  `count >= 2` replaced by the new invariants), header comment.
- Stale comments re-worded: markers test :107 ("snapped to the 0.5 step"),
  `weight_trend_graph_test.dart:126` / :135.
- Legend arithmetic (pure, monospace 0.6 em + 1.5): full legend + note > 286,
  short legend + the longest note `GOAL 300 KG ↑` < 246 (at scale 1.0; above
  that the layout rule shrinks, it never overflows).
- Library-label case expectations are compared with a tolerance and allow an
  extra label within 1e-6 of an end (fl_chart's exact `==` on the ends).
- The Y sweep adds its OWN `iterateThroughAxis(minIncluded: false,
  maxIncluded: false)` call; the x-axis tick sweep at :147 is untouched.
- `weight_trend_graph_test.dart:148` passes unchanged (70 is inside the
  data); a new case beside it adds a target outside the data and proves the
  axis equals the data-only rule.
- Run and list (rendered output changes, no assertion expected to change):
  `test/home/home_weight_trend_card_test.dart`,
  `test/profile/report_weight_trend_card_test.dart` (target 75 vs data 78..80
  now shows the note, no line), `target_reached_one_rule_test.dart`.

Widget (repointed, never loosened):
- `weight_trend_graph_progress_test.dart`: `_pump` gets `goalInRange`,
  default TRUE (every case is the viewer's drawing: :65-90, :109-117,
  :123-133, :135-145); :52-61 split: viewer (unchanged) and Home (no goal
  line; the last horizontal line is the axis line).
- `weight_trend_graph_test.dart:190-197` (flat 80, target 78, Home): no goal
  line; :106-152 labels are multiples (68.4..80.6 -> 70,75,80); :148 the axis
  is the pure rule's on the data only (`weightTrendDataRange`).
- `weight_trend_chart_markers_test.dart:99-110` (flat 80 -> 79..81) and
  :207-224 REWRITTEN: target 75 vs data 80..84 does not widen; `minY > 75`;
  no goal line; the card shows `GOAL 75 KG ↓`.
- `photo_timeline_viewer_test.dart:993-1007` (Maintain, target 79) stays
  green; new asserts that every viewer `WeightTrendGraph` has `goalInRange`
  true (lane and no-lane, target 0 too; `photo_timeline_graph_view_test.dart`).
New widget cases on the real Home card: note + photos -> photo entry reads
`PHOTO` (no `TAP TO VIEW`); note with no legend (121+ days, no photos) ->
note alone; one weigh-in -> no note; inside -> dashed line at the target,
no note; below -> no line, note `GOAL 70 KG ↓` (`find.text`); above -> note
`↑`; target 0 -> neither; a range chip that moves the data so the goal goes
inside -> note gone, line drawn (pump past the 150 ms animation); left titles
minIncluded / maxIncluded false; card note and graph line agree for a sweep of
targets around the axis ends; the legend row stays 18 px with the note at
320 px width; label side flips at the midpoint (alignment read from the line).

Glyphs: ↓ / ↑ exist in the bundled JetBrains Mono (memory: PR 490 font parse,
arrows 0.6 em; only ✓ missing); founder device check owed.

Mutations (rule 21), each run and counted: (a) `minIncluded: true`; (b) widen
with the target on Home; (c) the viewer without the flag; (d) no 2.0 kg
minimum span; (h) the full photo legend kept while the note shows; (e) the card's placement from a different range than the
graph's (e.g. without markers); (f) the label-side rule inverted; (g) the
progress test pump without the flag.

## Out of scope

Bottom axis, chart height, the viewer's height rule.
