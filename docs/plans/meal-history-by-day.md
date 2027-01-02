# Meals by day Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

Version 3 (2026-12-24): review 1 (0 P0, 4 P1, 11 P2) and review 2 (0 P0, 3 P1, 7 P2; "converged after these corrections"), one context-blind seat each, are folded in.

**Goal:** From TODAY'S MEALS the user goes back day by day or by calendar, opens a past meal, and logs it again today with one tap.

**Architecture:** Only the meals section follows the chosen day; everything else on the Nutrition screen stays on today. The past day is derived from the stored `nlog_*` rows by one pure builder, read through the repository, with the History screen's own day and target rules. LOG AGAIN is one new writer method that copies stored rows into today in one `putAll`.

**Tech Stack:** Flutter, Riverpod, Hive. No migration, no Edge Function, no new dependency.

**Spec:** `docs/superpowers/specs/2026-12-24-meal-history-by-day-design.md`

**Branch:** `meal-history-by-day`, worktree `.claude/worktrees/meal-history-by-day`. **Execution mode:** inline, one session. **Tier:** M, blast radius `account` (`nutrition_write_service.dart`, `nutrition_write_source.dart`, `nutrition_read_service.dart`): two plan reviews, `docs/plan-reviews/meal-history-by-day.md`, code review before the merge.

## Global Constraints

- Hive first. Widgets never touch Hive or Supabase: repository and providers only (rules 1, 4).
- Riverpod for shared state; `AppTypography` and `AppColors` only; dark only; imports relative inside the feature (rules 2, 10, 11, 12, 15).
- IST date keys everywhere: `istTodayStr()`, `parseDayKey`, `dayKeyOf`. Never `DateTime.parse` of a day key, never a device-local date.
- A past day is view only: no path from it reaches `editLog`, `deleteLog`, `moveMealLog` or `moveMealItem`.
- No status colour on a past day: no `AppColors.bad`, `warn` or `ok` in the new files.
- Every SnackBar with an action says `persist: false` (gate `check_snackbar_action_persist.dart`).
- **The registry gates run on every commit.** A commit that moves or shortens cited code updates the `line_range` rows of `docs/sot_registry.yaml` in the same commit. New methods go at the END of `NutritionWriteService` and `NutritionRepository`. A new import or enum case still shifts the lines below it: after every edit run `dart run scripts/check_sot_registry_parity.dart`. Known: the one-line row of `onStateChanged` (`docs/sot_registry.yaml:12063`) moves with Task 4.
- Every new test is mutated once; the PR says what was changed and how many tests went red (rule 21).
- `nutrition_screen.dart` (1,068 lines, on the Gate 43 allow-list) must end no longer than it is now.
- Copy, exact: `TODAY'S MEALS`, `YESTERDAY'S MEALS`, `MEALS · TUE 22 DEC`, `Nothing logged`, `Nothing logged on this day.`, `+ LOG AGAIN TODAY`, `BACK TO TODAY`, `Added to today's dinner` (breakfast / lunch / dinner / snacks), `UNDO`, `Could not add this meal. Please try again.`, `The saved total differs from the foods above.`

## Review Focus

1. A past row with no `items[]`, or with malformed items: the meal still shows, by name and stored total, and nothing throws.
2. Midnight while a past day is open: YESTERDAY'S MEALS becomes the dated title, the day itself does not change.
3. Sign-out or account switch while a past day is open: no read of another account's box; the next account starts on today.
4. A slot with several entries, one of them hand-edited: LOG AGAIN adds exactly the stored totals, all entries or none.
5. A narrow phone (320 dp) with large text: the full date, the day line, the food rows and the calendar can be read, none is cut.

---

### Task 1: The rows of one IST day, by key

**Files:** Modify `lib/core/services/nutrition_read_service.dart` (`loggedRowsForDate`). Test: `test/contracts/nutrition_read_service_behavioral_test.dart`.

