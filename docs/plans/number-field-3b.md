# One number field, no backspacing — unit 3b: nutrition fields (founder 2026-12-14)

Status: plan v3, CONVERGED at review round 3 (nits folded after it) (round 1: HARDEN, 2 P1 + 6 P2 + 2 nits;
round 2: HARDEN, 0 P1 + 3 P2 + 6 nits; all folded, see "Round 1 folds" and
"Round 2 folds").
Founder approval: in chat on 2026-12-14 ("let's go with your recommendations"),
the recommendation being ONE shared number field on every screen. 3a built the
field (`WardNumberInput`, `lib/shared/widgets/wardroom/ward_number_input.dart`)
and its rules (`NumberInputFormatter` / `parseNumberInput`,
`lib/core/utils/number_input.dart`); see `docs/plans/number-field-3a.md`.
Task board: https://claude.ai/artifact/XyRQrAHEa9GVQVi9rg3qP3
Execution: inline, one worktree and branch `number-field-3b`, from `main`.
Tier: the diff classifies at `platform`: `lib/core/services/logged_unknown_rules.dart`
is `platform` in `docs/blast_radius.yaml:695` (round 2 P2-2). So: the full
pipeline (×2 plan review, the §4.12.8 gate loop and CI before every reviewer
dispatch), a self-initiated B-pass before the merge, and the plan-review
record `docs/plan-reviews/number-field-3b.md` with `bpass: accepted`. No
payment/auth/sync/schema/EF code is touched.
Inventory: a read-only sweep of `lib/features/nutrition` (2026-12-14). Every
numeric field is in the six files below; the other TextFields in the feature
are text (food search, meal names).

## What the shared field gives every field here

- The tap that focuses the field selects its text, so one keystroke replaces
  a value the app filled in. A second tap places the caret.
- A comma is read as a dot (comma-locale decimal keypads).
- An edit outside the digit limits, or one with a sign, a second dot, an
  exponent or a letter, is REFUSED: the field keeps its text. Nothing is cut
  or rewritten. A prefilled value outside the limits is never rewritten, and
  an edit of it is judged by its own digits.
- Next between fields, Done on the last one (`last:`).
- Parsing goes through `parseNumberInput` (no sign, no exponent, no NaN or
  Infinity).

## Shared field change (round 1 P1-1, P1-2)

`WardNumberInput` gains two parameters, forwarded to its inner `TextField`:
- `enabled` (default true): the custom food sheet opens an approved food
  read-only (`enabled: !_locked`, `custom_food_sheet.dart:944`, `:991`; rule
  4c, `custom_food_lock_sheet_test.dart:177`, `:291`). Without it a locked
  food would become editable.
- `fieldKey`: a key put on the inner `TextField`. Every 3b caller passes its
  existing key as `fieldKey` (not as the wrapper's `key`), so
  `tester.widget<TextField>(find.byKey(k))` keeps resolving to a `TextField`
  in the seven files that use it (`custom_food_lock_sheet_test.dart:177`,
  `:198-228`; `custom_food_edit_sheet_test.dart:162`;
  `custom_food_estimate_sheet_test.dart:168`;
  `custom_food_unit_sheet_test.dart:167`;
  `custom_food_values_sheet_test.dart:171`;
  `edit_macros_unknown_test.dart:309`; `diet_plan_portion_sheet_test.dart:76`,
  `:182`). No existing test changes for this.

Tests: `test/widgets/wardroom/ward_number_input_test.dart` gains "enabled:
false: the TextField is disabled and a tap leaves it unfocused" (asserts
`TextField.enabled == false` and `focusNode.hasFocus == false` after
`tester.tap`; `enterText` on a disabled field throws, so it is not used) and
"fieldKey sits on the TextField". The wardroom
CLAUDE.md number-field row names both. This is the only change to shared
code in 3b; 3c's shared changes (a deletion rule, a faded-box tap rule) are
3c's own.

## Fields and limits (maxIntDigits.maxDecimals)

