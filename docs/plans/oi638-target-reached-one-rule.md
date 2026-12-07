# OI-638: one rule for "target weight reached"

Status: unit 1 built (three review rounds, the third converged; diagnose `7c2e9b`). Unit 2: `docs/plans/oi638-server-lines.md` (diagnose `a91d4f`). Execution mode: inline (one worktree, `oi638-target-reached-one-rule`).
Tier: M (touches `lib/shared/`, so not S). Unit 1 is app only; unit 2 (the two server lines) is section 7.

## 1. The founder's decision (2026-12-07)

"638/ one rule: within 0.5 kg". The app says or acts on "the target weight is reached" in three
places with three windows; they now share one rule.

Reading built here (told to the founder in the same turn, who may still pick the strict one):

- **Reached** = the latest weigh-in is within 0.5 kg short of the target, or anywhere past it,
  in the goal's direction. A Cut (`lose_fat`): `latest <= target + 0.5`. A Build
  (`build_muscle`): `latest >= target - 0.5`.
- **A goal with no direction** (`general_fitness`, the legacy keys, an empty goal): within
  0.5 kg on either side.
- The boundary is inclusive and judged in integer tenths of a kg (`weightGapTenths`), like
  every other target rule in `target_weight_check.dart`.
- Never reached: a target that is not finite or not above 0, a latest weigh-in that is not
  finite.

The strict reading ("within 0.5 kg on either side for every goal") is one line different in the
shared function (section 3.1); nothing else in the plan depends on which one is picked.

## 2. Writers and readers today (`origin/main` `b0d31d0cf`)

| # | Surface | Decision today | File |
|---|---|---|---|
| 1 | Home weight chart footer "You've reached your goal weight!" | `(latest - target).abs() <= 0.2`, no goal | `lib/shared/widgets/weight_trend_chart.dart:334-336`, drawn at `:411-421` |
| 2 | Weekly Report callout, `ProjectionCalloutKind.reached` | `remaining.abs() < 0.5`, AFTER `adjust` (`!movingRight && remaining.abs() > 0.5`) | `lib/features/onboarding/target_weight_check.dart:167-168`; drawn by `lib/features/profile/widgets/weight_projection_callout.dart:135-136, 170-176` |
| 3 | Home "Target reached" card | `past(kg)`: at or past the target in the goal's direction, in tenths; Cut and Build only | `lib/features/profile/services/goal_reached.dart:59-63`; read by `lib/features/profile/providers/goal_reached_provider.dart:59` |

The value all three read: the profile's target weight and the weigh-ins (`weight_logs`). No
stored value changes its meaning; no Hive key, cloud column or Edge Function is touched in
unit 1. Value-semantics grep (rule 4.1.5 point 3): "reached" has no stored form; the card's
`goal_reached_seen` marker (`'$goal:${tenths of target}'`) is unchanged.

Not "reached" claims, left alone and named so a reviewer does not chase them:

- `journeyTrajectory` (`target_weight_check.dart:191-240`): its `remaining.abs() < 0.5` /
  `> 0.5` gate an ETA line and print nothing about reaching. It is held byte for byte to the
  Journey card's old block by `test/contracts/journey_trajectory_test.dart`.
- `photoTimelineStats` "3.2 of 8.0 kg done" (`lib/features/profile/services/photo_timeline_stats.dart`):
  a progress amount, capped at the total; no reached wording.
- `canProjectGoalDate` (`<= 0.1` apart): a date-projection gate. NOT left alone: section 8.5.
- Maintain's `onTarget` / `offTarget` (the 3.0 kg window, OI-518): a Maintain goal never gets
  `reached` in the callout and never gets the card; both stay so.

Bug history (rule 4.1.5): `docs/diagnoses/2026-11-18-goal-target-weight-agreement-b5d2e8.md`
(OI-191) and `2026-11-18-weekly-report-maintain-callout-8b48f1.md` (OI-518) are the same
family (goal / target rules scattered over readers); both ended by moving the rule into
`target_weight_check.dart`. This unit applies the same known-good shape: one function there,
every reader calls it. Recurrence class: several readers with their own copy of a rule.

## 3. The change

