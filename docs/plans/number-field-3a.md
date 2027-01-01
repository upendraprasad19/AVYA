# One number field, no backspacing — unit 3a (founder 2026-12-14)

Status: plan v5, ALL THREE SLICES CONVERGED (3a-1 at round 5, nits folded). (review 4: 3a-0 and 3a-2 CONVERGED; 3a-1 1 P1 — the popup test fixtures carry no height, so deleting the `175` seed reddens six cases; P2s folded: the label fits on one line, the weight `KG` label warns, Stats weight range 30..300 as Edit Profile, Edit Profile body fat keeps Next to City, a shared decoration helper, the full `WardNumberInput` API). v4 (review 3 folded: 4 P1 — water stepper is 3900 not 3750; an unnamed red test in the photo check-in file; `70.0 suggested` cannot fit the 26 px tile, so the word moves to the label; the measurements test pins truncation; P2s — disabled SAVE styling, `last:` per field and `onEditingComplete` only when needed, dead `_weight`, recomp seed wording, empty water SAVE disabled, onboarding weight / height range at CONTINUE). v3 (review 2 folded: 3 P1 — imperial height is total inches, an edit of a prefilled value over the limits was blocked, missing red tests + the ghost-commit decision; P2s — the select rule leans on the SDK, the paste reduction is removed, SAVE is disabled instead of an added error line). v2 folded review 1 (3 P1, 10 P2/nit). Founder approved in chat
2026-12-14 ("go with your recommendations"): first-time body stats start
EMPTY (no made-up 75.0 / 175); a value from the user's own data stays but is
SELECTED on the first tap so typing replaces it; decimal keypad; Next
between fields; ONE shared number field for every screen; the water-target
typing bug fixed with it.
Task board: https://claude.ai/artifact/XyRQrAHEa9GVQVi9rg3qP3

## Slicing (v2, from review 1 finding 11)

Unit 3a ships as THREE sequential PRs from one worktree (`number-field`),
each through CI and a B-pass before the next starts; then 3b (nutrition)
and 3c (train / coach) get their own plans.
- **3a-0** the rules (`number_input.dart`), the `WardNumberInput` primitive,
  and the water-target bug (its regression test uses the primitive).
- **3a-1** the Home weight sheet (incl. the "7 kg" save bug below) and
  onboarding Stats.
- **3a-2** Edit Profile (height, weight, target, body fat) and the body
  measurements sheet.
This plan carries the decisions for all three; reviews 2+ cover the whole
document so 3a-1 / 3a-2 do not reopen settled questions.

Execution mode: inline; one worktree, THREE branches (the plan-review record
and `land_pr` are keyed per branch): `number-field` (3a-0), then
`number-field-1` and `number-field-2`, each cut from `main` after the
previous slice merges. A plan-review record per branch only if its diff
classifies at `account` or above (`blast_radius_from_diff.dart` on real
paths). Tier: M. Commits per slice:
- 3a-0: `feat(core): one number field that selects on the tap that focuses
  it`, `fix(home): the water target can be typed` (+ diagnose-doc,
  `closes-diagnose:`).
- 3a-1: `fix(home): the weight sheet never saves a weight outside 20-300
  kg` (+ diagnose-doc, regression test in `test/contracts/`), `feat(onboarding): body stats start empty`,
  `feat(home): the weight sheet selects your last weight`.
- 3a-2: `feat(profile): Edit Profile numbers use the shared field`.

## Research basis (founder report 2026-12-14)

NN/g and Baymard: never a plausible fake value in a field (anchoring, users
submit it unchanged); a label always visible, a hint only as a hint. Smart
defaults only from the user's own data, replaceable with one keystroke.
GOV.UK / UK Parliament design systems: a text field with a decimal keypad
for decimals (`inputmode=decimal`), not number-spinner semantics. Hevy: the
previous value is a ghost the user accepts. Select-all-on-focus has no
formal source; it is standard platform practice (said in the report).

## Writers / readers (file:line, measured 2026-12-14)

