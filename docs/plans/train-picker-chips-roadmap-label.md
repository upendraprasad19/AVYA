# Train: picker chips narrow a search, roadmap pill label

Status: CONVERGED. Review round 1 (2026-12-10) and round 2 (2026-12-10, 9 findings, plan
corrections only, all folded in below; no redesign).
Split out of `train-picker-roadmap-custom-exercise-delete.md` after round 1: the delete
unit drew most of the findings and is reworked on its own; this plan is the two small
UI changes. Founder decisions 2026-12-10: chips narrow search results with a hint line
for hidden matches; the Train pill reads "VIEW YOUR ROADMAP" for everyone.

Tier: **M** (more than 2 product files). Full gate loop, CI through
`land_pr.sh --ci-only`, plan review x2 (done). Blast radius: every product file is under
`lib/features/train/**` (feature tier): the shared rule lives in
`lib/features/train/services/picker_narrowing.dart`, NOT in
`lib/shared/repositories/picker_rows.dart` (account tier, `docs/blast_radius.yaml`),
because only the two Train sheets have chips (round 2 finding 6: the template builder
and the coach swap sheet have a search box and no chips). The coordinator confirms the
tier with `blast_radius_from_diff.dart` on the real diff; if it reads account, the
B-pass `/code-review` runs before the merge. No sync, schema or Edge Function change.
No APK.

Execution: subagent-driven, two Sonnet workers (A, B) in this one worktree on disjoint
files; workers run no git command that changes state; the coordinator commits.

## Ground truth (verified by the coordinator, worktree at `edfec6a2a`)

| Fact | Where |
|---|---|
| Swap sheet keeps three lists: `_matchingLibrary`, `_otherLibrary`, `_customExercises` | `lib/features/train/widgets/exercise_swap_sheet.dart:58-60` |
| Swap sheet: `_filtered(rows)` returns `_searched(rows)` when text is typed, so the chip is skipped | same file `:114-120` |
| Swap sheet: own exercises ignore the chip (`_filteredCustom`) | same file `:124-126` |
| Swap sheet: the chip is pre-selected to the outgoing exercise's category at open | same file `:75-85` |
| Swap sheet header while searching: `RESULTS · ALL CATEGORIES` (the only occurrence in lib/ and test/) | same file `:312-313` |
| Add sheet: ONE merged list; with no search the chip narrows every row, own exercises included; with a search the chip is skipped | `lib/features/train/screens/active_workout/exercise_picker_sheet.dart:52-81` |
| Category rule | `PickerRows.inCategory`, `lib/shared/repositories/picker_rows.dart:152` |
| Search key | `exerciseDuplicateKey` over `name` and `name_aliases` (both sheets) |
| Source-grep pins that must survive | `test/widgets/swap_sheet_custom_exercises_test.dart:45-60` (`getCustomExercises()`, `_filteredCustom`, `YOUR CUSTOM EXERCISES`) and `:87` (the literal `filtered.isEmpty && filteredCustom.isEmpty`, sheet `:376`) |
| No test pins "a typed search ignores the chip" | grep of `test/` (round 1) |
| Pill label | `lib/features/train/screens/train/screen.dart:393` |
| Pill label pinned three times | `test/contracts/train_screen_compact_layout_test.dart:46,56,60` |
| Pill label named in docs that are source-read | `lib/features/train/CLAUDE.md:111` |
| Roadmap screen past week 12 is already tested (weeks 13, 19, 48, holding) | `test/features/train/phase_roadmap_deployment_test.dart:114-160` |

## Unit A: chips narrow a search

One pure rule, used by both sheets, in `lib/features/train/services/picker_narrowing.dart`
(top-level function `narrowPickerRows`, rows typed `PickerRow`):

```dart
/// Rows of [rows] that match [query] (empty = all) and the [category] chip
/// ('All' = every category), and how many matched the query but not the chip.
({List<PickerRow> shown, int hiddenByChip}) narrowPickerRows(
  List<PickerRow> rows, {required String query, required String category})

/// True when [typed] is a search: its `exerciseDuplicateKey` is not empty.
bool isPickerSearch(String typed)
```

- The query match is today's rule moved here unchanged: `exerciseDuplicateKey(query)`
  contained in the key of `name` or of any `name_aliases` member.
- The chip match is `inCategory`; `'All'` (any case) matches every row.
- `hiddenByChip` is 0 when the query is empty (with no search the chip is a plain
  filter, as today, and no hint is shown).
- "Empty" means key-empty: a query of only spaces is NO search in both sheets (round 2
  finding 4: today the swap sheet treats " " as a search that lists everything and the
  add sheet does not; both now follow the add sheet). The swap sheet's header and its
  "searching" branches use `isPickerSearch(_searchQuery)`, never `_searchQuery.isNotEmpty`.