### 3.1 The one rule (`lib/features/onboarding/target_weight_check.dart`)

```dart
/// How close to the target counts as reached, in kg (founder 2026-12-07, OI-638).
const double kTargetReachedWindowKg = 0.5;

/// The ONE rule of "the target weight is reached" (OI-638) ...
bool targetReached({
  required String goal,
  required double latest,
  required double target,
}) {
  if (!latest.isFinite || !target.isFinite || target <= 0) return false;
  final gap = weightGapTenths(latest, target); // target - latest, in tenths
  final window = (kTargetReachedWindowKg * 10).round();
  if (goal == 'lose_fat') return gap >= -window;
  if (goal == 'build_muscle') return gap <= window;
  return gap.abs() <= window;
}
```

### 3.2 The chart (surface 1)

`WeightTrendChart` gets `final String goal` (default `''`, the no-direction arm) and computes
`reachedGoal = targetReached(goal: widget.goal, latest: latest, target: target)`.
`HomeWeightTrendCard` gets the same field and passes it on; `home_screen.dart:1015` passes the
profile's goal (the same value the screen already reads for the card slot; the exact
expression is taken from the code at build time and named in the diagnose doc). The footer's
words do not change.

Effect: 0.2 becomes 0.5; a Cut far below its target and a Build far above it now print the
line (they printed nothing); a Cut 0.3 kg ABOVE its target still prints it (inside the
window); a Maintain user within 0.5 kg prints it (was 0.2).

### 3.3 The Weekly Report callout (surface 2)

In `projectionCalloutKind`, after the history gate and the Maintain branch, FIRST:

```dart
if (targetReached(goal: goal, latest: lastW, target: target)) {
  return ProjectionCalloutKind.reached;
}
```

then the existing `adjust` line, with the old `reached` line removed. The rest is unchanged
(the flat-series guard, the `goalTargetAgree` gate of the date sentence).

Note on the goal key: this function treats every goal that does not contain `lose` as a gain
for `movingRight`; `targetReached` treats only `build_muscle` as a gain and the legacy keys as
no-direction. For a legacy goal the reached window is therefore 0.5 kg on either side, which
is what the old line did for every goal (`abs() < 0.5`), now inclusive.

Changes of outcome, each one a row of the new table test:

| Case (weeksDiff 2) | Today | After |
|---|---|---|
| Cut, last 77, target 78, falling | `none` (OI-191) | `reached` |
| Build, last 77, target 75, rising | `none` (OI-191) | `reached` |
| Cut, last 76, target 78, rising from 75 | `adjust` | `reached` |
| Cut or Build, exactly 0.5 kg short, moving the right way | `eta` | `reached` |
| Cut or Build, exactly 0.5 kg short, flat | `none` | `reached` |
| Cut, 0.3 kg above the target, rising | `reached` | `reached` |
| Cut, 0.6 kg above, rising | `adjust` | `adjust` |
| Maintain, any | `onTarget` / `offTarget` / `none` | unchanged |
| under half a week of history (Cut / Build) | `none` | unchanged |

Two existing tests state the old outcome on purpose and are rewritten to the new one, citing
this decision: `test/onboarding/target_weight_check_test.dart` "a Cut falling toward a target
above the last weigh-in is none", "a Build rising past a below-current target is none", and
"a flat Cut / Build series with the target exactly 0.5 kg away is none" (the flat guard gets a
new fixture that still reaches it: a flat series 0.6 kg away is `adjust`, so the guard is
reachable only when `movingRight` is false and the gap is over 0.5; if no input reaches
`weeklyRate == 0` after the change, the guard stays as a defensive line and the test says so
by asserting the kind for the nearest inputs; decided by running it, and written in the
diagnose doc).

### 3.4 The Home card (surface 3)

In `goalReachedFor`, `past(kg)` becomes
`targetReached(goal: goal, latest: kg, target: target)` (section 8.4). The goal filter (Cut
and Build only), the reached run, the approach, the start, the 6-day window and the marker are
unchanged. The doc comment's "Past = at or past the target" is rewritten to name the rule.