- Onboarding Stats `lib/features/onboarding/screens/stats_screen.dart`:
  `'75.0'` seeds :40 and :51, `'175'` :63, target from `seedTargetWeight`;
  `_StatField` :482-560 (stateless, no autofocus, no select); body fat
  tile `decimal:false` :241-250; BACK handler :326-352 (writes the raw
  field text, explicit null when blank, `seeded_for_goal`); `_onCalibrate`
  :410.
- Weight sheet `lib/features/home/widgets/weight_log_sheet.dart`: `_weight`
  default 70.0 :34; seed :88-110; controller :62; `_seedText` :63 (read by
  `_photoWeight` :78-84); `_increment` :118-125 (reads `_weight`); `_save`
  :127-138 (overwrites `_weight` only on a valid 20-300 parse, otherwise
  logs the stale `_weight`); field :235-266 inside `IntrinsicWidth` in a
  160 px `SizedBox`; `onChanged` :259-264 sets `_weight` from ANY parse.
  Reader: `WeightLogNotifier.logWeight` `home_provider.dart:903` — NO range
  check, so "7" + SAVE logs 7.0 kg today (pre-existing bug, fixed in 3a-1).
- Water target `lib/features/home/widgets/water_quick_sheet.dart`
  (`_EditWaterTargetSheet`): `_selectedMl` init :303; steppers
  `_increment`/`_decrement`/`_setMl` :313-332; `_onTextChanged` :334-349
  clamps EVERY keystroke into 2500..4000 and rewrites the text (typing "3"
  shows "2500") — the BUG; `atFloor`/`atCeiling` :353-354; field :410-416
  `TextInputType.number`; header already prints `2.5 – 4.0 L range`.
  Constants `water_target_service.dart:23,27`.
- Edit Profile `lib/features/profile/screens/edit_profile_screen.dart`:
  shared `_buildTextField` :777 (also name, phone, email — NOT changed);
  numeric call sites height :614, weight :624, target :634; body fat
  :1745 (no length limit); today's formatters: numeric `digitsOnly` + 3
  chars, decimal `[\d.]` + 5 chars; stored-kg rule compares the TEXT with
  `_initialWeightText` / `_initialTargetText` (`resolveFieldKg`).
- Body measurements `lib/features/profile/widgets/body_measurements_sheet.dart:380`:
  empty with last value as helper text, Next/Done set, `Semantics(label,
  textField)` wrapper.

## The rules (3a-0)

### `lib/core/utils/number_input.dart`

- `NumberInputFormatter({required int maxIntDigits, required int
  maxDecimals})`, a `TextInputFormatter`:
  - formatters never run on text set by code, so a prefilled value (e.g. a
    stored `72.55`) is never rewritten;
  - **limits never stricter than the old value (review 2 P1-B):** an edit is
    judged against `I' = max(I, int digits of the OLD value)` and `D' =
    max(D, decimals of the OLD value)`, so editing `72.55` to `62.55` is
    accepted while a NEW third decimal is not;
  - turns every `,` into `.` (length-preserving, so selection and
    composing range are kept as given);
  - accepts the new value when it matches `^\d{0,I'}(\.\d{0,D'})?$`
    (`D' == 0` means no separator at all) — so `""`, `"."`, `"72."`,
    `".5"` are all accepted while typing;
  - otherwise rejects the edit (returns the old value, selection and
    composing as they were). No paste reduction (review 2 P2-2: insertion
    position, thousands separators and signs made it ambiguous): a paste
    that is not a clean number after comma → dot is rejected like a typed
    character (`"72,5"` → `"72.5"` accepted; `"72,5 kg"`, `"-72"`,
    `"1,234.5"` rejected);
  - never clamps into a range.
- `double? parseNumberInput(String text)`: trim, `,` → `.`, then `"."`
  and `""` → null, `".5"` → 0.5, `"72."` → 72.0, anything else through
  `double.tryParse`; non-finite → null.

### `lib/shared/widgets/wardroom/ward_number_input.dart` — `WardNumberInput`

A stateful wrapper around one `TextField`; every visual is passed in
(`style`, `decoration`, `textAlign`, `semanticsLabel`), the behaviour is
fixed.
- `keyboardType: TextInputType.numberWithOptions(decimal: maxDecimals > 0)`
  (so imperial height, 1 decimal, gets a decimal pad); formatters
  `[NumberInputFormatter(...), ...extraFormatters]`.
