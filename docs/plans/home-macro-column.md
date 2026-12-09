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
