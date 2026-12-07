---
bug_id: 12df59
date: 2026-12-07
batch: web-obs-weight-graph
tier: m_fix
status: fixed
blast_radius: feature
symptom: >
  Founder web observations 3 and 5 to 10 of 2026-12-07 (OI-645), part A1 (Home and the photo viewer). On Home's weight graph two left-axis labels
  sat on top of each other ("81" beside "80", "70" beside "68"). The tooltip of a longer range read "avg 78.0 kg / Aug 2026": the point was a weekly
  or monthly AVERAGE, not a weigh-in. A day with a progress photo was a gold ring around a point. The photo viewer drew its own copy of the graph.
concept: >
  The weight graph: the drawn points of the stored weigh-ins (weight_logs), their dots, the two axes and the touch behaviour. The Home reader and the
  photo viewer reader each built their own chart, and the Home reader handed the chart library an axis whose ends were not on a label step.
sot_registry_entry: weight_trend_home_chart
writers:
  - { file: lib/core/services/health_write_service.dart, method: "logWeight (key weight_<IST date>, type weight_log, weight_kg); unchanged", line: 165 }
readers:
  - { file: lib/shared/widgets/weight_trend_graph.dart, method_or_widget: "WeightTrendGraph.build (new: the one graph; axis from weightTrendYAxis)", line: 121 }
  - { file: lib/shared/widgets/weight_trend_chart.dart, method_or_widget: "WeightTrendChart._buildChart (Home card; hands days and markers to WeightTrendGraph)", line: 392 }
  - { file: lib/features/profile/widgets/photo_timeline_graph_view.dart, method_or_widget: "PhotoTimelineGraphView.build (viewer; WeightTrendGraph in cursor mode)", line: 45 }
  - { file: lib/shared/widgets/weight_trend_axis.dart, method_or_widget: "weightTrendYAxis (new pure rule: ends on step multiples)", line: 24 }
hive_key_prefix: weight_
hive_key_formula: "'weight_${istDateStr(date)}' (HealthWriteService.logWeight); read through weightEntriesOf, unchanged"
sync_methods: [none changed]
restore_methods: [none changed]
cloud_table: weight_logs (not read by these readers)
cloud_columns: "none"
contract_test_path: test/contracts/weight_trend_axis_test.dart
related_bugs: [e1c6a9]
recurrence: >
  Not a recurrence. e1c6a9 (2026-06-02) built this chart (date-proportional axis, the connecting line after a gap); its axis took the lowest and
  highest weight minus and plus 1 kg as the ends and let the chart library choose the labels, which is the cause below, present since that day and
  never reported. The averaged points and the gold rings were built on purpose (weight photo timeline, decisions D7 and D8) and are reversed by the
  founder's decisions W1 to W3 of 2026-12-07; they are a product change, not a defect.
ist_handling:
  - { file: lib/shared/widgets/weight_trend_chart.dart, line: 1, fn: "no date key is built; the day arithmetic stays on UTC calendar days (weightTrendDay), unchanged" }
cross_account_guard: "n/a: display only; the two providers that feed the card (weightHistoryProvider, photoTimelineProvider) are unchanged."
provider_invalidations: "None added or removed."
telemetry_op_types: "None."
forbidden_patterns_checked: >
  No raw Hive read from a widget; no setState for shared state; no system font (labels are the app's mono style); colours from AppColors only (the
  green is AppColors.ok, decision W3); no DateTime.now() in a rule; no stored value, key, sync or server change.
proposed_fix: >
  Plan docs/plans/web-obs-shared-weight-graph.md (v2; round 1 not converged with 3 P1, round 2 converged with binding amendments, section 9; split
  into A1 = this change and A2 = Reports).
  CAUSE OF THE OVERLAP. The chart library (fl_chart 1.2.0) prints a label at the axis minimum and at the axis maximum in addition to the labels on
  its step. The old reader (weight_trend_chart.dart, minY / maxY = the extreme weights minus / plus 1 kg) therefore printed e.g. 81.3 as "81" a few
  pixels above the step label "80". FIX: weightTrendYAxis returns ends that ARE multiples of the step (headroom first, then the smallest step of
  0.5 / 1 / 2 / 5 / 10 / 20 / 50 kg that needs at most 5 intervals, 3 in the viewer), so the library's end labels are step labels and two labels are
  never closer than one step. The bottom axis gets as many date labels as the plot width holds (2 to 5), with the last label not forced.
  ONE GRAPH. WeightTrendGraph (lib/shared/widgets/weight_trend_graph.dart) is the only line chart under lib/shared/widgets; the Home card and the
  photo viewer both draw it. Every range draws every real weigh-in day (weightTrendDays: one point per day, a same-day pair as its later row); the
  averaged points, the caption and the "avg" tooltip are deleted. A weigh-in is a gold dot (smaller, then hidden, as the range gets dense), a
  weigh-in with a photo a green dot that is always drawn; a photo on a day with no weigh-in keeps a green dot of its own. The Home tap opens the
  photo for the nearest green dot within 14 px; plain points no longer compete (on a daily graph a neighbouring day was almost always nearer).
  NOT IN THIS CHANGE: the Reports chart (reports_screen.dart _buildLineChart and its two ring files) moves onto the same card in A2 (OI-645 stays
  open).