Effect: the reached run and so the reached day begin at the first weigh-in inside the window
(a Cut: at or under target + 0.5). A history whose every weigh-in is inside the window has no
approach and no card, as today. A user whose card was dismissed keeps it dismissed (same
marker); a user whose reached day moves earlier by this change can see the card's 6-day window
end earlier, never later.

Tests to rewrite in `test/contracts/goal_reached_rule_test.dart`: "exactly at the target
counts; 0.1 above does not" (now: 0.5 above counts, 0.6 does not, 78.54 is 78.5), "a start one
tenth away still shows" (now a start 0.6 away shows; a start 0.1 away is inside the window: no
approach, no card), "the latest back over the target hides the card" (back over target + 0.5),
and the Build mirror. Every other case is re-read against the new boundary before it is kept.

### 3.5 The test that reads them all (`test/contracts/target_reached_one_rule_test.dart`, new)

One table `(goal, latest, target, reached)` covering: both sides of the 0.5 boundary in tenths
for Cut, Build, Maintain and a legacy key; far past the target; a float pair that is not exact
(78.3 vs 77.8); target 0, negative, NaN, infinite; latest NaN. For every row:

1. `targetReached` returns the expected value;
2. the real `WeightTrendChart`, pumped with that goal, target and a last weigh-in, shows or
   does not show "You've reached your goal weight!";
3. `projectionCalloutKind` (Cut / Build rows, weeksDiff 2, two directions of travel) is
   `reached` exactly when the row says so;
4. `goalReachedFor` (Cut / Build rows, with an approach weigh-in outside the window before the
   latest and `todayKey` the latest day) is non-null exactly when the row says so.

Plus a source pin: the three surface files each contain `targetReached(` and none of
`weight_trend_chart.dart`, `goal_reached.dart` contains a numeric comparison against the
target of its own (comments stripped; the pin lists the forbidden shapes and asserts each
needle the test relies on exists first).

Mutation proof (rule 21), each run once with `grep -c` proof that it applied, counts recorded
in the diagnose doc: (a) window 0.5 to 0.2 in the shared function; (b) the Cut arm's `>=`
to `>`; (c) Cut and Build arms swapped; (d) the chart back to its inline `abs() <= 0.2`;
(e) the callout's reached check moved back below `adjust`; (f) the card's `past` back to
`gap >= 0`; (g) the no-direction arm dropped to `false`; (h) the Home call site passing no
goal (the chart then uses the either-side arm: a Cut row far past the target must redden a
`HomeWeightTrendCard` or `home_screen` level test, added if the table cannot see it).

## 4. Docs in the same commit

- Diagnose doc (full template, recurrence class) `docs/diagnoses/2026-12-07-target-reached-one-rule-<id>.md`
  (id grepped for collisions first), `closes-diagnose:` only; OI-638 is not closed by unit 1
  (section 8.8).
- `docs/sot_registry.yaml`: a concept for the rule with `behavioral_test_path:` the new test;
  line cites of every touched file recomputed from anchors (chart, `target_weight_check.dart`,
  `goal_reached.dart`, `home_screen.dart`, `home_weight_trend_card.dart`).
- `docs/naming_conventions.md`: `targetReached`, `kTargetReachedWindowKg`.
- `lib/features/home/CLAUDE.md`, `lib/features/profile/CLAUDE.md`, `lib/features/onboarding/CLAUDE.md`
  rows that state a window; `docs/plans/weight-photo-goal-reached.md` section 8.5 gets a
  pointer; the weight photo board's OI-638 line.
- `grep -rn` of the old literals (`within 0.2`, `abs() <= 0.2`, `remaining.abs() < 0.5`,
  "at or past") over `test/` and `docs/` before the edit, every hit repointed.

## 5. Gates and review

Whole-project `flutter analyze --no-fatal-infos`, the pre-commit gate loop, targeted tests
(the new test, `target_weight_check_test.dart`, `goal_reached_rule_test.dart`,
`goal_reached_provider_behavioral_test.dart`, `maintain_weight_callout_behavioral_test.dart`,
`projection_gate_single_source_test.dart`, `journey_trajectory_test.dart`, the three chart
widget tests, `home_weight_trend_card_test.dart`), then the PR and `land_pr --ci-only`, then
the B-pass if the diff's tier is account or above (measured with positional paths), then land.