**Interfaces:** Produces `List<Map<String, dynamic>> loggedRowsForDayKey(String dayKey)` on `NutritionReadService`; `loggedRowsForDate(DateTime d)` becomes `loggedRowsForDayKey(istDateStr(d))`. The one box loop moves into the new method, so the count of whole-box loops (11, `nutrition_slot_store_readers_test.dart`) stays.

- [ ] Failing test: rows dated `2026-12-23`, one with no `meal_type`, one saved meal, one of `2026-12-22`: `loggedRowsForDayKey('2026-12-23')` returns the two counted rows, and its summed `total_calories` equals `totalMacrosForDate` for an instant of that IST day.
- [ ] Implement; run the file, `coach_snapshot_numbers_behavioral_test.dart` and `nutrition_slot_store_readers_test.dart`. Commit.

Why not `mealsForDay`: it drops a row without a `meal_type`, which today's card shows under snacks and the day total counts.

### Task 2: What a past day shows (pure)

**Files:** Create `lib/features/nutrition/services/past_meals.dart`. Test: `test/features/nutrition/past_meals_test.dart`.

**Interfaces (produces):**

```dart
class PastFood { final String name; final String? amount; final int? protein; final int kcal; } // protein null = unknown
class PastSlot {
  final String slot;                 // breakfast | lunch | dinner | snack, by mealCardSlotOf
  final List<PastFood> foods;        // every entry of the slot, in created_at order
  final int kcal, protein;           // stored totals, summed, rounded once
  final DateTime? firstLoggedAt;     // earliest created_at
  final bool totalDiffers;           // |stored kcal - UNROUNDED sum of kcalWithFallback| > number of entries
  final List<String> relogKeys;      // row['id'] ?? row['log_key'] of EVERY entry; empty when any entry
                                     // has no key or is not relogable (canRelog): then no LOG AGAIN
}
class PastDay {
  final String dayKey; final List<PastSlot> slots; // always four, fixed order
  final int kcal, protein; final int? targetKcal, targetProtein; // both null = no comparison
  bool get isEmpty;
}
PastDay buildPastDay({required String dayKey, required String todayKey,
    required List<Map<String, dynamic>> rows, required DayTarget? target});
typedef MealDays = ({String? firstDay, Set<String> logged});
MealDays mealDaysOf(List<Object?> rows, String todayKey, {required int maxDays});
String? foodAmountText(double quantityG); // null when <= 0 or exactly 100, else '150 g'
String mealsDayTitle(String dayKey, String todayKey);
```

Rules:
- The day's status comes from `buildNutritionDays(rows, const {}, fromDay: d, toDay: d)` and `dayStatusOf`; slots come from `mealCardSlotOf`. Neither `mealRowSlot`, `mealSlots` nor `['meal_type'] is` appears in the file: `athlete_state_registry_test.dart` allows them only in their homes.
- A target counts only when it is not null, not `assumed`, and the day is neither `partial` nor `notLogged`.
- A food's kcal is `kcalWithFallback.round()`: a food stored with 0 kcal counts by its macros, as in the stored total.
- `canRelog(row)` (in `nutrition_write_source.dart`, used here and by `relogMeals`): `items` is a non-empty list and EVERY member is a Map that `FoodItem.fromMap` reads. One bad food makes the whole slot not relogable; the good foods still show.
- An entry without a readable food becomes one `PastFood` with `deriveMealDisplayName` and the stored totals, and counts with its stored total in `totalDiffers` (so the line never appears because of it). The line is about calories only.
- `protein` is null when the item's `unknown` holds `protein`.
- `mealDaysOf`: the first day is `firstMealDay`, never more than `maxDays` back; the logged days are those `buildNutritionDays` calls `logged`, up to today.

- [ ] Failing tests: the four slots and their order; two entries in one slot in time order; a hand-edited total shown as stored with `totalDiffers`; `foodAmountText(100) == null`, `(0) == null`, `(150) == '150 g'`; unknown protein null; a row without items (shown, no line, `relogKeys` empty for the whole slot); one good food beside an item that is not a Map, and beside one whose `calories` is a String (the good food shows, the bad one does not, nothing throws, `relogKeys` empty); four foods of 100.5 kcal stored as 402 (no line); a food with 0 kcal and macros (its fallback calories, no line); the target shown for 1,715 kcal, hidden at 270 of 2,000 kcal, hidden when `assumed`, hidden when null; the four titles, including the first of January; a row dated 1970 does not start the calendar there; a future-dated row is no day, also when it is the only one.
- [ ] Implement, run with `athlete_state_registry_test.dart`, commit.