regression_test_planned: >
  test/contracts/weight_trend_axis_test.dart (the axis rule, incl. a sweep that feeds the returned axis through the library's own tick iterator and
  asserts every printed value is a step multiple and no two are closer than a step); test/widgets/weight_trend_graph_test.dart (the rendered left
  labels of every range do not overlap; the bottom labels; dots; cursor mode; one line chart under lib/shared/widgets, presence only);
  test/contracts/weight_trend_days_test.dart; test/contracts/weight_trend_photo_markers_test.dart; test/contracts/photo_timeline_graph_test.dart;
  test/widgets/weight_trend_chart_markers_test.dart (real taps); test/home/home_weight_trend_card_test.dart;
  test/profile/photo_timeline_viewer_test.dart; test/profile/photo_timeline_graph_view_test.dart.
  MUTATION PROOF (rule 21, self-attested; each mutant applied once by exact-text replacement that asserts one match, the nine graph test files run,
  the file restored): 22 mutants, all red, none a compile error (every run reported 124 to 136
  passing tests beside the red ones). Red tests per mutant: green and gold swapped 5; a curved line 1; the axis without headroom 10; the axis
  minimum not on a step 12; the same-day later-row rule flipped 1; the photo-only dot dropped 9; the tap radius doubled 4; a tap tie to the earlier
  dot 1; the gold-dot density threshold removed 2; every bar-0 spot shown as a dot 1; the WITH PHOTO legend unconditional 3; the cursor release not
  reported 3; the tooltip from the wrong index 1; the bottom label count fixed at 4 intervals 1; the old tap rule (a nearer plain point wins) 1; a
  photo joined to a neighbouring day 3; the WEIGH-IN legend unconditional 1; the viewer reporting the cursor at every touch event 1; the last bottom
  label forced 2; the bottom interval exact 3; the touched dot at the library radius 1; the touch callback always installed 3. The mutant "viewer
  reporting at every touch event" reddened NOTHING on the first run (the guard predates this change and had no test); the test
  test/profile/photo_timeline_graph_view_test.dart was added for it and the mutant re-run red.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "the shared graph, the axis rule, the Home card and the viewer view; whole-project flutter analyze: no warning, no error." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "no key read or written differently; home_weight_trend_card_test.dart and photo_timeline_viewer_test.dart read real rows through the providers." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "display only." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no stored value changes." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_deploy, status: not_applicable, evidence: "no Edge Function draws or reads the graph's points." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "the photo index is read as before; no Storage call added." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "the coach states no number taken from the graph's drawn points; docs/architecture/coach-one-rule.md needs no row." }
impact_analysis: >
  Visible on Home and in the photo viewer: every range shows each real weigh-in (3M, 6M, 1Y and All no longer show averages; the caption line is
  gone); gold dots for weigh-ins, green dots for photo days, no rings; a legend line under the range chips; left labels on round steps that cannot
  overlap; up to five date labels at the bottom ("12 Aug", or "Aug 2026" for spans above 180 days); two axis lines; the tooltip reads the real weight
  and date; the touched point is a thin line and a small dot. Unchanged: the header number, the goal line and the goal-reached line, the window of
  each range, the viewer's cursor rules. Reports still draws its old chart until A2, so until then Home and Reports differ more than before; A1 and A2
  ship in one APK. Rollback: revert the commit; no data to undo.
---

# The weight graph: labels that cannot overlap, and one graph for Home and the photo viewer (OI-645, part A1)

## Writer / reader map

Writer (unchanged): `HealthWriteService.logWeight` writes one `weight_<IST date>` row. Readers: the Home card (`WeightTrendChart`, fed by
`weightHistoryProvider`) and the photo viewer (`PhotoTimelineGraphView`, fed by the same series through `photoTimelineGraph`). Before this change
each built its own `LineChart`; both now hand their points to `WeightTrendGraph`.

## The cause of the overlapping labels

The chart library prints a label at the axis minimum and maximum on top of its step labels. The old axis ended at the extreme weights plus and
minus 1 kg, so an end such as 81.3 was printed as "81" beside the step label "80". `weightTrendYAxis` now returns ends on multiples of the step.

## What is not in this change

Reports (`reports_screen.dart`) keeps its own chart until part A2, which waits on two founder answers (plan, Q1 and Q2). OI-645 stays open.