Swap sheet (`exercise_swap_sheet.dart`):

1. `matching` and `other` each come from `narrowPickerRows(list, query, chip)`. The hint count
   is the sum of their two `hiddenByChip`.
2. Own exercises keep ignoring the chip: `_filteredCustom` is unchanged and its rows are
   never in the hint count.
3. Header while searching: `RESULTS · <CHIP>`, and `RESULTS · ALL CATEGORIES` for `All`.
4. Hint line, only when the count is above 0, placed after the last list and before the
   empty-state text: `N MORE IN OTHER CATEGORIES · SHOW ALL` (mono, `textMute`, the
   `SHOW ALL` run in `accent`; one `GestureDetector`, key `picker-chip-hint`). A tap sets
   the chip to `All`.
5. The empty-state text shows only when nothing is shown AND the hint count is 0. The
   existing condition text `filtered.isEmpty && filteredCustom.isEmpty` stays verbatim
   (a test pins it) with `&& hiddenByChip == 0` appended.
6. Stated consequence: the chip is pre-selected to the outgoing exercise's category, so
   a search typed while swapping a Legs exercise first shows Legs matches, with the hint
   line one tap from the rest. This is the founder's chosen behaviour.

Add sheet (`exercise_picker_sheet.dart`):

1. `_applyFilter` becomes one `narrowPickerRows(_allExercises, query, chip)` call; `_filtered`
   and a new `_hiddenByChip` are set in the same `setState`.
2. Own exercises are in the merged list and are narrowed by the chip, as they already
   are today with no search. (Rule 2 of the swap sheet is swap-sheet-only.)
3. The same hint line and tap. `No exercises found` shows only when nothing is shown and
   the count is 0.

Taken names (already in the workout) are ordinary rows for this rule: counted, and
greyed when shown, exactly as today.

Tests:

- `test/features/train/picker_narrowing_test.dart` (pure; also a spaces-only query is no
  search): empty query + chip; query + All;
  query + chip with matches in two categories (shown and count); alias match; a row
  found through `picker_categories`; `hiddenByChip` is 0 with an empty query.
- `test/widgets/picker_chip_narrows_search_test.dart` (widget, both sheets): type a
  query matching a Legs row and a Pull row; with chip Legs only the Legs row shows and
  the hint reads `1 MORE IN OTHER CATEGORIES · SHOW ALL`; tapping it shows both (the
  mirror); swap sheet only: an own exercise that matches the query shows under any chip
  and is not counted; a taken row hidden by the chip is counted.
- Existing `test/widgets/swap_sheet_any_equipment_test.dart` and
  `swap_sheet_custom_exercises_test.dart` stay green unchanged.
- Mutation (rule 21): make `narrowPickerRows` ignore `category` when the query is non-empty (the
  old behaviour); confirm with `grep -c` that it applied; the new widget cases and the
  pure "query + chip" case must fail. Recorded in the PR description.

## Unit B: roadmap pill label

1. `screen.dart:393`: `VIEW THE 12-WEEK ROADMAP` becomes `VIEW YOUR ROADMAP`.
2. `train_screen_compact_layout_test.dart:46,56,60`: repoint the three literals (the
   exactly-one assertion stays an exactly-one assertion).
3. `lib/features/train/CLAUDE.md:111`: the sentence names the new label.
4. The two sibling labels follow (round 2 finding 2: the preview link sits outside the
   `if (!isPro)` block and a PRO user past week 12 reaches that screen from the roadmap;
   who can hold was not proven to be Phase I only):
   `preview_workout_screen.dart:254` `See the 12-week roadmap →` becomes
   `See your roadmap →`; `hold_roadmap_strip.dart:51` eyebrow `12-WEEK ROADMAP` becomes
   `YOUR ROADMAP`. The worker greps `test/` for both old literals and for widget finders
   of them and repoints every hit. Comments (`hold_roadmap_strip.dart:20`,
   `workout_schedule_read_service.dart:1692`) and old design docs under `docs/design/`,
   `docs/superpowers/`, `docs/plan-reviews/` are not edited.
5. No new roadmap-screen test: the past-week-12 rendering is already covered (table
   above).

## Close-out

Not a bug fix (a behaviour change by founder decision), so no diagnose doc and no
`closes-diagnose` trailer; commit prefix `feat(train):`. No SoT registry entry (no
writer/reader contract changes). Plan-review record under `docs/plan-reviews/` named by
`recordSlug()` of the branch. `lib/features/train/CLAUDE.md` gets the label sentence and
one pitfall row: "the two chip sheets' search and chip are one rule, `narrowPickerRows`;
the template builder and the coach swap sheet have no chips and keep their own search".
Nested CLAUDE.md edits are checked against Gate 44 by the gate loop.