## 6. Risk and rollback

App only; no flag (not payment / sync / auth / AI prompt / plan generator). Rollback is a
revert of the one commit. No stored data changes. Pre-launch: every account is a testing
account.

## 7. Unit 2: the two server lines (after unit 1, needs deploy go)

`supabase/functions/morning-alert/message.ts:105-106` ("you're within 2kg of your goal
weight! So close.") and `supabase/functions/streak-guardian/message.ts:49` ("Almost at your
goal weight! You're within 2kg of your target.") fire on `Math.abs(weight - target) < 2`, so
they tell a user who has reached the target that they are "so close". They do not use the word
"reached" and are tracked on OI-607 (`docs/architecture/coach-one-rule.md` rows 190-191).
Unit 2: a `_shared/target_reached.ts` port of section 3.1 pinned by one fixture read by a Deno
test and by the Dart test of section 3.5 (rule 25); both lines are skipped when the port says
reached; two deploys on the founder's go. It is its own unit because it is Edge Function work
(tier L, a deploy each) and unit 1 has standalone value without it.

## 8. Round 1 folds (binding; where this section and sections 1 to 7 differ, this one wins)

Round 1 (context-blind): not converged, 3 P1, 4 P2, 2 P3. Section 2's citations and rows 1, 2,
3, 5, 6, 7 of the 3.3 table were traced and confirmed. Folds:

**8.1 The goal at the Home call site (P1-1).** `home_screen.dart` does not read the goal today
(`_buildWeightSparkline`, `:1008-1018`, reads only `target_weight_kg` through
`UserRepository.instance.getProfile()`). It will read `primary_goal` from the same
`getProfile()` map the same way: `final g = profile?['primary_goal']; goal: g is String ? g : ''`.
Stored keys (`lib/core/constants/fitness_goals.dart`): `build_muscle`, `lose_fat`,
`general_fitness`, and the legacy `strength` / `recompose` (healed to Build / Cut by
`LegacyGoalHealer`; until then the no-direction arm). `WeightTrendChart(` has one lib call
site (`home_weight_trend_card.dart:84`); the default `goal = ''` keeps the three chart tests
compiling, and none of them has a target within 0.5 kg of its last weigh-in.

**8.2 The 3.3 table, corrected (P1-2, P1-3, P3-1).** "Short" = on the side the user comes
from (a Cut above the target, a Build below it). Rows added:

| Case (weeksDiff 2) | Today | After |
|---|---|---|
| Cut exactly 0.5 kg ABOVE the target, falling (Build mirrored) | `eta` | `reached` |
| Cut exactly 0.5 kg BELOW the target, falling (Build mirrored) | `none` | `reached` |
| legacy key, exactly 0.5 kg either side | `eta` / `none` / `adjust` by travel | `reached` |

The flat guard (`if (weeklyRate == 0) return none`) is unreachable after the change for every
positive finite target: not reached means more than 5 tenths away, and a flat series is not
`movingRight`, so `adjust` returns first. It still returns `none` for a flat series with a
target that is not positive or not finite and a last weigh-in within 0.5 of it. The line stays
with its comment rewritten to say exactly that, and the doc comment of `projectionCalloutKind`
(branch order) is rewritten. Its test becomes: flat 0.6 kg short is `adjust`, flat 0.5 kg
short is `reached`, flat with target 0 and last 0.3 is `none`.

**8.3 Existing tests that change, complete list (P1-2).**
- `test/onboarding/target_weight_check_test.dart`: "a Cut falling toward a target above the
  last weigh-in is none" and "a Build rising past a below-current target is none" (now
  `reached`), the flat-series test (8.2), "a gap of 0.1 kg or less does not project" and line
  364 (8.5).
- `test/contracts/maintain_weight_callout_behavioral_test.dart`: the `none` fixture
  `_Fixture('lose_fat', 79, 77, 78)` is `reached` now. After the change a Cut or Build with a
  positive target and two weeks of history is never `none` (not reached and moving right means
  the pair agrees: `eta`). The new `none` fixture is a target of 0 (`lose_fat`, 79, 77, 0:
  not reached, moving right, `goalTargetAgree` is `missing`), checked by running it.