- `textInputAction`: `next` by default, `done` when `last: true`. The
  wrapper passes `onEditingComplete` to the `TextField` ONLY when `last` is
  set or the caller gave one (a set `onEditingComplete` suppresses the
  SDK's own Next / nextFocus, `editable_text.dart:3752-3790`); with `last`
  it calls the caller's callback, then unfocuses. Every single-field or
  final field in 3a passes `last: true` (weight sheet, water, Edit Profile
  target, Stats body fat, the last measurement). Edit Profile body fat is
  NOT last (the City field follows it, :703-708), so it keeps Next.
- **Select rule (v3; review 2 P2-1 measured the SDK, Flutter 3.41.4):**
  - Tap: a `Listener` around the field records, on EVERY pointer-down,
    `_focusedAtDown = focusNode.hasFocus` (overwritten by the next
    pointer-down; no lifetime). Ancestor `Listener`s see the down before any
    recognizer acts. On touch, focus is requested at tap-UP and applied in a
    microtask, so it is still false at the down; on mouse/web it is gained at
    tap-down, AFTER the Listener ran — both cases read "not focused" for the
    focusing tap. `onTap` (`onUserTap`, after the tap's own caret placement,
    precedent `set_input_row.dart:241-247`) selects all when
    `!_focusedAtDown`. A tap in a focused field places the caret; long-press
    and double-tap never call `onTap` and behave as Flutter does (a
    long-press on an UNFOCUSED field gets no select-all: accepted).
  - Next and programmatic `requestFocus`: the SDK's own
    `TextField.selectAllOnFocus: true` (it fires on non-internal focus
    changes only; `editable_text.dart:2107-2118`, :4782).
  - Autofocus (flagged internal by the SDK, so the above does not fire):
    when `autofocus` is set, one post-frame select-all after the first
    focus gain, then never again.
  - No `_pointerDown` flag (v2 had one; it was dead on touch).
  - The text is never changed by any of this (pinned: the stored-kg rule
    compares text). The same `FocusNode` object is passed through as
    `TextField.focusNode` (tests compare its identity).
  - Opt-out param named `selectOnFocusAndTap` (default true; no caller in
    3a) so it does not clash with the SDK's `selectAllOnFocus`.
- API (review 4 P2-6): `controller` (required), `focusNode`, `autofocus`,
  `maxIntDigits`, `maxDecimals`, `last`, `onChanged`, `onEditingComplete`,
  `extraFormatters`, `style`, `decoration`, `textAlign`, `semanticsLabel`,
  `selectOnFocusAndTap`.
- Owns a `FocusNode` when none is given; disposes only its own.
- Accessibility: wraps in `Semantics(label: semanticsLabel, textField:
  true)` when a label is given (Stats tiles and the weight sheet show the
  label as a separate `Text`). The label must be constant for the widget's
  life (the wrapper may never come and go: tests compare state and focus
  node identity across rebuilds, `weight_sheet_photo_check_in_test.dart:259-317`,
  `weight_sheet_measurements_link_test.dart:333-360`).
- Barrel export; the Wardroom CLAUDE.md table header is corrected to the
  REAL export count (the barrel has 34 `export` lines today, the doc says
  36; the doc gets the recounted number + 1, no blind bump). Before the
  edit: `grep -rn "exports)\|export lines" test/ scripts/` for a pin and
  run `check_context_artifact_budget.dart` after.

### The water target bug (3a-0)

- The field becomes `WardNumberInput(maxIntDigits: 4, maxDecimals: 0,
  last: true)`; `_onTextChanged` is deleted; typing is never rewritten.
- One pure helper on the sheet's state, `int? _typedMl()` =
  `parseNumberInput(text)?.round()`.
- `_selectedMl` follows the typed value only when it is inside
  2500..4000; below or above (or empty) `_selectedMl` keeps its last
  in-range value and the existing header line `2.5 – 4.0 L range` turns
  the warn colour (no new line, no added height).
- Steppers start from the clamped typed value when there is one
  (`(_typedMl() ?? _selectedMl).clamp(...)`, step 100 at :297), so `-`
  after typing "9999" gives 3900 (4000 - 100), not a stale neighbour;
  `atFloor` / `atCeiling` use the same base, so after "9999" `+` is
  disabled.
- SAVE (v3, consistent with the weight sheet): DISABLED while the field is
  empty or its value is outside 2500..4000 (the warn-coloured range header
  says why; an empty field would otherwise save an invisible stepper value,
  review 3 P2-6). No clamp on blur (removed: nothing rewrites what was typed). The
  snackbar text is unchanged.

## 3a-1: weight sheet

- The field becomes `WardNumberInput(maxIntDigits: 3, maxDecimals: 1)`,
  autofocus kept: the seeded last weight is SELECTED when the sheet opens,
  so one keystroke replaces it.
- No weigh-in and no profile weight: the field starts EMPTY, hint `—`
  (the `KG` label beside it already names the unit; review 1 P2 8). The
  `_seedText` stays the initial text (`''` here), so `_photoWeight` keeps
  its meaning. The `70.0` placeholder is gone: the `_weight` field is
  DELETED (review 3 P2-3: unused after the steppers read the text; an
  unused field is an analyzer warning that aborts the push); the steppers'
  fallback 70.0 is a local constant.
- **Save rule (review 1 P1 1; v3 review 2 P2-3):** SAVE is DISABLED while
  `parseNumberInput(text)` is null or outside 20..300 (no added line, so
  no layout height change for the overflow matrix in
  `weight_sheet_measurements_link_test.dart`); `_save` re-checks and logs
  nothing for such a value. `onChanged` no longer writes `_weight` (it only
  rebuilds for the button state). Disabled styling (review 3 P2-1): the
  `ElevatedButton` (kept: tests find it by type) gets
  `disabledBackgroundColor: AppColors.line2` and the label colour follows
  the enabled state (black on gold enabled, `AppColors.textMute` disabled)
  instead of the hard-coded `Colors.black`. The reason is shown without
  added height (review 4 P2-2): while the typed value is out of range the
  `KG` label beside the field turns the warn colour. This fixes the
  pre-existing bug where "7" + SAVE logged 7.0 kg (diagnose-doc; the
  notifier's `logWeight` gets no range check: the coach path validates its
  own input, `conversational_log_handler.dart:124`, re-read during build).
- **Steppers (review 1 P1 2):** base = `parseNumberInput(text)` when it
  parses, else `_lastWeight`, else 70.0; result clamped to 20..300 and
  written to the field. A stepper tap on an empty-seeded field makes the
  text differ from the seed, so `_photoWeight` stores it with a photo — the
  intended meaning: the user chose that number by tapping.
- The field passes `last: true` (Done on the keypad, no Next arrow).
- `IntrinsicWidth` + empty field: no forced min width (v3: `000.0` in the
  display font would overflow the 160 px box at large text scale). A
  widget test measures the empty field's width; if it collapses below the
  hint `—`'s width, the min width is that hint's width only.

## 3a-1: onboarding Stats

- Weight and height start EMPTY with no route extra (the `'75.0'` /
  `'175'` literals deleted); a value that came back in the extras (BACK
  then forward) is the user's own and shows as text.
- Formatter limits: weight 3.1, target 3.1, height 3.0, body fat 2.0
  (unchanged: an int today).
- Hints: weight and height `—`; body fat `—` (as today).
- **Target ghost** (review 1 P2 4):
  - The field's text is the user's target ONLY: a same-goal stored
    target from the extras (`seeded_for_goal == goal`, or no
    `seeded_for_goal` and a typed value) shows as text; a stale other-goal
    target is dropped (shown empty).
  - While the target text is empty, its hint is the suggestion from the
    CURRENT weight text: `seedTargetWeight(goal, parseNumberInput(weight))`
    shown as the number only (`70.0`, ghost colour, the tile's 26 px hint
    style), and the tile's LABEL reads `TARGET · SUGGESTED` instead of
    `TARGET` (review 3 P1-3: `70.0 suggested` at 26 px cannot fit a
    ~105 dp field at 360 dp). The label is ONE line (`maxLines: 1` inside a
    `FittedBox(scaleDown)`, review 4 P2-1: at 8 px mono with spacing 2 it is
    ~122 dp against a ~111 dp tile at 320 dp and would otherwise wrap and
    make the TARGET tile taller than WEIGHT). A listener on the weight controller rebuilds
    the hint and the label as weight is typed; no weight → hint `—`, label
    `TARGET`. Widget test at 320 dp and text scale 1.3: no overflow, the
    label found whole, and the TARGET and WEIGHT tiles of equal height.
  - Suppressed at the clamp edges: when the suggestion fails
    `validateTargetWeight(goal, weight, suggestion)` (e.g. weight 40 on
    Cut) there is no ghost (hint `—`) and an empty target at CONTINUE gets
    today's popup about a MISSING target, never a number the user did not
    type.
  - **Decision kept (review 2 P1-C asked):** CONTINUE with an empty target
    and a shown ghost uses the ghost value — the founder-approved direction
    (2026-12-14: "leave it empty and the suggestion is used", on the task
    board) and today's behaviour (the field is prefilled and accepted).
    Against anchoring the hint reads as a suggestion, not a value: ghost
    colour plus the `TARGET · SUGGESTED` label. `seeded_for_goal` written as
    today. BACK never writes the ghost: BACK with an empty target writes
    `target_weight_kg: null` as today (the BACK expression pinned by
    `flow_integrity_test.dart` OB-2 is not changed).
  - Goals with no validation rule (`recomp` / `strength` legacy extras,
    unknown; the validated goals are `lose_fat`, `build_muscle`,
    `general_fitness`): `validateTargetWeight` always passes, so the ghost
    always shows and an empty target becomes the suggestion:
    `seedTargetWeight` gives weight - 2.0 for `recomp` and the weight for
    `strength` / unknown (`target_weight_check.dart:347-361`) — the SAME
    value today's prefilled field commits. Tested for `recomp`.
  - After CONTINUE, a committed ghost is in the extras as
    `target_weight_kg`, so Details → BACK shows it as text: it IS the
    user's accepted target now (accepted, tested).
- Focus: the four tiles go through `WardNumberInput` in the order weight →
  target → height → body fat (Next; Done on body fat). NO autofocus on
  open (review 1 P2 4: the keyboard would cover the activity pills and
  CTA); the first tap selects.
- `_onCalibrate` uses `parseNumberInput`; empty weight / height keep
  today's snackbar. NEW range check (review 3 P2-9: with the seeds gone a
  half-typed `7` or `17` is likelier): weight outside 30..300 kg or height
  outside 100..250 cm (Edit Profile's own ranges, `edit_profile_screen.dart`
  :2034 height, :2051 weight; review 4 P2-3) shows a snackbar in the same
  style (`Enter a weight between 30 and 300 kg` / `Enter a height between
  100 and 250 cm`) and does not continue.