| File | Field | Today | 3b |
|---|---|---|---|
| `widgets/ai_breakdown_card.dart` `_editField` (edit sheet of one AI item) | Calories, Protein, Carbs, Fat, Fiber | `digitsOnly`, no length cap; `int.tryParse` | kcal 5.0, protein / carbs / fat 4.0, fiber 3.0; parse `parseNumberInput(...)?.round()` with today's fallbacks (calories and fiber keep the old value, a known macro 0) |
| `widgets/custom_food_sheet.dart` `_buildNumberField` | Weight or Volume | `allow(^\d*\.?\d{0,1})` (cuts) | 5.1; the field allows 99999.9 on purpose, the 1..10000 rule stays in `_servingAmount` (`:182-190`) and the Save validator |
| same | Calories, Protein, Carbs, Fat, Fiber (per serving) | same | 6.1 (a 10000 g serving of a 2000 kcal/100 g food is 200000); the 1-decimal design is kept |
| `widgets/diet_plan_portion_sheet.dart` | Weight (g / ml) | no formatter, `TextInputType.number` | 4.0 (1..2000); `12.5` was accepted (and clamped) before and is refused now, a deliberate change |
| `widgets/edit_macros_sheet.dart` `_macroField` | Calories, Protein, Carbs, Fat, Fiber | no formatter (`12.5` accepted; the prefill is an int, `editMacrosInitialText` uses `.toInt()`) | kcal 5.0, protein / carbs / fat 4.0, fiber 3.0; a decimal is refused now, a deliberate change (the stored values are ints) |
| `widgets/scan_meal_section.dart` kcal + `_macroField` | kcal, P, C, F, Fi | no formatter | kcal 5.1, grams 4.1 (the AI can give 12.5; stored values are rounded at save as today) |
| `lib/features/profile/widgets/biometric_sync_card.dart` `_ManualSleepSheet` | Duration (hours) | no formatter, decimal keypad | 2.1 (0 < h <= 24) |

`last:` per sheet (round 1 P2-4): Fiber in the AI breakdown edit sheet, edit
macros and the custom food sheet; the single field in the portion and sleep
sheets. The scan editor's rows have no true last field (Next from a kcal
field goes to the next item's name field, as today), so `last:` stays false
there. The scan kcal box is 64 px wide; a `TextField` scrolls rather than
overflowing, so no overflow test is written (it could not fail).

## Bugs found by the inventory (each verified in the code, 2026-12-14)

1. **Custom food: a decimal comma is cut** (`custom_food_sheet.dart:995-998`).
   `FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,1}'))` keeps only
   the match at position 0, so `1,5` becomes `1` and `3.71` becomes `3.7`,
   with no sign to the user. The shared formatter reads the comma as a dot
   and REFUSES a second decimal instead of cutting it.
   Commit `fix(nutrition): a custom food value typed with a comma keeps its decimal`
   (diagnose doc; regression test: `1,5` in Protein reads `1.5` and saves
   1.5 per serving).