### Task 3: Days with meals, the chosen day, one past day

**Files:** Modify `lib/features/nutrition/repositories/nutrition_repository.dart` (at its end). Create `lib/features/nutrition/providers/meals_by_day_provider.dart`. Modify `test/contracts/signed_out_provider_rebuild_behavioral_test.dart` (`_kTokenWatchSites` gets the new file, `_cases()` gets the two box readers). Test: `test/features/nutrition/meals_by_day_provider_test.dart`.

**Interfaces (produces):**

```dart
({List<Object?> rows, List<TargetEntry> targets}) mealHistoryInputs(); // repository: values.toList(), as loadHistoryInputs reads them
List<Map<String, dynamic>> loggedRowsForDay(String dayKey);            // repository: loggedRowsForDayKey
final mealDaysProvider = Provider<MealDays>(...);
final pastDayProvider = Provider.autoDispose.family<PastDay, String>(...);
final mealsViewDayProvider = NotifierProvider<MealsViewDayNotifier, String?>(...); // null = today
class MealsViewDayNotifier { void show(String dayKey); void today(); void step(int days); }
```

The providers call `dayTargetFor` and `kHistoryMaxDays` where they are (`nutrition_history_provider.dart`); nothing moves. `show` clamps to `[firstDay, today]` and stores null for today. All three watch `authUserIdTokenProvider` and serve empty / null for `'<anon>'`; the two readers also watch `restoreCompletedTickProvider` and `dailyNutritionProvider`, and `pastDayProvider` `macroTargetsProvider`.

- [ ] Failing tests: step back stops at the first day and never passes today; `show` of an invalid key changes nothing; the token turning `<anon>` resets the day to null and empties the readers; a meal logged for the shown day refreshes `pastDayProvider`.
- [ ] Implement, run with the two contract files named above, commit.

### Task 4: Log a past meal again, and take it back

**Files:** Modify `lib/core/services/nutrition_write_source.dart` (enum value `mealRelog`; `FoodItem relogItem(FoodItem)` moves here from `search_mode_body.dart`, which re-exports it; it loses `@visibleForTesting`, since two libraries now call it, and a warning would stop the push; `bool canRelog(Map)`), `lib/core/services/nutrition_write_service.dart` (at the end; plus the `mealRelog` case, no counter, in `_counterFeatureForSource`), `test/nutrition_write_service/logMeal_increments_counter_per_source_test.dart`, `test/sync/nutrition_slot_harness.dart`, and the rows of `docs/sot_registry.yaml` for `relogItem` and `search_mode_body.dart` (`:738-739`, `:1044-1046`) and `onStateChanged` (`:12063`). Test: `test/contracts/meal_relog_writer_to_reader_test.dart`.

**Interfaces (produces):**

```dart
static Map<String, Map<String, dynamic>> relogRows({ // pure; the writer and the sync harness both call it
  required List<Map<String, dynamic>> sources, required String todayKey, required String nowIso,
  required String Function() newEntryId, required bool Function(String key) taken});
class RelogReceipt { final Set<String> entryIds; final DateTime at; }
Future<({WriteResult result, RelogReceipt? receipt})> relogMeals({required List<String> logKeys});
Future<int> undoRelog(RelogReceipt receipt); // rows removed
@visibleForTesting static void Function()? debugAfterRelogWriteForTests; // called right after putAll / deleteAll
```

