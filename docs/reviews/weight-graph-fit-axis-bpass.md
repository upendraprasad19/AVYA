---
reviewed_at: 2026-12-14T18:10:17+05:30
staged_against: 94ae026d4b3f
branch: weight-graph-fit-axis
blast_radius: feature
reviewer: claude-sonnet-via-skill (context-blind adversarial B-pass, self-initiated, §4.3)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, docs_vs_code]
findings_count: 4
verdict: accepted
verdict_note: 0 P0/P1; 2 P2 are decisions already in the plan (accepted by design), 2 nits accepted
---

# B-pass — weight graph fits its height (PR 515)

Context-blind review of `git diff origin/main...HEAD` (feature commit
`49cbb40cc`, merge of main `94ae026d4`), CI green on `94ae026d4`.

## Findings

### Finding 1 — P2 — legend text shrinks at large system font
- **file:line:** lib/shared/widgets/weight_trend_chart.dart (legend row,
  `SizedBox(height: 18)` > `Align` > `FittedBox(scaleDown)`)
- **claim:** at text scale 2.0 the row scales its whole content down, so a
  large-font user sees the legend smaller than requested.
- **triage:** accepted by design. Plan `docs/plans/weight-graph-fit-axis.md`
  item 6 (rounds 5-7) chose ONE row that shrinks as a whole so it can never
  overflow and the chart height stays fixed; the alternative (a taller row)
  moves the chart. Tests pin "no overflow, 18 px" at 1.0 / 1.5 / 2.0.
- **status:** accepted (no change)

### Finding 2 — P2 — the photo viewer's axis shape changed too
- **file:line:** lib/shared/widgets/weight_trend_graph.dart:141-150, 229-236, 357-368
- **claim:** with `goalInRange: true` the viewer keeps the goal inside the
  axis but uses the new fitted rule (8% padding, labels at step multiples)
  and the null-progress label side rule.
- **triage:** intended; plan items 1, 2 and 5 say the viewer changes by
  exactly these ("Viewer behaviour unchanged apart from 1, 2 and 5").
- **status:** accepted (no change)

### Finding 3 — nit — goal label near the axis edge
- `weightTrendGoalNote` rounds to whole kg; a goal just inside the edge
  (e.g. 69.9 with min 69.6) is drawn as a line whose label sits by the
  edge. The label alignment rule points it into the plot. Not measured;
  accepted.

### Finding 4 — nit — legend key moved to the inner Row
- No caller depends on the old position (grep). Accepted.

## Checked clean
- Card vs graph read the same days, markers and `maxIntervals`; placement
  depends only on min/max; both gate on `days.length >= 2`; only the viewer
  passes `goalInRange: true` (`grep 'WeightTrendGraph('`).
- Weight inputs: `weightEntriesOf` admits only numeric > 0; one weigh-in
  draws no graph; equal weights give a centred 2 kg span; `hi < lo` swapped.
- fl_chart 1.2.0 `iterateThroughAxis` with min/maxIncluded false: labels are
  step multiples inside the axis, at least one always exists.
- Legend row has no flex child inside the FittedBox; semantics label spoken.
- Docs (home and profile CLAUDE.md, HOME-16, naming conventions) match code.

## Mutations (run by the reviewer in a git-archive copy, worktree untouched)
1. Card range drops marker Ys -> 1 of 32 red in
   `weight_trend_chart_markers_test.dart`.
2. Left axis `minIncluded`/`maxIncluded` back to true -> 2 of 73 red.
(The author's own run before commit: mutations (a)-(i), every one red.)

## Founder triage notes
None needed: no finding changes behaviour.

## Tuning entry
- **2026-12-14** - blast-radius feature - 4 findings; 0 false_alarm (2 P2 were plan decisions the brief summarised as "keeps the old behaviour"); tuning: a B-pass brief should quote the plan's exact "unchanged apart from" list instead of paraphrasing it.
