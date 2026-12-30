---
paths:
  - "providers/body_measurements_provider.dart"
  - "providers/measurement_flag_provider.dart"
  - "providers/measurement_prompt_provider.dart"
  - "screens/progress_comparison_screen.dart"
  - "services/measurement_card_rules.dart"
  - "services/measurement_prompt_rules.dart"
  - "services/body_fat_save.dart"
  - "services/tape_estimate_offer.dart"
  - "widgets/body_measurements_sheet.dart"
  - "widgets/measurements_card.dart"
  - "widgets/measurements_card_frame.dart"
---

# Body measurements and the Progress Comparison

## What lives here

- `progress_comparison_screen.dart` — "Progress Comparison" (a Profile row of its own, `/profile/progress-comparison`): FREE, no gate, and it does not read progress photos; it lists the `user_stat_snapshots` rows and the then-vs-now diff. Above that list, behind `enable_body_measurements` (default ON since 2026-10-16), sits the pinned "Body measurements" card (L2b Landing C, E3): `widgets/measurements_card_frame.dart` (owns the flag and the cap: `min(0.5 * body, body - 150)`, the child alone below 286 dp, ONE stable `Column` shape so the list keeps its scroll offset) hosts `widgets/measurements_card.dart` (a pinned header with the permanent "Add measurements" button, then two-up tiles that scroll inside the card) over the pure `services/measurement_card_rules.dart` `measurementCardRows`. Per site: the latest value and day, and the change since the FIRST entry holding that site, computed from the DISPLAYED values (79.6 -> 80.9 cm is +0.6 in, not +0.5), neutral `textDim` for every sign; the unit is `MeasurementWriteNotifier.preferredInches()`, shared with the sheet. The card ignores the due state and the dismissal. The empty state is scrollable (`progress_empty_scroll`). Nothing here writes or reads `UserStatSnapshot.measurements` (D1).
- `widgets/body_measurements_sheet.dart` + `providers/{body_measurements,measurement_prompt,measurement_flag}_provider.dart` + `services/measurement_prompt_rules.dart` — the body-measurements entry sheet (L2b Landing B, behind `enable_body_measurements`, default ON since 2026-10-16; doors: the Home banner, the Weight-sheet link, the AI Coach chip and the Progress comparison card's "Add measurements" button (both Landing C), a debug-only dev-panel button). Five optional fields (chest, waist, hips, arms, neck) in cm or in, one batch save through `HealthWriteService.logMeasurements`; never PRO-gated. **Hosting:** opened with `useSafeArea: true` on the NEAREST navigator. The shell `Scaffold` removes the bottom inset for the Home banner and Weight-sheet doors (the scroll view protects small screens there), but the dev panel's debug button pushes from `/dev`, a route OUTSIDE the shell, where the live keyboard inset reaches the sheet and its own bottom `Padding` lifts Save (widget tests assert Save's position in both geometries). **Accessibility:** each field announces its site, the CM / IN options are buttons with a selected state, and the "switch?" hint is a button that the keyboard's Next action skips.
- **Tape estimate** (`services/tape_estimate_offer.dart`, pure rule `lib/core/utils/tape_body_fat.dart`, plan `docs/plans/body-fat-tape.md`): after a save that held a site the formula uses (waist or neck, and hips for a woman), a dialog offers the US Navy estimate; other values come from the last 30 days. Nothing changes without `Use it`, which stores figure, date and source through `services/body_fat_save.dart` `saveBodyFatAssessment`, then recomputes the targets. The dialog stands on the navigator captured before the sheet pops. `body_fat_source` is read only through `bodyFatSourceOf`, so a writer that changes the number alone removes the label. Neck is pushed only when a record holds one.

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `measurement_card_rows` (L2b Landing C) | Nothing: a pure derivation over `bodyMeasurementsProvider.entries` (`HealthReadService.latestBySiteOf` / `firstBySiteOf`); the records come from `logMeasurements` | `measurementCardRows` -> `MeasurementsCard` tiles; unit via `preferredInches()`; refreshed on mount, on Retry, after a save, after a chat write and on a restore tick. Tests `measurement_card_rules_test`, `measurements_card_test`, `measurements_card_frame_test`, `progress_comparison_screen_measurements_test`, `measurement_card_end_to_end_test` (the concept's behavioural path). |
| `measurement_prompt_state` / body-measurements sheet (L2b Landing B, OI-297) | `MeasurementPromptNotifier.dismiss` / `skipBaseline` (the two IST day keys, `MigratedKey`, user box) and `MeasurementWriteNotifier.save` (the sheet's `body_measurement_sheet_unit`, only on `shouldRememberUnit`: saved AND a real token that did not change during the write). The values themselves: `HealthWriteService.logMeasurements`. | `measurementPromptFor` (PURE; 28-day due, 7-day tenure, 7-day dismissal, 28-day baseline snooze; future dates absent) fed by `measurementPromptProvider` (anonymous token: `none`, silent; flag first; total `build()`); the Home `MeasurementDueSlot` and the Weight-sheet link (latched in `initState`); `lastUnitInches` for the unit. History for the sheet: `bodyMeasurementsProvider` (`BodyMeasurementsState` has NO `==` on purpose; refreshed AFTER the awaited write, on the day rollover, on a restore tick and by the chat path). **The unit control changes how typed digits are READ and never rewrites them**; everything per row is derived in `build()`. Tests `measurement_prompt_state_behavioral_test`, `measurement_write_batch_behavioral_test`, `measurement_save_unit_rule_test`, `measurement_flag_off_identity_test`, `measurement_sign_out_lifecycle_test`, `body_measurements_sheet_test`. |

## Tests pinning the rules here

- `test/contracts/measurement_*` and `test/features/profile/body_measurements_sheet_test.dart` + `test/home/measurement_slots_test.dart` + `test/home/weight_sheet_measurements_link_test.dart` (L2b Landing B: the pure prompt table with literal day counts, the batch writer, the token-agreement unit rule with a contended-order and a token-flip wiring row, flag-OFF identity by provider observer with positive controls, sign-out clearing of the three keys, the sheet's unit story and geometries, the banner and slot, the Weight-sheet link latched at open) and `test/sync/measurement_batch_push_test.dart` (the batch write's cloud-visible effect through the push harness: one merge-safe upsert row, and the fan-out starting by itself)