`relogRows`, per source row: the same keys `logMeal` writes; today's IST day; the slot by `mealCardSlotOf` (`snack` stored as `snacks`); the STORED five totals; items through `FoodItem.fromMap` and `relogItem`; a new `entry_id`; `created_at` and `logged_at` now; source `mealRelog`. **The unknown markers are copied, not worked out again:** the entry gets the source's own normalised `unknown_fields` (a value the user has typed since stays known, although its foods still carry the marker), the items keep theirs. This is a copy, as a move is: the switch `disable_logged_unknown_marker` stops creation in `logMeal` and is not read here (its rule "read in one place" stays true). Keys come from `destinationKeyFor` with `taken` = the box or a key already chosen in this call.

`relogMeals`: an empty list, a missing row or a row that is not `canRelog` fails and writes nothing. The day is taken once, by `istTodayStr()`. The receipt is built before the put. The rows are clamped, then one `putAll`, with no `await` between choosing the keys and the put. The whole body is in one try: when Hive threw after it had written (compaction), the rows are found by key and the call is a success with its receipt, as `moveMealItem` does it, so a retry never adds the meal twice. Then the same invalidation and two sync calls as `logMeal`.

`undoRelog`: removes the rows whose `entry_id` is in the receipt by one `deleteAll`, then the same invalidation and sync calls. Nothing once `kUndoWindow` has passed or when the clock was set back (`undoNow`). Never throws: a closed box after a sign-out gives 0, with `recordNonFatal`; when `deleteAll` threw but the rows are gone, it refreshes, syncs and counts them. It writes no `recent_deletes` line and leaves the delete UNDO stash alone.

- [ ] Failing tests on real Hive: a hand-edited entry (total 700 against foods of 640, carbs edited) adds exactly 700 and the edited carbs to `totalMacrosForDate(today)`; **two entries with IDENTICAL foods give two rows** (`base` and `base_2`) with different `entry_id`; a missing second key writes nothing; an empty list fails; the source rows are byte-identical afterwards; the same meal again gives the next occurrence; a row's key set equals that of a `logMeal` row; items marked unknown with the entry marker cleared stay cleared, an entry marker without item markers is kept; a throw after the write (the seam) reports success with a receipt and the meal is there once; the same for the undo; `onStateChanged` fires once for the relog and once for the undo; **a clock at 18:45 UTC gives the next IST day** in `date` and in the key; an un-awaited `relogMeals` beside an un-awaited `logMeal` of the same food gives two rows; undo removes both rows, also after one was moved to another slot, and today's total is back; undo after 31 s and with the clock set back removes nothing; undo with the box closed gives 0; a pending meal-delete UNDO still works after a relog and its undo. On the slot harness with `relogRows`: the new entries reach a second device; removed before the push nothing is sent, removed after it they disappear on both.
- [ ] Implement, run with `test/nutrition_write_service/`, `test/contracts/move_meal_item_behavioral_test.dart`, `nlog_repeat_adds_entry_behavioral_test.dart`, `test/sync/nutrition_slot_*`. Commit.

### Task 5: The widgets

**Files:** Create `lib/features/nutrition/widgets/meals_by_day_section.dart`, `past_meal_card.dart`, `meal_day_picker_sheet.dart`. Test: `test/widgets/meals_by_day_section_test.dart`.

**Interfaces:**

```dart
typedef MealRelogger = ({
  Future<({WriteResult result, RelogReceipt? receipt})> Function({required List<String> logKeys}) relog,
  Future<int> Function(RelogReceipt) undo});
final mealReloggerProvider = Provider<MealRelogger>(...); // the writer's two methods; a test overrides it
class MealsByDaySection extends ConsumerStatefulWidget { const MealsByDaySection({super.key, required this.today}); final Widget today; }
class MealsDayResetWhenHidden extends ConsumerStatefulWidget { ... final Widget child; }
Future<String?> showMealDayPicker(BuildContext context, {required MealDays days, required String shown, required String today});
```