## 3a-2: Edit Profile and body measurements

- Edit Profile: `_buildTextField`'s decoration is extracted into
  `_fieldDecoration(label, ...)` (review 4 P2-5) so the four number call
  sites and the shared builder use one decoration (the `labelText` stays:
  tests find the fields with `widgetWithText(TextField, label)`).
- Edit Profile: ONLY the call sites change (height :614, weight :624,
  target :634, body fat :1745) to `WardNumberInput`; `_buildTextField`
  stays for name / phone / email. Limits: metric height 3.0, imperial
  height 3.1 (TOTAL inches, prefilled `(cm / 2.54).toStringAsFixed(1)` at
  :298-299, label 'Height (in)', review 2 P1-A), weight 3.1, target 3.1, body fat
  2.1. A prefilled value outside the limits (e.g. a stored `72.55`) is
  never rewritten (formatters run only on edits) and an edit is judged by
  the old-value limits (`I'`, `D'`). Comma → dot happens only on typed text, so an
  untouched prefilled value equals `_initialWeightText` and the stored-kg
  rule holds (pinned).
- Body measurements: `WardNumberInput` (today's digit limits), keeps its
  `Semantics` wrapper, helper text and Next/Done. BEHAVIOUR CHANGE (review
  3 P1-4, written as one): today's formatter TRUNCATES (`1234.56` →
  `1234`, `82.37` → `82.3`); the shared formatter REJECTS (the field keeps
  its old text). Typing is the same key by key; only a paste of an
  over-long number is now refused instead of cut. Accepted: a cut value is
  a different number the user did not enter.