- `test/contracts/goal_reached_rule_test.dart`: "exactly at the target counts; 0.1 above does
  not", "a start one tenth away still shows", "the latest back over the target hides the
  card", the Build mirror (`_build([70, 74.9])`), and "a bounce yesterday opens a new window"
  (its bounce to 78.5 is inside the window now; the fixture bounces to 78.6).
  Every other case in the file is re-run and kept only if it still states a true boundary.
- `test/contracts/goal_reached_provider_behavioral_test.dart`: fixtures `[80, 79, 77.5]` with
  targets 78 and 77.8 are unaffected (traced by the reviewer); it stays in the run list.
- `test/contracts/projection_gate_single_source_test.dart`: its `gated` map gains
  `weight_trend_chart.dart` and `goal_reached.dart` with `'targetReached('`.

**8.4 The card, stated fully (P2-1, P3-2).** `past(kg)` is `targetReached(goal: goal, latest:
kg, target: target)` alone (the function already refuses a non-finite weight). Effects: the
reached day can only move earlier; a dismissed card stays dismissed; and a card that shows
today can stop showing: a Cut to 78 with weigh-ins `[78.3, 77.9]` has no weigh-in outside the
window, so no approach and no card. The start can be a weigh-in just outside the window
("78.6 kg → 77.9 kg"); accepted, it is the true approach under the founder's rule.

**8.5 The date gate agrees with the rule (P2-3).** `canProjectGoalDate` feeds "On track to hit
78kg by ..." (Nutrition `nutrition_screen.dart:517`, Profile `nutrition_targets.dart:18`, the
pace sheet `subscription_section.dart:270`). A Cut 0.3 kg above its target would be "reached"
on Home and still get a date there. The gate gains one line: no date when
`targetReached(goal: goal, latest: current, target: target)`. Its existing `<= 0.1` line and
`goalTargetAgree` stay. Tests: `c('lose_fat', 75, 74.8)` and line 364 (`80.0 / 79.8`) become
false; new rows 0.5 apart (false) and 0.6 apart (true), Cut and Build.
Named and left alone: `journeyTrajectory` prints its ETA only with more than 0.5 kg remaining,
which already agrees with the rule (pinned byte for byte by `journey_trajectory_test.dart`);
"3.2 of 8.0 kg done" is an amount; a Maintain user within 0.5 kg sees the chart line while the
Weekly Report says "Holding the line" (both true; written in the diagnose doc).

**8.6 Tests added to 3.5 (P2-4).**
- Table rows: exactly 5 and 6 tenths on each side for Cut, Build, `general_fitness`, `strength`
  and a made-up `lose_weight` (it must take the no-direction arm: the rule matches the exact
  keys); target 0 for Cut, Build and a legacy key; far past the target with a series moving
  the wrong way (for the callout order).
- The callout leg also runs the legacy-key rows.
- `home_weight_trend_card_test.dart`: the card passes its `goal` on (`chart.goal`), and a Cut
  far below its target draws the footer through the card.
- A source pin on `_buildWeightSparkline` (comments stripped; the needles asserted present
  first): it reads `primary_goal` and passes `goal:`.
- Mutations added to the list of 3.5: (i) the card not passing `goal` on; (j) `target <= 0`
  to `target < 0`; (l) the no-direction arm's `<=` to `<`; (m) the Cut arm matching
  `goal.contains('lose')`; (n) the new line of `canProjectGoalDate` removed.

**8.7 Docs, complete (P2-2).** Rewritten, not appended: `docs/naming_conventions.md` goal
reached row (about line 529), `lib/features/profile/CLAUDE.md` rows at about lines 49 and 54,
`lib/features/onboarding/CLAUDE.md` about line 122, `lib/features/home/CLAUDE.md` (the goal
pass-through), `docs/sot_registry.yaml` `weight_trend_home_chart` (about 12990) and the goal /
target concept (about 23027), plus recomputed line cites.

**8.8 OI-638 and unit 2 (P2-2).** OI-638 is NOT closed by unit 1: its commit carries
`closes-diagnose:` only, and the board entry gets a line saying what unit 1 did and that the
two server lines are the rest. Unit 2 starts when unit 1 is merged, in this same programme,
and its PR closes OI-638; its two deploys wait for the founder's go (the live-apply rule), and
that wait is written on the board entry at that point. OI-607's rows in
`docs/architecture/coach-one-rule.md` (190, 191) keep their OI until unit 2 pins them.