Details:
- Three 44 dp buttons with tooltips `Day before`, `Pick a day`, `Day after`, disabled as in the spec (`textGhost`). The title scales down to its space, as the page title does (`FittedBox`), and is never cut; the day line wraps.
- LOG AGAIN is shown only when `relogKeys` is not empty and runs in `SingleFlight.run('relog|<day>|<slot>', ...)`. The messenger, the relogger and the view-day notifier are taken before the await (`ref` throws after an unmount).
- The bar lasts 10 s. When this feature's own previous bar is on screen (`onVisible` until `closed`), it is hidden before the next one shows, so bars never queue up past the undo window; a bar of a deleted meal is left alone.
- **The weekly chart below follows.** `weeklyNutritionProvider` is not in the writer's own refresh list (`app.dart`); Search and delete refresh it by hand (`nutrition_provider.dart`). The two closures of `mealReloggerProvider` do the same with the provider's own `ref`, after a relog that succeeded and after an undo that removed something.
- The section catches a read error in its own build and shows `ErrorState` with a retry that invalidates `dailyNutritionProvider`: the screen's try/catch does not cover a child's build. It reports through the existing event `nutrition_meals_tab_build_failed` with the message prefix `past day:` (no new event name).
- `MealsDayResetWhenHidden` sits above the page's `ListView`, not inside it (a scrolled-away section is disposed): when `TickerMode` turns off (another tab, or a page on top) the day goes back to today after the frame, as `speech_input_lifecycle.dart` defers it. A bottom sheet does not turn it off.
- Calendar: month by month from the first meal's month to this month, weeks start on Monday, cells 44 high and as wide as the row allows, each with a spoken label (`23 December, meals logged`).

- [ ] Failing tests: today shows the given child; the arrows, the calendar and BACK TO TODAY; one meal open at a time; no edit, move or delete control on a past day; no LOG AGAIN with empty `relogKeys`; LOG AGAIN with an overridden `mealReloggerProvider`: success goes to today with the bar, UNDO calls the undo once with that receipt, failure keeps the day and says so, a double tap writes once, a second relog replaces the first bar; with the real closures over a fake writer result `weeklyNutritionProvider` is rebuilt after the relog and after the undo; a reader that throws shows the retry state; midnight (test clock) turns the title into the dated one; hiding the tab goes back to today, also with the section scrolled out of the list; 320 dp at text scale 1.3: no overflow and the whole date, the whole day line, a 44-character food name and the calendar are visible (checked on the laid-out text, not on the widget's string); a source scan that the three files name no status colour.
- [ ] Implement, run, commit.

### Task 6: Put it on the screen

**Files:** Modify `lib/features/nutrition/screens/nutrition_screen.dart` (the section label and card at step 3; the wrapper above the `ListView`), `test/contracts/nutrition_screen_layout_test.dart`, the `nutrition_screen.dart` rows of `docs/sot_registry.yaml` when lines move.

- [ ] `MealsByDaySection(today: TodaysMealsCard(...))` replaces the label and the padding; LOG FOOD calls `today()` on the view day and then `showLogFoodSheet(context)`. The pin of `onLogFood` in the layout test is repointed to require both calls.
- [ ] Failing test on the REAL screen, `test/features/nutrition/meals_by_day_on_screen_test.dart` (`test/helpers/real_screen_boot.dart`, one boot): one step back shows yesterday's meals while the ring keeps today's number, LOG FOOD goes back to today, hiding the tab goes back to today. It goes red when the section or the wrapper is taken off the screen.
- [ ] Run every test that names the screen or the card (28 files: `grep -rlE "TodaysMealsCard|nutrition_screen.dart" test`). Commit.

### Task 7: Records

- [ ] `docs/sot_registry.yaml`: concepts `meals_by_day` (reader, derived, no `key_prefix`) and `meal_relog` (writer), each with its behavioural test. `lib/features/nutrition/CLAUDE.md` and `lib/core/services/CLAUDE.md`: one short row each (the second file is near its size limit). `docs/naming_conventions.md`: `PastDay`, `mealRelog`, `RelogReceipt`. `docs/architecture/functionality-flow.md` if it lists the Nutrition screen's sections. `docs/plan-reviews/meal-history-by-day.md`.
- [ ] `flutter analyze --no-fatal-infos`, the gate loop, PR, CI, code review, then the merge wrapper.
- [ ] Look at it in the web build at phone width with seeded meals: the four slots, an over-target day, LOG AGAIN and UNDO.