## Not changed in 3a

Units, ranges and validation messages (SAVE is disabled instead of a new
message); the measurement helper text; every 3b / 3c field.

## Tests (per slice; each new protection mutated, rule 21)

3a-0:
- `test/core/number_input_test.dart`: formatter table (digits, one dot,
  comma → dot with selection kept, second separator rejected, int /
  decimal limits, `"."`, `"72."`, `".5"`, paste `"72,5"` accepted as
  `"72.5"`, paste `"72,5 kg"` / `"-72"` / `"1,234.5"` rejected, D = 0
  rejects `.`, old `72.55` edited to `62.55` accepted, `72.55` → `72.555`
  rejected, imperial `68.9` → `69.9` accepted); `parseNumberInput` table.
  (`tester.enterText` replaces the whole value, which the formatter judges
  like any edit.)
- `test/widgets/wardroom/ward_number_input_test.dart`: the focusing tap
  selects all; a second tap places the caret; autofocus selects all; then
  a tap places the caret (not re-select); type then tap: caret; long-press
  then tap in a focused field: caret; blur and re-tap: selects all; Next
  moves focus and selects the next field (SDK `selectAllOnFocus`); a
  programmatic `requestFocus` selects; autofocus selects once and a later
  refocus by Next still selects; text never changed by
  focus/tap; keyboard type per decimals; Semantics label present.