## 9. Round 2 folds (binding; wins over sections 1 to 8 where they differ)

Round 2 (context-blind, on the post-round-1 plan): not converged, 1 P1 (one more test that
changes), 3 P2, P3s. Confirmed by trace: every 8.2 outcome, the 8.3 card list, the whole of
8.5 (each of the three date surfaces just omits its line when the gate is false; no test pins
the old behaviour beyond the two named; no server mirror, no parity fixture, rule 25 does not
apply), and that no other surface in `lib/` says or decides "reached".

**9.1 One more test changes (P1-1).** `test/contracts/maintain_weight_callout_behavioral_test.dart`
lines 253-261, "a flat series with the target exactly 0.5 kg away draws nothing and does not
throw": its fixtures (`lose_fat` 80.0 / 80.0 / 79.5 and `build_muscle` 80.0 / 80.0 / 80.5) are
`reached` now and draw the reached line. Rewritten: the 0.5 kg flat rows draw "You've reached
your goal weight!"; new 0.6 kg flat rows (79.4 and 80.6) draw the adjust line and do not
throw; the name and the `Infinity.ceil()` comment are rewritten. Every other fixture of that
file keeps its kind (traced by the reviewer, re-run at build). In
`goal_reached_rule_test.dart` the bounce fixture moves to 78.6 and its `startKg` expectation
with it.

**9.2 The Home chart reads the goal reactively (P2-1; replaces 8.1 and section 3.2's call-site
change).** `home_screen.dart` is NOT touched. `HomeWeightTrendCard` (a
`ConsumerStatefulWidget` that already watches the weigh-ins) reads the goal in `build`:
`final g = ref.watch(userProfileProvider)['primary_goal'];` and passes
`goal: g is String ? g : ''` to `WeightTrendChart`, the same key, provider and type check as
`GoalReachedNotifier.build` (`goal_reached_provider.dart:52-58`), so a goal change redraws the
footer together with the card. The card takes no `goal` constructor field. The target stays a
constructor argument read at the call site as today (its staleness after a profile edit is
today's behaviour, named in the diagnose doc, not changed here). Tests
(`test/home/home_weight_trend_card_test.dart`): with `primary_goal: lose_fat` in the profile
and the last weigh-in far below the card's target, the footer shows and `chart.goal` is
`lose_fat`; with `build_muscle` it does not show; a goal change in the container redraws it.
Mutations (h) and (i) become one: the card passing `''` (or nothing) instead of the profile's
goal; the source pin on `_buildWeightSparkline` is dropped.

**9.3 Test wording made exact (P2-2, P2-3).**
- The source pin of 3.5: `weight_trend_chart.dart` and `goal_reached.dart` contain
  `targetReached(`; for the callout the pin slices the body of `projectionCalloutKind` in
  `target_weight_check.dart` (as the existing test slices `journeyTrajectory`) and of
  `canProjectGoalDate`. `weight_projection_callout.dart` only calls `projectionCalloutKind(`
  and is not expected to contain the rule's name.
- The callout leg of the table runs the Cut, Build and legacy-key rows only. A
  `general_fitness` row is run through the function and the chart, never through the callout
  (Maintain returns `onTarget` / `offTarget` / `none` there).
- Target-0 rows use a latest within 0.5 kg of 0 (0.3), the only input where `target <= 0`
  against `target < 0` shows; their callout leg is `lose_fat` 0.5 to 0.3, target 0: `none`.
  The card leg cannot see that mutation (`goalReachedFor` has its own target guard) and is not
  counted for it.
- Mutation labels are (a) to (g), the merged card-goal one of 9.2, (j), (l), (m), (n).

**9.4 For the diagnose doc.** At the three date surfaces `current` is the profile's
`current_weight_kg`, which a weigh-in updates (`health_write_service.dart`), so the date gate
and the chart read the same weight in practice. The gate's old `<= 0.1` line is subsumed by
the window for Cut and Build and stays.