2. **Diet plan portion: the box and the amount added disagree**
   (`diet_plan_portion_sheet.dart:111-116`). `_onGrams` clamps the typed grams
   into `_m` (1..2000) but leaves the text: `5000` stays in the box while
   2000 g is added; `0` shows `0` and adds 1 g; an empty or unreadable box
   keeps the old `_m`. "Add to plan" reads only `_m`.
   Fix: `_m` follows the box only for a value inside 1..2000; outside it, or
   empty, the button is disabled (`onPressed: null`, the disabled style of
   the sheet's button) and the `g` / `ml` suffix turns `AppColors.warn`; the
   stepper is unchanged (it writes the text and `_m` together). "Valid"
   is `parseNumberInput(text)` within 1..2000. While the box is invalid the
   macro line (`:198`) and the item name keep the last valid amount and are
   drawn at the disabled opacity, so they never read as what Add will add;
   the warn colour is set through `suffixStyle` (a `suffixText` takes its
   style from there, not from `style`). The button's `onPressed` is
   `hasCalories && inRange` (today `hasCalories`, `:176`). A fresh sheet is
   valid for the existing `stdG: 5` and `stdG: 5000` fixtures
   (`test/nutrition/diet_plan_portion_sheet_test.dart:70-76`, `:170-190`):
   pinned. Validity is judged on `_m` until the box is first edited: a
   `standard_serving_g` below 0.5 opens with text `0` (`_fmtG` rounds) while
   `_m` is valid, and Add stays enabled; a `stdG: 0.4` case pins it (round 2
   nit 3). Commit
   `fix(nutrition): the diet plan portion adds what the box shows` (diagnose
   doc; regression test: `5000` disables Add and adds nothing, `1500` adds
   1500 g, empty disables Add).
3. **Edit macros and the scan editor accept a sign or a word**
   (`edit_macros_sheet.dart:70-84`, `scan_meal_section.dart:822-826`). No
   formatter; `double.tryParse` accepts `-5`, `1e9` and `Infinity` (a web
   keyboard can type letters into a `TextInputType.number` field). `-5` is
   logged as a negative macro; `Infinity` reaches `.round()`, which throws
   (`updateFoodLog` rounds, `nutrition_provider.dart:1207-1228`; the scan
   editor's `toMap` rounds). The shared formatter refuses those edits and
   `parseNumberInput` refuses them at parse time. The parsers that change
   (round 1 P2-3, P2-4): `editMacrosSavePlan` (`edit_macros_sheet.dart:62-79`,
   five `double.tryParse`) and `typedFields`
   (`lib/core/services/logged_unknown_rules.dart:90-103`, SoT
   `nutrition_logged_unknown`) move to `parseNumberInput` (a null keeps
   today's `?? 0` / "not typed"); the scan editor's getters `kcalRaw`,
   `protein`, `carbs`, `fat`, `fiber` (`scan_meal_section.dart:819-824`) move
   too. Effect, stated in the diagnose doc: a comma-typed `7,5` in the scan
   editor now reads 7.5 instead of 0, so the Atwater fallback fires only for
   a truly blank kcal. A refused edit leaves the text equal to its prefill,
   and `typedFields` skips text equal to the prefill (`:99`), so a refused
   edit never counts as typed. Scan prefills come from `numStr`
   (`:757-766`, `v.toString()`), which can show `0.30000000000000004` or
   `1e-7`: the never-stricter rule keeps them editable by select-all and
   retype (the focusing tap selects all), but deleting one character of
   `1e-7` is refused (`1-7` is not a number). Accepted and stated; the
   prefill itself is unchanged. Commit
   `fix(nutrition): meal numbers never take a sign or a word` (diagnose doc;
   regression tests: in each sheet, entering `-5`, `1e9` and `Infinity`
   leaves the field's text unchanged, and a save writes the previous value;
   `editMacrosSavePlan` and `typedFields` with `Infinity` / `-5` text give
   no value (pure tests); typing a sign over a blank unknown field keeps the
   unknown marker and leaves the field out of the update).
4. **Manual sleep: Save silently does nothing** (`biometric_sync_card.dart:328-333`).
   A value that does not parse (`7,5` on a comma keypad), is 0 or less, or is
   above 24 returns early with no message; the sheet stays open. Fix: Save is
   disabled while the value is empty or outside 0 < h <= 24, and a range
   line `0 to 24 hours` is shown under the field (the decoration's
   `helperText`, styled by `helperStyle`), turning `AppColors.warn` while a
   non-empty value is invalid; the comma reads as a dot. (The existing
   `hintText: 'e.g. 7.5'`, `:~262`, shows only while the field is empty, so
   it cannot carry the warning; round 2 P2-1.) Mutant: the warn colour left
   off. The field has no `onChanged`
   today: the sheet adds one that rebuilds (`setState` on the sheet's own
   local state). The Save is a `WardButton` (`onPressed` nullable, drawn at
   0.45 opacity when null, `ward_button.dart:25-37`, `:84`). No test opens
   `_ManualSleepSheet` today; all its tests are new. Commit
   `fix(profile): the manual sleep sheet says why it will not save` (diagnose
   doc; regression test).

Not bugs (decided, by design, recorded so reviewers do not reopen them):
- The custom food sheet's clean fields save the STORED per-100 value, not
  their 1-decimal text (`_clean` / `_stored`, plan
  `docs/plans/custom-food-values.md`). Unchanged.
- The weight field of the custom food sheet rewrites the OTHER clean fields
  as it is typed (`_onWeightChanged`). Unchanged; those writes are
  programmatic and never pass through the formatter.
- The AI breakdown card saves an untouched prefilled value as itself (no
  change). The model values are ints (`nutrition_provider.dart:782-787`) and the
  fields are 0-decimal; pinned by a test (an untouched Save returns the same
  ints and keeps `unknown`). `statedByWholeNumber`
  (`logged_unknown_rules.dart:125-137`, `int.tryParse`) stays aligned: a
  0-decimal field can hold only digits. The SoT note on `_showEditItemSheet`
  ("digits only") is reworded to the shared formatter.
- The scan editor shows a zero from the AI as blank (`numStr`,
  `scan_meal_section.dart:788-796`) and its Atwater fallback fills a blank
  kcal (`:831`); both unchanged, outside input handling.
- The sleep sheet prefills the synced hours; an untouched Save logs them
  (intended: it confirms the synced value as a manual entry).

## Tests

- New `test/contracts/nutrition_number_fields_test.dart` (behavioural, one
  group per sheet): the focusing tap selects the prefilled text; a comma
  reads as a dot where decimals are allowed; a sign, `1e9`, `Infinity` and
  an over-long value are refused (text kept); Done on the last field.
- Bug regressions as listed in each bug above (in `test/contracts/`).
- Rewritten for the refuse-not-cut behaviour:
  - `test/widgets/saved_food_unknown_card_test.dart:125-130` (`' 5'` and
    `'-3'` are now refused, the old text kept; protein therefore stays blank
    and unknown, so the test's `_items(c).first.unknown, isEmpty` becomes
    `['protein']`, and its title "a space or a sign cannot be typed" is
    reworded to the refusal) and `:141-144` (every field
    carries a `NumberInputFormatter` instead of a
    `FilteringTextInputFormatter`).
- `custom_food_values_sheet_test.dart:273-274` passes unchanged (entering
  `3.71` over `3.7` is refused, the text stays `3.7`); only its comment
  changes.
- Kept green, same order: every `find.byType(TextField).at(i)` user
  (`saved_food_unknown_card_test.dart:85-130`,
  `custom_food_edit_sheet_test.dart:161`): one `TextField` per field, same
  order. Source pins read and unaffected:
  `food_card_name_single_line_test.dart:26`,
  `custom_food_unit_behavioral_test.dart:449`,
  `custom_food_lock_switch_reads_test.dart:49`,
  `nlog_repeat_adds_entry_behavioral_test.dart:676`,
  `unit3_web_ux_gates_test.dart:30`,
  `counter_increment_on_analyse_test.dart:246-262` (a 1600-char window of
  the scan sheet's `_save`, which 3b does not touch: keep every line shift
  outside that window).
- Kept green, finders checked: the custom food tests find fields by key
  (`custom_food_*`) and the name field by `find.byType(TextField).first`
  (still the name: `WardNumberInput` builds one `TextField`, after it);
  `edit_macros_unknown_test.dart` finds `Key('edit_macros_field_$f')`
  (the key is passed as `fieldKey`, so it stays on the `TextField`); `diet_plan_portion_sheet_test.dart` finds
  `ValueKey('diet_portion_grams')`.
- Implementation details settled here (round 3 nit 3): the portion
  sheet's name and macro line use opacity 0.45 (the `WardButton` disabled
  value) while invalid, and the sheet keeps a private `bool _edited` (set by
  the field's `onChanged`, cleared by the stepper, which writes a valid
  value). The scan editor's new tests reach `_ScanResultEditor` through a
  `scanMealProvider` override holding a `result` map. The sleep warning is
  read from the `InputDecorator`'s `decoration.helperStyle.color`.
- Mutations (rule 21), each applied once and counted: the portion `_m`
  updated out of range; Add left enabled out of range; the sleep Save left
  enabled at 0 and at 24.1; the custom food formatter back to the cutting
  regex; `parseNumberInput` replaced by `double.tryParse` in
  `editMacrosSavePlan`, in `typedFields` and in the scan getters; `enabled`
  not forwarded by `WardNumberInput`; `fieldKey` put on the wrapper; the
  portion button back to `hasCalories` alone.

## SoT and docs

- Registry cites to map through the `git diff -U0` hunks per file:
  `ai_breakdown_card.dart` 232-331 and 333-467; `custom_food_sheet.dart`
  148-158 and 847-924; `diet_plan_portion_sheet.dart` 14-200;
  `edit_macros_sheet.dart` 117-384, 38-83, 141-384; `scan_meal_section.dart`
  35-132. `biometric_sync_card.dart` has no cite.
  `logged_unknown_rules.dart` has no structured cite (only the concept
  `nutrition_logged_unknown`, `docs/sot_registry.yaml:964`, names it in
  prose; its "non-empty, parses, differs" description stays true). The portion cite ends at 200 of 225 lines, so it misses the
  Add button; it is widened to the class end (anchor-checked). Every cite is
  recomputed from `git diff -U0` per file after the last commit, never
  shifted by hand.
- `lib/shared/widgets/wardroom/CLAUDE.md`: the number-field row names
  `enabled` and `fieldKey`.
- `lib/features/nutrition/CLAUDE.md`: one line, the number fields are the
  shared field (limits table); `lib/features/profile/CLAUDE.md`: the sleep
  sheet.
- Four diagnose docs (above); closure ledger
  `docs/audit/number_field_3b.closure.yaml` (four findings, Gate 40).
- Plan-review record `docs/plan-reviews/number-field-3b.md` (the diff is
  `platform`, so the record and `bpass: accepted` are required).

## Device checks owed (founder)

Android and iPhone Safari: a comma-locale keypad in the custom food sheet and
the sleep sheet; the portion sheet with a value above 2000; edit macros on the
web with a hardware keyboard (letters refused).

## Round 1 folds (reviewer: context-blind Sonnet, 2026-12-14)

- P1-1 (`enabled` missing) and P1-2 (the key on the wrapper breaks seven test
  files): the shared field change above.
- P2-1 portion details, P2-2 the AI card pin and SoT note, P2-3 the named
  parsers, P2-4 scan details and `last:`, P2-5 the test inventory, P2-6 the
  SoT list: folded in the sections above.
- nit-1 (the weight field is looser than the rule, on purpose) and nit-2
  (programmatic rewrites fit 6.1): stated.
- All four bugs confirmed by the reviewer (scratch Dart runs for the regex and
  for `double.tryParse('Infinity').round()` throwing).

## Round 2 folds (reviewer: context-blind Sonnet, 2026-12-14)

- P2-1 the sleep warning needs a visible element: `helperText` range line.
- P2-2 the tier is `platform` (certain): stated, B-pass and record required.
- P2-3 the `saved_food_unknown_card_test` rewrite includes the `unknown`
  expectation and the title.
- Nits: real test paths; the disabled-field test shape; the portion `stdG`
  below 0.5 case; edit macros refuses decimals (deliberate); no structured
  `logged_unknown_rules` cite; no unfailable overflow test.
- Verified clean by round 2: every round 1 fold; the `enabled` / `fieldKey`
  change against the tap listener, Semantics and the 3a water caller; the
  parser change reaches only `editMacrosSavePlan` and `statedByWholeNumber`.

## Round 3 (reviewer: context-blind Sonnet, 2026-12-14): CONVERGED

No P0, P1 or P2. Nits folded: the garbled not-a-bug bullet split, the
`custom_food_values_sheet_test` listed once, the implementation details
settled, the record line unconditional, `counter_increment_on_analyse_test`
listed among the kept pins.