- `test/contracts/water_target_typing_test.dart` (the bug's regression,
  driven through the public door: `WaterQuickSheet` → its edit-target
  entry; there is NO existing widget test of this sheet, so the test sets
  up Hive, overrides `waterIntakeProvider` / `waterTargetProvider` and taps
  the target door, `_openEditTarget` :112): typing `3`, `30`, `300`,
  `3000` shows exactly that text; SAVE stores 3000; `9999` shows `9999`,
  the header in warn colour, SAVE disabled, `+` disabled; `-` after `9999`
  shows 3900 and SAVE stores 3900; empty → SAVE disabled. The sheet's code
  uses `WaterTargetService.floorMl` / `ceilingMl`, never a `3000` literal
  (`water_target_writer_to_reader_test.dart:91-100` greps for one). Re-read
  `docs/sot_registry.yaml` water-target concept and
  `water_target_writer_to_reader_test.dart` (writer unchanged: the service
  still clamps).
- Formatter detail (review 3 P2-8): for an old value that does not match
  the pattern, `I'` / `D'` count the digits before / after its FIRST `.`.
  Accepted nit: after deleting a digit from a prefilled `72.55` the limit
  follows the shorter text, so the second `5` cannot be retyped.
- Mutations: select on every tap; no select on autofocus;
  `selectAllOnFocus` false (Next no longer selects); comma conversion
  removed; old-value limits removed (`I'`=`I`); the per-keystroke clamp
  restored; stepper base back to `_selectedMl`; SAVE enabled out of range.

3a-1:
- `test/contracts/weight_sheet_save_range_test.dart` (the bug's
  regression): `7` → SAVE disabled and the `KG` label in the warn colour;
  `_save` called through `tester.state` (the button cannot be tapped)
  logs nothing;
  empty → disabled; `72.5` → logs 72.5.
- `test/home/weight_sheet_select_all_test.dart`: the seeded last weight
  is selected on open; typing `7` gives `7`; no history → empty field
  (measured width) and SAVE disabled with the off-gold style; steppers on empty start from 70.0; type 72.5, clear,
  `+` → 70.1 (no stale value).
- `test/home/weight_sheet_target_snackbar_test.dart:118` `saveWith` opens
  with no history and taps SAVE: it now types the weight first (every
  `saveWith` case).
