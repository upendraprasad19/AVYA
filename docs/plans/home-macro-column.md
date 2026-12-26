# Plan: Home Today card macro column (FUEL / PROTEIN / STEPS)

Founder brainstorm and decisions 2026-12-09 (visual locked on `docs/mockups/2026-12-09-home-macro-column-v1.html`, then simplified: no numbers inside the bars).
Execution mode: inline, one worktree (`macro-column-redesign`). Tier: M (Unit 2 touches Profile). Blast radius `feature`.

## Decisions (founder)
1. Numbers right-aligned on ONE edge; keep today's format `current/target`.
2. Protein target drops the unit (`35/140`).
3. Bars stay as they are, thicker: 6 px, no text inside; the track must be visible.
4. Fuel only: bar turns amber (`AppColors.warn`) past target. Never red. Protein past target stays gold.
5. FUEL and PROTEIN rows tap to Nutrition (same route as the Meals quick action). STEPS taps open the health-sync sheet (Profile's "Health Sync" row sheet).

## Unit 1 (home)
`lib/features/home/widgets/today_workout_card.dart` `_MacroColumn` / `_MacroRow`; `home_screen.dart` passes `onNutritionTap` at its three `TodayWorkoutCard(` sites.
- Writer/reader: none (display only; reads the same props as before).
- Right edge: label `Expanded(flex 5)` + number `Expanded(flex 6)`, both `FittedBox(scaleDown)`. A loose `Flexible` left slack, so the number packed left and FUEL's shrank (found by a debug print, not by reasoning).
- No `LayoutBuilder` (the card sits under `IntrinsicHeight`).
- Rows are `Expanded` thirds with `InkWell` inside a `Material` (ripple above the card colour).

## Unit 2 (profile + home)
`ProfileScreen`'s private `part` extension `_showHealthSyncSheet` becomes a top-level `showHealthSyncSheet(BuildContext)` in `lib/features/profile/widgets/health_sync_sheet.dart`.
- It captures `ProviderScope.containerOf(context, listen: false)` BEFORE any await and routes the callbacks through it (a widget `ref` throws once its widget is gone; the callbacks outlive the screen).
- Behaviour kept: `Consumer` + `ref.watch(biometricProvider)` inside the sheet (Obs 5), `toggleSync` awaited, `todayStepsProvider` invalidated after a successful enable.
- Repointed (not loosened): `test/contracts/biometric_sync_state_test.dart` (path + `container.` literal), `docs/sot_registry.yaml` reader file.

## Tests
`test/widgets/today_workout_card_macro_column_test.dart` (right edge narrow AND wide, no unit, 6 px, amber rule, tap routing, Home wiring presence), `test/widgets/health_sync_sheet_open_test.dart`, the repointed Obs 5 pin. Mutations run: loose slot, amber off, 4 px, unit back, fuel tap removed, steps tap dropped, a Home site without `onStepsTap`, sheet reading a snapshot, `toggleSync` not awaited: each reddens a test.

## Known limits
- The test font (Ahem) cannot show real number scale: the on-device size of the scaled-down numbers on a 320 dp phone needs the founder's eyes.
- Steps tap behaviour on the web (Health Connect is Android-only) is the sheet's existing behaviour, unchanged.

## Out of scope
Remaining-vs-target headline, number inside the bar, a fourth row (all considered and dropped by the founder).

## Review round 1 (context-blind Sonnet, commit c01b5433c): no P0/P1; 3 low findings, all fixed in this batch
1. **No behavioural pin for the sheet's toggle / steps invalidation** (CONFIRMED by mutation: removing `container.invalidate(todayStepsProvider)` reddened nothing). Fixed: `test/widgets/health_sync_sheet_open_test.dart` now taps CONNECT / SYNCED against a held-open fake `toggleSync`, asserts the call, that the steps provider is NOT refreshed while the permission flow is pending and IS refreshed after it settles, and that turning sync off refreshes nothing. Three mutants redden it (invalidate removed, invalidate on disable, `toggleSync` not awaited). The SoT entry `biometric_sync_state` now cites this test as its `behavioral_test_path`.
2. **Rest-day card 4 px taller** (CONFIRMED, I re-measured base 124 vs HEAD 128 at 324 / 420 dp; non-rest days identical). Cause: the column's own minimum height sets a short card's height and the 6 px bar added 3 x 2 px. Fixed: row vertical padding 8 -> 7 (the rows are `Expanded` thirds, so a taller hero shows no change). Pinned by "the rest-day card is no taller than before" (<= 124 at 324 / 420 dp); padding 8 reddens it. The rest-day hero's own "REST DAY" chip overflows at 260 dp in the Ahem test font at the base commit too: out of scope, so 260 dp is left out of that test.
3. Nits: an over-indented `onStepsTap` at the third Home call site, and a lowercase sentence start in `lib/features/home/CLAUDE.md`: fixed.

Reviewer-verified clean: no layout exception from `_MacroRow` / `_MacroColumn` at widths 260-420 and text scales 1.0-2.0 (rest and non-rest); no stale reference to the deleted part file in lib / test / scripts / workflows; `context.go('/nutrition')` equals the Meals quick action's; amber rule edge cases (target 0, equal, negative; NaN throws at `.round()` exactly as before); protein and steps never amber.
Reviewer caveat to keep: a nested `ProviderScope` between Home or Profile and the root would make `containerOf` differ from the old `ref` (none exists today, not exhaustively proven).

## Review round 2 (context-blind Sonnet, commit 9e5e0ae09): NOT converged on arrival; all material items fixed in this batch
1. **Row accessibility** (reviewer claimed "empty label, text gone": NOT reproduced; my probe showed the merged label `◇|FUEL|545/2123` with a tap action). The real defect under it: the glyph was read aloud, "545/2123" is ambiguous, no button flag, no hint. Fixed: each row is one `Semantics` node (spoken label, `button`, hint only with a callback, `excludeSemantics`), the DONE pill's pattern. Pinned by two semantics tests (with and without a callback).
2. **Three user-visible mutants survived** (flex 5:6 -> 6:5, `Clip.antiAlias` -> `Clip.none`, `.round()` -> `.floor()` on calories). Fixed: a 5 : 6 slot-ratio test (new `_label` key), a clip test, and a fractional-calories test (2000.6 over 2000 is amber, 2000.4 is not; the Nutrition tab rounds both too). All three mutants now redden a test, as do semantics-not-excluded and hint-dropped.
3. **Web: the STEPS row opens a sheet whose only control is the dimmed "APP ONLY" chip** (PLAUSIBLE; Profile's own Health Sync row does the same on web). A product call: left as is and put to the founder (tappable explainer vs not tappable on web).
Reviewer notes kept: the Nutrition tab has NO over-target colour (its remaining clamps at 0 and its ring at 1.0), so amber on Home is a new signal with no counterpart there; amber and the Nutrition numbers agree (same `dailyMacros`, same resolver, same rounding).