- `weight_sheet_photo_check_in_test.dart:258-273` ("SAVE stays usable
  while the photo uploads", opens with NO history and asserts SAVE
  enabled): seeds a weigh-in first (review 3 P1-2).
- `weight_sheet_photo_check_in_test.dart:342-346` rewritten ("no weight
  history, field untouched": the field is EMPTY, weight null); the rest of
  that file and `weight_sheet_measurements_link_test.dart` re-read for
  any read of `70.0`.
- `test/onboarding/stats_screen_empty_fields_test.dart`: fresh Stats has
  no `75.0` / `175`; the target hint and the `TARGET · SUGGESTED` label
  follow the typed weight (320 dp, scale 1.3, no overflow, equal tile
  heights); weight `7` or height `17` at CONTINUE gives the range snackbar;
  Next moves weight → target → height → body fat (reading order asserted); `recomp` with an empty
  target continues with weight - 2.0; CONTINUE
  with an empty target passes the shown ghost; BACK with an empty target
  writes null; weight 40 on Cut shows no ghost and CONTINUE gives the
  missing-target popup; BACK-extras show the user's values.
- `stats_target_weight_popup_test.dart`: its `build()` helper adds
  `'height_cm': 175.0` to every fixture (review 4 P1-1: with the `175`
  seed gone, the six CONTINUE cases at :55-159 would stop at the "Check
  weight and height" snackbar before the target check); a NEW case: an
  empty height at CONTINUE gives that snackbar (the helper merges
  `{'height_cm': 175.0, ...initial}` so a fixture's own value wins; the
  new case passes `'height_cm': null`). Round 5 nits: the label's
  `FittedBox` aligns `centerLeft`; the weight sheet's 20 kg floor vs
  Stats' 30 kg is deliberate (sheet range unchanged, Stats follows Edit
  Profile) and says so in the 3a-1 diagnose-doc.
- `stats_target_weight_popup_test.dart:188,207` rewritten: after a blank
  BACK the re-opened target is EMPTY with hint `70.0` and the label
  `TARGET · SUGGESTED` (was text `70.0`); its "a blank target is rejected for a Cut" case is rewritten to
  the ghost rule (a blank target with a ghost continues with it; a blank
  target with NO ghost, weight 40 on Cut, gets 'Enter your target weight
  to continue.'); the popup's focus-return case keeps `hasFocus` (same
  node passed through). `stats_screen_activity_pills_test.dart` and
  `flow_integrity_test.dart` checked for a no-extras Stats reading `75.0`
  / `175`.
- Mutations: `'75.0'` seed restored; ghost not applied at CONTINUE;
  ghost written at BACK; range check removed from `_save` and the button;
  stepper base back to `_weight`.

3a-2:
- `edit_profile_goal_target_test.dart`, `edit_profile_target_impact_test.dart`
  and the stored-kg tests green (their `enterText` values checked against
  the limits); new cases: the focusing tap selects the weight text; an
  untouched prefilled `72.55` saves the stored kg unchanged; an imperial
  prefilled height `68.9` edits to `69.9`.
- `body_measurements_sheet_test.dart:540-552` REWRITTEN for the
  behaviour change (`1234.56` / `82.37` / `abc` entered into an empty field
  leave it empty; typed key by key, `82.3` is accepted and the next `7`
  rejected); its Semantics cases kept.

Device checks owed (founder): Android weight sheet (selection handles with
the keyboard up, caret on the second tap); mobile Safari (autofocus select,
tap select); comma-locale decimal pad; paste into a field; keyboard
dismissed with focus kept, then a tap (nothing selected: accepted).

## Docs

3a-0: Wardroom CLAUDE.md table (recounted), `docs/naming_conventions.md`
(`WardNumberInput`, "ghost suggestion"), water diagnose-doc,
`lib/features/home/CLAUDE.md` water line. 3a-1: weight diagnose-doc,
`lib/features/onboarding/CLAUDE.md` Stats fields, home CLAUDE.md weight
sheet line, SoT ranges recomputed from anchors for every diffed file.
3a-2: `lib/features/profile/CLAUDE.md`.
